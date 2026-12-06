;;;; defgcdsp.lisp - the DSP's encodings (generated, gen/opcodes.lisp) and DEFGCDSP, an opcode's semantics on them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; tools/gcdspgen writes gen/opcodes.lisp from Duddie's manual [GCDSPUM],
;;;; facts only, one line per opcode and extended opcode:
;;;;
;;;;   (defgcdspenc add "0100110 d:1 ext:8" :ext 8 :syntax "ADD $acD, $ac(1-D)" :flags "X-XXXXXX")
;;;;   (defgcdspenc addi "0000001 d:1 00000000" :word2 i :syntax ... :flags ...)
;;;;   (defgcdspext l "01 d:3 0 s:2" :syntax "'L $(0x18+D), @$arS")
;;;;
;;;; DEFGCDSPENC and DEFGCDSPEXT only record them. The semantics name the opcode:
;;;;
;;;;   (defgcdsp add body)
;;;;
;;;; is (definsn gcdsp add "0100110 d:1 ext:8" ...), its body inside a block
;;;; GCDSP-SEM that a refusal leaves. An opcode with :word2 has that field
;;;; bound to its second word, read before the body (NEXT-WORD). An opcode
;;;; with :ext runs its extended opcode first, which sees the registers as
;;;; they were and leaves its register writes pending, then its own body,
;;;; then the pending writes (ext.lisp) [GCDSPUM] 4.? "Extended opcodes".
;;;; An extended opcode's semantics:
;;;;
;;;;   (defgcdspx l body)
;;;;
;;;; is (definsn gcdspx l "01 d:3 0 s:2" ...) on the low byte.

(in-package :isa.gcdsp)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *gcdsp-encodings* nil "((name encoding ext word2 syntax flags) ...), the last defined first")
  (defvar *gcdsp-ext-encodings* nil "((name encoding syntax) ...), the last defined first")

  (defun gcdsp-encoding-entry (name)
    (or (assoc name *gcdsp-encodings*)
        (error "no GameCube DSP opcode ~S in src/isa/gcdsp/gen/opcodes.lisp" name)))

  (defun gcdsp-encodings ()
    "every opcode read: ((name encoding ext word2 syntax flags) ...) in the manual's order"
    (reverse *gcdsp-encodings*))

  (defun gcdsp-ext-encodings ()
    "every extended opcode read: ((name encoding syntax) ...) in the manual's order"
    (reverse *gcdsp-ext-encodings*)))

(defmacro defgcdspenc (name encoding &key ext word2 syntax flags)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *gcdsp-encodings* (cons (list ',name ,encoding ,ext ',word2 ,syntax ,flags)
                                   (remove ',name *gcdsp-encodings* :key #'first)))
     ',name))

(defmacro defgcdspext (name encoding &key syntax)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *gcdsp-ext-encodings* (cons (list ',name ,encoding ,syntax)
                                       (remove ',name *gcdsp-ext-encodings* :key #'first)))
     ',name))

(defmacro defgcdsp (name &rest options-and-body)
  (let ((opts nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body))) do (push (pop body) opts))
    (destructuring-bind (n encoding ext word2 syntax flags) (gcdsp-encoding-entry name)
      (declare (ignore n flags))
      (let* ((inner (if word2
                        `((let ((,word2 (next-word)))
                            (declare (type (unsigned-byte 16) ,word2))
                            ,@body))
                        body))
             (sem (if ext
                      `((ext-begin ext) ,@inner (gcdsp-ext-apply cpu))
                      inner)))
        `(definsn gcdsp ,name ,encoding (:doc ,syntax) ,@(nreverse opts)
           (block gcdsp-sem ,@sem 0))))))

(defmacro defgcdspx (name &rest options-and-body)
  (let ((e (or (assoc name *gcdsp-ext-encodings*)
               (error "no GameCube DSP extended opcode ~S in src/isa/gcdsp/gen/opcodes.lisp" name)))
        (opts nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body))) do (push (pop body) opts))
    `(definsn gcdspx ,name ,(second e) (:doc ,(third e)) ,@(nreverse opts)
       (block gcdsp-sem ,@body 0))))
