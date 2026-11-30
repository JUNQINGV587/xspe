;;;; x86sel.lisp - PPU -> x86-64: covering what a PPU instruction writes with x86-64 forms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The same method as SPU -> SPIR-V (tile.lisp), on scalar 64-bit values:
;;;;
;;;;  - a PPU instruction is run symbolically (symexec.lisp) with rc = oe = 0
;;;;    and nonzero, distinct register fields; it must write exactly one GPR,
;;;;    whose new value is the expression to cover;
;;;;  - an x86-64 tile is a form with one 64-bit GPR result and 64-bit GPR or
;;;;    immediate inputs, its result expression found by running its body
;;;;    symbolically (flags the guest does not read fall away); only forms the
;;;;    selected CPU model runs and prices (docs/cost.md) are used;
;;;;  - a GPR input binds any subtree, covered in turn; an immediate binds only
;;;;    a constant whose range fits it (CONST-RANGE: fields, sext, ash, +,
;;;;    wrap); PPU registers and constants are free leaves;
;;;;  - two-address forms (ADD dest, src) read their destination: the emitter
;;;;    copies the first input into the result register when they differ.
;;;;
;;;; Each covering is checked against the PPU instruction on random inputs.

(in-package :lps3.isel)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defparameter *x86-flag-names* '("CF" "OF" "SF" "ZF" "PF" "AF" "MVAL"))

  (defun x86-flag-p (x)
    (and (symbolp x) (member (symbol-name x) *x86-flag-names* :test #'string=)))

  (defun x86-operand-kind (o)
    "o = (name role class width access . options)"
    (destructuring-bind (name role class width access &rest opts) o
      (declare (ignore name access))
      (cond ((and (eq class 'lps3.x86::gpr) (member width '(32 64)) (member role '(:reg :rm :vvvv))) :i64)
            ((and (eq class 'lps3.x86::imm) (<= width 32))
             (list :imm width (if (member :sext opts) :sext :zext)))
            (t nil))))

  (defvar *x86-tiles* nil)

  (defun x86-tile (f)
    (let* ((ops (lps3.x86:x86f-operands f))
           (outs (remove-if-not (lambda (o) (member (fifth o) '(:w :rw))) ops))
           (dest (car outs)))
      (when (and (null (lps3.x86:x86f-unread f)) (not (lps3.x86:x86f-float f))
                 (lps3.x86:x86f-body f) (= (length outs) 1)
                 (eq (x86-operand-kind dest) :i64)
                 (every #'x86-operand-kind ops)
                 (lps3.x86::x86-form-cost-units (lps3.x86:x86f-name f)))
        (multiple-value-bind (w env)
            (symexec (lps3.x86:x86f-body f) (mapcar (lambda (o) (cons (first o) (first o))) ops))
          (declare (ignore w))
          (let ((e (second (assoc (first dest) env))))
            ;; a 32-bit operand reads the low half of its register; a 32-bit
            ;; result is zero-extended into the 64-bit register
            (when (and e (not (eq e :unknown)))
              (setq e (sublis (loop for o in ops
                                    when (and (eq (third o) 'lps3.x86::gpr) (eql (fourth o) 32))
                                      collect (cons (first o) `(wrap 32 ,(first o))))
                              e))
              (when (eql (fourth dest) 32) (setq e `(wrap 32 ,e)))
              ;; a register holds its value modulo 2^64; a register operand is
              ;; a value in [0, 2^64)
              (let ((*uwidth-leaf* (lambda (x)
                                     (let ((o (and (symbolp x) (find x ops :key #'first))))
                                       (and o (eq (third o) 'lps3.x86::gpr) 64)))))
                (setq e (simp `(wrap 64 ,e)))))
            (when (and e (not (eq e :unknown)) (not (mentions-p e '(:unknown)))
                       (not (free-flags-p e)))
              (let ((params (remove-if-not (lambda (o) (mentions-p e (list (first o)))) ops)))
                (list :op (lps3.x86:x86f-name f) :rkind :i64
                      :params (mapcar #'first params)
                      :okinds (mapcar #'x86-operand-kind params)
                      :body e))))))))

  (defun free-flags-p (e)
    (cond ((x86-flag-p e) t)
          ((consp e) (some #'free-flags-p e))
          (t nil)))

  (defun x86-tiles ()
    (or *x86-tiles*
        (setq *x86-tiles* (remove nil (mapcar #'x86-tile (lps3.x86:x86-form-list))))))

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

  (defun x86-bind-target (tile var kind sub)
    "a 64-bit register operand holds (wrap 64 SUB): sound when SUB is a 64-bit
     value or the tile only uses the operand modulo 2^64"
    (cond ((not (eq kind :i64)) sub)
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
        (x86-cost 'lps3.x86::mov.r64.imm64 kind)
        0))

  (defun x86-cost (op kind)
    (declare (ignore kind))
    (or (lps3.x86::x86-form-cost-units op) 1000000))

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
     the instruction (rc = oe = 0) writes exactly one GPR and nothing else"
    (let* ((*assume* (ppu-assumptions insn))
           (w (symexec (mapcar #'canon (insn-body insn))))
           (regs (remove-if-not (lambda (p) (and (consp (car p)) (eq (caar p) :reg))) w)))
      (when (and (= (length w) 1) (= (length regs) 1) (not (eq (cdar regs) :unknown)))
        (values (second (caar regs)) (cdar regs)))))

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
    "for each PPU instruction with one GPR result: (name cost plan dest
     guards) (cost and plan nil when no covering exists; GUARDS, from
     PPU-GUARDS, the field tests under which the plan holds)"
    (let ((*tile-source* #'x86-tiles) (*leaf-p* #'x86-leaf-p) (*tile-cost* #'x86-cost) (*leaf-cost* #'x86-leaf-cost)
          (*alternatives* #'x86-alternatives)
          (*bind-target* #'x86-bind-target) (*uwidth-leaf* #'ppu-uwidth-leaf)
          (out nil))
      (dolist (insn (isa-insn-list 'lps3.ppu::ppu))
        (multiple-value-bind (dest e) (ppu-result insn)
          (when dest
            (setq e (let ((*field-widths* (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn)))
                          (*uwidth-leaf* #'ppu-uwidth-leaf))
                      (simp `(wrap 64 ,e))))
            (let ((*field-widths* (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))))
              (multiple-value-bind (cost plan) (cover e :i64 nil (make-hash-table :test 'equal))
                (push (list (insn-name insn) cost plan dest (and plan (ppu-guards insn))) out))))))
      (nreverse out)))

  ;; ---- verification ------------------------------------------------------------

  (defvar *x86-op-fns* nil)
  (defun x86-op-fn (op)
    (or (cdr (assoc op *x86-op-fns*))
        (let* ((tile (find op (x86-tiles) :key (lambda (x) (getf x :op))))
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

  (defun verify-ppu (name plan dest samples)
    "how many of SAMPLES random runs of PPU instruction NAME (rc = oe = 0) the
     x86 PLAN computes the same value of register field DEST for"
    (let ((insn (find-insn 'lps3.ppu::ppu name)) (ok 0))
      (dotimes (s samples ok)
        (let* ((fields (mapcar (lambda (f)
                                 (let ((a (assoc (symbol-name (first f)) *ppu-assume* :test #'string=)))
                                   (cons (first f) (if a (cdr a) (rnd (third f))))))
                               (insn-fields insn)))
               (regs (loop for r from 1 to 5 collect (cons r (rnd 64))))
               (regs (if (oddp s)
                         (mapcar (lambda (r) (if (= (car r) 3) (cons 3 (cdr (assoc 2 regs))) r)) regs)
                         regs))
               (cpu (lps3.ppu:make-ppu)))
          (dolist (r regs) (setf (aref (lps3.ppu:ppu-gpr cpu) (car r)) (cdr r)))
          (funcall (insn-fn insn) cpu
                   (apply #'isa-encode 'lps3.ppu::ppu name
                          (loop for f in fields
                                append (list (intern (symbol-name (car f)) :keyword) (cdr f)))))
          (when (= (aref (lps3.ppu:ppu-gpr cpu) (cdr (assoc dest fields)))
                   (eval-x86-plan plan regs fields))
            (incf ok))))))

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
