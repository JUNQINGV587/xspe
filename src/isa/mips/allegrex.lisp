;;;; allegrex.lisp - the Allegrex's own instructions, its IEEE single-precision FPU, and what it refuses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every DEFMIPS here is (:only :allegrex). The Allegrex shares MIPS I's
;;;; (mips1.lisp: its mult, multu, div and lwr are the R3000A's), MIPS II's
;;;; branch-likely, MOVZ, MOVN and SYNC (mips3.lisp), coprocessor 1's moves
;;;; and branches with the R5900 (cop1.lisp) and FCR31's exception fields with
;;;; the VR4300 (fcsr.lisp). The encodings are binutils' (gen/opcodes.lisp,
;;;; target allegrex [BINUTILS]); the operations are MIPS32 Release 2's where
;;;; the Allegrex has the instruction under its name [MIPS32R2] (CLO, CLZ,
;;;; SEB, SEH, WSBH, EXT, INS, ROTR as ROR, MADD, MSUB, LL, SC), and what
;;;; PPSSPP measured on the console [PPSSPP] (Core/MIPS/Interpreter.cpp,
;;;; read for facts, its hardware test named where it gives one) for the
;;;; Allegrex's own (MIN, MAX, WSBW, BITREV, MFIC, MTIC) and every result a
;;;; manual leaves undefined.
;;;;
;;;; The FPU [MIPS32R2] "FPU": IEEE 754 single precision, core's primitives
;;;; (docs/float.md) in FCR31's rounding mode; each arithmetic operation
;;;; clears Cause and signals its conditions (MIPS-FP-RAISE: an enabled one
;;;; raises the FPE, its destination unwritten [PPSSPP]: "Hardware takes the
;;;; trap here, leaving fd alone and not setting the sticky flag"). The
;;;; kernel starts a thread with FCR31 = 00000E00h (invalid, divide by zero
;;;; and overflow enabled) [PPSSPP]: what its handler does is the PSP
;;;; machine's. A NaN operand is the result, the first one (fs before ft)
;;;; with its quiet bit (22) set, its sign and payload kept ([PSPAUTOTESTS]
;;;; cpu/fpu/roundmode: FFC00000h + 1 is FFC00000h, 7F800001h + 1 is
;;;; 7FC00001h, 7FC00000h + FFC00000h is 7FC00000h; *unverified*: a quiet fs
;;;; with a signaling ft); a NaN made from numbers is core's default NaN,
;;;; 7FC00000h ([PPSSPP] the square root of a negative number, infinity times
;;;; zero; [PSPAUTOTESTS] cpu/fpu/fpu_nan). A conversion to a word
;;;; saturates (2^31 and above 7FFFFFFFh, -2^31 and below 80000000h) and
;;;; gives 7FFFFFFFh for a NaN [PPSSPP] (SaturatedFloatToInt). FCR31's FS
;;;; (bit 24) flushes a result that is tiny before rounding (its exact value
;;;; nonzero and below 2^-126, so one that rounds up to 2^-126 too) to a zero
;;;; of its sign, unless an operand is a zero (an ADD or SUB then gives the
;;;; other as it is); operands, compares and conversions read denormals as
;;;; they are ([PSPAUTOTESTS] cpu/fpu/denormal, in the four rounding modes;
;;;; *unverified*: the flags of a flushed result, and an exact value in
;;;; [2^-126 - 2^-151, 2^-126), where the VFPU keeps 2^-126 and which the
;;;; tests do not reach). FCR0 reads 00003351h
;;;; [PPSSPP], a write to it changing nothing, and FCR25 to FCR28 (MIPS32's
;;;; FCCR, FEXR, FENR views) read 0 [PSPAUTOTESTS] cpu/fpu/fcr; CTC1 writes
;;;; FCR31's bits 0181FFFFh (no E, unimplemented, in Cause); the other control
;;;; registers are refused.

(in-package :isa.mips)

;;; what the Allegrex refuses (mips-why): numbers past the VR4300's gaps (vrdefs.lisp)
(defconstant +alx-why-debug+ 100)        ; the debug unit (DBREAK DRET MFDR MTDR)
(defconstant +alx-why-cop0+ 101)         ; coprocessor 0: the kernel's, which the PSP machine describes in HLE
(defconstant +alx-why-fcr+ 102)          ; an FPU control register other than FCR0, FCR25-28 (read) and FCR31
(defconstant +alx-why-ic+ 103)           ; an interrupt controller register other than 0
(defconstant +alx-why-reserved+ 104)     ; JALX, a coprocessor 1 or 3 operation the Allegrex has none of
(defconstant +alx-why-vfpu+ 105)         ; a coprocessor 2 encoding that is no VFPU instruction
(defconstant +alx-why-vfpu-todo+ 107)    ; a VFPU instruction not described yet (vfpu.lisp)

(defmacro alx-refuse (why) `(progn (setf (mips-why cpu) ,why) (raise :unsupported)))

;;; ---- the Allegrex's own integer instructions ------------------------------------------

(defmips clo (:only :allegrex) (:asm "clo" rd rs) (:doc "Count Leading Ones in Word")
  (set-reg gpr rd (clz 32 (logxor (wrap 32 (reg gpr rs)) #xFFFFFFFF))))
(defmips clz (:only :allegrex) (:asm "clz" rd rs) (:doc "Count Leading Zeros in Word")
  (set-reg gpr rd (clz 32 (wrap 32 (reg gpr rs)))))
(defmips max (:only :allegrex) (:asm "max" rd rs rt) (:doc "Maximum, signed")
  (set-reg gpr rd (if (> (sext 32 (reg gpr rs)) (sext 32 (reg gpr rt))) (reg gpr rs) (reg gpr rt))))
(defmips min (:only :allegrex) (:asm "min" rd rs rt) (:doc "Minimum, signed")
  (set-reg gpr rd (if (< (sext 32 (reg gpr rs)) (sext 32 (reg gpr rt))) (reg gpr rs) (reg gpr rt))))
(defmips sp3nop (:only :allegrex) (:asm "sp3nop") (:doc "(no instruction: SPECIAL3 function 18h, run as nothing)")
  nil)
(defmips seb (:only :allegrex) (:asm "seb" rd rt) (:doc "Sign-Extend Byte")
  (set-reg gpr rd (wrap 32 (sext 8 (reg gpr rt)))))
(defmips seh (:only :allegrex) (:asm "seh" rd rt) (:doc "Sign-Extend Halfword")
  (set-reg gpr rd (wrap 32 (sext 16 (reg gpr rt)))))
(defmips wsbh (:only :allegrex) (:asm "wsbh" rd rt) (:doc "Word Swap Bytes Within Halfwords")
  (let ((x (wrap 32 (reg gpr rt))))
    (set-reg gpr rd (logior (ash (logand x #x00FF00FF) 8) (logand (ash x -8) #x00FF00FF)))))
(defmips wsbw (:only :allegrex) (:asm "wsbw" rd rt) (:doc "Word Swap Bytes Within Word")
  (set-reg gpr rd (bswap 32 (wrap 32 (reg gpr rt)))))
(defmips bitrev (:only :allegrex) (:asm "bitrev" rd rt) (:doc "Bit Reverse")
  (set-reg gpr rd (bitrev 32 (wrap 32 (reg gpr rt)))))
(defmips ror (:only :allegrex) (:asm "ror" rd rt sa) (:doc "Rotate Word Right")
  (set-reg gpr rd (rotr 32 (wrap 32 (reg gpr rt)) sa)))
(defmips rorv (:only :allegrex) (:asm "rorv" rd rt rs) (:doc "Rotate Word Right Variable")
  (set-reg gpr rd (rotr 32 (wrap 32 (reg gpr rt)) (wrap 5 (reg gpr rs)))))

;; EXT and INS: a field at bit sa (its lsb); rd is EXT's size - 1 and INS's msb, as encoded (the
;; assembler takes the fields, not GNU as's size). An INS whose msb is below its lsb is UNPREDICTABLE
;; [MIPS32R2]; the Allegrex's mask is then the msb's, shifted down and up by lsb ([PPSSPP] ins).
(defmips ext (:only :allegrex) (:asm "ext" rt rs sa rd) (:doc "Extract Bit Field")
  (set-reg gpr rt (logand (ash (wrap 32 (reg gpr rs)) (- sa)) (- (ash 1 (+ rd 1)) 1))))
(defmips ins (:only :allegrex) (:asm "ins" rt rs sa rd) (:doc "Insert Bit Field")
  (let* ((src (ash (- (ash 1 (+ rd 1)) 1) (- sa)))
         (dst (wrap 32 (ash src sa))))
    (set-reg gpr rt (logior (logand (wrap 32 (reg gpr rt)) (logxor dst #xFFFFFFFF))
                            (wrap 32 (ash (logand (wrap 32 (reg gpr rs)) src) sa))))))

;; DIVU: by zero, HI the dividend and LO FFFFh for a dividend up to FFFFh, FFFFFFFFh above
;; ([PPSSPP] divu, cpu/cpu_alu/cpu_div)
(defmips divu (:only :allegrex) (:asm "divu" rs rt) (:doc "Divide Unsigned Word")
  (let ((n (wrap 32 (reg gpr rs))) (d (wrap 32 (reg gpr rt))))
    (if (= d 0)
        (progn (set-reg lo (if (<= n #xFFFF) #xFFFF #xFFFFFFFF)) (set-reg hi n))
        (let ((q (truncate n d)))
          (progn (set-reg lo q) (set-reg hi (- n (* q d))))))))

;; MADD MADDU MSUB MSUBU: HI:LO plus or minus the 64-bit product of the words (alxenc.lisp: the
;; R5900's MADD has a destination register, the Allegrex's none)
(defmacro alx-macc (sign op)
  `(let* ((x ,(if (eq sign :signed) '(sext 32 (reg gpr rs)) '(wrap 32 (reg gpr rs))))
          (y ,(if (eq sign :signed) '(sext 32 (reg gpr rt)) '(wrap 32 (reg gpr rt))))
          (acc (logior (ash (wrap 32 (reg hi)) 32) (wrap 32 (reg lo))))
          (r (wrap 64 (,op acc (* x y)))))
     (progn (set-reg lo (wrap 32 r)) (set-reg hi (ash r -32)))))
(defmips madd (:only :allegrex) (:asm "madd" rs rt) (:doc "Multiply and Add Word to Hi, Lo")
  (alx-macc :signed +))
(defmips maddu (:only :allegrex) (:asm "maddu" rs rt) (:doc "Multiply and Add Unsigned Word to Hi, Lo")
  (alx-macc :unsigned +))
(defmips msub (:only :allegrex) (:asm "msub" rs rt) (:doc "Multiply and Subtract Word to Hi, Lo")
  (alx-macc :signed -))
(defmips msubu (:only :allegrex) (:asm "msubu" rs rt) (:doc "Multiply and Subtract Unsigned Word to Hi, Lo")
  (alx-macc :unsigned -))

;; MFIC and MTIC: the interrupt controller's enable, register 0 alone; only bit 0 counts (MTIC 2
;; disables) [PPSSPP]. The PSP machine reads it (mips-ic) to deliver an interrupt.
(defmips mfic (:only :allegrex) (:asm "mfic" rt rd) (:doc "Move from Interrupt Controller")
  (if (/= rd 0) (alx-refuse +alx-why-ic+) (set-reg gpr rt (mips-ic cpu))))
(defmips mtic (:only :allegrex) (:asm "mtic" rt rd) (:doc "Move to Interrupt Controller")
  (if (/= rd 0) (alx-refuse +alx-why-ic+) (setf (mips-ic cpu) (logand (reg gpr rt) 1))))

;; LL and SC on one CPU: SC checks its address, stores while the link LL set holds and writes rt the
;; link [MIPS32R2]; ERET clears the link (the PSP machine's exception return, [PPSSPP] Int_Eret)
(defmips ll (:only :allegrex) (:asm "ll" rt (simm imm) rs) (:doc "Load Linked Word")
  (with-vaddr (a (vaddr rs imm) :load 4)
    (set-reg gpr rt (mem 32 a))
    (setf (mips-llbit cpu) 1)))
(defmips sc (:only :allegrex) (:asm "sc" rt (simm imm) rs) (:doc "Store Conditional Word")
  (with-vaddr (a (vaddr rs imm) :store 4)
    (when (= (mips-llbit cpu) 1) (set-mem 32 a (reg gpr rt)))
    (set-reg gpr rt (mips-llbit cpu))))

;; CACHE: the description holds no cache and its memory is coherent, so no operation changes what a
;; program reads (the PSP machine's DMA and the GE read memory as the CPU wrote it)
(defmips cache (:only :allegrex) (:asm "cache" op (simm imm) rs) (:doc "Cache Operation") nil)

(defmips dbreak (:only :allegrex) (:asm "dbreak") (:doc "Debug Breakpoint") (alx-refuse +alx-why-debug+))
(defmips dret (:only :allegrex) (:asm "dret") (:doc "Debug Return") (alx-refuse +alx-why-debug+))
(defmips mfdr (:only :allegrex) (:asm "mfdr" rt rd) (:doc "Move from Debug Register") (alx-refuse +alx-why-debug+))
(defmips mtdr (:only :allegrex) (:asm "mtdr" rt rd) (:doc "Move to Debug Register") (alx-refuse +alx-why-debug+))
(defmips jalx (:only :allegrex) (:asm "jalx" (j-abs target)) (:doc "(no MIPS16 on the Allegrex)")
  (alx-refuse +alx-why-reserved+))
(defmips c3 (:only :allegrex) (:asm "c3" cofun) (:doc "(no coprocessor 3 on the Allegrex)")
  (alx-refuse +alx-why-reserved+))
;; C1: a coprocessor 1 word that is none of the FPU's instructions below (binutils' generic encoding)
(defmips c1 (:only :allegrex) (:asm "c1" cofun) (:doc "(no such FPU operation on the Allegrex)")
  (alx-refuse +alx-why-reserved+))

;; coprocessor 0: the kernel's (exceptions, interrupts, the cache tags), described with the PSP machine
(defmacro define-alx-cop0 ()
  `(progn
     ,@(loop for (name asm) in '((mfc0 (rt rd)) (mtc0 (rt rd)) (cfc0 (rt rd)) (ctc0 (rt rd)) (eret ())
                                 (tlbp ()) (tlbr ()) (tlbwi ()) (tlbwr ()) (c0 (cofun))
                                 (bc0f ((b-rel offset))) (bc0t ((b-rel offset)))
                                 (bc0fl ((b-rel offset))) (bc0tl ((b-rel offset))))
             collect `(defmips ,name (:only :allegrex) (:asm ,(string-downcase (symbol-name name)) ,@asm)
                        (:doc "Coprocessor 0 (the kernel's)")
                        (alx-refuse +alx-why-cop0+)))))
(define-alx-cop0)

;;; ---- the FPU ---------------------------------------------------------------------------

;; FCR31's FS (header)
(defmacro alx-fs () '(/= (logand (mips-fcr31 cpu) #x1000000) 0))
;; R, rounded in FCR31's mode, flushed under FS when RZ, the same result rounded toward zero, is
;; tiny (header)
(defmacro alx-out (r rz)
  `(let ((r ,r) (rz ,rz))
     (if (and (alx-fs) (= (ldb (byte 8 23) rz) 0) (or (/= (logand rz #x7FFFFFFF) 0) (/= (logand r #x7FFFFFFF) 0)))
         (logand r #x80000000)
         r)))

;; an arithmetic operation OP of the operands ARGS: Cause cleared, its conditions signalled, fd written
;; unless one raised the FPE; a NaN operand is the result, the first one, quieted (header)
(defmacro alx-fop (op &rest args)
  (let ((vars (mapcar (lambda (a) (declare (ignore a)) (gensym "A")) args)) (rm (gensym "RM")))
    `(let* ((,rm (fp-rm)) ,@(mapcar (lambda (v a) `(,v ,a)) vars args))
       (fp-clear-cause)
       (when (= (mips-fp-raise cpu (mips-fp-flags (fflags ,op :f32 ,rm ,@vars))) 0)
         (set-reg fpr fd (cond ,@(loop for v in vars collect `((fnan-p :f32 ,v) (fquiet :f32 ,v)))
                               ((or ,@(loop for v in vars collect `(fzero-p :f32 ,v)))
                                (,op :f32 ,rm ,@vars))
                               (t (alx-out (,op :f32 ,rm ,@vars) (,op :f32 2 ,@vars)))))))))

(defmips add.s (:only :allegrex) (:asm "add.s" fd fs ft) (:doc "Floating Point Add, single")
  (alx-fop fadd (reg fpr fs) (reg fpr ft)))
(defmips sub.s (:only :allegrex) (:asm "sub.s" fd fs ft) (:doc "Floating Point Subtract, single")
  (alx-fop fsub (reg fpr fs) (reg fpr ft)))
(defmips mul.s (:only :allegrex) (:asm "mul.s" fd fs ft) (:doc "Floating Point Multiply, single")
  (alx-fop fmul (reg fpr fs) (reg fpr ft)))
(defmips div.s (:only :allegrex) (:asm "div.s" fd fs ft) (:doc "Floating Point Divide, single")
  (alx-fop fdiv (reg fpr fs) (reg fpr ft)))
(defmips sqrt.s (:only :allegrex) (:asm "sqrt.s" fd fs) (:doc "Floating Point Square Root, single")
  (alx-fop fsqrt (reg fpr fs)))
;; ABS, NEG and MOV change the sign bit alone, with no condition
(defmips abs.s (:only :allegrex) (:asm "abs.s" fd fs) (:doc "Floating Point Absolute Value, single")
  (set-reg fpr fd (fabs :f32 (reg fpr fs))))
(defmips neg.s (:only :allegrex) (:asm "neg.s" fd fs) (:doc "Floating Point Negate, single")
  (set-reg fpr fd (fneg :f32 (reg fpr fs))))
(defmips mov.s (:only :allegrex) (:asm "mov.s" fd fs) (:doc "Floating Point Move, single")
  (set-reg fpr fd (reg fpr fs)))
(defmips cvt.s.w (:only :allegrex) (:asm "cvt.s.w" fd fs) (:doc "Floating Point Convert to Single, from word")
  (let ((rm (fp-rm)) (i (sext 32 (reg fpr fs))))
    (fp-clear-cause)
    (when (= (mips-fp-raise cpu (mips-fp-flags (fflags int-to-f :f32 rm i))) 0)
      (set-reg fpr fd (int-to-f :f32 rm i)))))

;; a conversion to a word in rounding RM (core's code), saturated, a NaN 7FFFFFFFh (header)
(defmacro alx-to-word (rm)
  `(let* ((r ,rm) (a (reg fpr fs)))
     (fp-clear-cause)
     (when (= (mips-fp-raise cpu (mips-fp-flags (fflags fcvt-to-int :f32 r a #x-80000000 #x7FFFFFFF))) 0)
       (set-reg fpr fd (if (fnan-p :f32 a) #x7FFFFFFF (wrap 32 (fcvt-to-int :f32 r a #x-80000000 #x7FFFFFFF)))))))
(defmips cvt.w.s (:only :allegrex) (:asm "cvt.w.s" fd fs) (:doc "Floating Point Convert to Word, in FCR31's rounding")
  (alx-to-word (fp-rm)))
(defmips round.w.s (:only :allegrex) (:asm "round.w.s" fd fs) (:doc "Floating Point Round to Word, ties to even")
  (alx-to-word 0))
(defmips trunc.w.s (:only :allegrex) (:asm "trunc.w.s" fd fs) (:doc "Floating Point Truncate to Word")
  (alx-to-word 2))
(defmips ceil.w.s (:only :allegrex) (:asm "ceil.w.s" fd fs) (:doc "Floating Point Ceiling to Word")
  (alx-to-word 3))
(defmips floor.w.s (:only :allegrex) (:asm "floor.w.s" fd fs) (:doc "Floating Point Floor to Word")
  (alx-to-word 4))

;; C.cond.S: cond's bit 0 true when unordered, 1 when equal, 2 when less; a cond from 8 up is
;; signaling, invalid on any NaN [MIPS32R2] C.cond.fmt; the others signal nothing, a signaling NaN
;; included ([PSPAUTOTESTS] cpu/fpu/fpu: C.UN.S of 7FBFFFFFh goes on with invalid enabled); the
;; condition is left as it was when the FPE is raised
(defmacro define-alx-compares ()
  `(progn
     ,@(loop for name in '(c.f.s c.un.s c.eq.s c.ueq.s c.olt.s c.ult.s c.ole.s c.ule.s
                           c.sf.s c.ngle.s c.seq.s c.ngl.s c.lt.s c.nge.s c.le.s c.ngt.s)
             for cond from 0
             collect `(defmips ,name (:only :allegrex) (:asm ,(string-downcase (symbol-name name)) fs ft)
                        (:doc "Floating Point Compare, single")
                        (let* ((a (reg fpr fs)) (b (reg fpr ft)) (un (funord :f32 a b)))
                          (fp-clear-cause)
                          (when (= (mips-fp-raise cpu ,(if (>= cond 8) '(if (= un 1) +fcsr-v+ 0) 0)) 0)
                            (setf (mips-fcco cpu) (reg-field fcr31 c) (mips-fcch cpu) 2)
                            (set-reg-field fcr31 c
                                           (logior ,(if (logbitp 0 cond) 'un 0)
                                                   ,(if (logbitp 1 cond) '(feq :f32 a b) 0)
                                                   ,(if (logbitp 2 cond) '(flt :f32 a b) 0)))))))))
(define-alx-compares)

;;; ---- a branch or jump in the delay slot of another ([PSPAUTOTESTS] cpu/delayslot/branch) -----
;;; MIPS leaves it unpredictable; the Allegrex, for an outer O and an inner I in its slot:
;;;  - O a taken jump (J JAL JR JALR): a taken I goes to its own target at once, O's target not
;;;    run; a link of I's, taken or not, is O's target.
;;;  - O a taken conditional branch: a jump in I is no jump (its link stays I's address plus 8), O's
;;;    target runs; a taken conditional I goes to its own target at once.
;;;  - either: an I not taken leaves O's target to run, a likely one too.
;;;  - O a likely branch not taken: I is annulled, but for a jump, which still jumps, its delay slot
;;;    the instruction after it, and writes no link.
;;; ALLEGREX-STEP-PRE keeps O's target (npc as I starts) while slotk says I is in a taken one's
;;; slot (1 a jump's, 2 a conditional branch's); ALLEGREX-STEP-POST sets it after O and fixes the
;;; flow after I.

;; the branch kind of instruction word W: 0 none, 1 a jump, 2 a conditional branch; plus 4 when it is
;; a likely one, 8 when it links
(defun alx-bclass (w)
  (declare (type (unsigned-byte 32) w))
  (let ((op (ldb (byte 6 26) w)) (rs (ldb (byte 5 21) w)) (rt (ldb (byte 5 16) w)))
    (case op
      (0 (case (ldb (byte 6 0) w) (8 1) (9 9) (t 0)))                         ; JR JALR
      (1 (if (or (< rt 4) (and (>= rt 16) (< rt 20)))                         ; BLTZ BGEZ ... BGEZALL
             (logior 2 (if (logbitp 1 rt) 4 0) (if (logbitp 4 rt) 8 0))
             0))
      (2 1) (3 9)                                                               ; J JAL
      ((4 5 6 7) 2) ((20 21 22 23) 6)                                           ; BEQ ... BGTZL
      ((17 18) (if (= rs 8) (logior 2 (if (logbitp 17 w) 4 0)) 0))              ; BC1x, BVF BVT
      (t 0))))

(defun alx-slot-post (cpu insn)
  (declare (type mips cpu) (type (unsigned-byte 32) insn))
  (let ((k (mips-slotk cpu)))
    (setf (mips-slotk cpu) 0)
    (when (= (mips-exc cpu) 0)
      (cond ((/= k 0)
             (let ((c (alx-bclass insn)))
               (when (/= c 0)
                 (let ((a (mips-slota cpu)) (b (mips-nnpc cpu)))
                   (if (and (= (mips-jmp cpu) 1) (or (= k 1) (= (logand c 3) 2)))
                       (setf (mips-npc cpu) b (mips-nnpc cpu) (wrap 32 (+ b 4)))
                       (setf (mips-npc cpu) a (mips-nnpc cpu) (wrap 32 (+ a 4))))
                   (setf (mips-jmp cpu) 0)
                   (when (and (= k 1) (logbitp 3 c))
                     (setf (aref (mips-gpr cpu) (if (= (ldb (byte 6 26) insn) 0) (ldb (byte 5 11) insn) 31)) a))))))
            ((= (mips-jmp cpu) 1)
             (setf (mips-slotk cpu) (if (= (logand (alx-bclass insn) 3) 1) 1 2)))
            ((/= (mips-npc cpu) (wrap 32 (+ (mips-pc cpu) 4)))
             ;; a likely branch not taken skipped its slot: a jump there still jumps, unlinked
             (let* ((slot (wrap 32 (+ (mips-pc cpu) 4))) (w (mips-fetch slot)))
               (when (= (logand (alx-bclass w) 3) 1)
                 (setf (mips-nnpc cpu) (if (= (ldb (byte 6 26) w) 0)
                                           (logandc2 (wrap 32 (aref (mips-gpr cpu) (ldb (byte 5 21) w))) 3)
                                           (logior (logand (mips-npc cpu) #xF0000000) (ash (ldb (byte 26 0) w) 2)))
                       (mips-jmp cpu) 1))))))
    nil))

;; BC1F, BC1T and their likely forms right after a compare see the condition as it was before it,
;; two instructions after it the compare's ([PSPAUTOTESTS] cpu/fpu/fpu_branch_hazard: the step after
;; a compare reads fcco while fcch is 1); after CTC1 at once, as CFC1 after a compare
(defmacro alx-fcc () '(if (= (mips-fcch cpu) 1) (mips-fcco cpu) (reg-field fcr31 c)))
(defmacro allegrex-step-post ()
  '(progn (when (/= (mips-fcch cpu) 0) (setf (mips-fcch cpu) (- (mips-fcch cpu) 1)))
          (alx-slot-post cpu insn)))
(defmacro allegrex-step-pre ()
  '(when (/= (mips-slotk cpu) 0) (setf (mips-slota cpu) (mips-npc cpu))))
(defmips bc1f (:only :allegrex) (:asm "bc1f" (b-rel offset)) (:doc "Branch on FP False")
  (when (= (alx-fcc) 0) (branch-to (branch-target offset))))
(defmips bc1t (:only :allegrex) (:asm "bc1t" (b-rel offset)) (:doc "Branch on FP True")
  (when (= (alx-fcc) 1) (branch-to (branch-target offset))))
(defmips bc1fl (:only :allegrex) (:asm "bc1fl" (b-rel offset)) (:doc "Branch on FP False Likely")
  (if (= (alx-fcc) 0) (branch-to (branch-target offset)) (nullify)))
(defmips bc1tl (:only :allegrex) (:asm "bc1tl" (b-rel offset)) (:doc "Branch on FP True Likely")
  (if (= (alx-fcc) 1) (branch-to (branch-target offset)) (nullify)))

(defmips cfc1 (:only :allegrex) (:asm "cfc1" rt rd) (:doc "Move Control Word from Floating Point")
  (case rd
    (0 (set-reg gpr rt #x3351))
    ((25 26 27 28) (set-reg gpr rt 0))
    (31 (set-reg gpr rt (reg fcr31)))
    (t (alx-refuse +alx-why-fcr+))))
(defmips ctc1 (:only :allegrex) (:asm "ctc1" rt rd) (:doc "Move Control Word to Floating Point")
  (case rd
    (0 nil)
    (31 (set-reg fcr31 (logand (reg gpr rt) #x0181FFFF)) (setf (mips-fcch cpu) 0))
    (t (alx-refuse +alx-why-fcr+))))

;;; ---- coprocessor 2: binutils' generic encodings the VFPU's (vfpu.lisp) leave ---------------

(defmacro define-alx-cop2 ()
  `(progn
     ,@(loop for (name asm) in '((mfc2 (rt rd)) (mtc2 (rt rd)) (cfc2 (rt rd)) (ctc2 (rt rd)) (c2 (cofun)))
             collect `(defmips ,name (:only :allegrex) (:asm ,(string-downcase (symbol-name name)) ,@asm)
                        (:doc "Coprocessor 2 (the VFPU)")
                        (alx-refuse +alx-why-vfpu+)))))
(define-alx-cop2)
