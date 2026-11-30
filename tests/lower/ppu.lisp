;; the PPU description lowered to C: assemble at compile time, run in C
(in-package :lps3.ppu)

;; the HLE hooks, stubbed (src/sys/ps3/lv2 defines the real ones)
(defun lv2-syscall (cpu)
  (declare (type ppu cpu))
  (setf (aref (ppu-gpr cpu) 3) (wrap 64 (+ (aref (ppu-gpr cpu) 3) 1000))))
(defun hle-trap (cpu index)
  (declare (type ppu cpu) (ignore index))
  (setf (ppu-npc cpu) (ppu-lr cpu)))

(defconstant +org+ #x10000)
(defparameter *prog*
  (coerce (ppu-assemble
           '((li 3 0) (li 4 10) (mtctr 4)
             top (add 3 3 4) (addi 4 4 -1) (bdnz top)       ; r3 = 55
             (li 5 7) (bl double) (bl double)                ; r5 = 28
             (lis 6 2) (stw 3 0 6) (lwz 7 0 6)               ; r7 = r3 via memory
             (rlwinm 8 3 4 0 27)                             ; r8 = r3 << 4
             (li 9 -1) (mulld 10 9 9) (divd 11 3 5)          ; r10 = 1, r11 = 1
             (lfd 1 16 6) (fadd 2 1 1) (stfd 2 24 6) (ld 12 24 6) ; 2.5 + 2.5
             (lvx 1 0 6) (vaddubm 2 1 1) (stvx 2 0 6) (ld 13 0 6)
             (sc 0)                                          ; r3 += 1000
             (b end)
             double (add 5 5 5) (blr)
             end)
           +org+)
          'vector))
(declaim (type (simple-array (unsigned-byte 32) (28)) *prog*))
(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(defun show (r)
  (declare (type (unsigned-byte 8) r))
  (host-write-string "r")
  (host-write-dec r)
  (host-write-string " ")
  (host-write-hex (aref (ppu-gpr *cpu*) r) 16)
  (host-newline))

(define-entry main "lps3_main" ()
  (let ((cpu *cpu*))
    (dotimes (i (length *prog*))
      (mem-write 32 (+ +org+ (* 4 i)) (aref *prog* i)))
    (mem-write 64 #x20010 #x4004000000000000)          ; 2.5
    (setf (ppu-pc cpu) +org+)
    (let ((n (ppu-run cpu (+ +org+ (* 4 (length *prog*))) 1000)))
      (host-write-string "ran ")
      (host-write-dec n)
      (host-write-string " exc ")
      (host-write-dec (ppu-exc cpu))
      (host-newline))
    (show 3) (show 5) (show 7) (show 8) (show 10) (show 11) (show 12) (show 13)))

#-ctil (main)
