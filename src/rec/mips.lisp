;;;; mips.lisp - a MIPS model's blocks on a host of the x86 family: emitters, branches, loads, the load delay.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue of a MIPS CPU (src/isa/mips) on every host of the x86 family,
;;;; whichever model the machine's CPU is (the build model's :cpu,
;;;; XSPE_MACHINE_CPU: the N64's VR4300, the PS1's R3000A). A host's own
;;;; part is its register map (mipsx86m.lisp: a guest register a host
;;;; register; mipsi386m.lisp: a register as two 32-bit halves) and the few
;;;; places below where the hosts differ, each a REC-HOST-CASE: a register's
;;;; offset and a branch's link. A machine's own part is its file of src/rec
;;;; (n64.lisp, ps1.lisp, loaded after this one): where code and memory are
;;;; in its map (REC-PHYS, REC-FETCH, REC-MEM-READ), the step entry that a
;;;; block calls the interpreter through (REC-STEP), and its run loop. The
;;;; emitters come from the isel plans of the host's pair for the model
;;;; (src/isel/mipsx86.lisp, mipsi386.lisp: MIPS-REC-VARIANTS and the others,
;;;; by the host's key and the model); an instruction with none runs in the
;;;; interpreter, called from the block (emit.lisp, rec-emit-fallback). The
;;;; rest of src/rec is guest-neutral.
;;;;
;;;; Blocks and the delay slot. A block is straight code up to a branch
;;;; with a static target and its delay slot (below, "The branch at a
;;;; block's end"); no block holds another instruction that writes the flow
;;;; of control (JR, JALR, ERET: npc, nnpc, the taken flag, the pc), and on
;;;; the VR4300 none moves to or from the system coprocessor (MFC0, MTC0:
;;;; Count is exact when one reads it) or works on the TLB or the caches:
;;;; REC-OUTSIDE-P, from what each one writes (its symexec). The run loop
;;;; steps those itself, and an instruction in a delay slot when it starts
;;;; there (bd), so a block always starts with npc = pc + 4 (and nnpc, as
;;;; the step leaves it: emit.lisp's REC-NPC-SYNC).
;;;;
;;;; The load delay (a model with :load-delay, the R3000A; exec.lisp's
;;;; header). A load puts its value in flight (ldr, ldv) and the next
;;;; instruction still reads the register's old value; the value lands after
;;;; that instruction, unless it wrote the register itself. A block starts
;;;; with no load in flight (the run loop's test). The translator knows
;;;; which instruction put a value in flight (a load, MFC0, MFC2: REC-
;;;; INFLIGHT, its register a field) and what the next one writes
;;;; (REC-WRITES-GPR, as the step's M-EXECUTE-W tells it), so the landing is
;;;; code after the next instruction when that one is native (REC-LAND),
;;;; and the interpreter's when it is not: the state holds ldr, ldv and lfv
;;;; between two instructions as the step leaves them.
;;;;
;;;; A second MIPS guest of a build (the N64's RSP, on x86-64: its map and
;;;; glue are the machine's files for the host, n64x86m.lisp and
;;;; n64x86.lisp) takes its emitters and its branches with their delay
;;;; slots from the two macros the CPU's are made with,
;;;; DEFINE-MIPS-EMITTERS and DEFINE-MIPS-BLOCK-GLUE, its functions named
;;;; from its prefix (the CPU's rec: REC-NATIVE, REC-EMIT-ONE..., the hooks
;;;; block.lisp calls); what differs is its own: its accesses (the RSP's
;;;; loads and stores in its DMEM, a window: src/isel/guest-mips.lisp), and
;;;; code addresses that wrap at its 4 KiB IMEM (the context's
;;;; *REC-PC-MASK*).

(in-package :rec)

;;; ---- the model the recompiler runs ---------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rec-mips-model ()
    "the MIPS model the recompiler runs: the build's CPU (the build model's
     :cpu, XSPE_MACHINE_CPU in the machine's machine.cmake), a keyword"
    (let ((cpu (getf (find-model 'build nil) :cpu)) (models (isa.mips::mips-models)))
      (unless (member cpu models)
        (error "the MIPS recompiler runs the build's CPU, :cpu ~S of the build model (XSPE_MACHINE_CPU): ~
                not one of the build's MIPS models ~S" cpu models))
      cpu))

  (defun rec-mips-isa () (isa.mips::mips-model-isa (rec-mips-model)))

  (defun rec-mips-has (feature) (model-has-all (rec-mips-model) (list feature)))

  (defun rec-mips-isel-host ()
    "the isel key of the host's pair (src/isel/guest-mips.lisp, DEFINE-MIPS-REC-HOST)"
    (if (rec-i386-p) :i386 :x86)))

(defmacro rec-mips-if (feature then &optional else)
  "THEN where the model has FEATURE (:load-delay the R3000A, :pc64 the VR4300), else ELSE"
  (if (rec-mips-has feature) then else))

(defmacro rec-mips-model-if (model then &optional else)
  "THEN where the model is MODEL (a keyword: what no feature names, the Allegrex's delay slots), else ELSE"
  (if (eq (rec-mips-model) model) then else))

(defmacro rec-mips-decode (insn)
  "the index of INSN, a word, among the model's instructions (its decoder)"
  `(,(intern (format nil "~A-DECODE" (symbol-name (rec-mips-model))) :isa.mips) ,insn))

;; A second MIPS guest of the build (the N64's RSP, its glue the machine's
;; file for the host: n64x86.lisp) takes the emitters and the branches of
;; this file through the same two macros, DEFINE-MIPS-EMITTERS and
;; DEFINE-MIPS-BLOCK-GLUE, its functions named from its prefix (the CPU's is
;; rec: block.lisp's hooks) and made from its own model's ISA
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mips-decoder (isa)
    "the decoder of the MIPS model whose ISA is ISA (exec.lisp, DEFINE-MIPS-CPU)"
    (intern (format nil "~A-DECODE" (symbol-name isa)) :isa.mips))

  (defun mips-rec-name (prefix &rest parts)
    "the symbol PREFIX-PARTS... of a guest's glue"
    (intern (format nil "~A-~{~A~}" (symbol-name prefix) parts) :rec)))

;;; ---- the emitters, from the host pair's plans ------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mips-writes-names (insn)
    "the symbol names in what INSN writes (its symexec), and in its places"
    (let ((out nil))
      (labels ((walk (x) (cond ((symbolp x) (pushnew (symbol-name x) out :test #'string=))
                               ((consp x) (walk (car x)) (walk (cdr x))))))
        (walk (mips-writes insn)))
      out))

  (defparameter *mips-outside-names*
    '("MIPS-NPC" "MIPS-NNPC" "MIPS-JMP" "MIPS-PC" "VR4300-COP0-WRITE" "VR4300-COP0-READ"
      "VR4300-PC-TARGET" "NULLIFY" "VR4300-TLB-WRITE" "VR4300-TLB-PROBE" "VR4300-CACHE-OP")
    "the places and functions whose mention puts an instruction outside the blocks (header)")

  (defun mips-outside-p (insn)
    "does instruction INSN write the flow of control, or (the VR4300) move to
     or from COP0, or work on the TLB or the caches (header)? An exception's
     record (BadVAddr, Cause) and a store (what symexec cannot tell: memory)
     are not: the interpreter runs them in a block, which it leaves on an
     exception (REC-STEP)"
    (intersection (mips-writes-names insn) *mips-outside-names* :test #'string=))

  (defun mips-static-code (e insn)
    "E, an expression of INSN's fields and of the pc its semantics read
     ((mips-pc cpu), (mips-npc cpu): MIPS-BRANCH-INFO), as code of the
     variables INSN (the word), PC and NPC"
    (let ((x e))
      (loop for (f pos w) in (insn-fields insn)
            do (setq x (subst `(ldb (byte ,w ,pos) insn) f x)))
      (subst 'pc '(isa.mips:mips-pc cpu) (subst 'npc '(isa.mips:mips-npc cpu) x :test #'equal) :test #'equal)))

  (defun mips-field-code (f insn)
    "field F of INSN as code of INSN (the word); a number as it is"
    (if (integerp f)
        f
        (let ((d (or (find f (insn-fields insn) :key #'first) (error "~A: ~S is no field" (insn-name insn) f))))
          `(ldb (byte ,(third d) ,(second d)) insn))))

  (defun mips-vaddr (insn)
    "the virtual address a load or store INSN accesses, as code of INSN (the
     word) and CPU: the address its VR4300-TRANSLATE effect translates (a
     model with :translate), or the one its access of the machine's bus
     names (the R3000A's; an unaligned access's word); nil for an
     instruction with no access"
    (let ((tr (cdr (find-if (lambda (w) (and (consp (car w)) (eq (car (car w)) :effect)
                                              (string= (symbol-name (second (car w))) "VR4300-TRANSLATE")))
                            (mips-writes insn))))
          (bus nil))
      (labels ((find-bus (e)
                 (cond ((or (atom e) bus))
                       ((and (symbolp (car e)) isa.mips::*mips-bus* (consp (cdr e))
                             (let ((n (symbol-name (car e))) (p (symbol-name isa.mips::*mips-bus*)))
                               (and (> (length n) (length p)) (string= p (subseq n 0 (length p)))
                                    (or (search "-READ" n) (search "-WRITE" n)))))
                        (setq bus (second e)))
                       (t (mapc #'find-bus e)))))
        (mapc (lambda (w) (find-bus (cdr w))) (mips-writes insn)))
      ;; a model that translates its addresses (:translate) names them in its translation only
      (let ((x (cond ((and (consp tr) (not (eq tr :unknown))) (third tr))
                     ((not (rec-mips-has :translate)) bus))))
        (when x
          (loop for (f pos w) in (insn-fields insn)
                do (setq x (subst `(aref (isa.mips::mips-gpr cpu) (ldb (byte ,w ,pos) insn)) (list :reg f) x
                                  :test #'equal)
                         x (subst `(ldb (byte ,w ,pos) insn) f x)))
          x))))

  (defun mips-gpr-written (i)
    "the GPR instruction I writes (or puts in flight), as code of INSN (the
     word), 0 for none: the step's M-EXECUTE-W leaf (exec.lisp)"
    (let ((writes (isa.mips::mips-body-gpr-writes (isa.mips::mips-expand-own (insn-body i) (insn-isa i)))))
      (cond ((null writes) 0)
            ((cdr writes) (error "~A writes more than one GPR (~S): the load delay needs one" (insn-name i) writes))
            (t (mips-field-code (car writes) i)))))

  (defun mips-inflight-rt (i)
    "the GPR instruction I puts a value in flight to (a load, MFC0, MFC2), as
     code of INSN, or nil when it puts none: its body's SET-REG-LOAD (and a
     load in flight written out, (setf (mips-ldr cpu) n ...)), read as the
     step reads what an instruction writes (exec.lisp, MIPS-EXPAND-OWN)"
    (let ((out nil))
      (labels ((walk (x)
                 (when (and (consp x) (not (eq (car x) 'quote)) (null (cdr (last x))))
                   (cond ((and (eq (car x) 'isa.mips::set-reg-load) (symbolp (second x))
                               (string= (symbol-name (second x)) "GPR"))
                          (pushnew (third x) out :test #'equal))
                         ((and (eq (car x) 'setf) (equal (second x) '(isa.mips:mips-ldr cpu)))
                          (pushnew (third x) out :test #'equal)))
                   (mapc #'walk x))))
        (walk (isa.mips::mips-expand-own (insn-body i) (insn-isa i))))
      (when (cdr out) (error "~A puts more than one GPR in flight (~S)" (insn-name i) out))
      (and out (mips-field-code (car out) i))))

  (defun load-defs ()
    "the loads a block runs natively (the pair's :loads plans):
     REC-LOAD-BITS (the access's bits, 0 none), REC-LOAD-ADDR (the address
     plans, into the kept registers the machine's REC-MEM-READ reads),
     REC-LOAD-VALUE (the value plans, the loaded bits as (:reg +LOADED-REG+),
     with (:reg +LOADED-HIGH-REG+) their high word on a host that holds them
     as halves: to the
     register, or into flight, (:slot ldv 64))"
    (let ((defs nil) (bits nil) (addrs nil) (values nil) (isa (rec-mips-isa)))
      (dolist (row (isel:mips-rec-load-variants (rec-mips-isel-host) isa))
        (destructuring-bind (name n avs vvs) row
          (when (and (some #'variant-fits-p avs) (some #'variant-fits-p vvs))
            (let* ((i (find-insn isa name)) (k (insn-index i))
                   (fa (intern (format nil "REC-LOAD-ADDR/~A" (symbol-name name)) :rec))
                   (fv (intern (format nil "REC-LOAD-VALUE/~A" (symbol-name name)) :rec)))
              (push (gen-emitter fa i avs) defs)
              (push (gen-emitter fv i vvs) defs)
              (push `(,k ,n) bits)
              (push `(,k (,fa insn emit)) addrs)
              (push `(,k (,fv insn emit)) values)))))
      `(,@(nreverse defs)
        (defun rec-load-bits (insn)
          (declare (type u32 insn))
          (case (rec-mips-decode insn) ,@(nreverse bits) (t 0)))
        (defun rec-load-addr (insn emit)
          (declare (type u32 insn))
          (case (rec-mips-decode insn) ,@(nreverse addrs) (t nil)))
        (defun rec-load-value (insn emit)
          (declare (type u32 insn))
          (case (rec-mips-decode insn) ,@(nreverse values) (t nil))))))

  (defun vaddr-defs ()
    "REC-VADDR: the address a load or store accesses (64 bits on the
     VR4300, 32 on the R3000A), 1 for another instruction (no access is at
     an odd address and of a word: never direct, so the caller tells them
     apart by the machine's test)"
    (let ((cases nil))
      (dolist (i (isa-insn-list (rec-mips-isa)))
        (let ((v (mips-vaddr i)))
          (when v (push `(,(insn-index i) (wrap 64 ,v)) cases))))
      `((defun rec-vaddr (insn cpu)
          (declare (type u32 insn) (type isa.mips::mips cpu))
          (case (rec-mips-decode insn) ,@(nreverse cases) (t 1))))))

  (defun delay-defs ()
    "a model with a load delay: REC-INFLIGHT (32 + the GPR an instruction
     puts a value in flight to, r0 too; 0 none) and REC-WRITES-GPR (the GPR
     it writes, its own load's included, 0 none); in another model both are
     0"
    (let ((rts nil) (ws nil))
      (when (rec-mips-has :load-delay)
        (dolist (i (isa-insn-list (rec-mips-isa)))
          (let ((rt (mips-inflight-rt i)) (w (mips-gpr-written i)))
            (when rt (push `(,(insn-index i) (+ 32 ,rt)) rts))
            (unless (eql w 0) (push `(,(insn-index i) ,w) ws)))))
      `((defun rec-inflight (insn)
          (declare (type u32 insn) (ignorable insn))
          (case (rec-mips-decode insn) ,@(nreverse rts) (t 0)))
        (defun rec-writes-gpr (insn)
          (declare (type u32 insn) (ignorable insn))
          (case (rec-mips-decode insn) ,@(nreverse ws) (t 0))))))

  (defun branch-defs (isa prefix key mask)
    "the branches a block holds (guest-mips.lisp, MIPS-BRANCH-INFO) of the
     model whose ISA is ISA, PREFIX's: P-BRANCH-KIND (0 none, 1 a condition
     with a plan, 2 always; + 4 likely), P-BRANCH-COND (the condition's plan,
     into nnpc), P-BRANCH-TARGET (the target, from the branch's own address
     PC; cut to MASK where the model's code addresses wrap: the RSP's),
     P-BRANCH-LINK-REG and P-BRANCH-LINK (a link's register, 255 for none,
     and its value)"
    (let* ((variants (isel:mips-rec-branch-variants key isa)) (decode (mips-decoder isa))
           (defs nil) (kinds nil) (conds nil) (targets nil) (lregs nil) (lvals nil))
      (dolist (i (isa-insn-list isa))
        (let ((info (mips-branch-info i)) (k (insn-index i)))
          (when info
            (let* ((always (eq (getf info :cond) t))
                   (vs (second (assoc (insn-name i) variants)))
                   (fits (and vs (some #'variant-fits-p vs))))
              (when (or always fits)
                (unless always
                  (let ((fn (mips-rec-name prefix "BRANCH-COND/" (symbol-name (insn-name i)))))
                    (push (gen-emitter fn i vs) defs)
                    (push `(,k (,fn insn emit)) conds)))
                (push `(,k ,(+ (if always 2 1) (if (getf info :likely) 4 0))) kinds)
                (push `(,k ,(mips-static-code (getf info :target) i)) targets)
                (when (getf info :links)
                  (when (cdr (getf info :links)) (error "~A: more than one link" (insn-name i)))
                  (let ((l (first (getf info :links))))
                    (push `(,k ,(mips-static-code (car l) i)) lregs)
                    (push `(,k ,(mips-static-code (cdr l) i)) lvals))))))))
      `(,@(nreverse defs)
        (defun ,(mips-rec-name prefix "BRANCH-KIND") (insn)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse kinds) (t 0)))
        (defun ,(mips-rec-name prefix "BRANCH-COND") (insn emit)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse conds) (t nil)))
        (defun ,(mips-rec-name prefix "BRANCH-TARGET") (insn pc)
          (declare (type u32 insn pc) (ignorable pc))
          (let ((npc (wrap 32 (+ pc 4))))
            (declare (type u32 npc) (ignorable npc))
            ,(let ((x `(case (,decode insn) ,@(nreverse targets) (t 0))))
               (if mask `(logand ,x ,mask) `(wrap 64 ,x)))))
        (defun ,(mips-rec-name prefix "BRANCH-LINK-REG") (insn)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse lregs) (t 255)))
        (defun ,(mips-rec-name prefix "BRANCH-LINK") (insn pc)
          (declare (type u32 insn pc) (ignorable pc))
          (let ((npc (wrap 32 (+ pc 4))))
            (declare (type u32 npc) (ignorable npc))
            (wrap 64 (case (,decode insn) ,@(nreverse lvals) (t 0))))))))

  (defun window-defs (isa prefix key)
    "the loads and stores a block runs natively in a window (the RSP's DMEM:
     src/isel/guest-mips.lisp, \"Windows\"), PREFIX's: P-WINDOW-BITS (the
     access's bits, 0 none), P-WINDOW-STORE-P, P-WINDOW-ADDR (the offset's
     plans, into (:keep 0)) and P-WINDOW-VALUE (a load's value plans, the
     loaded bits as (:reg +LOADED-REG+), or a store's register's, into (:keep 1)),
     P-WINDOW-NAMES"
    (let ((defs nil) (bits nil) (stores nil) (addrs nil) (values nil) (names nil) (decode (mips-decoder isa)))
      (dolist (row (isel:mips-rec-window-variants key isa))
        (destructuring-bind (name kind n avs vvs) row
          (when (and (some #'variant-fits-p avs) (some #'variant-fits-p vvs))
            (let* ((i (find-insn isa name)) (k (insn-index i))
                   (fa (mips-rec-name prefix "WINDOW-ADDR/" (symbol-name name)))
                   (fv (mips-rec-name prefix "WINDOW-VALUE/" (symbol-name name))))
              (push (gen-emitter fa i avs) defs)
              (push (gen-emitter fv i vvs) defs)
              (push `(,k ,n) bits)
              (when (eq kind :store) (push k stores))
              (push `(,k (,fa insn emit)) addrs)
              (push `(,k (,fv insn emit)) values)
              (push (string-downcase (symbol-name name)) names)))))
      `(,@(nreverse defs)
        (defun ,(mips-rec-name prefix "WINDOW-BITS") (insn)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse bits) (t 0)))
        (defun ,(mips-rec-name prefix "WINDOW-STORE-P") (insn)
          (declare (type u32 insn))
          (case (,decode insn) (,stores t) (t nil)))
        (defun ,(mips-rec-name prefix "WINDOW-ADDR") (insn emit)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse addrs) (t nil)))
        (defun ,(mips-rec-name prefix "WINDOW-VALUE") (insn emit)
          (declare (type u32 insn))
          (case (,decode insn) ,@(nreverse values) (t nil)))
        (eval-when (:compile-toplevel :load-toplevel :execute)
          (defun ,(mips-rec-name prefix "WINDOW-NAMES") () ',(reverse names)))))))

;; The emitters of a guest of the model whose ISA is ISA (the build's CPU
;; when absent) from its pair KEY's plans (the host's), named from PREFIX
;; (rec when absent: block.lisp's hooks): P-NATIVE (an instruction with one
;; GPR result), P-OUTSIDE-P (one no block holds), the branches
;; (BRANCH-DEFS, the targets cut to MASK) and its accesses: ACCESS :memory
;; (when absent) the machine's CPU's loads, its load delay and block.lisp's
;; hooks; :window the RSP's DMEM (WINDOW-DEFS); P-COVERED-NAMES
(defmacro define-mips-emitters (&key (isa '(rec-mips-isa)) (prefix 'rec) (key '(rec-mips-isel-host)) mask
                                     (access :memory))
  (let ((defs nil) (cases nil) (names nil) (outside nil) (isa (eval isa)) (key (eval key)))
    (dolist (i (isa-insn-list isa))
      (when (mips-outside-p i) (push (insn-index i) outside)))
    (dolist (x (isel:mips-rec-variants key isa))
      (destructuring-bind (name variants traps) x
        ;; a trap condition is the interpreter's (no plan tests one yet)
        (when (and variants (null traps) (some #'variant-fits-p variants))
          (let ((insn (find-insn isa name))
                (fn (mips-rec-name prefix "NATIVE/" (symbol-name name))))
            (unless (member (insn-index insn) outside)
              (push (gen-emitter fn insn variants) defs)
              (push `(,(insn-index insn) (,fn insn emit)) cases)
              ;; covered by the tiles, not only in its r0 form (isel's MIPS-R0-NOOP)
              (when (some #'third variants) (push name names)))))))
    `(progn
       ,@(nreverse defs)
       (defun ,(mips-rec-name prefix "NATIVE") (insn emit)
         "INSN's native emitter (EMIT: write its code, else count its
          registers) -> t, or nil: no plan or a guard fails"
         (declare (type u32 insn))
         (case (,(mips-decoder isa) insn)
           ,@(sort cases #'< :key #'car)
           (t nil)))
       (defun ,(mips-rec-name prefix "OUTSIDE-P") (insn)
         (declare (type u32 insn))
         (case (,(mips-decoder isa) insn) (,outside t) (t nil)))
       ,@(branch-defs isa prefix key mask)
       ,@(ecase access
           (:memory `(,@(vaddr-defs)
                      ,@(load-defs)
                      ,@(delay-defs)
                      (defun rec-ends-block-p (insn) (declare (type u32 insn) (ignore insn)) nil)
                      (defun rec-hook-p (insn) (declare (type u32 insn) (ignore insn)) nil)))
           (:window (window-defs isa prefix key)))
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (defun ,(mips-rec-name prefix "COVERED-NAMES") () ',(reverse names))))))

(define-mips-emitters)

;;; ---- the state --------------------------------------------------------------------------------

;; a guest GPR's offset: on IA-32, whose map holds a register as two halves
;; (:gprs 64), G 32-63 is the high word of register G - 32's slot (the low
;; word first: the state is the host's order); on x86-64 G is below 32 (the
;; R3000A's 32 bits are its slot's low word)
(defun rec-gpr-off (g)
  "the offset of guest GPR (or GPR half) G in the state"
  (declare (type u16 g))
  (if (< g 32)
      (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 g))
      (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 (- g 32)) 4)))
(defun rec-fpr-off (f) (declare (type u8 f)) (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 f)))
(defun rec-pc-off () (slot-offset isa.mips::mips isa.mips::pc))
(defun rec-npc-off () (slot-offset isa.mips::mips isa.mips::npc))
(defun rec-nnpc-off () (slot-offset isa.mips::mips isa.mips::nnpc))
(defun rec-ldv-off () (slot-offset isa.mips::mips isa.mips::ldv))
(defun rec-ldr-off () (slot-offset isa.mips::mips isa.mips::ldr))
(defun rec-lfv-off () (slot-offset isa.mips::mips isa.mips::lfv))
;; the state slots a plan writes: nnpc, where a block keeps its branch's
;; condition; ldv, a load's value in flight (the R3000A's)
(defmacro rec-state-off (slot)
  (cond ((string= (symbol-name slot) "NNPC") '(rec-nnpc-off))
        ((string= (symbol-name slot) "LDV") '(rec-ldv-off))
        (t (error "a MIPS plan writes no state slot ~S but nnpc and ldv" slot))))
(defmacro rec-state-width (slot) (if (string= (symbol-name slot) "LDV") 64 32))

;; the translator's hooks (block.lisp): every instruction is a word, one
;; mode (the key is the address), no static state
(defun rec-insn-bytes (insn) (declare (type u32 insn) (ignore insn)) 4)
(defun rec-insn-done (insn fallback) (declare (type u32 insn) (type u8 fallback) (ignore insn fallback)) nil)
(defun rec-block-end-sync (at) (declare (type u64 at) (ignore at)) nil)
(defun rec-block-counted (n) (declare (type u32 n)) n)

;;; ---- the load delay ---------------------------------------------------------------------------------

(declaim (type u8 *rec-ld*) (type u64 *rec-load-mask*))
(defparameter *rec-ld* 0
  "32 + the GPR the instruction just translated put a value in flight to (r0 too), 0 when it put none (REC-INFLIGHT)")
(defparameter *rec-load-mask* 0
  "the instructions of the block being written that are loads with a native way (bit i: the i-th): a machine
   that charges their time keeps it")

(defun rec-land (prev insn)
  "INSN, native, ran with a value in flight (PREV: 32 + its GPR, 0 none,
   *REC-LD*'s): as the step leaves the state after it, lfv holds that value,
   the value lands in its GPR unless INSN wrote it (or it is r0), and
   nothing is in flight. A load (REC-EMIT-LOAD) lands the value before its
   own, and only when it is to another GPR: one to the same replaces it,
   ldr as it was"
  (declare (type u8 prev) (type u32 insn))
  (when (/= prev 0)
    (let ((r (wrap 8 (- prev 32))) (load (/= (rec-inflight insn) 0)))
      (declare (type u8 r))
      (rec-begin-insn)
      (let ((t0 (rec-temp)))
        (rec-x86-ctx (rec-form mov.r64.r/m64) t0 (rec-ldv-off))
        (rec-x86-ctx (rec-form mov.r/m64.r64) t0 (rec-lfv-off))
        (unless (or (= r 0) (= (rec-writes-gpr insn) r))
          (rec-gpr-out r t0)))
      (unless (and load (= (rec-writes-gpr insn) r))
        (rec-x86-ctx-imm (rec-form mov.r/m8.imm8) (rec-ldr-off) 0))))
  nil)

;;; The branch at a block's end. A branch or jump whose target is static in
;;; the block (REC-BRANCH-KIND: its address and fields give it) and whose
;;; condition has a plan is the block's last instruction but one; its delay
;;; slot is the last (block.lisp, REC-DELAY-BRANCH-P). The block keeps the
;;; condition, 0 or 1, in the nnpc slot (the plan's write; 1 for a jump)
;;; while the slot runs, then makes the state the interpreter's after the
;;; two steps: pc the target or the address past the slot, npc and nnpc
;;; after it. A likely branch not taken leaves the block before its slot (it
;;; skips it, NULLIFY). A delay slot that the interpreter runs gets the
;;; state after the branch's step first (npc the next pc, jmp the
;;; condition, bd 1, and with a load delay bt the condition: the R3000A's
;;; Cause.BT), as the step expects in a delay slot; a model whose step
;;; leaves bd jmp (the Allegrex, the R5900) gets bd the condition. The
;;; Allegrex's step (allegrex.lisp, ALX-SLOT-POST) leaves slotk not 0 after
;;; a taken branch, which the slot's step turns into slota, the
;;; branch's target: a native slot after a taken branch leaves slota the
;;; target (REC-BLOCK-END-PC).

(declaim (type u8 *rec-br* *rec-br-slot*) (type u32 *rec-br-pc* *rec-br-target*))
(defparameter *rec-br* 0 "1: the block's branch was translated; the next instruction is its slot")
(defparameter *rec-br-slot* 0 "1: the block's delay slot is native")
(defparameter *rec-br-pc* 0 "the block's branch's address")
(defparameter *rec-br-target* 0 "its target")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mips-rec-context (map mask)
    "the forms that make the emitter's context (emit.lisp) the guest's whose
     register map is MAP: its GPRs' count and width, its pc's, its aliases,
     and the bits its code addresses keep, MASK (nil: all)"
    (let* ((m (or (cdr (assoc map *rec-regmaps*)) (error "no register map ~S for a MIPS guest" map)))
           (aliases (guest-regmap-numbers map :gpr-alias)))
      `((setq *rec-gprs* ,(or (second (assoc :gprs m)) 32)
              *rec-gprs-held* ,(or (second (assoc :held m)) (min (or (second (assoc :gprs m)) 32) 64))
              *rec-gpr-bytes* ,(floor (or (second (assoc :gpr-bits m)) 64) 8)
              *rec-pc-bytes* ,(floor (or (second (assoc :pc-bits m)) 64) 8)
              *rec-nalias* ,(length aliases)
              *rec-pc-mask* ,(or mask #xFFFFFFFFFFFFFFFF))
        ,@(loop for r in aliases for k from 0 collect `(setf (aref *rec-alias-regs* ,k) ,r))))))

;; A guest's branches with their delay slots, its emitters and its accesses
;; put together, named from PREFIX (the CPU's rec: block.lisp's hooks), for
;; the model whose ISA is ISA (the build's CPU when absent):
;; P-BLOCK-BEGIN (the context its register map MAP gives; MASK the bits its
;; code addresses keep, nil all), P-DELAY-BRANCH-P, P-COUNT-ONE and
;; P-EMIT-ONE (the two passes of an instruction: a branch, an access,
;; ACCESS-P true, counted by COUNT-ACCESS and written by EMIT-ACCESS, or one
;; P-NATIVE has, else the interpreter entry STEP-ADDRESS gives),
;; P-EMIT-BRANCH, P-BRANCH-NEXT, P-BRANCH-LINK-OUT and P-BLOCK-END-PC, and
;; the counts *P-BRANCHES* and *P-SLOTS-NATIVE*. CPU true: the machine's CPU,
;; whose glue keeps a value in flight (REC-INFLIGHT, REC-LAND: a load delay,
;; nothing on a model without one) and the loads' mask
(defmacro define-mips-block-glue (prefix &key (isa '(rec-mips-isa)) (map :mips) step-address mask cpu
                                         access-p count-access emit-access)
  (let* ((isa (eval isa))
         (pc64 (model-has-all (intern (symbol-name isa) :keyword) '(:pc64)))
         (delay (model-has-all (intern (symbol-name isa) :keyword) '(:load-delay)))
         ;; what no feature names: the Allegrex's delay slots (the header's)
         (alx (string= (symbol-name isa) "ALLEGREX"))
         ;; a CPU whose step leaves bd jmp, whether its branch was taken (exec.lisp): the Allegrex and the R5900
         (bdjmp (or alx (string= (symbol-name isa) "R5900"))))
    (flet ((n (&rest parts) (apply #'mips-rec-name prefix parts))
           (cut (form) (if mask `(logand ,form ,mask) `(wrap 32 ,form))))
      (let ((branches (intern (format nil "*~A-BRANCHES*" (symbol-name prefix)) :rec))
            (slots (intern (format nil "*~A-SLOTS-NATIVE*" (symbol-name prefix)) :rec))
            (kind (n "BRANCH-KIND")) (bcond (n "BRANCH-COND")) (target (n "BRANCH-TARGET"))
            (link-reg (n "BRANCH-LINK-REG")) (link (n "BRANCH-LINK")) (native (n "NATIVE"))
            (next (n "BRANCH-NEXT")) (link-out (n "BRANCH-LINK-OUT")) (emit-branch (n "EMIT-BRANCH"))
            (land (lambda (prev) (and cpu `((rec-land ,prev insn))))))
        `(progn
           (declaim (type u64 ,branches ,slots))
           (defparameter ,branches 0 "branches translated at a block's end")
           (defparameter ,slots 0 "of their delay slots, native")

           (defun ,(n "BLOCK-BEGIN") (key)
             (declare (type u64 key) (ignore key))
             ,@(mips-rec-context map mask)
             (setq *rec-br* 0 *rec-br-slot* 0 *rec-ld* 0 *rec-load-mask* 0)
             nil)

           (defun ,(n "DELAY-BRANCH-P") (at insn)
             ,(if pc64
                  "is INSN at AT a branch a block holds with its slot: on the VR4300 a
                   target that is a 32-bit address (HLE), no gap (vr4300-pc-target) to
                   refuse"
                  "is INSN at AT a branch a block holds with its slot")
             (declare (type u64 at) (type u32 insn) (ignorable at))
             (and (/= (,kind insn) 0)
                  ;; its condition's plan holds under the fields (a guard of every variant fails: no plan)
                  (or (= (logand (,kind insn) 3) 2) (,bcond insn nil))
                  ,(if pc64
                       `(let ((v (,target insn (wrap 32 at))))
                          (= v (wrap 64 (sext 32 v))))
                       t)))

           (defun ,(n "COUNT-ONE") (insn)
             (declare (type u32 insn))
             (cond ((/= (,kind insn) 0) (,bcond insn nil) (rec-need-temps 1) t)
                   ;; the value's plans counted too: the temporaries they hold decide the registers the block saves
                   ((,access-p insn) (,count-access insn) t)
                   (t (,native insn nil))))

           (defun ,next (r)
             "host register R (a scratch one) = the pc after the slot: the condition
              in nnpc selects the target or the address past the slot, branch-free"
             (declare (type u8 r))
             (let ((past ,(cut '(+ *rec-br-pc* 8))))
               (rec-x86-ctx (rec-form mov.r32.r/m32) r (rec-nnpc-off))
               (rec-x86 (rec-form neg.r/m32) 0 r 0 0)
               (rec-x86 (rec-form and.r/m32.imm32) 0 r 0 (wrap 32 (- *rec-br-target* past)))
               (rec-x86 (rec-form add.r/m32.imm32) 0 r 0 past))
             nil)

           (defun ,link-out (insn pc)
             "the branch's link, a static value, to its register (on IA-32 its two
              halves; a 32-bit model's 32 bits)"
             (declare (type u32 insn pc))
             (let ((g (,link-reg insn)))
               (when (and (/= g 255) (/= g 0))
                 (let ((v (,link insn pc)))
                   (rec-begin-insn)
                   (let ((r (rec-temp)))
                     (rec-host-case
                       :x86-64 ((rec-x86 (rec-form mov.r64.imm64) 0 r 0 v)
                                (rec-gpr-out g r))
                       :i386 ((rec-x86 (rec-form mov.r32.imm32) 0 r 0 (wrap 32 v))
                              (rec-gpr-out g r)
                              (rec-x86 (rec-form mov.r32.imm32) 0 r 0 (wrap 32 (ash v -32)))
                              (rec-gpr-out (+ g 32) r)))))))
             nil)

           (defun ,emit-branch (at i insn prev)
             "the block's branch at AT, its I-th instruction, PREV the GPR a value is in flight to (0 none)"
             (declare (type u64 at) (type u32 i insn) (type u8 prev) (ignorable prev))
             (let ((kind (,kind insn)))
               (setq ,branches (+ ,branches 1))
               (setq *rec-br* 1 *rec-br-pc* (wrap 32 at) *rec-br-target* (wrap 32 (,target insn (wrap 32 at))))
               (if (= (logand kind 3) 2)
                   (rec-x86-ctx-imm (rec-form mov.r/m32.imm32) (rec-nnpc-off) 1)
                   (,bcond insn t))
               (,link-out insn (wrap 32 at))
               ,@(funcall land 'prev)
               (when (/= (logand kind 4) 0)
                 ;; likely, not taken: the slot is skipped; the block ends past it
                 (rec-flush-dirty)
                 (rec-x86-ctx-imm (rec-form cmp.r/m32.imm8) (rec-nnpc-off) 0)
                 (rec-x86 (rec-form jne.rel8) 0 0 0 0)
                 (let ((patch (- *rec-pos* 1)) (past ,(cut '(+ at 8))))
                   (rec-store-pc (rec-pc-off) past)
                   (rec-npc-sync past)
                   (when (= *rec-chain* 1)
                     ;; a linked block's native instructions, the branch's own too, in the chain record
                     (rec-x86-at (rec-form mov.r64.r/m64) 1 4 (rec-chain-arg) 0)
                     (rec-x86-at (rec-form add.r/m32.imm32) 0 1 16 (+ *rec-native-before* 1)))
                   (rec-x86 (rec-form mov.r32.imm32) 0 0 0 (+ i 1))
                   (rec-emit-jmp *rec-exit*)
                   (setf (aref *rec-code* patch) (- *rec-pos* (+ patch 1)))))
               t))

           (defun ,(n "EMIT-ONE") (at i insn)
             "INSN at AT, the block's I-th: native, or through the interpreter -> true when native"
             (declare (type u64 at) (type u32 i insn))
             (let ((prev *rec-ld*) (native nil))
               (declare (type u8 prev) (ignorable prev))
               (setq native
                     (cond
                       ((= *rec-br* 1)
                        ;; the delay slot
                        (setq *rec-br* 2)
                        (if (,native insn t)
                            (progn ,@(funcall land 'prev)
                                   (setq *rec-br-slot* 1 ,slots (+ ,slots 1)) t)
                            (progn
                              ;; the state after the branch's step: npc the next pc, jmp the
                              ;; condition, bd 1 (with a load delay, bt the condition; the
                              ;; Allegrex's and the R5900's bd the condition, the Allegrex's slotk
                              ;; not 0 when taken)
                              (rec-x86-ctx (rec-form mov.r32.r/m32) 1 (rec-nnpc-off))
                              (rec-x86-ctx (rec-form mov.r/m8.r8) 1 (slot-offset isa.mips::mips isa.mips::jmp))
                              ,@(when delay
                                  '((rec-x86-ctx (rec-form mov.r/m8.r8) 1 (slot-offset isa.mips::mips isa.mips::bt))))
                              ,@(when bdjmp
                                  '((rec-x86-ctx (rec-form mov.r/m8.r8) 1 (slot-offset isa.mips::mips isa.mips::bd))))
                              ,@(when alx
                                  '(;; the step leaves slotk the kind (1 a jump, 2 a conditional branch); the
                                    ;; slot's step reads the kind only when the slot holds a branch, which a
                                    ;; block never does, and clears it, so the condition stands for it
                                    (rec-x86-ctx (rec-form mov.r/m8.r8) 1 (slot-offset isa.mips::mips isa.mips::slotk))))
                              (,next 0)
                              (rec-x86-ctx (rec-form mov.r/m32.r32) 0 (rec-npc-off))
                              ,@(unless bdjmp
                                  '((rec-x86-ctx-imm (rec-form mov.r/m8.imm8) (slot-offset isa.mips::mips isa.mips::bd) 1)))
                              (setq *rec-no-sync* 1)
                              (rec-emit-fallback at i insn (,step-address insn))
                              nil)))
                       ((/= (,kind insn) 0) (,emit-branch at i insn prev))
                       ((,access-p insn)
                        ,@(when cpu '((setq *rec-load-mask* (logior *rec-load-mask* (ash 1 i)))))
                        (,emit-access at i insn prev))
                       ((,native insn t) ,@(funcall land 'prev) t)
                       (t (rec-emit-fallback at i insn (,step-address insn)) nil)))
               ;; the value this instruction put in flight, natively or not: the next lands it
               ,(if cpu '(setq *rec-ld* (rec-inflight insn)) '(setq *rec-ld* 0))
               native))

           (defun ,(n "BLOCK-END-PC") (at)
             "after a native delay slot: pc, npc and nnpc from the branch's condition,
              as the slot's step leaves them (npc and nnpc the pc + 4, cut to the code
              addresses' bits: REC-NPC-SYNC)"
             (declare (type u64 at) (ignore at))
             (when (= *rec-br-slot* 1)
               (rec-flush-dirty)
               ,@(when alx
                   ;; a taken branch: the slot's step left slota its target
                   '((rec-x86-ctx-imm (rec-form cmp.r/m32.imm8) (rec-nnpc-off) 0)
                     (rec-x86 (rec-form je.rel8) 0 0 0 0)
                     (let ((patch (- *rec-pos* 1)))
                       (rec-x86-ctx-imm (rec-form mov.r/m32.imm32) (slot-offset isa.mips::mips isa.mips::slota)
                                        *rec-br-target*)
                       (setf (aref *rec-code* patch) (- *rec-pos* (+ patch 1))))))
               (,next 0)
               (rec-x86-ctx (rec-form mov.r/m32.r32) 0 (rec-pc-off))
               (rec-x86 (rec-form add.r/m32.imm8) 0 0 0 4)
               ,@(when mask `((rec-x86 (rec-form and.r/m32.imm32) 0 0 0 ,mask)))
               (rec-x86-ctx (rec-form mov.r/m32.r32) 0 (rec-npc-off))
               (rec-x86-ctx (rec-form mov.r/m32.r32) 0 (rec-nnpc-off))
               t)))))))

(defun rec-native-load-p (insn)
  "is INSN a load with a native way whose address plan holds under its fields? (A value plan that does not, a
   load to r0's on the VR4300, writes nothing, as the load does)"
  (declare (type u32 insn))
  (and (/= (rec-load-bits insn) 0) (rec-load-addr insn nil)))

(defun rec-load-count (insn)
  "the value's plans of a load the first pass counts (its address's REC-NATIVE-LOAD-P counted)"
  (declare (type u32 insn))
  (rec-load-value insn nil)
  (rec-need-temps 3)
  nil)

;;; A load in a block. The block computes the address (REC-LOAD-ADDR,
;;; plans), and the machine's REC-MEM-READ tests that it is one the host
;;; map gives directly (the N64's RDRAM through KSEG0 or KSEG1, the PS1's
;;; RAM), aligned, and reads it into the kept register, its jumps out to the
;;; interpreter's way recorded (REC-OUT); the value's plans (REC-LOAD-VALUE)
;;; then write it to the register, or into flight with its register in ldr
;;; (a load delay). Any other access (a device, a TLB-mapped, a 64-bit or
;;; misaligned address) is the interpreter's, called from the block
;;; (REC-STEP), as before. With a load delay, the value a former
;;; instruction put in flight lands once the address is computed (it read
;;; the register's old value), before either way, unless this load is to
;;; the same register: then it stays in flight for the interpreter's way
;;; (an exception lands it) and the native way replaces it.

(declaim (type (simple-array u32 (4)) *rec-outs*) (type u8 *rec-nouts*))
(defparameter *rec-outs* (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
  "where the rel32 of each jump to the interpreter's way of the load being written ends")
(defparameter *rec-nouts* 0)

(defun rec-out (form)
  "a conditional jump FORM (a jcc rel32) to the interpreter's way of the load being written"
  (declare (type u32 form))
  (rec-x86 form 0 0 0 0)
  (setf (aref *rec-outs* *rec-nouts*) *rec-pos*)
  (setq *rec-nouts* (+ *rec-nouts* 1))
  nil)

(defun rec-emit-load (at i insn prev)
  "load INSN at AT, the block's I-th, PREV the GPR a value is in flight to
   (0 none): from the machine's memory natively, else through the interpreter"
  (declare (type u64 at) (type u32 i insn) (type u8 prev))
  (let ((n (rec-load-bits insn)) (done 0))
    (declare (type u32 n done))
    (rec-flush-dirty)
    ;; the temporaries free again: REC-NATIVE-LOAD-P counted the plans
    (setq *rec-reserved* 0 *rec-nouts* 0)
    (rec-begin-insn)
    (rec-load-addr insn t)
    (unless (= prev 0)
      (rec-land prev insn)
      (rec-flush-dirty))
    (rec-mem-read n)
    ;; the value's plans
    (setf (aref *rec-loaded* 0) (aref *rec-kept* 0))
    (setq *rec-reserved* 0)
    (rec-reserve (aref *rec-kept* 0))
    (rec-host-case
      :i386 ((setf (aref *rec-loaded* 1) (aref *rec-kept* 1))
             (when (= n 64) (rec-reserve (aref *rec-kept* 1)))))
    (rec-load-value insn t)
    (setq *rec-reserved* 0)
    (let ((rt (rec-inflight insn)))
      (declare (type u8 rt) (ignorable rt))
      (rec-mips-if :load-delay (rec-x86-ctx-imm (rec-form mov.r/m8.imm8) (rec-ldr-off) (wrap 8 (- rt 32)))))
    (let ((dirty *rec-dirty*))
      (declare (type u64 dirty))
      (rec-x86 (rec-form jmp.rel32) 0 0 0 0)
      (setq done *rec-pos*)
      ;; the interpreter's way; after it the aliases are what the state
      ;; holds, so the native way's dirty ones stay right
      (dotimes (k *rec-nouts*) (rec-patch-rel32 (aref *rec-outs* k)))
      (rec-emit-fallback at i insn)
      (setq *rec-dirty* dirty))
    (rec-patch-rel32 done))
  t)

(define-mips-block-glue rec :step-address rec-step-address :cpu t
  :access-p rec-native-load-p :count-access rec-load-count :emit-access rec-emit-load)
