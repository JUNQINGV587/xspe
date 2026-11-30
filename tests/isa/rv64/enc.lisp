;; RV64 encodings: the generated table, the assembler and the run-time
;; encoders against an independent assembler, and the decoder
(in-package :isa.rv64)

(let ((all (rv64-encodings)) (sem (isa-insn-list 'rv64)))
  (format t "encodings read: ~D (~{~(~A~)~^ ~}), with semantics: ~D~%"
          (length all) (remove-duplicates (mapcar #'third all) :from-end t) (length sem))
  (dolist (i sem)
    (format t "  ~(~8A~) ~A ~(~{~A~^ ~}~)~%" (insn-name i) (insn-encoding i) (insn-asm i))))

;; The expected words are LLVM's ([LLVMMC]: llvm-mc --triple=riscv64
;; -show-encoding, LLVM 23.1.2), an assembler written apart from
;; riscv-opcodes: "add x1, x2, x3", "addi x5, x6, -7", "sub x7, x8, x9",
;; "and x10, x11, x12", "or x13, x14, x15", "xor x16, x17, x18",
;; "sll x19, x20, x21", "ld x22, -16(x23)", "sd x24, 40(x25)" and, at
;; address 36, "bne x1, x0, -8".
(defparameter *llvm-words*
  '(#x003100b3 #xff930293 #x409403b3 #x00c5f533 #x00f766b3 #x0128c833 #x015a19b3
    #xff0bbb03 #x038cb423 #xfe009ce3))

(let ((words (rv64-assemble '((add 1 2 3) (addi 5 6 -7) (sub 7 8 9) (and 10 11 12) (or 13 14 15)
                               (xor 16 17 18) (sll 19 20 21) (ld 22 -16 23) (sd 24 40 25) (bne 1 0 -8))
                             0)))
  (format t "assembler:~{ ~8,'0X~}~%" words)
  (unless (equal words *llvm-words*) (error "the assembler's words are not LLVM's"))
  ;; the encoders take the fields MSB first: add is rs2 rs1 rd
  (let ((enc (list (rv64-enc/add 3 2 1) (rv64-enc/addi (ldb (byte 12 0) -7) 6 5) (rv64-enc/sub 9 8 7)
                   (rv64-enc/and 12 11 10) (rv64-enc/or 15 14 13) (rv64-enc/xor 18 17 16)
                   (rv64-enc/sll 21 20 19) (rv64-enc/ld (ldb (byte 12 0) -16) 23 22)
                   (rv64-enc/sd 1 24 25 8) (rv64-enc/bne #x7f 0 1 25))))
    (format t "encoders: ~{ ~8,'0X~}~%" enc)
    (unless (equal enc *llvm-words*) (error "the encoders' words are not LLVM's")))
  ;; the decoder finds each one, and its fields come back
  (loop for w in words
        for name in '(add addi sub and or xor sll ld sd bne)
        do (let ((index (rv64-decode w)))
             (unless (eql index (insn-index (find-insn 'rv64 name)))
               (error "~8,'0X decodes as ~D, not ~(~A~)" w index name))
             (format t "  ~8,'0X ~(~4A~) ~(~S~)~%" w name (isa-fields-of 'rv64 name w)))))

;; random fields: encode, decode, the same fields
(let ((ok 0) (seed 7))
  (flet ((rnd (bits)
           (setq seed (mod (+ (* seed 1103515245) 12345) 2147483648))
           (ldb (byte bits 0) (ash seed -3))))
    (dolist (i (isa-insn-list 'rv64))
      (dotimes (k 20)
        (let* ((plist (loop for (f pos w) in (insn-fields i)
                            append (list (intern (symbol-name f) :keyword) (rnd w))))
               (word (apply #'isa-encode 'rv64 (insn-name i) plist)))
          (if (and (= (rv64-decode word) (insn-index i))
                   (equal (isa-fields-of 'rv64 (insn-name i) word) plist))
              (incf ok)
              (error "~(~A~) ~S: ~8,'0X does not decode back" (insn-name i) plist word))))))
  (format t "round trips: ~D~%" ok))

;; a word of an encoding without semantics (mul) and an undefined one are illegal
(format t "mul ~D, all-zero ~D~%"
        (rv64-decode (nth-value 1 (parse-encoding (rv64-encoding 'mul) 32))) (rv64-decode 0))
