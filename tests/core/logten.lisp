;; LOG of base 10 of a single float: C's log10f, as base 2 is log2f. Before, the lowered form was logf(x) /
;; logf(10), which is one unit in the last place away from log10f for these values (ScarletNX's compressor takes
;; log10f of its detector). Each line: the value's bits and the bits of its logarithm. core_logten evaluates it,
;; lower_logten runs it as C: both print the same.
(in-package :core)

(defun logten-line (bits)
  (declare (type (unsigned-byte 32) bits))
  (host-write-hex bits 8)
  (host-write-string " ")
  (host-write-hex (f32-bits (log (bits-f32 bits) 10)) 8)
  (host-newline))

(define-entry main "main" ()
  (logten-line #x317214EF)
  (logten-line #x321B9E93)
  (logten-line #x325532D9)
  (logten-line #x32920A83)
  (logten-line #x333BC2F5)
  (logten-line #x33F1668F))

#-ctil (main)
