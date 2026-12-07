;;;; cost.lisp - what each IA-32 form costs on the build's model (cost/i486.lisp, p5.lisp, p6.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An IA-32 form is priced by its class (*I386-CLASSES*): the classes of x86-64's ucas models
;;;; (src/isa/x86/cost.lisp) for the same mnemonics, and the x87's own. The model is the build's (XSPE_I386_MODELS: i486 -> i486, i586 -> p5,
;;;; i686 -> p6), whose rows come from Intel's i486 manual [I486PRM] and Agner Fog's tables [AGNER] (each
;;;; file cites its tables). A form with no class is priced as :libm, as on x86-64.

(in-package :isa.i386)

(defparameter *i386-classes*
  '((:alu "add" "sub" "and" "or" "xor" "cmp" "test" "inc" "dec" "neg" "not" "mov" "movzx" "movsx" "cbw"
     "cwde" "cwd" "cdq" "bswap" "bt" "btc" "btr" "bts" "clc" "stc" "cmc" "xchg" "nop" "push" "pop")
    (:lea "lea")
    (:shift "shl" "shr" "sar" "sal" "rol" "ror")
    (:shiftcl "rcl" "rcr" "shld" "shrd")
    (:imul "imul")
    (:mulx "mul")
    (:div32 "div" "idiv")
    (:bitcnt "bsf" "bsr")
    (:adc "adc" "sbb")
    (:lock "xadd" "cmpxchg" "cmpxchg8b")
    ;; the x87's, which x86-64's models have not
    (:fadd "fadd" "faddp" "fsub" "fsubp" "fsubr" "fsubrp" "fiadd" "fisub")
    (:fmul "fmul" "fmulp" "fimul")
    (:fdiv "fdiv" "fdivp" "fdivr" "fdivrp" "fidiv")
    (:fsqrt "fsqrt")
    (:fld "fld" "fild" "fld1" "fldz")
    (:fst "fst" "fstp" "fist" "fistp")
    (:fldcw "fldcw")
    (:fnstcw "fnstcw" "fnstsw" "fstcw" "fstsw")
    (:fxch "fxch" "fabs" "fchs")
    (:fscale "fscale")
    ;; MMX's, by the units [AGNER] names: the MMX adder and logic, its multiplier, its shifter (which packs,
    ;; unpacks and shuffles too), PSADBW, EMMS; MOVNTQ is a store
    (:mmx "movd" "movq" "paddb" "paddw" "paddd" "paddq" "paddsb" "paddsw" "paddusb" "paddusw" "psubb" "psubw"
     "psubd" "psubq" "psubsb" "psubsw" "psubusb" "psubusw" "pcmpeqb" "pcmpeqw" "pcmpeqd" "pcmpgtb" "pcmpgtw"
     "pcmpgtd" "pand" "pandn" "por" "pxor" "pavgb" "pavgw" "pmaxsw" "pmaxub" "pminsw" "pminub")
    (:mmxmul "pmullw" "pmulhw" "pmulhuw" "pmaddwd" "pmuludq")
    (:mmxshift "psllw" "pslld" "psllq" "psrlw" "psrld" "psrlq" "psraw" "psrad" "packsswb" "packssdw" "packuswb"
     "punpckhbw" "punpckhwd" "punpckhdq" "punpcklbw" "punpcklwd" "punpckldq" "pshufw" "pextrw" "pinsrw" "pmovmskb")
    (:mmxsad "psadbw")
    (:emms "emms")
    (:store "movntq"))
  "(class mnemonic...): the classes of x86-64's cost models (src/isa/x86/cost.lisp) for the IA-32
   forms, and the x87's and MMX's; CMOVcc, SETcc and Jcc are by prefix (I386-FORM-CLASS)")

(defparameter *i386-cc*
  '("o" "no" "b" "nb" "c" "nc" "ae" "nae" "e" "z" "ne" "nz" "be" "nbe" "a" "na"
    "s" "ns" "p" "np" "pe" "po" "l" "nl" "ge" "nge" "le" "nle" "g" "ng")
  "the condition codes of Jcc, SETcc and CMOVcc")

(defun i386-mnemonic (f)
  "a form's mnemonic, lower case: ADD.R/M32.R32 -> \"add\""
  (let ((s (symbol-name (x86f-name f))))
    (string-downcase (subseq s 0 (or (position-if (lambda (c) (member c '(#\. #\~))) s) (length s))))))

(defun i386-form-class (f)
  "-> form F's cost class (nil: none); a MOV with a memory operand is a :load or a :store"
  (let* ((m (i386-mnemonic f))
         (cc (lambda (p) (and (> (length m) (length p)) (string= p (subseq m 0 (length p)))
                              (member (subseq m (length p)) *i386-cc* :test #'string=))))
         (class (or (car (find-if (lambda (row) (member m (cdr row) :test #'string=)) *i386-classes*))
                    (cond ((funcall cc "cmov") :cmov) ((funcall cc "set") :setcc) ((funcall cc "j") :br)))))
    ;; a shift by CL (a fixed operand, register 1) is :shiftcl, as x86-64's X86-REFINE-CLASS has it
    (when (and (eq class :shift)
               (some (lambda (o) (and (eq (second o) :fixed) (eq (third o) 'gpr) (eql (getf (nthcdr 5 o) :fixed) 1)))
                     (x86f-operands f)))
      (setq class :shiftcl))
    (if (and (eq class :alu) (string= m "mov"))
        (let ((ops (x86f-operands f)))
          (cond ((and (eq (second (first ops)) :rm) (getf (nthcdr 5 (first ops)) :mem)
                      (not (eq (third (second ops)) 'imm)))
                 :store)
                ((and (second ops) (eq (second (second ops)) :rm) (getf (nthcdr 5 (second ops)) :mem)) :load)
                (t :alu)))
        class)))

(defun i386-form-cost (form &optional (model *cost-cpu*))
  "-> the cost-entry of FORM (an x86-form of ISA.I386, or its name) under MODEL, and its class. A MOV
   whose r/m may be memory is priced as its register form (:alu); the memory form as :load or :store"
  (let* ((f (if (x86-form-p form) form (i386-form form)))
         (class (i386-form-class f)))
    (values (or (and class (cost-class-entry model class :x)) (cost-class-entry model :libm :x)) class)))

(defun i386-form-cost-units (form &optional (model *cost-cpu*))
  "FORM's price as the matcher sums it (COST-UNITS)"
  (cost-units (i386-form-cost form model)))
