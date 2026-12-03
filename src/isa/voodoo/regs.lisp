;;;; regs.lisp - the Voodoo as an ISA: DEFISA, and the register tables of the specifications.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The instructions of the Voodoo are writes of its memory-mapped registers ([SST1] and
;;;; [V2SPEC] section 5): a write of fbzMode changes the pixel pipeline, a write of triangleCMD
;;;; draws. The register tables are generated from the specifications (gen/sst1.lisp,
;;;; gen/voodoo2.lisp, tools/vdgen):
;;;;
;;;;   (vd-register-table sst1 ("fbzMode" #x110 #x110 "20:0" "FBI" "R/W" "Yes / Yes" "...") ...)
;;;;   (vd-bit-table sst1 "5.19" "fbzMode Register" "" ((0 0 "Enable clipping ...") ...))
;;;;
;;;; and the build's model (model/<model>.lisp, :table) says which table is the build's:
;;;;
;;;;   (vd-reg-address "fbzMode")      ; #x110, a constant, for the build's model
;;;;   (vd-registers 'sst1)            ; every row of a table (compile time)
;;;;
;;;; A register address is a byte offset in the register space (the low 4 MiB of the 16 MiB the
;;;; card decodes, [SST1] 4): bits 21:14 the wrap (ignored), 13:10 the chip field, 9:2 the
;;;; register, 1:0 zero ([SST1] 5).

(in-package :isa.voodoo)

(defisa voodoo :width 32 :endian :little :state vd
  :doc "3dfx Voodoo Graphics and Voodoo2: memory-mapped register writes, [SST1] and [V2SPEC] section 5")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vd-tables* nil "((model row ...) ...): the register tables of the specifications")
  (defvar *vd-bit-tables* nil "((model section title label rows) ...): the bit tables of section 5")

  (defun vd-registers (model)
    "the rows of MODEL's register table: (name first last bits chip rw sync description [bits2])"
    (or (cdr (assoc (symbol-name model) *vd-tables* :key #'symbol-name :test #'string=))
        (error "no Voodoo register table for ~S" model)))

  (defun vd-bit-tables (model)
    "MODEL's bit tables: ((section title label rows) ...)"
    (mapcar #'cdr (remove-if-not (lambda (b) (string= (symbol-name (car b)) (symbol-name model))) *vd-bit-tables*)))

  (defun vd-find-register (model name &optional (errorp t))
    "the row of register NAME (a string or a symbol, case ignored) in MODEL's table"
    (or (find (string name) (vd-registers model) :key #'first :test #'string-equal)
        (and errorp (error "the ~(~A~) has no register ~A ([SST1]/[V2SPEC] section 5)" model name))))

  (defun vd-build-table ()
    "the register table of the build's model"
    (model-prop (isa-model 'voodoo) :table)))

(defmacro vd-register-table (model &rest rows)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *vd-tables* (cons '(,model ,@rows) (remove ',model *vd-tables* :key #'car)))
     ',model))

(defmacro vd-bit-table (model section title label rows)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *vd-bit-tables* (append *vd-bit-tables* (list '(,model ,section ,title ,label ,rows))))
     ',model))

(defmacro vd-reg-address (name)
  "the byte address of register NAME in the build's model's table: a constant"
  (second (vd-find-register (vd-build-table) name)))

(defmacro vd-reg-index (name)
  "register NAME's index (address / 4) in the build's model's table: a constant"
  (ash (second (vd-find-register (vd-build-table) name)) -2))

(defmacro vd-has-register (name)
  "does the build's model have register NAME? t or nil, a constant"
  (and (vd-find-register (vd-build-table) name nil) t))
