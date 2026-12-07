;;;; defgbsm83.lisp - the GBSM83's table (generated, gen/opcodes.lisp) and each opcode's semantics, made from it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; tools/gbsm83gen writes gen/opcodes.lisp from gbdev's table [GBOPCODES],
;;;; facts only, one line per opcode:
;;;;
;;;;   (defgbsm83op #x22 ld ((hl :mem :inc) (a)) :bytes 1 :cycles (8) :flags "----")
;;;;   (defgbsm83cb #x7C bit ((7) (h)) :bytes 2 :cycles (8) :flags "Z01-")
;;;;
;;;; DEFGBSM83OP and DEFGBSM83CB only record them. An opcode's semantics is its
;;;; mnemonic's (sem.lisp, DEFGBSM83SEM: what LD, ADD or BIT does, written
;;;; from [PANDOCS] "CPU Instruction Set") on its operands as the table
;;;; describes them; DEFINE-GBSM83-OPCODES makes a definsn of each of the 512
;;;; entries, named for its mnemonic and number (ld-22, bit-cb-7c). An operand
;;;; is read and written through the forms below, at macroexpansion time:
;;;;
;;;;   a b c d e h l          an 8-bit register
;;;;   af bc de hl sp         a pair; (x :mem) the byte at it, :inc/:dec HL moved after
;;;;   (c :mem)               the byte at #xFF00 + C; (a8 :mem) at #xFF00 + an immediate
;;;;   n8 e8 n16 a16          an immediate (e8 signed), read from the instruction's bytes
;;;;   (a16 :mem)             the byte at an immediate address
;;;;   nz z nc c              a condition (the first operand of JR, JP, CALL, RET)
;;;;   a number               a bit index (BIT, RES, SET) or RST's vector

(in-package :isa.gbsm83)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *gbsm83-entries* nil "((code mnemonic operands bytes cycles flags) ...), the last first")
  (defvar *gbsm83-cb-entries* nil "the same after #xCB")
  (defun gbsm83-entries () (reverse *gbsm83-entries*))
  (defun gbsm83-cb-entries () (reverse *gbsm83-cb-entries*))

  (defun opn (o) (string-downcase (if (consp o) (if (symbolp (car o)) (symbol-name (car o)) "") "")))
  (defun op-mem-p (o) (member :mem (cdr o)))

  (defun reg8-p (o) (and (not (op-mem-p o)) (member (opn o) '("a" "b" "c" "d" "e" "h" "l") :test #'string=)))
  (defun pair-p (o) (and (not (op-mem-p o)) (member (opn o) '("af" "bc" "de" "hl" "sp") :test #'string=)))
  (defun cond-p (o) (and (not (op-mem-p o)) (member (opn o) '("nz" "z" "nc" "c") :test #'string=)))

  (defun reg-sym (name) (intern (string-upcase name) :isa.gbsm83))

  (defun rd8 (o)
    "the form reading 8-bit operand O"
    (let ((n (opn o)))
      (cond ((reg8-p o) `(reg ,(reg-sym n)))
            ((string= n "n8") '(next-byte))
            ((and (string= n "c") (op-mem-p o)) '(mem 8 (+ #xFF00 (reg c))))
            ((and (string= n "a8") (op-mem-p o)) '(mem 8 (+ #xFF00 (next-byte))))
            ((and (string= n "a16") (op-mem-p o)) '(mem 8 (next-word)))
            ((op-mem-p o) `(mem-at-pair ,(reg-sym n) ,(cond ((member :inc o) 1) ((member :dec o) -1) (t 0))))
            (t (error "GBSM83: an 8-bit operand ~S" o)))))

  (defun wr8 (o v)
    "the form writing V to 8-bit operand O"
    (let ((n (opn o)))
      (cond ((reg8-p o) `(set-reg ,(reg-sym n) (wrap 8 ,v)))
            ((and (string= n "c") (op-mem-p o)) `(set-mem 8 (+ #xFF00 (reg c)) ,v))
            ((and (string= n "a8") (op-mem-p o)) `(set-mem 8 (+ #xFF00 (next-byte)) ,v))
            ((and (string= n "a16") (op-mem-p o)) `(set-mem 8 (next-word) ,v))
            ((op-mem-p o) `(set-mem-at-pair ,(reg-sym n) ,(cond ((member :inc o) 1) ((member :dec o) -1) (t 0)) ,v))
            (t (error "GBSM83: an 8-bit destination ~S" o)))))

  (defun rd16 (o)
    "the form reading 16-bit operand O"
    (let ((n (opn o)))
      (cond ((pair-p o) `(pair ,(reg-sym n)))
            ((member n '("n16" "a16") :test #'string=) '(next-word))
            (t (error "GBSM83: a 16-bit operand ~S" o)))))

  (defun cond-form (o)
    (let ((n (opn o)))
      (cond ((string= n "nz") '(= (reg-field f zf) 0)) ((string= n "z") '(= (reg-field f zf) 1))
            ((string= n "nc") '(= (reg-field f cf) 0)) (t '(= (reg-field f cf) 1))))))

(defmacro defgbsm83op (code mnemonic operands &key bytes cycles flags)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (list ,code ',mnemonic ',operands ,bytes ',cycles ,flags) *gbsm83-entries*)
     ',mnemonic))

(defmacro defgbsm83cb (code mnemonic operands &key bytes cycles flags)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (list ,code ',mnemonic ',operands ,bytes ',cycles ,flags) *gbsm83-cb-entries*)
     ',mnemonic))

;; a pair's value and its write (AF: F's low nybble reads 0)
(defmacro pair (p)
  (ecase (intern (symbol-name p) :keyword)
    (:af `(logior (ash (reg a) 8) (reg f)))
    (:bc `(logior (ash (reg b) 8) (reg c)))
    (:de `(logior (ash (reg d) 8) (reg e)))
    (:hl `(logior (ash (reg h) 8) (reg l)))
    (:sp `(reg sp))))
(defmacro set-pair (p v)
  (let ((x (gensym "V")))
    `(let ((,x (wrap 16 ,v)))
       ,(ecase (intern (symbol-name p) :keyword)
          (:af `(progn (set-reg a (ash ,x -8)) (set-reg f (logand ,x #xF0))))
          (:bc `(progn (set-reg b (ash ,x -8)) (set-reg c (logand ,x #xFF))))
          (:de `(progn (set-reg d (ash ,x -8)) (set-reg e (logand ,x #xFF))))
          (:hl `(progn (set-reg h (ash ,x -8)) (set-reg l (logand ,x #xFF))))
          (:sp `(set-reg sp ,x))))))

;; the byte at a pair, HL moved by STEP after the access ((HL+), (HL-))
(defmacro mem-at-pair (p step)
  (let ((v (gensym "V")))
    `(let ((,v (mem 8 (pair ,p))))
       ,@(unless (= step 0) `((set-pair ,p (+ (pair ,p) ,step))))
       ,v)))
(defmacro set-mem-at-pair (p step v)
  `(progn (set-mem 8 (pair ,p) ,v)
          ,@(unless (= step 0) `((set-pair ,p (+ (pair ,p) ,step))))))

;; a 16-bit immediate, low byte first
(defmacro next-word ()
  (let ((lo (gensym "LO")))
    `(let ((,lo (next-byte))) (logior ,lo (ash (next-byte) 8)))))

;; the flags an instruction writes, by name (Z N H C, each 0 or 1); the others kept
(defmacro set-flags (&key z n h c)
  `(set-reg-fields f ,@(when z `(zf ,z)) ,@(when n `(nf ,n)) ,@(when h `(hf ,h)) ,@(when c `(cf ,c))))

;; the stack: a byte at a time, high first on a push [PANDOCS] PUSH, POP
(defmacro push16 (v)
  (let ((x (gensym "V")))
    `(let ((,x (wrap 16 ,v)))
       (set-reg sp (wrap 16 (- (reg sp) 1))) (set-mem 8 (reg sp) (ash ,x -8))
       (set-reg sp (wrap 16 (- (reg sp) 1))) (set-mem 8 (reg sp) (logand ,x #xFF)))))
(defmacro pop16 ()
  (let ((lo (gensym "LO")) (hi (gensym "HI")))
    `(let ((,lo (mem 8 (reg sp))))
       (set-reg sp (wrap 16 (+ (reg sp) 1)))
       (let ((,hi (mem 8 (reg sp))))
         (set-reg sp (wrap 16 (+ (reg sp) 1)))
         (logior ,lo (ash ,hi 8))))))
