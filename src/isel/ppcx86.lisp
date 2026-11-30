;;;; ppcx86.lisp - PowerPC -> x86-64: covering what a PPC instruction writes with x86-64 forms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the PowerPC ISA (src/isa/ppc) as a guest and
;;;; x86-64 (src/isa/x86) as a host, over the generic matcher (match.lisp,
;;;; tile.lisp, symexec.lisp), on scalar 64-bit values:
;;;;
;;;;  - a PPU instruction is run symbolically (symexec.lisp) with rc = oe = 0
;;;;    and nonzero, distinct register fields; it must write exactly one GPR,
;;;;    whose new value is the expression to cover;
;;;;  - an x86-64 tile is a form with one 64-bit GPR result and 64-bit GPR or
;;;;    immediate inputs, its result expression found by running its body
;;;;    symbolically (flags the guest does not read fall away); only forms the
;;;;    build CPU runs (src/isa/x86/hostcpu.lisp) and the selected cost model
;;;;    prices (docs/cost.md) are used;
;;;;  - a GPR input binds any subtree, covered in turn; an immediate binds only
;;;;    a constant whose range fits it (CONST-RANGE: fields, sext, ash, +,
;;;;    wrap); PPU registers and constants are free leaves;
;;;;  - two-address forms (ADD dest, src) read their destination: the emitter
;;;;    copies the first input into the result register when they differ.
;;;;
;;;; Each covering is checked against the PPU instruction on random inputs.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; for the recompiler (src/rec/ppcx86.lisp)
  (export '(ppu-x86-tilings ppu-writes ppu-guards print-ppu-x86))

  ;; the host's memory read is an N-bit value (UWIDTH)
  (pushnew 'x86-mem *sized-forms*)

  (defparameter *x86-flag-names* '("CF" "OF" "SF" "ZF" "PF" "AF" "MVAL"))

  (defun x86-flag-p (x)
    (and (symbolp x) (member (symbol-name x) *x86-flag-names* :test #'string=)))

  (defun x86-operand-kind (o)
    "o = (name role class width access . options): :i64 for a register (an
     8-, 16- or 32-bit one reads the low bits of its 64-bit register),
     (:imm width :sext/:zext) for an immediate, nil for anything else"
    (destructuring-bind (name role class width access &rest opts) o
      (declare (ignore name access))
      (cond ((and (eq class 'isa.x86::gpr) (member width '(8 16 32 64)) (member role '(:reg :rm :vvvv))) :i64)
            ((and (eq class 'isa.x86::imm) (<= width 32))
             (list :imm width (if (member :sext opts) :sext :zext)))
            (t nil))))

  (defun x86-mem-operand-p (o)
    "can operand O be memory: an r/m that may be (:mem w), or memory only"
    (and (eq (second o) :rm)
         (or (eq (third o) 'isa.x86::mem) (getf (nthcdr 5 o) :mem))))

  (defun x86-mem-width (o) (or (getf (nthcdr 5 o) :mem) (fourth o)))

  ;; ---- guest memory as the host sees it ----------------------------------------
  ;; The unix resolute maps the guest's 4 GiB effective address space flat,
  ;; at membase (docs/rec.md): guest address a is host address membase +
  ;; (wrap 32 a), and the host is little-endian. (x86-mem w a) is the w-bit
  ;; little-endian value there, (x86-store w a v) writes one. An x86 form's
  ;; memory operand is [membase + a], the address a in a register.

  (defun x86-mem (w a)
    "the W-bit little-endian value at guest address A (verification)"
    (let ((v 0))
      (dotimes (i (floor w 8) v)
        (setq v (logior v (ash (mem-read 8 (+ a i)) (* 8 i)))))))

  (defun x86-store (w a v)
    "write V's low W bits little-endian at guest address A (verification)"
    (dotimes (i (floor w 8) nil)
      (mem-write 8 (+ a i) (ldb (byte 8 (* 8 i)) v))))

  (defun strip-operand-wraps (e ops)
    "drop (wrap w o) of an operand O where only its low w bits are used
     anyway (under a (wrap v ...), v <= w, through modular operations)"
    (labels ((walk (x m)
               (cond ((atom x) x)
                     ((and (eq (car x) 'wrap) (integerp (second x)) (symbolp (third x))
                           (member (third x) ops) m (<= m (second x)))
                      (third x))
                     ((and (eq (car x) 'wrap) (integerp (second x)))
                      (list 'wrap (second x) (walk (third x) (if m (min m (second x)) (second x)))))
                     ((member (car x) '(+ - * logand logior logxor lognot))
                      (cons (car x) (mapcar (lambda (y) (walk y m)) (cdr x))))
                     ((and (eq (car x) 'ash) (integerp (third x)) (>= (third x) 0))
                      (list 'ash (walk (second x) m) (third x)))
                     (t (cons (car x) (mapcar (lambda (y) (walk y nil)) (cdr x)))))))
      (walk e nil)))

  (defvar *x86-tiles* nil)

  (defun x86-weakly-ordered-p (f)
    "a non-temporal or direct store (MOVNTI, MOVDIRI, ...): the same value,
     but outside the ordering of ordinary stores, which the semantics do not
     model; never selected"
    (let ((n (symbol-name (isa.x86:x86f-name f))))
      (or (and (>= (length n) 5) (string= (subseq n 0 5) "MOVNT"))
          (and (>= (length n) 7) (string= (subseq n 0 7) "MOVDIRI")))))

  (defun x86-tile-variant (f mem)
    "the tile of form F, its operand MEM (or nil) being memory: a load (MEM
     read: its value is (x86-mem w addr)) or a store (MEM the destination:
     the tile's result is the effect (x86-store w addr value)); the address
     is the extra operand ADDR"
    (let* ((ops (isa.x86:x86f-operands f))
           (outs (remove-if-not (lambda (o) (member (fifth o) '(:w :rw))) ops))
           (dest (car outs))
           (store (and mem (eq mem dest)))
           (regs (remove mem ops)))
      (when (and (null (isa.x86:x86f-unread f)) (not (isa.x86:x86f-float f))
                 (isa.x86:x86f-body f) (= (length outs) 1) (not (x86-weakly-ordered-p f))
                 (if store
                     (eq (fifth dest) :w)
                     (and (eq (x86-operand-kind dest) :i64) (member (fourth dest) '(32 64))))
                 (every #'x86-operand-kind regs)
                 (or mem (notany (lambda (o) (eq (third o) 'isa.x86::mem)) ops))
                 (isa.x86:x86-form-host-p f)
                 (isa.x86::x86-form-cost-units (isa.x86:x86f-name f)))
        (multiple-value-bind (w env)
            (symexec (isa.x86:x86f-body f)
                     (mapcar (lambda (o)
                               (cons (first o)
                                     (if (and (eq o mem) (not store)) `(x86-mem ,(x86-mem-width o) addr) (first o))))
                             ops))
          (declare (ignore w))
          (let ((e (second (assoc (first dest) env))))
            ;; a narrower operand reads the low bits of its register; a
            ;; 32-bit result is zero-extended into the 64-bit register
            (when (and e (not (eq e :unknown)))
              (setq e (sublis (loop for o in regs
                                    when (and (eq (third o) 'isa.x86::gpr) (member (fourth o) '(8 16 32))
                                              (not (eq o dest)))
                                      collect (cons (first o) `(wrap ,(fourth o) ,(first o))))
                              e))
              (when (and (not store) (eql (fourth dest) 32))
                (setq e (sublis (list (cons (first dest) `(wrap 32 ,(first dest)))) e))
                (setq e `(wrap 32 ,e)))
              ;; a register holds its value modulo 2^64; a register operand is
              ;; a value in [0, 2^64)
              (let ((*uwidth-leaf* (lambda (x)
                                     (let ((o (and (symbolp x) (find x ops :key #'first))))
                                       (and o (eq (third o) 'isa.x86::gpr) 64)))))
                (setq e (if store
                            (let ((width (x86-mem-width mem)))
                              `(x86-store ,width addr ,(simp `(wrap ,width ,e))))
                            (simp `(wrap 64 ,e))))
                (setq e (simp (strip-operand-wraps e (mapcar #'first ops))))))
            (when (and e (not (eq e :unknown)) (not (mentions-p e '(:unknown)))
                       (not (free-flags-p e))
                       ;; a store's old memory value must not matter
                       (not (and store (mentions-p e (list (first mem))))))
              (let ((params (remove-if-not (lambda (o) (mentions-p e (list (first o)))) regs)))
                (list :op (if mem (list :mem (isa.x86:x86f-name f)) (isa.x86:x86f-name f))
                      :rkind (if store :effect :i64)
                      :params (append (mapcar #'first params) (and mem '(addr)))
                      :okinds (append (mapcar #'x86-operand-kind params) (and mem '(:i64)))
                      :mem (and mem (first mem))
                      :body e))))))))

  (defun x86-tile (f)
    "the tiles of form F: with registers, and with its memory operand"
    (let ((m (find-if #'x86-mem-operand-p (isa.x86:x86f-operands f))))
      (remove nil (list (x86-tile-variant f nil) (and m (x86-tile-variant f m))))))

  (defun free-flags-p (e)
    (cond ((x86-flag-p e) t)
          ((consp e) (some #'free-flags-p e))
          (t nil)))

  (defun x86-tiles ()
    (or *x86-tiles*
        (setq *x86-tiles* (mapcan #'x86-tile (isa.x86:x86-form-list)))))

  ;; ---- constants and their ranges ------------------------------------------

  (defvar *field-widths* nil
    "alist: PPU field -> width, for CONST-RANGE; PC (the instruction's
     address, known when it is translated) too")

  (defun const-range (x)
    "-> lo, hi of the constant expression X, or nil when unknown"
    (cond ((integerp x) (values x x))
          ((symbolp x)
           (let ((w (cdr (assoc x *field-widths*))))
             (cond (w (values 0 (1- (ash 1 w))))
                   ((and (not (keywordp x)) (constantp x) (integerp (symbol-value x)))
                    (values (symbol-value x) (symbol-value x)))
                   (t nil))))
          ((not (consp x)) nil)
          ((and (eq (car x) 'sext) (integerp (second x)))
           (values (- (ash 1 (1- (second x)))) (1- (ash 1 (1- (second x))))))
          ((and (eq (car x) 'wrap) (integerp (second x)))
           (multiple-value-bind (lo hi) (const-range (third x))
             (if (and lo (>= lo 0) (< hi (ash 1 (second x))))
                 (values lo hi)
                 (values 0 (1- (ash 1 (second x)))))))
          ((and (member (car x) '(bit-field)) (integerp (fourth x)))
           (values 0 (1- (ash 1 (fourth x)))))
          ((and (eq (car x) 'ash) (integerp (third x)) (>= (third x) 0))
           (multiple-value-bind (lo hi) (const-range (second x))
             (and lo (values (ash lo (third x)) (ash hi (third x))))))
          ((eq (car x) '+)
           (let ((lo 0) (hi 0))
             (dolist (a (cdr x) (values lo hi))
               (multiple-value-bind (l h) (const-range a)
                 (unless l (return nil))
                 (incf lo l) (incf hi h)))))
          ((and (eq (car x) '-) (= (length x) 2))
           (multiple-value-bind (l h) (const-range (second x)) (and l (values (- h) (- l)))))
          ((eq (car x) '-)
           (multiple-value-bind (lo hi) (const-range (second x))
             (and lo
                  (dolist (a (cddr x) (values lo hi))
                    (multiple-value-bind (l h) (const-range a)
                      (unless l (return nil))
                      (decf lo h) (decf hi l))))))
          ((and (eq (car x) '*) (= (length x) 3))
           (multiple-value-bind (l1 h1) (const-range (second x))
             (multiple-value-bind (l2 h2) (const-range (third x))
               (and l1 l2
                    (let ((c (list (* l1 l2) (* l1 h2) (* h1 l2) (* h1 h2))))
                      (values (reduce #'min c) (reduce #'max c)))))))
          ((eq (car x) 'logand)
           ;; below any operand known to be nonnegative
           (let ((his (loop for a in (cdr x)
                            for (l h) = (multiple-value-list (const-range a))
                            when (and l (>= l 0)) collect h)))
             (and his (values 0 (reduce #'min his)))))
          ((and (eq (car x) 'if) (= (length x) 4))
           (multiple-value-bind (l1 h1) (const-range (third x))
             (multiple-value-bind (l2 h2) (const-range (fourth x))
               (and l1 l2 (values (min l1 l2) (max h1 h2))))))
          (t nil)))

  (defun regs-in-p (x)
    (cond ((and (consp x) (eq (car x) :reg)) t)
          ((consp x) (some #'regs-in-p x))
          (t nil)))

  (defparameter *never-static* '(mem-read x86-mem x86-store mem-write)
    "forms whose value is not known when an instruction is translated")

  (defun static-p (x)
    "is X known when the instruction is translated: built of its fields
     (*FIELD-WIDTHS*, with PC), constants and pure functions of them?"
    (cond ((integerp x) t)
          ((member x '(t nil)) t)
          ((symbolp x) (or (and (assoc x *field-widths*) t)
                           (and (not (keywordp x)) (constantp x) (integerp (symbol-value x)))))
          ((atom x) nil)
          ((eq (car x) 'quote) t)
          ((or (not (symbolp (car x))) (keywordp (car x))) nil)
          ((member (car x) *never-static*) nil)
          ((member (car x) *pure-fns*) nil)
          ((and (eq (car x) 'byte) (= (length x) 3)) (and (static-p (second x)) (static-p (third x))))
          (t (and (fboundp (car x)) (every #'static-p (cdr x))))))

  (defun x86-leaf-p (expr kind leaves)
    (declare (ignore leaves))
    (cond ((eq kind :i64)
           (or (and (consp expr) (member (car expr) '(:reg :slot)))
               (static-p expr)))
          ((consp kind)
           (and (static-p expr)
                (multiple-value-bind (lo hi) (const-range expr)
                  (and lo
                       (if (eq (third kind) :sext)
                           (and (>= lo (- (ash 1 (1- (second kind))))) (< hi (ash 1 (1- (second kind)))))
                           (and (>= lo 0) (< hi (ash 1 (second kind)))))))))
          (t nil)))

    (defun modular-only-p (var form)
    "is every use of VAR in FORM under (wrap w ...) (w <= 64) through + - *,
     the logic operations and left shifts only?"
    (labels ((walk (x modular)
               (cond ((eq x var) modular)
                     ((atom x) t)
                     ((and (eq (car x) 'wrap) (integerp (second x)) (<= (second x) 64))
                      (walk (third x) t))
                     ((member (car x) '(+ - * logand logior logxor lognot))
                      (every (lambda (y) (walk y modular)) (cdr x)))
                     ((and (eq (car x) 'ash) (integerp (third x)) (>= (third x) 0))
                      (walk (second x) modular))
                     (t (every (lambda (y) (walk y nil)) (cdr x))))))
      (walk form nil)))

  (defun modular-width (var form)
    "w when every use of VAR in FORM is under a (wrap v ...), v <= w, through
     + - *, the logic operations and left shifts only (the largest such v);
     else nil"
    (let ((most 0))
      (labels ((walk (x m)
                 (cond ((eq x var) (if m (progn (setq most (max most m)) t) nil))
                       ((atom x) t)
                       ((and (eq (car x) 'wrap) (integerp (second x)))
                        (walk (third x) (if m (min m (second x)) (second x))))
                       ((member (car x) '(+ - * logand logior logxor lognot))
                        (every (lambda (y) (walk y m)) (cdr x)))
                       ((and (eq (car x) 'ash) (integerp (third x)) (>= (third x) 0))
                        (walk (second x) m))
                       (t (every (lambda (y) (walk y nil)) (cdr x))))))
        (and (walk form nil) (> most 0) most))))

  (defun x86-bind-target (tile var kind sub)
    "a 64-bit register operand holds (wrap 64 SUB): sound when SUB is a 64-bit
     value or the tile only uses the operand modulo 2^64"
    (cond ((consp kind)
           ;; an immediate the tile only uses modulo 2^w (w its width): any
           ;; value, as its low w bits
           (let ((m (modular-width var (getf tile :body))))
             (if (and m (<= m (second kind)) (not (x86-leaf-p sub kind nil)))
                 (simp (if (eq (third kind) :sext) `(sext ,m (wrap ,m ,sub)) `(wrap ,m ,sub)))
                 sub)))
          ((not (eq kind :i64)) sub)
          ;; a memory operand's address: a register holding a 32-bit value
          ((eq var 'addr) (let ((w (uwidth sub))) (if (and w (<= w 32)) sub :reject)))
          ((let ((w (uwidth sub))) (and w (<= w 64))) sub)
          ((modular-only-p var (getf tile :body)) (simp `(wrap 64 ,sub)))
          (t :reject)))

  (defun ppu-uwidth-leaf (x)
    (cond ((and (consp x) (eq (car x) :reg)) 64)
          ((and (consp x) (eq (car x) :slot)) (cdr (assoc (second x) *ppu-slots*)))
          ((symbolp x) (cdr (assoc x *field-widths*)))
          (t nil)))

  (defun x86-alternatives (expr kind)
    "a value known to fit 64 bits is also (wrap 64 value): the spelling of a
     tile whose immediate is sign extended"
    (when (and (eq kind :i64) (consp expr) (not (eq (car expr) 'wrap)) (not (eq (car expr) :reg)))
      (let ((w (uwidth expr)))
        (when (and w (<= w 64))
          (list `(wrap 64 ,expr))))))

  (defun x86-leaf-cost (expr kind)
    "a constant as a 64-bit register operand is loaded first (MOV r64, imm64),
     a state slot from the state (MOV r64, m64); guest registers and
     immediates are free"
    (cond ((not (eq kind :i64)) 0)
          ((and (consp expr) (eq (car expr) :reg)) 0)
          ((and (consp expr) (eq (car expr) :slot)) (x86-cost 'isa.x86::mov.r64.r/m64 kind))
          (t (x86-cost 'isa.x86::mov.r64.imm64 kind))))

  (defun x86-cost (op kind)
    "OP's price in the build's cost model; a form whose r/m is memory costs a
     load (MOV r64, m64) more, unless it only has a memory form (MOVBE)"
    (declare (ignore kind))
    (if (consp op)
        (let* ((f (isa.x86:find-x86-form (second op)))
               (m (find-if #'x86-mem-operand-p (isa.x86:x86f-operands f))))
          (+ (x86-cost (second op) nil)
             (if (eq (third m) 'isa.x86::mem) 0 (x86-cost 'isa.x86::mov.r64.r/m64 nil))))
        (or (isa.x86::x86-form-cost-units op) 1000000)))

  ;; ---- PPU instructions -----------------------------------------------------------

  (defparameter *ppu-assume*
    '(("RC" . 0) ("OE" . 0) ("LK" . 0) ("AA" . 0)
      ("RT" . 1) ("RA" . 2) ("RB" . 3) ("RS" . 4) ("RC2" . 5)))

  (defparameter *ppu-slots*
    '((cr . 32) (xer . 64) (lr . 64) (ctr . 64) (npc . 64) (vrsave . 32))
    "the PPU state slots plans read ((:slot name) leaves) and write ((:slot
     name width) targets), with their widths (src/isa/ppc/state.lisp)")

  (defparameter *ppu-scratch-slots* '(fpx)
    "slots that hold nothing between instructions (sfp.lisp's flags of the
     last operation): their writes are dropped")

  (defparameter *ppu-readers*
    '("PPU-GPR" "PPU-FPR" "PPU-VR" "PPU-CR" "PPU-LR" "PPU-CTR" "PPU-XER" "PPU-FPSCR" "PPU-VSCR"
      "PPU-PC" "PPU-NPC" "PPU-VRSAVE" "PPU-FPX" "PPU-EXC" "PPU-RESERVE-ADDR" "PPU-RESERVE-VALID"
      "PPU-RESERVE-DATA")
    "the PPU state struct's readers: calls to them are values (symexec)")

  (defun ppu-readers ()
    (mapcar (lambda (n) (find-symbol n :isa.ppc)) *ppu-readers*))

  (defun ppu-sym (name) (find-symbol name :isa.ppc))

  (defun ppu-slot-of (form)
    "the slot name (a symbol of *PPU-SLOTS* or *PPU-SCRATCH-SLOTS*, or PC) that
     FORM, (ppu-<slot> cpu), reads; else nil"
    (when (and (consp form) (symbolp (car form)) (= (length form) 2)
               (eq (second form) (ppu-sym "CPU")))
      (let ((n (symbol-name (car form))))
        (when (and (> (length n) 4) (string= (subseq n 0 4) "PPU-"))
          (let ((slot (subseq n 4)))
            (or (find slot (append (mapcar #'car *ppu-slots*) *ppu-scratch-slots* '(pc))
                      :key #'symbol-name :test #'string=)))))))

  (defun ppu-state-view (x)
    "X with the guest state it reads as plan leaves: (ppu-cr cpu) as (:slot
     cr); (ppu-pc cpu) as PC, the instruction's address, known when it is
     translated"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((ppu-slot-of x)
           (let ((s (ppu-slot-of x))) (if (eq s 'pc) 'pc (list :slot s))))
          (t (cons (car x) (mapcar #'ppu-state-view (cdr x))))))

  (defun ppu-assumptions (insn)
    (loop for f in (insn-fields insn)
          for a = (assoc (symbol-name (first f)) *ppu-assume* :test #'string=)
          when a collect (cons (first f) (cdr a))))

  (defun guest-memory-model (x)
    "X with the guest's accesses written in the host's terms (the memory
     model above): a big-endian guest read of n bits at a is the byte swap of
     the host's little-endian read at the same offset from membase, (bswap n
     (x86-mem n (wrap 32 a))); a write likewise"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((and (eq (car x) 'mem-read) (integerp (second x)))
           (let ((n (second x)) (a `(wrap 32 ,(guest-memory-model (third x)))))
             (if (= n 8) `(x86-mem 8 ,a) `(bswap ,n (x86-mem ,n ,a)))))
          ((and (eq (car x) 'mem-write) (integerp (second x)))
           (let ((n (second x)) (a `(wrap 32 ,(guest-memory-model (third x))))
                 (v (guest-memory-model (fourth x))))
             `(x86-store ,n ,a ,(if (= n 8) `(wrap 8 ,v) `(bswap ,n ,v)))))
          (t (cons (car x) (mapcar #'guest-memory-model (cdr x))))))

  (defun ppu-writes (insn &optional (assume (ppu-assumptions insn)))
    "what INSN writes (symexec) under the field values ASSUME"
    (let ((*assume* assume) (*pure-fns* (ppu-readers)))
      (symexec (mapcar #'canon (insn-body insn)))))

  (defun ppu-default-npc ()
    `(wrap 64 (+ (,(ppu-sym "PPU-PC") ,(ppu-sym "CPU")) 4)))

  (defun ppu-effects (insn assume)
    "-> what INSN does under the field values ASSUME, as ((target . expr) ...),
     in the order the instruction writes them (the last write of a place;
     two writes of one register, an invalid form such as lwaux rt = ra, end
     as the instruction leaves them), or :fail. The step sets the next pc to
     pc + 4 first (exec.lisp), so a
     branch's npc is chosen between its target and that. TARGET: (:gpr
     field), (:slot name width), (:store); a store's expression is its
     x86-store effect. Scratch slots are dropped; anything else (an
     exception, a host call, a place no target names) fails"
    (let* ((*assume* assume) (*pure-fns* (ppu-readers))
           (*static-test-p* #'static-p) (*static-guards* nil)
           (w (symexec (cons `(setf (,(ppu-sym "PPU-NPC") ,(ppu-sym "CPU")) ,(ppu-default-npc))
                             (mapcar #'canon (insn-body insn)))))
           (seen nil) (out nil) (guards (reverse *static-guards*)))
      (dolist (p w (values out (nreverse guards)))
        (let ((place (car p)) (v (cdr p)))
          (unless (member place seen :test #'equal)
            (push place seen)
            (let ((target
                    (cond ((eq place :unsupported) :fail)
                          ((eq (car place) :reg) (list :gpr (second place)))
                          ((equal place '(:effect mem-write)) '(:store))
                          ((eq (car place) :effect) :fail)
                          ((eq (car place) :place)
                           (let ((s (ppu-slot-of (second place))))
                             (cond ((member s *ppu-scratch-slots*) :drop)
                                   ((and (eq s 'npc) (equal v (ppu-default-npc))) :drop)
                                   ((assoc s *ppu-slots*) (list :slot s (cdr (assoc s *ppu-slots*))))
                                   (t :fail))))
                          (t :fail))))
              (cond ((eq target :drop))
                    ((or (eq v :unknown) (mentions-p v '(:unknown))) (return (values :fail nil)))
                    ((and (eq target :fail) (eq (car place) :place)
                          (static-unchanged (second place) v))
                     ;; a place written only under static conditions (an
                     ;; exception for an unknown SPR): not native then
                     (let ((g (static-unchanged (second place) v)))
                       (unless (eq g t) (push g guards))))
                    ((eq target :fail) (return (values :fail nil)))
                    (t (push (cons target (guest-memory-model (ppu-state-view v))) out)))))))))

  (defun static-unchanged (old v)
    "a static test under which V, a place's new value, is its OLD value (t:
     always), or nil when there is none"
    (cond ((equal v old) t)
          ((and (consp v) (eq (car v) 'if) (= (length v) 4) (static-p (second v)))
           (let ((a (static-unchanged old (third v))) (b (static-unchanged old (fourth v))))
             (cond ((and (eq a t) (eq b t)) t)
                   ((and (null a) (null b)) nil)
                   ((null a) (if (eq b t) `(not ,(second v)) `(and (not ,(second v)) ,b)))
                   ((null b) (if (eq a t) (second v) `(and ,(second v) ,a)))
                   (t `(if ,(second v) ,a ,b)))))
          (t nil)))

  (defparameter *ppu-flag-fields* '("RC" "OE" "LK" "AA"))

  (defun ppu-flag-field-p (f) (member (symbol-name f) *ppu-flag-fields* :test #'string=))

  (defun ppu-guards (insn &optional (base (ppu-assumptions insn)))
    "the tests on INSN's fields under which what it writes is what the
     assumptions BASE (by default rc = oe = 0, register fields nonzero and
     distinct) gave: each assumption is changed in turn (a flag to its other
     value, a nonzero register field to 0 and to each other register field,
     a zero one to nonzero), and one that changes the writes becomes a guard:
     (= rc 0), (/= ra 0), (/= ra rt), (= ra 0)"
    (let ((w0 (ppu-writes insn base)) (guards nil))
      (dolist (a base (nreverse guards))
        (let ((f (car a)) (v (cdr a)))
          (flet ((try (alt guard)
                   (unless (or (member guard guards :test #'equal)
                               (equal (ppu-writes insn (cons (cons f alt) (remove a base))) w0))
                     (push guard guards))))
            (cond ((ppu-flag-field-p f) (try (- 1 v) `(= ,f ,v)))
                  ((= v 0) (try 7 `(= ,f 0)))
                  (t
                   (try 0 `(/= ,f 0))
                   (dolist (b base)
                     (unless (or (eq b a) (ppu-flag-field-p (car b)) (= (cdr b) 0))
                       (try (cdr b) (if (string< (symbol-name f) (symbol-name (car b)))
                                        `(/= ,f ,(car b))
                                        `(/= ,(car b) ,f))))))))))))

  (defun ppu-variant-assumptions (insn)
    "the assumptions plans are made under: the base ones, and each with one
     field changed (a flag field set, a register field 0: (RA|0) is 0)"
    (let ((base (ppu-assumptions insn)))
      (cons base
            (loop for a in base
                  collect (cons (cons (car a) (if (ppu-flag-field-p (car a)) 1 0)) (remove a base))))))

  (defun ppu-field-widths (insn)
    (cons (cons 'pc 64) (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))))

  (defun ppu-x86-tilings ()
    "for each PPU instruction, (name variant ...); a variant is (cost guards
     writes assume): WRITES ((target . plan) ...) does what the instruction
     does under the field values ASSUME, and GUARDS (PPU-GUARDS, with the
     static choices' conditions) are the field tests under which it holds.
     The first variant whose guards hold is used; an instruction with none
     is not native. TARGET as PPU-EFFECTS: (:gpr field), (:slot name width),
     (:store)"
    (let ((*tile-source* #'x86-tiles) (*leaf-p* #'x86-leaf-p) (*tile-cost* #'x86-cost) (*leaf-cost* #'x86-leaf-cost)
          (*alternatives* #'x86-alternatives) (*static-p* #'static-p)
          (*bind-target* #'x86-bind-target) (*uwidth-leaf* #'ppu-uwidth-leaf)
          (*pure-fns* (ppu-readers))
          (out nil))
      (dolist (insn (isa-insn-list 'isa.ppc::ppu))
        (let ((*field-widths* (ppu-field-widths insn)) (variants nil) (seen nil)
              (memo (make-hash-table :test 'equal)))
          (dolist (assume (ppu-variant-assumptions insn))
            (multiple-value-bind (effects static-guards) (ppu-effects insn assume)
              (unless (or (eq effects :fail) (member effects seen :test #'equal))
                (push effects seen)
                (let ((writes nil) (cost 0) (ok t))
                  (dolist (e effects)
                    (when ok
                      (let ((x (simp (if (eq (car (car e)) :store) (cdr e) `(wrap 64 ,(cdr e))))))
                        (multiple-value-bind (c plan) (cover x (if (eq (car (car e)) :store) :effect :i64) nil memo)
                          (if c
                              (progn (incf cost c) (push (cons (car e) plan) writes))
                              (setq ok nil))))))
                  (when ok
                    (setq writes (nreverse writes))
                    (push (list cost
                                (append (ppu-guards insn assume) static-guards
                                        (mapcan (lambda (w) (plan-static-guards (cdr w))) writes))
                                writes assume)
                          variants))))))
          (push (cons (insn-name insn) (nreverse variants)) out)))
      (nreverse out)))

  ;; ---- verification ------------------------------------------------------------

  (defvar *x86-op-fns* nil)
  (defun x86-op-fn (op)
    (or (cdr (assoc op *x86-op-fns* :test #'equal))
        (let* ((tile (find op (x86-tiles) :key (lambda (x) (getf x :op)) :test #'equal))
               (f (eval `(function (lambda ,(getf tile :params) ,(getf tile :body))))))
          (push (cons op f) *x86-op-fns*)
          f)))

  (defun eval-static (x fields)
    (eval `(let ,(mapcar (lambda (f) (list (car f) (cdr f))) fields) ,x)))

  (defun eval-x86-plan (plan regs fields &optional slots)
    "PLAN's value for guest registers REGS (number -> value), FIELDS (field
     -> value, with PC) and state SLOTS (name -> value); :none when a static
     choice takes a branch with no cover"
    (cond ((null plan) :none)
          ((eq (car plan) :leaf)
           (let ((x (second plan)))
             (cond ((and (consp x) (eq (car x) :reg)) (cdr (assoc (cdr (assoc (second x) fields)) regs)))
                   ((and (consp x) (eq (car x) :slot)) (cdr (assoc (second x) slots)))
                   (t (eval-static x fields)))))
          ((eq (car plan) :static)
           (eval-x86-plan (if (eval-static (second plan) fields) (third plan) (fourth plan)) regs fields slots))
          (t
           (let ((args (mapcar (lambda (p) (eval-x86-plan p regs fields slots)) (cddddr plan))))
             (if (member :none args) :none (apply (x86-op-fn (second plan)) args))))))

  (defun eval-guest (x regs fields)
    "the value of guest expression X for register values REGS and FIELDS"
    (eval `(let ,(mapcar (lambda (f) (list (car f) (cdr f))) fields)
             ,(sublis (loop for f in fields
                            for r = (cdr (assoc (cdr f) regs))
                            when r collect (cons (list :reg (car f)) r))
                      x :test #'equal))))

  (defun guest-accesses (x)
    "the (mem-read n a) and (mem-write n a v) forms in X"
    (cond ((atom x) nil)
          ((and (member (car x) '(mem-read mem-write)) (consp (cdr x)) (consp (cddr x))) (list x))
          (t (append (guest-accesses (car x)) (guest-accesses (cdr x))))))

  (defun ppu-slot-value (cpu name)
    (funcall (ppu-sym (concatenate 'string "PPU-" (symbol-name name))) cpu))

  (defun verify-ppu (name variant samples)
    "-> how many of SAMPLES random runs of PPU instruction NAME, under
     VARIANT's field values (the other fields random), its plans do alike:
     the same GPRs and state slots, the same bytes stored (a load reads
     random bytes); and how many samples the plans applied to (a static
     choice may leave the instruction to the interpreter)"
    (destructuring-bind (cost guards writes assume) variant
      (declare (ignore cost))
      (let* ((insn (find-insn 'isa.ppc::ppu name)) (ok 0) (applied 0)
             (accesses (guest-accesses (let ((*assume* assume) (*pure-fns* (ppu-readers)))
                                         (symexec (mapcar #'canon (insn-body insn)))))))
        (dotimes (s samples (values ok applied))
          (let* ((fields (flet ((draw ()
                                  (mapcar (lambda (f)
                                            (let ((a (assoc (first f) assume)))
                                              (cons (first f) (if a (cdr a) (rnd (third f))))))
                                          (insn-fields insn))))
                           ;; fields under which the guards hold (a few tries)
                           (let ((fs (draw)))
                             (dotimes (i 256 fs)
                               (when (eval-static `(and ,@guards) fs) (return fs))
                               (setq fs (draw))))))
                 (pc (+ #x10000 (* 4 (rnd 16))))
                 (fields (cons (cons 'pc pc) fields))
                 (regs (loop for r from 1 to 5 collect (cons r (rnd 64))))
                 (regs (if (oddp s)
                           (mapcar (lambda (r) (if (= (car r) 3) (cons 3 (cdr (assoc 2 regs))) r)) regs)
                           regs))
                 (regs (cons (cons 0 (rnd 64)) regs))
                 (slots (mapcar (lambda (sl) (cons (car sl) (if (eq (car sl) 'npc) (+ pc 4) (rnd (cdr sl)))))
                                *ppu-slots*))
                 (spans (mapcar (lambda (m) (cons (ldb (byte 32 0)
                                                       (eval-guest (ppu-state-view (third m)) regs (remove 'pc fields :key #'car)))
                                                  (floor (second m) 8)))
                                accesses))
                 (cpu (isa.ppc:make-ppu)))
            (flet ((fill-spans (random)
                     (dolist (sp spans)
                       (dotimes (i (cdr sp)) (mem-write 8 (+ (car sp) i) (if random (rnd 8) 0)))))
                   (span-bytes ()
                     (mapcar (lambda (sp) (loop for i below (cdr sp) collect (mem-read 8 (+ (car sp) i))))
                             spans)))
              (fill-spans t)
              (dolist (r regs) (setf (aref (isa.ppc:ppu-gpr cpu) (car r)) (cdr r)))
              (dolist (sl slots)
                (funcall (eval `(lambda (c v) (setf (,(ppu-sym (concatenate 'string "PPU-" (symbol-name (car sl)))) c) v)))
                         cpu (cdr sl)))
              (setf (isa.ppc:ppu-pc cpu) pc)
              ;; the plans first (a store's bytes are compared with the instruction's)
              (let* ((values (mapcar (lambda (w) (if (eq (car (car w)) :store)
                                                     :store
                                                     (eval-x86-plan (cdr w) regs fields slots)))
                                     writes)))
                (unless (or (member :none values) (not (eval-static `(and ,@guards) fields)))
                  (incf applied)
                  (funcall (insn-fn insn) cpu
                           (apply #'isa-encode 'isa.ppc::ppu name
                                  (loop for f in (cdr fields)
                                        append (list (intern (symbol-name (car f)) :keyword) (cdr f)))))
                  ;; the whole state: what the plans write, and the rest unchanged
                  (let ((want (span-bytes)) (good (= (isa.ppc:ppu-exc cpu) 0))
                        (gprs (mapcar (lambda (r) (cons (car r) (cdr r))) regs))
                        (sl (mapcar (lambda (x) (cons (car x) (cdr x))) slots)))
                    (loop for w in writes for v in values
                          do (let ((target (car w)))
                               (case (car target)
                                 (:gpr (setf (cdr (assoc (cdr (assoc (second target) fields)) gprs)) (ldb (byte 64 0) v)))
                                 (:slot (setf (cdr (assoc (second target) sl)) (ldb (byte (third target) 0) v)))
                                 (:store
                                  (fill-spans nil)
                                  (when (eq (eval-x86-plan (cdr w) regs fields slots) :none) (setq good nil))
                                  (unless (equal (span-bytes) want) (setq good nil))))))
                    (dolist (r gprs)
                      (unless (= (aref (isa.ppc:ppu-gpr cpu) (car r)) (cdr r)) (setq good nil)))
                    (dolist (x sl)
                      (unless (= (ppu-slot-value cpu (car x)) (cdr x)) (setq good nil)))
                    (when good (incf ok)))))))))))

  (defun print-ppu-x86 (&optional (samples 0))
    (let ((ts (ppu-x86-tilings)) (*print-pretty* nil))
      (format t "x86 tiles: ~D (cost model ~(~A~))~%" (length (x86-tiles)) *cost-cpu*)
      (dolist (x ts)
        (dolist (v (cdr x))
          (destructuring-bind (cost guards writes assume) v
            (declare (ignore assume))
            (format t "~(~A~) [~D]" (first x) cost)
            (dolist (w writes)
              (format t " ~S:~{ ~S~}" (car w)
                      (or (plan-ssa (cdr w)) (list (list :leaf (second (cdr w)))))))
            (when guards (format t " when~{ ~S~}" guards))
            (when (> samples 0)
              (multiple-value-bind (ok n) (verify-ppu (first x) v samples)
                (format t " verified ~D/~D" ok n)))
            (terpri))))
      (format t "ppu: ~D instructions, ~D with native code~%" (length ts) (count-if #'cdr ts))
      (format t "not native:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'cdr ts))))))
