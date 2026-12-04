;;;; defalpha.lisp - Alpha encodings (generated, gen/opcodes.lisp) and DEFALPHA, an instruction's semantics instantiated per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from GNU binutils' opcode table (opcodes/alpha-opc.c
;;;; [BINUTILS]) through tools/alphagen, one line per encoding:
;;;;
;;;;   (defalphaenc addl.i "010000 ra:5 lit:8 1 0000000 rc:5" :in (:ev4 ...)
;;;;     :ext :base :syntax "addl Ra,#lit,Rc")
;;;;
;;;; DEFALPHAENC only records it. The semantics name the instruction:
;;;;
;;;;   (defalpha ldq (:doc "Load Quadword") body)
;;;;
;;;; is (definsn ev4 ldq "..." ...) and the same for every model whose table
;;;; has it, each body resolved for its model, inside a block ALPHA-SEM that
;;;; a raise leaves. Two families of encodings have one body each:
;;;;
;;;;   (defopr addl (b) body)   the operate format's register form ADDL,
;;;;                            with B the value of Rb, and its literal form
;;;;                            ADDL.I, with B the 8-bit literal zero-extended
;;;;                            [AAH] 3.3.3 *(unverified)*; a form the table
;;;;                            lacks is not defined
;;;;   (deffp addt body)        every encoding named ADDT or ADDT/qualifiers
;;;;                            (addt/c, addt/sui ...), each with its
;;;;                            qualifiers as a constant of its body
;;;;
;;;; The qualifiers are fields of the floating-point operate format's
;;;; function (bits 15-5) [AAH] 4.7.9 *(unverified)*, read from each
;;;; encoding's fixed bits. deffp puts them in the body where it says %q,
;;;; as the list (:q rnd s i u), and a macro that takes them as its Q reads
;;;; each when it expands, a constant:
;;;;
;;;;   (q-rnd q)   bits 12-11: 0 chopped (/C), 1 minus infinity (/M), 2
;;;;               normal, 3 dynamic (/D, FPCR.DYN)
;;;;   (q-s q)     bit 15: software completion (/S)
;;;;   (q-i q)     bit 14: inexact enable (/I)
;;;;   (q-u q)     bit 13: underflow enable (/U), or integer overflow enable
;;;;               (/V) in the conversions to an integer
;;;;
;;;; A data argument and not a MACROLET around the body: isel reads a body
;;;; by expanding this description's macros with no environment
;;;; (src/isel/match.lisp, CANON), so a macro must not need one.

(in-package :isa.alpha)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *alpha-encodings* nil "((name encoding models ext syntax also) ...), the last defined first")

  (defun alpha-encoding-entry (name m)
    "the table entry of instruction NAME in model M (a keyword), or nil"
    (find-if (lambda (e) (and (eq (first e) name) (member m (third e)))) *alpha-encodings*))

  (defun alpha-encoding (name m)
    "the encoding string of NAME in model M, or nil"
    (second (alpha-encoding-entry name m)))

  (defun alpha-encodings (&optional m)
    "every encoding read (of model M): ((name encoding models ext syntax also) ...) in order"
    (remove-if-not (lambda (e) (or (null m) (member m (third e)))) (reverse *alpha-encodings*)))

  (defun alpha-match (encoding)
    "the fixed bits of ENCODING, a 32-bit word"
    (nth-value 1 (parse-encoding encoding 32)))

  (defun alpha-family (base)
    "the encodings named BASE or BASE/qualifiers, as names"
    (let ((b (symbol-name base)))
      (remove-duplicates
       (loop for e in (alpha-encodings)
             for n = (symbol-name (first e))
             when (or (string= n b)
                      (and (> (length n) (length b)) (string= n b :end1 (length b))
                           (char= (char n (length b)) #\/)))
               collect (first e))))))

(defmacro defalphaenc (name encoding &key in ext syntax also)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *alpha-encodings*
           (cons (list ',name ,encoding ',in ',ext ,syntax ',also)
                 (remove-if (lambda (e) (and (eq (first e) ',name) (equal (third e) ',in)))
                            *alpha-encodings*)))
     ',name))

(defmacro defalpha (name &rest options-and-body)
  (let ((opts nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (push (pop body) opts))
    (setq opts (nreverse opts))
    (unless (find name *alpha-encodings* :key #'first)
      (error "DEFALPHA ~S: no such encoding in gen/opcodes.lisp" name))
    ;; :shadow-end t: the instruction ends a trap shadow (state.lisp): a
    ;; trap held in it is taken before the instruction runs. Then the
    ;; cycle counter's count (lat.lisp), then the body.
    (let ((ends (second (assoc :shadow-end opts))))
      (setq opts (remove :shadow-end opts :key #'first))
      `(progn
         ,@(loop for m in (alpha-models)
                 for e = (alpha-encoding-entry name m)
                 when e
                   collect `(definsn ,(alpha-model-isa m) ,name ,(second e) ,@opts
                              (block alpha-sem ,@(when ends '((shadow-end)))
                                (count-cycles ,m ,name) ,@body 0)))
         ',name))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun alpha-lit-name (name)
    (intern (concatenate 'string (symbol-name name) ".I") :isa.alpha)))

(defmacro defopr (name (b) &rest options-and-body)
  (let ((opts nil) (body options-and-body) (lit (alpha-lit-name name)))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (push (pop body) opts))
    (setq opts (nreverse opts))
    `(progn
       ,@(when (find name *alpha-encodings* :key #'first)
           `((defalpha ,name ,@opts (let ((,b (reg r rb))) ,@body))))
       ,@(when (find lit *alpha-encodings* :key #'first)
           `((defalpha ,lit ,@opts (let ((,b lit)) ,@body))))
       ',name)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun qual-rnd (q) (second q))
  (defun qual-s (q) (third q))
  (defun qual-i (q) (fourth q))
  (defun qual-u (q) (fifth q)))

(defmacro q-rnd (q) (qual-rnd q))
(defmacro q-s (q) (qual-s q))
(defmacro q-i (q) (qual-i q))
(defmacro q-u (q) (qual-u q))

(defmacro deffp (base &rest options-and-body)
  (let ((names (alpha-family base)) (opts nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (push (pop body) opts))
    (setq opts (nreverse opts))
    (unless names
      (error "DEFFP ~S: no such encoding in gen/opcodes.lisp" base))
    `(progn
       ,@(mapcar (lambda (n)
                   (let ((w (alpha-match (second (find n *alpha-encodings* :key #'first)))))
                     `(defalpha ,n ,@opts
                        ,@(subst (list :q (ldb (byte 2 11) w) (ldb (byte 1 15) w)
                                       (ldb (byte 1 14) w) (ldb (byte 1 13) w))
                                 '%q body))))
                 names)
       ',base)))
