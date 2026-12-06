;;;; spvxl.lisp - the generated run-time translator of a shader ISA onto SPIR-V: fetch, decode, plans, guards, module.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Step 9's gap G3. A guest whose invocation is one lane (SM53) is
;;;; translated at run time by code that this file generates from the ISA's
;;;; description and a host table, with no pair code:
;;;;
;;;;   (define-spv-translator sm53xl :isa isa.sm53::sm53
;;;;     :hosts (:spv-float-flush :spv-float)
;;;;     :decode isa.sm53::sm53-decode :guard isa.sm53::sm53-guard
;;;;     :skip isa.sm53::sm53-sched-p
;;;;     :arrays ((isa.sm53:*sm53-cb* :bank-words 16384 :set 1))
;;;;     :names (...))
;;;;
;;;; At build time the macro takes, for each instruction of NAMES, the
;;;; variants that the generic front and the cover give on the host table
;;;; (front.lisp, GUEST-SEARCH; spv.lisp, :spv-scalar), and the plan of the
;;;; ISA's guard (GUARD, a macro of the instruction word: 1 where the word
;;;; runs), covered the same way. It makes, named from NAME:
;;;;
;;;;   NAME-XL                    the translator's state (MAKE-NAME-XL):
;;;;                              the shade builder (isa/spirv/shade.lisp),
;;;;                              the module's words, the program's words
;;;;                              (NAME-CODE), why it failed
;;;;   (NAME-translate x n entry harness)
;;;;                              words ENTRY .. N - 1 of NAME-CODE ->
;;;;                              the module's word count in NAME-WORDS, 0
;;;;                              when it failed (NAME-WHY, NAME-FAIL-PC,
;;;;                              NAME-FAIL-OP say why)
;;;;
;;;; The walk. From ENTRY each word is fetched; a word that SKIP (a macro of
;;;; its byte address and the address of NAME-CODE's first word, 0) names is
;;;; passed over (SM53's scheduling words). DECODE gives the instruction's number. Its guard's
;;;; plan is written first: a guard that the fields decide (PT) is no code,
;;;; a guard that is never true drops the instruction, and one read at run
;;;; time (a predicate of PR) opens a selection around the instruction. The
;;;; first variant whose field tests hold is written. A word with no
;;;; encoding, an instruction with no plan, or a variant whose static
;;;; choice has no plan for these fields is refused.
;;;;
;;;; A variant's plan. Its writes' plans are made one graph of steps at
;;;; build time (a value two writes read is one step). The graph is rows of
;;;; one step table (NAME's *STEPS*), so the generated code holds only the
;;;; static tests and the leaves: each step of an operation would otherwise
;;;; be code in each variant, and the lowered C of SM53 was 105 MB. The
;;;; static tests (fields) are evaluated first; NAME-LIVENESS marks a step
;;;; live when a write reads it on the path that the tests choose; the live
;;;; leaves are written, then NAME-RUN writes the live operations in order
;;;; (NAME-STEP-OP, one case for each distinct operation). Every write's value is
;;;; computed before a write is stored, so no write changes what another
;;;; reads. The leaves:
;;;;
;;;;   a constant, a field's form  an OpConstant (uint, or bool)
;;;;   (:reg f)                    OpLoad of the register's Private uint
;;;;                               variable, made on first use (the file's
;;;;                               :zero register reads 0, its writes are
;;;;                               dropped)
;;;;   (:slot s)                   OpLoad of the slot's Private variable
;;;;   (aref *array* i)            a word of a declared array (ARRAYS): bank
;;;;                               i / BANK-WORDS is a Uniform block of
;;;;                               uvec4s in descriptor set SET, binding the
;;;;                               bank; a word at UNIFORM-RANGE bytes or
;;;;                               past it is refused (default 16384, the
;;;;                               maxUniformBufferRange that Vulkan 1.0
;;;;                               requires of each device: the spec's
;;;;                               table of required limits, and
;;;;                               src/isa/vk/gen/limits.lisp)
;;;;
;;;; The targets: (:gpr f) and (:slot s w) are stores of their variables. A
;;;; store to memory is refused (step 9h). An instruction that branches,
;;;; pushes or pops the control stack, or writes the register of :role :end
;;;; (SM53's DONE, at EXIT) is control flow: spvxlf.lisp makes its
;;;; functions from its summary, and the walk there writes the program as
;;;; blocks in structured constructs (step 9d).
;;;;
;;;; The module (the state of each invocation): the registers and slots are
;;;; Private uint variables. main calls the program's function between an
;;;; init and a fini function, written after the walk, when it is known
;;;; which variables exist. HARNESS 1 (the tests): a compute shader of 64
;;;; invocations a workgroup on a storage buffer (set 2, binding 0) of
;;;; 256 uints for each invocation g: init reads registers 0 .. R - 1 from
;;;; words 256 g + r and the slots from the words after them (R = 128 less
;;;; the slots), fini writes the same at 256 g + 128 + r, as tests/isel/
;;;; gpurun.c reads them. HARNESS 0: the variables start at 0 and nothing is
;;;; read or written; the stage's interface (SHADE-IFACE from the SPH) is
;;;; step 9f's.
;;;;
;;;; The reasons a translation is refused (NAME-WHY): +SPVXL-WHY-ENCODING+
;;;; a word no encoding matches; +SPVXL-WHY-PLAN+ no plan for the
;;;; instruction or for its fields; +SPVXL-WHY-FLOW+ control flow that is
;;;; not described (no summary: KIL, JMP) or a target outside the program;
;;;; +SPVXL-WHY-END+ a read of the end register; +SPVXL-WHY-MEMORY+ a store
;;;; or a window access; +SPVXL-WHY-RANGE+ an array word past the uniform
;;;; range; +SPVXL-WHY-OPEN+ control that runs on past word N - 1;
;;;; +SPVXL-WHY-FILE+ a register file other than the GPRs; +SPVXL-WHY-FLOAT+
;;;; a float instruction with no plan for its fields in any float
;;;; environment (MUFU under mle's policy, FFMA in a directed rounding);
;;;; +SPVXL-WHY-INTERFACE+ an attribute word with no slot of the stage's
;;;; interface (:io); +SPVXL-WHY-TEXTURE+ a texture operation the module
;;;; cannot take: no unit left, a unit sampled with two dimensions, depths
;;;; or layerings, or a form the stage has no operation for;
;;;; +SPVXL-WHY-TRAP+ an exception that the fields raise (a target from a
;;;; constant buffer, a test of state outside the lane); +SPVXL-WHY-CRS+ a
;;;; push past the control stack's size or a pop with no token, at
;;;; translation; +SPVXL-WHY-BRX+ a BRX whose register values are not all
;;;; known; +SPVXL-WHY-ROOM+ the blocks, stack nodes or BRX targets past
;;;; the build's bounds. A program that the structurizer refuses is not
;;;; refused: it takes the fallback (spvxlf.lisp, NAME-FALLBACK).
;;;;
;;;; Textures (step 9g). `:io (:handles FILE)' names the register file of
;;;; the bound handles (SM53's TH). A texture tile of spv.lisp (an
;;;; operation (:tex what dim mode flags k)) takes a handle leaf, a word of
;;;; FILE at a static index, and the coordinates, the reference and the
;;;; level as ids. Each word is a texture unit of the module: the first
;;;; word read is unit UNIT-BASE, the next UNIT-BASE + 1, up to UNIT-COUNT
;;;; (the caller's, its stage's bindings of set 0); TEX-WORD[k] is the word
;;;; of unit UNIT-BASE + k, for the caller to bind. One operation gives the
;;;; four components of a block's sample (TEX-KEY), so a tile for each
;;;; component writes one image instruction. The rows of the step table
;;;; hold six arguments for these tiles.
;;;;
;;;; Floats (step 9e). HOSTS are float hosts of spv.lisp, each a float
;;;; environment (denormals preserved or flushed) and a policy (:exact,
;;;; mle's; :any-nan, hle's: step 9's Q4); with none, :spv-scalar. Each
;;;; host is searched apart, and an instruction has one emitter for each
;;;; distinct set of variants. A program takes the first host in which
;;;; each of its instructions has a plan (step 9's G9: DenormFlushToZero
;;;; first, then DenormPreserve), and its module declares that host's
;;;; execution modes (SPV_KHR_float_controls, [FLOATCTL]) when it has a
;;;; float instruction (NAME-FLOATS). DEVICE-MODES (default all three:
;;;; :nan-preserve :denorm-preserve :denorm-flush) are the modes the device
;;;; has: an :exact host that needs a missing one is dropped at build time;
;;;; an :any-nan host is kept and NAME-MODES-MISSING set. NAME-ENV is the
;;;; host the program took (its place in HOSTS); NAME-RELAXED counts the
;;;; instructions it wrote under :any-nan whose meaning the policy relaxed
;;;; (a NaN's payload, FAPPROX; an instruction counts once for each time it
;;;; is written).

(in-package :isel)

(defconstant +spvxl-why-encoding+ 1)
(defconstant +spvxl-why-plan+ 2)
(defconstant +spvxl-why-flow+ 3)
(defconstant +spvxl-why-end+ 4)
(defconstant +spvxl-why-memory+ 5)
(defconstant +spvxl-why-range+ 6)
(defconstant +spvxl-why-open+ 7)
(defconstant +spvxl-why-file+ 8)
(defconstant +spvxl-why-float+ 9)
(defconstant +spvxl-why-interface+ 10)
(defconstant +spvxl-why-texture+ 11)
(defconstant +spvxl-why-trap+ 12)
(defconstant +spvxl-why-crs+ 13)
(defconstant +spvxl-why-brx+ 14)
(defconstant +spvxl-why-room+ 15)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(define-spv-translator spvxl-guard-plan spvxl-dag))

  (defun spvxl-sym (name suffix)
    (intern (format nil "~A-~A" (symbol-name name) suffix) :isel))

  (defun spvxl-unquote (form)
    "FORM with each quoted integer as the integer (the front's (eql f '3))"
    (cond ((atom form) form)
          ((and (eq (car form) 'quote) (integerp (second form))) (second form))
          (t (mapcar #'spvxl-unquote form))))

  ;; ---- a variant's plans as one graph of steps -----------------------------------

  (defun spvxl-dag (roots)
    "ROOTS ((plan . kind) ...) as one graph: -> the steps in the order they
     are computed, each (var kind :leaf x), (var kind :static test a b) or
     (var kind :op name arg...), A and B a var or :none, and the root vars
     (:none for no plan). An equal subplan of an equal kind is one step"
    (let ((table (make-hash-table :test 'equal)) (steps nil) (n 0))
      (labels ((node (p kind)
                 (if (null p)
                     :none
                     (let ((key (cons kind p)))
                       (or (gethash key table)
                           (let ((step (ecase (car p)
                                         (:leaf (list :leaf (second p)))
                                         (:static (list :static (spvxl-unquote (second p))
                                                        (node (third p) kind) (node (fourth p) kind)))
                                         (:op (list* :op (second p)
                                                     (mapcar #'node (cddddr p) (fourth p))))))
                                 (v (intern (format nil "%~D" (incf n)) :isel)))
                             ;; an operation's result has its own kind
                             (push (list* v (if (eq (car p) :op) (third p) kind) step) steps)
                             (setf (gethash key table) v)))))))
        (let ((rs (mapcar (lambda (r) (node (car r) (cdr r))) roots)))
          (values (reverse steps) rs)))))

  (defun spvxl-static-tests (steps)
    "the distinct tests of STEPS' static choices"
    (let ((out nil))
      (dolist (s steps (reverse out))
        (when (eq (third s) :static) (pushnew (fourth s) out :test #'equal)))))

  (defun spvxl-static-value (steps v)
    "a form: the value of step V when the fields decide it (a constant on
     the chosen path), -1 when it is read at run time, -2 when the path has
     no plan"
    (if (eq v :none)
        -2
        (let ((s (assoc v steps)))
          (destructuring-bind (kind what &rest rest) (cdr s)
            (declare (ignore kind))
            (case what
              ;; a constant or a field's form is known; a register, a slot or an array word is read at run time
              (:leaf (let ((x (spvxl-unquote (first rest))))
                       (cond ((integerp x) (ldb (byte 32 0) x))
                             ((or (and (consp x) (keywordp (car x))) (spvxl-array-word-p x)) -1)
                             (t `(ldb (byte 32 0) ,x)))))
              (:static `(if ,(first rest) ,(spvxl-static-value steps (second rest))
                            ,(spvxl-static-value steps (third rest))))
              (t -1))))))

  (defun spvxl-type (kind)
    (ecase kind
      (:u32 '(isa.spirv::sps-t-u32 sh)) (:bool '(isa.spirv::sps-t-bool sh)) (:f32 '(isa.spirv::sps-t-f32 sh))))

  (defun spvxl-leaf-form (name x kind arrays)
    "the form writing leaf X (of KIND) -> its id. A float leaf is a uint
     leaf's bits: a constant a float constant, else OpBitcast of the uint. A
     handle (:handle) is no id: its texture unit + 1 (NAME-HANDLE-UNIT)"
    (cond ((eq kind :handle)
           (if (and (consp x) (eq (car x) :rf) (spvxl-io-file-p (second x) :handles))
               `(,(spvxl-sym name "HANDLE-UNIT") x (wrap 32 ,(third x)))
               `(,(spvxl-sym name "FAIL") x ,+spvxl-why-texture+)))
          ((and (eq kind :f32) (integerp x))
           `(progn (setf (,(spvxl-sym name "FLOATS") x) 1) (isa.spirv::sps-const sh 0 ,(ldb (byte 32 0) x))))
          ((eq kind :f32)
           `(progn (setf (,(spvxl-sym name "FLOATS") x) 1)
                   (isa.spirv:spv-op (isa.spirv::sps-m sh) OpBitcast (isa.spirv::sps-t-f32 sh) :new
                                     ,(spvxl-leaf-form name x :u32 arrays))))
          ((integerp x) (if (eq kind :bool)
                            `(isa.spirv::sps-const sh 4 ,(if (= x 0) 0 1))
                            `(isa.spirv::sps-u32 sh ,(ldb (byte 32 0) x))))
          ((and (consp x) (eq (car x) :reg)) `(,(spvxl-sym name "GPR-LOAD") x (wrap 32 ,(second x))))
          ;; the end's register and the next pc are no variables: a value read from them is control flow
          ((and (consp x) (eq (car x) :slot) (not (spvxl-slot-p (second x))))
           `(,(spvxl-sym name "FAIL") x ,(if (string= (symbol-name (second x)) "NPC") +spvxl-why-flow+ +spvxl-why-end+)))
          ((and (consp x) (eq (car x) :slot)) `(,(spvxl-sym name "SLOT-LOAD") x ,(spvxl-slot-index name (second x))))
          ;; a word of the stage's input file (an Input variable's component) or of its output file
          ;; (a Private uint, the Output variables' source at the end); an index read at run time is refused
          ((and (consp x) (eq (car x) :rf) (cddr x) (spvxl-io-file-p (second x) :in)
                (not (mentions-p (third x) '(:reg :rf :slot))))
           `(,(spvxl-sym name "IN-LOAD") x (wrap 32 ,(third x))))
          ((and (consp x) (eq (car x) :rf) (cddr x) (spvxl-io-file-p (second x) :out)
                (not (mentions-p (third x) '(:reg :rf :slot))))
           `(,(spvxl-sym name "OUT-LOAD") x (wrap 32 ,(third x))))
          ((and (consp x) (eq (car x) :rf)) `(,(spvxl-sym name "FAIL") x ,+spvxl-why-file+))
          ((spvxl-array-word-p x)
           (let ((k (position (second x) arrays :key #'car)))
             (unless k (error "define-spv-translator ~S: the array ~S is not declared (:arrays)" name (second x)))
             `(,(spvxl-sym name "ARRAY-LOAD") x ,k (wrap 32 ,(third x)))))
          ((eq kind :bool) `(isa.spirv::sps-const sh 4 (if (= ,x 0) 0 1)))
          (t `(isa.spirv::sps-u32 sh (wrap 32 ,x)))))

  (defvar *spvxl-slots* nil "the slots of the translator being made: ((slot . width) ...)")
  (defvar *spvxl-arrays* nil "the arrays it declares (:ARRAYS)")
  (defvar *spvxl-io* nil "its interface files (:IO): (:in FILE :out FILE)")

  (defun spvxl-io-file-p (f dir)
    "is F (a file's name, any package) the interface file of direction DIR (:in, :out)?"
    (let ((io (getf *spvxl-io* dir)))
      (and io (string= (symbol-name f) (symbol-name io)))))

  (defun spvxl-array-word-p (x)
    "is leaf X a word of a declared array? (The cover's SPV-SCALAR-ARRAY-WORD-P
     also asks that its index is static, which the plan already says)"
    (and (consp x) (eq (car x) 'aref) (= (length x) 3) (member (second x) *spvxl-arrays* :key #'car) t))

  (defun spvxl-slot-p (s)
    (find (symbol-name s) *spvxl-slots* :key (lambda (x) (symbol-name (car x))) :test #'string=))

  (defun spvxl-slot-index (name s)
    (or (position (symbol-name s) *spvxl-slots* :key (lambda (x) (symbol-name (car x))) :test #'string=)
        (error "define-spv-translator ~S: no slot ~S" name s)))

  (defvar *spvxl-rows* nil "the step table's rows so far, last first: (what a b c d) each")
  (defvar *spvxl-ops* nil "the distinct operations of the steps, last first: (op kind nargs) each")
  (defvar *spvxl-max-steps* 1 "the most steps of one block")
  (defvar *spvxl-max-tests* 1 "the most static tests of one block")

  (defconstant +spvxl-none+ #xFFFFFFFF "a row's absent argument")

  (defun spvxl-op-index (op kind nargs)
    "the number of operation OP (of KIND, NARGS arguments) in NAME-STEP-OP"
    (let ((key (list op kind nargs)))
      (or (position key (reverse *spvxl-ops*) :test #'equal)
          (progn (push key *spvxl-ops*) (1- (length *spvxl-ops*))))))

  (defun spvxl-row (step tests index)
    "STEP's row of the step table: (what a b c d e f), WHAT 0 a leaf, 1 + 256 t
     a static choice on test T (A when it holds, else B), 2 + 256 k
     operation K on A .. F; an argument is a step's index in its block"
    (destructuring-bind (v kind what &rest rest) step
      (declare (ignore v))
      (flet ((arg (a) (if (eq a :none) +spvxl-none+ (funcall index a))))
        (ecase what
          (:leaf (list* 0 (make-list 6 :initial-element +spvxl-none+)))
          (:static (list* (+ 1 (* 256 (position (first rest) tests :test #'equal)))
                          (arg (second rest)) (arg (third rest)) (make-list 4 :initial-element +spvxl-none+)))
          (:op (let ((args (cdr rest)))
                 (when (> (length args) 6)
                   (error "define-spv-translator: the operation ~S has ~D arguments, the table holds 6"
                          (first rest) (length args)))
                 (cons (+ 2 (* 256 (spvxl-op-index (first rest) kind (length args))))
                       (loop for k below 6 collect (if (< k (length args)) (arg (nth k args)) +spvxl-none+)))))))))

  (defun spvxl-float-op-p (key)
    "does operation KEY (op kind nargs) compute with or on a float (so the
     module declares its float modes)?"
    (destructuring-bind (op kind nargs) key
      (declare (ignore nargs))
      (or (eq kind :f32)
          (consp op)                    ; a GLSL.std.450 function: the scalar host's are all on floats
          (and (stringp op) (or (and (> (length op) 3) (string= (subseq op 0 3) "OpF"))
                                (member op '("OpIsNan" "OpIsInf" "OpBitcast") :test #'string=))))))

  (defun spvxl-op-form (name key)
    "the form writing operation KEY (op kind nargs) on the ids A B C D"
    (destructuring-bind (op kind nargs) key
      (cond
        ((and (consp op) (eq (car op) :window))
         `(,(spvxl-sym name "FAIL") x ,+spvxl-why-memory+))
        ;; a texture tile (spv.lisp): its unit and operands to NAME-TEX, which writes the operation once
        ((and (consp op) (eq (car op) :tex))
         (destructuring-bind (what dim mode flags k) (cdr op)
           `(,(spvxl-sym name "TEX") x ,(ecase what (:sample 0) (:fetch 1) (:gather 2)) ,dim ,mode ,flags ,k
             ,@(subseq '(a b c d e f) 0 nargs) ,@(make-list (- 6 nargs) :initial-element 0))))
        (t
          (spv-emit-step (list* nil op (subseq '(a b c d e f) 0 nargs))
                         (lambda (o) (declare (ignore o)) (spvxl-type kind)))))))

  (defun spvxl-block (name steps live-roots arrays body)
    "the forms that write STEPS' live steps (LIVE-ROOTS the vars the writes
     read), then BODY, with each root's var bound to its id (0 when it is not
     live). The steps are rows of NAME's step table, which NAME-LIVENESS and
     NAME-RUN walk; only the leaves and the static tests are code here"
    (let* ((tests (spvxl-static-tests steps))
           (n (length steps))
           (base (length *spvxl-rows*))
           (index (lambda (v) (position v steps :key #'first)))
           (roots (remove-duplicates live-roots))
           (ids (spvxl-sym name "IDS")) (live (spvxl-sym name "LIVE")))
      (dolist (s steps) (push (spvxl-row s tests index) *spvxl-rows*))
      (setq *spvxl-max-steps* (max *spvxl-max-steps* n)
            *spvxl-max-tests* (max *spvxl-max-tests* (length tests)))
      `(progn
         (,(spvxl-sym name "BEGIN") x ,n)
         ,@(loop for test in tests for k from 0
                 collect `(setf (aref (,(spvxl-sym name "TV") x) ,k) (if ,test 1 0)))
         ,@(mapcar (lambda (r) `(setf (aref (,live x) ,(funcall index r)) 1)) roots)
         (,(spvxl-sym name "LIVENESS") x ,base ,n)
         ,@(loop for s in steps for i from 0
                 when (eq (third s) :leaf)
                   collect `(when (= (aref (,live x) ,i) 1)
                              (setf (aref (,ids x) ,i)
                                    ,(spvxl-leaf-form name (spvxl-unquote (fourth s)) (second s) arrays))))
         (,(spvxl-sym name "RUN") x ,base ,n)
         (let (,@(mapcar (lambda (r) `(,r (aref (,ids x) ,(funcall index r)))) roots))
           (declare (type u32 ,@roots) (ignorable ,@roots))
           ,@body))))

  ;; ---- the guard -----------------------------------------------------------------

  (defun spvxl-guard-plan (isa host guard)
    "-> the plan (kind :u32) of (GUARD word), WORD the instruction word,
     known when it is translated: symexec, the state's view, the cover"
    (let* ((width (core::isa-width (core::find-isa isa)))
           (*field-widths* `((word . ,width) (pc . 64)))
           (*pure-fns* (guest-readers isa))
           (form (let ((core::*isa-context* isa)) (canon `(,guard word))))
           (v (cdr (assoc 'result (symexec (list `(setq result ,form))))))
           (e (simp (guest-state-view isa v))))
      (with-isel-host (host)
        (let ((*static-p* #'static-p) (*uwidth-leaf* (guest-uwidth-leaf-for isa)))
          (multiple-value-bind (cost plan) (cover (static-split (simp `(wrap 32 ,e))) :u32 nil
                                                  (make-hash-table :test 'equal))
            (unless cost (error "define-spv-translator: no plan for the guard ~S of ~S" guard isa))
            plan)))))

  ;; ---- one instruction's emitter -------------------------------------------------

  (defun spvxl-variant-body (name variant end npc arrays)
    "the forms writing VARIANT's plans and stores -> 0"
    (destructuring-bind (cost guards writes assume) variant
      (declare (ignore cost guards assume))
      ;; every write is a uint (SPV-SCALAR-WRITE-KIND)
      (progn
        (multiple-value-bind (steps roots) (spvxl-dag (mapcar (lambda (w) (cons (cdr w) :u32)) writes))
          (let ((stores nil) (checks nil) (live nil))
            (loop for w in writes for r in roots
                  do (let ((target (car w)))
                       (cond ((eq r :none)
                              (push `(,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+) checks))
                             ((eq (car target) :store)
                              (push `(,(spvxl-sym name "FAIL") x ,+spvxl-why-memory+) checks))
                             ((and (eq (car target) :slot) (string= (symbol-name (second target)) (symbol-name npc)))
                              (push `(,(spvxl-sym name "FAIL") x ,+spvxl-why-flow+) checks))
                             ((and (eq (car target) :slot) end
                                   (string= (symbol-name (second target)) (symbol-name end)))
                              (push `(,(spvxl-sym name "FAIL") x ,+spvxl-why-flow+) checks))
                             ((eq (car target) :gpr)
                              (push r live)
                              (push `(when (= ,r 0) (,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+)) checks)
                              (push `(,(spvxl-sym name "GPR-STORE") x (wrap 32 ,(second target)) ,r) stores))
                             ((eq (car target) :slot)
                              (push r live)
                              (push `(when (= ,r 0) (,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+)) checks)
                              (push `(,(spvxl-sym name "SLOT-STORE") x ,(spvxl-slot-index name (second target)) ,r)
                                    stores))
                             ((and (eq (car target) :rf) (cddr target) (spvxl-io-file-p (second target) :out)
                                   (not (mentions-p (third target) '(:reg :rf :slot))))
                              (push r live)
                              (push `(when (= ,r 0) (,(spvxl-sym name "FAIL") x ,+spvxl-why-plan+)) checks)
                              (push `(,(spvxl-sym name "OUT-STORE") x (wrap 32 ,(third target)) ,r) stores))
                             (t (push `(,(spvxl-sym name "FAIL") x ,+spvxl-why-file+) checks)))))
            (spvxl-block name steps (remove :none live) arrays
                         `(,@(reverse checks)
                           (when (= (,(spvxl-sym name "WHY") x) 0)
                             ,@(reverse stores))
                           0)))))))

  (defun spvxl-insn-emitter (name fn insn variants end npc arrays why)
    "(FN x word pc) for INSN's VARIANTS: the first whose field tests hold
     writes its plans; none -> refused, WHY the reason"
    (let ((fields (insn-fields insn)))
      `(defun ,fn (x word pc)
         (declare (type ,(spvxl-sym name "XL") x) (type (unsigned-byte 64) word) (type u64 pc)
                  (ignorable word pc))
         (let ((sh (,(spvxl-sym name "SH") x))
               ,@(mapcar (lambda (f) `(,(first f) (ldb (byte ,(third f) ,(second f)) word))) fields))
           (declare (type isa.spirv::spv-shader sh) (ignorable sh ,@(mapcar #'first fields)))
           (cond
             ,@(loop for v in variants
                     unless (some #'seed-guard-p (second v))
                       collect `((and ,@(spvxl-unquote (second v)))
                                 ,(spvxl-variant-body name v end npc arrays)))
             (t (,(spvxl-sym name "FAIL") x ,why) 0))))))

  (defun spvxl-modes (fenv)
    "the float modes of the device a module under FENV declares"
    (append (and (eq (getf fenv :nan) :preserve) '(:nan-preserve))
            (case (getf fenv :denorm) (:preserve '(:denorm-preserve)) (:flush '(:denorm-flush)))))

  (defun spvxl-entries (hosts device-modes)
    "the hosts the translator tries, in order: (name table fenv policy
     missing) each. A host whose modules declare a mode DEVICE-MODES lacks
     is dropped under :exact (mle), kept with MISSING 1 under :any-nan
     (hle); with none left, :spv-scalar (no float)"
    (or (loop for h in hosts
              for table = (isel-host h)
              for fenv = (getf table :fenv)
              for policy = (getf table :policy :exact)
              for missing = (set-difference (spvxl-modes fenv) device-modes)
              unless (and missing (eq policy :exact))
                collect (list h table fenv policy (if missing 1 0)))
        (list (list :spv-scalar (isel-host :spv-scalar) nil :exact 0))))

  (defun spvxl-end-slot (isa)
    "the name of ISA's register of :role :end, or nil"
    (let ((f (find :end (core::find-regs isa nil) :key #'core::rf-role)))
      (and f (guest-slot-sym (core::rf-name f)))))

  (defun spvxl-io-count (isa f)
    "the registers of ISA's file F (an interface file), 1 without one"
    (if f
        (let ((rf (core::regs-file isa f nil)))
          (unless (and rf (core::rf-count rf))
            (error "define-spv-translator: ~S has no register file ~S of many registers" isa f))
          (core::rf-count rf))
        1))

  (defun spvxl-gpr-file (isa)
    (or (find :gpr (core::find-regs isa nil) :key #'core::rf-role)
        (error "define-spv-translator: ~S has no register file of :role :gpr" isa))))

;;; ---- the macro ---------------------------------------------------------------------------------------

(defmacro define-spv-translator (name &key isa (host :spv-scalar) hosts
                                           (device-modes '(:nan-preserve :denorm-preserve :denorm-flush))
                                           names decode guard skip arrays io
                                           (code-words 4096) (uniform-range 16384))
  "the run-time translator NAME of ISA's programs onto SPIR-V (see the header)"
  (let* ((entries (spvxl-entries (or hosts (list host)) device-modes))
         (host-table (second (first entries)))
         (all-tilings (mapcar (lambda (e) (guest-search isa (second e) :names names)) entries))
         (gfile (spvxl-gpr-file isa))
         (gcount (core::rf-count gfile))
         (gzero (core::rf-zero gfile))
         (end (spvxl-end-slot isa))
         (*spvxl-arrays* arrays)
         (*spvxl-io* io)
         (in-count (spvxl-io-count isa (getf io :in)))
         (out-count (spvxl-io-count isa (getf io :out)))
         (*spvxl-slots* (remove-if (lambda (s) (or (eq (car s) 'npc) (and end (eq (car s) end))))
                                   (guest-slots isa)))
         (nslots (length *spvxl-slots*))
         (hregs (- 128 nslots))
         (ctrl (find-control isa nil))
         (bytes (getf ctrl :insn-bytes))
         (range uniform-range)
         (guard-plan (and guard (spvxl-guard-plan isa host-table guard)))
         (*spvxl-rows* nil) (*spvxl-ops* nil) (*spvxl-max-steps* 1) (*spvxl-max-tests* 1)
         (fns nil) (cases nil))
    (multiple-value-bind (flow-forms flow)
        (spvxl-flow-forms name isa host-table (first all-tilings) arrays skip decode bytes gzero)
    ;; each instruction's emitter under each host (one for the hosts whose
    ;; plans are equal), chosen by the host being tried (NAME-ENV); a flow
    ;; instruction is written by the flow (spvxlf.lisp), not by its variants
    (dolist (x (remove-if (lambda (x) (member (insn-index (find-insn isa (car x))) flow)) (first all-tilings)))
      (let* ((insn (find-insn isa (car x)))
             (pkg (symbol-package (insn-name insn)))
             (why (if (spv-float-insn-p (insn-body insn) pkg) +spvxl-why-float+ +spvxl-why-plan+))
             (made nil) (arms nil))
        (loop for e in entries for tl in all-tilings for k from 0
              do (let* ((variants (cdr (assoc (car x) tl)))
                        (relaxed (and (eq (fourth e) :any-nan) (spv-relaxed-p (insn-body insn) pkg)))
                        (old (assoc variants made :test #'equal))
                        (fn (cond ((null variants) nil)
                                  (old (cdr old))
                                  (t (let ((f (spvxl-sym name (format nil "I~D-~D" (insn-index insn) k))))
                                       (push (spvxl-insn-emitter name f insn variants end 'npc arrays why) fns)
                                       (push (cons variants f) made)
                                       f)))))
                   (push `(,k ,(cond ((null fn) `(,(spvxl-sym name "FAIL") x ,why))
                                     (relaxed `(progn (setf (,(spvxl-sym name "RELAXED") x)
                                                            (+ (,(spvxl-sym name "RELAXED") x) 1))
                                                      (,fn x word pc)))
                                     (t `(,fn x word pc))))
                         arms)))
        (push `(,(insn-index insn) (case (,(spvxl-sym name "ENV") x)
                                     ,@(reverse arms)
                                     (otherwise (,(spvxl-sym name "FAIL") x ,why))))
              cases)))
    (flet ((s (suffix) (spvxl-sym name suffix)))
     (let* ((guard-fns
              ;; the guard: its value when the fields decide it (-1: at run time, -2: no plan), and its id
              (if guard-plan
                  (multiple-value-bind (steps roots) (spvxl-dag (list (cons guard-plan :u32)))
                    (let ((tests (spvxl-static-tests steps)))
                      `((defun ,(s "GUARD-STATIC") (word)
                          (declare (type (unsigned-byte 64) word) (ignorable word))
                          (let* (,@(loop for test in tests for k from 0
                                         collect `(,(intern (format nil "T~D" k) :isel) (if ,test 1 0))))
                            (declare (ignorable ,@(loop for k below (length tests)
                                                        collect (intern (format nil "T~D" k) :isel))))
                            ,(sublis (loop for test in tests for k from 0
                                           collect (cons test `(= ,(intern (format nil "T~D" k) :isel) 1)))
                                     (spvxl-static-value steps (first roots)) :test #'equal)))
                        (defun ,(s "GUARD-EMIT") (x word)
                          (declare (type ,(s "XL") x) (type (unsigned-byte 64) word) (ignorable word))
                          (let ((sh (,(s "SH") x)))
                            (declare (type isa.spirv::spv-shader sh) (ignorable sh))
                            ,(spvxl-block name steps (remove :none roots) arrays (list (first roots))))))))
                  `((defun ,(s "GUARD-STATIC") (word) (declare (type (unsigned-byte 64) word) (ignore word)) 1)
                    (defun ,(s "GUARD-EMIT") (x word) (declare (ignore x word)) 0))))
            (rows (reverse *spvxl-rows*))
            (table (or (loop for r in rows append r) (list 0 0 0 0 0 0 0)))
            (ops (reverse *spvxl-ops*))
            (nmax *spvxl-max-steps*) (tmax *spvxl-max-tests*)
            (tab (s "*STEPS*")))
      `(progn
         (defstruct (,(s "XL") (:conc-name ,(s "")))
           (sh (isa.spirv::make-spv-shader) :type isa.spirv::spv-shader)
           (words (isa.spirv::make-spv-words) :type (simple-array (unsigned-byte 32) (,(isa.spirv::spv-total-words))))
           (count 0 :type u32)
           (code (make-array ,code-words :element-type '(unsigned-byte 64) :initial-element 0)
            :type (simple-array (unsigned-byte 64) (,code-words)))
           (why 0 :type u8) (fail-pc 0 :type u32) (fail-op -1 :type s32)
           ;; the host being tried (an index of the translator's hosts); the
           ;; instructions written under the :any-nan policy's identities; 1
           ;; when the module declares a float mode the device lacks (hle)
           (env 0 :type u8) (relaxed 0 :type u32) (modes-missing 0 :type u1)
           ;; 1 when the module computes with a float: only then it declares the float modes
           (floats 0 :type u1)
           ;; the word and the instruction being translated
           (pc 0 :type u32) (op -1 :type s32)
           ;; Private variables: a register's, a slot's (0: not made yet); a declared array's banks
           (gpr (make-array ,gcount :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (,gcount)))
           (slots (make-array ,(max nslots 1) :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (,(max nslots 1))))
           (banks (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (64)))
           (bank-mask 0 :type u64)      ; bit b: the module reads a word of bank b of a declared array
           ;; a storage array's buffer variable, and its first entry of the table of banks (the caller's)
           (sbuf 0 :type u32) (array-base 0 :type u32)
           ;; the stage (a shade-stage code) and its interface (the caller's, SHADE-IFACE): the
           ;; input file's word i is component c of input slot s where IN-MAP[i] = 1 + 4 s + c (0: none),
           ;; times the input word IN-SCALE[i] - 1 when that is not 0; output slot s's component c is
           ;; the output file's word OUT-WORD[4 s + c] - 1, or the register OUT-REG[4 s + c] - 1 at the
           ;; end, or 0
           (stage 0 :type u8)
           (iface (make-shade-iface) :type shade-iface)
           (in-map (make-array ,in-count :element-type '(unsigned-byte 16) :initial-element 0)
            :type (simple-array (unsigned-byte 16) (,in-count)))
           (in-scale (make-array ,in-count :element-type '(unsigned-byte 16) :initial-element 0)
            :type (simple-array (unsigned-byte 16) (,in-count)))
           (out-word (make-array 128 :element-type '(unsigned-byte 16) :initial-element 0)
            :type (simple-array (unsigned-byte 16) (128)))
           (out-reg (make-array 128 :element-type '(unsigned-byte 16) :initial-element 0)
            :type (simple-array (unsigned-byte 16) (128)))
           ;; the output file's words: their Private variables (0: not made yet)
           (outs (make-array ,out-count :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (,out-count)))
           ;; the parts of a program that runs as one (a dual vertex program: VertexA, then VertexB):
           ;; part k is the words PART-ENTRY[k] .. PART-END[k] - 1 of CODE; an end in part k goes on
           ;; to part k + 1
           (parts 1 :type u8)
           (comps (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (4)))
           (part-entry (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (4)))
           (part-end (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (4)))
           ;; the last word that part k's walk read (its end, when the module was made)
           (part-last (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (4)))
           ;; the texture units (a handle file's words, :io :handles): unit u reads the word TEX-WORD[u - UNIT-BASE]
           ;; of the file (#xFFFFFFFF: none), units UNIT-BASE .. UNIT-BASE + UNIT-COUNT - 1 (the caller's: its
           ;; stage's bindings of set 0); TEX-USED bit u: the module samples unit u
           (unit-base 0 :type u8) (unit-count 16 :type u8) (tex-used 0 :type u32)
           (tex-word (make-array 20 :element-type '(unsigned-byte 32) :initial-element #xFFFFFFFF)
            :type (simple-array (unsigned-byte 32) (20)))
           ;; the last texture operation of the block being written: its key (what, dim, mode, flags, unit, the
           ;; six operand ids) and its vec4's id, so that its four components are one operation
           (tex-key (make-array 11 :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (11)))
           (tex-id 0 :type u32)
           (p-priv 0 :type u32) (p-uni 0 :type u32) (bank-ptr 0 :type u32)
           (buf 0 :type u32) (gid 0 :type u32) (t-v3u32 0 :type u32)
           ;; a block's steps: each one's id, if it is live; its static tests' values
           (ids (make-array ,nmax :element-type '(unsigned-byte 32) :initial-element 0)
            :type (simple-array (unsigned-byte 32) (,nmax)))
           (live (make-array ,nmax :element-type '(unsigned-byte 8) :initial-element 0)
            :type (simple-array (unsigned-byte 8) (,nmax)))
           (tv (make-array ,tmax :element-type '(unsigned-byte 8) :initial-element 0)
            :type (simple-array (unsigned-byte 8) (,tmax)))
           ;; the flow's (spvxlf.lisp)
           ,@(spvxl-flow-slots code-words (core::find-stack isa nil)))

         ;; the step table: seven words a row (SPVXL-ROW)
         (declaim (type (simple-array (unsigned-byte 32) (,(length table))) ,tab))
         (defparameter ,tab
           (make-array ,(length table) :element-type '(unsigned-byte 32) :initial-contents ',table))

         (defun ,(s "FAIL") (x why)
           "the translation is refused, WHY the first reason kept -> 0"
           (declare (type ,(s "XL") x) (type u8 why))
           (when (= (,(s "WHY") x) 0)
             (setf (,(s "WHY") x) why (,(s "FAIL-PC") x) (,(s "PC") x) (,(s "FAIL-OP") x) (,(s "OP") x)))
           0)

         (defun ,(s "VAR") (x)
           "a new Private uint variable, 0 at the start"
           (declare (type ,(s "XL") x))
           (let ((sh (,(s "SH") x)))
             (isa.spirv::sps-private-init sh (,(s "P-PRIV") x) (isa.spirv::sps-u32 sh 0))))

         (defun ,(s "GPR-LOAD") (x r)
           (declare (type ,(s "XL") x) (type u32 r))
           (let ((sh (,(s "SH") x)))
             (cond ((>= r ,gcount) (,(s "FAIL") x ,+spvxl-why-file+))
                   ,@(and gzero `(((= r ,gzero) (isa.spirv::sps-u32 sh 0))))
                   (t (when (= (aref (,(s "GPR") x) r) 0) (setf (aref (,(s "GPR") x) r) (,(s "VAR") x)))
                      (isa.spirv:spv-op (isa.spirv::sps-m sh) OpLoad (isa.spirv::sps-t-u32 sh) :new
                                        (aref (,(s "GPR") x) r))))))

         (defun ,(s "GPR-STORE") (x r v)
           (declare (type ,(s "XL") x) (type u32 r v))
           (cond ((>= r ,gcount) (,(s "FAIL") x ,+spvxl-why-file+))
                 ,@(and gzero `(((= r ,gzero) 0)))
                 (t (when (= (aref (,(s "GPR") x) r) 0) (setf (aref (,(s "GPR") x) r) (,(s "VAR") x)))
                    (isa.spirv:spv-op (isa.spirv::sps-m (,(s "SH") x)) OpStore (aref (,(s "GPR") x) r) v)
                    0)))

         (defun ,(s "SLOT-LOAD") (x k)
           (declare (type ,(s "XL") x) (type u32 k))
           (let ((sh (,(s "SH") x)))
             (when (= (aref (,(s "SLOTS") x) k) 0) (setf (aref (,(s "SLOTS") x) k) (,(s "VAR") x)))
             (isa.spirv:spv-op (isa.spirv::sps-m sh) OpLoad (isa.spirv::sps-t-u32 sh) :new (aref (,(s "SLOTS") x) k))))

         (defun ,(s "SLOT-STORE") (x k v)
           (declare (type ,(s "XL") x) (type u32 k v))
           (when (= (aref (,(s "SLOTS") x) k) 0) (setf (aref (,(s "SLOTS") x) k) (,(s "VAR") x)))
           (isa.spirv:spv-op (isa.spirv::sps-m (,(s "SH") x)) OpStore (aref (,(s "SLOTS") x) k) v)
           0)

         (defun ,(s "IN-COMPONENT") (x e)
           "component E mod 4 of input slot E / 4, a float"
           (declare (type ,(s "XL") x) (type u32 e))
           (let ((sh (,(s "SH") x)))
             (isa.spirv:spv-op (isa.spirv::sps-m sh) OpCompositeExtract (isa.spirv::sps-t-f32 sh) :new
                               (isa.spirv::sps-input sh (ash e -2)) (logand e 3))))

         (defun ,(s "IN-LOAD") (x i)
           "word I of the input file: component c of its input slot (IN-MAP), times its scale word's
            (IN-SCALE), the bits as a uint; a word the interface does not name is refused"
           (declare (type ,(s "XL") x) (type u32 i))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)))
             (if (or (>= i ,in-count) (= (isa.spirv::sps-harness sh) 1) (= (aref (,(s "IN-MAP") x) i) 0))
                 (,(s "FAIL") x ,+spvxl-why-interface+)
                 (let ((f (,(s "IN-COMPONENT") x (- (aref (,(s "IN-MAP") x) i) 1))) (k (aref (,(s "IN-SCALE") x) i)))
                   (declare (type u32 f k))
                   (unless (= k 0)
                     (if (or (> k ,in-count) (= (aref (,(s "IN-MAP") x) (- k 1)) 0))
                         (,(s "FAIL") x ,+spvxl-why-interface+)
                         (setq f (isa.spirv:spv-op m OpFMul (isa.spirv::sps-t-f32 sh) :new f
                                                   (,(s "IN-COMPONENT") x (- (aref (,(s "IN-MAP") x) (- k 1)) 1))))))
                   (setf (,(s "FLOATS") x) 1)
                   (isa.spirv:spv-op m OpBitcast (isa.spirv::sps-t-u32 sh) :new f)))))

         (defun ,(s "OUT-VAR") (x i)
           "the Private variable of the output file's word I, made on first use (0 at the start)"
           (declare (type ,(s "XL") x) (type u32 i))
           (when (= (aref (,(s "OUTS") x) i) 0) (setf (aref (,(s "OUTS") x) i) (,(s "VAR") x)))
           (aref (,(s "OUTS") x) i))

         (defun ,(s "OUT-LOAD") (x i)
           (declare (type ,(s "XL") x) (type u32 i))
           (let ((sh (,(s "SH") x)))
             (if (>= i ,out-count)
                 (,(s "FAIL") x ,+spvxl-why-file+)
                 (isa.spirv:spv-op (isa.spirv::sps-m sh) OpLoad (isa.spirv::sps-t-u32 sh) :new (,(s "OUT-VAR") x i)))))

         (defun ,(s "OUT-STORE") (x i v)
           (declare (type ,(s "XL") x) (type u32 i v))
           (if (>= i ,out-count)
               (,(s "FAIL") x ,+spvxl-why-file+)
               (progn (isa.spirv:spv-op (isa.spirv::sps-m (,(s "SH") x)) OpStore (,(s "OUT-VAR") x i) v) 0)))

         (defun ,(s "OUTPUTS") (x)
           "at the end: each output slot of the interface from its words (OUT-WORD) or registers
            (OUT-REG), a component with neither 0"
           (declare (type ,(s "XL") x))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (f32 (isa.spirv::sps-t-f32 sh))
                  (f (isa.spirv::sps-iface sh)) (c (,(s "COMPS") x)))
             (dotimes (slot 32)
               (unless (= (aref (sif-out-kind f) slot) (gfx-code shade-slot none))
                 (dotimes (k 4)
                   (let ((w (aref (,(s "OUT-WORD") x) (+ (* 4 slot) k))) (r (aref (,(s "OUT-REG") x) (+ (* 4 slot) k))))
                     (declare (type u32 w r))
                     (setf (aref c k)
                           (cond ((and (/= w 0) (<= w ,out-count) (/= (aref (,(s "OUTS") x) (- w 1)) 0))
                                  (isa.spirv:spv-op m OpBitcast f32 :new (,(s "OUT-LOAD") x (- w 1))))
                                 ((/= r 0)
                                  (isa.spirv:spv-op m OpBitcast f32 :new (,(s "GPR-LOAD") x (- r 1))))
                                 (t (isa.spirv::sps-f32 sh 0.0))))))
                 (isa.spirv::sps-output sh slot (isa.spirv:spv-op m OpCompositeConstruct (isa.spirv::sps-t-v4f32 sh) :new
                                                                  (aref c 0) (aref c 1) (aref c 2) (aref c 3)))))
             nil))

         (defun ,(s "ARRAY-LOAD") (x a i)
           "word I of declared array A: its bank's Uniform block, the word's component of a uvec4"
           (declare (type ,(s "XL") x) (type u32 a i))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (u32 (isa.spirv::sps-t-u32 sh)))
             (case a
               ,@(loop for (bank-words set storage) in (mapcar (lambda (a) (list (getf (cdr a) :bank-words) (getf (cdr a) :set 1)
                                                                                   (getf (cdr a) :storage)))
                                                               arrays)
                       for k from 0
                       collect
                       (if storage
                       `(,k (let ((bank (floor i ,bank-words)) (w (mod i ,bank-words)))
                              (declare (type u32 bank w))
                              (if (>= bank 64)
                                  (,(s "FAIL") x ,+spvxl-why-range+)
                                  (progn
                                    (setf (,(s "BANK-MASK") x) (logior (,(s "BANK-MASK") x) (ash 1 bank)))
                                    (,(s "STORAGE-WORD") x ,set ,storage (+ (,(s "ARRAY-BASE") x) bank) w)))))
                       `(,k (let ((bank (floor i ,bank-words)) (w (mod i ,bank-words)))
                              (declare (type u32 bank w))
                              (cond ((or (>= (* w 4) ,range) (>= bank 64)) (,(s "FAIL") x ,+spvxl-why-range+))
                                    (t
                                     (setf (,(s "BANK-MASK") x) (logior (,(s "BANK-MASK") x) (ash 1 bank)))
                                     (when (= (,(s "P-UNI") x) 0)
                                       (setf (,(s "P-UNI") x) (isa.spirv:spv-op m OpTypePointer :new 'Uniform u32)))
                                     (when (= (aref (,(s "BANKS") x) bank) 0)
                                       (when (= (,(s "BANK-PTR") x) 0)
                                         (let* ((v4 (isa.spirv:spv-op m OpTypeVector :new u32 4))
                                                (arr (isa.spirv:spv-op m OpTypeArray :new v4
                                                                       (isa.spirv::sps-u32 sh ,(floor range 16))))
                                                (st (isa.spirv:spv-op m OpTypeStruct :new arr)))
                                           (isa.spirv:spv-op m OpDecorate arr 'ArrayStride 16)
                                           (isa.spirv:spv-op m OpMemberDecorate st 0 'Offset 0)
                                           (isa.spirv:spv-op m OpDecorate st 'Block)
                                           (setf (,(s "BANK-PTR") x) (isa.spirv:spv-op m OpTypePointer :new 'Uniform st))))
                                       (let ((var (isa.spirv:spv-op-in m :types OpVariable (,(s "BANK-PTR") x) :new
                                                                       'Uniform)))
                                         (isa.spirv:spv-op m OpDecorate var 'DescriptorSet ,set)
                                         (isa.spirv:spv-op m OpDecorate var 'Binding bank)
                                         (setf (aref (,(s "BANKS") x) bank) var)))
                                     (isa.spirv:spv-op m OpLoad u32 :new
                                                       (isa.spirv:spv-op m OpAccessChain (,(s "P-UNI") x) :new
                                                                         (aref (,(s "BANKS") x) bank)
                                                                         (isa.spirv::sps-u32 sh 0)
                                                                         (isa.spirv::sps-u32 sh (floor w 4))
                                                                         (isa.spirv::sps-u32 sh (mod w 4))))))))))
               (otherwise (,(s "FAIL") x ,+spvxl-why-range+)))))

         (defun ,(s "STORAGE-WORD") (x set binding e w)
           "word W of the bank whose entry in the storage table is E: the uints of set SET, binding
            BINDING hold the table, entry e at 2 e (the bank's first uint) and 2 e + 1 (its uints);
            a word past them reads 0"
           (declare (type ,(s "XL") x) (type u32 set binding e w))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (u32 (isa.spirv::sps-t-u32 sh)))
             (when (= (,(s "P-UNI") x) 0)
               (setf (,(s "P-UNI") x) (isa.spirv:spv-op m OpTypePointer :new 'Uniform u32)))
             (when (= (,(s "SBUF") x) 0)
               (let* ((rt (isa.spirv:spv-op m OpTypeRuntimeArray :new u32))
                      (st (isa.spirv:spv-op m OpTypeStruct :new rt))
                      (ptr (isa.spirv:spv-op m OpTypePointer :new 'Uniform st))
                      (var (isa.spirv:spv-op-in m :types OpVariable ptr :new 'Uniform)))
                 (isa.spirv:spv-op m OpDecorate rt 'ArrayStride 4)
                 (isa.spirv:spv-op m OpMemberDecorate st 0 'Offset 0)
                 (isa.spirv:spv-op m OpMemberDecorate st 0 'NonWritable)
                 (isa.spirv:spv-op m OpDecorate st 'BufferBlock)
                 (isa.spirv:spv-op m OpDecorate var 'DescriptorSet set)
                 (isa.spirv:spv-op m OpDecorate var 'Binding binding)
                 (setf (,(s "SBUF") x) var)))
             (let* ((first (,(s "STORAGE-AT") x (isa.spirv::sps-u32 sh (* 2 e))))
                    (size (,(s "STORAGE-AT") x (isa.spirv::sps-u32 sh (+ (* 2 e) 1))))
                    (in (isa.spirv:spv-op m OpULessThan (isa.spirv::sps-t-bool sh) :new (isa.spirv::sps-u32 sh w) size))
                    (v (,(s "STORAGE-AT") x (isa.spirv:spv-op m OpIAdd u32 :new first (isa.spirv::sps-u32 sh w)))))
               (isa.spirv:spv-op m OpSelect u32 :new in v (isa.spirv::sps-u32 sh 0)))))

         (defun ,(s "STORAGE-AT") (x index)
           "the uint at the id INDEX of the storage buffer"
           (declare (type ,(s "XL") x) (type u32 index))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)))
             (isa.spirv:spv-op m OpLoad (isa.spirv::sps-t-u32 sh) :new
                               (isa.spirv:spv-op m OpAccessChain (,(s "P-UNI") x) :new (,(s "SBUF") x)
                                                 (isa.spirv::sps-u32 sh 0) index))))

         (defun ,(s "HANDLE-UNIT") (x i)
           "the texture unit of word I of the handle file -> the unit + 1 (a new one at its first use), 0 when
            the stage's units are all taken (refused)"
           (declare (type ,(s "XL") x) (type u32 i))
           (let ((n (min (,(s "UNIT-COUNT") x) 20)))
             (dotimes (k n)
               (when (= (aref (,(s "TEX-WORD") x) k) i) (return-from ,(s "HANDLE-UNIT") (+ (,(s "UNIT-BASE") x) k 1)))
               (when (= (aref (,(s "TEX-WORD") x) k) #xFFFFFFFF)
                 (setf (aref (,(s "TEX-WORD") x) k) i)
                 (return-from ,(s "HANDLE-UNIT") (+ (,(s "UNIT-BASE") x) k 1))))
             (,(s "FAIL") x ,+spvxl-why-texture+)))

         (defun ,(s "TEX") (x what dim mode flags k u a b c d e)
           "component K's bits of the texture operation WHAT (0 a sample: MODE the level's kind; 1 a fetch; 2 a
            gather: MODE the component) of DIM and FLAGS on unit U - 1 (a handle leaf's), the operand ids A ..
            E (the coordinates, then the reference or the level) -> its id; the block's one operation for its
            four components (TEX-KEY); 0 when refused (the unit, the dimension, the stage)"
           (declare (type ,(s "XL") x) (type u32 what dim mode flags k u a b c d e))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (key (,(s "TEX-KEY") x)) (same 1))
             (declare (type u32 same))
             (when (or (= u 0) (> u 20)) (return-from ,(s "TEX") (,(s "FAIL") x ,+spvxl-why-texture+)))
             (unless (= (,(s "TEX-ID") x) 0)
               (when (or (/= (aref key 0) what) (/= (aref key 1) dim) (/= (aref key 2) mode) (/= (aref key 3) flags)
                         (/= (aref key 4) u) (/= (aref key 5) a) (/= (aref key 6) b) (/= (aref key 7) c)
                         (/= (aref key 8) d) (/= (aref key 9) e))
                 (setq same 0)))
             (when (or (= (,(s "TEX-ID") x) 0) (= same 0))
               (setf (aref key 0) what (aref key 1) dim (aref key 2) mode (aref key 3) flags (aref key 4) u
                     (aref key 5) a (aref key 6) b (aref key 7) c (aref key 8) d (aref key 9) e
                     (,(s "TEX-USED") x) (logior (,(s "TEX-USED") x) (ash 1 (- u 1)))
                     (,(s "TEX-ID") x)
                     (case what
                       (0 (isa.spirv::sps-tex-sample sh (- u 1) dim mode flags a b c d e))
                       (1 (isa.spirv::sps-tex-fetch sh (- u 1) dim flags a b c d))
                       (otherwise (isa.spirv::sps-tex-gather sh (- u 1) dim flags mode a b c d)))))
             (if (= (,(s "TEX-ID") x) 0)
                 (,(s "FAIL") x ,+spvxl-why-texture+)
                 (isa.spirv:spv-op m OpBitcast (isa.spirv::sps-t-u32 sh) :new
                                   (isa.spirv:spv-op m OpCompositeExtract (isa.spirv::sps-t-f32 sh) :new
                                                     (,(s "TEX-ID") x) k)))))

         (defun ,(s "STEP-OP") (x k a b c d e f)
           "operation K of the step table on the ids A .. F -> its id"
           (declare (type ,(s "XL") x) (type u32 k a b c d e f) (ignorable a b c d e f))
           (let ((sh (,(s "SH") x)))
             (declare (type isa.spirv::spv-shader sh) (ignorable sh))
             (case k
               ,@(loop for key in ops for k from 0
                       collect `(,k ,(if (spvxl-float-op-p key)
                                         `(progn (setf (,(s "FLOATS") x) 1) ,(spvxl-op-form name key))
                                         (spvxl-op-form name key))))
               (otherwise 0))))

         (defun ,(s "BEGIN") (x n)
           "a block of N steps: none live, no ids, no texture operation"
           (declare (type ,(s "XL") x) (type u32 n))
           (dotimes (i n) (setf (aref (,(s "LIVE") x) i) 0 (aref (,(s "IDS") x) i) 0))
           (setf (,(s "TEX-ID") x) 0)
           nil)

         (defun ,(s "LIVENESS") (x base n)
           "from the live roots, last step first: a live step's arguments are
            live (a static choice's on the path its test chooses)"
           (declare (type ,(s "XL") x) (type u32 base n))
           (dotimes (j n)
             (let ((i (- n 1 j)))
               (declare (type u32 i))
               (when (= (aref (,(s "LIVE") x) i) 1)
                 (let* ((w (* 7 (+ base i))) (head (aref ,tab w)) (what (ldb (byte 8 0) head))
                        (k (ldb (byte 24 8) head))
                        (a (aref ,tab (+ w 1))) (b (aref ,tab (+ w 2))) (c (aref ,tab (+ w 3)))
                        (d (aref ,tab (+ w 4))) (e (aref ,tab (+ w 5))) (f (aref ,tab (+ w 6))))
                   (declare (type u32 w head what k a b c d e f))
                   (cond ((= what 1)
                          (let ((pick (if (= (aref (,(s "TV") x) k) 1) a b)))
                            (declare (type u32 pick))
                            (unless (= pick ,+spvxl-none+) (setf (aref (,(s "LIVE") x) pick) 1))))
                         ((= what 2)
                          (unless (= a ,+spvxl-none+) (setf (aref (,(s "LIVE") x) a) 1))
                          (unless (= b ,+spvxl-none+) (setf (aref (,(s "LIVE") x) b) 1))
                          (unless (= c ,+spvxl-none+) (setf (aref (,(s "LIVE") x) c) 1))
                          (unless (= d ,+spvxl-none+) (setf (aref (,(s "LIVE") x) d) 1))
                          (unless (= e ,+spvxl-none+) (setf (aref (,(s "LIVE") x) e) 1))
                          (unless (= f ,+spvxl-none+) (setf (aref (,(s "LIVE") x) f) 1))))))))
           nil)

         (defun ,(s "ARG") (x a)
           (declare (type ,(s "XL") x) (type u32 a))
           (if (= a ,+spvxl-none+) 0 (aref (,(s "IDS") x) a)))

         (defun ,(s "RUN") (x base n)
           "the live steps that are no leaves, in order: a static choice takes
            its path's id, an operation is written"
           (declare (type ,(s "XL") x) (type u32 base n))
           (dotimes (i n)
             (when (= (aref (,(s "LIVE") x) i) 1)
               (let* ((w (* 7 (+ base i))) (head (aref ,tab w)) (what (ldb (byte 8 0) head))
                      (k (ldb (byte 24 8) head))
                      (a (aref ,tab (+ w 1))) (b (aref ,tab (+ w 2))) (c (aref ,tab (+ w 3)))
                      (d (aref ,tab (+ w 4))) (e (aref ,tab (+ w 5))) (f (aref ,tab (+ w 6))))
                 (declare (type u32 w head what k a b c d e f))
                 (cond ((= what 1)
                        (setf (aref (,(s "IDS") x) i)
                              (if (= (aref (,(s "TV") x) k) 1) (,(s "ARG") x a) (,(s "ARG") x b))))
                       ((= what 2)
                        (setf (aref (,(s "IDS") x) i)
                              (,(s "STEP-OP") x k (,(s "ARG") x a) (,(s "ARG") x b) (,(s "ARG") x c) (,(s "ARG") x d)
                               (,(s "ARG") x e) (,(s "ARG") x f))))))))
           nil)

         ,@guard-fns

         ,@(reverse fns)

         (defun ,(s "DISPATCH") (x index word pc)
           (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
           (case index
             ,@(reverse cases)
             (otherwise (,(s "FAIL") x ,+spvxl-why-plan+) 0)))

         (defun ,(s "INSN") (x index word pc)
           "data instruction INDEX (WORD at byte address PC) under its guard"
           (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte 64) word) (type u64 pc))
           (let ((g (,(s "GUARD-STATIC") word)) (sh (,(s "SH") x)) (merge 0))
             (declare (type s64 g) (type u32 merge))
             (cond ((= g 0) 0)
                   ((= g -2) (,(s "FAIL") x ,+spvxl-why-plan+))
                   (t
                    ;; a guard read at run time: a selection around the instruction
                    (unless (= g 1)
                      (let* ((m (isa.spirv::sps-m sh))
                             (c (isa.spirv:spv-op m OpINotEqual (isa.spirv::sps-t-bool sh) :new
                                                  (,(s "GUARD-EMIT") x word) (isa.spirv::sps-u32 sh 0)))
                             (then (isa.spirv::spv-id m)))
                        (setq merge (isa.spirv::spv-id m))
                        (isa.spirv::sps-if sh c then merge merge)
                        (isa.spirv::sps-label sh then)))
                    ;; one call of the dispatch: each call is a copy in the lowered C
                    (,(s "DISPATCH") x index word pc)
                    (unless (= merge 0)
                      (isa.spirv::sps-branch sh merge)
                      (isa.spirv::sps-label sh merge))
                    0))))

         ,@flow-forms

         (defun ,(s "PART-FLOW") (x k)
           "part K's flow (NAME-FLOW) into the function being written -> the last word of its blocks
            in PART-LAST[K]"
           (declare (type ,(s "XL") x) (type u32 k))
           (,(s "FLOW") x (aref (,(s "PART-END") x) k) (aref (,(s "PART-ENTRY") x) k))
           (let ((last 0))
             (declare (type u32 last))
             (dotimes (b (,(s "NBLOCKS") x))
               (unless (= b (,(s "EXITB") x))
                 (setq last (max last (aref (,(s "B-END") x) b)))))
             (setf (aref (,(s "PART-LAST") x) k) last))
           nil)

         (defun ,(s "WALK") (x)
           "the parts into the body function, in order: one part is the body itself; with more, each
            part is a function that the body calls, so the end of part k (its return) goes on to part
            k + 1 (the same registers and outputs: one lane's), and the last one's ends the program"
           (declare (type ,(s "XL") x))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (np (min (,(s "PARTS") x) 4)) (fallback 0))
             (declare (type u32 np) (type u8 fallback))
             (if (<= np 1)
                 (,(s "PART-FLOW") x 0)
                 (progn
                   (dotimes (k np)
                     (setf (aref (,(s "PART-FN") x) k) (isa.spirv::spv-id m))
                     (isa.spirv::sps-call sh (aref (,(s "PART-FN") x) k)))
                   (dotimes (k np)
                     (when (= (,(s "WHY") x) 0)
                       (isa.spirv::sps-begin-function sh (aref (,(s "PART-FN") x) k))
                       (,(s "PART-FLOW") x k)
                       (setq fallback (max fallback (,(s "FALLBACK") x)))))
                   (setf (,(s "FALLBACK") x) fallback))))
           nil)

         (defun ,(s "HARNESS-BASE") (x)
           "the id of 256 g, the first word of this invocation's (g's) uints in the harness's storage buffer"
           (declare (type ,(s "XL") x))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (u32 (isa.spirv::sps-t-u32 sh)))
             (when (= (,(s "BUF") x) 0)
               (let* ((rt (isa.spirv:spv-op m OpTypeRuntimeArray :new u32))
                      (st (isa.spirv:spv-op m OpTypeStruct :new rt))
                      (ptr (isa.spirv:spv-op m OpTypePointer :new 'Uniform st))
                      (v3 (isa.spirv::sps-v3u32 sh))
                      (pg (isa.spirv:spv-op m OpTypePointer :new 'Input v3)))
                 (isa.spirv:spv-op m OpDecorate rt 'ArrayStride 4)
                 (isa.spirv:spv-op m OpMemberDecorate st 0 'Offset 0)
                 (isa.spirv:spv-op m OpDecorate st 'BufferBlock)
                 (when (= (,(s "P-UNI") x) 0)
                   (setf (,(s "P-UNI") x) (isa.spirv:spv-op m OpTypePointer :new 'Uniform u32)))
                 (setf (,(s "BUF") x) (isa.spirv:spv-op-in m :types OpVariable ptr :new 'Uniform)
                       (,(s "GID") x) (isa.spirv:spv-op-in m :types OpVariable pg :new 'Input)
                       (,(s "T-V3U32") x) v3)
                 (isa.spirv:spv-op m OpDecorate (,(s "BUF") x) 'DescriptorSet 2)
                 (isa.spirv:spv-op m OpDecorate (,(s "BUF") x) 'Binding 0)
                 (isa.spirv:spv-op m OpDecorate (,(s "GID") x) 'BuiltIn 'GlobalInvocationId)
                 ;; the entry point lists it (SPS-FINISH)
                 (setf (isa.spirv::sps-gid sh) (,(s "GID") x))))
             (let ((g (isa.spirv:spv-op m OpCompositeExtract u32 :new
                                        (isa.spirv:spv-op m OpLoad (,(s "T-V3U32") x) :new (,(s "GID") x)) 0)))
               (isa.spirv:spv-op m OpIMul u32 :new g (isa.spirv::sps-u32 sh 256)))))

         (defun ,(s "HARNESS-AT") (x base word)
           "a pointer to uint BASE + WORD of the harness's storage buffer"
           (declare (type ,(s "XL") x) (type u32 base word))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)))
             (isa.spirv:spv-op m OpAccessChain (,(s "P-UNI") x) :new (,(s "BUF") x) (isa.spirv::sps-u32 sh 0)
                               (isa.spirv:spv-op m OpIAdd (isa.spirv::sps-t-u32 sh) :new base
                                                 (isa.spirv::sps-u32 sh word)))))

         (defun ,(s "HARNESS-IO") (x out)
           "OUT 0: the variables of the registers and slots that the program uses from the harness's input
            words; 1: each variable into its output word, the input word where the program made none"
           (declare (type ,(s "XL") x) (type u1 out))
           (let* ((sh (,(s "SH") x)) (m (isa.spirv::sps-m sh)) (u32 (isa.spirv::sps-t-u32 sh))
                  (base (,(s "HARNESS-BASE") x)))
             (dotimes (k 128)
               (let ((var (cond ((< k ,hregs) (if (and ,(if gzero `(/= k ,gzero) t) (< k ,gcount))
                                                   (aref (,(s "GPR") x) k)
                                                   0))
                                (t (aref (,(s "SLOTS") x) (- k ,hregs))))))
                 (declare (type u32 var))
                 (cond ((and (= out 0) (/= var 0))
                        (isa.spirv:spv-op m OpStore var (isa.spirv:spv-op m OpLoad u32 :new (,(s "HARNESS-AT") x base k))))
                       ((= out 1)
                        (isa.spirv:spv-op m OpStore (,(s "HARNESS-AT") x base (+ 128 k))
                                          (if (= var 0)
                                              (isa.spirv:spv-op m OpLoad u32 :new (,(s "HARNESS-AT") x base k))
                                              (isa.spirv:spv-op m OpLoad u32 :new var)))))))
             nil))

         (defun ,(s "TRANSLATE-ENV") (x harness)
           "the parts of NAME-CODE under host NAME-ENV -> the module's word count in NAME-WORDS, 0 when it
            was refused; HARNESS 0: a module of NAME-STAGE with NAME-IFACE as its interface"
           (declare (type ,(s "XL") x) (type u1 harness))
           (let* ((sh (,(s "SH") x)) (env (,(s "ENV") x)))
             (declare (type u8 env) (ignorable env))
             (isa.spirv::sps-begin sh (if (= harness 1) (gfx-code shade-stage vertex) (,(s "STAGE") x)))
             (let ((f (isa.spirv::sps-iface sh)) (g (,(s "IFACE") x)))
               (dotimes (i 32)
                 (setf (aref (sif-in-kind f) i) (aref (sif-in-kind g) i) (aref (sif-in-index f) i) (aref (sif-in-index g) i)
                       (aref (sif-in-interp f) i) (aref (sif-in-interp g) i)
                       (aref (sif-out-kind f) i) (aref (sif-out-kind g) i) (aref (sif-out-index f) i) (aref (sif-out-index g) i))))
             (setf (,(s "FLOATS") x) 0)
             ;; the module's float modes: its host's environment, where it computes with a float
             (setf (isa.spirv::sps-nan-preserve sh)
                   (case env ,@(loop for e in entries for k from 0
                                     collect `(,k ,(if (member :nan-preserve (spvxl-modes (third e))) 1 0)))
                     (otherwise 0))
                   (isa.spirv::sps-denorm sh)
                   (case env ,@(loop for e in entries for k from 0
                                     collect `(,k ,(case (getf (third e) :denorm) (:preserve 1) (:flush 2) (t 0))))
                     (otherwise 0))
                   (,(s "MODES-MISSING") x)
                   (case env ,@(loop for e in entries for k from 0 collect `(,k ,(fifth e))) (otherwise 0))
                   (,(s "RELAXED") x) 0)
             (setf (isa.spirv::sps-harness sh) harness
                   (,(s "WHY") x) 0 (,(s "FAIL-PC") x) 0 (,(s "FAIL-OP") x) -1 (,(s "COUNT") x) 0
                   (,(s "P-UNI") x) 0 (,(s "BANK-PTR") x) 0 (,(s "BUF") x) 0 (,(s "GID") x) 0
                   (,(s "BANK-MASK") x) 0 (,(s "SBUF") x) 0)
             (dotimes (i ,out-count) (setf (aref (,(s "OUTS") x) i) 0))
             (dotimes (i 20) (setf (aref (,(s "TEX-WORD") x) i) #xFFFFFFFF))
             (setf (,(s "TEX-USED") x) 0 (,(s "TEX-ID") x) 0)
             (dotimes (i ,gcount) (setf (aref (,(s "GPR") x) i) 0))
             (dotimes (i ,(max nslots 1)) (setf (aref (,(s "SLOTS") x) i) 0))
             (dotimes (i 64) (setf (aref (,(s "BANKS") x) i) 0))
             (let* ((m (isa.spirv::sps-m sh))
                    (init (isa.spirv::spv-id m)) (body (isa.spirv::spv-id m)) (fini (isa.spirv::spv-id m)))
               (setf (,(s "P-PRIV") x) (isa.spirv:spv-op m OpTypePointer :new 'Private (isa.spirv::sps-t-u32 sh)))
               (isa.spirv::sps-call sh init)
               (isa.spirv::sps-call sh body)
               (isa.spirv::sps-call sh fini)
               (isa.spirv::sps-begin-function sh body)
               (,(s "WALK") x)
               (when (= (,(s "RECONVERGE") x) 1)
                 (isa.spirv:spv-op m OpExtension "SPV_KHR_maximal_reconvergence")
                 (isa.spirv:spv-op m OpExecutionMode (isa.spirv::sps-main sh) 'MaximallyReconvergesKHR))
               (isa.spirv::sps-begin-function sh init)
               (when (= harness 1) (,(s "HARNESS-IO") x 0))
               (isa.spirv::sps-begin-function sh fini)
               (if (= harness 1) (,(s "HARNESS-IO") x 1) (,(s "OUTPUTS") x)))
             (when (= (,(s "FLOATS") x) 0)
               (setf (isa.spirv::sps-nan-preserve sh) 0 (isa.spirv::sps-denorm sh) 0 (,(s "MODES-MISSING") x) 0))
             (let ((k (isa.spirv::sps-finish sh (,(s "WORDS") x))))
               (setf (,(s "COUNT") x) (if (= (,(s "WHY") x) 0) k 0))
               (,(s "COUNT") x))))

         (defun ,(s "TRANSLATE") (x n entry harness)
           "words ENTRY .. N - 1 of NAME-CODE, one part -> NAME-TRANSLATE-PARTS's"
           (declare (type ,(s "XL") x) (type u32 n entry) (type u1 harness))
           (setf (,(s "PARTS") x) 1 (aref (,(s "PART-ENTRY") x) 0) entry (aref (,(s "PART-END") x) 0) n)
           (,(s "TRANSLATE-PARTS") x harness))

         (defun ,(s "TRANSLATE-PARTS") (x harness)
           "the parts of NAME-CODE (NAME-PARTS, -PART-ENTRY, -PART-END) -> the module's word count in
            NAME-WORDS, 0 when it was refused: under each host in turn, the first that covers every
            instruction (step 9's G9: a program whose float instructions all flush is written under
            DenormFlushToZero where that host comes first, a program with one that does not under
            DenormPreserve)"
           (declare (type ,(s "XL") x) (type u1 harness))
           (let ((k 0) (count 0))
             (declare (type u8 k) (type u32 count))
             (loop
               (setf (,(s "ENV") x) k)
               (setq count (,(s "TRANSLATE-ENV") x harness))
               (when (or (/= count 0) (>= (+ k 1) ,(length entries))
                         (not (or (= (,(s "WHY") x) ,+spvxl-why-plan+) (= (,(s "WHY") x) ,+spvxl-why-float+))))
                 (return count))
               (setq k (+ k 1)))))))))))
