;;;; fpu.lisp - the 680x0 FPU on sample values: results, FPSR, the conditionals, FSAVE frames, the 68040/060 traps.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The opcode words are m68k-elf-as's (binutils 2.44, -m68040), each with
;;;; its assembler text. The expected values are worked out by hand, not
;;;; from the description: the extended format [M68000PM] 1.6 (sign and
;;;; exponent, bias 16383, the explicit integer bit), the binary expansions
;;;; of the operands (1/3 = 0.010101...; sqrt(2) and pi from their known
;;;; expansions, pi's also MPFR's, src/isa/m68k/fpu.lisp), the FPSR bits of
;;;; [M68000PM] 1.6.4 and table 3-23, the FSAVE sizes and versions Linux
;;;; checks (arch/m68k/kernel/signal.c), the 68040's frame offsets
;;;; ([FPSP040] fpsp.h) and the unimplemented instruction frame ([IFPSP060]
;;;; fpsp.S). Every handler of vector V is at #x2000 + 4V.

(in-package :isa.m68k)

(defconstant +h+ #x2000)
(defun handler (v) (+ +h+ (* 4 v)))
(loop for v from 2 below 64 do (mem-write 32 (* 4 v) (handler v)))

(defparameter *fpus* '(:m68020 :m68030 :m68040 :m68060))
(defparameter *6888x* '(:m68020 :m68030))
(defparameter *0x0* '(:m68040 :m68060))

(defun x (se m) "the extended value of sign-and-exponent SE, mantissa M" (logior (ash se 64) m))
(defparameter +1+ (x #x3FFF #x8000000000000000))
(defparameter +2+ (x #x4000 #x8000000000000000))
(defparameter +3+ (x #x4000 #xC000000000000000))
(defparameter +10+ (x #x4002 #xA000000000000000))

(defun fpreg (cpu n) (aref (m68k-fp cpu) n))
(defun fpsr (cpu) (m68k-fpsr cpu))

(defun tf (m words what &key fp (fpcr 0) (fpsr 0) d a mem (sr nil) (n 1) check)
  "run WORDS (N steps) in model M: FP ((n . value) ...), FPCR, FPSR, D, A,
   MEM ((addr bits value) ...), SR; CHECK a function of the CPU; WHAT
   names a run that must not stop"
  (dolist (y mem) (wmem (second y) (first y) (third y)))
  (let ((cpu (setup m words)))
    (dolist (y fp) (setf (aref (m68k-fp cpu) (car y)) (cdr y)))
    (setf (m68k-fpcr cpu) fpcr (m68k-fpsr cpu) fpsr)
    (dolist (y d) (set-d cpu (car y) (cdr y)))
    (dolist (y a) (set-a cpu (car y) (cdr y)))
    (when sr (setf (m68k-sr cpu) sr))
    (steps m cpu n)
    (funcall check cpu)
    (when (and what (/= (m68k-stop cpu) 0))
      (want m (format nil "~A: stop" what) (m68k-stop cpu) 0))
    cpu))

(defun refused (m cpu what code)
  (want m (format nil "~A: refused" what) (m68k-stop cpu) 3)
  (want m (format nil "~A: refusal" what) (m68k-refused cpu) code))

;; vector 11, the format 2 frame: the next PC, the <ea>
(defun unimp (m cpu what next ea)
  (let ((sp (areg cpu 7)))
    (want m (format nil "~A: vector 11" what) (m68k-pc cpu) (handler 11))
    (want m (format nil "~A: stacked PC" what) (mem-read 32 (+ sp 2)) next)
    (want m (format nil "~A: format 2" what) (mem-read 16 (+ sp 6)) #x202C)
    (want m (format nil "~A: <ea>" what) (mem-read 32 (+ sp 8)) ea)
    (want m (format nil "~A: FPIAR" what) (m68k-fpiar cpu) #x1000)))

;;; ---- arithmetic ----------------------------------------------------------------------

(dolist (m *fpus*)
  ;; faddx %fp1,%fp0: 1 + 2 = 3 exactly; FPIAR the instruction
  (tf m '(#xF200 #x0422) "fadd" :fp `((0 . ,+1+) (1 . ,+2+))
      :check (lambda (c) (want m "fadd 1+2" (fpreg c 0) +3+) (want m "fadd fpsr" (fpsr c) 0)
               (want m "fadd fpiar" (m68k-fpiar c) #x1000) (want m "fadd pc" (m68k-pc c) #x1004)))
  ;; fdivx %fp1,%fp0: 1/3 = 1.0101...b * 2^-2, 64 bits: AAAA...AAAA|AAA.. rounds up
  ;; to ...AB; INEX2 and the accrued INEX
  (tf m '(#xF200 #x0420) "fdiv" :fp `((0 . ,+1+) (1 . ,+3+))
      :check (lambda (c) (want m "fdiv 1/3" (fpreg c 0) (x #x3FFD #xAAAAAAAAAAAAAAAB))
               (want m "fdiv 1/3 fpsr INEX2 INEX" (fpsr c) #x208)))
  ;; toward zero (FPCR RZ): truncated
  (tf m '(#xF200 #x0420) "fdiv rz" :fp `((0 . ,+1+) (1 . ,+3+)) :fpcr #x10
      :check (lambda (c) (want m "fdiv 1/3 rz" (fpreg c 0) (x #x3FFD #xAAAAAAAAAAAAAAAA))))
  ;; single precision (FPCR #x40): 24 bits AAAAAA|AA.. rounds up to AAAAAB
  (tf m '(#xF200 #x0420) "fdiv sgl" :fp `((0 . ,+1+) (1 . ,+3+)) :fpcr #x40
      :check (lambda (c) (want m "fdiv 1/3 single" (fpreg c 0) (x #x3FFD #xAAAAAB0000000000))))
  ;; double precision (FPCR #x80): 53 bits 1010...101|0.. truncate
  (tf m '(#xF200 #x0420) "fdiv dbl" :fp `((0 . ,+1+) (1 . ,+3+)) :fpcr #x80
      :check (lambda (c) (want m "fdiv 1/3 double" (fpreg c 0) (x #x3FFD #xAAAAAAAAAAAAA800))))
  ;; fsqrtx %fp1,%fp0: sqrt(2) = 1.6A09E667F3BCC908B2F..h: B504F333F9DE6484|597.. truncate
  (tf m '(#xF200 #x0404) "fsqrt" :fp `((1 . ,+2+))
      :check (lambda (c) (want m "fsqrt 2" (fpreg c 0) (x #x3FFF #xB504F333F9DE6484))
               (want m "fsqrt fpsr" (fpsr c) #x208)))
  ;; fmovel %d0,%fp0: -5 exact; the condition code N
  (tf m '(#xF200 #x4000) "fmove.l d0" :d '((0 . #xFFFFFFFB))
      :check (lambda (c) (want m "fmove.l -5" (fpreg c 0) (x #xC001 #xA000000000000000))
               (want m "fmove.l -5 fpsr N" (fpsr c) #x08000000)))
  ;; fmovel %a0@,%fp0: 7
  (tf m '(#xF210 #x4000) "fmove.l (a0)" :a '((0 . #x3000)) :mem '((#x3000 32 7))
      :check (lambda (c) (want m "fmove.l (a0) 7" (fpreg c 0) (x #x4001 #xE000000000000000))))
  ;; fmoves %a0@,%fp0: #x3EAAAAAB (single 1/3) exactly in extended
  (tf m '(#xF210 #x4400) "fmove.s (a0)" :a '((0 . #x3000)) :mem '((#x3000 32 #x3EAAAAAB))
      :check (lambda (c) (want m "fmove.s 1/3" (fpreg c 0) (x #x3FFD #xAAAAAB0000000000))
               (want m "fmove.s fpsr" (fpsr c) 0)))
  ;; fabsx, fnegx, ftstx
  (tf m '(#xF200 #x0418) "fabs" :fp `((1 . ,(x #xBFFF #x8000000000000000)))
      :check (lambda (c) (want m "fabs -1" (fpreg c 0) +1+) (want m "fabs fpsr" (fpsr c) 0)))
  (tf m '(#xF200 #x041A) "fneg" :fp `((1 . ,+1+))
      :check (lambda (c) (want m "fneg 1" (fpreg c 0) (x #xBFFF #x8000000000000000))
               (want m "fneg fpsr N" (fpsr c) #x08000000)))
  (tf m '(#xF200 #x043A) "ftst" :fp '((1 . 0))
      :check (lambda (c) (want m "ftst +0: Z" (fpsr c) #x04000000)))
  (tf m '(#xF200 #x043A) "ftst" :fp `((1 . ,(x #xFFFF 0)))
      :check (lambda (c) (want m "ftst -inf: N I" (fpsr c) #x0A000000)))
  ;; fcmpx %fp1,%fp0: fp0 - fp1
  (tf m '(#xF200 #x0438) "fcmp" :fp `((0 . ,+1+) (1 . ,+2+))
      :check (lambda (c) (want m "fcmp 1,2: N" (fpsr c) #x08000000) (want m "fcmp keeps fp0" (fpreg c 0) +1+)))
  (tf m '(#xF200 #x0438) "fcmp" :fp `((0 . ,+2+) (1 . ,+2+))
      :check (lambda (c) (want m "fcmp 2,2: Z" (fpsr c) #x04000000)))
  ;; a signaling NaN: NAN, SNAN, the accrued IOP
  (tf m '(#xF200 #x0438) "fcmp" :fp `((0 . ,+1+) (1 . ,(x #x7FFF #xA000000000000000)))
      :check (lambda (c) (want m "fcmp snan: NAN SNAN IOP" (fpsr c) #x01004080)))
  ;; a NaN operand is the result, quieted; the destination's first
  (tf m '(#xF200 #x0422) "fadd nan" :fp `((0 . ,(x #x7FFF #xC000000000000123)) (1 . ,(x #xFFFF #xA000000000000456)))
      :check (lambda (c) (want m "fadd nan,snan: dest's" (fpreg c 0) (x #x7FFF #xC000000000000123))
               (want m "fadd nan,snan: fpsr" (fpsr c) #x01004080)))
  ;; an invalid operation: inf - inf, OPERR and the default NaN
  (tf m '(#xF200 #x0422) "fadd inf-inf" :fp `((0 . ,(x #x7FFF 0)) (1 . ,(x #xFFFF 0)))
      :check (lambda (c) (want m "inf-inf: default NaN" (fpreg c 0) (x #x7FFF #xFFFFFFFFFFFFFFFF))
               (want m "inf-inf: NAN OPERR IOP" (fpsr c) #x01002080)))
  ;; division by zero: DZ, an infinity
  (tf m '(#xF200 #x0420) "fdiv /0" :fp `((0 . ,+1+) (1 . 0))
      :check (lambda (c) (want m "1/0" (fpreg c 0) (x #x7FFF 0)) (want m "1/0 fpsr I DZ" (fpsr c) #x02000410)))
  ;; FSGLDIV: single precision, the extended range: 2^-16000/3 keeps its
  ;; exponent (binary32 would underflow to 0)
  (tf m '(#xF200 #x0424) "fsgldiv" :fp `((0 . ,+1+) (1 . ,+3+))
      :check (lambda (c) (want m "fsgldiv 1/3" (fpreg c 0) (x #x3FFD #xAAAAAB0000000000))
               (want m "fsgldiv fpsr" (fpsr c) #x208)))
  (tf m '(#xF200 #x0424) "fsgldiv tiny" :fp `((0 . ,(x #x017F #x8000000000000000)) (1 . ,+3+))
      :check (lambda (c) (want m "fsgldiv 2^-16000/3" (fpreg c 0) (x #x017D #xAAAAAB0000000000))))
  ;; FSGLMUL: the operands truncated to 24 bits first: (1 + 2^-31) * 1 = 1
  (tf m '(#xF200 #x0427) "fsglmul" :fp `((0 . ,(x #x3FFF #x8000000100000000)) (1 . ,+1+))
      :check (lambda (c) (want m "fsglmul trunc" (fpreg c 0) +1+)))
  ;; an enabled exception (INEX2) is refused, never silently not taken
  (let ((c (tf m '(#xF200 #x0420) nil :fp `((0 . ,+1+) (1 . ,+3+)) :fpcr #x0200 :check #'identity)))
    (refused m c "fdiv INEX2 enabled" +refused-fp-trap+))
  ;; fmovel %fp0,%d0: 2.5 to nearest even 2, INEX2
  (tf m '(#xF200 #x6000) "fmove.l fp0,d0" :fp `((0 . ,(x #x4000 #xA000000000000000)))
      :check (lambda (c) (want m "fmove.l 2.5" (dreg c 0) 2) (want m "fmove.l 2.5 fpsr" (fpsr c) #x208)
               (want m "fmove.l fpiar" (m68k-fpiar c) #x1000)))
  ;; fmoved %fp0,%a0@: 1/3 (...AAAB) as a double: 3FD5555555555555, INEX2
  (tf m '(#xF210 #x7400) "fmove.d" :fp `((0 . ,(x #x3FFD #xAAAAAAAAAAAAAAAB))) :a '((0 . #x3000))
      :check (lambda (c) (want m "fmove.d hi" (mem-read 32 #x3000) #x3FD55555)
               (want m "fmove.d lo" (mem-read 32 #x3004) #x55555555)
               (want m "fmove.d fpsr" (fpsr c) #x208)))
  ;; fmovex %fp0,%a0@: 96 bits, 16 of them unused (0)
  (tf m '(#xF210 #x6800) "fmove.x" :fp `((0 . ,(x #xC001 #xA000000000000001))) :a '((0 . #x3000))
      :check (lambda (c) (want m "fmove.x se" (mem-read 32 #x3000) #xC0010000)
               (want m "fmove.x hi" (mem-read 32 #x3004) #xA0000000)
               (want m "fmove.x lo" (mem-read 32 #x3008) 1)))
  ;; packed decimal: refused
  (let ((c (tf m '(#xF210 #x6C02) nil :fp `((0 . ,+1+)) :a '((0 . #x3000)) :check #'identity)))
    (refused m c "fmove.p" +refused-fpu+)))

;; the 6888x: integer overflow and NaNs to an integer [FPSP040] x_operr.S
(dolist (m *6888x*)
  (tf m '(#xF200 #x6000) "fmove.l big" :fp `((0 . ,(x #x4027 #x8000000000000000)))
      :check (lambda (c) (want m "fmove.l 2^40" (dreg c 0) #x7FFFFFFF) (want m "fmove.l 2^40 OPERR IOP" (fpsr c) #x2080)))
  (tf m '(#xF200 #x6000) "fmove.l -big" :fp `((0 . ,(x #xC027 #x8000000000000000)))
      :check (lambda (c) (want m "fmove.l -2^40" (dreg c 0) #x80000000)))
  (tf m '(#xF200 #x6000) "fmove.l nan" :fp `((0 . ,(x #x7FFF #xC123456789ABCDEF)))
      :check (lambda (c) (want m "fmove.l nan: mantissa" (dreg c 0) #xC1234567) (want m "fmove.l nan fpsr" (fpsr c) #x2080)))
  ;; fmovew %fp0,%d0: 40000 > 32767: the low word only
  (tf m '(#xF200 #x7000) "fmove.w big" :fp `((0 . ,(x #x400E #x9C40000000000000))) :d '((0 . #x12340000))
      :check (lambda (c) (want m "fmove.w 40000" (dreg c 0) #x12347FFF)))
  ;; an exact tiny result: UNFL, not the accrued UNFL (it needs INEX2)
  ;; (exponent 0 is 2^-16383 with the integer bit: 2^-16382/2 is normal)
  (tf m '(#xF200 #x0420) "fdiv normal" :fp `((0 . ,(x #x0001 #x8000000000000000)) (1 . ,+2+))
      :check (lambda (c) (want m "2^-16382/2" (fpreg c 0) (x 0 #x8000000000000000))
               (want m "2^-16382/2 fpsr" (fpsr c) 0)))
  (tf m '(#xF200 #x0420) "fdiv tiny" :fp `((0 . ,(x 0 #x8000000000000000)) (1 . ,+2+))
      :check (lambda (c) (want m "2^-16383/2" (fpreg c 0) (x 0 #x4000000000000000))
               (want m "2^-16383/2 fpsr UNFL" (fpsr c) #x800)))
  ;; an inexact tiny one: ...0001/2 is a tie, to even
  (tf m '(#xF200 #x0420) "fdiv tiny inexact" :fp `((0 . ,(x 0 #x8000000000000001)) (1 . ,+2+))
      :check (lambda (c) (want m "(2^-16383+)/2" (fpreg c 0) (x 0 #x4000000000000000))
               (want m "(2^-16383+)/2 fpsr" (fpsr c) #xA28)))
  ;; FMOD and FREM: the remainder, the quotient's sign and low 7 bits
  (tf m '(#xF200 #x0421) "fmod" :fp `((0 . ,+10+) (1 . ,+3+))
      :check (lambda (c) (want m "fmod 10,3" (fpreg c 0) +1+) (want m "fmod 10,3 q 3" (fpsr c) #x00030000)))
  (tf m '(#xF200 #x0421) "fmod" :fp `((0 . ,(x #x4002 #xB000000000000000)) (1 . ,+3+))
      :check (lambda (c) (want m "fmod 11,3" (fpreg c 0) +2+) (want m "fmod 11,3 q 3" (fpsr c) #x00030000)))
  (tf m '(#xF200 #x0421) "fmod" :fp `((0 . ,(x #xC002 #xA000000000000000)) (1 . ,+3+))
      :check (lambda (c) (want m "fmod -10,3" (fpreg c 0) (x #xBFFF #x8000000000000000))
               (want m "fmod -10,3 N q -3" (fpsr c) #x08830000)))
  (tf m '(#xF200 #x0425) "frem" :fp `((0 . ,(x #x4002 #xB000000000000000)) (1 . ,+3+))
      :check (lambda (c) (want m "frem 11,3" (fpreg c 0) (x #xBFFF #x8000000000000000))
               (want m "frem 11,3 N q 4" (fpsr c) #x08040000)))
  ;; 2^100 rem 3: 2^100 = 3n + 1 (2^even = 1 mod 3), n = (2^100-1)/3, low 7 bits of n: #x55
  (tf m '(#xF200 #x0425) "frem big" :fp `((0 . ,(x #x4063 #x8000000000000000)) (1 . ,+3+))
      :check (lambda (c) (want m "frem 2^100,3" (fpreg c 0) +1+) (want m "frem 2^100,3 q" (fpsr c) #x00550000)))
  ;; FINT, FINTRZ, FGETEXP, FGETMAN, FSCALE
  (tf m '(#xF200 #x0401) "fint" :fp `((1 . ,(x #x4000 #xA000000000000000)))
      :check (lambda (c) (want m "fint 2.5" (fpreg c 0) +2+) (want m "fint fpsr" (fpsr c) #x208)))
  (tf m '(#xF200 #x0403) "fintrz" :fp `((1 . ,(x #xC000 #xB000000000000000)))
      :check (lambda (c) (want m "fintrz -2.75" (fpreg c 0) (x #xC000 #x8000000000000000))
               (want m "fintrz fpsr" (fpsr c) #x08000208)))
  (tf m '(#xF200 #x041E) "fgetexp" :fp `((1 . ,+10+))
      :check (lambda (c) (want m "fgetexp 10" (fpreg c 0) +3+)))
  (tf m '(#xF200 #x041F) "fgetman" :fp `((1 . ,+10+))
      :check (lambda (c) (want m "fgetman 10" (fpreg c 0) (x #x3FFF #xA000000000000000))))
  (tf m '(#xF200 #x0426) "fscale" :fp `((0 . ,+1+) (1 . ,+3+))
      :check (lambda (c) (want m "fscale 1,3" (fpreg c 0) (x #x4002 #x8000000000000000))))
  ;; FMOVECR: pi = C90FDAA22168C234 C4C6.. rounds up; toward zero not
  (tf m '(#xF200 #x5C00) "fmovecr pi" :check (lambda (c) (want m "fmovecr pi" (fpreg c 0) (x #x4000 #xC90FDAA22168C235))
                                               (want m "fmovecr pi fpsr" (fpsr c) #x208)))
  (tf m '(#xF200 #x5C00) "fmovecr pi rz" :fpcr #x10
      :check (lambda (c) (want m "fmovecr pi rz" (fpreg c 0) (x #x4000 #xC90FDAA22168C234))))
  (tf m '(#xF200 #x5C32) "fmovecr 1" :check (lambda (c) (want m "fmovecr 1" (fpreg c 0) +1+) (want m "fmovecr 1 fpsr" (fpsr c) 0)))
  (tf m '(#xF200 #x5C3A) "fmovecr 10^128" :fpcr #x80
      :check (lambda (c) ;; 10^128 as a double: 0x5A827748F9301D32 (1.0E128)
               (want m "fmovecr 10^128 double" (fpreg c 0) (x #x41A8 #x93BA47C980E99000))))
  ;; an undocumented offset, a transcendental operation: refused
  (refused m (tf m '(#xF200 #x5C10) nil :check #'identity) "fmovecr #16" +refused-fpu+)
  (refused m (tf m '(#xF200 #x040E) nil :fp `((1 . ,+1+)) :check #'identity) "fsin" +refused-fpu+))

;;; ---- the 68040's and 68060's subsets -------------------------------------------------

(dolist (m *0x0*)
  ;; fsaddx: (1 + (1 + 2^-63)) rounded to single: 2, INEX2
  (tf m '(#xF200 #x0462) "fsadd" :fp `((0 . ,+1+) (1 . ,(x #x3FFF #x8000000000000001)))
      :check (lambda (c) (want m "fsadd" (fpreg c 0) +2+) (want m "fsadd fpsr" (fpsr c) #x208)))
  ;; fdmulx: 1/3 * 1 rounded to double
  (tf m '(#xF200 #x0467) "fdmul" :fp `((0 . ,(x #x3FFD #xAAAAAAAAAAAAAAAB)) (1 . ,+1+))
      :check (lambda (c) (want m "fdmul" (fpreg c 0) (x #x3FFD #xAAAAAAAAAAAAA800))))
  ;; unimplemented: FSIN, FMOD, FMOVECR; vector 11, the next PC, the <ea>
  (unimp m (tf m '(#xF200 #x040E) nil :fp `((1 . ,+1+)) :check #'identity) "fsin" #x1004 0)
  (unimp m (tf m '(#xF200 #x5C00) nil :check #'identity) "fmovecr" #x1004 0)
  (unimp m (tf m '(#xF210 #x4021) nil :a '((0 . #x3000)) :mem '((#x3000 32 3)) :check #'identity)
         "fmod.l (a0)" #x1004 #x3000)
  ;; a denormal operand: an unsupported data type (refused)
  (refused m (tf m '(#xF200 #x0422) nil :fp `((0 . ,+1+) (1 . ,(x 0 #x4000000000000000))) :check #'identity)
           "fadd denormal" +refused-fp-unsupp+))
;; the 68040 implements no FINT; the 68060 does
(unimp :m68040 (tf :m68040 '(#xF200 #x0401) nil :fp `((1 . ,+1+)) :check #'identity) "fint" #x1004 0)
(tf :m68060 '(#xF200 #x0401) "fint" :fp `((1 . ,(x #x4000 #xA000000000000000)))
    :check (lambda (c) (want :m68060 "fint 2.5" (fpreg c 0) +2+)))
;; the 68040's FSAVE after an unimplemented instruction: the unimp frame
;; ($4128, 44 bytes): STAG +4, CMDREG1B +8, DTAG +12, E1 in +16, FPTEMP
;; (the destination) +20, ETEMP (the source) +32 [FPSP040] fpsp.h
(mem-write 16 (handler 11) #xF327)       ; fsave %sp@- at the handler
(tf :m68040 '(#xF200 #x0421) "fmod; fsave" :fp `((0 . ,+10+) (1 . ,+3+)) :n 2
    :check (lambda (c)
             (let ((sp (areg c 7)) (m :m68040))
               (want m "unimp frame: sp" sp (- #x8000 12 44))
               (want m "unimp frame: head" (mem-read 32 sp) #x41280000)
               (want m "unimp frame: STAG" (mem-read 8 (+ sp 4)) 0)
               (want m "unimp frame: CMDREG1B" (mem-read 16 (+ sp 8)) #x0421)
               (want m "unimp frame: E1" (mem-read 8 (+ sp 16)) 4)
               (want m "unimp frame: FPTEMP se" (mem-read 32 (+ sp 20)) #x40020000)
               (want m "unimp frame: FPTEMP hi" (mem-read 32 (+ sp 24)) #xA0000000)
               (want m "unimp frame: ETEMP se" (mem-read 32 (+ sp 32)) #x40000000)
               (want m "unimp frame: ETEMP hi" (mem-read 32 (+ sp 36)) #xC0000000))))
;; the 68060: FScc, FDBcc, FTRAPcc unimplemented; immediate extended operands,
;; dynamic FMOVEM lists: unimplemented effective address (vector 60)
(unimp :m68060 (tf :m68060 '(#xF240 #x0001) nil :check #'identity) "fseq" #x1004 0)
(tf :m68060 '(#xF23C #x4800 #x3FFF #x0000 #xC000 #x0000 #x0000 #x0000) nil
    :check (lambda (c) (want :m68060 "fmove.x #imm: vector 60" (m68k-pc c) (handler 60))))
(tf :m68060 '(#xF227 #xE810) nil :d '((1 . 3))
    :check (lambda (c) (want :m68060 "fmovem.x d1: vector 60" (m68k-pc c) (handler 60))))

;;; ---- the conditionals ----------------------------------------------------------------

(dolist (m *fpus*)
  ;; fbeq .+16 (#x1002 + #xE)
  (tf m '(#xF281 #x000E) "fbeq" :fpsr #x04000000
      :check (lambda (c) (want m "fbeq Z: taken" (m68k-pc c) #x1010)))
  (tf m '(#xF281 #x000E) "fbeq" :fpsr 0
      :check (lambda (c) (want m "fbeq: not taken" (m68k-pc c) #x1004)))
  ;; fbgt on a NaN: false, BSUN and IOP
  (tf m '(#xF292 #x000E) "fbgt" :fpsr #x01000000
      :check (lambda (c) (want m "fbgt NaN: not taken" (m68k-pc c) #x1004)
               (want m "fbgt NaN: BSUN IOP" (fpsr c) #x01008080)))
  ;; fbun: true on a NaN, no BSUN
  (tf m '(#xF288 #x000E) "fbun" :fpsr #x01000000
      :check (lambda (c) (want m "fbun NaN: taken" (m68k-pc c) #x1010) (want m "fbun NaN: fpsr" (fpsr c) #x01000000))))
(dolist (m '(:m68020 :m68030 :m68040))
  ;; fseq %d0
  (tf m '(#xF240 #x0001) "fseq" :fpsr #x04000000 :d '((0 . #x12345600))
      :check (lambda (c) (want m "fseq Z" (dreg c 0) #x123456FF)))
  ;; fdbne %d0,.+2: from the displacement word, #x1004 - 2
  (tf m '(#xF248 #x000E #xFFFE) "fdbne" :fpsr #x04000000 :d '((0 . 5))
      :check (lambda (c) (want m "fdbne: d0" (dreg c 0) 4) (want m "fdbne: branch" (m68k-pc c) #x1002)))
  (tf m '(#xF248 #x000E #xFFFE) "fdbne" :fpsr #x04000000 :d '((0 . #x10000))
      :check (lambda (c) (want m "fdbne: d0 -1" (dreg c 0) #x1FFFF) (want m "fdbne: falls" (m68k-pc c) #x1006)))
  (tf m '(#xF248 #x000E #xFFFE) "fdbne" :fpsr 0 :d '((0 . 5))
      :check (lambda (c) (want m "fdbne true: d0 kept" (dreg c 0) 5) (want m "fdbne true: falls" (m68k-pc c) #x1006)))
  ;; ftrapeq: vector 7
  (tf m '(#xF27C #x0001) nil :fpsr #x04000000
      :check (lambda (c) (want m "ftrapeq: vector 7" (m68k-pc c) (handler 7)))))

;;; ---- control registers, FMOVEM -------------------------------------------------------

(dolist (m *fpus*)
  (tf m '(#xF200 #xB000) "fmove.l fpcr,d0" :fpcr #x30
      :check (lambda (c) (want m "fmove.l fpcr,d0" (dreg c 0) #x30)))
  (tf m '(#xF200 #x9000) "fmove.l d0,fpcr" :d '((0 . #xFFFFFFFF))
      :check (lambda (c) (want m "fmove.l d0,fpcr: mask" (m68k-fpcr c) #xFFF0)))
  ;; fmoveml %fpcr/%fpsr,%sp@-: FPCR at the lower address
  (tf m '(#xF227 #xB800) "fmovem.l" :fpcr #x10 :fpsr #x08000000
      :check (lambda (c) (want m "fmovem.l sp" (areg c 7) (- #x8000 8))
               (want m "fmovem.l fpcr" (mem-read 32 (areg c 7)) #x10)
               (want m "fmovem.l fpsr" (mem-read 32 (+ (areg c 7) 4)) #x08000000)))
  ;; fmovemx %fp0-%fp1,%sp@-: FP0 at the lower address
  (tf m '(#xF227 #xE003) "fmovem.x -(sp)" :fp `((0 . ,+1+) (1 . ,+2+))
      :check (lambda (c) (let ((sp (areg c 7)))
                           (want m "fmovem.x sp" sp (- #x8000 24))
                           (want m "fmovem.x fp0" (mem-read 32 sp) #x3FFF0000)
                           (want m "fmovem.x fp1" (mem-read 32 (+ sp 12)) #x40000000)
                           (want m "fmovem.x fp1 hi" (mem-read 32 (+ sp 16)) #x80000000))))
  ;; fmovemx %sp@+,%fp0-%fp1
  (tf m '(#xF21F #xD0C0) "fmovem.x (sp)+" :a '((7 . #x7000))
      :mem '((#x7000 32 #x40020000) (#x7004 32 #xA0000000) (#x7008 32 0)
             (#x700C 32 #xC0010000) (#x7010 32 #xA0000000) (#x7014 32 0))
      :check (lambda (c) (want m "fmovem.x (sp)+ fp0" (fpreg c 0) +10+)
               (want m "fmovem.x (sp)+ fp1" (fpreg c 1) (x #xC001 #xA000000000000000))
               (want m "fmovem.x (sp)+ sp" (areg c 7) #x7018))))

;;; ---- FSAVE and FRESTORE --------------------------------------------------------------

(dolist (m *fpus*)
  ;; after a reset the FPU is null: a null frame
  (tf m '(#xF327) "fsave null" :mem '((#x7FF4 32 #xFFFFFFFF) (#x7FFC 32 #xFFFFFFFF))
      :check (lambda (c) (let ((n (if (eq m :m68060) 12 4)))
                           (want m "fsave null: sp" (areg c 7) (- #x8000 n))
                           (want m "fsave null: 0" (mem-read 32 (areg c 7)) 0))))
  ;; FNOP then FSAVE: idle
  (tf m '(#xF280 #x0000 #xF327) "fnop; fsave" :n 2
      :check (lambda (c)
               (let ((sp (areg c 7)))
                 (ecase m
                   (:m68020 (want m "idle 68881: sp" sp (- #x8000 #x1C))
                    (want m "idle 68881: head" (mem-read 32 sp) #x1F180000)
                    (want m "idle 68881: BIU" (mem-read 32 (+ sp #x18)) #x08000000))
                   (:m68030 (want m "idle 68882: sp" sp (- #x8000 #x3C))
                    (want m "idle 68882: head" (mem-read 32 sp) #x1F380000)
                    (want m "idle 68882: BIU" (mem-read 32 (+ sp #x38)) #x08000000))
                   (:m68040 (want m "idle 68040: sp" sp (- #x8000 4))
                    (want m "idle 68040: head" (mem-read 32 sp) #x41000000))
                   (:m68060 (want m "idle 68060: sp" sp (- #x8000 12))
                    (want m "idle 68060: byte 2" (mem-read 8 (+ sp 2)) #x60))))))
  ;; FRESTORE of a null frame: the FPU reset (FPCR 0, the registers NaNs)
  (tf m '(#xF35F) "frestore null" :fpcr #x10 :fp `((0 . ,+1+)) :a '((7 . #x7000))
      :mem '((#x7000 32 0) (#x7004 32 0) (#x7008 32 0))
      :check (lambda (c) (want m "frestore null: fpcr" (m68k-fpcr c) 0)
               (want m "frestore null: fp0" (fpreg c 0) (x #x7FFF #xFFFFFFFFFFFFFFFF))
               (want m "frestore null: sp" (areg c 7) (+ #x7000 (if (eq m :m68060) 12 4)))))
  ;; FSAVE in user mode: privilege violation
  (tf m '(#xF327) nil :sr #x0000 :a '((7 . #x6000))
      :check (lambda (c) (want m "fsave user: vector 8" (m68k-pc c) (handler 8)))))
;; the 68882's idle frame given to the 68881: a format error (vector 14)
(tf :m68020 '(#xF35F) nil :a '((7 . #x7000)) :mem '((#x7000 32 #x1F380000))
    :check (lambda (c) (want :m68020 "frestore 68882 frame: vector 14" (m68k-pc c) (handler 14))))
(tf :m68030 '(#xF35F) "frestore idle" :a '((7 . #x7000)) :mem '((#x7000 32 #x1F380000))
    :check (lambda (c) (want :m68030 "frestore idle: sp" (areg c 7) (+ #x7000 #x3C))))
(refused :m68020 (tf :m68020 '(#xF35F) nil :a '((7 . #x7000)) :mem '((#x7000 32 #x1FB40000)) :check #'identity)
         "frestore busy" +refused-fp-busy+)

;; the processor's reset resets the FPU: null, FPCR 0, the registers NaNs
(dolist (m *fpus*)
  (let ((c (tf m '(#xF280 #x0000) "fnop" :fpcr #x10 :check #'identity)))
    (mem-write 32 0 #x8000) (mem-write 32 4 #x1000)
    (funcall (mfn m "RESET") c)
    (want m "reset: null" (m68k-fpstate c) 0)
    (want m "reset: fpcr" (m68k-fpcr c) 0)
    (want m "reset: fp7" (fpreg c 7) (x #x7FFF #xFFFFFFFFFFFFFFFF))
    (mem-write 32 0 0) (mem-write 32 4 0)))

(summary)
