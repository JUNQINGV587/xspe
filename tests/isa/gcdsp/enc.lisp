;; The GameCube DSP's encodings (src/isa/gcdsp/gen, from Duddie's manual): the table's size, each
;; opcode decoded to itself or to a more specific one, the extended opcodes covering every low byte,
;; the opcodes of two words, and the words no opcode has.
(in-package :isa.gcdsp)

(defvar *fails* 0)
(defun check (what ok)
  (format t "~48A ~:[WRONG~;ok~]~%" what ok)
  (unless ok (incf *fails*)))

(defun insn-of (isa index) (nth index (core::isa-insn-list isa)))

;; every word of each opcode's encoding (its fields 0, then all ones) decodes to it or to an opcode
;; whose fixed bits include its own (CALL inside CALLcc's cc = 15)
(defun decodes-within (isa i word)
  (let ((j (if (eq isa 'gcdsp) (gcdsp-decode word) (gcdspx-decode word))))
    (and (>= j 0)
         (let ((k (insn-of isa j)))
           (and (= (logand word (core::insn-mask k)) (core::insn-match k))
                (or (eq k i) (= (logand (core::insn-mask k) (core::insn-mask i)) (core::insn-mask i))))))))

(defun all-ones (i)
  (let ((w (core::insn-match i)))
    (dolist (f (core::insn-fields i) w) (setq w (dpb -1 (byte (third f) (second f)) w)))))

(check "131 opcodes in the table" (= (length (gcdsp-encodings)) 131))
(check "25 extended opcodes in the table" (= (length (gcdsp-ext-encodings)) 25))
(check "each opcode has semantics" (= (length (core::isa-insn-list 'gcdsp)) 131))
(check "each opcode decodes to itself or a narrower one"
       (every (lambda (i) (and (decodes-within 'gcdsp i (core::insn-match i)) (decodes-within 'gcdsp i (all-ones i))))
              (core::isa-insn-list 'gcdsp)))
(check "each extended opcode decodes to itself or a narrower one"
       (every (lambda (i) (and (decodes-within 'gcdspx i (core::insn-match i)) (decodes-within 'gcdspx i (all-ones i))))
              (core::isa-insn-list 'gcdspx)))
(check "every low byte is an extended opcode" (loop for b below 256 always (>= (gcdspx-decode b) 0)))
(check "the extendable opcodes: 59 with 8 bits, 11 with 7"
       (and (= (count 8 (gcdsp-encodings) :key #'third) 59) (= (count 7 (gcdsp-encodings) :key #'third) 11)))
(check "an extendable opcode's first nybble is 3 or more"
       (every (lambda (e) (or (null (third e)) (>= (ash (core::insn-match (core::find-insn 'gcdsp (first e))) -12) 3)))
              (gcdsp-encodings)))

;; the opcodes of two words, and GCDSP-LENGTH on them
(let ((two (remove nil (gcdsp-encodings) :key #'fourth)))
  (format t "two-word opcodes: ~{~(~A~)~^ ~}~%" (mapcar #'first two))
  (check "GCDSP-LENGTH is 2 for each, 1 for the others"
         (every (lambda (e) (= (gcdsp-length (core::insn-match (core::find-insn 'gcdsp (first e))))
                               (if (fourth e) 2 1)))
                (gcdsp-encodings))))

;; the words no opcode has: refused when run
(let ((none 0))
  (dotimes (w 65536) (when (< (gcdsp-decode w) 0) (incf none)))
  (format t "words no opcode has: ~D of 65536~%" none))

;; the assembler: an opcode, an extended opcode, a second word, a label
(let ((p (gcdsp-assemble '(top (lri :d 30 :i #x1234) (inc :d 0 :x (l :d 4 :s 0)) (jmp :a top)) #x10)))
  (format t "assembled: ~{~4,'0X~^ ~}~%" p)
  (check "the assembler's words" (equal p '(#x009E #x1234 #x7660 #x029F #x0010))))

(format t "~D wrong~%" *fails*)
(unless (= *fails* 0) (error "the GameCube DSP's encodings differ from the manual's"))
