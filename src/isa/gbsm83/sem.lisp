;;;; sem.lisp - what each GBSM83 mnemonic does, on the operands the table gives it; the 512 opcodes made from it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Written from [PANDOCS] "CPU Instruction Set" (each instruction's
;;;; operation and flags) against the table's flags [GBOPCODES], and checked
;;;; by SingleStepTests' states [SSTGBSM83] (tests/isa/gbsm83). SEM-FORM gives an
;;;; opcode's body from its mnemonic and operands, at macroexpansion time;
;;;; DEFINE-GBSM83-OPCODES makes the definsns. A body also sets took (1) when a
;;;; conditional branch is taken, so the step counts the table's longer
;;;; cycles (exec.lisp).

(in-package :isa.gbsm83)

;; the 8-bit ALU on A, its flags [PANDOCS] ADD ... CP: H the carry from bit 3 (a borrow for a subtraction),
;; C from bit 7
(defmacro alu8 (op v)
  (let ((x (gensym "X")) (a (gensym "A")) (cy (gensym "CY")) (r (gensym "R")))
    `(let* ((,a (reg a)) (,x ,v) (,cy ,(if (member op '(:adc :sbc)) '(reg-field f cf) 0)))
       ,(ecase op
          ((:add :adc)
           `(let ((,r (+ ,a ,x ,cy)))
              (set-reg a (wrap 8 ,r))
              (set-flags :z (b2i (= (wrap 8 ,r) 0)) :n 0 :h (b2i (> (+ (logand ,a 15) (logand ,x 15) ,cy) 15))
                         :c (b2i (> ,r 255)))))
          ((:sub :sbc :cp)
           `(let ((,r (- ,a ,x ,cy)))
              ,@(unless (eq op :cp) `((set-reg a (wrap 8 ,r))))
              (set-flags :z (b2i (= (wrap 8 ,r) 0)) :n 1 :h (b2i (< (logand ,a 15) (+ (logand ,x 15) ,cy)))
                         :c (b2i (< ,r 0)))))
          (:and `(let ((,r (logand ,a ,x))) (set-reg a ,r) (set-flags :z (b2i (= ,r 0)) :n 0 :h 1 :c 0)))
          (:or `(let ((,r (logior ,a ,x))) (set-reg a ,r) (set-flags :z (b2i (= ,r 0)) :n 0 :h 0 :c 0)))
          (:xor `(let ((,r (logxor ,a ,x))) (set-reg a ,r) (set-flags :z (b2i (= ,r 0)) :n 0 :h 0 :c 0)))))))

;; a CB shift or rotate of an 8-bit value V, its result through WRITE: Z of the result, C the bit out
(defun cb-shift-form (op src dst)
  (let ((x (gensym "X")) (r (gensym "R")) (out (gensym "O")))
    `(let* ((,x ,src)
            (,out ,(ecase op ((:rlc :rl :sla) `(bit-at ,x 7)) ((:rrc :rr :sra :srl) `(bit-at ,x 0)) (:swap 0)))
            (,r ,(ecase op
                   (:rlc `(logior (wrap 8 (ash ,x 1)) (bit-at ,x 7)))
                   (:rl `(logior (wrap 8 (ash ,x 1)) (reg-field f cf)))
                   (:sla `(wrap 8 (ash ,x 1)))
                   (:rrc `(logior (ash ,x -1) (ash (bit-at ,x 0) 7)))
                   (:rr `(logior (ash ,x -1) (ash (reg-field f cf) 7)))
                   (:sra `(logior (ash ,x -1) (logand ,x #x80)))
                   (:srl `(ash ,x -1))
                   (:swap `(logior (wrap 8 (ash ,x 4)) (ash ,x -4))))))
       ,(funcall dst r)
       (set-flags :z (b2i (= ,r 0)) :n 0 :h 0 :c ,out))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mn (sym) (intern (string-upcase (symbol-name sym)) :keyword))

  (defun sem-form (mnemonic ops)
    "the body of an opcode MNEMONIC with operands OPS (the table's descriptions)"
    (let ((m (mn mnemonic)) (o1 (first ops)) (o2 (second ops)))
      (case m
        (:nop nil)
        (:ld
         (cond ((= (length ops) 3)                              ; LD HL, SP+e8
                `(let* ((e (next-byte)) (sp (reg sp)))
                   (set-pair hl (+ sp (sext 8 e)))
                   (set-flags :z 0 :n 0 :h (b2i (> (+ (logand sp 15) (logand e 15)) 15))
                              :c (b2i (> (+ (logand sp 255) e) 255)))
                   (gbsm83-bus-idle)))
               ((and (pair-p o1) (pair-p o2)) `(progn (set-pair ,(reg-sym (opn o1)) (pair ,(reg-sym (opn o2)))) (gbsm83-bus-idle)))
               ((pair-p o1) `(set-pair ,(reg-sym (opn o1)) (next-word)))
               ((and (op-mem-p o1) (string= (opn o1) "a16") (pair-p o2))  ; LD (a16), SP
                `(let ((ad (next-word)) (v (pair ,(reg-sym (opn o2)))))
                   (set-mem 8 ad (logand v 255)) (set-mem 8 (wrap 16 (+ ad 1)) (ash v -8))))
               (t (wr8 o1 (rd8 o2)))))
        (:ldh (wr8 o1 (rd8 o2)))
        ((:add :adc :sub :sbc :and :or :xor :cp)
         (cond ((and (eq m :add) (pair-p o1) (string= (opn o1) "hl"))   ; ADD HL, rr
                `(let* ((x (pair hl)) (y (pair ,(reg-sym (opn o2)))) (r (+ x y)))
                   (set-pair hl r)
                   (set-flags :n 0 :h (b2i (> (+ (logand x #xFFF) (logand y #xFFF)) #xFFF)) :c (b2i (> r #xFFFF)))
                   (gbsm83-bus-idle)))
               ((and (eq m :add) (pair-p o1))                             ; ADD SP, e8
                `(let* ((e (next-byte)) (sp (reg sp)))
                   (set-reg sp (wrap 16 (+ sp (sext 8 e))))
                   (set-flags :z 0 :n 0 :h (b2i (> (+ (logand sp 15) (logand e 15)) 15))
                              :c (b2i (> (+ (logand sp 255) e) 255)))
                   (gbsm83-bus-idle) (gbsm83-bus-idle)))
               (t `(alu8 ,m ,(rd8 (or o2 o1))))))
        ((:inc :dec)
         (if (pair-p o1)
             `(progn (set-pair ,(reg-sym (opn o1)) (,(if (eq m :inc) '+ '-) (pair ,(reg-sym (opn o1))) 1)) (gbsm83-bus-idle))
             (let ((v (gensym "V")) (r (gensym "R")))
               ;; (HL) is read once and written once
               `(let* ((,v ,(rd8 o1)) (,r (wrap 8 (,(if (eq m :inc) '+ '-) ,v 1))))
                  ,(wr8 o1 r)
                  (set-flags :z (b2i (= ,r 0)) :n ,(if (eq m :inc) 0 1)
                             :h ,(if (eq m :inc) `(b2i (= (logand ,v 15) 15)) `(b2i (= (logand ,v 15) 0))))))))
        (:rlca `(let ((x (reg a))) (set-reg a (logior (wrap 8 (ash x 1)) (bit-at x 7)))
                  (set-flags :z 0 :n 0 :h 0 :c (bit-at x 7))))
        (:rrca `(let ((x (reg a))) (set-reg a (logior (ash x -1) (ash (bit-at x 0) 7)))
                  (set-flags :z 0 :n 0 :h 0 :c (bit-at x 0))))
        (:rla `(let ((x (reg a))) (set-reg a (logior (wrap 8 (ash x 1)) (reg-field f cf)))
                 (set-flags :z 0 :n 0 :h 0 :c (bit-at x 7))))
        (:rra `(let ((x (reg a))) (set-reg a (logior (ash x -1) (ash (reg-field f cf) 7)))
                 (set-flags :z 0 :n 0 :h 0 :c (bit-at x 0))))
        ((:rlc :rrc :rl :rr :sla :sra :srl :swap)
         (let ((v (gensym "V")))
           `(let ((,v ,(rd8 o1))) ,(cb-shift-form m v (lambda (r) (wr8 o1 r))))))
        (:bit `(let ((v ,(rd8 o2))) (set-flags :z (b2i (= (bit-at v ,(car o1)) 0)) :n 0 :h 1)))
        (:res (let ((v (gensym "V"))) `(let ((,v ,(rd8 o2))) ,(wr8 o2 `(logand ,v ,(logxor 255 (ash 1 (car o1))))))))
        (:set (let ((v (gensym "V"))) `(let ((,v ,(rd8 o2))) ,(wr8 o2 `(logior ,v ,(ash 1 (car o1)))))))
        (:daa
         ;; [PANDOCS] DAA: after an addition, add 6 to a nybble past 9 or with a half carry and #x60 past #x99 or
         ;; with a carry; after a subtraction, take them away where H and C say
         `(let* ((a (reg a)) (n (reg-field f nf)) (h (reg-field f hf)) (c (reg-field f cf))
                 (up (if (= n 0)
                         (logior (if (or (= h 1) (> (logand a 15) 9)) 6 0) (if (or (= c 1) (> a #x99)) #x60 0))
                         (logior (if (= h 1) 6 0) (if (= c 1) #x60 0))))
                 (r (wrap 8 (if (= n 0) (+ a up) (- a up)))))
            (set-reg a r)
            (set-flags :z (b2i (= r 0)) :h 0 :c (if (= n 0) (b2i (or (= c 1) (> a #x99))) c))))
        (:cpl `(progn (set-reg a (logxor (reg a) 255)) (set-flags :n 1 :h 1)))
        (:scf `(set-flags :n 0 :h 0 :c 1))
        (:ccf `(set-flags :n 0 :h 0 :c (logxor (reg-field f cf) 1)))
        (:jr (if (cond-p o1)
                 `(let ((e (next-byte))) (when ,(cond-form o1) (setf (gbsm83-took cpu) 1)
                                           (branch-to (+ (gbsm83-npc cpu) (sext 8 e))) (gbsm83-bus-idle)))
                 `(let ((e (next-byte))) (branch-to (+ (gbsm83-npc cpu) (sext 8 e))) (gbsm83-bus-idle))))
        (:jp (cond ((cond-p o1) `(let ((t2 (next-word))) (when ,(cond-form o1) (setf (gbsm83-took cpu) 1) (branch-to t2)
                                                                (gbsm83-bus-idle))))
                   ((string= (opn o1) "hl") '(branch-to (pair hl)))
                   (t '(progn (branch-to (next-word)) (gbsm83-bus-idle)))))
        (:call (if (cond-p o1)
                   `(let ((t2 (next-word))) (when ,(cond-form o1) (setf (gbsm83-took cpu) 1)
                                              (gbsm83-bus-idle) (push16 (gbsm83-npc cpu)) (branch-to t2)))
                   '(let ((t2 (next-word))) (gbsm83-bus-idle) (push16 (gbsm83-npc cpu)) (branch-to t2))))
        ;; RET cc tests its condition in an internal cycle first; a return ends with one
        (:ret (if (cond-p o1)
                  `(progn (gbsm83-bus-idle)
                          (when ,(cond-form o1) (setf (gbsm83-took cpu) 1) (branch-to (pop16)) (gbsm83-bus-idle)))
                  '(progn (branch-to (pop16)) (gbsm83-bus-idle))))
        (:reti '(progn (branch-to (pop16)) (gbsm83-bus-idle) (setf (gbsm83-ime cpu) 1 (gbsm83-eidelay cpu) 0)))
        (:rst `(progn (gbsm83-bus-idle) (push16 (gbsm83-npc cpu)) (branch-to ,(car o1))))
        (:push `(progn (gbsm83-bus-idle) (push16 (pair ,(reg-sym (opn o1))))))
        (:pop `(set-pair ,(reg-sym (opn o1)) (pop16)))
        (:di '(setf (gbsm83-ime cpu) 0 (gbsm83-eidelay cpu) 0))
        ;; EI starts IME's countdown only when none runs: an EI right after an EI does not put it back,
        ;; so IME is set after the second (mooneye-test-suite acceptance/ei_sequence)
        (:ei '(when (= (gbsm83-eidelay cpu) 0) (setf (gbsm83-eidelay cpu) 1)))
        ;; [PANDOCS] "halt": with IME clear and a request pending (GBSM83-IRQ-PENDING) the CPU does not
        ;; halt, and the byte after HALT is read twice
        (:halt '(if (and (= (gbsm83-ime cpu) 0) (/= (gbsm83-irq-pending) 0))
                    (setf (gbsm83-haltbug cpu) 1)
                    (setf (gbsm83-halt cpu) 1)))
        ;; STOP's second byte is read (the table's two bytes); the machine decides what follows (GBSM83-STOP)
        (:stop '(progn (next-byte) (gbsm83-stop cpu)))
        (:prefix '(gbsm83cb-execute cpu (next-byte)))
        (t (if (string= (subseq (symbol-name mnemonic) 0 (min 8 (length (symbol-name mnemonic)))) "ILLEGAL_")
               ;; [PANDOCS] "CPU Instruction Set": the unused opcodes lock the CPU up
               '(progn (setf (gbsm83-locked cpu) 1) (branch-to (insn-pc)))
               (error "GBSM83: no semantics for ~S" mnemonic)))))))

(defmacro define-gbsm83-opcodes ()
  (flet ((def (isa e prefix)
           (destructuring-bind (code mnemonic ops bytes cycles flags) e
             (declare (ignore bytes flags))
             (let ((name (intern (format nil "~A~A-~2,'0X" prefix (symbol-name mnemonic) code) :isa.gbsm83)))
               `(definsn ,isa ,name ,(format nil "~8,'0B" code)
                  (block gbsm83-sem
                    (setf (gbsm83-took cpu) 0)
                    ,(sem-form mnemonic ops)
                    ;; PREFIX counts its second opcode's cycles there (gbsm83cb's body)
                    ,@(unless (eq (mn mnemonic) :prefix)
                        `((setf (gbsm83-cycles cpu)
                                (wrap 64 (+ (gbsm83-cycles cpu)
                                            ,(if (second cycles) `(if (= (gbsm83-took cpu) 1) ,(first cycles) ,(second cycles))
                                                 (first cycles)))))))
                    0))))))
    `(progn ,@(mapcar (lambda (e) (def 'gbsm83 e "")) (gbsm83-entries))
            ,@(mapcar (lambda (e) (def 'gbsm83cb e "CB-")) (gbsm83-cb-entries)))))
