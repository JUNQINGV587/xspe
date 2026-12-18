;;;; memwide.lisp - the wide guest memory: addresses past 4 GiB are their own, the flat 4 GiB the space's start.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Evaluated after tests/core/memwmode.lisp (the switch mem-wide on, src/core/mem.lisp). Without the switch an
;;;; address is taken modulo 2^32, so the write at 1_0000_0010h lands at 10h: the checks of the high address fail.
(in-package :core)

(defun mw-check (what got want)
  (declare (type (unsigned-byte 64) got want))
  (unless (= got want)
    (host-write-string "FAIL: ")
    (host-write-string what)
    (host-write-string " ")
    (host-write-hex got 16)
    (host-newline)
    (error "memwide.lisp")))

(defun mw-run ()
  (mem-write 32 #x10 #x11111111 :le)
  (mem-write 32 #x100000010 #x22222222 :le)
  (mw-check "low" (mem-read 32 #x10 :le) #x11111111)
  (mw-check "past 4 GiB" (mem-read 32 #x100000010 :le) #x22222222)
  ;; the flat 4 GiB is the wide space's start: the same bytes
  (mw-check "low in the wide space" (wmem-read 32 #x10) #x11111111)
  ;; an address is taken modulo 2^39
  (mw-check "past 512 GiB" (mem-read 32 (+ (ash 1 39) #x10) :le) #x11111111)
  ;; a compare-and-swap past 4 GiB leaves the low word as it is
  (mw-check "cas" (mem-cas 32 #x100000010 #x22222222 #x33333333 :le) 1)
  (mw-check "cas past 4 GiB" (mem-read 32 #x100000010 :le) #x33333333)
  (mw-check "cas low" (mem-read 32 #x10 :le) #x11111111)
  (host-write-string "PASS: wide guest memory")
  (host-newline))

(mw-run)
