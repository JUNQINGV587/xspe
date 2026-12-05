;; SEXT (src/core/bits.lisp) with a run-time width: the low W bits of a value read as a two's complement integer,
;; for widths a field gives at run time (SM53's BFE, src/isa/sm53/int.lisp). Before, SEXT took only a constant
;; width, and the description wrote its own helper. Each line: the value, the width, the 32-bit and the 64-bit
;; result. core_sextw evaluates it, lower_sextw runs it as C: both print the same.
(in-package :core)

(defun sextw32 (x w)
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 6) w))
  (wrap 32 (sext w x)))
(defun sextw64 (x w)
  (declare (type (unsigned-byte 64) x) (type (unsigned-byte 7) w))
  (wrap 64 (sext w x)))

(defun sextw-line (x w)
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 6) w))
  (host-write-hex x 8)
  (host-write-string " w")
  (host-write-dec w)
  (host-write-string " ")
  (host-write-hex (sextw32 x w) 8)
  (host-write-string " ")
  (host-write-hex (sextw64 x w) 16)
  (host-newline))

(define-entry main "main" ()
  (sextw-line #xF0 8)                    ; bit 7 set: negative
  (sextw-line #x70 8)                    ; bit 7 clear: as it is
  (sextw-line #xFFFFFFFF 0)              ; no bits: 0
  (sextw-line #x00000001 1)              ; one bit set: -1
  (sextw-line #x12345678 16)             ; 0x5678: positive
  (sextw-line #x1234F678 16)             ; 0xF678: negative
  (sextw-line #x80000000 32)             ; the whole word
  (sextw-line #x7FFFFFFF 31)             ; bit 30 set: negative
  (host-write-hex (sextw64 #x8000000000000000 64) 16)
  (host-newline))

#-ctil (main)
