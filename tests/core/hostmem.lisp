;; Guest memory on a 32-bit host (tools/ctil/resolute/unix/unix.h, XSPE_HOST_MEM): words written and read
;; back at offsets in the regions the layout has. The test (tests/CMakeLists.txt, lower_hostmem_*) runs
;; the same program built -m32 with the window of 1 GiB and with the regions 3 and 4 (#x30000000 to
;; #x4FFFFFFF), and with the window an access past its top stops the program (lower_hostmem_past).
;; host-mem-zero clears a range with parts of pages at both ends and two whole pages between them.
;; +HOSTMEM-AT+, the first offset, comes from hostmem-<case>.lisp, loaded first.
(in-package :core)

(defun show (what v)
  (declare (type (unsigned-byte 64) v))
  (host-write-string what)
  (host-write-string " ")
  (host-write-hex v 16)
  (host-newline))

(defun word-at (a v)
  (declare (type (unsigned-byte 32) a) (type (unsigned-byte 64) v))
  (mem-write 64 a v :le)
  (show "word" (mem-read 64 a :le)))

(define-entry main "main" ()
  (let ((at +hostmem-at+))
    (declare (type (unsigned-byte 32) at))
    (word-at at #x0123456789ABCDEF)
    (word-at (+ at #x0FFFFFF8) #xFEDCBA9876543210)
    (show "byte" (mem-read 8 (+ at #x0FFFFFFF) :le))
    (show "hash" (host-mem-hash at 16))
    (let ((z (+ at #x10000)))
      (declare (type (unsigned-byte 32) z))
      (dotimes (i (* 4 4096)) (mem-write 8 (+ z i) (logior 1 (logand i 255))))
      (host-mem-zero (+ z 4000) (+ 96 8192 100))
      (show "zero before" (mem-read 8 (+ z 3999)))
      (show "zero first" (mem-read 8 (+ z 4000)))
      (show "zero last" (mem-read 8 (+ z 4000 96 8192 99)))
      (show "zero after" (mem-read 8 (+ z 4000 96 8192 100)))
      (show "zero hash" (host-mem-hash z (* 4 4096))))))
