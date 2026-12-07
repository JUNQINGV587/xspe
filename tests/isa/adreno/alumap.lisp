;;;; alumap.lisp - how Mesa's ir3 compiler writes each NIR operation in ir3 instructions, and those run through alu.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; *ALU-MAP* is ir3_compiler_nir.c's emit_alu and create_cov ([MESAFD]) as data: (NIR-OPERATION KIND
;;;; EXPRESSION), the expression over the operation's operands s0, s1, s2:
;;;;
;;;;   (i "add.f" A B [:sat] [:cond C] [:sign S] [:pack P])
;;;;                                      the instruction at the operation's width (i16, i32: at that width);
;;;;                                      an operand (:fneg A), (:fabs A), (:sneg A), (:sabs A), (:bnot A)
;;;;                                      carries that modifier
;;;;   (cov "f32" "f16" A [:round R])     a conversion (the #type names; ROUND the #round value)
;;;;   (pick A32 A16)                     A32 where the operation's width is 32, A16 where it is 16
;;;;
;;;; The width is NIR's bit size of the operation's unsized operands (a conversion's: its source's; a
;;;; boolean's: 1). KIND says how its result is compared with another's (tests/isa/adreno/alujudge.lisp):
;;;; :int (the bits), :f32, :f16 or :f (a float of that width or of the operation's: a NaN is any NaN),
;;;; :fn32, :fn16, :fn (a function: within two units in the last place).
;;;; Mesa writes some operations in more than one way (a shared destination, whose scalar ALU has no mad,
;;;; sad or madsh; the dot products by what the chip has): (ALU-WAYS) is every way of the model, each a map.
;;;; (ALU-FUNCTION op width map) is the function of (s0 s1 s2) the expression makes from alu.lisp's forms.

(in-package :isa.adreno)

(defparameter *alu-map*
  '(;; floats
    ("fadd" :f (i "add.f" s0 s1))
    ("fsub" :f (i "add.f" s0 (:fneg s1)))
    ("fmul" :f (i "mul.f" s0 s1))
    ("fmin" :f (i "min.f" s0 s1))
    ("fmax" :f (i "max.f" s0 s1))
    ("fmad" :f (pick (i "mad.f32" s0 s1 s2) (i "mad.f16" s0 s1 s2)))
    ("flt" :int (i "cmps.f" s0 s1 :cond 0))
    ("fge" :int (i "cmps.f" s0 s1 :cond 3))
    ("feq" :int (i "cmps.f" s0 s1 :cond 4))
    ("fneu" :int (i "cmps.f" s0 s1 :cond 5))
    ("fneg" :f (i "absneg.f" (:fneg s0)))
    ("fabs" :f (i "absneg.f" (:fabs s0)))
    ("fsat" :f (i "max.f" s0 s0 :sat))
    ("fceil" :f (i "ceil.f" s0))
    ("ffloor" :f (i "floor.f" s0))
    ("ftrunc" :f (i "trunc.f" s0))
    ("fround_even" :f (i "rndne.f" s0))
    ("fsign" :f (i "sign.f" s0))
    ("fsin" :fn (i "sin" s0))
    ("fcos" :fn (i "cos" s0))
    ("frsq" :fn (pick (i "rsq" s0) (i "hrsq" s0)))
    ("frcp" :fn (i "rcp" s0))
    ("flog2" :fn (pick (i "log2" s0) (i "hlog2" s0)))
    ("fexp2" :fn (pick (i "exp2" s0) (i "hexp2" s0)))
    ("fsqrt" :fn (i "sqrt" s0))
    ;; integers
    ("iabs" :int (i "absneg.s" (:sabs s0)))
    ("ineg" :int (i "absneg.s" (:sneg s0)))
    ("inot" :int (i "not.b" s0))
    ("iadd" :int (i "add.u" s0 s1))
    ("isub" :int (i "sub.u" s0 s1))
    ("iand" :int (i "and.b" s0 s1))
    ("ior" :int (i "or.b" s0 s1))
    ("ixor" :int (i "xor.b" s0 s1))
    ("imax" :int (i "max.s" s0 s1))
    ("umax" :int (i "max.u" s0 s1))
    ("imin" :int (i "min.s" s0 s1))
    ("umin" :int (i "min.u" s0 s1))
    ("ilt" :int (i "cmps.s" s0 s1 :cond 0))
    ("ige" :int (i "cmps.s" s0 s1 :cond 3))
    ("ieq" :int (i "cmps.s" s0 s1 :cond 4))
    ("ine" :int (i "cmps.s" s0 s1 :cond 5))
    ("ult" :int (i "cmps.u" s0 s1 :cond 0))
    ("uge" :int (i "cmps.u" s0 s1 :cond 3))
    ("uadd_sat" :int (i "add.u" s0 s1 :sat))
    ("iadd_sat" :int (i "add.s" s0 s1 :sat))
    ("usub_sat" :int (i "sub.u" s0 s1 :sat))
    ("isub_sat" :int (i "sub.s" s0 s1 :sat))
    ;; resize_shift_amount: NIR's 32-bit amount narrowed to a half operand's width
    ("ishl" :int (i "shl.b" s0 (pick s1 (cov "u32" "u16" s1))))
    ("ishr" :int (i "ashr.b" s0 (pick s1 (cov "u32" "u16" s1))))
    ("ushr" :int (i "shr.b" s0 (pick s1 (cov "u32" "u16" s1))))
    ("bitnz" :int (i "getbit.b" s0 (pick s1 (cov "u32" "u16" s1))))
    ("bitz" :int (i "getbit.b" (:bnot s0) (pick s1 (cov "u32" "u16" s1))))
    ("umul_16x16" :int (i "mull.u" s0 s1))
    ("imul24" :int (i "mul.s24" s0 s1))
    ("umul24" :int (i "mul.u24" s0 s1))
    ("imul" :int (i "mul.s24" s0 s1))
    ("bfm" :int (i "mgen.b" s0 s1))
    ;; a 32-bit count 16 bits at a time, "on a5xx+a6xx"
    ("bit_count" :int (pick (cov "u16" "u32"
                                 (i16 "add.s" (i16 "cbits.b" (cov "u32" "u16" (i "shr.b" s0 16)))
                                      (i16 "cbits.b" (cov "u32" "u16" s0))))
                            (i "cbits.b" s0)))
    ("ufind_msb_rev" :int (i "clz.b" s0))
    ("ifind_msb_rev" :int (i "clz.s" s0))
    ("find_lsb" :int (i "clz.b" (i "bfrev.b" s0)))
    ("bitfield_reverse" :int (i "bfrev.b" s0))
    ("iadd3" :int (pick (i "sad.s32" s0 s1 s2) (i "sad.s16" s0 s1 s2)))
    ("imad24_ir3" :int (i "mad.s24" s0 s1 s2))
    ("imadsh_mix16" :int (i "madsh.m16" s0 s1 s2))
    ("bcsel" :int (pick (i "sel.b32" s1 s0 s2) (i "sel.b16" s1 s0 s2)))
    ("icsel_eqz" :int (pick (i "sel.b32" s2 s0 s1) (i "sel.b16" s2 s0 s1)))
    ("shrm_ir3" :int (i "shrm" (pick s1 (cov "u32" "u16" s1)) s0 s2))
    ("shlm_ir3" :int (i "shlm" (pick s1 (cov "u32" "u16" s1)) s0 s2))
    ("shrg_ir3" :int (i "shrg" (pick s1 (cov "u32" "u16" s1)) s0 s2))
    ("shlg_ir3" :int (i "shlg" (pick s1 (cov "u32" "u16" s1)) s0 s2))
    ("andg_ir3" :int (i "andg" s0 s1 s2))
    ;; create_cov; a conversion to a float under SPIR-V's RTE, as NIR folds it
    ("f2f32" :f32 (cov "f16" "f32" s0))
    ("f2f16_rtne" :f16 (cov "f32" "f16" s0 :round 1))
    ("f2f16_rtz" :f16 (cov "f32" "f16" s0 :round 0))
    ("f2i32" :int (pick (cov "f32" "s32" s0) (cov "f16" "s32" s0)))
    ("f2u32" :int (pick (cov "f32" "u32" s0) (cov "f16" "u32" s0)))
    ("f2i16" :int (pick (cov "f32" "s16" s0) (cov "f16" "s16" s0)))
    ("f2u16" :int (pick (cov "f32" "u16" s0) (cov "f16" "u16" s0)))
    ("i2f32" :f32 (pick (cov "s32" "f32" s0 :round 1) (cov "s16" "f32" s0 :round 1)))
    ("u2f32" :f32 (pick (cov "u32" "f32" s0 :round 1) (cov "u16" "f32" s0 :round 1)))
    ("i2f16" :f16 (pick (cov "s32" "f16" s0 :round 1) (cov "s16" "f16" s0 :round 1)))
    ("u2f16" :f16 (pick (cov "u32" "f16" s0 :round 1) (cov "u16" "f16" s0 :round 1)))
    ("i2i32" :int (cov "s16" "s32" s0))
    ("u2u32" :int (cov "u16" "u32" s0))
    ("i2i16" :int (cov "s32" "s16" s0))
    ("u2u16" :int (cov "u32" "u16" s0))
    ;; a boolean is 0 or 1 in a register of the compiler's bool_type, u16 from the a5xx on
    ("b2f32" :f32 (cov "u16" "f32" s0 :round 1))
    ("b2f16" :f16 (cov "u16" "f16" s0 :round 1))
    ("b2i32" :int (cov "u16" "s32" s0))
    ("b2i16" :int (cov "u16" "s16" s0))
    ("fquantize2f16" :f32 (cov "f16" "f32" (cov "f32" "f16" s0 :round 1)))))

;; what emit_alu writes instead where the destination is a shared register (the scalar ALU has no mad, sad
;; or madsh): the same operations, so the same values
(defparameter *alu-map-shared*
  '(("fmad" :f (i "add.f" (i "mul.f" s0 s1) s2))
    ("iadd3" :int (i "add.u" (i "add.u" s0 s1) s2))
    ("imad24_ir3" :int (i "add.u" (i "mul.s24" s0 s1) s2))
    ("imadsh_mix16" :int (i "add.u" (i "shl.b" (i "mull.u" s0 (i "shr.b" s1 16)) 16) s2))))

;; the 8-bit dot products, emit_alu_dot_4x8_as_dp4acc: on a chip with a compliant dp4acc, and on the others
;; (the unsigned sum saturated by an add.u, "for some reason (sat) doesn't work in unsigned case"; no sdot)
(defparameter *alu-map-dp4-compliant*
  '(("udot_4x8_uadd" :int (i "dp4acc" s0 s1 s2))
    ("udot_4x8_uadd_sat" :int (i "dp4acc" s0 s1 s2 :sat))
    ("sudot_4x8_iadd" :int (i "dp4acc" s0 s1 s2 :sign 1))
    ("sudot_4x8_iadd_sat" :int (i "dp4acc" s0 s1 s2 :sign 1 :sat))
    ("sdot_4x8_iadd" :int (i "dp4acc" s0 s1 s2 :sign 1 :pack 1))
    ("sdot_4x8_iadd_sat" :int (i "dp4acc" s0 s1 s2 :sign 1 :pack 1 :sat))))
(defparameter *alu-map-dp4*
  '(("udot_4x8_uadd" :int (i "dp4acc" s0 s1 s2))
    ("udot_4x8_uadd_sat" :int (i "add.u" (i "dp4acc" s0 s1 0) s2 :sat))
    ("sudot_4x8_iadd" :int (i "dp4acc" s0 s1 s2 :sign 1))
    ("sudot_4x8_iadd_sat" :int (i "dp4acc" s0 s1 s2 :sign 1 :sat))))
;; emit_alu_dot_4x8_as_dp2acc: the low two bytes' products, then the high two's added to them
(defparameter *alu-map-dp2*
  '(("udot_4x8_uadd" :int (i "dp2acc" s0 s1 (i "dp2acc" s0 s1 s2) :pack 1))
    ("udot_4x8_uadd_sat" :int (i "add.u" (i "dp2acc" s0 s1 (i "dp2acc" s0 s1 0) :pack 1) s2 :sat))
    ("sudot_4x8_iadd" :int (i "dp2acc" s0 s1 (i "dp2acc" s0 s1 s2 :sign 1) :sign 1 :pack 1))
    ("sudot_4x8_iadd_sat" :int (i "add.s" (i "dp2acc" s0 s1 (i "dp2acc" s0 s1 0 :sign 1) :sign 1 :pack 1) s2 :sat))))

(defvar *alu-ways* nil "ALU-WAYS' answer, made once")
(defvar *alu-ways-of* (make-hash-table :test 'equal) "operation -> the ways that write it")

(defun alu-ways ()
  "((name map) ...): each way Mesa writes the operations on a chip like the model"
  (or *alu-ways*
      (setq *alu-ways*
            (append (list (list "as emit_alu writes it" *alu-map*)
                          (list "for a shared destination" *alu-map-shared*))
                    (if (model-prop (adreno-model) :dp4acc-compliant)
                        (list (list "with a compliant dp4acc" *alu-map-dp4-compliant*))
                        (list (list "with dp4acc" *alu-map-dp4*)))
                    ;; dp2acc is no a8xx instruction
                    (when (ir3-leaf-exists-p "dp2acc") (list (list "with dp2acc" *alu-map-dp2*)))))))

(defun alu-ways-of (op)
  "the ways that write OP"
  (multiple-value-bind (ways found) (gethash op *alu-ways-of*)
    (if found
        ways
        (setf (gethash op *alu-ways-of*)
              (remove-if-not (lambda (way) (alu-entry op (second way))) (alu-ways))))))

(defun alu-form (expr w)
  "the value form of EXPR at width W over the variables s0, s1, s2"
  (cond ((atom expr) expr)
        ((eq (car expr) 'pick) (alu-form (ecase w (32 (second expr)) (16 (third expr))) w))
        ((eq (car expr) 'cov)
         (destructuring-bind (src dst a &key (round 0)) (cdr expr)
           (let ((c (or (find-ir3-cov src dst)
                        (error "alu-form: no conversion from ~A to ~A (src/isa/adreno/alu.lisp)" src dst)))
                 (v (gensym "A")))
             `(let ((,v ,(alu-form a w))) ,(ir3-cov-form c :src v :round round)))))
        ((member (car expr) '(i i16 i32))
         (let* ((iw (ecase (car expr) (i w) (i16 16) (i32 32)))
                (name (second expr))
                (sem (or (find-ir3-sem name iw)
                         (error "alu-form: ~A has no semantics at ~D bits (src/isa/adreno/alu.lisp)" name iw)))
                (sat 0) (cond 0) (sign 0) (pack 0) (args nil) (mods nil))
           (loop with rest = (cddr expr)
                 while rest
                 do (let ((a (pop rest)))
                      (cond ((eq a :sat) (setq sat 1))
                            ((eq a :cond) (setq cond (pop rest)))
                            ((eq a :sign) (setq sign (pop rest)))
                            ((eq a :pack) (setq pack (pop rest)))
                            (t (let ((m nil))
                                 (loop while (and (consp a) (keywordp (car a)))
                                       do (push (car a) m) (setq a (second a)))
                                 (push (alu-form a w) args)
                                 (push m mods))))))
           (setq args (nreverse args) mods (nreverse mods))
           (unless (= (length args) (length (ir3s-mods sem)))
             (error "alu-form: ~A at ~D bits reads ~D sources, ~D given" name iw (length (ir3s-mods sem)) (length args)))
           (let ((vars (loop for a in args collect (gensym "A"))))
             `(let ,(mapcar #'list vars args)
                (declare (ignorable ,@vars))
                ,(ir3-sem-form sem :srcs vars :mods mods :sat sat :cond cond :sign sign :pack pack)))))
        (t (error "alu-form: ~S is no expression" expr))))

(defvar *alu-functions* (make-hash-table :test 'equal))

(defun alu-entry (op &optional (map *alu-map*))
  (assoc op map :test #'string=))

(defun alu-function (op w &optional (map (second (first (alu-ways-of op)))))
  "the function of (s0 s1 s2) that computes NIR operation OP at width W as MAP writes it (the first way that
   writes it, when none is named), made once"
  (let ((key (list op w (position map (alu-ways) :key #'second))))
    (or (gethash key *alu-functions*)
        (let ((e (or (and map (alu-entry op map))
                     (error "alu-function: no map writes ~A on the model ~(~A~)" op (adreno-model)))))
          (setf (gethash key *alu-functions*)
                (eval `(lambda (s0 s1 s2)
                         (declare (ignorable s0 s1 s2))
                         ;; a conversion's or a boolean's width is its source's: the forms inside name theirs
                         ,(alu-form (third e) (if (= w 16) 16 32)))))))))
