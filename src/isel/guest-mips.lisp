;;;; guest-mips.lisp - MIPS as an isel guest: what an instruction writes, for every pair onto any host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest side that every pair of src/isa/mips shares (mipsmips.lisp,
;;;; mipsi386.lisp, mipsx86.lisp): an instruction's one result (a GPR, or a
;;;; store), its trap conditions, and a load's value in flight on the R3000A
;;;; (its load delay: mipsmips.lisp's header); the VR4300's branches and
;;;; loads a block holds; and the VR4300's searches, proofs and listings,
;;;; the same for every host of the x86 family. A pair puts the result in
;;;; its host's terms (DEFINE-VR4300-HOST, the end of this file); this file
;;;; names no host. files.cmake loads it before each pair of a MIPS guest
;;;; (guest-<isa>.lisp, an ISA's guest side).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(mips-writes mips-guest-raw mips-xlen vr4300-branch-info vr4300-load-info))

  (defun mips-model-key (isa) (intern (symbol-name isa) :keyword))

  (defun mips-xlen (isa) (isa.mips:mips-model-prop :xlen (mips-model-key isa)))

  (defun mips-writes (insn &optional (assume (guest-assumptions insn)))
    "what INSN writes when no trap condition holds, latest first, and its trap
     conditions: GUEST-WRITES with the traps apart"
    (guest-writes insn assume :traps t))

  (defun drop-place-reads (w)
    "the writes W without the accessor calls symexec records for the places
     of (setf (accessor cpu) ...) (an (:effect f) whose value is (f cpu)
     when (:place (f cpu)) is written)"
    (remove-if (lambda (x)
                 (and (consp (car x)) (eq (car (car x)) :effect) (consp (cdr x))
                      (assoc (list :place (cdr x)) w :test #'equal)))
               w))

  (defun mips-guest-raw (insn)
    "-> the register field INSN writes (nil for a store), its value, its
     trap conditions, all in the guest's terms; nil when it writes anything
     else, or reads a register other than a GPR. A load in flight (the
     R3000A's mips-ldr/mips-ldv) counts as writing its register."
    (multiple-value-bind (w traps) (mips-writes insn)
      (let* ((w (drop-place-reads w))
             (ldr (find '(:place (isa.mips:mips-ldr cpu)) w :key #'car :test #'equal))
             (ldv (find '(:place (isa.mips:mips-ldv cpu)) w :key #'car :test #'equal)))
        (unless (or (member :unknown traps) (some (lambda (p) (reads-other-state-p (cdr p))) w)
                    (some #'reads-other-state-p traps))
          (cond
            ((and ldr ldv (= (length w) 2) (symbolp (cdr ldr)) (not (eq (cdr ldv) :unknown)))
             (values (cdr ldr) (cdr ldv) traps t))
            ((and (= (length w) 1) (not (eq (cdr (first w)) :unknown)) (consp (car (first w))))
             (let ((key (car (first w))) (e (cdr (first w))))
               (cond ((and (eq (car key) :reg) (symbolp (second key))) (values (second key) e traps t))
                     ((and (eq (car key) :effect) (eq (second key) 'mem-write) (consp e))
                      (values nil e traps t)))))))))))

;; The VR4300's branches and loads as a block holds them, whatever the host:
;; what each pair (mipsi386.lisp, mipsx86.lisp) covers in its own terms.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vr4300-place-name (target)
    "the state accessor's name of a (:place (accessor cpu)) target, else nil"
    (and (consp target) (eq (car target) :place) (consp (second target)) (symbol-name (car (second target)))))

  (defun vr4300-branch-info (insn)
    "for a branch or jump of the VR4300 whose target is static in a block:
     (:cond C :target V :links ((field-or-number . value) ...) :likely L),
     C the condition (t: always), V the 64-bit target address and the link
     values as expressions of the fields and (mips-npc cpu), L true for a
     likely branch (NULLIFY); nil for any other instruction"
    (multiple-value-bind (w traps) (mips-writes insn)
      (let ((jmp nil) (nnpc nil) (links nil) (likely nil) (ok (null traps)))
        (dolist (x w)
          (let ((k (car x)) (v (cdr x)))
            (cond ((equal (vr4300-place-name k) "MIPS-JMP") (setq jmp v))
                  ((equal (vr4300-place-name k) "MIPS-NNPC") (setq nnpc v))
                  ((and (consp k) (eq (car k) :reg)) (push (cons (second k) v) links))
                  ((and (consp k) (eq (car k) :effect)
                        (member (symbol-name (second k)) '("MIPS-NPC" "VR4300-PC-TARGET") :test #'string=)))
                  ((and (consp k) (eq (car k) :effect) (string= (symbol-name (second k)) "NULLIFY"))
                   (setq likely t))
                  (t (setq ok nil)))))
        (labels ((reads-reg-p (e) (cond ((atom e) nil) ((eq (car e) :reg) t) (t (some #'reads-reg-p e))))
                 (target-of (e)
                   ;; (wrap 32 (vr4300-pc-target cpu V)) -> V
                   (and (consp e) (eq (car e) 'wrap) (eql (second e) 32) (consp (third e))
                        (string= (symbol-name (car (third e))) "VR4300-PC-TARGET")
                        (third (third e)))))
          (let* ((cnd (cond ((eql jmp 1) t)
                            ((and (consp jmp) (eq (car jmp) 'if) (eql (third jmp) 1)) (second jmp))))
                 (v (cond ((eq cnd t) (target-of nnpc))
                          ((and (consp nnpc) (eq (car nnpc) 'if) (equal (second nnpc) cnd)) (target-of (third nnpc))))))
            (when (and ok cnd v (not (reads-reg-p v)) (notany (lambda (l) (reads-reg-p (cdr l))) links))
              (list :cond cnd :target v :links links :likely likely)))))))

  ;; The VR4300's loads in a block (src/rec/mips.lisp, REC-EMIT-LOAD).
  ;; What a load writes (symexec): rt as (if (= exc 0) V rt), V a value of
  ;; one (mem-read N (wrap 32 (vr4300-translate cpu VA 0 N VA))). Where the
  ;; machine's host map gives VA's bytes directly (the N64: KSEG0 and KSEG1
  ;; RDRAM, src/sys/n64/rdram.lisp), the read is a host load, and the rest
  ;; is the description's: a pair's plans give the address and V, the read
  ;; as the register (:reg 64).
  (defun vr4300-load-info (insn)
    "for a load of the VR4300 that writes one register from one memory read
     at its address: (:dest field :n bits :va expression :value V with
     the read as (:reg 64)); nil for another instruction"
    (multiple-value-bind (w traps) (mips-writes insn)
      (let ((rt nil) (ok (null traps)))
        (dolist (x w)
          (let ((k (car x)))
            (cond ((and (consp k) (eq (car k) :reg) (null rt)) (setq rt x))
                  ((and (consp k) (eq (car k) :effect)
                        (member (symbol-name (second k)) '("MIPS-EXC" "VR4300-TRANSLATE") :test #'string=)))
                  ;; the bus read's own effect: a device's, never RDRAM's (the
                  ;; host map's, which alone the native way reads)
                  ((and (consp k) (eq (car k) :effect) isa.mips::*mips-bus*
                        (eql 0 (search (format nil "~A-READ" (symbol-name isa.mips::*mips-bus*))
                                       (symbol-name (second k))))))
                  (t (setq ok nil)))))
        (when (and ok rt)
          (let ((v (cdr rt)) (reads nil))
            (when (and (consp v) (eq (car v) 'if) (equal (fourth v) (car rt)))
              (labels ((bus-bits (e)
                         ;; a read of the machine's bus (src/isa/mips/state.lisp's
                         ;; *MIPS-BUS*): (PREFIX-READn a), n bits as the CPU sees them
                         (and (symbolp (car e)) isa.mips::*mips-bus* (= (length e) 2)
                              (loop for n in '(8 16 32 64)
                                    thereis (and (string= (symbol-name (car e))
                                                          (format nil "~A-READ~D" (symbol-name isa.mips::*mips-bus*) n))
                                                 n))))
                       (walk (e)
                         (cond ((atom e))
                               ((and (eq (car e) 'mem-read) (integerp (second e))) (push (list (second e) (third e) e) reads))
                               ((bus-bits e) (push (list (bus-bits e) (second e) e) reads))
                               (t (mapc #'walk e)))))
                (walk (third v)))
              (when (= (length reads) 1)
                (destructuring-bind (n a form) (first reads)
                  (when (and (consp a) (eq (car a) 'wrap) (eql (second a) 32) (consp (third a))
                             (string= (symbol-name (car (third a))) "VR4300-TRANSLATE"))
                    (destructuring-bind (va acc size fault) (cddr (third a))
                      (when (and (eql acc 0) (eql (* 8 size) n) (equal va fault))
                        (list :dest (second (car rt)) :n n :va va
                              :value (subst (if (= n 64) '(:reg 64) `(wrap ,n (:reg 64)))
                                            form (third v)
                                            :test #'equal)))))))))))))

  (defun vr4300-base (va)
    "the base register field of address VA, (wrap 64 (+ (:reg f) static)),
     else nil"
    (and (consp va) (eq (car va) 'wrap) (eql (second va) 64)
         (consp (third va)) (eq (car (third va)) '+) (= (length (third va)) 3)
         (consp (second (third va))) (eq (car (second (third va))) :reg)
         (static-p (third (third va)))
         (second (second (third va))))))

;; ---- the VR4300's pairs onto the x86 family ------------------------------------------------
;; A pair of the VR4300 with x86-64 (mipsx86.lisp) or IA-32 (mipsi386.lisp)
;; differs from the other only in how a host register holds a guest one:
;; whole, or as two 32-bit halves. Each pair says that once, in its
;; DEFINE-VR4300-HOST; the searches, the proofs and the listings below are
;; the same for both, and the recompiler (src/rec/mips.lisp) takes their
;; plans by the host's key.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(define-vr4300-host vr4300-variants vr4300-branch-variants vr4300-load-variants
            print-vr4300 print-vr4300-branches print-vr4300-loads mips-uwidth mips-normal mips-field-widths))

  (defun mips-uwidth (insn bits)
    "the leaves' widths in a host's terms: a register BITS, a field its own"
    (lambda (x)
      (cond ((and (consp x) (eq (car x) :reg)) bits)
            ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
            (t nil))))

  (defun mips-normal (x insn bits)
    "X with the wraps and sign extensions that cannot change it dropped
     (WIDTH-NORMAL's normal form), under a host's leaf widths: a register
     BITS"
    (let ((*uwidth-leaf* (mips-uwidth insn bits)))
      (let ((y (simp (width-tidy (simp x)))))
        (loop for z = (simp (width-tidy y)) until (equal z y) do (setq y z))
        y)))

  (defun mips-field-widths (insn)
    "((field . width) ...) of INSN"
    (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn)))

  (defvar *vr4300-hosts* nil "((isel host key . plist) ...): each pair's DEFINE-VR4300-HOST")

  (defmacro define-vr4300-host (key &rest plist)
    "the VR4300's pair onto isel host KEY, in PLIST:
       :title    () -> the host's name in a listing
       :note     a string the listing's first line adds, or nil
       :bits     a guest register's bits in a host register of the plans
       :value    (insn dest e) -> the writes of E, INSN's 64-bit value, to
                 its GPR field DEST, in the host's terms; nil when it has none
       :cond     (insn c) -> (b2i C) in the host's terms, nil when none
       :address  (insn va base) -> the writes of a load's address VA, BASE
                 its base register field, nil when none; (:keep 0) holds the
                 address the block tests and reads
       :view     (insn loaded) -> ((leaf . expression) ...): the proof's view
                 of each guest register of INSN, and of the loaded bits (:reg
                 64) when LOADED, in the host's registers (nil: as they are)
       :want     (target base view) -> what an address write other than
                 (:keep 0) must equal (absent: there is none)
       :check    (insn va base view) -> nil when the address writes give an
                 address the block may read, else the status of the proof
                 that failed (absent: (:keep 0) alone, nothing to add)"
    `(setq *vr4300-hosts* (acons ,key (list ,@plist) (remove ,key *vr4300-hosts* :key #'car))))

  (defun vr4300-host (key prop)
    "PROP of the VR4300's pair onto host KEY (DEFINE-VR4300-HOST)"
    (getf (or (cdr (assoc key *vr4300-hosts*))
              (error "no VR4300 pair onto the host ~(~S~): the pairs are ~(~S~)" key (mapcar #'car *vr4300-hosts*)))
          prop))

  (defmacro with-vr4300-leaves ((key insn) &body body)
    "BODY with INSN's leaf widths in host KEY's terms and its fields bound"
    (let ((i (gensym)))
      `(let* ((,i ,insn)
              (*uwidth-leaf* (mips-uwidth ,i (vr4300-host ,key :bits)))
              (*field-widths* (mips-field-widths ,i)))
         ,@body)))

  (defun vr4300-search (key insn writes &optional (tiles :safe))
    "the variants of host KEY's tiles that cover WRITES of INSN: :safe those
     that cannot trap, :all every one"
    (let* ((host (isel-host key))
           (all (funcall (host-entry host :tiles)))
           (these (if (eq tiles :all) all (remove-if (lambda (tl) (getf tl :traps)) all))))
      (with-isel-host (host)
        (let ((*tile-source* (lambda () these)))
          (search-variants insn
                           (lambda (i) (list (list (guest-assumptions i) writes (lambda () (insn-pair-guards i)))))
                           (normal-cover-strategy (mips-field-widths insn)))))))

  (defun vr4300-writes (key insn)
    "-> the writes ((target . host expression) ...) of VR4300 instruction
     INSN with one GPR result in host KEY's terms, its value in the guest's,
     and its trap conditions in the host's; nil for another instruction, or
     one the host's terms do not hold"
    (multiple-value-bind (dest e traps ok) (mips-guest-raw insn)
      (when (and ok dest)
        (let ((writes (funcall (vr4300-host key :value) insn dest e))
              (ts (mapcar (lambda (tr) (funcall (vr4300-host key :cond) insn tr)) traps)))
          (when (and writes (every #'identity ts))
            (values writes e ts))))))

  ;; An instruction whose one result goes to r0 (its field 0) and that
  ;; cannot trap writes nothing: the description's r0 keeps 0 (DEFREGS
  ;; :zero), so symexec under that field gives no write at all. Its code is
  ;; none, a variant of its own (no writes, the guard (= f 0)), after the
  ;; covers' (whose guard is (/= f 0)); an instruction the tiles do not
  ;; cover has it alone, so its form with r0 (SLL r0, r0, 0: NOP) is native.
  (defun vr4300-r0-noop (insn dest)
    "the variant with no writes of INSN, its one result to GPR field DEST,
     when DEST is 0: (cost guards writes assume), or nil when it writes
     something there or may trap (symexec under DEST = 0)"
    (let ((alt (cons (cons dest 0) (remove dest (guest-assumptions insn) :key #'car))))
      (multiple-value-bind (w traps) (mips-writes insn alt)
        (and (null traps) (null (drop-place-reads w))
             (list 0 (list `(= ,dest 0)) nil alt)))))

  (defun vr4300-noop-variant-p (v)
    "is variant V the r0 one (VR4300-R0-NOOP)? A cover always writes"
    (null (third v)))

  (defun vr4300-variants (key guest)
    "for each instruction of the VR4300 model GUEST with one GPR result:
     (name variants traps), VARIANTS ((cost guards writes assume) ...) of
     host KEY's tiles, then the r0 one where it writes nothing there (nil
     when there is none)"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        (with-vr4300-leaves (key insn)
          (multiple-value-bind (writes v traps) (vr4300-writes key insn)
            (declare (ignore v))
            (when writes
              (let ((noop (and (null traps) (vr4300-r0-noop insn (mips-guest-raw insn)))))
                (push (list (insn-name insn)
                            (append (vr4300-search key insn writes (if traps :all :safe)) (and noop (list noop)))
                            traps)
                      out))))))))

  (defun vr4300-covered-p (row)
    "does ROW (VR4300-VARIANTS) have a cover of the tiles, not the r0 variant alone?"
    (some (lambda (v) (not (vr4300-noop-variant-p v))) (second row)))

  (defun vr4300-branch-writes (key insn)
    "the write of a conditional branch's condition in host KEY's terms:
     ((:slot nnpc 32) . (b2i COND)), nil for another instruction"
    (let ((info (vr4300-branch-info insn)))
      (when (and info (not (eq (getf info :cond) t)))
        (let ((c (funcall (vr4300-host key :cond) insn (getf info :cond))))
          (when c (list (cons (list :slot 'nnpc 32) c)))))))

  (defun vr4300-branch-variants (key guest)
    "(name variants) of each conditional branch of GUEST whose condition
     (VR4300-BRANCH-WRITES) host KEY's tiles cover"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        (with-vr4300-leaves (key insn)
          (let ((writes (vr4300-branch-writes key insn)))
            (when writes
              (push (list (insn-name insn) (vr4300-search key insn writes)) out)))))))

  (defun vr4300-load-writes (key insn)
    "-> the address writes and the value writes of load INSN in host KEY's
     terms, the loaded bits (:reg 64); nil for another instruction, or a
     load whose address is not a base register and an offset"
    (let* ((info (vr4300-load-info insn))
           (base (and info (vr4300-base (getf info :va)))))
      (when base
        (let ((addr (funcall (vr4300-host key :address) insn (getf info :va) base))
              (value (funcall (vr4300-host key :value) insn (getf info :dest) (getf info :value))))
          (when (and addr value)
            (values addr value))))))

  (defun vr4300-load-variants (key guest)
    "(name bits address-variants value-variants) of each load of GUEST
     whose plans host KEY's tiles cover"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        ;; the fields' widths bound first: the base's offset is static (VR4300-BASE)
        (with-vr4300-leaves (key insn)
          (multiple-value-bind (addr value) (vr4300-load-writes key insn)
            (when addr
              (push (list (insn-name insn) (getf (vr4300-load-info insn) :n)
                          (vr4300-search key insn addr) (vr4300-search key insn value))
                    out)))))))

  ;; ---- proofs -------------------------------------------------------------------------

  (defun vr4300-prove-writes (key guest insn writes want &optional dest v)
    "the status of WRITES ((target . plan) ...), a variant's of INSN on host
     KEY: each plan proved equal to (funcall WANT target) as the guest's
     semantics give it, at the target's width (a slot's own, else a host
     register's); a (:gpr-then ...) plan reads (:reg DEST) as the new value
     V. The first status that is not :proved, else (:proved)"
    (let ((host (isel-host key)) (bits (vr4300-host key :bits)) (fields (mips-field-widths insn)))
      (or (loop for (target . plan) in writes
                for p = (catch 'unprovable (host-plan-expr plan host))
                for r = (if (and (consp p) (eq (car p) :unsupported))
                            p
                            (let ((x (funcall (host-entry host :operand) :i64 p)))
                              (when (eq (car target) :gpr-then)
                                (setq x (subst v (list :reg dest) x :test #'equal)))
                              (prove-same (funcall want target)
                                          `(wrap ,(if (eq (car target) :slot) (third target) bits) ,x)
                                          :fields fields :isa guest)))
                unless (eq (car r) :proved) return r)
          (list :proved))))

  (defun vr4300-value-want (key dest v)
    "what a write of the value V to GPR field DEST must equal on host KEY:
     (:gpr DEST) V's bits a host register holds; another target (the high
     half, (+ 32 DEST)) V's high 32 bits"
    (let ((bits (vr4300-host key :bits)))
      (lambda (target)
        (if (equal target (list :gpr dest)) `(wrap ,bits ,v) `(wrap 32 (ash (wrap 64 ,v) -32))))))

  (defun vr4300-view (key insn &optional loaded)
    (let ((f (vr4300-host key :view))) (and f (funcall f insn loaded))))

  (defun prove-vr4300 (key guest rows)
    "((name status microseconds) ...): the writes of the cheapest variant of
     each row of ROWS (VR4300-VARIANTS) proved equal to what the guest
     instruction writes as symexec finds it, in host KEY's registers, the
     trap conditions apart"
    (loop for (name variants) in rows
          for insn = (find-insn guest name)
          for (dest e) = (multiple-value-list (mips-guest-raw insn))
          for v = (sublis (vr4300-view key insn) e :test #'equal)
          for cover = (find-if-not #'vr4300-noop-variant-p variants)
          when cover
            collect (multiple-value-bind (r us)
                        (timed (vr4300-prove-writes key guest insn (third cover) (vr4300-value-want key dest v) dest v))
                      (list name r us))))

  (defun prove-vr4300-branches (key guest rows)
    "((name status microseconds) ...): the condition plan of each branch of
     ROWS proved equal to (b2i COND), in host KEY's registers"
    (loop for (name variants) in rows
          for insn = (find-insn guest name)
          for want = (let ((*field-widths* (mips-field-widths insn)))
                       (sublis (vr4300-view key insn) `(b2i ,(getf (vr4300-branch-info insn) :cond)) :test #'equal))
          when variants
            collect (multiple-value-bind (r us)
                        (timed (vr4300-prove-writes key guest insn (third (first variants)) (lambda (target)
                                                                                              (declare (ignore target))
                                                                                              want)))
                      (list name r us))))

  (defun prove-vr4300-loads (key guest rows)
    "((name status microseconds) ...): each load's plans proved, in host
     KEY's registers and the loaded bits (:reg 64): its address against VA
     (and what the host's :check adds), its value against V"
    (loop for (name nil avs vvs) in rows
          for insn = (find-insn guest name)
          for info = (vr4300-load-info insn)
          for dest = (getf info :dest)
          for view = (vr4300-view key insn t)
          for base = (let ((*field-widths* (mips-field-widths insn))) (vr4300-base (getf info :va)))
          for va = (let ((*field-widths* (mips-field-widths insn))) (sublis view (getf info :va) :test #'equal))
          for v = (let ((*field-widths* (mips-field-widths insn))) (sublis view (getf info :value) :test #'equal))
          when (and avs vvs)
            append (list (multiple-value-bind (r us)
                             (timed
                               (let ((r (vr4300-prove-writes
                                         key guest insn (third (first avs))
                                         (lambda (target)
                                           (if (equal target '(:keep 0))
                                               `(wrap ,(vr4300-host key :bits) ,va)
                                               (funcall (vr4300-host key :want) target base view))))))
                                 (if (eq (car r) :proved)
                                     (let ((check (vr4300-host key :check)))
                                       (or (and check (funcall check insn va base view)) r))
                                     r)))
                           (list (format nil "~(~A~) address" name) r us))
                         (multiple-value-bind (r us)
                             (timed (vr4300-prove-writes key guest insn (third (first vvs))
                                                         (vr4300-value-want key dest v) dest v))
                           (list (format nil "~(~A~) value" name) r us)))))

  ;; ---- listings -----------------------------------------------------------------------

  (defun vr4300-title (key) (funcall (vr4300-host key :title)))

  (defun print-vr4300-writes (writes)
    (dolist (w writes)
      (format t "  ~(~A~):~{ ~(~A~)~}~%" (car w) (plan-ssa (cdr w)))))

  (defun print-vr4300 (key guest)
    "every VR4300 instruction with one GPR result: its cheapest variant's
     plans on host KEY's build model, proved; the instructions with none"
    (let ((rows (vr4300-variants key guest)) (*print-pretty* nil))
      (format t "~(~A~) -> ~A, cost model ~(~A~)~@[, ~A~]~%" guest (vr4300-title key) *cost-cpu*
              (vr4300-host key :note))
      (dolist (x rows)
        (let ((v (find-if-not #'vr4300-noop-variant-p (second x))))
          (when v
            (format t "~(~A~) [~D]~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~%" (first x) (first v) (second v)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (third x)))
            (print-vr4300-writes (third v)))))
      (format t "~(~A~): ~D instructions with one GPR result, ~D covered~%"
              guest (length rows) (count-if #'vr4300-covered-p rows))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'vr4300-covered-p rows)))
      ;; symexec with the result's field 0 wrote nothing: those forms take no code
      (format t "to r0, nothing written (no code):~{ ~(~A~)~}~%"
              (mapcar #'first (remove-if-not (lambda (x) (some #'vr4300-noop-variant-p (second x))) rows)))
      (prove-report (format nil "~(~A~) -> ~A" guest (vr4300-title key)) (prove-vr4300 key guest rows))))

  (defun print-vr4300-branches (key guest)
    "the branches and jumps a block holds: their static targets and links,
     and each conditional one's condition plan on host KEY, proved"
    (let ((rows (vr4300-branch-variants key guest)) (*print-pretty* nil))
      (dolist (i (isa-insn-list guest))
        (let ((info (vr4300-branch-info i)))
          (when info
            (format t "~(~A~): ~:[when ~(~S~)~;always~*~]~:[~;, likely~], target ~(~S~)~@[, links ~(~S~)~]~%"
                    (insn-name i) (eq (getf info :cond) t) (getf info :cond) (getf info :likely)
                    (getf info :target) (getf info :links)))))
      (dolist (x rows)
        (let ((v (first (second x))))
          (when v
            (format t "~(~A~) [~D]~%" (first x) (first v))
            (print-vr4300-writes (third v)))))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second rows)))
      (prove-report (format nil "~(~A~) -> ~A, branch conditions" guest (vr4300-title key))
                    (prove-vr4300-branches key guest rows))))

  (defun print-vr4300-loads (key guest)
    "the loads a block runs natively from RDRAM: their address and value
     plans on host KEY, proved"
    (let ((rows (vr4300-load-variants key guest)) (*print-pretty* nil))
      (dolist (x rows)
        (destructuring-bind (name n avs vvs) x
          (format t "~(~A~) (~D bits)~:[ not covered~;~]~%" name n (and avs vvs))
          (dolist (v (list (first avs) (first vvs)))
            (when v (print-vr4300-writes (third v))))))
      (prove-report (format nil "~(~A~) -> ~A, loads" guest (vr4300-title key))
                    (prove-vr4300-loads key guest rows)))))
