;;;; mipssets.lisp - a MIPS model's instructions by instruction set, and a pair's coverage of each set.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;
;; "N of M instructions covered" per set and for the model, so that what a pair does not translate is a
;; number (docs/isel.md, "MIPS -> MIPS"). An instruction's set is read from its encoding, never from its
;; name: the major opcode (bits 31-26) names the coprocessor of a COPz, LWCz or SWCz instruction ([MIPSIV]
;; A.2 "Instruction Formats": COP0 010000 to COP3 010011, LWCz 1100zz, SWCz 1110zz); the R5900's multimedia
;; instructions are the subclasses of its opcode MMI 011100 with a 128-bit operand ([EECORE]: MMI0 to MMI3,
;; PMFHL, PMTHL and the parallel shifts; the same opcode's MADD, PLZCW and the pipeline 1 multiplier are
;; integer instructions); the Allegrex's VFPU is coprocessor 2 and the opcodes its encoding table gives the
;; VFPU (src/isa/mips/gen/opcodes.lisp, from [PSPBINUTILS]). Every other instruction is of the CPU's own set:
;; integer arithmetic, loads and stores, jumps and branches, and what a model adds outside a coprocessor.
(in-package :isel)

(defparameter *mips-mmi-functions*
  '(#b001000 #b101000 #b001001 #b101001 #b110000 #b110001 #b110100 #b110110 #b110111 #b111100 #b111110 #b111111)
  "the function fields (bits 5-0) of the R5900's opcode MMI whose instructions work on 128-bit registers:
   MMI0, MMI1, MMI2, MMI3, PMFHL, PMTHL, PSLLH, PSRLH, PSRAH, PSLLW, PSRLW, PSRAW")

(defparameter *mips-sets*
  `((isa.mips::r3000a
     (:cpu "the CPU's own instructions")
     (:cop0 "coprocessor 0 (system control)" #b010000 #b110000 #b111000)
     (:cop1 "coprocessor 1 (the PS1 has none)" #b010001 #b110001 #b111001)
     (:cop2 "coprocessor 2 (the GTE)" #b010010 #b110010 #b111010)
     (:cop3 "coprocessor 3 (the PS1 has none)" #b010011 #b110011 #b111011))
    (isa.mips::r5900
     (:cpu "the CPU's own instructions")
     (:cop0 "coprocessor 0 (system control)" #b010000)
     (:cop1 "coprocessor 1 (the FPU)" #b010001 #b110001 #b111001)
     (:cop2 "coprocessor 2 (VU0's macro mode)" #b010010 #b110110 #b111110)
     (:mmi "the multimedia instructions" (#b011100 ,@*mips-mmi-functions*)))
    (isa.mips::allegrex
     (:cpu "the CPU's own instructions")
     (:cop0 "coprocessor 0 (system control)" #b010000)
     (:cop1 "coprocessor 1 (the FPU)" #b010001 #b110001 #b111001)
     (:cop2 "coprocessor 2 (the VFPU)" #b010010 #b011000 #b011001 #b011011 #b110010 #b110100 #b110101 #b110110
            #b110111 #b111010 #b111100 #b111101 #b111110 #b111111)))
  "a MIPS model -> its instruction sets (key title . major opcodes, or (opcode . function fields)); the
   first set takes every instruction of no listed opcode")

(defun mips-insn-set (guest insn)
  "the key of the set of *MIPS-SETS* that GUEST's instruction INSN is of"
  (let ((sets (or (cdr (assoc guest *mips-sets*))
                  (error "no instruction sets declared for the MIPS model ~S (*MIPS-SETS* has ~S)"
                         guest (mapcar #'car *mips-sets*))))
        (op (ldb (byte 6 26) (insn-match insn)))
        (fn (ldb (byte 6 0) (insn-match insn))))
    (unless (= (ldb (byte 6 26) (insn-mask insn)) 63)
      (error "~S's ~S has no fixed major opcode: its mask is #x~8,'0X" guest (insn-name insn) (insn-mask insn)))
    (flet ((of-p (k)
             (cond ((integerp k) (= op k))
                   ((/= op (car k)) nil)
                   ((/= (ldb (byte 6 0) (insn-mask insn)) 63)
                    (error "~S's ~S, of opcode #b~6,'0B, has no fixed function field: its mask is #x~8,'0X"
                           guest (insn-name insn) op (insn-mask insn)))
                   (t (member fn (cdr k))))))
      (first (or (find-if (lambda (s) (some #'of-p (cddr s))) (cdr sets)) (first sets))))))

(defun print-mips-coverage (title guest covered)
  "TITLE (a pair and its build), then per instruction set of model GUEST and for the whole model how many
   instructions are among COVERED, the names of the instructions the pair covers"
  (let ((insns (isa-insn-list guest)))
    (dolist (n covered)
      (unless (find n insns :key #'insn-name)
        (error "~A: ~S is counted as covered and is no instruction of ~S" title n guest)))
    (dolist (s (cdr (assoc guest *mips-sets*)))
      (let ((mine (remove-if-not (lambda (i) (eq (mips-insn-set guest i) (first s))) insns)))
        (format t "~A, ~A: ~D of ~D instructions covered~%" title (second s)
                (count-if (lambda (i) (member (insn-name i) covered)) mine) (length mine))))
    (format t "~A: ~D of ~D instructions covered~%" title
            (count-if (lambda (i) (member (insn-name i) covered)) insns) (length insns))))
