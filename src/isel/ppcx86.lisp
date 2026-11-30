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

  (defvar *field-widths* nil "alist: PPU field -> width, for CONST-RANGE")

  (defun const-range (x)
    "-> lo, hi of the constant expression X, or nil when unknown"
    (cond ((integerp x) (values x x))
          ((symbolp x)
           (let ((w (cdr (assoc x *field-widths*))))
             (if w (values 0 (1- (ash 1 w))) nil)))
          ((not (consp x)) nil)
          ((and (eq (car x) 'sext) (integerp (second x)))
           (values (- (ash 1 (1- (second x)))) (1- (ash 1 (1- (second x))))))
          ((and (eq (car x) 'wrap) (integerp (second x)))
           (multiple-value-bind (lo hi) (const-range (third x))
             (if (and lo (>= lo 0) (< hi (ash 1 (second x))))
                 (values lo hi)
                 (values 0 (1- (ash 1 (second x)))))))
          ((and (eq (car x) 'ash) (integerp (third x)) (>= (third x) 0))
           (multiple-value-bind (lo hi) (const-range (second x))
             (and lo (values (ash lo (third x)) (ash hi (third x))))))
          ((eq (car x) '+)
           (let ((lo 0) (hi 0))
             (dolist (a (cdr x) (values lo hi))
               (multiple-value-bind (l h) (const-range a)
                 (unless l (return nil))
                 (incf lo l) (incf hi h)))))
          (t nil)))

  (defun regs-in-p (x)
    (cond ((and (consp x) (eq (car x) :reg)) t)
          ((consp x) (some #'regs-in-p x))
          (t nil)))

  (defun x86-leaf-p (expr kind leaves)
    (declare (ignore leaves))
    (cond ((eq kind :i64)
           (or (and (consp expr) (eq (car expr) :reg))
               (and (not (regs-in-p expr)) (not (mentions-p expr '(if)))
                    (or (integerp expr) (const-range expr)))))
          ((consp kind)
           (and (not (regs-in-p expr))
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
    "a constant as a 64-bit register operand is loaded first (MOV r64, imm64);
     guest registers and immediates are free"
    (if (and (eq kind :i64) (not (and (consp expr) (eq (car expr) :reg))))
        (x86-cost 'isa.x86::mov.r64.imm64 kind)
        0))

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

  (defun ppu-assumptions (insn)
    (loop for f in (insn-fields insn)
          for a = (assoc (symbol-name (first f)) *ppu-assume* :test #'string=)
          when a collect (cons (first f) (cdr a))))

  (defun ppu-result (insn)
    "-> the register field written and the expression of its new value, when
     the instruction (rc = oe = 0) writes exactly one GPR and nothing else;
     or nil and the store, when it writes guest memory and nothing else"
    (let* ((*assume* (ppu-assumptions insn))
           (w (symexec (mapcar #'canon (insn-body insn))))
           (regs (remove-if-not (lambda (p) (and (consp (car p)) (eq (caar p) :reg))) w)))
      (cond ((and (= (length w) 1) (= (length regs) 1) (not (eq (cdar regs) :unknown)))
             (values (second (caar regs)) (cdar regs)))
            ((and (= (length w) 1) (equal (caar w) '(:effect mem-write)) (consp (cdar w)))
             (values nil (cdar w))))))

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
    (let ((*assume* assume))
      (symexec (mapcar #'canon (insn-body insn)))))

  (defparameter *ppu-flag-fields* '("RC" "OE" "LK" "AA"))

  (defun ppu-guards (insn)
    "the tests on INSN's fields under which what it writes is what the
     assumptions (rc = oe = 0, register fields nonzero and distinct) gave:
     each assumption is changed in turn (a flag to 1, a register field to 0
     and to each other register field), and one that changes the writes
     becomes a guard: (= rc 0), (/= ra 0), (/= ra rt)"
    (let* ((base (ppu-assumptions insn)) (w0 (ppu-writes insn base)) (guards nil))
      (dolist (a base (nreverse guards))
        (let ((f (car a)))
          (flet ((try (alt guard)
                   (unless (or (member guard guards :test #'equal)
                               (equal (ppu-writes insn (cons (cons f alt) (remove a base))) w0))
                     (push guard guards))))
            (if (member (symbol-name f) *ppu-flag-fields* :test #'string=)
                (try 1 `(= ,f 0))
                (progn
                  (try 0 `(/= ,f 0))
                  (dolist (b base)
                    (unless (or (eq b a) (member (symbol-name (car b)) *ppu-flag-fields* :test #'string=))
                      (try (cdr b) (if (string< (symbol-name f) (symbol-name (car b)))
                                       `(/= ,f ,(car b))
                                       `(/= ,(car b) ,f))))))))))))

  (defun ppu-x86-tilings ()
    "for each PPU instruction with one GPR result, or a store and nothing
     else: (name cost plan dest guards) (DEST nil for a store; cost and plan
     nil when no covering exists; GUARDS, from
     PPU-GUARDS, the field tests under which the plan holds)"
    (let ((*tile-source* #'x86-tiles) (*leaf-p* #'x86-leaf-p) (*tile-cost* #'x86-cost) (*leaf-cost* #'x86-leaf-cost)
          (*alternatives* #'x86-alternatives)
          (*bind-target* #'x86-bind-target) (*uwidth-leaf* #'ppu-uwidth-leaf)
          (out nil))
      (dolist (insn (isa-insn-list 'isa.ppc::ppu))
        (multiple-value-bind (dest e) (ppu-result insn)
          (when e
            (setq e (let ((*field-widths* (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn)))
                          (*uwidth-leaf* #'ppu-uwidth-leaf))
                      (simp (guest-memory-model (if dest `(wrap 64 ,e) e)))))
            (let ((*field-widths* (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))))
              (multiple-value-bind (cost plan) (cover e (if dest :i64 :effect) nil (make-hash-table :test 'equal))
                (push (list (insn-name insn) cost plan dest (and plan (ppu-guards insn))) out))))))
      (nreverse out)))

  ;; ---- verification ------------------------------------------------------------

  (defvar *x86-op-fns* nil)
  (defun x86-op-fn (op)
    (or (cdr (assoc op *x86-op-fns* :test #'equal))
        (let* ((tile (find op (x86-tiles) :key (lambda (x) (getf x :op)) :test #'equal))
               (f (eval `(function (lambda ,(getf tile :params) ,(getf tile :body))))))
          (push (cons op f) *x86-op-fns*)
          f)))

  (defun eval-x86-plan (plan regs fields)
    (if (eq (car plan) :leaf)
        (let ((x (second plan)))
          (if (and (consp x) (eq (car x) :reg))
              (cdr (assoc (cdr (assoc (second x) fields)) regs))
              (eval `(let ,(mapcar (lambda (f) (list (car f) (cdr f))) fields) ,x))))
        (apply (x86-op-fn (second plan))
               (mapcar (lambda (p) (eval-x86-plan p regs fields)) (cddddr plan)))))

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
          ((member (car x) '(mem-read mem-write)) (list x))
          (t (mapcan #'guest-accesses (cdr x)))))

  (defun verify-ppu (name plan dest samples)
    "how many of SAMPLES random runs of PPU instruction NAME (rc = oe = 0) the
     x86 PLAN computes the same value of register field DEST for, or (DEST
     nil) stores the same bytes; a load reads random bytes"
    (let* ((insn (find-insn 'isa.ppc::ppu name)) (ok 0)
           (accesses (guest-accesses (nth-value 1 (ppu-result insn)))))
      (dotimes (s samples ok)
        (let* ((fields (mapcar (lambda (f)
                                 (let ((a (assoc (symbol-name (first f)) *ppu-assume* :test #'string=)))
                                   (cons (first f) (if a (cdr a) (rnd (third f))))))
                               (insn-fields insn)))
               (regs (loop for r from 1 to 5 collect (cons r (rnd 64))))
               (regs (if (oddp s)
                         (mapcar (lambda (r) (if (= (car r) 3) (cons 3 (cdr (assoc 2 regs))) r)) regs)
                         regs))
               (spans (mapcar (lambda (m) (cons (ldb (byte 32 0) (eval-guest (third m) regs fields))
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
            (funcall (insn-fn insn) cpu
                     (apply #'isa-encode 'isa.ppc::ppu name
                            (loop for f in fields
                                  append (list (intern (symbol-name (car f)) :keyword) (cdr f)))))
            (if dest
                (when (= (aref (isa.ppc:ppu-gpr cpu) (cdr (assoc dest fields)))
                         (eval-x86-plan plan regs fields))
                  (incf ok))
                (let ((want (span-bytes)))
                  (fill-spans nil)
                  (eval-x86-plan plan regs fields)
                  (when (equal (span-bytes) want) (incf ok)))))))))

  (defun print-ppu-x86 (&optional (samples 0))
    (let ((ts (ppu-x86-tilings)) (*print-pretty* nil))
      (format t "x86 tiles: ~D (cost model ~(~A~))~%" (length (x86-tiles)) *cost-cpu*)
      (dolist (x ts)
        (when (second x)
          (format t "~(~A~) [~D]~{ ~S~}~@[ when~{ ~S~}~]~@[ verified ~A~]~%" (first x) (second x) (plan-ssa (third x))
                  (fifth x)
                  (and (> samples 0)
                       (format nil "~D/~D" (verify-ppu (first x) (third x) (fourth x) samples) samples)))))
      (format t "ppu: ~D instructions with one GPR result, ~D covered by x86-64 forms~%"
              (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts))))))
