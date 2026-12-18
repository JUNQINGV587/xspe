;;;; sysrand.lisp - win32_sysrand: NtQuerySystemInformation's SystemInterruptInformation, Wine's random bytes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Wine's RtlGenRandom (dlls/cryptbase/cryptbase_main.c, fill_random_buffer) fills its buffer from class 23,
;;;; SystemInterruptInformation ([WINE1123] dlls/ntdll/unix/system.c: get_random). The class was refused, so
;;;; BCryptGenRandom failed and Mono's start ended in its fatal error. The bytes are the splitmix64 sequence of a
;;;; fixed seed (nt/sysinfo.lisp); the expected words come from the reference algorithm.

(in-package :os.win32)

(defvar *sr-fail* 0)
(defun sr-check (what got want)
  (unless (eql got want)
    (incf *sr-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(defconstant +sr-buf+ #x300000)
(defconstant +sr-ret+ #x300100)
(sr-check "a buffer of 24 bytes" (si-query 23 +sr-buf+ 24 +sr-ret+) +status-success+)
(sr-check "the length" (mem-read 32 +sr-ret+ :le) 24)
(sr-check "word 0" (mem-read 64 +sr-buf+ :le) #xC0E16B163A85A4DC)
(sr-check "word 1" (mem-read 64 (+ +sr-buf+ 8) :le) #x890ACD8DD443C47C)
(sr-check "word 2" (mem-read 64 (+ +sr-buf+ 16) :le) #xB3889D8A6DC47761)
(sr-check "the next call goes on" (si-query 23 +sr-buf+ 24 0) +status-success+)
(sr-check "its word 0" (mem-read 64 +sr-buf+ :le) #x6A0398E528F0AE6A)
(sr-check "a buffer of 16 bytes" (si-query 23 +sr-buf+ 16 +sr-ret+) +status-info-length-mismatch+)
(sr-check "the length it needs" (mem-read 32 +sr-ret+ :le) 24)
(sr-check "no buffer" (si-query 23 0 24 0) +status-access-violation+)

;; ThreadBasicInformation of another thread (a handle of thread index 1): its TEB and its id, as Wine's loader reads
;; them in its walk of the threads ([WINE1123] dlls/ntdll/loader.c, alloc_tls_slot); before, another thread was refused
(setq *thr-count* 2)
(setf (aref *thr-state* 1) +thr-blocked+)
(let ((h (obj-new +obj-thread+ (thread-id-of 1) #x800)))
  (sr-check "another thread's basic information" (si-thr-query h 0 #x9000 #x30 0) +status-success+)
  (sr-check "its TEB" (mem-read 64 (+ #x9000 8) :le) (thread-teb 1))
  (sr-check "its thread id" (mem-read 64 (+ #x9000 #x18) :le) (thread-id-of 1)))

(if (= *sr-fail* 0) (format t "PASS: system random bytes~%") (format t "~D failed~%" *sr-fail*))
