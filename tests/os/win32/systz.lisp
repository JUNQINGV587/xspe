;;;; systz.lisp - win32_systz: NtQuerySystemInformation's time zones and NtQuerySystemInformationEx's machines.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Unity's start asks SystemCurrentTimeZoneInformation (44), SystemDynamicTimeZoneInformation (102) and
;;;; SystemSupportedProcessorArchitectures (181); each was refused. [WINE1123] dlls/ntdll/unix/system.c gives the
;;;; layouts; the zone is the registry's UTC (nt/reg.lisp), the one machine AMD64 (nt/sysinfo.lisp).

(in-package :os.win32)

(defvar *tz-fail* 0)
(defun tz-check (what got want)
  (unless (eql got want)
    (incf *tz-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(defconstant +tz-buf+ #x300000)
(defconstant +tz-ret+ #x300800)
(defconstant +tz-q+ #x300900)
(dotimes (i 128) (mem-write 32 (+ +tz-buf+ (* 4 i)) #xEEEEEEEE :le))

(tz-check "the current zone" (si-query 44 +tz-buf+ 172 +tz-ret+) +status-success+)
(tz-check "its length" (mem-read 32 +tz-ret+ :le) 172)
(tz-check "its Bias" (mem-read 32 +tz-buf+ :le) 0)
(tz-check "its DaylightBias" (mem-read 32 (+ +tz-buf+ 168) :le) 0)
(tz-check "the byte after it is untouched" (mem-read 8 (+ +tz-buf+ 172)) #xEE)
(tz-check "a short buffer" (si-query 44 +tz-buf+ 171 +tz-ret+) +status-info-length-mismatch+)
(tz-check "the dynamic zone" (si-query 102 +tz-buf+ #x1B0 +tz-ret+) +status-success+)
(tz-check "its length" (mem-read 32 +tz-ret+ :le) #x1B0)
(tz-check "its key name" (mem-read 64 (+ +tz-buf+ 172) :le) #x0000004300540055)
(tz-check "no dynamic daylight time" (mem-read 8 (+ +tz-buf+ 428)) 0)

;; the machines of the current process, and of no process
(mem-write 64 +tz-q+ +h-process+ :le)
(tz-check "the machines" (si-query-ex 181 +tz-q+ 8 +tz-buf+ 16 +tz-ret+) +status-success+)
(tz-check "their length" (mem-read 32 +tz-ret+ :le) 8)
(tz-check "AMD64, kernel, user, native, the process's" (mem-read 32 +tz-buf+ :le) #xF8664)
(tz-check "the zero entry" (mem-read 32 (+ +tz-buf+ 4) :le) 0)
(mem-write 64 +tz-q+ 0 :le)
(tz-check "no process" (si-query-ex 181 +tz-q+ 8 +tz-buf+ 16 +tz-ret+) +status-success+)
(tz-check "not the process's" (mem-read 32 +tz-buf+ :le) #x78664)
(tz-check "a short buffer" (si-query-ex 181 +tz-q+ 8 +tz-buf+ 4 +tz-ret+) +status-buffer-too-small+)
(tz-check "its length still written" (mem-read 32 +tz-ret+ :le) 8)
(tz-check "no query" (si-query-ex 181 0 0 +tz-buf+ 16 +tz-ret+) +status-invalid-parameter+)

(if (= *tz-fail* 0) (format t "PASS: time zones and machines~%") (format t "~D failed~%" *tz-fail*))
