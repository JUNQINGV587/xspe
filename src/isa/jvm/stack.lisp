;;;; stack.lisp - the JVM's constants, loads, stores, operand stack instructions and iinc.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21] 6.5, each instruction's page. A float or a double is its IEEE
;;;; 754 bit pattern on the stack and in the locals ([JVMS21] 2.3.2, docs/float.md):
;;;; fconst_1 pushes #x3F800000. A long or a double is a u64 over two slots
;;;; (defjvm.lisp). The stack instructions of [JVMS21] 6.5.pop .. swap move
;;;; slots whatever their values are: the forms that the specification
;;;; tells apart by category ("Form 1" of dup2: two category-1 values;
;;;; "Form 2": one category-2 value) are the same move of slots.

(in-package :isa.jvm)

;;; constants
(defjvm aconst_null () 0)                         ; null is 0 (state.lisp)
(defjvm iconst_m1 () #xFFFFFFFF)
(defjvm-n "ICONST_~D" (0 1 2 3 4 5) n () n)
(defjvm lconst_0 () 0)
(defjvm lconst_1 () 1)
(defjvm fconst_0 () #x00000000)                   ; +0.0f
(defjvm fconst_1 () #x3F800000)                   ; 1.0f
(defjvm fconst_2 () #x40000000)                   ; 2.0f
(defjvm dconst_0 () #x0000000000000000)           ; +0.0
(defjvm dconst_1 () #x3FF0000000000000)           ; 1.0
;; "The immediate byte is sign-extended to an int value" [JVMS21] 6.5.bipush
(defjvm bipush () (wrap 32 (sext 8 value)))
(defjvm sipush () (wrap 32 (sext 16 value)))

;;; loads: the local's slots, pushed [JVMS21] 6.5.iload ...
(defjvm iload () (:wide) (local index))
(defjvm fload () (:wide) (local index))
(defjvm aload () (:wide) (local index))
(defjvm lload () (:wide) (local-u64 index))
(defjvm dload () (:wide) (local-u64 index))
(defjvm-n "ILOAD_~D" (0 1 2 3) n () (local n))
(defjvm-n "FLOAD_~D" (0 1 2 3) n () (local n))
(defjvm-n "ALOAD_~D" (0 1 2 3) n () (local n))
(defjvm-n "LLOAD_~D" (0 1 2 3) n () (local-u64 n))
(defjvm-n "DLOAD_~D" (0 1 2 3) n () (local-u64 n))

;;; stores: popped into the local [JVMS21] 6.5.istore ...; astore takes a
;;; reference or a returnAddress (jsr's)
(defjvm istore (v) (:wide) (set-local index v))
(defjvm fstore (v) (:wide) (set-local index v))
(defjvm astore (v) (:wide) (set-local index v))
(defjvm lstore (v) (:wide) (set-local-u64 index v))
(defjvm dstore (v) (:wide) (set-local-u64 index v))
(defjvm-n "ISTORE_~D" (0 1 2 3) n (v) (set-local n v))
(defjvm-n "FSTORE_~D" (0 1 2 3) n (v) (set-local n v))
(defjvm-n "ASTORE_~D" (0 1 2 3) n (v) (set-local n v))
(defjvm-n "LSTORE_~D" (0 1 2 3) n (v) (set-local-u64 n v))
(defjvm-n "DSTORE_~D" (0 1 2 3) n (v) (set-local-u64 n v))

;;; the operand stack: slots, the deepest named first; [JVMS21] writes
;;; the top as value1
(defjvm nop () nil)
(defjvm pop (v1) nil)
(defjvm pop2 (v2 v1) nil)
(defjvm dup (v1) (push-slots v1 v1))
(defjvm dup_x1 (v2 v1) (push-slots v1 v2 v1))
(defjvm dup_x2 (v3 v2 v1) (push-slots v1 v3 v2 v1))
(defjvm dup2 (v2 v1) (push-slots v2 v1 v2 v1))
(defjvm dup2_x1 (v3 v2 v1) (push-slots v2 v1 v3 v2 v1))
(defjvm dup2_x2 (v4 v3 v2 v1) (push-slots v2 v1 v4 v3 v2 v1))
(defjvm swap (v2 v1) (push-slots v1 v2))

;;; iinc: "the local variable at index is incremented by const", const a
;;; signed byte [JVMS21] 6.5.iinc; wide's is a signed 16-bit constant
(defjvm iinc () (set-local index (wrap 32 (+ (local index) (sext 8 const)))))
(defjvm (iinc :wide) () (set-local index (wrap 32 (+ (local index) (sext 16 const)))))
