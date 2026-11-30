;; every PPU instruction decodes to itself, with fields zero and with
;; fields filled by a fixed pattern; the assembler round-trips its specs

(in-package :lps3.ppu)

(let ((n 0) (bad 0))
  (dolist (i (isa-insn-list 'ppu))
    (dolist (seed '(0 1 #x5A5A5A5))
      (let ((word (insn-match i)))
        (loop for (name pos width) in (insn-fields i)
              do (setq word (dpb (ldb (byte width (mod (+ pos (* 3 width)) 7)) (* seed #x9E3779B1))
                                 (byte width pos) word)))
        (setq n (+ n 1))
        (unless (= (ppu-decode word) (insn-index i))
          (setq bad (+ bad 1))
          (format t "~A ~8,'0X decodes as ~A~%" (insn-name i) word (ppu-decode word))))))
  (format t "~D instructions, ~D words decoded, ~D wrong~%" (length (isa-insn-list 'ppu)) n bad))

(format t "asm ~{~8,'0X~^ ~}~%"
        (ppu-assemble '((addo. 3 4 5) (bla #x100) (bclrl 20 0 0) (rldicl 3 4 40 50) (sradi 5 6 33)
                        (mfspr 3 268) (mtcrf #x80 3) (mfocrf 4 #x01) (ld 3 -8 1) (stdu 1 -112 1)
                        (lis 3 -1) (vmaddfp 1 2 3 4) (vcmpgtub. 1 2 3) (fmadds. 1 2 3 4)
                        (beq 7 #x40) (bdnz -8))))
