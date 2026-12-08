;; lowering: a variable grown by fields deposited one after another, higher each time, in straight-line code
;; (an x86 sign extension of eight bytes to eight 32-bit lanes of a 256-bit register, VPMOVSXBD ymm): its type
;; is the full 256 bits, not frozen at 128 after three growths as a loop counter's is (the lowered program
;; trapped "value out of range" at the fifth field). Then a loop counter still settles.
(in-package :core)

(defun growdpb (src)
  (declare (type (unsigned-byte 64) src))
  (let ((temp 0))
    (setq temp (dpb (sext 8 (ldb (byte 8 0) src)) (byte 32 0) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 8) src)) (byte 32 32) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 16) src)) (byte 32 64) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 24) src)) (byte 32 96) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 32) src)) (byte 32 128) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 40) src)) (byte 32 160) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 48) src)) (byte 32 192) temp))
    (setq temp (dpb (sext 8 (ldb (byte 8 56) src)) (byte 32 224) temp))
    temp))

(defun growcnt (n)
  (declare (type (unsigned-byte 32) n))
  (let ((i 0))
    (loop while (< i n) do (setq i (+ i 3)))
    i))

(define-entry main "main" ()
  (let ((v (growdpb #x80FF7F0102FE0381)))
    (dotimes (k 4)
      (host-write-hex (ldb (byte 64 (* 64 (- 3 k))) v) 16))
    (host-newline))
  (host-write-udec (growcnt 100))
  (host-newline)
  nil)
#-ctil (main)
