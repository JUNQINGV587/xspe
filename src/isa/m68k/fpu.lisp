;;;; fpu.lisp - the 680x0 floating-point unit: the 68881/68882 coprocessor, the 68040's and 68060's built-in FPUs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] 1.6, 3.2-3.4, chapter 5; [MC68881UM]; [MC68040UM];
;;;; [MC68060UM]; Motorola's FPSP040 and IFPSP060 [FPSP040] [IFPSP060]: the
;;;; software that completes what the 68040 and 68060 leave out, and so
;;;; tells what they leave out. The model's :fpu (model.lisp) is :68881,
;;;; :68882 (a coprocessor at ID 1 of a 68020 or 68030), :m68040 or :m68060.
;;;;
;;;; The registers (state.lisp): FP0-FP7 in the extended format (core's
;;;; :ext68k, src/core/float.lisp: sign and exponent in bits 79-64, the
;;;; mantissa with its integer bit in 63-0), FPCR (exception enables 15-8,
;;;; rounding precision 7-6, rounding mode 5-4), FPSR (condition code byte
;;;; N Z I NAN in 27-24, quotient 23-16, exception status 15-8: BSUN SNAN
;;;; OPERR OVFL UNFL DZ INEX2 INEX1, accrued 7-3: IOP OVFL UNFL DZ INEX),
;;;; FPIAR.
;;;;
;;;; The instructions are the coprocessor's general instructions, decoded
;;;; from their command word as the FPU decodes it: bits 15-13 the opclass
;;;; (000 register to register, 010 <ea> to register, 011 register to
;;;; <ea>, 100 and 101 the control registers, 110 and 111 FMOVEM), 12-10
;;;; the source register or format (L S X P W D B; 111 with 010 is
;;;; FMOVECR), 9-7 the destination, 6-0 the operation. Every encoding of
;;;; binutils' table that is an FPU instruction is DEFINE-FPU's: its body
;;;; calls the decoder of its kind.
;;;;
;;;; An arithmetic instruction (opclass 000, 010, 011): FPIAR gets its
;;;; address, the exception status byte is cleared, the operands are read
;;;; (an integer, single or double source is exact in extended), the
;;;; result is rounded by core's primitives to the FPCR's precision
;;;; (extended, single or double: :ext68k, :ext68k/24, :ext68k/53; FSxxx
;;;; and FDxxx force single and double; FSGLMUL and FSGLDIV single in the
;;;; extended range, :ext68k/sgl) in the FPCR's mode, the condition codes
;;;; are set from it, and the accrued byte gathers the status [M68000PM]
;;;; 1.6.4: IOP from SNAN and OPERR, OVFL, UNFL from UNFL and INEX2, DZ,
;;;; INEX from INEX1, INEX2 and OVFL. Precision 3 (reserved) is taken as
;;;; extended *(unverified)*.
;;;;
;;;; NaNs [M68000PM] 3.4 (as QEMU's target/m68k quotes it): a signaling
;;;; NaN operand sets SNAN and is quieted; if one operand is a NaN it is
;;;; the result; if both are, the destination's. An invalid operation
;;;; (OPERR) gives the default NaN, 7FFF FFFFFFFFFFFFFFFF ([M68000PM]
;;;; 1.6.5; [QEMU-M68K] cpu.c: the default NaN pattern 0b01111111, and the
;;;; registers' value after a reset).
;;;; UNFL: the result is tiny, before rounding, whether exact or not; the
;;;; accrued UNFL needs INEX2 too *(unverified: [M68000PM] 1.6.4 from
;;;; memory; Motorola's FPSP040 denormalizes the intermediate result before
;;;; it rounds, round.S)*.
;;;;
;;;; Moves out (opclass 011) to an integer: rounded in the FPCR's mode; a
;;;; value out of range or an infinity sets OPERR and writes the largest
;;;; integer of its sign, a NaN sets OPERR and writes the high bits of its
;;;; mantissa ([FPSP040] x_operr.S: "for 68881 compatibility",
;;;; store_max, operr_nan). The condition codes are not changed.
;;;;
;;;; FMOVECR: the 6888x's constant ROM at the documented offsets ($00 pi,
;;;; $0B-$0F, $30-$3F [M68000PM] FMOVECR), rounded to the FPCR's
;;;; precision and mode (INEX2 when inexact). The constants are 128-bit
;;;; truncations with a sticky bit, computed with MPFR 4.2.2 [MPFR]
;;;; (round to nearest gives QEMU's fpu_rom). The other offsets hold
;;;; undocumented values: refused.
;;;;
;;;; The conditional instructions (FBcc, FScc, FDBcc, FTRAPcc) test the
;;;; condition code byte with the 32 predicates of [M68000PM] table 3-23;
;;;; the IEEE-nonaware ones ($10-$1F) set BSUN (and IOP) on a NaN. FBcc's
;;;; displacement is from the address of its first extension word, FDBcc's
;;;; from that of its displacement word (both as GNU as 2.44 encodes them).
;;;;
;;;; FSAVE and FRESTORE (privileged): the FPU is null after a reset or a
;;;; FRESTORE of a null frame, idle after any other FP instruction. The
;;;; frames: null, 4 bytes of 0 (68060: 12 bytes, byte 2 0); idle: the
;;;; 68881's $1F18 (28 bytes), the 68882's $1F38 (60 bytes), the 68040's
;;;; $4100 (4 bytes), the 68060's 12 bytes with $60 in byte 2. Linux
;;;; checks the same versions and sizes ([LINUX-M68K-SIGNAL]: 68881 $18/$B4, 68882 $38/$D4, 68040 $00/$28/$60,
;;;; 68060 byte 2 $00/$60/$E0). The idle frame's internal registers are
;;;; written 0, its BIU flags long with bit 27 set: no exception pending
;;;; (signal.c sets that bit to clear one). FRESTORE of a null frame resets
;;;; the FPU (FPCR, FPSR, FPIAR 0, FP0-FP7 the default NaN); of an idle
;;;; frame, nothing visible; of another version or size, a format error
;;;; (vector 14).
;;;;
;;;; The 68040 and 68060 implement a subset ([FPSP040] tbldo.S lists what
;;;; the package emulates): FMOVE, FSQRT, FABS, FNEG, FADD, FSUB, FMUL,
;;;; FDIV, FSGLMUL, FSGLDIV, FCMP, FTST and the FSxxx/FDxxx forms; the
;;;; 68060 also FINT and FINTRZ. Another operation (and FMOVECR) is an
;;;; unimplemented instruction: vector 11, a format 2 frame with the next
;;;; instruction's PC and the effective address ([IFPSP060] fpsp.S, "FP
;;;; UNIMPLEMENTED INSTRUCTION STACK FRAME"; the 68040's is the same six
;;;; words, [FPSP040] x_unimp.S *(unverified for the PC)*). The 68040's
;;;; FSAVE then gives the "unimp" frame ($4128, 44 bytes, the offsets of
;;;; fpsp.h): STAG at 4, CMDREG1B at 8, DTAG at 12, the E1 flag in byte 16,
;;;; FPTEMP (the destination) at 20, ETEMP (the source) at 32, extended in
;;;; memory form; its other fields 0. The 68060 also leaves FScc, FDBcc and
;;;; FTRAPcc to software (same exception), and an immediate extended or
;;;; packed source, FMOVEM.X with a dynamic list and FMOVEM.L of an
;;;; immediate to more than one control register are unimplemented
;;;; effective addresses (vector 60, format 0, the instruction's PC)
;;;; ([IFPSP060] fpsp.S, _fpsp_effadd). After an unimplemented
;;;; instruction exception the 68060's FPU stays as it was (fpsp.S: "the
;;;; !NULL bit does not get set").
;;;;
;;;; Refused, named (m68k-refused, state.lisp):
;;;;   +refused-fp-trap+    an enabled FP exception: the 6888x's
;;;;        pre-instruction protocol and the exceptional FSAVE frames, the
;;;;        68040's and 68060's exception frames and operands, are not
;;;;        described
;;;;   +refused-fp-unsupp+  on the 68040 and 68060: a denormal, unnormal or
;;;;        packed operand (the unimplemented data type exception, vector
;;;;        55, whose resumption the 68040 makes from a busy frame), and a
;;;;        result that overflows or underflows (the 68060 takes those
;;;;        exceptions even when disabled, [IFPSP060] _fpsp_unfl)
;;;;   +refused-fp-busy+    FRESTORE of a busy frame
;;;;   +refused-fpu+        packed decimal; the transcendental operations;
;;;;        FMOVECR's undocumented offsets
;;;; LLE-only parts: none.

(in-package :isa.m68k)

;;; ---- FPSR and FPCR ------------------------------------------------------------------

(defconstant +fp-bsun+ #x8000)
(defconstant +fp-snan+ #x4000)
(defconstant +fp-operr+ #x2000)
(defconstant +fp-ovfl+ #x1000)
(defconstant +fp-unfl+ #x800)
(defconstant +fp-dz+ #x400)
(defconstant +fp-inex2+ #x200)
(defconstant +fp-inex1+ #x100)
(defconstant +fp-cc-n+ #x08000000)
(defconstant +fp-cc-z+ #x04000000)
(defconstant +fp-cc-i+ #x02000000)
(defconstant +fp-cc-nan+ #x01000000)
(defconstant +fpcr-mask+ #x0000FFF0)
(defconstant +fpsr-mask+ #x0FFFFFF8)
;; the default NaN [M68000PM] 1.6.5
(defconstant +x-default-nan+ #x7FFFFFFFFFFFFFFFFFFF)

;; the FPCR's rounding mode as core's code: RN 0, RZ 1, RM 2, RP 3
(defmacro fp-rm () `(case (reg-field fpcr rnd) (0 0) (1 2) (2 4) (t 3)))

(defmacro fp-exc (bits) `(set-reg fpsr (logior (reg fpsr) ,bits)))

;; core's flags (float.lisp) as the exception status byte
(defmacro fp-core-exc (f)
  `(let ((g ,f))
     (logior (if (/= (logand g +fflag-invalid+) 0) +fp-operr+ 0)
             (if (/= (logand g +fflag-divzero+) 0) +fp-dz+ 0)
             (if (/= (logand g +fflag-overflow+) 0) +fp-ovfl+ 0)
             (if (/= (logand g +fflag-underflow+) 0) +fp-unfl+ 0)
             (if (/= (logand g +fflag-inexact+) 0) +fp-inex2+ 0))))

;; FMT bound in BODY to the format of precision SEL: 0 the FPCR's, 1
;; single, 2 double, 3 single in the extended range
(defmacro with-fp-fmt ((fmt sel) &body body)
  (let ((s (gensym "SEL")))
    `(let ((,s (let ((x ,sel)) (if (= x 0) (case (reg-field fpcr prec) (1 1) (2 2) (t 0)) x))))
       (case ,s
         (1 ,(subst :ext68k/24 fmt `(progn ,@body)))
         (2 ,(subst :ext68k/53 fmt `(progn ,@body)))
         (3 ,(subst :ext68k/sgl fmt `(progn ,@body)))
         (t ,(subst :ext68k fmt `(progn ,@body)))))))

(defmacro x-nan-p (x) `(fnan-p :ext68k ,x))
(defmacro x-snan-p (x) `(fsnan-p :ext68k ,x))
(defmacro x-quiet (x) `(fquiet :ext68k ,x))

;; the condition code byte of the value R
(defmacro fp-cc-of (r)
  `(let ((x ,r))
     (logior (ash (fsign :ext68k x) 27)
             (cond ((x-nan-p x) +fp-cc-nan+)
                   ((finf-p :ext68k x) +fp-cc-i+)
                   ((fzero-p :ext68k x) +fp-cc-z+)
                   (t 0)))))
(defmacro fp-set-cc (r) `(set-reg fpsr (logior (logand (reg fpsr) #x00FFFFFF) (fp-cc-of ,r))))

;; is the finite nonzero R below the least normal value of FMT? (UNFL of an exact result)
(defmacro fp-tiny-p (fmt r)
  `(let ((x ,r))
     (and (not (x-nan-p x)) (not (finf-p :ext68k x)) (not (fzero-p :ext68k x))
          (< (+ (funit-exp :ext68k x) (integer-length (fsig :ext68k x)) -1)
             ,(cond ((member fmt '(:ext68k :ext68k/sgl)) -16383) ((eq fmt :ext68k/24) -126) (t -1022))))))

;; the status of a rounded result R of core's flags F in FMT: core's flags
;; (tininess before rounding), and UNFL for an exact tiny result; an
;; invalid result is the default NaN
(defmacro fp-result (fmt r f)
  `(let ((x ,r) (g ,f))
     (fp-exc (logior (fp-core-exc g) (if (fp-tiny-p ,fmt x) +fp-unfl+ 0)))
     (if (/= (logand g +fflag-invalid+) 0) +x-default-nan+ x)))

;; the NaN result of a dyadic operation on D (destination) and S
(defmacro fp-nan2 (d s)
  `(let ((dd ,d) (ss ,s))
     (when (or (x-snan-p dd) (x-snan-p ss)) (fp-exc +fp-snan+))
     (x-quiet (if (x-nan-p dd) dd ss))))
(defmacro fp-nan1 (s)
  `(let ((ss ,s))
     (when (x-snan-p ss) (fp-exc +fp-snan+))
     (x-quiet ss)))

;; core primitive OP on (D S) or (S), rounded to FMT in the FPCR's mode
(defmacro fp-op2 (op fmt d s)
  `(if (or (x-nan-p ,d) (x-nan-p ,s))
       (fp-nan2 ,d ,s)
       (fp-result ,fmt (,op ,fmt (fp-rm) ,d ,s) (fflags ,op ,fmt (fp-rm) ,d ,s :tiny :before))))
(defmacro fp-op1 (op fmt s)
  `(if (x-nan-p ,s)
       (fp-nan1 ,s)
       (fp-result ,fmt (,op ,fmt (fp-rm) ,s) (fflags ,op ,fmt (fp-rm) ,s :tiny :before))))
;; S rounded to FMT (FMOVE, FABS, FNEG of a value already extended)
(defmacro fp-round (fmt s)
  `(if (x-nan-p ,s)
       (fp-nan1 ,s)
       (fp-result ,fmt (fcvt ,fmt :ext68k (fp-rm) ,s) (fflags fcvt ,fmt :ext68k (fp-rm) ,s :tiny :before))))
;; the exact (-1)^SIGN * SIG * 2^EXP rounded to FMT
(defmacro fp-parts (fmt sign exp sig)
  `(fp-result ,fmt (fround-parts ,fmt (fp-rm) ,sign ,exp ,sig)
              (fflags fround-parts ,fmt (fp-rm) ,sign ,exp ,sig :tiny :before)))

;; the start and the end of an arithmetic instruction
(defmacro fp-begin ()
  `(progn (set-reg fpiar (m68k-pc cpu))
          (set-reg fpsr (logand (reg fpsr) #xFFFF00FF))))
(defm68kfn fp-end ()
  (let* ((s (reg fpsr))
         (acc (logior (if (/= (logand s (logior +fp-snan+ +fp-operr+)) 0) #x80 0)
                      (if (/= (logand s +fp-ovfl+) 0) #x40 0)
                      (if (and (/= (logand s +fp-unfl+) 0) (/= (logand s +fp-inex2+) 0)) #x20 0)
                      (if (/= (logand s +fp-dz+) 0) #x10 0)
                      (if (/= (logand s (logior +fp-inex1+ +fp-inex2+ +fp-ovfl+)) 0) #x08 0))))
    (set-reg fpsr (logior s acc))
    (when (/= (logand s (reg fpcr) #xFF00) 0) (refuse +refused-fp-trap+))
    (prop-case :fpu
      ((:m68040 :m68060)
       (when (/= (logand s (logior +fp-ovfl+ +fp-unfl+)) 0) (refuse +refused-fp-unsupp+)))
      (t nil))
    0))

;; the FPU is no longer null (FSAVE, exec.lisp's reset)
(defmacro fp-touch () `(setf (m68k-fpstate cpu) 1))

;;; ---- operands ------------------------------------------------------------------------
;;;
;;; The formats of an operand in memory [M68000PM] 1.6: 0 L, 1 S, 2 X (96
;;; bits: sign and exponent, 16 bits unused, the mantissa), 3 P (packed
;;; decimal), 4 W, 5 D, 6 B; their sizes.

(defmacro fp-format-bytes (f) `(case ,f (0 4) (1 4) (2 12) (3 12) (4 2) (5 8) (t 1)))

;; a 32-bit read at LOC + OFF (data or program space)
(defmacro fp-rd32 (loc off)
  `(if (= (loc-kind ,loc) 2) (rd 32 (+ (loc-val ,loc) ,off)) (rd-fc 32 (+ (loc-val ,loc) ,off) (prog-fc))))

;; single and double bits in extended, exactly; a NaN keeps its payload
;; and its quiet bit (bit 62)
(defmacro x-of-single (v)
  `(let ((s ,v))
     (if (fnan-p :f32 s)
         (logior (ash (bit-at s 31) 79) (ash #x7FFF 64) (ash 1 63) (ash (bit-field s 0 23) 40))
         (fcvt :ext68k :f32 0 s))))
(defmacro x-of-double (v)
  `(let ((s ,v))
     (if (fnan-p :f64 s)
         (logior (ash (bit-at s 63) 79) (ash #x7FFF 64) (ash 1 63) (ash (bit-field s 0 52) 11))
         (fcvt :ext68k :f64 0 s))))

;; on the 68040 and 68060, a denormal or unnormal source is an unsupported data type
(defmacro fp-unsupp-check (x)
  `(prop-case :fpu
     ((:m68040 :m68060)
      (let ((v ,x))
        (when (and (not (x-nan-p v)) (not (finf-p :ext68k v)) (not (fzero-p :ext68k v))
                   (or (= (bit-field v 64 15) 0) (= (bit-at v 63) 0)))
          (refuse +refused-fp-unsupp+))))
     (t nil)))

;; the source operand of format F at LOC, in extended
(defm68kfn (fp-load (unsigned-byte 80)) ((f (unsigned-byte 3)) (loc (unsigned-byte 34)))
  (if (< (loc-kind loc) 2)
      ;; a data register: B W L S only (another format is not an operand there)
      (let ((v (reg d (wrap 3 loc))))
        (case f
          (0 (int-to-f :ext68k 0 (sext 32 v)))
          (1 (x-of-single v))
          (4 (int-to-f :ext68k 0 (sext 16 (wrap 16 v))))
          (6 (int-to-f :ext68k 0 (sext 8 (wrap 8 v))))
          (t (progn (raise :line-f) 0))))
      (case f
        (0 (let ((v (fp-rd32 loc 0))) (int-to-f :ext68k 0 (sext 32 v))))
        (1 (let ((v (fp-rd32 loc 0))) (x-of-single v)))
        (2 (let* ((se (bit-field (fp-rd32 loc 0) 16 16)) (hi (fp-rd32 loc 4)) (lo (fp-rd32 loc 8)))
             (logior (ash se 64) (ash hi 32) lo)))
        (3 (progn (refuse +refused-fpu+) 0))           ; packed decimal: not described yet
        (4 (let ((v (loc-read 16 loc))) (int-to-f :ext68k 0 (sext 16 v))))
        (5 (let* ((hi (fp-rd32 loc 0)) (lo (fp-rd32 loc 4))) (x-of-double (logior (ash hi 32) lo))))
        (6 (let ((v (loc-read 8 loc))) (int-to-f :ext68k 0 (sext 8 v))))
        (t (progn (raise :line-f) 0)))))

;; the effective address of the instruction (the opcode's mode and register) for BYTES
(defmacro fp-ea (bytes)
  `(mcall ea (bit-field (m68k-ir cpu) 3 3) (bit-field (m68k-ir cpu) 0 3) ,bytes))

;; a 96-bit extended value X at the address A
(defmacro fp-wr-x (a x)
  `(let ((aa ,a) (xx ,x))
     (wr 32 aa (ash (bit-field xx 64 16) 16))
     (wr 32 (+ aa 4) (bit-field xx 32 32))
     (wr 32 (+ aa 8) (bit-field xx 0 32))))
(defmacro fp-rd-x (a)
  `(let* ((aa ,a) (se (bit-field (rd 32 aa) 16 16)) (hi (rd 32 (+ aa 4))) (lo (rd 32 (+ aa 8))))
     (logior (ash se 64) (ash hi 32) lo)))

;;; ---- the operations ------------------------------------------------------------------

;; the opmodes the model executes: 0 yes, 1 unimplemented (the 68040's
;; and 68060's software), 2 not described yet (refused)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *fp-transcendental*
    '(#x02 #x06 #x08 #x09 #x0A #x0C #x0D #x0E #x0F #x10 #x11 #x12 #x14 #x15 #x16 #x19 #x1C #x1D
      #x30 #x31 #x32 #x33 #x34 #x35 #x36 #x37))
  (defparameter *fp-040-ops*
    '(#x00 #x04 #x18 #x1A #x20 #x22 #x23 #x24 #x27 #x28 #x38 #x3A
      #x40 #x41 #x44 #x45 #x58 #x5A #x5C #x5E #x60 #x62 #x63 #x64 #x66 #x67 #x68 #x6C))
)

(defmacro fp-op-kind (op &environment env)
  (case (env-model-prop env :fpu)
    (:m68040 `(case ,op (,*fp-040-ops* 0) (t 1)))
    (:m68060 `(case ,op (,(list* 1 3 *fp-040-ops*) 0) (t 1)))
    (t `(case ,op (,*fp-transcendental* 2) (t 0)))))

;; the precision an opmode forces: 0 the FPCR's, 1 single (FSxxx), 2
;; double (FDxxx), 3 single in the extended range (FSGLDIV, FSGLMUL)
(defmacro fp-op-prec (op)
  `(let ((o ,op))
     (cond ((or (= o #x24) (= o #x27)) 3)
           ((< o #x40) 0)
           ((= (bit-at o 2) 1) 2)
           (t 1))))

;; the operation of an FSxxx/FDxxx opmode
(defmacro fp-op-base (op)
  `(let ((o ,op))
     (if (< o #x40)
         o
         (case o ((#x40 #x44) #x00) ((#x41 #x45) #x04) ((#x58 #x5C) #x18) ((#x5A #x5E) #x1A)
                 ((#x60 #x64) #x20) ((#x62 #x66) #x22) ((#x63 #x67) #x23) ((#x68 #x6C) #x28) (t o)))))

;; X truncated to single precision in the extended range (FSGLMUL's and
;; FSGLDIV's operands; [QEMU-M68K] fpu_helper.c, fsglmul and fsgldiv)
(defmacro fp-sgl-trunc (x)
  `(let ((v ,x))
     (if (or (x-nan-p v) (finf-p :ext68k v) (fzero-p :ext68k v))
         v
         (fround-parts :ext68k/sgl :rtz (fsign :ext68k v) (funit-exp :ext68k v) (fsig :ext68k v)))))

;; FMOD (TRUNC 1) and FREM (TRUNC 0): the remainder of D / S, exact, and the
;; quotient byte: its sign and the 7 low bits of |n|, n the quotient
;; rounded toward zero (FMOD) or to nearest even (FREM) [M68000PM] 5
(defm68kfn (fp-modrem (unsigned-byte 80)) ((d (unsigned-byte 80)) (s (unsigned-byte 80)) (trunc (unsigned-byte 1)) (fsel (unsigned-byte 2)))
  (cond
    ((or (x-nan-p d) (x-nan-p s)) (fp-nan2 d s))
    ((or (finf-p :ext68k d) (fzero-p :ext68k s)) (progn (fp-exc +fp-operr+) +x-default-nan+))
    (t
     (let ((qs (logxor (fsign :ext68k d) (fsign :ext68k s))))
       (if (or (finf-p :ext68k s) (fzero-p :ext68k d))
           (progn (set-reg fpsr (logior (logand (reg fpsr) #xFF00FFFF) (ash (ash qs 7) 16)))
                  (with-fp-fmt (f fsel) (fp-round f d)))
           (let* ((ma (fsig :ext68k d)) (ea (funit-exp :ext68k d)) (mb (fsig :ext68k s)) (eb (funit-exp :ext68k s))
                  (sa (fsign :ext68k d)) (q 0) (r 0) (e0 0) (bb 0))
             (declare (type (unsigned-byte 128) r bb) (type (unsigned-byte 64) q))
             (if (> (+ eb (integer-length mb)) (+ ea (integer-length ma) 1))
                 ;; |S| > 2|D|: n = 0, the remainder D
                 (setq q 0 r ma e0 ea bb 0)
                 ;; D mod S as integers in units of 2^e0, up to 60 bits at a time,
                 ;; q the low bits of the quotient
                 (let ((dd 0))
                   (setq e0 (min ea eb) bb (ash mb (- eb e0)) r ma dd (- ea e0))
                   (setq q (floor r bb) r (- r (* q bb)))
                   (loop while (> dd 0)
                         do (let* ((k (min dd 60)) (x (ash r k)) (qq (floor x bb)))
                              (setq q (wrap 64 (+ (ash q k) qq)) r (- x (* qq bb)) dd (- dd k))))))
             ;; FREM: the nearest quotient, ties to even
             (when (and (= trunc 0) (/= bb 0)
                        (or (> (* 2 r) bb) (and (= (* 2 r) bb) (= (bit-at q 0) 1))))
               (setq q (wrap 64 (+ q 1)) r (- bb r) sa (- 1 sa)))
             (set-reg fpsr (logior (logand (reg fpsr) #xFF00FFFF)
                                   (ash (logior (ash qs 7) (wrap 7 q)) 16)))
             (with-fp-fmt (f fsel)
               (if (= r 0)
                   (fzero-of sa)
                   (fp-parts f sa e0 r)))))))))

(defmacro fzero-of (sign) `(ash ,sign 79))

;; FGETEXP and FGETMAN: the exponent of X as a value, its mantissa in [1, 2)
(defmacro fp-getexp (x)
  `(let ((v ,x))
     (cond ((x-nan-p v) (fp-nan1 v))
           ((finf-p :ext68k v) (progn (fp-exc +fp-operr+) +x-default-nan+))
           ((fzero-p :ext68k v) (fzero-of (fsign :ext68k v)))
           (t (int-to-f :ext68k 0 (+ (funit-exp :ext68k v) (integer-length (fsig :ext68k v)) -1))))))
(defmacro fp-getman (x)
  `(let ((v ,x))
     (cond ((x-nan-p v) (fp-nan1 v))
           ((finf-p :ext68k v) (progn (fp-exc +fp-operr+) +x-default-nan+))
           ((fzero-p :ext68k v) (fzero-of (fsign :ext68k v)))
           (t (let ((m (fsig :ext68k v)))
                (fround-parts :ext68k 0 (fsign :ext68k v) (- 1 (integer-length m)) m))))))

;; FSCALE: D * 2^n, n the source rounded toward zero
(defmacro fp-scale (fmt d s)
  `(let ((dd ,d) (ss ,s))
     (cond ((or (x-nan-p dd) (x-nan-p ss)) (fp-nan2 dd ss))
           ((finf-p :ext68k ss) (progn (fp-exc +fp-operr+) +x-default-nan+))
           ((or (finf-p :ext68k dd) (fzero-p :ext68k dd)) (fcanon :ext68k dd))
           (t (let ((n (fcvt-to-int :ext68k :rtz ss -1000000 1000000)))
                (fp-parts ,fmt (fsign :ext68k dd) (+ (funit-exp :ext68k dd) n) (fsig :ext68k dd)))))))

;; the condition code byte of FCMP D, S (as QEMU's fcmp helper: equal Z,
;; less N, unordered NAN) and of FTST
(defmacro fp-cmp-cc (d s)
  `(let ((dd ,d) (ss ,s))
     (cond ((or (x-nan-p dd) (x-nan-p ss)) +fp-cc-nan+)
           ((= (feq :ext68k dd ss) 1) +fp-cc-z+)
           ((= (flt :ext68k dd ss) 1) +fp-cc-n+)
           (t 0))))

;; the operation OP on the destination register DST and the source SRC;
;; FSINCOS's cosine register in C
(defm68kfn fp-operate ((op (unsigned-byte 7)) (dst (unsigned-byte 3)) (src (unsigned-byte 80)))
  (fp-unsupp-check src)
  (let* ((base (fp-op-base op)) (sel (fp-op-prec op)) (d (reg fp dst)))
    (case base
      (#x38 (progn (when (or (x-snan-p d) (x-snan-p src)) (fp-exc +fp-snan+))            ; FCMP
                   (set-reg fpsr (logior (logand (reg fpsr) #x00FFFFFF) (fp-cmp-cc d src)))))
      (#x3A (progn (when (x-snan-p src) (fp-exc +fp-snan+)) (fp-set-cc src)))            ; FTST
      (t
       (when (and (>= base #x20) (< base #x30)) (fp-unsupp-check d))
       (let ((r (with-fp-fmt (f sel)
                  (case base
                    (#x00 (fp-round f src))                                   ; FMOVE
                    (#x01 (fp-op1 fround-int f src))                          ; FINT
                    (#x03 (if (x-nan-p src) (fp-nan1 src)                     ; FINTRZ
                              (fp-result f (fround-int f :rtz src) (fflags fround-int f :rtz src :tiny :before))))
                    (#x04 (fp-op1 fsqrt f src))                               ; FSQRT
                    (#x18 (fp-round f (fabs :ext68k src)))                    ; FABS
                    (#x1A (fp-round f (fneg :ext68k src)))                    ; FNEG
                    (#x1E (fp-getexp src))                                    ; FGETEXP
                    (#x1F (fp-getman src))                                    ; FGETMAN
                    (#x20 (fp-op2 fdiv f d src))                              ; FDIV
                    (#x21 (mcall fp-modrem d src 1 sel))                      ; FMOD
                    (#x22 (fp-op2 fadd f d src))                              ; FADD
                    (#x23 (fp-op2 fmul f d src))                              ; FMUL
                    (#x24 (fp-op2 fdiv f (fp-sgl-trunc d) (fp-sgl-trunc src))) ; FSGLDIV
                    (#x25 (mcall fp-modrem d src 0 sel))                      ; FREM
                    (#x26 (fp-scale f d src))                                 ; FSCALE
                    (#x27 (fp-op2 fmul f (fp-sgl-trunc d) (fp-sgl-trunc src))) ; FSGLMUL
                    (#x28 (fp-op2 fsub f d src))                              ; FSUB
                    (t (progn (refuse +refused-fpu+) 0))))))
         (exit-if-raised)
         (set-reg fp dst r)
         (fp-set-cc r))))
    0))

;;; ---- FMOVECR -------------------------------------------------------------------------

;; (offset exponent-of-the-unit 128-bit-truncated-significand sticky), MPFR 4.2.2 (header)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *fp-rom*
    '((#x00 -126 #xc90fdaa22168c234c4c6628b80dc1cd1 1)   ; pi
      (#x0B -129 #x9a209a84fbcff7988f8959ac0b7c9178 1)   ; log10(2)
      (#x0C -126 #xadf85458a2bb4a9aafdc5620273d3cf1 1)   ; e
      (#x0D -127 #xb8aa3b295c17f0bbbe87fed0691d3e88 1)   ; log2(e)
      (#x0E -129 #xde5bd8a937287195355baaafad33dc32 1)   ; log10(e)
      (#x0F 0 0 0)                                        ; 0.0
      (#x30 -128 #xb17217f7d1cf79abc9e3b39803f2f6af 1)   ; ln(2)
      (#x31 -126 #x935d8dddaaa8ac16ea56d62b82d30a28 1)   ; ln(10)
      (#x32 -127 #x80000000000000000000000000000000 0)   ; 10^0
      (#x33 -124 #xa0000000000000000000000000000000 0)   ; 10^1
      (#x34 -121 #xc8000000000000000000000000000000 0)   ; 10^2
      (#x35 -114 #x9c400000000000000000000000000000 0)   ; 10^4
      (#x36 -101 #xbebc2000000000000000000000000000 0)   ; 10^8
      (#x37 -74 #x8e1bc9bf040000000000000000000000 0)    ; 10^16
      (#x38 -21 #x9dc5ada82b70b59df020000000000000 0)    ; 10^32
      (#x39 85 #xc2781f49ffcfa6d53cbf6b71c76b25fb 1)     ; 10^64
      (#x3A 298 #x93ba47c980e98cdfc66f336c36b10137 1)    ; 10^128
      (#x3B 723 #xaa7eebfb9df9de8dddbb901b98feeab7 1)    ; 10^256
      (#x3C 1573 #xe319a0aea60e91c6cc655c54bc5058f8 1)   ; 10^512
      (#x3D 3274 #xc976758681750c17650d3d28f18b50ce 1)   ; 10^1024
      (#x3E 6676 #x9e8b3b5dc53d5de4a74d28ce329ace52 1)   ; 10^2048
      (#x3F 13479 #xc46052028a20979ac94c153f804a4a92 1)))) ; 10^4096

;; the constant at OFFSET as (exponent, significand with a sticky bit below), rounded
(defmacro fp-rom-value (offset)
  `(case ,offset
     ,@(mapcar (lambda (e)
                 (destructuring-bind (o x sig sticky) e
                   `(,o ,(if (= sig 0)
                             0
                             `(with-fp-fmt (f 0) (fp-parts f 0 ,(1- x) ,(logior (ash sig 1) sticky)))))))
               *fp-rom*)
     (t (progn (refuse +refused-fpu+) 0))))

(defm68kfn fp-movecr ((dst (unsigned-byte 3)) (offset (unsigned-byte 7)))
  (fp-begin)
  (let ((r (fp-rom-value offset)))
    (exit-if-raised)
    (set-reg fp dst r)
    (fp-set-cc r)
    (mcall fp-end))
  0)

;;; ---- moves out (opclass 011) ---------------------------------------------------------

;; X as an N-bit integer, rounded in the FPCR's mode (header)
(defmacro fp-to-int (n x)
  (let ((lo (- (ash 1 (1- n)))) (hi (1- (ash 1 (1- n)))))
    `(let ((v ,x))
       (if (x-nan-p v)
           (progn (fp-exc (logior +fp-operr+ (if (x-snan-p v) +fp-snan+ 0)))
                  (bit-field v ,(- 64 n) ,n))
           (progn (fp-exc (fp-core-exc (fflags fcvt-to-int :ext68k (fp-rm) v ,lo ,hi)))
                  (wrap ,n (fcvt-to-int :ext68k (fp-rm) v ,lo ,hi)))))))

;; X as single (W 32) or double bits; a NaN keeps its payload, quieted
(defmacro fp-to-ieee (fmt x)
  (destructuring-bind (we wm) (float-format fmt)
    `(let ((v ,x))
       (if (x-nan-p v)
           (progn (when (x-snan-p v) (fp-exc +fp-snan+))
                  (logior (ash (fsign :ext68k v) ,(+ we wm)) ,(ash (1- (ash 1 we)) wm) ,(ash 1 (1- wm))
                          (bit-field v ,(- 63 wm) ,wm)))
           (let ((r (fcvt ,fmt :ext68k (fp-rm) v)))
             (fp-exc (logior (fp-core-exc (fflags fcvt ,fmt :ext68k (fp-rm) v :tiny :before))
                             (if (and (fsubnormal-p ,fmt r)
                                      (= (logand (fflags fcvt ,fmt :ext68k (fp-rm) v) +fflag-inexact+) 0))
                                 +fp-unfl+ 0)))
             r)))))

(defm68kfn fp-move-out ((cmd (unsigned-byte 16)))
  (fp-begin)
  (let* ((f (bit-field cmd 10 3)) (x (reg fp (bit-field cmd 7 3))))
    (when (or (= f 3) (= f 7)) (refuse +refused-fpu+))   ; packed decimal: not described yet
    (fp-unsupp-check x)
    (let ((loc (fp-ea (fp-format-bytes f))))
      (exit-if-raised)
      (if (and (< (loc-kind loc) 2) (not (or (= f 0) (= f 1) (= f 4) (= f 6))))
          (raise :line-f)
          (case f
            (0 (loc-write 32 loc (fp-to-int 32 x)))
            (4 (loc-write 16 loc (fp-to-int 16 x)))
            (6 (loc-write 8 loc (fp-to-int 8 x)))
            (1 (loc-write 32 loc (fp-to-ieee :f32 x)))
            (5 (let ((v (fp-to-ieee :f64 x)))
                 (wr 32 (loc-val loc) (bit-field v 32 32))
                 (wr 32 (+ (loc-val loc) 4) (wrap 32 v))))
            (t (fp-wr-x (loc-val loc) x))))
      (exit-if-raised)
      (mcall fp-end)))
  0)

;;; ---- the control registers and FMOVEM ------------------------------------------------

;; write control register K (2 FPCR, 1 FPSR, 0 FPIAR) and read it
(defmacro fp-ctl-set (k v)
  `(case ,k (2 (set-reg fpcr (logand ,v +fpcr-mask+))) (1 (set-reg fpsr (logand ,v +fpsr-mask+))) (t (set-reg fpiar ,v))))
(defmacro fp-ctl-get (k) `(case ,k (2 (reg fpcr)) (1 (reg fpsr)) (t (reg fpiar))))

;; FMOVE(M) to or from FPCR FPSR FPIAR (bits 12-10 of CMD); TO 1 into them
(defm68kfn fp-move-ctl ((cmd (unsigned-byte 16)) (to (unsigned-byte 1)))
  (let* ((list (bit-field cmd 10 3)) (n (logcount list))
         (mode (bit-field (m68k-ir cpu) 3 3)) (r (bit-field (m68k-ir cpu) 0 3)))
    (cond
      ;; a register operand: one control register; An only with FPIAR *(QEMU's translate.c)*
      ((or (= mode 0) (= mode 1))
       (if (or (/= n 1) (and (= mode 1) (/= list 1)))
           (raise :line-f)
           (let ((k (- (integer-length list) 1)))
             (if (= to 1)
                 (fp-ctl-set k (if (= mode 0) (reg d r) (reg a r)))
                 (if (= mode 0) (set-reg d r (fp-ctl-get k)) (set-reg a r (fp-ctl-get k)))))))
      ((= n 0) (raise :line-f))
      (t
       (prop-case :fpu
         (:m68060 (when (and (= to 1) (= mode 7) (= r 4) (> n 1)) (raise :unimplemented-ea)))
         (t nil))
       (exit-if-raised)
       (let* ((loc (fp-ea (* 4 n))) (at (loc-val loc)))
         (exit-if-raised)
         (dotimes (i 3)
           (let ((k (- 2 i)))
             (when (= (bit-at list k) 1)
               (if (= to 1)
                   (let ((v (fp-rd32 loc 0)))
                     (exit-if-raised)
                     (fp-ctl-set k v))
                   (progn (wr 32 at (fp-ctl-get k)) (exit-if-raised)))
               (setq at (wrap 32 (+ at 4)) loc (make-loc (loc-kind loc) at))))))))
    0))

;; FMOVEM.X: CMD's mode (bits 12-11: 0 static, 1 dynamic list, predecrement;
;; 2 static, 3 dynamic, postincrement or control), TO 1 into the registers.
;; In the predecrement mode bit k of the list is FPk, else bit 7 - k; FP0
;; is at the lowest address either way ([M68000PM] FMOVEM; QEMU's
;; fmovem_predec and fmovem_postinc)
(defm68kfn fp-movem ((cmd (unsigned-byte 16)) (to (unsigned-byte 1)))
  (let* ((mode (bit-field cmd 11 2))
         (list (if (= (bit-at mode 0) 1) (wrap 8 (reg d (bit-field cmd 4 3))) (wrap 8 cmd)))
         (eam (bit-field (m68k-ir cpu) 3 3)) (r (bit-field (m68k-ir cpu) 0 3))
         (n (logcount list)) (predec (= (bit-at mode 1) 0)))
    (prop-case :fpu
      (:m68060 (when (= (bit-at mode 0) 1) (raise :unimplemented-ea)))
      (t nil))
    (exit-if-raised)
    (cond
      ;; the predecrement mode only with -(An) and to memory; -(An) only with it
      ((or (not (eq predec (= eam 4))) (and predec (= to 1))) (raise :line-f))
      (predec
       (let* ((start (wrap 32 (- (reg a r) (* 12 n)))) (at start))
         (dotimes (k 8)
           (when (= (bit-at list k) 1)
             (fp-wr-x at (reg fp k))
             (exit-if-raised)
             (setq at (wrap 32 (+ at 12)))))
         (set-reg a r start)))
      (t
       (let ((at (if (= eam 3) (reg a r) (let ((loc (fp-ea 12))) (loc-val loc)))))
         (exit-if-raised)
         (dotimes (k 8)
           (when (= (bit-at list (- 7 k)) 1)
             (if (= to 1)
                 (let ((x (fp-rd-x at))) (exit-if-raised) (set-reg fp k x))
                 (progn (fp-wr-x at (reg fp k)) (exit-if-raised)))
             (setq at (wrap 32 (+ at 12)))))
         (when (= eam 3) (set-reg a r at)))))
    0))

;;; ---- the 68040's and 68060's unimplemented instructions ------------------------------

;; the tag of X in a 68040 frame (fpsp.h): norm 0, zero $20, inf $40, NaN $60, denorm $80
(defmacro fp-tag (x)
  `(let ((v ,x))
     (cond ((x-nan-p v) #x60) ((finf-p :ext68k v) #x40) ((fzero-p :ext68k v) #x20)
           ((or (= (bit-field v 64 15) 0) (= (bit-at v 63) 0)) #x80) (t 0))))

;; opclass 000/010 with an operation the model leaves to software (header):
;; the source operand read as the instruction would, vector 11, format 2
(defm68kfn fp-unimplemented ((cmd (unsigned-byte 16)))
  (let* ((rm (bit-at cmd 14)) (f (bit-field cmd 10 3)) (eaddr 0) (src 0))
    (prop-case :fpu
      (:m68060 (when (and (= rm 1) (= (bit-field (m68k-ir cpu) 0 6) #x3C) (or (= f 2) (= f 3)))
                 (raise :unimplemented-ea)))
      (t nil))
    (exit-if-raised)
    (if (= rm 0)
        (setq src (reg fp f))
        (if (= f 7)
            (setq src 0)                      ; FMOVECR: no operand
            (let ((loc (fp-ea (fp-format-bytes f))))
              (exit-if-raised)
              (setq eaddr (loc-val loc))
              (prop-case :fpu
                (:m68040 (setq src (mcall fp-load f loc)))
                (t nil))
              (exit-if-raised))))
    (prop-case :fpu
      (:m68040
       (setf (m68k-fpstate cpu) 2 (m68k-fpcmd cpu) cmd (m68k-fpetemp cpu) src
             (m68k-fpftemp cpu) (reg fp (bit-field cmd 7 3))))
      (t nil))
    ;; FPIAR the instruction: the software decodes it from there ([IFPSP060]
    ;; fpsp.S, EXC_EXTWPTR from USER_FPIAR)
    (set-reg fpiar (m68k-pc cpu))
    (raise :fp-unimplemented :address eaddr))
  0)

;; opclass 000 and 010 (header)
(defm68kfn fp-arith ((cmd (unsigned-byte 16)))
  (let ((rm (bit-at cmd 14)) (f (bit-field cmd 10 3)) (dst (bit-field cmd 7 3)) (op (bit-field cmd 0 7)))
    (if (and (= rm 1) (= f 7))
        ;; FMOVECR (the opmode its ROM offset)
        (prop-case :fpu
          ((:m68040 :m68060) (mcall fp-unimplemented cmd))
          (t (mcall fp-movecr dst op)))
        (let ((kind (fp-op-kind op)))
          (cond
            ((= kind 1) (mcall fp-unimplemented cmd))
            ((= kind 2) (refuse +refused-fpu+))   ; the transcendental operations: not described yet
            (t
             (prop-case :fpu
               (:m68060 (when (and (= rm 1) (= (bit-field (m68k-ir cpu) 0 6) #x3C) (or (= f 2) (= f 3)))
                          (raise :unimplemented-ea)))
               (t nil))
             (exit-if-raised)
             (fp-begin)
             (let ((src (if (= rm 0)
                            (reg fp f)
                            (let ((loc (fp-ea (fp-format-bytes f))))
                              (exit-if-raised)
                              (mcall fp-load f loc)))))
               (exit-if-raised)
               (mcall fp-operate op dst src)
               (exit-if-raised)
               (mcall fp-end))))))
    0))

;; a general instruction: its command word CMD (header)
(defm68kfn fp-general ((cmd (unsigned-byte 16)))
  (case (bit-field cmd 13 3)
    ((0 2) (mcall fp-arith cmd))
    (3 (mcall fp-move-out cmd))
    (4 (mcall fp-move-ctl cmd 1))
    (5 (mcall fp-move-ctl cmd 0))
    (6 (mcall fp-movem cmd 1))
    (7 (mcall fp-movem cmd 0))
    (t (raise :line-f)))
  ;; idle, unless the instruction was left to software: the 68040 keeps
  ;; its operands for FSAVE, the 68060 stays as it was (header)
  (unless (= (m68k-exc cpu) +exc-fp-unimp+) (fp-touch))
  0)

;;; ---- the conditional instructions ----------------------------------------------------

;; condition C (6 bits) of the condition code byte, [M68000PM] table 3-23:
;; the predicates $10-$1F set BSUN on a NaN
(defm68kfn (fp-cond (unsigned-byte 1)) ((c (unsigned-byte 6)))
  (let* ((cc (reg fpsr)) (nan (bit-at cc 24)) (z (bit-at cc 26)) (n (bit-at cc 27)))
    (when (and (= nan 1) (= (bit-at c 4) 1))
      (set-reg fpsr (logior (reg fpsr) +fp-bsun+ #x80))
      (when (= (bit-at (reg fpcr) 15) 1) (refuse +refused-fp-trap+)))
    (case (wrap 4 c)
      (0 0)
      (1 z)
      (2 (b2i (= (logior nan z n) 0)))
      (3 (logior z (b2i (= (logior nan n) 0))))
      (4 (logand n (b2i (= (logior nan z) 0))))
      (5 (logior z (logand n (- 1 nan))))
      (6 (b2i (= (logior nan z) 0)))
      (7 (- 1 nan))
      (8 nan)
      (9 (logior nan z))
      (10 (logior nan (b2i (= (logior n z) 0))))
      (11 (logior nan z (- 1 n)))
      (12 (logior nan (logand n (- 1 z))))
      (13 (logior nan z n))
      (14 (- 1 z))
      (t 1))))

;; the 68060 leaves FScc, FDBcc and FTRAPcc to software (header): the
;; exception before their extension words are read; the software decodes
;; them from FPIAR (fpsp.S, funimp_misc), the frame's <ea> 0 (not computed)
(defmacro fp-060-unimp ()
  `(prop-case :fpu
     (:m68060 (progn (set-reg fpiar (m68k-pc cpu)) (raise :fp-unimplemented :address 0)))
     (t nil)))

;; FBcc: the displacement (a word, or a long with bit 6) from the address after the opcode
(defm68kfn fp-bcc ()
  (fp-touch)
  (let* ((base (wrap 32 (+ (m68k-pc cpu) 2)))
         (disp (if (= (bit-at (m68k-ir cpu) 6) 1) (next-long) (wrap 32 (sext 16 (next-word))))))
    (exit-if-raised)
    (let ((t1 (mcall fp-cond (bit-field (m68k-ir cpu) 0 6))))
      (exit-if-raised)
      (when (= t1 1) (branch-to (wrap 32 (+ base disp))))))
  0)

(defm68kfn fp-scc ((cmd (unsigned-byte 16)))
  (fp-touch)
  (fp-060-unimp)
  (exit-if-raised)
  (let ((t1 (mcall fp-cond (wrap 6 cmd))))
    (exit-if-raised)
    (let ((loc (fp-ea 1)))
      (exit-if-raised)
      (loc-write 8 loc (if (= t1 1) #xFF 0))))
  0)

(defm68kfn fp-dbcc ((cmd (unsigned-byte 16)))
  (fp-touch)
  (fp-060-unimp)
  (exit-if-raised)
  (let* ((base (m68k-npc cpu)) (disp (sext 16 (next-word))))
    (exit-if-raised)
    (let ((t1 (mcall fp-cond (wrap 6 cmd))))
      (exit-if-raised)
      (when (= t1 0)
        (let* ((r (bit-field (m68k-ir cpu) 0 3)) (n (wrap 16 (- (reg d r) 1))))
          (set-reg-ext d r 16 n :keep)
          (unless (= n #xFFFF) (branch-to (wrap 32 (+ base disp))))))))
  0)

;; FTRAPcc: an operand of SIZE words (0 1 2), read and ignored; vector 7 when true
(defm68kfn fp-trapcc ((cmd (unsigned-byte 16)) (size (unsigned-byte 2)))
  (fp-touch)
  (fp-060-unimp)
  (exit-if-raised)
  (dotimes (i size) (next-word))
  (exit-if-raised)
  (let ((t1 (mcall fp-cond (wrap 6 cmd))))
    (exit-if-raised)
    (when (= t1 1) (raise :trap)))
  0)

;;; ---- FSAVE and FRESTORE --------------------------------------------------------------

;; the frame's size (header) and first long
(defmacro fp-frame-head ()
  `(if (= (m68k-fpstate cpu) 0)
       0
       (prop-case :fpu
         (:68881 #x1F180000)
         (:68882 #x1F380000)
         (:m68040 (if (= (m68k-fpstate cpu) 2) #x41280000 #x41000000))
         (t #x00006000))))
(defmacro fp-frame-bytes (head)
  `(prop-case :fpu
     (:m68060 12)
     (t (+ 4 (bit-field ,head 16 8)))))

(defm68kfn fp-save ()
  (let* ((head (fp-frame-head)) (size (fp-frame-bytes head))
         (mode (bit-field (m68k-ir cpu) 3 3)) (r (bit-field (m68k-ir cpu) 0 3))
         (at (if (= mode 4) (wrap 32 (- (reg a r) size)) (let ((loc (fp-ea 4))) (loc-val loc)))))
    (exit-if-raised)
    (wr 32 at head)
    (exit-if-raised)
    ;; the rest 0; the 6888x's BIU flags (the last long) with bit 27: no exception pending
    (loop for off from 4 below size by 4 do (wr 32 (+ at off) 0))
    (exit-if-raised)
    (prop-case :fpu
      ((:68881 :68882) (when (/= head 0) (wr 32 (+ at (- size 4)) #x08000000)))
      (:m68040
       (when (= (m68k-fpstate cpu) 2)
         ;; the "unimp" frame (fpsp.h): STAG, CMDREG1B, DTAG, E1, FPTEMP, ETEMP
         (let ((e (m68k-fpetemp cpu)) (ft (m68k-fpftemp cpu)))
           (wr 8 (+ at 4) (fp-tag e))
           (wr 16 (+ at 8) (m68k-fpcmd cpu))
           (wr 8 (+ at 12) (fp-tag ft))
           (wr 8 (+ at 16) 4)
           (fp-wr-x (+ at 20) ft)
           (fp-wr-x (+ at 32) e))))
      (t nil))
    (exit-if-raised)
    (when (= mode 4) (set-reg a r at)))
  0)

;; the FPU reset (FRESTORE of a null frame)
(defmacro fp-reset ()
  `(progn (set-reg fpcr 0) (set-reg fpsr 0) (set-reg fpiar 0)
          (dotimes (k 8) (set-reg fp k +x-default-nan+))
          (setf (m68k-fpstate cpu) 0)))

(defm68kfn fp-restore ()
  (let* ((mode (bit-field (m68k-ir cpu) 3 3)) (r (bit-field (m68k-ir cpu) 0 3))
         (at (if (= mode 3) (reg a r) (let ((loc (fp-ea 4))) (loc-val loc))))
         (head (rd 32 at))
         (size 4))
    (exit-if-raised)
    (prop-case :fpu
      (:m68060
       (setq size 12)
       (case (bit-field head 8 8)
         (0 (fp-reset))
         (#x60 (setf (m68k-fpstate cpu) 1))
         (#xE0 (refuse +refused-fp-busy+))
         (t (raise :format-error))))
      (t
       (let ((ver (bit-field head 24 8)) (sz (bit-field head 16 8)))
         (setq size (+ 4 sz))
         (if (= ver 0)
             (progn (setq size 4) (fp-reset))
             (prop-case :fpu
               (:68881 (cond ((and (= ver #x1F) (= sz #x18)) (setf (m68k-fpstate cpu) 1))
                             ((and (= ver #x1F) (= sz #xB4)) (refuse +refused-fp-busy+))
                             (t (raise :format-error))))
               (:68882 (cond ((and (= ver #x1F) (= sz #x38)) (setf (m68k-fpstate cpu) 1))
                             ((and (= ver #x1F) (= sz #xD4)) (refuse +refused-fp-busy+))
                             (t (raise :format-error))))
               (t (cond ((and (= ver #x41) (or (= sz 0) (= sz #x28))) (setf (m68k-fpstate cpu) 1))
                        ((and (= ver #x41) (= sz #x60)) (refuse +refused-fp-busy+))
                        (t (raise :format-error)))))))))
    (exit-if-raised)
    (when (= mode 3) (set-reg a r (wrap 32 (+ at size)))))
  0)

;;; ---- the instructions ----------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun fpu-kind (name encoding)
    "the kind of the FPU encoding NAME, by its opcode word"
    (let* ((s (string-downcase (symbol-name name))) (w (remove #\Space encoding)))
      (cond ((char/= (char s 0) #\f) nil)
            ((string= s "fnop") :nop)
            ((string= (subseq w 0 10) "1111001000") :general)
            ;; binutils' fmovem whose type field (bits 8-6) is .00: a general
            ;; instruction when 000 (100 is FSAVE's, decoded as FSAVE)
            ((string= (subseq w 0 10) "1111001.00") :general-any-type)
            ((string= (subseq w 0 9) "111100101") :branch)
            ((string= (subseq w 0 10) "1111001001")
             (cond ((string= (subseq s 0 3) "fdb") :dbcc)
                   ((string= (subseq s 0 5) "ftrap") :trapcc)
                   (t :scc)))
            ((string= (subseq w 0 10) "1111001100") :save)
            ((string= (subseq w 0 10) "1111001101") :restore)
            (t nil))))
  (defun fpu-trap-size (name)
    (let ((s (string-downcase (symbol-name name))))
      (cond ((search "w.i" s) 1) ((search "l.i" s) 2) (t 0)))))

;; the command word, the instruction's second word (read again: defm68k
;; read it past npc)
(defmacro fp-cmd () `(rd-fc 16 (wrap 32 (+ (m68k-pc cpu) 2)) (prog-fc)))

(defmacro define-fpu ()
  (let ((done nil) (forms nil))
    (dolist (e (m68k-encodings))
      (let* ((name (first e)) (kind (fpu-kind name (second e))))
        (when (and kind (not (member name done)))
          (push name done)
          (push `(defm68k ,name (:doc ,(format nil "~(~A~): the FPU (fpu.lisp)" name))
                   ,(ecase kind
                      (:general '(let ((c (fp-cmd))) (exit-if-raised) (mcall fp-general c)))
                      (:general-any-type '(if (= (bit-at (m68k-ir cpu) 8) 0)
                                              (let ((c (fp-cmd))) (exit-if-raised) (mcall fp-general c))
                                              (raise :line-f)))
                      (:nop '(fp-touch))
                      (:branch '(mcall fp-bcc))
                      (:scc '(let ((c (fp-cmd))) (exit-if-raised) (mcall fp-scc c)))
                      (:dbcc '(let ((c (fp-cmd))) (exit-if-raised) (mcall fp-dbcc c)))
                      (:trapcc `(let ((c (fp-cmd))) (exit-if-raised) (mcall fp-trapcc c ,(fpu-trap-size name))))
                      (:save '(supervisor-only (mcall fp-save)))
                      (:restore '(supervisor-only (mcall fp-restore)))))
                forms))))
    `(progn ,@(nreverse forms))))
(define-fpu)
