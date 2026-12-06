;;;; spvxlf.lisp - the generated translator's control flow: the summaries, the static stack, BRX, the structure and its fallback.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Step 9's gaps G5 and G6 in the run-time translator (spvxl.lisp). At
;;;; build time, each instruction of the translator's names gets its control
;;;; summary (front.lisp, GUEST-FLOW): an instruction that only falls
;;;; through is data, and goes through its variants as before; one that
;;;; branches, pushes or pops a token of the control stack (core/flow.lisp,
;;;; DEFSTACK) or ends the lane is flow. For a flow instruction the macro
;;;; makes, from the summary and no table that a person writes:
;;;;
;;;;   NAME-INFO          its effects' conditions as the fields decide them
;;;;                      (1, 0, -1 read at run time, -2 no plan), the
;;;;                      kinds and targets of its push and pop, the
;;;;                      register its branch target reads, its traps
;;;;   NAME-TARGET        its branch target for a register value
;;;;   NAME-COND-EMIT     an effect's condition read at run time, written
;;;;                      (the cover's plan, as a variant's writes are)
;;;;   NAME-TARGET-EMIT   its branch target read at run time, written
;;;;
;;;; and for each data instruction NAME-GPR-WRITE: the value it writes to a
;;;; register when the fields decide it.
;;;;
;;;; At translation time (NAME-TRANSLATE):
;;;;
;;;; 1. The walk (NAME-DISCOVER) follows the summaries from the entry with
;;;;    the control stack as a value: a node of a tree of tokens (its
;;;;    parent, kind and target), one for each instruction. A pop goes to
;;;;    the nearest token of its kind, as a plain edge. An instruction that
;;;;    two paths reach with two stacks, or a push under a condition read at
;;;;    run time, makes the stack dynamic: the walk is made again with the
;;;;    stack at run time (below). A push past the stack's size or a pop
;;;;    with no token of its kind is refused (+SPVXL-WHY-CRS+), as the
;;;;    interpreter raises there.
;;;; 2. BRX (Q8 (b)): the register that the target reads is followed back
;;;;    in its block to the writes that the fields decide; a write under a
;;;;    guard read at run time adds its value and the walk goes on; one
;;;;    that always runs ends it. The targets are those values', and the
;;;;    branch is a switch over them. A value read at run time, the start of
;;;;    the program, or another entry into the block between the write and
;;;;    the BRX refuses the program (+SPVXL-WHY-BRX+).
;;;; 3. The blocks (NAME-BLOCKS): a block starts at the entry, at a target
;;;;    and after an instruction that branches; it ends at such an
;;;;    instruction or before a block. One more block, with no code, ends
;;;;    the program (the target of an EXIT under a condition).
;;;; 4. The structure (struct.lisp, Ramsey's placement): its tokens are
;;;;    written as SPIR-V constructs (NAME-STRUCT-EMIT, ScarletNX's
;;;;    shader_structure_step): each scope is a loop construct with a
;;;;    header, a body, a continue target and a merge; an IF is a selection
;;;;    on the condition of the branch that ends the block before; a switch
;;;;    is an OpSwitch on the BRX's target, a literal for each value; the
;;;;    pending exit is a Private variable.
;;;; 5. The fallback (NAME-FALLBACK-EMIT), for a graph that the structurizer
;;;;    refuses or a dynamic stack: a loop around an OpSwitch on a Private
;;;;    block number; each case is a block's code, then the number of the
;;;;    next. With a dynamic stack each token's kind and target (a block
;;;;    number) are Private variables, SIZE of each, and the depth: a push
;;;;    stores at the depth, a pop finds the nearest token of its kind by an
;;;;    unrolled search (ScarletNX's shader_dynamic_pop). A push past SIZE is
;;;;    dropped and a pop with no token ends the lane, where the interpreter
;;;;    raises :crs. NAME-FALLBACK says why (the structurizer's reason, or
;;;;    +XLF-DYNAMIC+); NAME-NFALLBACK counts the fallbacks.
;;;;
;;;; Reconvergence (step 9's plan, section 3.3): a SPIR-V invocation is one
;;;; lane, so its own semantics need none. Each SYNC target is the merge of
;;;; the construct that the SSY opened. With NAME-RECONVERGE 1 (a build whose
;;;; Vulkan device has VK_KHR_shader_maximal_reconvergence) the module
;;;; declares MaximallyReconvergesKHR (SPV_KHR_maximal_reconvergence), so
;;;; that the lanes meet at each merge as they do at a SYNC.

(in-package :isel)

(defconstant +xlf-nodes+ 1024 "the static stack's nodes")
(defconstant +xlf-values+ 256 "the BRX targets of a program, in all")
(defconstant +xlf-brx-max+ 64 "one BRX's targets")
(defconstant +xlf-dynamic+ 5 "NAME-FALLBACK: the stack is dynamic")
(defconstant +xlf-none+ #xFFFFFFFF)

;; how an instruction ends its block (NAME-I-TERM)
(defconstant +xlt-none+ 0)
(defconstant +xlt-goto+ 1)
(defconstant +xlt-cond+ 2)
(defconstant +xlt-switch+ 3)
(defconstant +xlt-exit+ 4)
(defconstant +xlt-cexit+ 5)
(defconstant +xlt-pop+ 6)

;; an instruction's effects (NAME-COND-EMIT)
(defconstant +xle-branch+ 0)
(defconstant +xle-push+ 1)
(defconstant +xle-pop+ 2)
(defconstant +xle-end+ 3)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun xlf-rename (name form)
    "FORM with each symbol XL-FOO of this package as NAME-FOO"
    (cond ((and (symbolp form) (eq (symbol-package form) (find-package :isel))
                (> (length (symbol-name form)) 3) (string= "XL-" (symbol-name form) :end2 3))
           (spvxl-sym name (subseq (symbol-name form) 3)))
          ((consp form) (cons (xlf-rename name (car form)) (xlf-rename name (cdr form))))
          (t form)))

  (defun xlf-bool (e)
    "E, a test of the summary (NOT, IF with NIL), as a test of the static subset"
    (cond ((atom e) e)
          ((eq (car e) 'not) `(not ,(xlf-bool (second e))))
          ((and (eq (car e) 'if) (= (length e) 4) (null (fourth e))) `(and ,(xlf-bool (second e)) ,(xlf-bool (third e))))
          ((and (eq (car e) 'if) (= (length e) 4)) `(if ,(xlf-bool (second e)) ,(xlf-bool (third e)) ,(xlf-bool (fourth e))))
          (t e)))

  (defun xlf-leaves (e)
    "the state that E reads: its (:keyword ...) leaves and array words"
    (cond ((atom e) nil)
          ((eq (car e) 'quote) nil)
          ((keywordp (car e)) (list e))
          ((spvxl-array-word-p e) (list e))
          (t (loop for a in (cdr e) append (xlf-leaves a)))))

  (defun xlf-plan (isa host insn e)
    "the plan (kind :u32) of E over INSN's fields, PC and the state, or nil"
    (let ((*field-widths* (guest-field-widths isa insn))
          (*pure-fns* (guest-readers isa)))
      (with-isel-host (host)
        (let ((*static-p* #'static-p) (*uwidth-leaf* (guest-uwidth-leaf-for isa)))
          (multiple-value-bind (cost plan) (cover (static-split (simp `(wrap 32 ,e))) :u32 nil
                                                  (make-hash-table :test 'equal))
            (and cost plan))))))

  (defun xlf-value (name isa host insn e arrays)
    "-> (values static emit): E's value where the fields decide it (a form:
     the value, -1 at run time, -2 no plan), and the forms writing it -> its id"
    (let ((plan (xlf-plan isa host insn e)))
      (if (null plan)
          (values -2 `(,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+))
          (multiple-value-bind (steps roots) (spvxl-dag (list (cons plan :u32)))
            (if (eq (first roots) :none)
                (values -2 `(,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+))
                (values (spvxl-static-value steps (first roots))
                        (spvxl-block name steps (list (first roots)) arrays (list (first roots)))))))))

  (defun xlf-fields (insn)
    (mapcar (lambda (f) `(,(first f) (ldb (byte ,(third f) ,(second f)) word))) (insn-fields insn)))

  (defun xlf-flow-p (summary variants npc end)
    "is the instruction of SUMMARY flow (t), data (nil) or refused flow (:refused)?"
    (cond ((eq (first summary) :flow) (and (second summary) t))
          ;; no summary: data where its variants write neither the next pc nor the end register
          ((and variants
                (notany (lambda (v)
                          (some (lambda (w)
                                  (let ((tg (car w)))
                                    (and (eq (car tg) :slot)
                                         (or (string= (symbol-name (second tg)) (symbol-name npc))
                                             (and end (string= (symbol-name (second tg)) (symbol-name end)))))))
                                (third v)))
                        variants))
           nil)
          (t :refused)))

  (defun xlf-flow-clauses (name isa host insn summary arrays)
    "-> (info cond target): the case clauses of INSN in NAME-INFO,
     NAME-COND-EMIT and NAME-TARGET"
    (let* ((k (insn-index insn))
           (fields (xlf-fields insn))
           (vars (mapcar #'first fields))
           (s (lambda (suffix) (spvxl-sym name suffix)))
           (bind (lambda (body) `(let (,@fields) (declare (ignorable ,@vars)) ,@body))))
      (destructuring-bind (&key traps branch push pop end &allow-other-keys) summary
        (let ((emits nil) (info nil) (target nil))
          (flet ((cond-of (e eff)
                   (multiple-value-bind (st em) (xlf-value name isa host insn e arrays)
                     (push `(,eff ,em) emits)
                     st)))
            ;; the branch, its target and the register it reads
            (when branch
              (let* ((tg (second branch))
                     (leaves (xlf-leaves tg))
                     (regs (remove-if-not (lambda (l) (eq (car l) :reg)) leaves))
                     (treg (cond ((null leaves) -1)
                                 ((and (= (length leaves) 1) regs) `(ldb (byte 31 0) ,(spvxl-unquote (second (first regs)))))
                                 (t -2))))
                (push `(,(funcall s "FL-BC") x) info) (push (cond-of (first branch) +xle-branch+) info)
                (push `(,(funcall s "FL-TREG") x) info) (push treg info)
                (setq target `(ldb (byte 32 0) ,(spvxl-unquote (if regs (subst 'regval (first regs) tg :test #'equal) tg))))))
            (when push
              (destructuring-bind (c kind tg) push
                (push `(,(funcall s "FL-PC") x) info) (push (cond-of c +xle-push+) info)
                (push `(,(funcall s "FL-PK") x) info) (push kind info)
                (push `(,(funcall s "FL-PT") x) info)
                (push (if (xlf-leaves tg) +xlf-none+ `(ldb (byte 32 0) ,(spvxl-unquote tg))) info)))
            (when pop
              (push `(,(funcall s "FL-OC") x) info) (push (cond-of (first pop) +xle-pop+) info)
              (push `(,(funcall s "FL-OK") x) info) (push (second pop) info))
            (when end
              (push `(,(funcall s "FL-EC") x) info) (push (cond-of end +xle-end+) info)))
          (list `(,k ,(funcall bind
                               `((setf (,(funcall s "FL-KIND") x) 1
                                       (,(funcall s "FL-TRAP") x)
                                       ,(if traps `(if (or ,@(mapcar (lambda (e) (xlf-bool (spvxl-unquote e))) traps)) 1 0) 0)
                                       ,@(reverse info)))))
                `(,k ,(funcall bind `((case eff ,@(reverse emits) (otherwise 0)))))
                (and target `(,k ,(funcall bind (list target)))))))))

  (defun xlf-gpr-clause (name insn variants)
    "the case clause of data instruction INSN in NAME-GPR-WRITE: the value
     it writes to register R where the fields decide it, -1 a value read at
     run time (or no variant), -2 no write of R"
    (let* ((fields (xlf-fields insn)) (vars (mapcar #'first fields)))
      `(,(insn-index insn)
        (let (,@fields)
          (declare (ignorable ,@vars))
          (cond
            ,@(loop for v in variants
                    unless (some #'seed-guard-p (second v))
                      collect (destructuring-bind (cost guards writes assume) v
                                (declare (ignore cost assume))
                                (multiple-value-bind (steps roots)
                                    (spvxl-dag (mapcar (lambda (w) (cons (cdr w) :u32)) writes))
                                  (let ((value -2))
                                    (loop for w in (reverse writes) for root in (reverse roots)
                                          do (when (eq (car (car w)) :gpr)
                                               (setq value `(if (= (wrap 32 ,(spvxl-unquote (second (car w)))) r)
                                                                ,(if (eq root :none) -1 (spvxl-static-value steps root))
                                                                ,value))))
                                    `((and ,@(spvxl-unquote guards)) ,value)))))
            (t -1))))))

  (defun spvxl-flow-slots (code-words stack)
    "the translator's slots for the flow (CODE-WORDS words, STACK the control stack's plist or nil)"
    (let ((size (if stack (eval (getf stack :size)) 1))
          (scopes (+ (* 2 +scfg-blocks+) 2)))
      (flet ((arr (slot type n)
               (let ((et (ecase type (:u32 '(unsigned-byte 32)) (:u8 '(unsigned-byte 8))
                           (:s32 '(signed-byte 32)) (:s8 '(signed-byte 8)))))
                 `(,slot (make-array ,n :element-type ',et :initial-element 0)
                         :type (simple-array ,et (,n))))))
        `((g (make-scfg) :type scfg)
          ;; each word: its instruction, the stack it is reached with (node + 1, 0 not yet), seen,
          ;; a block starts there, its block, how it ends its block (with its target, its condition,
          ;; the effect, a BRX's targets and how far back its register was followed)
          ,(arr 'i-op :s32 code-words) ,(arr 'i-stack :u32 code-words) ,(arr 'i-seen :u8 code-words)
          ,(arr 'i-lead :u8 code-words) ,(arr 'i-block :u32 code-words) ,(arr 'i-term :u8 code-words)
          ,(arr 'i-a :u32 code-words) ,(arr 'i-c :s8 code-words) ,(arr 'i-eff :u8 code-words)
          ,(arr 'i-vals :u32 code-words) ,(arr 'i-nvals :u32 code-words) ,(arr 'i-from :u32 code-words)
          ,(arr 'vals :u32 +xlf-values+) ,(arr 'rvals :u32 +xlf-values+) (nvals 0 :type u32)
          ;; the static stack's nodes (node 0: no token)
          ,(arr 'st-parent :u32 +xlf-nodes+) ,(arr 'st-kind :u32 +xlf-nodes+) ,(arr 'st-target :u32 +xlf-nodes+)
          ,(arr 'st-depth :u32 +xlf-nodes+) (nst 0 :type u32) (cur 0 :type u32)
          ,(arr 'work :u32 code-words) (nwork 0 :type u32)
          ;; the blocks: each one's first and last word
          ,(arr 'b-start :u32 +scfg-blocks+) ,(arr 'b-end :u32 +scfg-blocks+) (nblocks 0 :type u32) (exitb 0 :type u32)
          (dynamic 0 :type u8) (restart 0 :type u8) (fallback 0 :type u8) (nfallback 0 :type u32)
          (reconverge 0 :type u1)
          ;; the functions of a program's parts (NAME-WALK)
          ,(arr 'part-fn :u32 4)
          ;; the instruction's summary (NAME-INFO)
          (fl-kind 0 :type u8) (fl-trap 0 :type u8) (fl-bc 0 :type s8) (fl-treg 0 :type s32)
          (fl-pc 0 :type s8) (fl-pk 0 :type u32) (fl-pt 0 :type u32) (fl-oc 0 :type s8) (fl-ok 0 :type u32)
          (fl-ec 0 :type s8)
          ;; the emission: the last block's condition and switch selector, the last body, the variables
          (cnd 0 :type u32) (sel 0 :type u32) (lastb 0 :type u32) (flag 0 :type u32) (blk 0 :type u32)
          (depth 0 :type u32) ,(arr 'dkind :u32 size) ,(arr 'dtarget :u32 size)
          ;; the scopes' labels (header, body, continue, merge) and breaks; the selections open
          ,(arr 'lab :u32 (* 4 scopes)) ,(arr 'used :u8 scopes)
          ,(arr 's-merge :u32 +scfg-nesting+) ,(arr 's-alt :u32 +scfg-nesting+) ,(arr 's-used :u8 +scfg-nesting+)
          ,(arr 's-case :u32 +scfg-nesting+) ,(arr 's-tok :u32 +scfg-nesting+) ,(arr 's-ntok :u32 +scfg-nesting+)
          (nsel 0 :type u32)))))

  (defun spvxl-flow-forms (name isa host tilings arrays skip decode bytes gzero)
    "-> (values forms flow): the flow functions of the translator NAME, and
     the indexes of its flow instructions (see the header)"
    (let* ((ctrl (find-control isa nil))
           (npc (and ctrl 'npc))
           (end (spvxl-end-slot isa))
           (stack (core::find-stack isa nil))
           (size (if stack (eval (getf stack :size)) 0))
           (info nil) (conds nil) (targets nil) (gprs nil) (flow nil) (refused nil))
      (declare (ignorable npc))
      (dolist (x tilings)
        (let* ((insn (find-insn isa (car x)))
               (summary (guest-flow isa insn))
               (kind (xlf-flow-p summary (cdr x) 'npc end)))
          (cond ((eq kind :refused) (push (insn-index insn) refused) (push (insn-index insn) flow))
                (kind
                 (destructuring-bind (i c tg) (xlf-flow-clauses name isa host insn summary arrays)
                   (push i info) (push c conds)
                   (when tg (push tg targets)))
                 (push (insn-index insn) flow))
                ((cdr x) (push (xlf-gpr-clause name insn (cdr x)) gprs)))))
      (values
       (xlf-rename
        name
        `((defun xl-info (x index word pc)
            "INDEX's summary into the FL- slots: FL-KIND 0 data, 1 flow, 2 flow that is refused"
            (declare (type xl-xl x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (ignorable word pc))
            (setf (xl-fl-kind x) 0 (xl-fl-trap x) 0 (xl-fl-bc x) 0 (xl-fl-treg x) -1 (xl-fl-pc x) 0 (xl-fl-pk x) 0
                  (xl-fl-pt x) 0 (xl-fl-oc x) 0 (xl-fl-ok x) 0 (xl-fl-ec x) 0)
            (case index
              ,@(reverse info)
              ,@(and refused `((,refused (setf (xl-fl-kind x) 2))))
              (otherwise nil))
            nil)

          (defun xl-target (index word pc regval)
            "INDEX's branch target (a byte address) where its register is REGVAL"
            (declare (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (type u32 regval)
                     (ignorable word pc regval))
            (case index ,@(reverse targets) (otherwise #xFFFFFFFF)))

          (defun xl-cond-emit (x index word pc eff)
            "the id of INDEX's condition of effect EFF (+XLE-BRANCH+ ...), a uint, read at run time"
            (declare (type xl-xl x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (type u8 eff)
                     (ignorable word pc eff))
            (let ((sh (xl-sh x)))
              (declare (type isa.spirv::spv-shader sh) (ignorable sh))
              (case index ,@(reverse conds) (otherwise (xl-fail x ,+spvxl-why-plan+)))))

          (defun xl-gpr-write (index word pc r)
            "the value data instruction INDEX writes to register R where the fields
             decide it; -1 one read at run time, -2 no write of R"
            (declare (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (type u32 r) (ignorable word pc r))
            (case index ,@(reverse gprs) (otherwise -1)))

          (defun xl-combine (g c)
            "a condition C under the guard G (each 1, 0, -1 at run time, -2 no plan)"
            (declare (type s64 g c))
            (cond ((or (= g -2) (= c -2)) -2)
                  ((or (= g 0) (= c 0)) 0)
                  ((and (= g 1) (= c 1)) 1)
                  (t -1)))

          (defun xl-index (addr n)
            "the word at byte address ADDR, or +XLF-NONE+ out of words 0 .. N - 1"
            (declare (type u32 addr n))
            (if (and (= (mod addr ,bytes) 0) (< (floor addr ,bytes) n)) (floor addr ,bytes) ,+xlf-none+))

          ;; ---- the static stack ----

          (defun xl-st-push (x s kind target)
            "the node of S with a token (KIND, TARGET) on top; +XLF-NONE+ past the
             stack's size, +XLF-NONE+ - 1 past the nodes"
            (declare (type xl-xl x) (type u32 s kind target))
            (if (>= (aref (xl-st-depth x) s) ,size)
                ,+xlf-none+
                (let ((found ,+xlf-none+))
                  (declare (type u32 found))
                  (loop for k from 1 below (xl-nst x)
                        do (when (and (= (aref (xl-st-parent x) k) s) (= (aref (xl-st-kind x) k) kind)
                                      (= (aref (xl-st-target x) k) target))
                             (setq found k)))
                  (cond ((/= found ,+xlf-none+) found)
                        ((>= (xl-nst x) ,+xlf-nodes+) ,(- +xlf-none+ 1))
                        (t (let ((k (xl-nst x)))
                             (setf (aref (xl-st-parent x) k) s (aref (xl-st-kind x) k) kind
                                   (aref (xl-st-target x) k) target
                                   (aref (xl-st-depth x) k) (+ (aref (xl-st-depth x) s) 1)
                                   (xl-nst x) (+ k 1))
                             k))))))

          (defun xl-st-find (x s kind)
            "the node of S's nearest token of KIND, or +XLF-NONE+"
            (declare (type xl-xl x) (type u32 s kind))
            (let ((at s) (found ,+xlf-none+))
              (declare (type u32 at found))
              (loop
                (when (or (= at 0) (/= found ,+xlf-none+)) (return))
                (if (= (aref (xl-st-kind x) at) kind) (setq found at) (setq at (aref (xl-st-parent x) at))))
              found))

          (defun xl-enqueue (x i s)
            "word I is reached with stack S: a block starts there, and the walk goes there once"
            (declare (type xl-xl x) (type u32 i s))
            (setf (aref (xl-i-lead x) i) 1)
            (let ((have (aref (xl-i-stack x) i)))
              (cond ((= have 0)
                     (setf (aref (xl-i-stack x) i) (+ s 1)
                           (aref (xl-work x) (xl-nwork x)) i
                           (xl-nwork x) (+ (xl-nwork x) 1)))
                    ((/= have (+ s 1)) (setf (xl-restart x) 1))))
            nil)

          ;; ---- BRX: the register followed back ----

          (defun xl-add-target (x i rv addr n)
            "RV, a value of the register of the BRX at word I, and ADDR, the target it gives"
            (declare (type xl-xl x) (type u32 i rv addr n))
            (let ((first (aref (xl-i-vals x) i)) (have 0))
              (declare (type u32 first) (type u1 have))
              (dotimes (k (aref (xl-i-nvals x) i))
                (when (= (aref (xl-rvals x) (+ first k)) rv) (setq have 1)))
              (cond ((= have 1) nil)
                    ((= (xl-index addr n) ,+xlf-none+) (xl-fail x ,+spvxl-why-brx+))
                    ((or (>= (xl-nvals x) ,+xlf-values+) (>= (aref (xl-i-nvals x) i) ,+xlf-brx-max+))
                     (xl-fail x ,+spvxl-why-room+))
                    (t (setf (aref (xl-vals x) (xl-nvals x)) addr (aref (xl-rvals x) (xl-nvals x)) rv
                             (xl-nvals x) (+ (xl-nvals x) 1)
                             (aref (xl-i-nvals x) i) (+ (aref (xl-i-nvals x) i) 1))))
              nil))

          (defun xl-track (x i index word pc n)
            "the targets of the BRX at word I (INDEX, WORD at PC): its register's values (see the header)"
            (declare (type xl-xl x) (type u32 i n) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
            (let ((r (xl-fl-treg x)) (j i) (known 0) (stop 0))
              (declare (type s32 r) (type u32 j) (type u1 known stop))
              (setf (aref (xl-i-vals x) i) (xl-nvals x) (aref (xl-i-nvals x) i) 0)
              (cond ((< r 0) (setq stop 1))
                    ,@(and gzero `(((= r ,gzero) (xl-add-target x i 0 (xl-target index word pc 0) n) (setq known 1)))))
              (loop
                (when (or (= known 1) (= stop 1) (= j 0) (/= (xl-why x) 0)) (return))
                (setq j (- j 1))
                (let ((pcj (* j ,bytes)))
                  (declare (type u64 pcj))
                  (unless (= (,skip pcj 0) 1)
                    (let* ((w (aref (xl-code x) j)) (op (,decode w)))
                      (declare (type (unsigned-byte 64) w) (type s32 op))
                      (if (< op 0)
                          (setq stop 1)
                          (progn
                            (xl-info x op w pcj)
                            (cond ((= (xl-fl-kind x) 2) (setq stop 1))
                                  ;; a branch, a pop or an end: another block; a push writes no register
                                  ((= (xl-fl-kind x) 1)
                                   (when (or (/= (xl-fl-bc x) 0) (/= (xl-fl-oc x) 0) (/= (xl-fl-ec x) 0)) (setq stop 1)))
                                  (t (let ((v (xl-gpr-write op w pcj (wrap 32 r))) (g (xl-guard-static w)))
                                       (declare (type s64 v g))
                                       (cond ((= v -2) nil)
                                             ((or (= v -1) (= g -2)) (setq stop 1))
                                             ((= g 0) nil)
                                             (t (xl-add-target x i (wrap 32 v) (xl-target index word pc (wrap 32 v)) n)
                                                (when (= g 1) (setq known 1)))))))))))))
              (setf (aref (xl-i-from x) i) j)
              (when (= known 0) (xl-fail x ,+spvxl-why-brx+))
              nil))

          ;; ---- the walk ----

          (defun xl-step (x i s index word pc n)
            "flow instruction INDEX at word I with stack S: its successors -> 1 when it
             runs on into word I + 1 (XL-CUR the stack there)"
            (declare (type xl-xl x) (type u32 i s n) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
            (let* ((g (xl-guard-static word))
                   (pc-c (xl-combine g (xl-fl-pc x))) (oc (xl-combine g (xl-fl-oc x)))
                   (bc (xl-combine g (xl-fl-bc x))) (ec (xl-combine g (xl-fl-ec x)))
                   (dyn (xl-dynamic x)) (cur s) (falls 1))
              (declare (type s64 g pc-c oc bc ec) (type u8 dyn) (type u32 cur) (type u1 falls))
              (setf (xl-cur x) s)
              (cond ((= g -2) (xl-fail x ,+spvxl-why-plan+) 0)
                    ((= g 0) 1)
                    ((= (xl-fl-trap x) 1) (xl-fail x ,+spvxl-why-trap+) 0)
                    ((or (= pc-c -2) (= oc -2) (= bc -2) (= ec -2)) (xl-fail x ,+spvxl-why-plan+) 0)
                    (t
                     ;; a push: a token on the stack, or (dynamic) its target a block
                     (unless (= pc-c 0)
                       (let ((tg (xl-index (xl-fl-pt x) n)))
                         (declare (type u32 tg))
                         (cond ((= tg ,+xlf-none+) (xl-fail x ,+spvxl-why-flow+))
                               ((= dyn 1) (xl-enqueue x tg 0))
                               ((= pc-c -1) (setf (xl-restart x) 1))
                               (t (let ((ns (xl-st-push x cur (xl-fl-pk x) tg)))
                                    (declare (type u32 ns))
                                    (cond ((= ns ,+xlf-none+) (xl-fail x ,+spvxl-why-crs+))
                                          ((= ns ,(- +xlf-none+ 1)) (xl-fail x ,+spvxl-why-room+))
                                          (t (setq cur ns))))))))
                     ;; a pop: to its token's target (static), or the stack's at run time
                     (unless (= oc 0)
                       (setf (aref (xl-i-c x) i) oc (aref (xl-i-eff x) i) ,+xle-pop+)
                       (if (= dyn 1)
                           (setf (aref (xl-i-term x) i) ,+xlt-pop+ (aref (xl-i-a x) i) (xl-fl-ok x))
                           (let ((tk (xl-st-find x cur (xl-fl-ok x))))
                             (declare (type u32 tk))
                             (if (= tk ,+xlf-none+)
                                 (xl-fail x ,+spvxl-why-crs+)
                                 (progn
                                   (xl-enqueue x (aref (xl-st-target x) tk) (aref (xl-st-parent x) tk))
                                   (setf (aref (xl-i-term x) i) (if (= oc 1) ,+xlt-goto+ ,+xlt-cond+)
                                         (aref (xl-i-a x) i) (aref (xl-st-target x) tk))))))
                       (when (= oc 1) (setq falls 0)))
                     ;; a branch: to its target, or (a register's) the targets that its values give
                     (unless (= bc 0)
                       (setf (aref (xl-i-c x) i) bc (aref (xl-i-eff x) i) ,+xle-branch+)
                       (if (= (xl-fl-treg x) -1)
                           (let ((tg (xl-index (xl-target index word pc 0) n)))
                             (declare (type u32 tg))
                             (if (= tg ,+xlf-none+)
                                 (xl-fail x ,+spvxl-why-flow+)
                                 (progn (xl-enqueue x tg cur)
                                        (setf (aref (xl-i-term x) i) (if (= bc 1) ,+xlt-goto+ ,+xlt-cond+)
                                              (aref (xl-i-a x) i) tg))))
                           (progn
                             (xl-track x i index word pc n)
                             (let ((first (aref (xl-i-vals x) i)))
                               (declare (type u32 first))
                               (dotimes (k (aref (xl-i-nvals x) i))
                                 (xl-enqueue x (xl-index (aref (xl-vals x) (+ first k)) n) cur)))
                             (setf (aref (xl-i-term x) i) ,+xlt-switch+)))
                       (when (= bc 1) (setq falls 0)))
                     ;; an end
                     (unless (= ec 0)
                       (setf (aref (xl-i-c x) i) ec (aref (xl-i-eff x) i) ,+xle-end+
                             (aref (xl-i-term x) i) (if (= ec 1) ,+xlt-exit+ ,+xlt-cexit+))
                       (when (= ec 1) (setq falls 0)))
                     ;; a block starts after a branch that may not be taken
                     (when (and (= falls 1) (/= (aref (xl-i-term x) i) ,+xlt-none+) (< (+ i 1) n))
                       (setf (aref (xl-i-lead x) (+ i 1)) 1))
                     (setf (xl-cur x) cur)
                     falls))))

          (defun xl-discover (x n entry)
            "the words that run from ENTRY, each with its stack (see the header)"
            (declare (type xl-xl x) (type u32 n entry))
            (dotimes (i n)
              (setf (aref (xl-i-seen x) i) 0 (aref (xl-i-stack x) i) 0 (aref (xl-i-term x) i) 0
                    (aref (xl-i-lead x) i) 0 (aref (xl-i-nvals x) i) 0 (aref (xl-i-op x) i) -1))
            (setf (xl-nst x) 1 (aref (xl-st-depth x) 0) 0 (aref (xl-st-parent x) 0) 0 (xl-nvals x) 0 (xl-nwork x) 0
                  (xl-restart x) 0)
            (if (>= entry n)
                (xl-fail x ,+spvxl-why-open+)
                (xl-enqueue x entry 0))
            (loop
              (when (or (= (xl-nwork x) 0) (/= (xl-why x) 0) (= (xl-restart x) 1)) (return))
              (setf (xl-nwork x) (- (xl-nwork x) 1))
              (let* ((i (aref (xl-work x) (xl-nwork x))) (s (- (aref (xl-i-stack x) i) 1)) (go 1))
                (declare (type u32 i s) (type u1 go))
                (loop
                  (when (or (= go 0) (/= (xl-why x) 0) (= (xl-restart x) 1)) (return))
                  (setf (aref (xl-i-seen x) i) 1)
                  (let ((pc (* i ,bytes)) (next 1))
                    (declare (type u64 pc) (type u1 next))
                    (setf (xl-pc x) i (xl-op x) -1)
                    (unless (= (,skip pc 0) 1)
                      (let* ((word (aref (xl-code x) i)) (index (,decode word)))
                        (declare (type (unsigned-byte 64) word) (type s32 index))
                        (setf (xl-op x) index (aref (xl-i-op x) i) index)
                        (if (< index 0)
                            (progn (xl-fail x ,+spvxl-why-encoding+) (setq next 0))
                            (progn
                              (xl-info x index word pc)
                              (cond ((= (xl-fl-kind x) 0) nil)
                                    ((= (xl-fl-kind x) 2) (xl-fail x ,+spvxl-why-flow+) (setq next 0))
                                    (t (setq next (xl-step x i s index word pc n) s (xl-cur x))))))))
                    (cond ((or (= next 0) (/= (xl-why x) 0)) (setq go 0))
                          ((>= (+ i 1) n) (xl-fail x ,+spvxl-why-open+) (setq go 0))
                          (t (let ((have (aref (xl-i-stack x) (+ i 1))))
                               (cond ((= have 0) (setf (aref (xl-i-stack x) (+ i 1)) (+ s 1)) (setq i (+ i 1)))
                                     ((= have (+ s 1)) (setq go 0))
                                     (t (setf (xl-restart x) 1) (setq go 0))))))))))
            nil)

          ;; ---- the blocks ----

          (defun xl-blocks (x n entry)
            "the blocks of the words seen, numbered from ENTRY's, into the graph (see the header)"
            (declare (type xl-xl x) (type u32 n entry))
            (let ((nb 1) (g (xl-g x)))
              (declare (type u32 nb) (type scfg g))
              ;; a BRX's register was followed back to a write: no other way into its block in between
              (dotimes (i n)
                (when (and (= (aref (xl-i-seen x) i) 1) (= (aref (xl-i-term x) i) ,+xlt-switch+))
                  (loop for k from (+ (aref (xl-i-from x) i) 1) to i
                        do (when (= (aref (xl-i-lead x) k) 1) (xl-fail x ,+spvxl-why-brx+)))))
              (setf (aref (xl-i-lead x) entry) 1 (aref (xl-i-block x) entry) 0)
              (dotimes (i n)
                (when (and (= (aref (xl-i-lead x) i) 1) (= (aref (xl-i-seen x) i) 1) (/= i entry))
                  (if (>= nb (- +scfg-blocks+ 1))
                      (xl-fail x ,+spvxl-why-room+)
                      (progn (setf (aref (xl-i-block x) i) nb) (setq nb (+ nb 1))))))
              (when (= (xl-why x) 0)
                ;; each block's words: to an instruction that ends it, or to the next block
                (dotimes (i n)
                  (when (and (= (aref (xl-i-lead x) i) 1) (= (aref (xl-i-seen x) i) 1))
                    (let ((b (aref (xl-i-block x) i)) (j i))
                      (declare (type u32 b j))
                      (loop
                        (when (or (/= (aref (xl-i-term x) j) ,+xlt-none+) (>= (+ j 1) n)
                                  (= (aref (xl-i-seen x) (+ j 1)) 0) (= (aref (xl-i-lead x) (+ j 1)) 1))
                          (return))
                        (setq j (+ j 1)))
                      (setf (aref (xl-b-start x) b) i (aref (xl-b-end x) b) j)
                      (dotimes (k (+ (- j i) 1)) (setf (aref (xl-i-block x) (+ i k)) b)))))
                (setf (xl-nblocks x) (+ nb 1) (xl-exitb x) nb)
                ;; the graph
                (scfg-begin g (+ nb 1))
                (dotimes (b nb)
                  (let* ((e (aref (xl-b-end x) b)) (tm (aref (xl-i-term x) e))
                         (next (if (< (+ e 1) n) (aref (xl-i-block x) (+ e 1)) 0)))
                    (declare (type u32 e next) (type u8 tm))
                    (cond ((= tm ,+xlt-none+) (scfg-block g b +scfg-fall+ next 0))
                          ((= tm ,+xlt-goto+) (scfg-block g b +scfg-goto+ (aref (xl-i-block x) (aref (xl-i-a x) e)) 0))
                          ((= tm ,+xlt-cond+)
                           (scfg-block g b +scfg-cond+ (aref (xl-i-block x) (aref (xl-i-a x) e)) next))
                          ((= tm ,+xlt-cexit+) (scfg-block g b +scfg-cond+ nb next))
                          ((= tm ,+xlt-switch+)
                           (scfg-block g b +scfg-switch+ 0 0)
                           (let ((first (aref (xl-i-vals x) e)))
                             (declare (type u32 first))
                             (dotimes (k (aref (xl-i-nvals x) e))
                               (scfg-case g b (aref (xl-i-block x) (xl-index (aref (xl-vals x) (+ first k)) n)))))
                           (unless (= (aref (xl-i-c x) e) 1) (scfg-case g b next)))
                          ;; a pop at run time: the graph is not structured (dynamic stack)
                          ((= tm ,+xlt-pop+) (scfg-block g b +scfg-exit+ 0 0))
                          (t (scfg-block g b +scfg-exit+ 0 0)))))
                (scfg-block g nb +scfg-exit+ 0 0))
              nil))

          ;; ---- a block's code ----

          (defun xl-bool (x u)
            "the bool of the uint id U, not 0"
            (declare (type xl-xl x) (type u32 u))
            (let ((sh (xl-sh x)))
              (isa.spirv:spv-op (isa.spirv::sps-m sh) OpINotEqual (isa.spirv::sps-t-bool sh) :new u (isa.spirv::sps-u32 sh 0))))

          (defun xl-cond-id (x index word pc eff c)
            "the id of the bool: INDEX's guard and its condition of EFF (C its static value)"
            (declare (type xl-xl x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc) (type u8 eff)
                     (type s64 c))
            (let* ((sh (xl-sh x)) (m (isa.spirv::sps-m sh))
                   (gb (if (= (xl-guard-static word) -1) (xl-bool x (xl-guard-emit x word)) 0))
                   (cb (if (= c -1) (xl-bool x (xl-cond-emit x index word pc eff)) 0)))
              (declare (type u32 gb cb))
              (cond ((and (/= gb 0) (/= cb 0)) (isa.spirv:spv-op m OpLogicalAnd (isa.spirv::sps-t-bool sh) :new gb cb))
                    ((/= gb 0) gb)
                    ((/= cb 0) cb)
                    (t (isa.spirv::sps-const sh 4 1)))))

          (defun xl-select (x c a b)
            "the uint id C ? A : B"
            (declare (type xl-xl x) (type u32 c a b))
            (let ((sh (xl-sh x)))
              (isa.spirv:spv-op (isa.spirv::sps-m sh) OpSelect (isa.spirv::sps-t-u32 sh) :new c a b)))

          (defun xl-dvar (x k kind)
            "the Private variable of the dynamic stack's token K: KIND 0 its kind, 1 its target"
            (declare (type xl-xl x) (type u32 k) (type u1 kind))
            (if (= kind 0)
                (progn (when (= (aref (xl-dkind x) k) 0) (setf (aref (xl-dkind x) k) (xl-var x)))
                       (aref (xl-dkind x) k))
                (progn (when (= (aref (xl-dtarget x) k) 0) (setf (aref (xl-dtarget x) k) (xl-var x)))
                       (aref (xl-dtarget x) k))))

          (defun xl-load (x var)
            (declare (type xl-xl x) (type u32 var))
            (let ((sh (xl-sh x)))
              (isa.spirv:spv-op (isa.spirv::sps-m sh) OpLoad (isa.spirv::sps-t-u32 sh) :new var)))

          (defun xl-store (x var v)
            (declare (type xl-xl x) (type u32 var v))
            (isa.spirv:spv-op (isa.spirv::sps-m (xl-sh x)) OpStore var v)
            nil)

          (defun xl-dyn-push (x c kind target)
            "a token (KIND, TARGET block) on the dynamic stack where the bool C holds
             (0: always); past its size it is dropped"
            (declare (type xl-xl x) (type u32 c kind target))
            (let* ((sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (tb (isa.spirv::sps-t-bool sh))
                   (d (xl-load x (xl-depth x))))
              (declare (type u32 d))
              (dotimes (k ,size)
                (let* ((at (isa.spirv:spv-op m OpIEqual tb :new d (isa.spirv::sps-u32 sh k)))
                       (hit (if (= c 0) at (isa.spirv:spv-op m OpLogicalAnd tb :new at c))))
                  (declare (type u32 at hit))
                  (xl-store x (xl-dvar x k 0) (xl-select x hit (isa.spirv::sps-u32 sh kind) (xl-load x (xl-dvar x k 0))))
                  (xl-store x (xl-dvar x k 1) (xl-select x hit (isa.spirv::sps-u32 sh target) (xl-load x (xl-dvar x k 1))))))
              (let* ((room (isa.spirv:spv-op m OpULessThan tb :new d (isa.spirv::sps-u32 sh ,size)))
                     (ok (if (= c 0) room (isa.spirv:spv-op m OpLogicalAnd tb :new room c))))
                (xl-store x (xl-depth x)
                          (xl-select x ok (isa.spirv:spv-op m OpIAdd (isa.spirv::sps-t-u32 sh) :new d (isa.spirv::sps-u32 sh 1)) d)))
              nil))

          (defun xl-dyn-pop (x c kind next)
            "the id of the block after a pop of KIND where the bool C holds (0:
             always), NEXT where it does not: the nearest token's target, the
             tokens from it dropped; with none the lane ends"
            (declare (type xl-xl x) (type u32 c kind next))
            (let* ((sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (tb (isa.spirv::sps-t-bool sh))
                   (d (xl-load x (xl-depth x))) (at d) (found (isa.spirv::sps-const sh 4 0))
                   (tg (isa.spirv::sps-u32 sh (xl-exitb x))))
              (declare (type u32 d at found tg))
              (dotimes (k ,size)
                (let* ((below (isa.spirv:spv-op m OpULessThan tb :new (isa.spirv::sps-u32 sh k) d))
                       (same (isa.spirv:spv-op m OpIEqual tb :new (xl-load x (xl-dvar x k 0)) (isa.spirv::sps-u32 sh kind)))
                       (hit (isa.spirv:spv-op m OpLogicalAnd tb :new below same)))
                  (declare (type u32 below same hit))
                  (setq at (xl-select x hit (isa.spirv::sps-u32 sh k) at)
                        tg (xl-select x hit (xl-load x (xl-dvar x k 1)) tg)
                        found (isa.spirv:spv-op m OpLogicalOr tb :new found hit))))
              (let ((upd (if (= c 0) found (isa.spirv:spv-op m OpLogicalAnd tb :new found c))))
                (xl-store x (xl-depth x) (xl-select x upd at d)))
              (if (= c 0) tg (xl-select x c tg (isa.spirv::sps-u32 sh next)))))

          (defun xl-return (x)
            "the lane ends: the body function returns (main then calls fini)"
            (declare (type xl-xl x))
            (let ((sh (xl-sh x)))
              (isa.spirv:spv-op (isa.spirv::sps-m sh) OpReturn)
              (setf (isa.spirv::sps-closed sh) 1)
              nil))

          (defun xl-other (x e)
            "a value of the register of the BRX at word E that none of its targets has:
             the case of the word after it, where its condition does not hold"
            (declare (type xl-xl x) (type u32 e))
            (let ((v 0) (first (aref (xl-i-vals x) e)) (clash 1))
              (declare (type u32 v first) (type u1 clash))
              (loop
                (when (= clash 0) (return))
                (setq clash 0)
                (dotimes (k (aref (xl-i-nvals x) e))
                  (when (= (aref (xl-rvals x) (+ first k)) v) (setq clash 1)))
                (when (= clash 1) (setq v (+ v 1))))
              v))

          (defun xl-emit-block (x b n)
            "block B's code, then the ids of its condition (XL-CND) or switch selector (XL-SEL); an exit returns"
            (declare (type xl-xl x) (type u32 b n))
            (if (= b (xl-exitb x))
                (xl-return x)
                (let ((e (aref (xl-b-end x) b)))
                  (declare (type u32 e))
                  (loop for i from (aref (xl-b-start x) b) to e
                        do (let ((pc (* i ,bytes)))
                             (declare (type u64 pc))
                             (setf (xl-pc x) i (xl-op x) (aref (xl-i-op x) i))
                             (unless (= (,skip pc 0) 1)
                               (let ((word (aref (xl-code x) i)) (index (aref (xl-i-op x) i)))
                                 (declare (type (unsigned-byte 64) word) (type s32 index))
                                 (xl-info x index word pc)
                                 (if (= (xl-fl-kind x) 0)
                                     (xl-insn x index word pc)
                                     ;; a push at run time (a dynamic stack): its target's block
                                     (let ((c (xl-combine (xl-guard-static word) (xl-fl-pc x))))
                                       (declare (type s64 c))
                                       (when (and (= (xl-dynamic x) 1) (/= c 0))
                                         (xl-dyn-push x (if (= c 1) 0 (xl-cond-id x index word pc ,+xle-push+ (xl-fl-pc x)))
                                                      (xl-fl-pk x)
                                                      (aref (xl-i-block x) (xl-index (xl-fl-pt x) n))))))))))
                  ;; the branch that ends the block
                  (let ((tm (aref (xl-i-term x) e)) (pc (* e ,bytes)) (word (aref (xl-code x) e))
                        (index (aref (xl-i-op x) e)))
                    (declare (type u8 tm) (type u64 pc) (type (unsigned-byte 64) word) (type s32 index))
                    (unless (= tm ,+xlt-none+) (xl-info x index word pc))
                    (let ((raw (case (aref (xl-i-eff x) e)
                                 (,+xle-branch+ (xl-fl-bc x)) (,+xle-pop+ (xl-fl-oc x)) (otherwise (xl-fl-ec x)))))
                      (declare (type s64 raw))
                      (cond ((= tm ,+xlt-exit+) (xl-return x))
                            ((or (= tm ,+xlt-cond+) (= tm ,+xlt-cexit+) (and (= tm ,+xlt-pop+) (/= (aref (xl-i-c x) e) 1)))
                             (setf (xl-cnd x) (xl-cond-id x index word pc (aref (xl-i-eff x) e) raw)))
                            ((= tm ,+xlt-switch+)
                             ;; the register that the target reads: each value a case
                             (let ((sel (xl-gpr-load x (wrap 32 (xl-fl-treg x)))))
                               (declare (type u32 sel))
                               (unless (= (aref (xl-i-c x) e) 1)
                                 (setq sel (xl-select x (xl-cond-id x index word pc ,+xle-branch+ raw) sel
                                                      (isa.spirv::sps-u32 (xl-sh x) (xl-other x e)))))
                               (setf (xl-sel x) sel)))
                            (t nil))))
                  nil)))

          ;; ---- the structured emission (ScarletNX's shader_structure_step) ----

          (defun xl-ensure-open (x)
            "a block for code that nothing reaches, where the last one ended"
            (declare (type xl-xl x))
            (let ((sh (xl-sh x)))
              (when (= (isa.spirv::sps-closed sh) 1)
                (isa.spirv::sps-label sh (isa.spirv::spv-id (isa.spirv::sps-m sh))))
              nil))

          (defun xl-break (x s)
            "to scope S's merge"
            (declare (type xl-xl x) (type u32 s))
            (setf (aref (xl-used x) s) 1)
            (isa.spirv::sps-branch (xl-sh x) (aref (xl-lab x) (+ (* 4 s) 3)))
            nil)

          (defun xl-unreachable (x)
            (declare (type xl-xl x))
            (let ((sh (xl-sh x)))
              (isa.spirv:spv-op (isa.spirv::sps-m sh) OpUnreachable)
              (setf (isa.spirv::sps-closed sh) 1)
              nil))

          (defun xl-pending (x s)
            "at scope S's merge: a pending exit goes on to the parent scope (left by
             its merge, or repeated when it is the exit's loop); else the code after"
            (declare (type xl-xl x) (type u32 s))
            (let* ((g (xl-g x)) (sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (tb (isa.spirv::sps-t-bool sh))
                   (parent (- (aref (scfg-sc-parent g) s) 1))
                   (arrive (aref (scfg-sc-arrive g) s)) (beyond (aref (scfg-sc-beyond g) s))
                   (tv (xl-load x (xl-flag x)))
                   (go (isa.spirv::spv-id m)) (pending (isa.spirv::spv-id m))
                   (here (isa.spirv::sps-u32 sh (+ parent 1)))
                   (zero (isa.spirv::sps-u32 sh 0)))
              (declare (type u32 parent tv go pending here zero) (type u8 arrive beyond))
              (isa.spirv::sps-if sh (isa.spirv:spv-op m OpINotEqual tb :new tv zero) pending go go)
              (isa.spirv::sps-label sh pending)
              (cond ((= (aref (scfg-sc-loop g) parent) 0)
                     (cond ((and (= arrive 1) (= beyond 1))
                            (xl-store x (xl-flag x)
                                      (xl-select x (isa.spirv:spv-op m OpIEqual tb :new tv here) zero tv)))
                           ((= arrive 1) (xl-store x (xl-flag x) zero)))
                     (xl-break x parent))
                    ((and (= arrive 1) (= beyond 1))
                     (let ((again (isa.spirv::spv-id m)) (out (isa.spirv::spv-id m)) (merge (isa.spirv::spv-id m)))
                       (isa.spirv::sps-if sh (isa.spirv:spv-op m OpIEqual tb :new tv here) again out merge)
                       (isa.spirv::sps-label sh again)
                       (xl-store x (xl-flag x) zero)
                       (isa.spirv::sps-branch sh (aref (xl-lab x) (+ (* 4 parent) 2)))
                       (isa.spirv::sps-label sh out)
                       (xl-break x parent)
                       (isa.spirv::sps-label sh merge)
                       (xl-unreachable x)))
                    ((= arrive 1)
                     (xl-store x (xl-flag x) zero)
                     (isa.spirv::sps-branch sh (aref (xl-lab x) (+ (* 4 parent) 2))))
                    (t (xl-break x parent)))
              (isa.spirv::sps-label sh go)
              nil))

          (defun xl-sel-close (x)
            "the open selection's end: to its merge from an arm still open"
            (declare (type xl-xl x))
            (let ((top (- (xl-nsel x) 1)) (sh (xl-sh x)))
              (declare (type u32 top))
              (when (= (isa.spirv::sps-closed sh) 0)
                (setf (aref (xl-s-used x) top) 1)
                (isa.spirv::sps-branch sh (aref (xl-s-merge x) top)))
              nil))

          (defun xl-switch (x n)
            "the OpSwitch on XL-SEL for the switch token before, a literal for each
             target of the BRX that ends the last body, its case's label"
            (declare (type xl-xl x) (type u32 n))
            (let* ((g (xl-g x)) (sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (top (- (xl-nsel x) 1))
                   (e (aref (xl-b-end x) (xl-lastb x))) (first (aref (xl-i-vals x) e))
                   (at (isa.spirv::spv-open m :code OpSwitch)))
              (declare (type u32 top e first at))
              (isa.spirv::spv-put m :code (xl-sel x))
              (isa.spirv::spv-put m :code (aref (xl-s-alt x) top))
              (dotimes (k (+ (aref (xl-i-nvals x) e) (if (= (aref (xl-i-c x) e) 1) 0 1)))
                (let* ((in (< k (aref (xl-i-nvals x) e)))
                       (addr (if in (aref (xl-vals x) (+ first k)) (wrap 32 (* (+ e 1) ,bytes))))
                       (rv (if in (aref (xl-rvals x) (+ first k)) (xl-other x e)))
                       (b (aref (xl-i-block x) (xl-index addr n)))
                       (label 0))
                  (declare (type u32 addr rv b label))
                  ;; the case of B: its token, among this switch's
                  (dotimes (j (aref (xl-s-ntok x) top))
                    (let ((tk (+ (aref (xl-s-tok x) top) j)))
                      (declare (type u32 tk))
                      (when (and (= (aref (scfg-tok-kind g) tk) +sct-case+) (= (aref (scfg-tok-b g) tk) b)
                                 (= label 0))
                        (setq label (+ (aref (xl-s-case x) top) (aref (scfg-tok-a g) tk))))))
                  (when (= label 0) (xl-fail x ,+spvxl-why-flow+))
                  (isa.spirv::spv-put m :code rv)
                  (isa.spirv::spv-put m :code label)))
              (isa.spirv::spv-close m :code at)
              (setf (isa.spirv::sps-closed sh) 1)
              nil))

          (defun xl-struct-emit (x n)
            "the graph's tokens as SPIR-V constructs (see the header)"
            (declare (type xl-xl x) (type u32 n))
            (let* ((g (xl-g x)) (sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (k 0) (nt (scfg-ntokens g)))
              (declare (type u32 k nt))
              (setf (xl-nsel x) 0)
              (when (= (scfg-uses-flag g) 1) (setf (xl-flag x) (xl-var x)))
              (loop
                (when (or (>= k nt) (/= (xl-why x) 0)) (return))
                (let ((kind (aref (scfg-tok-kind g) k)) (a (aref (scfg-tok-a g) k)) (b (aref (scfg-tok-b g) k)))
                  (declare (type u8 kind) (type u32 a b))
                  (setq k (+ k 1))
                  (cond
                    ((= kind +sct-body+) (xl-ensure-open x) (setf (xl-lastb x) a) (xl-emit-block x a n))
                    ((= kind +sct-returned+) nil)
                    ((= kind +sct-end+) (xl-ensure-open x) (xl-return x))
                    ((or (= kind +sct-open-block+) (= kind +sct-open-loop+))
                     (dotimes (j 4) (setf (aref (xl-lab x) (+ (* 4 a) j)) (isa.spirv::spv-id m)))
                     (setf (aref (xl-used x) a) 0)
                     (when (= (isa.spirv::sps-closed sh) 0) (isa.spirv::sps-branch sh (aref (xl-lab x) (* 4 a))))
                     (isa.spirv::sps-label sh (aref (xl-lab x) (* 4 a)))
                     (isa.spirv:spv-op m OpLoopMerge (aref (xl-lab x) (+ (* 4 a) 3)) (aref (xl-lab x) (+ (* 4 a) 2)) 'None)
                     (isa.spirv::sps-branch sh (aref (xl-lab x) (+ (* 4 a) 1)))
                     (isa.spirv::sps-label sh (aref (xl-lab x) (+ (* 4 a) 1))))
                    ((= kind +sct-close+)
                     (when (= (isa.spirv::sps-closed sh) 0) (xl-break x a))
                     ;; a block scope's continue target is never reached: the loop it would repeat runs once
                     (isa.spirv::sps-label sh (aref (xl-lab x) (+ (* 4 a) 2)))
                     (isa.spirv::sps-branch sh (aref (xl-lab x) (* 4 a)))
                     (isa.spirv::sps-label sh (aref (xl-lab x) (+ (* 4 a) 3)))
                     (cond ((= (aref (xl-used x) a) 0) (xl-unreachable x))
                           ((= (aref (scfg-sc-check g) a) 1) (xl-pending x a))
                           (t nil)))
                    ((or (= kind +sct-if+) (= kind +sct-switch+))
                     (xl-ensure-open x)
                     (when (>= (xl-nsel x) +scfg-nesting+) (xl-fail x ,+spvxl-why-room+))
                     (when (= (xl-why x) 0)
                       (let ((top (xl-nsel x)))
                         (declare (type u32 top))
                         (setf (xl-nsel x) (+ top 1)
                               (aref (xl-s-merge x) top) (isa.spirv::spv-id m)
                               (aref (xl-s-alt x) top) (isa.spirv::spv-id m)
                               (aref (xl-s-used x) top) 0)
                         (if (= kind +sct-if+)
                             (let ((then (isa.spirv::spv-id m)))
                               (isa.spirv::sps-if sh (xl-cnd x) then (aref (xl-s-alt x) top) (aref (xl-s-merge x) top))
                               (isa.spirv::sps-label sh then))
                             ;; the cases' labels from the next id; the tokens up to the switch's end
                             (let ((depth 0) (j k) (stop 0))
                               (declare (type u32 depth j) (type u1 stop))
                               (setf (aref (xl-s-case x) top) (isa.spirv::spv-id m))
                               (loop for c from 1 below a do (isa.spirv::spv-id m))
                               (loop
                                 (when (or (= stop 1) (>= j nt)) (return))
                                 (let ((kd (aref (scfg-tok-kind g) j)))
                                   (cond ((= kd +sct-switch+) (setq depth (+ depth 1)))
                                         ((and (= kd +sct-endswitch+) (= depth 0)) (setq stop 1))
                                         ((= kd +sct-endswitch+) (setq depth (- depth 1)))
                                         (t nil)))
                                 (when (= stop 0) (setq j (+ j 1))))
                               (setf (aref (xl-s-tok x) top) k (aref (xl-s-ntok x) top) (- j k))
                               (isa.spirv:spv-op m OpSelectionMerge (aref (xl-s-merge x) top) 'None)
                               (xl-switch x n))))))
                    ((or (= kind +sct-else+) (= kind +sct-case+) (= kind +sct-default+))
                     (let ((top (- (xl-nsel x) 1)))
                       (declare (type u32 top))
                       (xl-sel-close x)
                       (isa.spirv::sps-label sh (if (= kind +sct-case+)
                                                    (+ (aref (xl-s-case x) top) a)
                                                    (aref (xl-s-alt x) top)))))
                    ((or (= kind +sct-endif+) (= kind +sct-endswitch+))
                     (let ((top (- (xl-nsel x) 1)))
                       (declare (type u32 top))
                       (xl-sel-close x)
                       (isa.spirv::sps-label sh (aref (xl-s-merge x) top))
                       (when (= (aref (xl-s-used x) top) 0) (xl-unreachable x))
                       (setf (xl-nsel x) top)))
                    ((= kind +sct-break+)
                     (xl-ensure-open x)
                     (unless (= b 0) (xl-store x (xl-flag x) (isa.spirv::sps-u32 sh b)))
                     (xl-break x a))
                    ((= kind +sct-continue+)
                     (xl-ensure-open x)
                     (isa.spirv::sps-branch sh (aref (xl-lab x) (+ (* 4 a) 2))))
                    (t nil))))
              nil))

          ;; ---- the fallback: a loop around a switch on the block's number ----

          (defun xl-fallback-next (x b n)
            "the id of the number of the block after B (its code written)"
            (declare (type xl-xl x) (type u32 b n))
            (let* ((sh (xl-sh x)) (m (isa.spirv::sps-m sh)) (e (aref (xl-b-end x) b)) (tm (aref (xl-i-term x) e))
                   (next (if (< (+ e 1) n) (aref (xl-i-block x) (+ e 1)) 0)))
              (declare (type u32 e next) (type u8 tm))
              (cond ((= tm ,+xlt-none+) (isa.spirv::sps-u32 sh next))
                    ((= tm ,+xlt-goto+) (isa.spirv::sps-u32 sh (aref (xl-i-block x) (aref (xl-i-a x) e))))
                    ((= tm ,+xlt-cond+)
                     (xl-select x (xl-cnd x) (isa.spirv::sps-u32 sh (aref (xl-i-block x) (aref (xl-i-a x) e)))
                                (isa.spirv::sps-u32 sh next)))
                    ((= tm ,+xlt-cexit+)
                     (xl-select x (xl-cnd x) (isa.spirv::sps-u32 sh (xl-exitb x)) (isa.spirv::sps-u32 sh next)))
                    ((= tm ,+xlt-pop+)
                     (xl-dyn-pop x (if (= (aref (xl-i-c x) e) 1) 0 (xl-cnd x)) (aref (xl-i-a x) e) next))
                    ((= tm ,+xlt-switch+)
                     ;; the block of the value that the selector equals; the last, where none does
                     (let ((first (aref (xl-i-vals x) e)) (out (isa.spirv::sps-u32 sh next)))
                       (declare (type u32 first out))
                       (dotimes (k (aref (xl-i-nvals x) e))
                         (let ((addr (aref (xl-vals x) (+ first k))) (rv (aref (xl-rvals x) (+ first k))))
                           (declare (type u32 addr rv))
                           (setq out (xl-select x (isa.spirv:spv-op m OpIEqual (isa.spirv::sps-t-bool sh) :new (xl-sel x)
                                                                    (isa.spirv::sps-u32 sh rv))
                                                (isa.spirv::sps-u32 sh (aref (xl-i-block x) (xl-index addr n)))
                                                out))))
                       out))
                    (t (isa.spirv::sps-u32 sh (xl-exitb x))))))

          (defun xl-fallback-emit (x n)
            "the blocks as cases of a switch on a Private block number, in a loop (see the header)"
            (declare (type xl-xl x) (type u32 n))
            (let* ((sh (xl-sh x)) (m (isa.spirv::sps-m sh))
                   (header (isa.spirv::spv-id m)) (body (isa.spirv::spv-id m)) (cont (isa.spirv::spv-id m))
                   (merge (isa.spirv::spv-id m)) (smerge (isa.spirv::spv-id m)) (base (isa.spirv::spv-id m)))
              (declare (type u32 header body cont merge smerge base))
              (dotimes (b (- (xl-nblocks x) 1)) (isa.spirv::spv-id m))
              (setf (xl-blk x) (xl-var x))
              (when (= (xl-dynamic x) 1) (setf (xl-depth x) (xl-var x)))
              (isa.spirv::sps-branch sh header)
              (isa.spirv::sps-label sh header)
              (isa.spirv:spv-op m OpLoopMerge merge cont 'None)
              (isa.spirv::sps-branch sh body)
              (isa.spirv::sps-label sh body)
              (let ((v (xl-load x (xl-blk x))))
                (isa.spirv:spv-op m OpSelectionMerge smerge 'None)
                (let ((at (isa.spirv::spv-open m :code OpSwitch)))
                  (isa.spirv::spv-put m :code v)
                  (isa.spirv::spv-put m :code smerge)
                  (dotimes (b (xl-nblocks x))
                    (isa.spirv::spv-put m :code b)
                    (isa.spirv::spv-put m :code (+ base b)))
                  (isa.spirv::spv-close m :code at)))
              (dotimes (b (xl-nblocks x))
                (when (= (xl-why x) 0)
                  (isa.spirv::sps-label sh (+ base b))
                  (xl-emit-block x b n)
                  (when (= (isa.spirv::sps-closed sh) 0)
                    (xl-store x (xl-blk x) (xl-fallback-next x b n))
                    (isa.spirv::sps-branch sh smerge))))
              (isa.spirv::sps-label sh smerge)
              (isa.spirv::sps-branch sh cont)
              (isa.spirv::sps-label sh cont)
              (isa.spirv::sps-branch sh header)
              (isa.spirv::sps-label sh merge)
              (xl-unreachable x)
              nil))

          (defun xl-flow (x n entry)
            "words ENTRY .. N - 1 into the body function: the walk, the blocks, then
             the structure or the fallback (see the header)"
            (declare (type xl-xl x) (type u32 n entry))
            (setf (xl-dynamic x) 0 (xl-fallback x) 0 (xl-flag x) 0 (xl-blk x) 0 (xl-depth x) 0 (xl-cnd x) 0 (xl-sel x) 0)
            (dotimes (k ,(max size 1)) (setf (aref (xl-dkind x) k) 0 (aref (xl-dtarget x) k) 0))
            (xl-discover x n entry)
            (when (and (= (xl-why x) 0) (= (xl-restart x) 1))
              (setf (xl-dynamic x) 1)
              (xl-discover x n entry))
            (when (= (xl-why x) 0) (xl-blocks x n entry))
            (when (= (xl-why x) 0)
              (if (and (= (xl-dynamic x) 0) (= (scfg-structure (xl-g x)) 1))
                  (xl-struct-emit x n)
                  (progn (setf (xl-fallback x) (if (= (xl-dynamic x) 1) ,+xlf-dynamic+ (scfg-why (xl-g x)))
                               (xl-nfallback x) (+ (xl-nfallback x) 1))
                         (xl-fallback-emit x n))))
            nil)))
       flow))))
