;;;; host.lisp - an ISA written with definsn as a host: its instructions as tiles, one normal form by register width.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A host whose instructions are DEFINSNs (MIPS, RV64 ...) needs no table of
;;;; its own: an instruction that writes one register field, or memory and
;;;; nothing else (INSN-RESULT, from the guest front's writes), is a tile
;;;; whose operands are its register fields (:i64) and its other fields
;;;; (immediates, (:field w)), and whose body is that write's value in the
;;;; normal form below. Its trap conditions come with it (a tile that can trap
;;;; costs 2, the others 1, until the host has a cost model).
;;;;
;;;; A second register class: an ISA's file declared :role :fpr (DEFREGS; the
;;;; Alpha's F0-F31) is read and written as (:rf F n). Its registers are
;;;; operands too: a field read or written as (:rf F f) is a register field
;;;; (guest.lisp), a tile's operand or result of kind :fpr, a leaf (:rf F f)
;;;; of the guest. An ISA without such a file sees no change.
;;;;
;;;; The normal form: a register value is (wrap W x), W the width of the GPR
;;;; file's slot (guest-uwidth-leaf); wraps and sign extensions that cannot
;;;; change what is read are dropped (WIDTH-TIDY), as SIMP does, until neither
;;;; changes it. Guest values compared with these tiles are put in the same
;;;; form.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(fpr-file-name fpr-place-p tree-has reads-other-state-p width-normal width-tidy insn-result insn-tile insn-tiles
            insn-leaf-p insn-tile-cost insn-operand-value insn-host le-mem le-store narrow-masks))

  ;; ---- an x86 host's accesses to guest memory ------------------------------------
  ;; x86-64 (x86.lisp) and IA-32 (i386.lisp) read and write guest memory the
  ;; same way: little-endian, at membase + the 32-bit offset the core's host
  ;; map gives (src/core/mem.lisp, HOST-EA). (le-mem w a) is the w-bit
  ;; little-endian value at offset A, (le-store w a v) writes one; the
  ;; prover, the e-graph and the synthesis know them by these names. The
  ;; host's memory read is an N-bit value (UWIDTH).

  (pushnew 'le-mem *sized-forms*)

  (defun le-mem (w a)
    "the W-bit little-endian value at guest address A (verification)"
    (let ((v 0))
      (dotimes (i (floor w 8) v)
        (setq v (logior v (ash (mem-read 8 (+ a i)) (* 8 i)))))))

  (defun le-store (w a v)
    "write V's low W bits little-endian at guest address A (verification)"
    (dotimes (i (floor w 8) nil)
      (mem-write 8 (+ a i) (ldb (byte 8 (* 8 i)) v))))

  (defun tree-has (x tree)
    "does TREE contain X (EQUAL)?"
    (or (equal x tree) (and (consp tree) (some (lambda (y) (tree-has x y)) tree))))

  (defun fpr-file-name (isa)
    "the name of ISA's second register class, its DEFREGS file :role :fpr, or nil"
    (let ((f (and isa (find :fpr (core::find-regs isa) :key #'core::rf-role))))
      (and f (core::rf-name f))))

  (defun fpr-place-p (x isa)
    "is X a register of ISA's :fpr file numbered by a field, (:rf F f)?"
    (let ((name (fpr-file-name isa)))
      (and name (consp x) (eq (car x) :rf) (eq (second x) name) (consp (cddr x))
           (symbolp (third x)) (third x) (null (cdddr x)))))

  (defun reads-other-state-p (x &optional isa)
    "does X read a register other than a GPR ((:rf F ...), (:flag F ...)),
     which tiles do not carry as operands? With ISA, a register of its :fpr
     file numbered by a field is an operand, not other state"
    (and (consp x) (not (eq (car x) 'quote))
         (not (fpr-place-p x isa))
         (or (member (car x) '(:rf :flag)) (some (lambda (y) (reads-other-state-p y isa)) x))))

  (defun strip-low (x n)
    "X with the wraps and sign extensions of width >= N removed where only
     X's low N bits are read: through + - * and the logic operations and
     left shifts by a count that is never negative (a constant, or one whose
     range CONST-RANGE knows: MIPS's SWR shifts by 8 times a byte lane)"
    (cond ((atom x) x)
          ((and (member (car x) '(wrap sext)) (integerp (second x)) (>= (second x) n))
           (strip-low (third x) n))
          ((member (car x) '(+ - * logand logior logxor lognot))
           (cons (car x) (mapcar (lambda (y) (strip-low y n)) (cdr x))))
          ((and (eq (car x) 'ash) (let ((lo (const-range (third x)))) (and lo (>= lo 0))))
           (list 'ash (strip-low (second x) n) (third x)))
          (t x)))

  (defun width-tidy (x)
    "X with the wraps and sign extensions that cannot change their value
     dropped, bottom up (under *UWIDTH-LEAF*)"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          (t (let ((x (cons (car x) (mapcar #'width-tidy (cdr x)))))
               (cond ((and (member (car x) '(wrap sext)) (integerp (second x)))
                      (let* ((n (second x)) (y (strip-low (third x) n)) (w (uwidth y)))
                        (cond ((and (eq (car x) 'sext) w (< w n)) y)
                              ((and (eq (car x) 'wrap) w (<= w n)) y)
                              (t (list (car x) n y)))))
                     (t x))))))

  (defun narrow-masks (x)
    "X with every (logand (wrap w v) m), m = 2^k - 1, written (wrap (min w k)
     v): the same value (the vocabulary's identity), in the spelling a
     guest's field of k bits has ((wrap 5 rs), a MIPS shift count), so that
     a tile reading a count as x86's SHL r/m32, CL does ((logand (wrap 8
     cl) 31)) matches it"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          (t (let ((x (cons (car x) (mapcar #'narrow-masks (cdr x)))))
               (if (and (eq (car x) 'logand) (= (length x) 3) (integerp (third x)) (> (third x) 0)
                        (= (logand (third x) (1+ (third x))) 0)
                        (consp (second x)) (eq (car (second x)) 'wrap) (integerp (second (second x))))
                   (list 'wrap (min (second (second x)) (integer-length (third x))) (third (second x)))
                   x)))))

  (defun gpr-slot-width (insn)
    (funcall (guest-uwidth-leaf insn) '(:reg 0)))

  (defun result-key (w isa)
    "the key of the write W as a result reads it: (:rf F f) for a write of
     ISA's :fpr file ((:place (:rf F f))), else W's own key"
    (let ((k (car w)))
      (if (and (consp k) (eq (car k) :place) (fpr-place-p (second k) isa)) (second k) k)))

  (defun result-key-p (key e)
    "is KEY, with value E, a result a tile can be: a GPR, a register of the
     :fpr file (RESULT-KEY), or a store"
    (or (and (eq (car key) :reg) (symbolp (second key)))
        (eq (car key) :rf)
        (and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))))

  (defun width-normal (e insn)
    "E, a register value or a store (mem-write n a v) of INSN, in normal form:
     a GPR is its slot's width, a field of INSN as wide as it is"
    (let ((*uwidth-leaf* (guest-uwidth-leaf insn)))
      (flet ((norm (x) (let ((y (simp (width-tidy (simp x)))))
                         (loop for z = (simp (width-tidy y)) until (equal z y) do (setq y z))
                         y)))
        (if (and (consp e) (eq (car e) 'mem-write))
            (list (first e) (second e) (norm (third e)) (norm `(wrap ,(second e) ,(fourth e))))
            (norm `(wrap ,(gpr-slot-width insn) ,e))))))

  (defun insn-result (insn)
    "-> the key of INSN's one write ((:reg f), (:rf F f) of the :fpr file, or
     (:effect mem-write)), its value, and the trap conditions (GUEST-WRITES
     with the traps apart); nil when it writes anything else, or reads a
     register other than a GPR or the :fpr file's"
    (multiple-value-bind (w traps) (guest-writes insn (guest-assumptions insn) :traps t)
      (let* ((isa (insn-isa insn)) (key (and w (result-key (first w) isa))) (e (cdr (first w))))
        (when (and (= (length w) 1) (not (eq e :unknown)) (consp key) (not (member :unknown traps))
                   (not (reads-other-state-p e isa)) (notany (lambda (tr) (reads-other-state-p tr isa)) traps)
                   (result-key-p key e))
          (values key e traps)))))

  (defun insn-tile (insn &optional (result #'insn-result))
    "the tile of INSN (a DEFINSN instruction of a host), or nil; RESULT
     gives its one write (INSN-RESULT, or a host layer's own)"
    (multiple-value-bind (key e traps) (funcall result insn)
      (when key
        (let* ((store (eq (car key) :effect))
               (fname (fpr-file-name (insn-isa insn)))
               (body (width-normal e insn))
               (tr (mapcar (lambda (x) (width-normal `(b2i ,x) insn)) traps))
               (regs (loop for f in (insn-fields insn)
                           when (or (tree-has (list :reg (first f)) body) (tree-has (list :reg (first f)) tr))
                             collect (first f)))
               ;; the :fpr file's registers it reads (header)
               (fregs (and fname
                           (loop for f in (insn-fields insn)
                                 when (and (not (member (first f) regs))
                                           (or (tree-has (list :rf fname (first f)) body)
                                               (tree-has (list :rf fname (first f)) tr)))
                                   collect (first f))))
               (imms (loop for f in (insn-fields insn)
                           when (and (not (member (first f) regs)) (not (member (first f) fregs))
                                     (or (tree-has (first f) body) (tree-has (first f) tr)))
                             collect f))
               (vars (append (mapcar (lambda (r) (cons (list :reg r) r)) regs)
                             (mapcar (lambda (r) (cons (list :rf fname r) r)) fregs))))
          (list :op (insn-name insn)
                :rkind (cond (store :effect) ((eq (car key) :rf) :fpr) (t :i64))
                :params (append regs fregs (mapcar #'first imms))
                :okinds (append (mapcar (lambda (r) (declare (ignore r)) :i64) regs)
                                (mapcar (lambda (r) (declare (ignore r)) :fpr) fregs)
                                (mapcar (lambda (f) (list :field (third f))) imms))
                :body (sublis vars body :test #'equal)
                :traps (sublis vars tr :test #'equal))))))

  (defvar *insn-tiles* (make-hash-table :test 'eq) "an ISA -> its tiles")

  (defun insn-tiles (isa &optional (result #'insn-result))
    "the tiles of the DEFINSN ISA ISA (a MIPS model, RV64 ...), each
     instruction's write as RESULT gives it (INSN-TILE)"
    (or (gethash isa *insn-tiles*)
        (setf (gethash isa *insn-tiles*)
              (remove nil (mapcar (lambda (i) (insn-tile i result)) (isa-insn-list isa))))))

  (defun insn-leaf-p (expr kind fields)
    "is EXPR a free operand of KIND: a register for :i64; for (:field w) a
     guest field of at most w bits (FIELDS: ((name . width) ...)) or a
     constant in [0, 2^w)"
    (cond ((eq kind :i64) (and (consp expr) (eq (car expr) :reg)))
          ;; the :fpr file's register numbered by a field (header)
          ((eq kind :fpr) (and (consp expr) (eq (car expr) :rf) (consp (cddr expr)) (symbolp (third expr))))
          ((and (consp kind) (eq (car kind) :field))
           (or (and (integerp expr) (<= 0 expr) (< expr (ash 1 (second kind))))
               (and (symbolp expr) (let ((w (cdr (assoc expr fields)))) (and w (<= w (second kind)))))))
          (t nil)))

  (defun insn-operand-value (kind x)
    "operand X as a DEFINSN host's tile sees it, for an operand of KIND
     (PLAN-EXPR's OPERAND): a register its 64 bits, a field of w bits its
     low w bits"
    (cond ((member kind '(:i64 :fpr)) `(wrap 64 ,x))
          ((and (consp kind) (eq (car kind) :field)) `(wrap ,(second kind) ,x))
          (t x)))

  (defun insn-tile-cost (isa)
    "the cost of a tile of ISA while it has no cost model: 1, 2 for one that
     can trap"
    (lambda (op kind)
      (declare (ignore kind))
      (let ((tl (find op (insn-tiles isa) :key (lambda (x) (getf x :op)))))
        (if (and tl (getf tl :traps)) 2 1))))

  (defun insn-host (isa &rest entries)
    "the host table (tile.lisp) of the DEFINSN ISA ISA: its tiles, leaf
     kinds, cost and operand view; ENTRIES, a table's keys, add to them (an
     ISA's own layer: MIPS's bind target). Its memory is the guest's: the
     same accesses, no map"
    (append entries
            (list :tiles (lambda () (insn-tiles isa)) :leaf-p #'insn-leaf-p :cost (insn-tile-cost isa)
                  :operand #'insn-operand-value))))
