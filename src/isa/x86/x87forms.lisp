;;;; x87forms.lisp - the x87's instruction forms: the rows of the SDM's pages, the Operations in x87stack.lisp's words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each form is a row of its page's table in the pinned SDM ([SDM] Vol. 2:
;;;; the opcode and instruction columns as they are), named as sdmgen names
;;;; forms, with ST(0) and ST(i) written st0 and sti; its body is the page's
;;;; Operation in the helpers of x87stack.lisp (that file's header says why
;;;; these pages are not generated). A form of a name gen/gp.lisp has (an
;;;; unread one) takes its place. On IA-32 a form whose page an x87 needs
;;;; gets the feature :fpu (src/isa/i386/model.lisp); FCMOVcc and FCOMI
;;;; need :cmov too, FISTTP SSE3's flag (no IA-32 model here has it: #UD,
;;;; as the Pentium III). An operand (i :rm fpr 80 :r) is the register
;;;; number i of ST(i) (the ModRM byte's r/m with mod 11: 'D8 C0+i',
;;;; defx86.lisp). A waiting form starts with X87-WAIT; FNINIT, FNCLEX,
;;;; FNSTCW, FNSTSW (gen/gp.lisp), FNSTENV, FNSAVE, FXSAVE and FXRSTOR do
;;;; not wait. FXSAVE and FXRSTOR are each mode's (their rows' odd names
;;;; differ): src/isa/i386/x87f.lisp's, and x86-64's by opcode in guest.lisp.
;;;;
;;;; One text for IA-32 and x86-64, as x87stack.lisp's: DEFINE-X87-FORMS
;;;; defines the forms in an x86 mode's package (X87-INSTANCE).

(in-package :isa.x86)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x87-forms*
    '(
    (defx86 fadd.m32fp "D8 /0"
      ((src :rm mem 32 :r))
      (:asm "FADD m32fp") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 0 0 (x87-from-f32 src)))

    (defx86 fadd.m64fp "DC /0"
      ((src :rm mem 64 :r))
      (:asm "FADD m64fp") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 0 0 (x87-from-f64 src)))

    (defx86 fiadd.m32int "DA /0"
      ((src :rm mem 32 :r))
      (:asm "FIADD m32int") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 0 0 (x87-from-int (sext 32 src))))

    (defx86 fiadd.m16int "DE /0"
      ((src :rm mem 16 :r))
      (:asm "FIADD m16int") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 0 0 (x87-from-int (sext 16 src))))

    (defx86 fadd.st0.sti "D8 C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FADD ST(0), ST(i)") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 0 0 0 i 0))

    (defx86 fadd.sti.st0 "DC C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FADD ST(i), ST(0)") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 0 i i 0 0))

    (defx86 faddp.sti.st0 "DE C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FADDP ST(i), ST(0)") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 0 i i 0 1))

    (defx86 faddp "DE C1"
      ()
      (:asm "FADDP") (:page "FADD/FADDP/FIADD") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 0 1 1 0 1))

    (defx86 fmul.m32fp "D8 /1"
      ((src :rm mem 32 :r))
      (:asm "FMUL m32fp") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 2 0 (x87-from-f32 src)))

    (defx86 fmul.m64fp "DC /1"
      ((src :rm mem 64 :r))
      (:asm "FMUL m64fp") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 2 0 (x87-from-f64 src)))

    (defx86 fimul.m32int "DA /1"
      ((src :rm mem 32 :r))
      (:asm "FIMUL m32int") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 2 0 (x87-from-int (sext 32 src))))

    (defx86 fimul.m16int "DE /1"
      ((src :rm mem 16 :r))
      (:asm "FIMUL m16int") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 2 0 (x87-from-int (sext 16 src))))

    (defx86 fmul.st0.sti "D8 C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FMUL ST(0), ST(i)") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 2 0 0 i 0))

    (defx86 fmul.sti.st0 "DC C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FMUL ST(i), ST(0)") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 2 i i 0 0))

    (defx86 fmulp.sti.st0 "DE C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FMULP ST(i), ST(0)") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 2 i i 0 1))

    (defx86 fmulp "DE C9"
      ()
      (:asm "FMULP") (:page "FMUL/FMULP/FIMUL") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 2 1 1 0 1))

    (defx86 fsub.m32fp "D8 /4"
      ((src :rm mem 32 :r))
      (:asm "FSUB m32fp") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 0 (x87-from-f32 src)))

    (defx86 fsub.m64fp "DC /4"
      ((src :rm mem 64 :r))
      (:asm "FSUB m64fp") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 0 (x87-from-f64 src)))

    (defx86 fisub.m32int "DA /4"
      ((src :rm mem 32 :r))
      (:asm "FISUB m32int") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 0 (x87-from-int (sext 32 src))))

    (defx86 fisub.m16int "DE /4"
      ((src :rm mem 16 :r))
      (:asm "FISUB m16int") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 0 (x87-from-int (sext 16 src))))

    (defx86 fsub.st0.sti "D8 E0+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUB ST(0), ST(i)") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 0 0 i 0))

    (defx86 fsub.sti.st0 "DC E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUB ST(i), ST(0)") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 i i 0 0))

    (defx86 fsubp.sti.st0 "DE E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUBP ST(i), ST(0)") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 i i 0 1))

    (defx86 fsubp "DE E9"
      ()
      (:asm "FSUBP") (:page "FSUB/FSUBP/FISUB") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 1 1 0 1))

    (defx86 fsubr.m32fp "D8 /5"
      ((src :rm mem 32 :r))
      (:asm "FSUBR m32fp") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 1 (x87-from-f32 src)))

    (defx86 fsubr.m64fp "DC /5"
      ((src :rm mem 64 :r))
      (:asm "FSUBR m64fp") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 1 (x87-from-f64 src)))

    (defx86 fisubr.m32int "DA /5"
      ((src :rm mem 32 :r))
      (:asm "FISUBR m32int") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 1 (x87-from-int (sext 32 src))))

    (defx86 fisubr.m16int "DE /5"
      ((src :rm mem 16 :r))
      (:asm "FISUBR m16int") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 1 1 (x87-from-int (sext 16 src))))

    (defx86 fsubr.st0.sti "D8 E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUBR ST(0), ST(i)") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 0 i 0 0))

    (defx86 fsubr.sti.st0 "DC E0+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUBR ST(i), ST(0)") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 i 0 i 0))

    (defx86 fsubrp.sti.st0 "DE E0+i"
      ((i :rm fpr 80 :r))
      (:asm "FSUBRP ST(i), ST(0)") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 i 0 i 1))

    (defx86 fsubrp "DE E1"
      ()
      (:asm "FSUBRP") (:page "FSUBR/FSUBRP/FISUBR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 1 1 0 1 1))

    (defx86 fdiv.m32fp "D8 /6"
      ((src :rm mem 32 :r))
      (:asm "FDIV m32fp") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 0 (x87-from-f32 src)))

    (defx86 fdiv.m64fp "DC /6"
      ((src :rm mem 64 :r))
      (:asm "FDIV m64fp") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 0 (x87-from-f64 src)))

    (defx86 fidiv.m32int "DA /6"
      ((src :rm mem 32 :r))
      (:asm "FIDIV m32int") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 0 (x87-from-int (sext 32 src))))

    (defx86 fidiv.m16int "DE /6"
      ((src :rm mem 16 :r))
      (:asm "FIDIV m16int") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 0 (x87-from-int (sext 16 src))))

    (defx86 fdiv.st0.sti "D8 F0+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIV ST(0), ST(i)") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 0 0 i 0))

    (defx86 fdiv.sti.st0 "DC F8+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIV ST(i), ST(0)") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 i i 0 0))

    (defx86 fdivp.sti.st0 "DE F8+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIVP ST(i), ST(0)") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 i i 0 1))

    (defx86 fdivp "DE F9"
      ()
      (:asm "FDIVP") (:page "FDIV/FDIVP/FIDIV") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 1 1 0 1))

    (defx86 fdivr.m32fp "D8 /7"
      ((src :rm mem 32 :r))
      (:asm "FDIVR m32fp") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 1 (x87-from-f32 src)))

    (defx86 fdivr.m64fp "DC /7"
      ((src :rm mem 64 :r))
      (:asm "FDIVR m64fp") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 1 (x87-from-f64 src)))

    (defx86 fidivr.m32int "DA /7"
      ((src :rm mem 32 :r))
      (:asm "FIDIVR m32int") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 1 (x87-from-int (sext 32 src))))

    (defx86 fidivr.m16int "DE /7"
      ((src :rm mem 16 :r))
      (:asm "FIDIVR m16int") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-v cpu 3 1 (x87-from-int (sext 16 src))))

    (defx86 fdivr.st0.sti "D8 F8+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIVR ST(0), ST(i)") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 0 i 0 0))

    (defx86 fdivr.sti.st0 "DC F0+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIVR ST(i), ST(0)") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 i 0 i 0))

    (defx86 fdivrp.sti.st0 "DE F0+i"
      ((i :rm fpr 80 :r))
      (:asm "FDIVRP ST(i), ST(0)") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 i 0 i 1))

    (defx86 fdivrp "DE F1"
      ()
      (:asm "FDIVRP") (:page "FDIVR/FDIVRP/FIDIVR") (:opsize 32)
      (x87-wait)
      (x87-op-st cpu 3 1 0 1 1))

    (defx86 fld.m32fp "D9 /0"
      ((src :rm mem 32 :r))
      (:asm "FLD m32fp") (:page "FLD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-from-f32 src)))

    (defx86 fld.m64fp "DD /0"
      ((src :rm mem 64 :r))
      (:asm "FLD m64fp") (:page "FLD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-from-f64 src)))

    (defx86 fld.m80fp "DB /5"
      ((src :rm mem 80 :r))
      (:asm "FLD m80fp") (:page "FLD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-load80 src-ea)))

    (defx86 fld.sti "D9 C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FLD ST(i)") (:page "FLD") (:opsize 32)
      (x87-wait)
      (x87-fld-st cpu i))

    (defx86 fild.m16int "DF /0"
      ((src :rm mem 16 :r))
      (:asm "FILD m16int") (:page "FILD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-from-int (sext 16 src))))

    (defx86 fild.m32int "DB /0"
      ((src :rm mem 32 :r))
      (:asm "FILD m32int") (:page "FILD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-from-int (sext 32 src))))

    (defx86 fild.m64int "DF /5"
      ((src :rm mem 64 :r))
      (:asm "FILD m64int") (:page "FILD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-from-int (sext 64 src))))

    (defx86 fst.m32fp "D9 /2"
      ((dest :rm mem 32 :w))
      (:asm "FST m32fp") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 0 32 dest-ea 0))

    (defx86 fst.m64fp "DD /2"
      ((dest :rm mem 64 :w))
      (:asm "FST m64fp") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 0 64 dest-ea 0))

    (defx86 fstp.m32fp "D9 /3"
      ((dest :rm mem 32 :w))
      (:asm "FSTP m32fp") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 0 32 dest-ea 1))

    (defx86 fstp.m64fp "DD /3"
      ((dest :rm mem 64 :w))
      (:asm "FSTP m64fp") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 0 64 dest-ea 1))

    (defx86 fstp.m80fp "DB /7"
      ((dest :rm mem 80 :w))
      (:asm "FSTP m80fp") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 0 80 dest-ea 1))

    (defx86 fist.m16int "DF /2"
      ((dest :rm mem 16 :w))
      (:asm "FIST m16int") (:page "FIST/FISTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 1 16 dest-ea 0))

    (defx86 fist.m32int "DB /2"
      ((dest :rm mem 32 :w))
      (:asm "FIST m32int") (:page "FIST/FISTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 1 32 dest-ea 0))

    (defx86 fistp.m16int "DF /3"
      ((dest :rm mem 16 :w))
      (:asm "FISTP m16int") (:page "FIST/FISTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 1 16 dest-ea 1))

    (defx86 fistp.m32int "DB /3"
      ((dest :rm mem 32 :w))
      (:asm "FISTP m32int") (:page "FIST/FISTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 1 32 dest-ea 1))

    (defx86 fistp.m64int "DF /7"
      ((dest :rm mem 64 :w))
      (:asm "FISTP m64int") (:page "FIST/FISTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 1 64 dest-ea 1))

    (defx86 fisttp.m16int "DF /1"
      ((dest :rm mem 16 :w))
      (:asm "FISTTP m16int") (:page "FISTTP") (:opsize 32) (:cpuid :sse3)
      (x87-wait)
      (x87-store cpu 2 16 dest-ea 1))

    (defx86 fisttp.m32int "DB /1"
      ((dest :rm mem 32 :w))
      (:asm "FISTTP m32int") (:page "FISTTP") (:opsize 32) (:cpuid :sse3)
      (x87-wait)
      (x87-store cpu 2 32 dest-ea 1))

    (defx86 fisttp.m64int "DD /1"
      ((dest :rm mem 64 :w))
      (:asm "FISTTP m64int") (:page "FISTTP") (:opsize 32) (:cpuid :sse3)
      (x87-wait)
      (x87-store cpu 2 64 dest-ea 1))

    (defx86 fst.sti "DD D0+i"
      ((i :rm fpr 80 :r))
      (:asm "FST ST(i)") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-fst-st cpu i 0))

    (defx86 fstp.sti "DD D8+i"
      ((i :rm fpr 80 :r))
      (:asm "FSTP ST(i)") (:page "FST/FSTP") (:opsize 32)
      (x87-wait)
      (x87-fst-st cpu i 1))

    (defx86 fcom.m32fp "D8 /2"
      ((src :rm mem 32 :r))
      (:asm "FCOM m32fp") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-f32 src) 0))

    (defx86 fcom.m64fp "DC /2"
      ((src :rm mem 64 :r))
      (:asm "FCOM m64fp") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-f64 src) 0))

    (defx86 fcomp.m32fp "D8 /3"
      ((src :rm mem 32 :r))
      (:asm "FCOMP m32fp") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-f32 src) 1))

    (defx86 fcomp.m64fp "DC /3"
      ((src :rm mem 64 :r))
      (:asm "FCOMP m64fp") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-f64 src) 1))

    (defx86 ficom.m16int "DE /2"
      ((src :rm mem 16 :r))
      (:asm "FICOM m16int") (:page "FICOM/FICOMP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-int (sext 16 src)) 0))

    (defx86 ficom.m32int "DA /2"
      ((src :rm mem 32 :r))
      (:asm "FICOM m32int") (:page "FICOM/FICOMP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-int (sext 32 src)) 0))

    (defx86 ficomp.m16int "DE /3"
      ((src :rm mem 16 :r))
      (:asm "FICOMP m16int") (:page "FICOM/FICOMP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-int (sext 16 src)) 1))

    (defx86 ficomp.m32int "DA /3"
      ((src :rm mem 32 :r))
      (:asm "FICOMP m32int") (:page "FICOM/FICOMP") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 (x87-from-int (sext 32 src)) 1))

    (defx86 fcom.sti "D8 D0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCOM ST(i)") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 0 i 0))

    (defx86 fcomp.sti "D8 D8+i"
      ((i :rm fpr 80 :r))
      (:asm "FCOMP ST(i)") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 0 i 1))

    (defx86 fucom.sti "DD E0+i"
      ((i :rm fpr 80 :r))
      (:asm "FUCOM ST(i)") (:page "FUCOM/FUCOMP/FUCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 1 i 0))

    (defx86 fucomp.sti "DD E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FUCOMP ST(i)") (:page "FUCOM/FUCOMP/FUCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 1 i 1))

    (defx86 fcom "D8 D1"
      ()
      (:asm "FCOM") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 0 1 0))

    (defx86 fcomp "D8 D9"
      ()
      (:asm "FCOMP") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 0 1 1))

    (defx86 fcompp "DE D9"
      ()
      (:asm "FCOMPP") (:page "FCOM/FCOMP/FCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 0 1 2))

    (defx86 fucom "DD E1"
      ()
      (:asm "FUCOM") (:page "FUCOM/FUCOMP/FUCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 1 1 0))

    (defx86 fucomp "DD E9"
      ()
      (:asm "FUCOMP") (:page "FUCOM/FUCOMP/FUCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 1 1 1))

    (defx86 fucompp "DA E9"
      ()
      (:asm "FUCOMPP") (:page "FUCOM/FUCOMP/FUCOMPP") (:opsize 32)
      (x87-wait)
      (x87-compare-st cpu 1 1 2))

    (defx86 ftst "D9 E4"
      ()
      (:asm "FTST") (:page "FTST") (:opsize 32)
      (x87-wait)
      (x87-compare-cc cpu 0 0 0))

    (defx86 fcomi.st.sti "DB F0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCOMI ST, ST(i)") (:page "FCOMI/FCOMIP/ FUCOMI/FUCOMIP") (:opsize 32)
      (x87-wait)
      (let ((c (x87-comi cpu 0 i 0)))
        (when (< c 8) (setq zf (bit-at c 2) pf (bit-at c 1) cf (bit-at c 0) of 0 sf 0 af 0))))

    (defx86 fcomip.st.sti "DF F0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCOMIP ST, ST(i)") (:page "FCOMI/FCOMIP/ FUCOMI/FUCOMIP") (:opsize 32)
      (x87-wait)
      (let ((c (x87-comi cpu 0 i 1)))
        (when (< c 8) (setq zf (bit-at c 2) pf (bit-at c 1) cf (bit-at c 0) of 0 sf 0 af 0))))

    (defx86 fucomi.st.sti "DB E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FUCOMI ST, ST(i)") (:page "FCOMI/FCOMIP/ FUCOMI/FUCOMIP") (:opsize 32)
      (x87-wait)
      (let ((c (x87-comi cpu 1 i 0)))
        (when (< c 8) (setq zf (bit-at c 2) pf (bit-at c 1) cf (bit-at c 0) of 0 sf 0 af 0))))

    (defx86 fucomip.st.sti "DF E8+i"
      ((i :rm fpr 80 :r))
      (:asm "FUCOMIP ST, ST(i)") (:page "FCOMI/FCOMIP/ FUCOMI/FUCOMIP") (:opsize 32)
      (x87-wait)
      (let ((c (x87-comi cpu 1 i 1)))
        (when (< c 8) (setq zf (bit-at c 2) pf (bit-at c 1) cf (bit-at c 0) of 0 sf 0 af 0))))

    (defx86 fxam "D9 E5"
      ()
      (:asm "FXAM") (:page "FXAM") (:opsize 32)
      (x87-wait)
      (x87-xam cpu))

    (defx86 fcmovb.st0.sti "DA C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVB ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu cf i))

    (defx86 fcmove.st0.sti "DA C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVE ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu zf i))

    (defx86 fcmovbe.st0.sti "DA D0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVBE ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu (logior cf zf) i))

    (defx86 fcmovu.st0.sti "DA D8+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVU ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu pf i))

    (defx86 fcmovnb.st0.sti "DB C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVNB ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu (- 1 cf) i))

    (defx86 fcmovne.st0.sti "DB C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVNE ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu (- 1 zf) i))

    (defx86 fcmovnbe.st0.sti "DB D0+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVNBE ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu (- 1 (logior cf zf)) i))

    (defx86 fcmovnu.st0.sti "DB D8+i"
      ((i :rm fpr 80 :r))
      (:asm "FCMOVNU ST(0), ST(i)") (:page "FCMOVcc") (:opsize 32)
      (x87-wait)
      (x87-cmov cpu (- 1 pf) i))

    (defx86 fchs "D9 E0"
      ()
      (:asm "FCHS") (:page "FCHS") (:opsize 32)
      (x87-wait)
      (x87-sign cpu 0))

    (defx86 fabs "D9 E1"
      ()
      (:asm "FABS") (:page "FABS") (:opsize 32)
      (x87-wait)
      (x87-sign cpu 1))

    (defx86 fxch.sti "D9 C8+i"
      ((i :rm fpr 80 :r))
      (:asm "FXCH ST(i)") (:page "FXCH") (:opsize 32)
      (x87-wait)
      (x87-xch cpu i))

    (defx86 fxch "D9 C9"
      ()
      (:asm "FXCH") (:page "FXCH") (:opsize 32)
      (x87-wait)
      (x87-xch cpu 1))

    (defx86 ffree.sti "DD C0+i"
      ((i :rm fpr 80 :r))
      (:asm "FFREE ST(i)") (:page "FFREE") (:opsize 32)
      (x87-wait)
      (x87-set-tag cpu (x87-phys cpu i) 3))

    (defx86 fincstp "D9 F7"
      ()
      (:asm "FINCSTP") (:page "FINCSTP") (:opsize 32)
      (x87-wait)
      (x87-set-top cpu (x87-phys cpu 1))
      (x87-status cpu 0 1))

    (defx86 fdecstp "D9 F6"
      ()
      (:asm "FDECSTP") (:page "FDECSTP") (:opsize 32)
      (x87-wait)
      (x87-set-top cpu (x87-phys cpu 7))
      (x87-status cpu 0 1))

    (defx86 fnop "D9 D0"
      ()
      (:asm "FNOP") (:page "FNOP") (:opsize 32)
      (x87-wait)
      nil)

    (defx86 fld1 "D9 E8"
      ()
      (:asm "FLD1") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 0)))

    (defx86 fldl2t "D9 E9"
      ()
      (:asm "FLDL2T") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 1)))

    (defx86 fldl2e "D9 EA"
      ()
      (:asm "FLDL2E") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 2)))

    (defx86 fldpi "D9 EB"
      ()
      (:asm "FLDPI") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 3)))

    (defx86 fldlg2 "D9 EC"
      ()
      (:asm "FLDLG2") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 4)))

    (defx86 fldln2 "D9 ED"
      ()
      (:asm "FLDLN2") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 5)))

    (defx86 fldz "D9 EE"
      ()
      (:asm "FLDZ") (:page "FLD1/FLDL2T/FLDL2E/FLDPI/FLDLG2/FLDLN2/FLDZ") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-constant cpu 6)))

    (defx86 fsqrt "D9 FA"
      ()
      (:asm "FSQRT") (:page "FSQRT") (:opsize 32)
      (x87-wait)
      (x87-sqrt cpu))

    (defx86 frndint "D9 FC"
      ()
      (:asm "FRNDINT") (:page "FRNDINT") (:opsize 32)
      (x87-wait)
      (x87-rndint cpu))

    (defx86 fscale "D9 FD"
      ()
      (:asm "FSCALE") (:page "FSCALE") (:opsize 32)
      (x87-wait)
      (x87-two cpu 0))

    (defx86 fprem "D9 F8"
      ()
      (:asm "FPREM") (:page "FPREM") (:opsize 32)
      (x87-wait)
      (x87-two cpu 1))

    (defx86 fprem1 "D9 F5"
      ()
      (:asm "FPREM1") (:page "FPREM1") (:opsize 32)
      (x87-wait)
      (x87-two cpu 2))

    (defx86 fxtract "D9 F4"
      ()
      (:asm "FXTRACT") (:page "FXTRACT") (:opsize 32)
      (x87-wait)
      (x87-extract cpu))

    (defx86 fldcw.m2byte "D9 /5"
      ((src :rm mem 16 :r))
      (:asm "FLDCW m2byte") (:page "FLDCW") (:opsize 32)
      (x87-wait)
      (x87-ldcw cpu src))

    (defx86 fldenv.m14/28byte "D9 /4"
      ((src :rm mem 8 :r))
      (:asm "FLDENV m14/28byte") (:page "FLDENV") (:opsize 32)
      (x87-wait)
      (x87-env-load cpu src-ea))

    (defx86 frstor.m94/108byte "DD /4"
      ((src :rm mem 8 :r))
      (:asm "FRSTOR m94/108byte") (:page "FRSTOR") (:opsize 32)
      (x87-wait)
      (x87-restore cpu src-ea))

    (defx86 fnstenv.m14/28byte "D9 /6"
      ((dest :rm mem 8 :w))
      (:asm "FNSTENV m14/28byte") (:page "FSTENV/FNSTENV") (:opsize 32)
      (x87-env-store cpu dest-ea)
      (with-isa (%state) (set-reg fcw (logior (reg fcw) #x3F)))
      (x87-status cpu 0 0))

    (defx86 fnsave.m94/108byte "DD /6"
      ((dest :rm mem 8 :w))
      (:asm "FNSAVE m94/108byte") (:page "FSAVE/FNSAVE") (:opsize 32)
      (x87-save cpu dest-ea))

    (defx86 wait "9B"
      ()
      (:asm "WAIT") (:page "WAIT/FWAIT") (:opsize 32)
      (x87-wait)
      nil)

    (defx86 fwait "9B"
      ()
      (:asm "FWAIT") (:page "WAIT/FWAIT") (:opsize 32)
      (x87-wait)
      nil)

    (defx86 fbld.m80bcd "DF /4"
      ((src :rm mem 80 :r))
      (:asm "FBLD m80bcd") (:page "FBLD") (:opsize 32)
      (x87-wait)
      (x87-push cpu (x87-pack (x87-from-bcd (x87-load80 src-ea)) 0)))

    (defx86 fbstp.m80bcd "DF /6"
      ((dest :rm mem 80 :w))
      (:asm "FBSTP m80bcd") (:page "FBSTP") (:opsize 32)
      (x87-wait)
      (x87-store cpu 3 80 dest-ea 1))

    ;; The transcendental instructions: their values are src/isa/x86/x87.lisp's (computed in core's
    ;; :ext144, rounded once), their stack and C2 x87stack.lisp's
    (defx86 fsin "D9 FE"
      ()
      (:asm "FSIN") (:page "FSIN") (:opsize 32)
      (x87-wait)
      (x87-trans1 cpu 0))

    (defx86 fcos "D9 FF"
      ()
      (:asm "FCOS") (:page "FCOS") (:opsize 32)
      (x87-wait)
      (x87-trans1 cpu 1))

    (defx86 fsincos "D9 FB"
      ()
      (:asm "FSINCOS") (:page "FSINCOS") (:opsize 32)
      (x87-wait)
      (x87-trans-push cpu 1))

    (defx86 fptan "D9 F2"
      ()
      (:asm "FPTAN") (:page "FPTAN") (:opsize 32)
      (x87-wait)
      (x87-trans-push cpu 0))

    (defx86 fpatan "D9 F3"
      ()
      (:asm "FPATAN") (:page "FPATAN") (:opsize 32)
      (x87-wait)
      (x87-trans-pop cpu 0))

    (defx86 f2xm1 "D9 F0"
      ()
      (:asm "F2XM1") (:page "F2XM1") (:opsize 32)
      (x87-wait)
      (x87-trans1 cpu 2))

    (defx86 fyl2x "D9 F1"
      ()
      (:asm "FYL2X") (:page "FYL2X") (:opsize 32)
      (x87-wait)
      (x87-trans-pop cpu 1))

    (defx86 fyl2xp1 "D9 F9"
      ()
      (:asm "FYL2XP1") (:page "FYL2XP1") (:opsize 32)
      (x87-wait)
      (x87-trans-pop cpu 2))
      )
    "the forms, as DEFINE-X87-FORMS defines them"))

(defmacro define-x87-forms (key)
  "the x87's forms in the package of x86 mode KEY (:i386, :x86), after its DEFINE-X87-STACK"
  `(progn ,@(x87-instance key *x87-forms*)))
