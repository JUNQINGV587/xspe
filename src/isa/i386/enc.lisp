;;;; enc.lisp - the IA-32 emitter and decoder (32-bit mode), from the forms' encoding words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encoding word of a form is src/isa/x86's (defx86.lisp: prefixes, map,
;;;; opcode, ModRM, immediates); 32-bit mode reads it with its own rules
;;;; ([SDM] Vol. 2A, 2.1-2.2): there is no REX prefix (40H-4FH are INC and
;;;; DEC), registers are 0-7, a byte register 4-7 is AH..BH, and ModRM's
;;;; mod 00 r/m 101 (and a SIB base 101 with mod 00) is a 32-bit displacement
;;;; alone (64-bit mode's RIP-relative). (define-i386-tables) after the forms
;;;; makes *I386-ENC*, every form's word by its index.
;;;;
;;;;   (i386-emit buf pos form reg rm imm)                     -> the position after
;;;;   (i386-emit-mem buf pos form reg base index scale disp imm)
;;;;   (i386-decode buf pos insn)                              -> the form, or -1
;;;;
;;;; FORM is (i386-form-index name), a constant that only a form of the
;;;; build's model has (defi386.lisp). EMIT-MEM's BASE 0-7, or 8 for none (a
;;;; displacement alone); INDEX 0-7 but 4, or 8 for none.

(in-package :isa.i386)

(defmacro i386e (field word)
  (destructuring-bind (width pos) (isa.x86:x86-enc-field (intern (symbol-name field) :isa.x86))
    `(ldb (byte ,width ,pos) ,word)))

(defmacro define-i386-tables ()
  (let ((forms (i386-form-list)))
    `(progn
       (declaim (type (simple-array (unsigned-byte 64) (,(length forms))) *i386-enc*))
       (defparameter *i386-enc*
         (make-array ,(length forms) :element-type '(unsigned-byte 64)
                                     :initial-contents ',(mapcar #'x86f-enc forms)))
       (defconstant +i386-forms+ ,(length forms)))))

(defstruct (i386-insn (:conc-name i386i-))
  (form 0 :type (signed-byte 32))
  (reg 0 :type u8) (rm 0 :type u8)
  (mem 0 :type u1) (base 0 :type u8) (index 0 :type u8) (scale 1 :type u8) (disp 0 :type (signed-byte 32))
  (imm 0 :type u64) (len 0 :type u8))

(defun i386-put (buf pos n v)
  "writes the N low bytes of V at POS, little-endian; the position after"
  (declare (type u32 pos) (type u8 n) (type u64 v))
  (dotimes (i n)
    (declare (type u8 i))
    (setf (aref buf (+ pos i)) (ldb (byte 8 (* 8 i)) v)))
  (+ pos n))

;; the legacy prefixes and the opcode map's escape of form E
(defun i386-emit-head (buf pos e)
  (declare (type u64 e) (type u32 pos))
  (let ((p pos) (map (i386e map e)))
    (declare (type u32 p))
    (when (= (i386e p66 e) 1) (setf (aref buf p) #x66) (setq p (+ p 1)))
    (unless (= (i386e rep e) 0)
      (setf (aref buf p) (if (= (i386e rep e) 1) #xF3 #xF2))
      (setq p (+ p 1)))
    (unless (= map 0)
      (setf (aref buf p) #x0F)
      (setq p (+ p 1))
      (unless (= map 1)
        (setf (aref buf p) (if (= map 2) #x38 #x3A))
        (setq p (+ p 1))))
    p))

;; the ModRM's reg field: the register, or the opcode's digit
(defun i386-modrm-reg (e reg)
  (declare (type u64 e))
  (if (= (i386e modrm e) 9) (logand reg 7) (- (i386e modrm e) 1)))

(defun i386-emit-tail (buf pos e imm)
  (declare (type u64 e) (type u32 pos) (type u64 imm))
  (let ((p (i386-put buf pos (i386e imm e) imm)))
    (declare (type u32 p))
    (i386-put buf p (i386e imm2 e) (ash imm -32))))

(defun i386-emit (buf pos form reg rm imm)
  "form FORM with a register r/m: the position after its bytes"
  (declare (type u32 pos form) (type u3 reg rm) (type u64 imm))
  (let* ((e (aref *i386-enc* form))
         (p (i386-emit-head buf pos e)))
    (declare (type u32 p))
    (if (= (i386e plusr e) 1)
        (progn (setf (aref buf p) (logior (i386e opc e) rm)) (setq p (+ p 1)))
        (progn (setf (aref buf p) (i386e opc e)) (setq p (+ p 1))))
    (cond ((>= (i386e extra e) 256)
           (setf (aref buf p) (- (i386e extra e) 256))
           (setq p (+ p 1)))
          ((/= (i386e modrm e) 0)
           (setf (aref buf p) (logior #xC0 (ash (i386-modrm-reg e reg) 3) rm))
           (setq p (+ p 1))))
    (i386-emit-tail buf p e imm)))

(defun i386-emit-mem (buf pos form reg base index scale disp imm)
  "form FORM with a memory r/m [base + index * scale + disp]: the position after"
  (declare (type u32 pos form) (type u3 reg) (type u4 base index scale) (type (signed-byte 32) disp)
           (type u64 imm))
  (let* ((e (aref *i386-enc* form))
         (p (i386-emit-head buf pos e))
         (r (i386-modrm-reg e reg))
         (nobase (= base 8))
         (noindex (= index 8))
         ;; no base: a SIB with base 101 and mod 00 under an index, else mod 00 r/m 101
         (dispsize (cond (nobase 4)
                         ((and (= disp 0) (/= base 5)) 0)
                         ((and (>= disp -128) (< disp 128)) 1)
                         (t 4)))
         (mod (cond (nobase 0) ((= dispsize 0) 0) ((= dispsize 1) 1) (t 2)))
         (sib (or (not noindex) (= base 4))))
    (declare (type u32 p))
    (setf (aref buf p) (i386e opc e))
    (setq p (+ p 1))
    (setf (aref buf p) (logior (ash mod 6) (ash r 3) (cond (sib 4) (nobase 5) (t base))))
    (setq p (+ p 1))
    (when sib
      (setf (aref buf p) (logior (ash (case scale (1 0) (2 1) (4 2) (t 3)) 6)
                                 (ash (if noindex 4 index) 3)
                                 (if nobase 5 base)))
      (setq p (+ p 1)))
    (setq p (i386-put buf p dispsize (wrap 32 disp)))
    (i386-emit-tail buf p e imm)))

(defun i386-read (buf pos n)
  "the N bytes at POS, little-endian"
  (declare (type u32 pos) (type u8 n))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (i n)
      (declare (type u8 i))
      (setq v (logior v (ash (aref buf (+ pos i)) (* 8 i)))))
    v))

;; does form E match the decoded prefixes, the map, opcode byte OPC and ModRM byte?
(defun i386-match-p (e p66 rep map opc modrm)
  (declare (type u64 e))
  (and (= (i386e vex e) 0)
       (= (i386e map e) map)
       (if (= (i386e plusr e) 1) (= (i386e opc e) (logand opc #xF8)) (= (i386e opc e) opc))
       (= (i386e p66 e) p66) (= (i386e rep e) rep) (= (i386e rexw e) 0)
       (cond ((>= (i386e extra e) 256) (= (- (i386e extra e) 256) modrm))
             ((= (i386e modrm e) 0) t)
             (t (and (or (= (i386e modrm e) 9) (= (- (i386e modrm e) 1) (ldb (byte 3 3) modrm)))
                     (or (= (i386e rmmem e) 0) (/= (ldb (byte 2 6) modrm) 3))
                     (or (= (i386e rmreg e) 0) (= (ldb (byte 2 6) modrm) 3)))))))

(defun i386-decode (buf pos insn)
  "the form of the instruction at POS (-1 for none); its operands into INSN. Base and index 8: none."
  (declare (type i386-insn insn) (type u32 pos))
  (let ((p pos) (p66 0) (rep 0) (map 0) (form -1))
    (declare (type u32 p) (type (signed-byte 32) form))
    (loop while (let ((b (aref buf p))) (or (= b #x66) (= b #xF2) (= b #xF3)))
          do (case (aref buf p) (#x66 (setq p66 1)) (#xF3 (setq rep 1)) (t (setq rep 2)))
             (setq p (+ p 1)))
    (when (= (aref buf p) #x0F)
      (setq map 1 p (+ p 1))
      (when (or (= (aref buf p) #x38) (= (aref buf p) #x3A))
        (setq map (if (= (aref buf p) #x38) 2 3) p (+ p 1))))
    (let ((opc (aref buf p)) (modrm (aref buf (+ p 1))))
      (dotimes (i +i386-forms+)
        (when (and (< form 0) (i386-match-p (aref *i386-enc* i) p66 rep map opc modrm))
          (setq form i)))
      (when (>= form 0)
        (let ((e (aref *i386-enc* form)))
          (setq p (+ p 1))
          (setf (i386i-form insn) form (i386i-mem insn) 0 (i386i-reg insn) 0)
          (cond ((= (i386e plusr e) 1) (setf (i386i-rm insn) (logand opc 7)))
                ((>= (i386e extra e) 256) (setq p (+ p 1)))
                ((/= (i386e modrm e) 0)
                 (let ((mod (ldb (byte 2 6) modrm)) (rm (ldb (byte 3 0) modrm)))
                   (setf (i386i-reg insn) (ldb (byte 3 3) modrm))
                   (setq p (+ p 1))
                   (if (= mod 3)
                       (setf (i386i-rm insn) rm)
                       (let ((base rm) (index 8) (scale 1) (dispsize (case mod (1 1) (2 4) (t 0))))
                         (setf (i386i-mem insn) 1)
                         (when (= rm 4)
                           (let ((sib (aref buf p)))
                             (setq p (+ p 1)
                                   scale (ash 1 (ldb (byte 2 6) sib))
                                   index (ldb (byte 3 3) sib)
                                   base (ldb (byte 3 0) sib))
                             (when (= index 4) (setq index 8))
                             (when (and (= mod 0) (= base 5)) (setq dispsize 4 base 8))))
                         (when (and (= mod 0) (= rm 5)) (setq base 8 dispsize 4))
                         (setf (i386i-base insn) base (i386i-index insn) index (i386i-scale insn) scale
                               (i386i-disp insn) (if (= dispsize 1)
                                                     (sext 8 (i386-read buf p 1))
                                                     (sext 32 (i386-read buf p dispsize))))
                         (setq p (+ p dispsize)))))))
          (setf (i386i-imm insn) (logior (i386-read buf p (i386e imm e))
                                         (ash (i386-read buf (+ p (i386e imm e)) (i386e imm2 e)) 32)))
          (setq p (+ p (i386e imm e) (i386e imm2 e)))
          (setf (i386i-len insn) (- p pos)))))
    form))
