;; RV64 semantics on sample values: each instruction run once through the
;; executor, the results checked against what [RVUNPRIV] says
(in-package :isa.rv64)

(defvar *fails* 0)

(defun run1 (cpu name &rest fields)
  "run instruction NAME with FIELDS (a plist) on CPU at pc #x1000"
  (setf (rv64-pc cpu) #x1000 (rv64-npc cpu) #x1004 (rv64-exc cpu) 0)
  (rv64-execute cpu (apply #'isa-encode 'rv64 name fields))
  cpu)

(defun want (what got expected)
  (format t "~28A ~16,'0X~:[  WRONG, want ~16,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(let ((cpu (make-rv64)))
  (flet ((x (n) (aref (rv64-x cpu) n))
         (setx (n v) (setf (aref (rv64-x cpu) n) v)))
    (setx 1 #xFFFFFFFFFFFFFFFF) (setx 2 5) (setx 3 #x8000000000000000) (setx 4 70)
    ;; overflow ignored: the low 64 bits
    (run1 cpu 'add :rd 10 :rs1 1 :rs2 2) (want "add -1 + 5" (x 10) 4)
    (run1 cpu 'add :rd 10 :rs1 3 :rs2 3) (want "add 2^63 + 2^63" (x 10) 0)
    (run1 cpu 'sub :rd 10 :rs1 2 :rs2 1) (want "sub 5 - -1" (x 10) 6)
    (run1 cpu 'sub :rd 10 :rs1 0 :rs2 2) (want "sub x0 - 5" (x 10) #xFFFFFFFFFFFFFFFB)
    ;; a sign-extended 12-bit immediate
    (run1 cpu 'addi :rd 11 :rs1 2 :imm12 #x800) (want "addi 5 + -2048" (x 11) #xFFFFFFFFFFFFF805)
    (run1 cpu 'addi :rd 11 :rs1 0 :imm12 #x7FF) (want "addi x0 + 2047" (x 11) 2047)
    (run1 cpu 'and :rd 12 :rs1 1 :rs2 4) (want "and" (x 12) 70)
    (run1 cpu 'or :rd 12 :rs1 3 :rs2 2) (want "or" (x 12) #x8000000000000005)
    (run1 cpu 'xor :rd 12 :rs1 1 :rs2 2) (want "xor" (x 12) #xFFFFFFFFFFFFFFFA)
    ;; the shift amount is the low 6 bits of rs2: 70 shifts by 6
    (run1 cpu 'sll :rd 13 :rs1 2 :rs2 4) (want "sll 5 << (70 mod 64)" (x 13) 320)
    (run1 cpu 'sll :rd 13 :rs1 1 :rs2 2) (want "sll -1 << 5" (x 13) #xFFFFFFFFFFFFFFE0)
    ;; x0 stays zero
    (run1 cpu 'addi :rd 0 :rs1 2 :imm12 1) (want "addi x0 is dropped" (x 0) 0)
    ;; memory is little-endian
    (setx 5 #x0102030405060708) (setx 6 #x2000)
    (run1 cpu 'sd :rs1 6 :rs2 5 :imm12hi #x7F :imm12lo #x18) ; offset -8
    (want "sd: byte at #x1FF8" (mem-read 8 #x1FF8) 8)
    (want "sd: byte at #x1FFF" (mem-read 8 #x1FFF) 1)
    (run1 cpu 'ld :rd 14 :rs1 6 :imm12 #xFF8) (want "ld -8(x6)" (x 14) #x0102030405060708)
    ;; branches: taken to pc + offset, else npc stays pc + 4
    (run1 cpu 'bne :rs1 1 :rs2 2 :bimm12hi #x7F :bimm12lo #x19) (want "bne taken, -8" (rv64-npc cpu) #xFF8)
    (run1 cpu 'bne :rs1 2 :rs2 2 :bimm12hi #x7F :bimm12lo #x19) (want "bne not taken" (rv64-npc cpu) #x1004)
    ;; an encoding without semantics is illegal
    (setf (rv64-exc cpu) 0)
    (rv64-execute cpu 0)
    (want "illegal" (rv64-exc cpu) +exc-illegal+)))

(format t "~D wrong~%" *fails*)
(unless (= *fails* 0) (error "RV64 semantics differ from the manual"))
