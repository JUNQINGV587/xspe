;;;; guest.lisp - x86-64 as a guest: decoding guest code, the executor over the forms, the step.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest role of the description (docs/isa.md, "As a guest"): the same
;;;; forms the host role emits are decoded from guest memory and run.
;;;;
;;;;   (x86-step cpu)   decode the instruction at RIP (a cache by address),
;;;;                    run its form, move RIP on -> 0, or a stop code
;;;;
;;;; Decoding ([SDM] Vol. 2A, 2.1-2.3): the legacy prefixes (66, F2, F3,
;;;; LOCK, the segment overrides; FS and GS give their base, the others
;;;; nothing in 64-bit mode, Vol. 3A, 3.4.4), REX, VEX (C4, C5), the opcode
;;;; and the ModRM/SIB/displacement/immediates as each form's encoding word
;;;; (defx86.lisp) says. The candidates of an opcode are tried in definition
;;;; order (the aliases decode as the first, as enc.lisp's x86-decode). A
;;;; REX.W or a repeat prefix that no form of the opcode has is the prefix of
;;;; one that doesn't name it (REX.W on JMP r/m64; REP on a string
;;;; instruction, below).
;;;;
;;;; Running: a form's register function (X86/<name>) or, when its r/m is
;;;; memory, its memory function (X86M/<name>) with the operand's effective
;;;; address: base + index * scale + displacement (RIP-relative: from the next
;;;; instruction), plus the FS or GS base under that override (Vol. 2A, 2.2.1.6
;;;; and 3.7.5). A string instruction under REP/REPE/REPNE repeats as the REP
;;;; page's Operation says: while RCX is not 0, the instruction, RCX less 1,
;;;; and for CMPS and SCAS the stop on ZF (REPE: ZF = 0, REPNE: ZF = 1).
;;;;
;;;; Forms of 256-bit operands (ymm) are not run: a value of the generated C is
;;;; at most 128 bits wide (docs/ctil.md); they stop as unread.
;;;;
;;;; Stop codes: +X86-OK+, +X86-FAULT+ (a form raised: X86-FAULT has the
;;;; kind), +X86-UNDECODED+ (no form has the bytes), +X86-UNREAD+ (the form's
;;;; Operation isn't read: no function; X86-LAST-FORM says which),
;;;; +X86-HIREG+ (AH, CH, DH, BH: not modelled).

(in-package :isa.x86)

(defconstant +x86-ok+ 0)
(defconstant +x86-fault+ 1)
(defconstant +x86-undecoded+ 2)
(defconstant +x86-unread+ 3)
(defconstant +x86-hireg+ 4)

;; the decoded instruction
(defstruct (x86-dec (:conc-name x86d-))
  (form -1 :type (signed-byte 32))
  (reg 0 :type u8) (rm 0 :type u8) (vvvv 0 :type u8)
  (mem 0 :type u8) (base 0 :type u8) (index 0 :type u8) (scale 1 :type u8) (disp 0 :type (signed-byte 32))
  (imm 0 :type u64) (len 0 :type u8)
  (seg 0 :type u8)                 ; 0 none, 1 FS, 2 GS
  (rep 0 :type u8)                 ; 0 none, 1 F3 (REP, REPE), 2 F2 (REPNE)
  (rex 0 :type u8)                 ; 1 when a REX prefix was there
  (asize 64 :type u8))             ; 32 under the 67 prefix

(declaim (type x86-dec *x86-dec*) (type (signed-byte 32) *x86-last-form*))
(defparameter *x86-dec* (make-x86-dec))
(defparameter *x86-last-form* -1)

;;; ---- the candidates of an opcode ---------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun x86-opcode-keys (f)
    "the keys (map * 256 + opcode byte) form F decodes from"
    (let* ((e (x86f-enc f)) (map (ldb (byte 2 8) e)) (opc (ldb (byte 8 0) e)))
      (if (= (ldb (byte 1 23) e) 1)
          (loop for r below 8 collect (+ (* map 256) (logior (logand opc #xF8) r)))
          (list (+ (* map 256) opc)))))

  (defun x86-buckets ()
    "key -> the forms (indices, in order) of that opcode"
    (let ((h (make-hash-table)))
      (dolist (f (x86-form-list))
        (dolist (k (x86-opcode-keys f))
          (push (x86f-index f) (gethash k h))))
      (let ((out nil))
        (maphash (lambda (k v) (push (cons k (sort (copy-list v) #'<)) out)) h)
        (sort out #'< :key #'car)))))

;; (x86-find-form key vex p66 rep w l pp opc modrm) -> the first form of the
;; opcode whose encoding matches, or -1
(defmacro define-x86-find-form ()
  `(defun x86-find-form (key vex p66 rep w l pp map opc modrm)
     (declare (type u32 key) (type u8 vex p66 rep w l pp map opc modrm))
     (case key
       ,@(mapcar (lambda (b)
                   `(,(car b)
                     (cond ,@(mapcar (lambda (i)
                                       `((x86-match-p ,(aref *x86-enc* i) vex p66 rep w l pp map opc modrm) ,i))
                                     (cdr b))
                           (t -1))))
                 (x86-buckets))
       (otherwise -1))))

(define-x86-find-form)

;;; ---- decoding from guest memory ---------------------------------------------------------

(defmacro x86-byte (a) `(mem-read 8 ,a))

(defun x86-read-le (a n)
  "the N bytes at guest address A, little-endian"
  (declare (type u64 a) (type u8 n))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (i n v)
      (setq v (logior v (ash (x86-byte (+ a i)) (* 8 i)))))))

(defun x86-decode-at (pc d)
  "decode the instruction at guest address PC into D -> its form, or -1"
  (declare (type u64 pc) (type x86-dec d))
  (let ((p pc) (p66 0) (rep 0) (rex 0) (vex 0) (w 0) (l 0) (pp 0) (map 0) (vvvv 0)
        (r 0) (x 0) (b 0) (seg 0) (asize 64) (form -1) (go t))
    (declare (type u64 p) (type u8 p66 rep rex vex w l pp map vvvv r x b seg asize) (type (signed-byte 32) form))
    ;; legacy prefixes (Vol. 2A, 2.1.1), in any order
    (loop while go do
      (let ((c (x86-byte p)))
        (cond ((= c #x66) (setq p66 1))
              ((= c #xF3) (setq rep 1))
              ((= c #xF2) (setq rep 2))
              ((= c #x64) (setq seg 1))
              ((= c #x65) (setq seg 2))
              ((= c #x67) (setq asize 32))
              ((or (= c #xF0) (= c #x2E) (= c #x36) (= c #x3E) (= c #x26)) nil)
              (t (setq go nil)))
        (when go (setq p (+ p 1)))))
    (when (= (logand (x86-byte p) #xF0) #x40)
      (setq rex (x86-byte p) p (+ p 1)
            w (ldb (byte 1 3) rex) r (ldb (byte 1 2) rex) x (ldb (byte 1 1) rex) b (ldb (byte 1 0) rex)))
    (cond ((= (x86-byte p) #xC5)
           (let ((v1 (x86-byte (+ p 1))))
             (setq vex 1 map 1 r (- 1 (ldb (byte 1 7) v1)) vvvv (logxor 15 (ldb (byte 4 3) v1))
                   l (ldb (byte 1 2) v1) pp (ldb (byte 2 0) v1) p (+ p 2))))
          ((= (x86-byte p) #xC4)
           (let ((v1 (x86-byte (+ p 1))) (v2 (x86-byte (+ p 2))))
             (setq vex 1 r (- 1 (ldb (byte 1 7) v1)) x (- 1 (ldb (byte 1 6) v1)) b (- 1 (ldb (byte 1 5) v1))
                   map (ldb (byte 5 0) v1) w (ldb (byte 1 7) v2) vvvv (logxor 15 (ldb (byte 4 3) v2))
                   l (ldb (byte 1 2) v2) pp (ldb (byte 2 0) v2) p (+ p 3))))
          ((= (x86-byte p) #x0F)
           (setq map 1 p (+ p 1))
           (when (or (= (x86-byte p) #x38) (= (x86-byte p) #x3A))
             (setq map (if (= (x86-byte p) #x38) 2 3) p (+ p 1)))))
    (let* ((opc (x86-byte p)) (modrm (x86-byte (+ p 1))) (key (+ (* (wrap 2 map) 256) opc)) (rep-of 0))
      (declare (type u8 rep-of))
      (setq form (if (> map 3) -1 (x86-find-form key vex p66 rep w l pp map opc modrm)))
      ;; a prefix no form of the opcode names: REX.W (JMP r/m64's), the repeat prefixes (a string
      ;; instruction's, REP RET's), both
      (when (and (< form 0) (= vex 0) (= w 1))
        (setq form (x86-find-form key vex p66 rep 0 l pp map opc modrm)))
      (when (and (< form 0) (= vex 0) (/= rep 0))
        (setq rep-of rep form (x86-find-form key vex p66 0 w l pp map opc modrm))
        (when (and (< form 0) (= w 1))
          (setq form (x86-find-form key vex p66 0 0 l pp map opc modrm))))
      (when (and (< form 0) (= vex 0) (= p66 1))
        ;; an operand-size prefix on a form of no 16-bit size (a padding 66 before a NOP or a call)
        (setq form (x86-find-form key vex 0 rep w l pp map opc modrm)))
      (when (>= form 0)
        (let ((e (aref *x86-enc* form)))
          (setq p (+ p 1))
          (setf (x86d-form d) form (x86d-vvvv d) vvvv (x86d-mem d) 0 (x86d-reg d) 0 (x86d-rm d) 0
                (x86d-seg d) seg (x86d-rep d) rep-of (x86d-rex d) (if (= rex 0) 0 1) (x86d-asize d) asize)
          (cond ((= (x86e plusr e) 1) (setf (x86d-rm d) (logior (ash b 3) (logand opc 7))))
                ((>= (x86e extra e) 256) (setq p (+ p 1)))
                ((/= (x86e modrm e) 0)
                 (let ((mod (ldb (byte 2 6) modrm)) (rm (ldb (byte 3 0) modrm)))
                   (setf (x86d-reg d) (logior (ash r 3) (ldb (byte 3 3) modrm)))
                   (setq p (+ p 1))
                   (if (= mod 3)
                       (setf (x86d-rm d) (logior (ash b 3) rm))
                       (let ((base (logior (ash b 3) rm)) (index 16) (scale 1) (dispsize (case mod (1 1) (2 4) (t 0))))
                         (declare (type u8 base index scale dispsize))
                         (setf (x86d-mem d) 1)
                         (when (= rm 4)
                           (let ((sib (x86-byte p)))
                             (setq p (+ p 1)
                                   scale (ash 1 (ldb (byte 2 6) sib))
                                   index (logior (ash x 3) (ldb (byte 3 3) sib))
                                   base (logior (ash b 3) (ldb (byte 3 0) sib)))
                             (when (= index 4) (setq index 16))
                             (when (and (= mod 0) (= (ldb (byte 3 0) sib) 5)) (setq dispsize 4 base 17))))
                         (when (and (= mod 0) (= rm 5)) (setq base 16 dispsize 4))
                         ;; base 16: RIP-relative; 17: none (SIB's base 5 with mod 0)
                         (setf (x86d-base d) base (x86d-index d) index (x86d-scale d) scale
                               (x86d-disp d) (if (= dispsize 1)
                                                 (sext 8 (x86-read-le p 1))
                                                 (sext 32 (x86-read-le p dispsize))))
                         (setq p (+ p dispsize)))))))
          (setf (x86d-imm d) (logior (x86-read-le p (x86e imm e))
                                     (ash (x86-read-le (+ p (x86e imm e)) (x86e imm2 e)) 32)))
          (setq p (+ p (x86e imm e) (x86e imm2 e)))
          (setf (x86d-len d) (wrap 8 (- p pc)))))
      (setf (x86d-form d) form)
      form)))

;;; ---- the decode cache -------------------------------------------------------------------
;;; Guest code is not written while it runs (no JIT on the machines that use this guest); a
;;; machine that loads code over code calls x86-cache-flush.

(defconstant +x86-cache+ 65536)
(defmacro define-x86-cache (&rest slots)
  `(progn
     (declaim ,@(mapcar (lambda (s) `(type (simple-array ,(second s) (,+x86-cache+)) ,(first s))) slots))
     ,@(mapcar (lambda (s) `(defparameter ,(first s) (make-array ,+x86-cache+ :element-type ',(second s)
                                                                               :initial-element ,(third s))))
               slots)))
(define-x86-cache
  (*xc-pc* u64 #xFFFFFFFFFFFFFFFF) (*xc-form* (signed-byte 32) -1) (*xc-reg* u8 0) (*xc-rm* u8 0)
  (*xc-vvvv* u8 0) (*xc-mem* u8 0) (*xc-base* u8 0) (*xc-index* u8 0) (*xc-scale* u8 1)
  (*xc-disp* (signed-byte 32) 0) (*xc-imm* u64 0) (*xc-len* u8 0) (*xc-seg* u8 0) (*xc-rep* u8 0)
  (*xc-asize* u8 64) (*xc-hi* u8 0))

(defun x86-cache-flush ()
  (dotimes (i +x86-cache+) (setf (aref *xc-pc* i) #xFFFFFFFFFFFFFFFF)))

;; which of a form's register fields name byte registers: bit 0 its ModRM.reg operand, bit 1 its r/m
;; (or +r) operand
(defmacro define-x86-byteroles ()
  (let ((v (mapcar (lambda (f)
                     (let ((m 0))
                       (dolist (o (x86f-operands f) m)
                         (when (and (eq (third o) 'gpr) (= (fourth o) 8))
                           (case (second o) (:reg (setq m (logior m 1))) ((:rm :opreg) (setq m (logior m 2))))))))
                   (x86-form-list))))
    `(progn
       (declaim (type (simple-array u8 (,(length v))) *x86-byteroles*))
       (defparameter *x86-byteroles* (make-array ,(length v) :element-type 'u8 :initial-contents ',v)))))
(define-x86-byteroles)

;; does form FORM name AH..BH: a byte register operand numbered 4-7 with no REX (Vol. 2A, 2.1.5)
(defun x86-hireg-p (form d)
  (declare (type (signed-byte 32) form) (type x86-dec d))
  (let ((b (aref *x86-byteroles* form)))
    (and (= (x86d-rex d) 0)
         (or (and (logbitp 0 b) (>= (x86d-reg d) 4) (< (x86d-reg d) 8))
             (and (logbitp 1 b) (= (x86d-mem d) 0) (>= (x86d-rm d) 4) (< (x86d-rm d) 8))))))

(defun x86-fetch (pc)
  "the cache slot holding the decoded instruction at PC (decoded now if it isn't there); its form < 0
   when nothing decodes"
  (declare (type u64 pc))
  (let ((i (wrap 16 (logxor pc (ash pc -16)))))
    (declare (type u32 i))
    (unless (= (aref *xc-pc* i) pc)
      (let* ((d *x86-dec*) (f (x86-decode-at pc d)))
        (setf (aref *xc-pc* i) pc (aref *xc-form* i) f)
        (when (>= f 0)
          (setf (aref *xc-reg* i) (x86d-reg d) (aref *xc-rm* i) (x86d-rm d) (aref *xc-vvvv* i) (x86d-vvvv d)
                (aref *xc-mem* i) (x86d-mem d) (aref *xc-base* i) (x86d-base d) (aref *xc-index* i) (x86d-index d)
                (aref *xc-scale* i) (x86d-scale d) (aref *xc-disp* i) (x86d-disp d) (aref *xc-imm* i) (x86d-imm d)
                (aref *xc-len* i) (x86d-len d) (aref *xc-seg* i) (x86d-seg d) (aref *xc-rep* i) (x86d-rep d)
                (aref *xc-asize* i) (x86d-asize d)
                (aref *xc-hi* i) (if (x86-hireg-p f d) 1 0)))))
    i))

;;; ---- the executor ------------------------------------------------------------------------

;; FXSAVE m512 ([SDM] FXSAVE, Table 3-53): FCW (#x37F, FNINIT's) at 0, MXCSR at 24, its mask at 28, the
;; xmm registers at 160 + 16 n; FXRSTOR m512 reads MXCSR and the xmm registers back
(defun x86-fxsave (cpu memp ea)
  (declare (type x86 cpu) (type u8 memp) (type u64 ea) (ignorable memp))
  (dotimes (i 32) (mem-write 128 (+ ea (* 16 i)) 0 :le))
  (mem-write 16 ea #x37F :le)
  (mem-write 32 (+ ea 24) (x86-mxcsr cpu) :le)
  (mem-write 32 (+ ea 28) #xFFFF :le)
  (dotimes (i 16) (mem-write 128 (+ ea 160 (* 16 i)) (aref (x86-xmm cpu) i) :le))
  nil)

(defun x86-fxrstor (cpu memp ea)
  (declare (type x86 cpu) (type u8 memp) (type u64 ea) (ignorable memp))
  (setf (x86-mxcsr cpu) (mem-read 32 (+ ea 24) :le))
  (dotimes (i 16) (setf (aref (x86-xmm cpu) i) (mem-read 128 (+ ea 160 (* 16 i)) :le)))
  nil)

;; the VEX.256 forms run on halves (*x86-halves-256* below)
(defun x86-h-insert (cpu reg rm vvvv memp ea imm)
  "VINSERTF128 ymm1, ymm2, xmm3/m128, imm8: ymm2 with the half imm8[0] chooses replaced by xmm3/m128"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm))
  (let ((lo (aref (x86-xmm cpu) vvvv)) (hi (aref (x86-ymmh cpu) vvvv))
        (v (if (= memp 1) (mem-read 128 ea :le) (aref (x86-xmm cpu) rm))))
    (if (logbitp 0 imm) (setq hi v) (setq lo v))
    (setf (aref (x86-xmm cpu) reg) lo (aref (x86-ymmh cpu) reg) hi))
  nil)

(defun x86-h-extract (cpu reg rm vvvv memp ea imm)
  "VEXTRACTF128 xmm1/m128, ymm2, imm8: the half imm8[0] chooses (a register destination's upper half zeroed)"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm) (ignorable vvvv))
  (let ((v (if (logbitp 0 imm) (aref (x86-ymmh cpu) reg) (aref (x86-xmm cpu) reg))))
    (if (= memp 1)
        (mem-write 128 ea v :le)
        (setf (aref (x86-xmm cpu) rm) v (aref (x86-ymmh cpu) rm) 0)))
  nil)

(defun x86-h-perm2 (cpu reg rm vvvv memp ea imm)
  "VPERM2I128 ymm1, ymm2, ymm3/m256, imm8: each half one of the sources' four halves (imm8[1:0], [5:4]),
   or zero (imm8[3], [7])"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm))
  (let* ((a0 (aref (x86-xmm cpu) vvvv)) (a1 (aref (x86-ymmh cpu) vvvv))
         (b0 (if (= memp 1) (mem-read 128 ea :le) (aref (x86-xmm cpu) rm)))
         (b1 (if (= memp 1) (mem-read 128 (+ ea 16) :le) (aref (x86-ymmh cpu) rm)))
         (lo (case (ldb (byte 2 0) imm) (0 a0) (1 a1) (2 b0) (t b1)))
         (hi (case (ldb (byte 2 4) imm) (0 a0) (1 a1) (2 b0) (t b1))))
    (setf (aref (x86-xmm cpu) reg) (if (logbitp 3 imm) 0 lo)
          (aref (x86-ymmh cpu) reg) (if (logbitp 7 imm) 0 hi)))
  nil)

(defun x86-h-bcast128 (cpu reg rm vvvv memp ea imm)
  "VBROADCASTF128 ymm1, m128: the 128 bits in both halves"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm) (ignorable rm vvvv memp imm))
  (let ((v (mem-read 128 ea :le)))
    (setf (aref (x86-xmm cpu) reg) v (aref (x86-ymmh cpu) reg) v))
  nil)

(defun x86-h-bcast64 (cpu reg rm vvvv memp ea imm)
  "VBROADCASTSD ymm1, xmm2/m64: the 64 bits in each of the four quadwords"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm) (ignorable vvvv imm))
  (let* ((q (if (= memp 1) (mem-read 64 ea :le) (wrap 64 (aref (x86-xmm cpu) rm)))) (v (logior (ash q 64) q)))
    (setf (aref (x86-xmm cpu) reg) v (aref (x86-ymmh cpu) reg) v))
  nil)

(defun x86-h-zeroall (cpu reg rm vvvv memp ea imm)
  "VZEROALL: every vector register 0"
  (declare (type x86 cpu) (type u8 reg rm vvvv memp) (type u64 ea imm) (ignorable reg rm vvvv memp ea imm))
  (dotimes (i 16) (setf (aref (x86-xmm cpu) i) 0 (aref (x86-ymmh cpu) i) 0))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun x86-call-args (f memp)
    "the arguments of form F's function from the decoded fields (REG RM VVVV EA IMM)"
    (let* ((ops (remove-if-not #'x86-explicit-p (x86f-operands f)))
           (imms (count-if (lambda (o) (eq (second o) :imm)) ops))
           (k 0) (m (and memp (x86-mem-operand (x86f-operands f)))))
      (mapcar (lambda (o)
                (ecase (second o)
                  (:reg 'reg)
                  (:rm (if (eq o m) 'ea 'rm))
                  (:opreg 'rm)
                  (:vvvv 'vvvv)
                  (:is4 '(ldb (byte 4 4) imm))
                  (:imm (prog1 (if (< imms 2) 'imm (if (= k 0) '(ldb (byte 32 0) imm) '(ash imm -32)))
                          (incf k)))))
              ops)))

  (defun x86-tree-has (x pred)
    (or (funcall pred x) (and (consp x) (or (x86-tree-has (car x) pred) (x86-tree-has (cdr x) pred)))))

  ;; forms ctil lowers to C that doesn't compile: PSHUFLW's (wrap 16 (ash src1 (- k))) of a 128-bit
  ;; SRC1 by a run-time K (an open problem of ctil's 128-bit lowering)
  (defparameter *x86-guest-ctil-bugs* '(pshuflw.xmm.xmm/m128.imm8 vpshuflw.xmm.xmm/m128.imm8))

  (defun x86-guest-runnable-p (f)
    "can form F's functions be lowered: no 256-bit operand, no signed 128-bit value (IDIV r/m64's
     dividend): a value of the generated C is at most 128 bits, unsigned past 64 (docs/ctil.md)"
    (and (<= (x86f-vlen f) 128)
         (not (member (x86f-name f) *x86-guest-ctil-bugs*))
         (notany (lambda (o) (> (fourth o) 128)) (x86f-operands f))
         (not (x86-tree-has (x86f-body f)
                            (lambda (x) (and (consp x)
                                             (or (and (eq (car x) 'sext) (eql (second x) 128))
                                                 ;; a field of a width known at run time (BZHI's): ctil's
                                                 ;; LDB and DPB take constant sizes
                                                 (and (eq (car x) 'byte) (not (numberp (second x)))))))))))

  ;; VEX.256 forms whose Operation does to each 128-bit half what the VEX.128 form does to its whole
  ;; (the SDM's 'VEX.256 encoded version' sections repeat the 128-bit one on DEST[255:128]): the
  ;; mnemonics, of forms whose vector operands are all 256 bits
  (defparameter *x86-lanewise-256*
    '("vmovups" "vmovaps" "vmovupd" "vmovapd" "vmovdqu" "vmovdqa" "vmovshdup" "vmovsldup" "vmovddup"
      "vxorps" "vxorpd" "vandps" "vandpd" "vandnps" "vandnpd" "vorps" "vorpd" "vpxor" "vpand" "vpandn" "vpor"
      "vaddps" "vaddpd" "vsubps" "vsubpd" "vmulps" "vmulpd" "vdivps" "vdivpd" "vminps" "vminpd" "vmaxps" "vmaxpd"
      "vsqrtps" "vsqrtpd" "vrcpps" "vrsqrtps" "vroundps" "vroundpd" "vaddsubps" "vaddsubpd" "vhaddps" "vhaddpd"
      "vcmpps" "vcmppd" "vcvtdq2ps" "vcvtps2dq" "vcvttps2dq" "vunpcklps" "vunpckhps" "vunpcklpd" "vunpckhpd"
      "vshufps" "vshufpd" "vblendps" "vblendpd" "vblendvps" "vblendvpd" "vpermilps" "vpermilpd"
      "vfmadd132ps" "vfmadd213ps" "vfmadd231ps" "vfmadd132pd" "vfmadd213pd" "vfmadd231pd"
      "vfmsub132ps" "vfmsub213ps" "vfmsub231ps" "vfnmadd132ps" "vfnmadd213ps" "vfnmadd231ps"
      "vpaddb" "vpaddw" "vpaddd" "vpaddq" "vpsubb" "vpsubw" "vpsubd" "vpsubq" "vpaddsb" "vpaddsw" "vpaddusb"
      "vpaddusw" "vpsubsb" "vpsubsw" "vpsubusb" "vpsubusw" "vpcmpeqb" "vpcmpeqw" "vpcmpeqd" "vpcmpeqq"
      "vpcmpgtb" "vpcmpgtw" "vpcmpgtd" "vpcmpgtq" "vpminub" "vpminuw" "vpminud" "vpminsb" "vpminsw" "vpminsd"
      "vpmaxub" "vpmaxuw" "vpmaxud" "vpmaxsb" "vpmaxsw" "vpmaxsd" "vpmullw" "vpmulld" "vpmulhw" "vpmulhuw"
      "vpmuludq" "vpmuldq" "vpmaddwd" "vpavgb" "vpavgw" "vpabsb" "vpabsw" "vpabsd" "vpsadbw" "vpshufb" "vpshufd"
      "vpshufhw" "vpunpcklbw" "vpunpcklwd" "vpunpckldq" "vpunpcklqdq" "vpunpckhbw" "vpunpckhwd" "vpunpckhdq"
      "vpunpckhqdq" "vpacksswb" "vpackssdw" "vpackuswb" "vpackusdw" "vpalignr" "vpblendvb" "vpblendw"
      "vpsllw" "vpslld" "vpsllq" "vpsrlw" "vpsrld" "vpsrlq" "vpsraw" "vpsrad" "vpslldq" "vpsrldq"))

  (defun x86-name-sub (s from to)
    (let ((i (search from s)))
      (if i (x86-name-sub (concatenate 'string (subseq s 0 i) to (subseq s (+ i (length from)))) from to) s)))

  (defun x86-half-form (f)
    "the VEX.128 form a lane-wise VEX.256 form F runs as twice, one 128-bit half at a time; nil"
    (when (and (= (x86f-vlen f) 256) (search "VEX." (x86f-opcode f))
               (every (lambda (o) (or (not (member (third o) '(vec mem))) (= (fourth o) 256))) (x86f-operands f))
               (member (subseq (symbol-name (x86f-name f)) 0 (position #\. (symbol-name (x86f-name f))))
                       *x86-lanewise-256* :test #'string-equal))
      (let* ((n (x86-name-sub (x86-name-sub (string-downcase (symbol-name (x86f-name f))) "ymm" "xmm") "m256" "m128"))
             (g (gethash (intern (string-upcase n) :isa.x86) *x86-forms*)))
        (when (and g (not (x86f-unread g)) (x86-guest-runnable-p g)
                   (= (length (x86f-operands g)) (length (x86f-operands f))))
          g))))

  (defun x86-vec-num (o)
    "the register number of vector operand O in the executor's terms"
    (ecase (second o) (:reg 'reg) (:rm 'rm) (:vvvv 'vvvv) (:is4 '(ldb (byte 4 4) imm)) (:fixed (getf (nthcdr 5 o) :fixed 0))))

  (defun x86-split-arm (f g)
    "run VEX.256 form F as G on the low halves, then on the high halves (the halves of the vector
     registers swapped in, the memory operand 16 bytes on), DEST's halves the two results"
    (let* ((m (x86-mem-operand (x86f-operands g)))
           (vecs (remove-if-not (lambda (o) (eq (third o) 'vec)) (x86f-operands g)))
           (dest (first (x86f-operands g)))
           (dreg (and (eq (third dest) 'vec) (x86-vec-num dest)))
           (nums (remove-duplicates (mapcar #'x86-vec-num vecs) :test #'equal))
           (los (loop for k below (length nums) collect (intern (format nil "LO~D" k) :isa.x86)))
           (his (loop for k below (length nums) collect (intern (format nil "HI~D" k) :isa.x86)))
           (call (lambda (ea)
                   (let ((reg `(,(x86-fn-name (x86f-name g)) cpu ,@(x86-call-args g nil)))
                         (mem (when m `(let ((ea ,ea)) (,(x86-mem-fn-name (x86f-name g)) cpu ,@(x86-call-args g t))))))
                     (cond ((and m (eq (third m) 'mem)) mem) (m `(if (= memp 1) ,mem ,reg)) (t reg))))))
      `(let (,@(mapcar (lambda (lo n) `(,lo (aref (x86-xmm cpu) ,n))) los nums)
             ,@(mapcar (lambda (hi n) `(,hi (aref (x86-ymmh cpu) ,n))) his nums)
             (res 0))
         (declare (type u128 ,@los ,@his res) (ignorable ,@los ,@his))
         ,(funcall call 'ea)
         ,@(when dreg `((setq res (aref (x86-xmm cpu) ,dreg))))
         ,@(mapcar (lambda (hi n) `(setf (aref (x86-xmm cpu) ,n) ,hi)) his nums)
         ,(funcall call '(wrap 64 (+ ea 16)))
         ,@(if dreg
               `((let ((h (aref (x86-xmm cpu) ,dreg)))
                   ,@(mapcar (lambda (lo n) `(setf (aref (x86-xmm cpu) ,n) ,lo)) los nums)
                   (setf (aref (x86-xmm cpu) ,dreg) res (aref (x86-ymmh cpu) ,dreg) h)))
               (mapcar (lambda (lo hi n) `(setf (aref (x86-xmm cpu) ,n) ,lo (aref (x86-ymmh cpu) ,n) ,hi))
                       los his nums)))))

  ;; VEX.256 forms that are not lane-wise, run on the halves of the registers (XMM: bits 127-0, YMMH:
  ;; 255-128) as their Operations say ([SDM] VINSERTF128, VEXTRACTF128, VPERM2I128, VBROADCAST,
  ;; VPBROADCAST, VZEROALL); a broadcast to a ymm is its VEX.128 form's result in both halves
  (defparameter *x86-halves-256*
    '((vinsertf128.ymm.ymm.xmm/m128.imm8 . x86-h-insert) (vinserti128.ymm.ymm.xmm/m128.imm8 . x86-h-insert)
      (vextractf128.xmm/m128.ymm.imm8 . x86-h-extract) (vextracti128.xmm/m128.ymm.imm8 . x86-h-extract)
      (vperm2i128.ymm.ymm.ymm/m256.imm8 . x86-h-perm2) (vperm2f128.ymm.ymm.ymm/m256.imm8 . x86-h-perm2)
      (vbroadcastf128.ymm.m128 . x86-h-bcast128) (vbroadcasti128.ymm.m128 . x86-h-bcast128)
      (vbroadcastsd.ymm.m64 . x86-h-bcast64) (vbroadcastsd.ymm.xmm . x86-h-bcast64)
      (vzeroall . x86-h-zeroall)))

  ;; FXSAVE and FXRSTOR, by opcode (their rows' operand 'm' is misread: the forms have odd names), whose
  ;; Operation is the 512-byte layout of their page's Table 3-53: run on the state there is (x87 isn't
  ;; modelled: its control word as at FNINIT, its other fields 0)
  (defparameter *x86-state-forms* '(("NP 0F AE /0" . x86-fxsave) ("NP 0F AE /1" . x86-fxrstor)))

  (defun x86-broadcast-half (f)
    "the VEX.128 form of a broadcast to a ymm (vbroadcastss.ymm.m32 -> vbroadcastss.xmm.m32); nil"
    (let ((n (string-downcase (symbol-name (x86f-name f)))))
      (when (and (or (search "broadcastss.ymm" n) (search "pbroadcast" n)) (search ".ymm." n))
        (let ((g (gethash (intern (string-upcase (x86-name-sub n ".ymm." ".xmm.")) :isa.x86) *x86-forms*)))
          (and g (not (x86f-unread g)) (x86-guest-runnable-p g) g)))))

  (defun x86-exec-arm (f)
    (let* ((m (x86-mem-operand (x86f-operands f)))
           (reg `(,(x86-fn-name (x86f-name f)) cpu ,@(x86-call-args f nil)))
           (mem (when m `(,(x86-mem-fn-name (x86f-name f)) cpu ,@(x86-call-args f t)))))
      `(,(x86f-index f)
        ,(cond ((assoc (x86f-opcode f) *x86-state-forms* :test #'string=)
                `(,(cdr (assoc (x86f-opcode f) *x86-state-forms* :test #'string=)) cpu memp ea))
               ((assoc (x86f-name f) *x86-halves-256*)
                `(,(cdr (assoc (x86f-name f) *x86-halves-256*)) cpu reg rm vvvv memp ea imm))
               ((x86-broadcast-half f)
                (let ((g (x86-broadcast-half f)))
                  `(progn ,(second (x86-exec-arm g))
                          (setf (aref (x86-ymmh cpu) reg) (aref (x86-xmm cpu) reg)))))
               ((x86-half-form f) (x86-split-arm f (x86-half-form f)))
               ((x86f-unread f) '(setq unread t))
               ;; a 256-bit (ymm) form: values of the run time are at most 128 bits (ctil): not run
               ((not (x86-guest-runnable-p f)) '(setq unread t))
               ((and m (eq (third m) 'mem)) mem)
               (m `(if (= memp 1) ,mem ,reg))
               (t reg))))))

(defmacro define-x86-execute ()
  `(defun x86-execute (cpu form reg rm vvvv memp ea imm)
     "run FORM with its decoded operands (EA: the memory operand's address) -> T, or NIL when the
      form's Operation isn't read"
     (declare (type x86 cpu) (type (signed-byte 32) form) (type u8 reg rm vvvv memp) (type u64 ea imm)
              (ignorable reg rm vvvv memp ea imm))
     (let ((unread nil))
       (case form
         ,@(mapcar #'x86-exec-arm (x86-form-list))
         (otherwise (setq unread t)))
       (not unread))))

(define-x86-execute)

;;; ---- the step ---------------------------------------------------------------------------

(defun x86-ea (cpu i)
  "the effective address of cache slot I's memory operand"
  (declare (type x86 cpu) (type u32 i))
  (let* ((base (aref *xc-base* i)) (index (aref *xc-index* i))
         (a (+ (cond ((= base 16) (x86-nrip cpu)) ((= base 17) 0) (t (aref (x86-gprs cpu) base)))
               (if (= index 16) 0 (* (aref (x86-gprs cpu) index) (aref *xc-scale* i)))
               (aref *xc-disp* i)))
         (a2 (if (= (aref *xc-asize* i) 32) (wrap 32 a) (wrap 64 a))))
    (case (aref *xc-seg* i)
      (1 (wrap 64 (+ a2 (x86-fsbase cpu))))
      (2 (wrap 64 (+ a2 (x86-gsbase cpu))))
      (otherwise a2))))

;; string instructions (MOVS ... SCAS: opcodes A4-A7, AA-AF of the one-byte map), and those whose
;; repetition stops on ZF (CMPS A6 A7, SCAS AE AF)
(defmacro x86-string-opc-p (e)
  `(and (= (x86e map ,e) 0) (or (and (>= (x86e opc ,e) #xA4) (<= (x86e opc ,e) #xA7))
                               (and (>= (x86e opc ,e) #xAA) (<= (x86e opc ,e) #xAF)))))
(defmacro x86-zf-string-p (e) `(or (= (x86e opc ,e) #xA6) (= (x86e opc ,e) #xA7) (= (x86e opc ,e) #xAE) (= (x86e opc ,e) #xAF)))

(defun x86-step (cpu)
  "run the instruction at RIP -> +X86-OK+ or a stop code (RIP stays at the instruction)"
  (declare (type x86 cpu))
  (let* ((pc (x86-rip cpu)) (i (x86-fetch pc)) (form (aref *xc-form* i)))
    (setq *x86-last-form* form)
    (cond ((< form 0) +x86-undecoded+)
          ((= (aref *xc-hi* i) 1) +x86-hireg+)
          (t
           (setf (x86-nrip cpu) (wrap 64 (+ pc (aref *xc-len* i))) (x86-fault cpu) 0)
           (let* ((memp (aref *xc-mem* i)) (ea (if (= memp 1) (x86-ea cpu i) 0)) (e (aref *x86-enc* form))
                  (ok t))
             (if (and (/= (aref *xc-rep* i) 0) (x86-string-opc-p e))
                 ;; REP/REPE/REPNE ([SDM] "REP/REPE/REPZ/REPNE/REPNZ", Operation)
                 (loop while (and ok (/= (aref (x86-gprs cpu) 1) 0) (= (x86-fault cpu) 0))
                       do (setq ok (x86-execute cpu form (aref *xc-reg* i) (aref *xc-rm* i) (aref *xc-vvvv* i)
                                                memp ea (aref *xc-imm* i)))
                          (setf (aref (x86-gprs cpu) 1) (wrap 64 (- (aref (x86-gprs cpu) 1) 1)))
                          (when (and (x86-zf-string-p e)
                                     (if (= (aref *xc-rep* i) 1) (= (ldb (byte 1 6) (x86-rflags cpu)) 0) (= (ldb (byte 1 6) (x86-rflags cpu)) 1)))
                            (return)))
                 (setq ok (x86-execute cpu form (aref *xc-reg* i) (aref *xc-rm* i) (aref *xc-vvvv* i)
                                       memp ea (aref *xc-imm* i))))
             (cond ((not ok) +x86-unread+)
                   ((/= (x86-fault cpu) 0) +x86-fault+)
                   (t (setf (x86-rip cpu) (x86-nrip cpu)) +x86-ok+)))))))

;; (x86-say-form form): print form FORM's name (for a stop's report)
(defmacro define-x86-say-form ()
  `(defun x86-say-form (form)
     (declare (type (signed-byte 32) form))
     (case form
       ,@(mapcar (lambda (f) `(,(x86f-index f) (host-write-string ,(string-downcase (symbol-name (x86f-name f))))))
                 (x86-form-list))
       (otherwise (host-write-string "(none)")))
     nil))

(define-x86-say-form)
