;;;; x87stack.lisp - the x87 FPU's register stack, its tags and status: one description, defined in each x86 mode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SDM] Vol. 2, each form's page: its rows (opcode, instruction) and its
;;;; Operation, which the forms (x87forms.lisp) say in the helpers' words
;;;; below: ST(i) is X87-GET, "TOP := TOP - 1; ST(0) := ..." is X87-PUSH,
;;;; PopRegisterStack is X87-POP, "DEST := DEST + SRC" (with every rule a
;;;; page's exceptions and results table give) is X87-ARITH of x87.lisp.
;;;; sdmgen does not read these pages yet (their operands ST(i), m32fp...,
;;;; the stack, and conditions in words: *x86-unread*, rows "an x87 register
;;;; in the opcode", "an operand it can't read"); a form of x87forms.lisp
;;;; takes the place of the generated form of its name, and adds the rows
;;;; sdmgen leaves out.
;;;;
;;;; The state (each mode's state.lisp): R0-R7 (ST), FCW, FSW (TOP in bits
;;;; 13-11) and the full tag word FTW (two bits per register: 00 valid, 01
;;;; zero, 10 special, 11 empty), which each write keeps ([SDM] FSTENV *(and
;;;; Vol. 1, 8.1.7, unverified)*). The instruction and data pointers and the
;;;; last opcode are not kept: they read 0.
;;;;
;;;; The stack faults (Vol. 1, 8.5.1.1 *(unverified)*, as the pages' "#IS
;;;; Stack underflow/overflow occurred" and C1 say): reading an empty
;;;; register sets IE and SF and clears C1; pushing onto a full one sets IE,
;;;; SF and C1. Masked, the destination gets the QNaN indefinite.
;;;;
;;;; Exceptions: a flag sets its FSW bit (sticky). An unmasked one sets ES
;;;; and B ("Exception summary status", Vol. 1, 8.1.3.1 *(unverified)*);
;;;; an unmasked IE, DE or ZE writes no result. The x87 then raises #MF
;;;; before the next waiting x87 instruction (each form but FNINIT, FNCLEX,
;;;; FNSTCW, FNSTSW, FNSTENV, FNSAVE: [SDM] FWAIT "Causes the processor to
;;;; check for and handle pending, unmasked, floating-point exceptions");
;;;; the guest takes it as the fault :x87-float, which a machine without a
;;;; handler refuses by its name. Not described: the result an unmasked
;;;; overflow or underflow writes (its exponent biased by 24576, Vol. 1,
;;;; 4.9.2 *(unverified)*); the masked result is written instead, then #MF
;;;; stops a machine without a handler.
;;;;
;;;; One text for IA-32 and x86-64: DEFINE-X87-STACK defines it in the
;;;; package of an x86 mode (defx86.lisp's DEFINE-X86-MODE: :i386 in
;;;; src/isa/i386/x87.lisp, :x86 in x87x64.lisp). X87-INSTANCE reads each
;;;; symbol of this file's package again in the mode's, as the text would
;;;; read there, and gives these names the mode's: %STATE in a name its
;;;; state's (%STATE-FCW: I386-FCW, X86-FCW), %FLAGS and %PC its flags
;;;; register's and instruction pointer's, %EA the type of an address and
;;;; %EA-BITS its width, %NREGS its count of general (and xmm) registers;
;;;; %MXCSR-MASK is the model's, DEFINE-X87-STACK's argument.

(in-package :isa.x86)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun x87-replace (s old new)
    "the string S with each OLD in it NEW"
    (let ((i (search old s)))
      (if i
          (concatenate 'string (subseq s 0 i) new (x87-replace (subseq s (+ i (length old))) old new))
          s)))

  (defun x87-instance (key forms &optional subst)
    "FORMS, read in this package, as the text of x86 mode KEY's package: each symbol of this package
     interned there by its name, with %STATE, %FLAGS and %PC in a name the mode's state, flags register
     and instruction pointer (%STATE-FCW: I386-FCW), %EA, %EA-BITS and %NREGS the mode's, and each symbol
     of the alist SUBST its value"
    (let* ((mode (x86-mode key))
           (pkg (find-package (x86-mode-package mode)))
           (here (find-package :isa.x86)))
      (labels ((sym (s)
                 (cond ((assoc s subst) (cdr (assoc s subst)))
                       ((eq s '%ea) (x86-mode-ea-type mode))
                       ((eq s '%ea-bits) (x86-mode-width mode))
                       ((eq s '%nregs) (length (x86-mode-gprs mode)))
                       ((eq (symbol-package s) here)
                        (intern (x87-replace
                                 (x87-replace
                                  (x87-replace (symbol-name s) "%STATE" (symbol-name (x86-mode-state mode)))
                                  "%FLAGS" (symbol-name (x86-mode-flags mode)))
                                 "%PC" (symbol-name (x86-mode-pc mode)))
                                pkg))
                       (t s)))
               (walk (x)
                 (cond ((and x (symbolp x)) (sym x))
                       ((consp x) (cons (walk (car x)) (walk (cdr x))))
                       (t x))))
        (walk forms))))

  (defparameter *x87-stack*
    '(
    ;; the guest's memory as the instructions reach it (core's MEM: the flat memory, or a machine's bus,
    ;; bus.lisp), little-endian
    (defmacro x87-mem (n a) `(with-isa (%state) (mem ,n ,a)))
    (defmacro x87-set-mem (n a v) `(with-isa (%state) (set-mem ,n ,a ,v)))

    ;;; ---- the register stack ------------------------------------------------------------------

    (defmacro x87-wait ()
      "a waiting x87 instruction: #MF first when an unmasked exception is pending (FSW.ES)"
      `(when (= (bit-at (%state-fsw cpu) 7) 1) (raise :x87-float)))

    (defun x87-top (cpu)
      (declare (type %state cpu))
      (with-isa (%state) (bit-field (reg fsw) 11 3)))

    (defun x87-phys (cpu i)
      "the register R(n) that ST(I) is"
      (declare (type %state cpu) (type u8 i))
      (logand (+ (x87-top cpu) i) 7))

    (defun x87-empty-p (cpu i)
      (declare (type %state cpu) (type u8 i))
      (with-isa (%state) (= (bit-field (reg ftw) (* 2 (x87-phys cpu i)) 2) 3)))

    (defun x87-get (cpu i)
      "ST(I)"
      (declare (type %state cpu) (type u8 i))
      (with-isa (%state) (wrap 80 (reg st (x87-phys cpu i)))))

    (defun x87-set-tag (cpu n tag)
      (declare (type %state cpu) (type u8 n tag))
      (with-isa (%state) (set-reg ftw (dpb tag (byte 2 (* 2 n)) (reg ftw)))))

    (defun x87-put (cpu i v)
      "ST(I) := V, with its tag"
      (declare (type %state cpu) (type u8 i) (type (unsigned-byte 80) v))
      (let ((n (x87-phys cpu i)))
        (with-isa (%state) (set-reg st n v))
        (x87-set-tag cpu n (x87-tag v))))

    (defun x87-set-top (cpu top)
      (declare (type %state cpu) (type u8 top))
      (with-isa (%state) (set-reg fsw (dpb top (byte 3 11) (reg fsw)))))

    (defun x87-pop (cpu)
      "PopRegisterStack: ST(0) empty, TOP + 1"
      (declare (type %state cpu))
      (x87-set-tag cpu (x87-phys cpu 0) 3)
      (x87-set-top cpu (logand (+ (x87-top cpu) 1) 7)))

    (defun x87-blocks-p (cpu f)
      "does an unmasked IE, DE or ZE among the flags F keep the result from being written?"
      (declare (type %state cpu) (type u16 f))
      ;; an invalid operation is reported alone (X87-STATUS)
      (with-isa (%state) (/= (logand (if (/= (logand f +x87-ie+) 0) +x87-ie+ f) 7 (lognot (reg fcw))) 0)))

    (defun x87-status (cpu f c1)
      "the flags F into the FSW: the exception bits (sticky), SF, C1 from F when C1 is 1, ES and B. An
       invalid operation is the only exception reported, and an unmasked DE stops the operation before
       the others are found (Vol. 1, 8.7, the exceptions' priority)"
      (declare (type %state cpu) (type u16 f) (type u1 c1))
      (with-isa (%state)
        (let ((s (logior (reg fsw)
                         (logand f (cond ((/= (logand f +x87-ie+) 0) (logior +x87-ie+ +x87-sf+))
                                         ((/= (logand f +x87-de+ (lognot (reg fcw))) 0) +x87-de+)
                                         (t #x7F)))))
              ;; C1 0 when the operation stopped there, but for a stack fault's C1
              (c1v (if (or (and (/= (logand f +x87-ie+) 0) (= (logand f +x87-sf+) 0))
                           (/= (logand f +x87-de+ (lognot (reg fcw))) 0))
                       0
                       (bit-at f 9))))
          (when (= c1 1) (setq s (dpb c1v (byte 1 9) s)))
          (set-reg fsw (if (/= (logand s #x3F (lognot (reg fcw))) 0)
                           (logior s +x87-es+ +x87-b+)
                           (logand s (lognot (logior +x87-es+ +x87-b+)))))))
      nil)

    (defun x87-cc (cpu c3 c2 c1 c0)
      "the condition codes"
      (declare (type %state cpu) (type u1 c3 c2 c1 c0))
      (with-isa (%state)
        (set-reg fsw (logior (logand (reg fsw) (lognot (logior +x87-c0+ +x87-c1+ +x87-c2+ +x87-c3+)))
                             (* c0 +x87-c0+) (* c1 +x87-c1+) (* c2 +x87-c2+) (* c3 +x87-c3+))))
      nil)

    (defconstant +x87-underflow+ (logior +x87-ie+ +x87-sf+))
    (defconstant +x87-overflow+ (logior +x87-ie+ +x87-sf+ +x87-c1+))

    (defun x87-underflow (cpu d pop)
      "a stack underflow of an instruction whose destination is ST(D): masked, the indefinite there"
      (declare (type %state cpu) (type u8 d pop))
      (let ((masked (not (x87-blocks-p cpu +x87-underflow+))))
        (x87-status cpu +x87-underflow+ 1)
        (when masked
          (x87-put cpu d +x87-indefinite+)
          (when (= pop 1) (x87-pop cpu))))
      nil)

    (defun x87-push (cpu r)
      "TOP := TOP - 1; ST(0) := the value of the result R, with R's flags; onto a full register a stack
       overflow"
      (declare (type %state cpu) (type (unsigned-byte 96) r))
      (let ((f (x87-flags r)))
        (cond ((/= (bit-field (%state-ftw cpu) (* 2 (x87-phys cpu 7)) 2) 3)
               (let ((masked (not (x87-blocks-p cpu +x87-overflow+))))
                 (x87-status cpu +x87-overflow+ 1)
                 (when masked
                   (x87-set-top cpu (x87-phys cpu 7))
                   (x87-put cpu 0 +x87-indefinite+))))
              ;; an unmasked DE (a denormal m32fp or m64fp) does not keep FLD from loading (the host's x87)
              ((x87-blocks-p cpu (logand f (lognot +x87-de+))) (x87-status cpu f 1))
              (t (x87-set-top cpu (x87-phys cpu 7))
                 ;; FLD m32fp and m64fp quiet a signaling NaN (with IE); FLD ST(i) copies it
                 (x87-put cpu 0 (if (/= (logand f +x87-ie+) 0) (x87-quiet (x87-val r)) (x87-val r)))
                 (x87-status cpu (logand f (lognot +x87-c1+)) 1))))
      nil)

    (defun x87-result (cpu d r pop)
      "ST(D) := the value of the result R; its flags and C1; then PopRegisterStack when POP is 1"
      (declare (type %state cpu) (type u8 d pop) (type (unsigned-byte 96) r))
      (let ((f (x87-flags r)))
        (unless (x87-blocks-p cpu f)
          (x87-put cpu d (x87-val r))
          (when (= pop 1) (x87-pop cpu)))
        (x87-status cpu f 1))
      nil)

    ;;; ---- arithmetic --------------------------------------------------------------------------

    (defun x87-op-st (cpu op d i j pop)
      "ST(D) := ST(I) op ST(J) (OP: X87-ARITH's), then pop when POP is 1"
      (declare (type %state cpu) (type u8 op d i j pop))
      (if (or (x87-empty-p cpu i) (x87-empty-p cpu j))
          (x87-underflow cpu d pop)
          (x87-result cpu d (x87-arith op (%state-fcw cpu) (x87-get cpu i) (x87-get cpu j)) pop)))

    (defun x87-op-v (cpu op rev v)
      "ST(0) := ST(0) op V, or V op ST(0) with REV 1; V a result (a memory operand converted, its flags)"
      (declare (type %state cpu) (type u8 op rev) (type (unsigned-byte 96) v))
      (if (x87-empty-p cpu 0)
          (x87-underflow cpu 0 0)
          (let* ((a (x87-get cpu 0)) (b (x87-val v))
                 (r (if (= rev 1) (x87-arith op (%state-fcw cpu) b a) (x87-arith op (%state-fcw cpu) a b))))
            ;; V's DE too, but for a division by zero (as X87-ARITH) or a NaN ST(0) (the host's x87)
            (x87-result cpu 0 (x87-pack (x87-val r)
                                        (logior (x87-flags r)
                                                (logand (x87-flags v)
                                                        (if (or (/= (logand (x87-flags r) +x87-ze+) 0)
                                                                (x87-nan-p a))
                                                            #x3D #x3F))))
                        0))))

    (defun x87-unary (cpu r)
      "ST(0) := the result R of an operation on ST(0) (already checked not empty)"
      (declare (type %state cpu) (type (unsigned-byte 96) r))
      (x87-result cpu 0 r 0))

    ;;; ---- loads and stores --------------------------------------------------------------------

    (defun x87-load80 (ea)
      (declare (type %ea ea))
      (logior (x87-mem 64 ea) (ash (x87-mem 16 (wrap %ea-bits (+ ea 8))) 64)))

    (defun x87-store80 (ea v)
      (declare (type %ea ea) (type (unsigned-byte 80) v))
      (x87-set-mem 64 ea (wrap 64 v))
      (x87-set-mem 16 (wrap %ea-bits (+ ea 8)) (bit-field v 64 16))
      nil)

    (defun x87-fld-st (cpu i)
      "FLD ST(i): temp := ST(i); TOP := TOP - 1; ST(0) := temp"
      (declare (type %state cpu) (type u8 i))
      (if (x87-empty-p cpu i)
          (x87-push cpu (x87-pack +x87-indefinite+ +x87-underflow+))
          (x87-push cpu (x87-get cpu i))))

    (defun x87-store (cpu kind w ea pop)
      "FST, FSTP, FIST, FISTP, FISTTP, FBSTP to memory at EA: KIND 0 a float of W bits (32, 64, 80), 1 an
       integer of W bits rounded in RC, 2 an integer truncated, 3 packed BCD (W 80)"
      (declare (type %state cpu) (type u8 kind w pop) (type %ea ea))
      (let* ((empty (x87-empty-p cpu 0))
             (x (if empty +x87-indefinite+ (x87-get cpu 0)))
             (r (cond ((= kind 3) (x87-to-bcd (%state-fcw cpu) x))
                      ((= kind 0) (case w
                                    (32 (x87-to-f32 (%state-fcw cpu) x))
                                    (64 (x87-to-f64 (%state-fcw cpu) x))
                                    (t x)))
                      (t (x87-to-int w (- kind 1) (%state-fcw cpu) x))))
             (f0 (if empty +x87-underflow+ (x87-flags r)))
             ;; FST m32fp or m64fp of a value that overflows, or is tiny, with OE or UE unmasked stores
             ;; nothing and reports that exception alone ([SDM] Vol. 1, 8.5.4, 8.5.5 *(unverified)*; the host's x87)
             (f (cond ((or (/= kind 0) (= w 80) empty (/= (logand f0 +x87-ie+) 0)) f0)
                      ((and (/= (logand f0 +x87-oe+) 0) (= (bit-at (%state-fcw cpu) 3) 0)) +x87-oe+)
                      ((and (= (bit-at (%state-fcw cpu) 4) 0) (not (fzero-p :ext80 x))
                            (< (x87-lead-exp x) (if (= w 32) -126 -1022)))
                       +x87-ue+)
                      (t f0)))
             ;; the masked response to an empty ST(0): the indefinite of the format
             (v (if empty
                    (case kind
                      (0 (case w (32 +x87-indefinite32+) (64 +x87-indefinite64+) (t +x87-indefinite+)))
                      (3 +x87-bcd-indefinite+)
                      (t (ash 1 (- w 1))))
                    (x87-val r))))
        (unless (or (x87-blocks-p cpu f) (and (= kind 0) (/= f f0)))
          (case w
            (16 (x87-set-mem 16 ea (wrap 16 v)))
            (32 (x87-set-mem 32 ea (wrap 32 v)))
            (64 (x87-set-mem 64 ea (wrap 64 v)))
            (t (x87-store80 ea v)))
          (when (= pop 1) (x87-pop cpu)))
        (x87-status cpu f 1))
      nil)

    (defun x87-fst-st (cpu i pop)
      "FST ST(i), FSTP ST(i): ST(i) := ST(0)"
      (declare (type %state cpu) (type u8 i pop))
      (if (x87-empty-p cpu 0)
          (x87-underflow cpu i pop)
          (progn (x87-put cpu i (x87-get cpu 0))
                 (when (= pop 1) (x87-pop cpu))
                 (x87-status cpu 0 1))))

    ;; the constants of FLD1 ... FLDZ ([SDM] FLD1/FLDL2T/...: "an internal 66-bit constant is rounded (as
    ;; specified by the RC field ...)"; no #P, no C1): the 66-bit truncations (bc -l, scale 60) with a sticky
    ;; bit below them, as the constants are irrational, so the rounding of each is the correct one, which the
    ;; host's x87 gives in every RC (i386_x87diff); (exponent of the leading bit . the 66 bits)
    (defun x87-constant (cpu k)
      "constant K (0 +1.0, 1 log2 10, 2 log2 e, 3 pi, 4 log10 2, 5 ln 2, 6 +0.0) rounded in RC"
      (declare (type %state cpu) (type u8 k))
      (let ((e 0) (c 0))
        (declare (type (signed-byte 16) e) (type (unsigned-byte 66) c))
        (case k
          (1 (setq e 1 c #x35269E12F346E2BF9))
          (2 (setq e 0 c #x2E2A8ECA5705FC2EE))
          (3 (setq e 1 c #x3243F6A8885A308D3))
          (4 (setq e -2 c #x268826A13EF3FDE62))
          (5 (setq e -1 c #x2C5C85FDF473DE6AF)))
        (case k
          (0 (ash #x3FFF8 60))
          (6 0)
          (t (fround-parts :ext80 (x87-rm (%state-fcw cpu)) 0 (- e 66) (logior (ash c 1) 1))))))

    ;;; ---- comparisons -------------------------------------------------------------------------

    (defun x87-compare-cc (cpu quiet b pops)
      "FCOM, FUCOM, FTST, FICOM: ST(0) compared with the result B into C3, C2, C0 (C1 0), then POPS pops"
      (declare (type %state cpu) (type u1 quiet) (type u8 pops) (type (unsigned-byte 96) b))
      (let* ((empty (or (x87-empty-p cpu 0) (/= (logand (x87-flags b) +x87-sf+) 0)))
             (r (if empty (x87-pack 3 +x87-underflow+) (x87-compare quiet (x87-get cpu 0) (x87-val b))))
             (f (logior (x87-flags r) (logand (x87-flags b) #x3F)))
             (c (x87-val r)))
        ;; > 000, < 001, = 100, unordered 111; written when an unmasked exception keeps the pops (the
        ;; host's x87, i386_x87diff)
        (x87-cc cpu (if (>= c 2) 1 0) (if (= c 3) 1 0) 0 (if (or (= c 1) (= c 3)) 1 0))
        (unless (x87-blocks-p cpu f)
          (dotimes (k pops) (x87-pop cpu)))
        (x87-status cpu (logand f (lognot +x87-c1+)) 1))
      nil)

    (defun x87-compare-st (cpu quiet i pops)
      "FCOM ST(i) and its kin: an empty ST(i) is an underflow"
      (declare (type %state cpu) (type u1 quiet) (type u8 i pops))
      (if (x87-empty-p cpu i)
          (x87-compare-cc cpu quiet (x87-pack 0 +x87-underflow+) pops)
          (x87-compare-cc cpu quiet (x87-get cpu i) pops)))

    (defun x87-comi (cpu quiet i pop)
      "FCOMI, FUCOMI and their P forms: ZF, PF, CF in bits 2-0 (> 000, < 001, = 100, unordered 111), also
       when an unmasked exception keeps the pop (the host's x87, i386_x87diff)"
      (declare (type %state cpu) (type u1 quiet) (type u8 i pop))
      (let* ((empty (or (x87-empty-p cpu 0) (x87-empty-p cpu i)))
             (r (if empty (x87-pack 3 +x87-underflow+) (x87-compare quiet (x87-get cpu 0) (x87-get cpu i))))
             (f (x87-flags r)) (c (x87-val r)) (out (case (ldb (byte 2 0) r) (0 0) (1 1) (2 4) (t 7))))
        (declare (ignorable c))
        (unless (x87-blocks-p cpu f)
          (when (= pop 1) (x87-pop cpu)))
        (x87-status cpu (logand f (lognot +x87-c1+)) 1)
        out))

    (defun x87-xam (cpu)
      "FXAM: C1 the sign of ST(0), C3 C2 C0 its class; empty 101"
      (declare (type %state cpu))
      (let* ((x (x87-get cpu 0)) (c (if (x87-empty-p cpu 0) 5 (x87-class x))))
        (x87-cc cpu (bit-at c 2) (bit-at c 1) (bit-at x 79) (bit-at c 0)))
      nil)

    ;;; ---- the other instructions on ST(0) -----------------------------------------------------

    (defun x87-sign (cpu op)
      "FCHS (OP 0), FABS (1): the sign bit only, no exception but the underflow; C1 0"
      (declare (type %state cpu) (type u8 op))
      (if (x87-empty-p cpu 0)
          (x87-underflow cpu 0 0)
          (let ((x (x87-get cpu 0)))
            (x87-put cpu 0 (if (= op 0) (logxor x (ash 1 79)) (logand x (lognot (ash 1 79)))))
            (x87-status cpu 0 1))))

    (defun x87-xch (cpu i)
      "FXCH ST(i): an empty register of the two is the indefinite first (masked underflow); C1 0"
      (declare (type %state cpu) (type u8 i))
      (if (or (x87-empty-p cpu 0) (x87-empty-p cpu i))
          (let ((masked (not (x87-blocks-p cpu +x87-underflow+))))
            (x87-status cpu +x87-underflow+ 1)
            (when masked
              (let ((a (if (x87-empty-p cpu 0) +x87-indefinite+ (x87-get cpu 0)))
                    (b (if (x87-empty-p cpu i) +x87-indefinite+ (x87-get cpu i))))
                (x87-put cpu 0 b)
                (x87-put cpu i a))))
          (let ((a (x87-get cpu 0)) (b (x87-get cpu i)))
            (x87-put cpu 0 b)
            (x87-put cpu i a)
            (x87-status cpu 0 1))))

    (defun x87-cmov (cpu cond i)
      "FCMOVcc ST(0), ST(i): ST(0) := ST(i) when COND is 1; an empty one of the two is an underflow"
      (declare (type %state cpu) (type u1 cond) (type u8 i))
      (cond ((or (x87-empty-p cpu 0) (x87-empty-p cpu i)) (x87-underflow cpu 0 0))
            ((= cond 1) (x87-put cpu 0 (x87-get cpu i)))
            (t nil))
      nil)

    ;;; ---- the control instructions ------------------------------------------------------------

    (defun x87-init (cpu)
      "FNINIT: FCW 037FH, FSW 0, every register empty"
      (declare (type %state cpu))
      (with-isa (%state) (set-reg fcw #x37F) (set-reg fsw 0) (set-reg ftw #xFFFF))
      nil)

    (defun x87-env-store (cpu ea)
      "the 28-byte environment image at EA (32-bit protected mode, [SDM] FSTENV; Vol. 1, Figure 8-9
       *(unverified)*): FCW at 0, FSW at 4, FTW at 8 (each the low 16 bits of a doubleword, the high ones
       all 1 *(unverified; the host's x87)*), the pointers and the opcode at 12-27 (not kept: 0)"
      (declare (type %state cpu) (type %ea ea))
      (with-isa (%state)
        (x87-set-mem 32 ea (logior #xFFFF0000 (reg fcw)))
        (x87-set-mem 32 (wrap %ea-bits (+ ea 4)) (logior #xFFFF0000 (reg fsw)))
        (x87-set-mem 32 (wrap %ea-bits (+ ea 8)) (logior #xFFFF0000 (reg ftw))))
      (dotimes (k 4) (x87-set-mem 32 (wrap %ea-bits (+ ea 12 (* 4 k))) 0))
      nil)

    (defun x87-env-load (cpu ea)
      "FLDENV's image (as X87-ENV-STORE); a tag that is not empty is the one the register's value has"
      (declare (type %state cpu) (type %ea ea))
      (with-isa (%state)
        (set-reg fcw (x87-mem 16 ea))
        (set-reg fsw (x87-mem 16 (wrap %ea-bits (+ ea 4))))
        (let ((w (x87-mem 16 (wrap %ea-bits (+ ea 8)))))
          (set-reg ftw w)
          (dotimes (n 8)
            (unless (= (bit-field w (* 2 n) 2) 3)
              (x87-set-tag cpu n (x87-tag (wrap 80 (reg st n))))))))
      (x87-status cpu 0 0)
      nil)

    (defun x87-save (cpu ea)
      "FNSAVE: the environment, ST(0)..ST(7) (10 bytes each) after it, then FNINIT"
      (declare (type %state cpu) (type %ea ea))
      (x87-env-store cpu ea)
      (dotimes (k 8) (x87-store80 (wrap %ea-bits (+ ea 28 (* 10 k))) (x87-get cpu k)))
      (x87-init cpu))

    (defun x87-restore (cpu ea)
      "FRSTOR: the environment, then ST(0)..ST(7)"
      (declare (type %state cpu) (type %ea ea))
      (with-isa (%state)
        (set-reg fsw (x87-mem 16 (wrap %ea-bits (+ ea 4)))))
      (dotimes (k 8) (with-isa (%state) (set-reg st (x87-phys cpu k) (x87-load80 (wrap %ea-bits (+ ea 28 (* 10 k))))))) 
      (x87-env-load cpu ea))

    (defun x87-ldcw (cpu v)
      "FLDCW: FCW := V; ES and B as the new masks say"
      (declare (type %state cpu) (type u16 v))
      (with-isa (%state) (set-reg fcw v))
      (x87-status cpu 0 0))

    ;;; ---- FSCALE, FXTRACT, FPREM, FPREM1, FRNDINT ---------------------------------------------

    (defun x87-two (cpu op)
      "an operation on ST(0) and ST(1) into ST(0): OP 0 FSCALE, 1 FPREM, 2 FPREM1 (with C2, and C0 C3 C1
       the quotient's low bits when it is complete)"
      (declare (type %state cpu) (type u8 op))
      (if (or (x87-empty-p cpu 0) (x87-empty-p cpu 1))
          (x87-underflow cpu 0 0)
          (let* ((a (x87-get cpu 0)) (b (x87-get cpu 1))
                 (r (case op
                      (0 (x87-scale (%state-fcw cpu) a b))
                      (1 (x87-rem 0 a b))
                      (t (x87-rem 1 a b))))
                 (f (x87-flags r)))
            ;; a remainder (exact) under the normals with UE unmasked: the bias-adjusted one, UE (the host's
            ;; x87, [SDM] Vol. 1, 8.5.5)
            (when (and (/= op 0) (= (bit-at (%state-fcw cpu) 4) 0) (x87-denormal-p (x87-val r))
                       (not (x87-blocks-p cpu f)))
              (setq f (logior f +x87-ue+)
                    r (x87-pack (x87-scale-exact (x87-val r) +x87-bias-adjust+) f)))
            (if (= op 0)
                (x87-result cpu 0 r 0)
                (progn
                  (unless (x87-blocks-p cpu f)
                    (x87-put cpu 0 (x87-val r))
                    (if (/= (logand f +x87-c2+) 0)
                        (x87-cc cpu (bit-at (%state-fsw cpu) 14) 1 0 (bit-at (%state-fsw cpu) 8))
                        (x87-cc cpu (bit-at f 14) 0 (bit-at f 9) (bit-at f 8))))
                  (x87-status cpu (logand f #x3F) 0))))))

    (defun x87-rndint (cpu)
      "FRNDINT"
      (declare (type %state cpu))
      (if (x87-empty-p cpu 0)
          (x87-underflow cpu 0 0)
          (x87-unary cpu (x87-round-int (%state-fcw cpu) (x87-get cpu 0)))))

    (defun x87-sqrt (cpu)
      "FSQRT"
      (declare (type %state cpu))
      (x87-op-st cpu 4 0 0 0 0))

    (defun x87-extract (cpu)
      "FXTRACT: TEMP := Significand(ST(0)); ST(0) := Exponent(ST(0)); TOP := TOP - 1; ST(0) := TEMP"
      (declare (type %state cpu))
      (cond ((x87-empty-p cpu 0)
             (let ((masked (not (x87-blocks-p cpu +x87-underflow+))))
               (x87-status cpu +x87-underflow+ 1)
               (when masked
                 (x87-put cpu 0 +x87-indefinite+)
                 (x87-push cpu +x87-indefinite+))))
            ((not (x87-empty-p cpu 7))
             (let ((masked (not (x87-blocks-p cpu +x87-overflow+))))
               (x87-status cpu +x87-overflow+ 1)
               (when masked
                 (x87-put cpu 0 +x87-indefinite+)
                 (x87-set-top cpu (x87-phys cpu 7))
                 (x87-put cpu 0 +x87-indefinite+))))
            (t
             (let* ((x (x87-get cpu 0)) (sig (x87-xtract 0 x)) (e (x87-xtract 1 x))
                    (f (logior (x87-flags sig) (x87-flags e))))
               (unless (x87-blocks-p cpu f)
                 (x87-put cpu 0 (x87-val e))
                 (x87-set-top cpu (x87-phys cpu 7))
                 (x87-put cpu 0 (x87-val sig)))
               (x87-status cpu (logand f #x3F) 1))))
      nil)

    (defun x87-fxsave (cpu ea)
      "FXSAVE m512byte ([SDM] FXSAVE, Table 3-53, 32-bit format; 64-bit mode's without REX.W, and with it the
       same bytes while the pointers are not kept): FCW 0, FSW 2, the abridged tag byte 4 (bit n set: R(n) not
       empty), FOP 6, FIP 8, FCS 12, FDP 16, FDS 20 (not kept: 0), MXCSR 24, MXCSR_MASK 28, ST(i)/MM(i) at
       32 + 16i (10 bytes, the rest 0), xmm(i) at 160 + 16i (the mode's 8 or 16), the rest 0 (not written by
       the processor; here 0)"
      (declare (type %state cpu) (type %ea ea))
      (with-isa (%state)
        (dotimes (k 32) (x87-set-mem 128 (wrap %ea-bits (+ ea (* 16 k))) 0))
        (x87-set-mem 16 ea (reg fcw))
        (x87-set-mem 16 (wrap %ea-bits (+ ea 2)) (reg fsw))
        (let ((t8 0))
          (declare (type u8 t8))
          (dotimes (n 8) (unless (= (bit-field (reg ftw) (* 2 n) 2) 3) (setq t8 (logior t8 (ash 1 n)))))
          (x87-set-mem 8 (wrap %ea-bits (+ ea 4)) t8))
        (x87-set-mem 32 (wrap %ea-bits (+ ea 24)) (reg mxcsr))
        ;; MXCSR_MASK: the MXCSR bits the model has (DEFINE-X87-STACK's argument)
        (x87-set-mem 32 (wrap %ea-bits (+ ea 28)) %mxcsr-mask)
        (dotimes (k 8) (x87-store80 (wrap %ea-bits (+ ea 32 (* 16 k))) (x87-get cpu k)))
        (dotimes (k %nregs) (x87-set-mem 128 (wrap %ea-bits (+ ea 160 (* 16 k))) (reg xmm k))))
      nil)

    (defun x87-fxrstor (cpu ea)
      "FXRSTOR m512byte: the image of X87-FXSAVE; a register the abridged tag says is not empty gets the
       tag of its value"
      (declare (type %state cpu) (type %ea ea))
      (with-isa (%state)
        (set-reg fcw (x87-mem 16 ea))
        (set-reg fsw (x87-mem 16 (wrap %ea-bits (+ ea 2))))
        (set-reg mxcsr (logand (x87-mem 32 (wrap %ea-bits (+ ea 24))) %mxcsr-mask))
        (dotimes (k 8) (set-reg st (x87-phys cpu k) (x87-load80 (wrap %ea-bits (+ ea 32 (* 16 k))))))
        (let ((t8 (x87-mem 8 (wrap %ea-bits (+ ea 4)))) (w 0))
          (declare (type u16 w))
          (dotimes (n 8)
            (setq w (dpb (if (logbitp n t8) (x87-tag (wrap 80 (reg st n))) 3) (byte 2 (* 2 n)) w)))
          (set-reg ftw w))
        (dotimes (k %nregs) (set-reg xmm k (x87-mem 128 (wrap %ea-bits (+ ea 160 (* 16 k)))))))
      (x87-status cpu 0 0)
      nil)

    ;;; ---- the transcendental instructions -----------------------------------------------------
    ;;; Their values are src/isa/x86/x87.lisp's (X87-TRIG ...). C2 of FSIN, FCOS, FSINCOS and FPTAN is 1 when
    ;;; the operand is out of range (|ST(0)| >= 2^63: nothing changes, no exception), else 0; C0 and C3 are
    ;;; undefined, and C2 of the others.

    (defun x87-set-c2 (cpu c2)
      (declare (type %state cpu) (type u1 c2))
      (with-isa (%state) (set-reg fsw (dpb c2 (byte 1 10) (reg fsw))))
      nil)

    (defun x87-trans1 (cpu op)
      "FSIN (OP 0), FCOS (1), F2XM1 (2): ST(0) := the function of ST(0)"
      (declare (type %state cpu) (type u8 op))
      (if (x87-empty-p cpu 0)
          (x87-underflow cpu 0 0)
          (let* ((x (x87-get cpu 0))
                 (r (if (= op 2) (x87-exp2m1 (%state-fcw cpu) x) (x87-trig op (%state-fcw cpu) x)))
                 (out (/= (logand (x87-flags r) +x87-c2+) 0)))
            (if out
                (x87-status cpu 0 1)
                (x87-result cpu 0 r 0))
            (when (/= op 2) (x87-set-c2 cpu (if out 1 0)))))
      nil)

    (defun x87-trans-push (cpu op)
      "FPTAN (OP 0): ST(0) := tan ST(0), then 1.0 pushed (a NaN tangent pushed again); FSINCOS (1):
       ST(0) := sin ST(0), then its cosine pushed. An empty ST(0) or a full ST(7) as FXTRACT's"
      (declare (type %state cpu) (type u8 op))
      (cond ((x87-empty-p cpu 0)
             (let ((masked (not (x87-blocks-p cpu +x87-underflow+))))
               (x87-status cpu +x87-underflow+ 1)
               (when masked
                 (x87-put cpu 0 +x87-indefinite+)
                 (x87-push cpu +x87-indefinite+))))
            ((not (x87-empty-p cpu 7))
             (let ((masked (not (x87-blocks-p cpu +x87-overflow+))))
               (x87-status cpu +x87-overflow+ 1)
               (when masked
                 (x87-put cpu 0 +x87-indefinite+)
                 (x87-set-top cpu (x87-phys cpu 7))
                 (x87-put cpu 0 +x87-indefinite+))))
            (t
             (let* ((x (x87-get cpu 0)) (fcw (%state-fcw cpu))
                    (r1 (x87-trig (if (= op 0) 2 0) fcw x))
                    ;; FPTAN pushes 1.0, or the NaN its tangent is (an invalid operand's indefinite): an Intel core
                    (r2 (cond ((= op 1) (x87-trig 1 fcw x))
                              ((x87-nan-p (x87-val r1)) (x87-pack (x87-val r1) 0))
                              (t (x87-pack #x3FFF8000000000000000 0))))
                    ;; C1 is the first result's (an Intel core: [X87HOST])
                    (f (logior (logand (x87-flags r1) (lognot +x87-c2+))
                               (logand (x87-flags r2) (lognot (logior +x87-c1+ +x87-c2+))))))
               (if (/= (logand (x87-flags r1) +x87-c2+) 0)
                   (progn (x87-status cpu 0 1) (x87-set-c2 cpu 1))
                   (progn
                     (unless (x87-blocks-p cpu f)
                       (x87-put cpu 0 (x87-val r1))
                       (x87-set-top cpu (x87-phys cpu 7))
                       (x87-put cpu 0 (x87-val r2)))
                     (x87-status cpu f 1)
                     (x87-set-c2 cpu 0))))))
      nil)

    (defun x87-trans-pop (cpu op)
      "FPATAN (OP 0), FYL2X (1), FYL2XP1 (2): ST(1) := the function of ST(1) and ST(0), then
       PopRegisterStack"
      (declare (type %state cpu) (type u8 op))
      (if (or (x87-empty-p cpu 0) (x87-empty-p cpu 1))
          (x87-underflow cpu 1 1)
          (let ((y (x87-get cpu 1)) (x (x87-get cpu 0)) (fcw (%state-fcw cpu)))
            (x87-result cpu 1 (case op (0 (x87-atan fcw y x)) (1 (x87-log2 fcw y x)) (t (x87-log2p1 fcw y x))) 1))))
      )
    "the register stack and its helpers, as DEFINE-X87-STACK defines them"))

(defmacro define-x87-stack (key &key (mxcsr-mask #xFFFF))
  "the x87's register stack and its helpers in the package of x86 mode KEY (:i386, :x86); MXCSR-MASK the
   MXCSR bits the model has, which FXSAVE's image gives"
  `(progn ,@(x87-instance key *x87-stack* (list (cons '%mxcsr-mask mxcsr-mask)))))
