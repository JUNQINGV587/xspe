;; FLOAT of an exact integer past 64 bits (a product of two 64-bit values, plus one more): one rounding to a single
;; and to a double. Before, the lowered C cast the 128-bit structure to a float, and the C compiler refused it
;; (ScarletNX's compressor takes the power of a 32-bit sample as a float). The values round at a tie to even, and
;; just past a tie up, at the 53 bits of a double and at the 24 bits of a single. Each line: the single's bits and
;; the double's. core_fltwide evaluates it, lower_fltwide runs it as C: both print the same.
(in-package :core)

(defun fltwide-line (a b c)
  (declare (type (signed-byte 64) a b c))
  (host-write-hex (f32-bits (float (+ (* a b) c) 1.0)) 8)
  (host-write-string " ")
  (host-write-hex (f64-bits (float (+ (* a b) c) 1d0)) 16)
  (host-newline))

(define-entry main "main" ()
  (fltwide-line -2147483648 -2147483648 0)
  (fltwide-line 2147483647 2147483647 0)
  (fltwide-line #x7FFFFFFFFFFFFFFF 3 0)
  (fltwide-line (- #x7FFFFFFFFFFFFFFF) #x123456789ABCDEF 0)
  (fltwide-line #x7FFFFFFFFFFFFFFF #x7FFFFFFFFFFFFFFF 0)
  (fltwide-line (+ (ash 1 53) 1) (ash 1 30) 0)          ; a tie at a double's last place: down to even
  (fltwide-line (+ (ash 1 53) 1) (ash 1 30) 1)          ; just past it: up
  (fltwide-line (- (+ (ash 1 53) 1)) (ash 1 30) -1)
  (fltwide-line (- (ash 1 63)) #x7FFFFFFFFFFFFFFF (- (ash 1 63)))
  (fltwide-line (+ (ash 1 24) 1) (ash 1 50) 0)          ; a tie at a single's last place: down to even
  (fltwide-line (+ (ash 1 24) 1) (ash 1 50) 1))

#-ctil (main)
