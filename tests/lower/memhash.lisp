;; host-mem-hash lowered (the unix resolute's, a load of eight bytes a step) against the description's
;; reference (ECL, lower_memhash_ecl, and the golden file it wrote): every length from 0 to 24 at each of
;; the eight alignments, a texture's 64 KiB, and ranges that run past the top of the memory, which the
;; resolute reads a byte at a time
(in-package :core)

(defun memhash-line (what ea n)
  (declare (type (unsigned-byte 32) ea n))
  (host-write-string what) (host-write-string " ")
  (host-write-hex ea 8) (host-write-string " ") (host-write-udec n) (host-write-string " ")
  (host-write-hex (host-mem-hash ea n) 16)
  (host-newline))

(define-entry main "main" ()
  (let ((base #x00100000) (top #xFFFFFFF0))
    (declare (type (unsigned-byte 32) base top))
    (dotimes (i #x10010)
      (mem-write 8 (+ base i) (logand (+ (* i 7) (ash i -8) 3) 255)))
    (dotimes (i 16)
      (mem-write 8 (+ top i) (logand (+ (* i 29) 1) 255)))
    (dotimes (i 4)
      (mem-write 8 i (logand (+ (* i 13) 5) 255)))
    (dotimes (a 8)
      (dotimes (n 25)
        (memhash-line "short" (+ base a) n)))
    (memhash-line "texture" base #x10000)
    (memhash-line "texture+3" (+ base 3) #x10000)
    (memhash-line "top" top 16)
    (memhash-line "wrap" (+ top 9) 11)
    (memhash-line "wrap" (+ top 12) 8)))

#-ctil (main)
