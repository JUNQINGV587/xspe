;; every SPU instruction decodes to itself, with zero and with all-ones fields

(in-package :lps3.spu)

(let ((bad 0) (n 0))
  (dolist (i (isa-insn-list 'spu))
    (dolist (w (list (insn-match i) (logior (insn-match i) (logand #xFFFFFFFF (lognot (insn-mask i))))))
      (incf n)
      (unless (= (spu-decode w) (insn-index i))
        (incf bad)
        (format t "~A ~8,'0X decodes as ~A~%" (insn-name i) w (spu-decode w)))))
  (format t "~D instructions, ~D words checked, ~D wrong~%" (length (isa-insn-list 'spu)) n bad))
