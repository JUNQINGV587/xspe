;;;; spv.lisp - the SPIR-V host layer: SPIR-V operations on four 32-bit lanes as tiles, for every guest.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A pair onto SPIR-V (spuspv.lisp, rsxspv.lisp) covers a guest's lane
;;;; body (one lane of a VMAP: LANE-MAP, guest.lisp) with these tiles. A tile
;;;; is one SPIR-V operation instance on a four-lane vector, its lane body
;;;; taken from the operation's DEFSPV semantics (SPV-SEM-LAMBDA), with a
;;;; lane kind for its result and each operand:
;;;;
;;;;   :u32   a 32-bit integer lane (uvec4)
;;;;   :f32   a 32-bit float lane, as its bits (vec4)
;;;;   :bool  a boolean lane, 0 or 1 (bvec4)
;;;;
;;;; priced by the build's GPU cost model (docs/cost.md), an operation it
;;;; cannot run priced out. The integer set (SPV-INT-TILES) and the float set
;;;; (SPV-FLOAT-TILES, under the float environment a pair's modules declare)
;;;; come from the one builder (SPV-TILE). SPV-OPERAND-VALUE is how a tile
;;;; sees an operand (PLAN-EXPR's OPERAND).
;;;;
;;;; Scalar tiles: the same operations on one lane (LANES 1: uint, float,
;;;; bool), for a guest whose invocation is one lane (SM53: one 32-bit lane
;;;; for each invocation). Their bodies are the operations' DEFSPV semantics
;;;; on the scalar type, so the cover matches them as the vector ones; their
;;;; price is the scalar type's.
;;;;
;;;; The scalar host (SPV-SCALAR-HOST, the table :spv-scalar) is the SPIR-V
;;;; view of a DEFINSN guest for the generic front (front.lisp): each of the
;;;; guest's registers, register files' registers and state slots of 32 bits
;;;; or less is a uint SSA value, a leaf (:reg f), (:rf F n) or (:slot s); a
;;;; predicate bit or a flag is a bit of its slot, which the cover reads into
;;;; a bool where a tile takes one (OpINotEqual of OpBitwiseAnd, or what is
;;;; cheaper); what a guest instruction knows when it is translated (its
;;;; fields, PC, a constant) is a constant leaf, and so is a word of a
;;;; guest's global word array at such an index (a constant buffer's word,
;;;; SPV-SCALAR-ARRAY-WORD-P); a guard is the front's
;;;; (static guards, variants) or a select in the plan. Every write is a
;;;; uint (:u32) and a store an effect. Where a value lives is the run-time
;;;; translator's choice, not the view's: spvxl.lisp's (step 9c) keeps each
;;;; register and slot in a Private variable. The identities the cover also
;;;; tries (SPV-SCALAR-ALTERNATIVES): a bit as a field of one bit, a value of
;;;; one bit as a bool (its test against 0), an array word wrapped to 32
;;;; bits or more as the word.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(spv-lane-type spv-tile spirv-int-ops spv-int-tiles spv-float-tiles spv-tile-cost
            spv-operand-value *spv-float-rules* spv-float-body spv-float-leaf-p spv-emit-step spv-float-host
            spv-scalar-int-tiles spv-scalar-float-tiles spv-scalar-tile-cost spv-scalar-leaf-p
            spv-scalar-write-kind spv-scalar-alternatives spv-scalar-array-word-p spv-scalar-host spv-window-tiles spv-scalar-mem-tiles))

  ;; SPIR-V's SPV-VMAP, a vmap of any lane count and widths, counts as
  ;; vocabulary: it is a core candidate
  (pushnew "SPV-VMAP" *vocabulary-macros* :test #'string=)

  (defun spv-lane-type (kind &optional (lanes 4))
    "the SPIR-V type of lane KIND: a vector of four, or with LANES 1 the scalar"
    (if (= lanes 1)
        (ecase kind (:u32 'isa.spirv::i32) (:f32 'isa.spirv::f32) (:bool 'isa.spirv::bool))
        (ecase kind (:u32 'isa.spirv::v4i32) (:f32 'isa.spirv::v4f32) (:bool 'isa.spirv::v4bool))))

  (defun spv-lambda-body (l lanes)
    "-> the params and the body of one lane of L, an instantiated semantics
     (SPV-SEM-LAMBDA): its vmap's lane (LANE-LAMBDA), or with LANES 1 the
     lambda's own"
    (let ((form (car (last (cddr l)))))
      (if (= lanes 1)
          (values (second l) form)
          (lane-lambda form))))

  (defparameter *spv-float-rules*
    `((precision (w n x) (isa.spirv::spv-ulp w n x) x)
      (inherited (w x) (isa.spirv::spv-inexact w x) x)
      ;; a guard whose result is the operation's own (x / 0, 1 / sqrt(0))
      (same-result (c x) (if c x x) x)
      (square-root (x) (if (and (= (fsign :f32 x) 1) (not (fzero-p :f32 x))) (fdefault-nan :f32) (fsqrt :f32 :rne x))
       (fsqrt :f32 :rne x)))
    "(name vars pattern replacement): the SPIR-V float semantics under a
     module's float environment (denormals and NaNs preserved) in the
     spelling of the plain primitive; each is an IEEE identity (checked by
     tests/isel/rsxspv.lisp)")

  (defun apply-float-rules (x)
    (let ((x (if (and (consp x) (not (eq (car x) 'quote))) (mapcar #'apply-float-rules x) x)))
      (dolist (r *spv-float-rules* x)
        (destructuring-bind (name vars pattern replacement) r
          (declare (ignore name))
          (let ((b (unify pattern x vars nil)))
            (unless (eq b :fail)
              (return (apply-float-rules (sublis b replacement)))))))))

  (defun spv-float-body (op rtype ops fenv &optional (lanes 4))
    "-> params and the lane body of SPIR-V operation OP, under the float
     environment FENV, as the matcher sees it: *SPV-FLOAT-RULES* applied,
     float constants as their bits; LANES 1 for a scalar RTYPE"
    (let* ((l (isa.spirv:spv-sem-lambda op rtype :ops ops :fenv fenv))
           (l (canon (apply-float-rules l))))
      (multiple-value-bind (params body) (spv-lambda-body l lanes)
        (and params (values params (float-literals body))))))

  (defun spv-tile (op rkind okinds &key fenv (lanes 4) (ops (mapcar (lambda (k) (spv-lane-type k lanes)) okinds)))
    "the tile of SPIR-V operation OP with result lane RKIND and operand
     lanes OKINDS (nil: as many RKIND lanes as its lane body takes; OPS: the
     operand types its semantics is instantiated with, nil for the result's;
     FENV: the float environment, for a float operation; LANES: 4, or 1 for
     the scalar operation), or nil when its lane body is not one form or,
     for a float operation, is undefined"
    (multiple-value-bind (params body)
        (if fenv
            (spv-float-body op (spv-lane-type rkind lanes) ops fenv lanes)
            (spv-lambda-body (canon (isa.spirv:spv-sem-lambda op (spv-lane-type rkind lanes) :ops ops)) lanes))
      (and params (not (and fenv (mentions-p body '(undefined undefined-behavior))))
           (append (list :op op :rkind rkind :params params
                         :okinds (or okinds (mapcar (constantly rkind) params)) :body body)
                   (and (= lanes 1) (list :lanes 1))))))

  (defun spirv-int-ops (&optional (type 'isa.spirv::v4i32))
    "(name . lambda) of the SPIR-V operations with integer lane semantics on
     a uvec4 (or TYPE, the scalar uint), one type for operands and result,
     sorted by name"
    (let ((r nil))
      (dolist (i isa.spirv::*spv-inst-list*)
        (let ((sem (isa.spirv::spvi-sem i)))
          (when (and sem (null (isa.spirv::spvi-set i))
                     (assoc :int (isa.spirv::spvs-clauses sem))
                     (null (isa.spirv::spvs-expander sem))
                     ;; comparisons yield bool vectors, not a uvec4
                     (not (search "Relational" (isa.spirv::spvi-class i)))
                     ;; one type for operands and result (conversions need two)
                     (not (eq (third (assoc :int (isa.spirv::spvs-clauses sem))) :require))
                     (not (mentions-p (isa.spirv::spvs-clauses sem)
                                      (list (find-symbol "SPV-MEMBERS" :isa.spirv))))
                     (every (lambda (p) (and (not (isa.spirv::spv-literal-kind-p (second p)))
                                             (not (eq (third p) :rest))))
                            (isa.spirv::spvs-params sem)))
            (push (cons (isa.spirv::spvi-name i)
                        (canon (isa.spirv:spv-sem-lambda (isa.spirv::spvi-name i) type)))
                  r))))
      (sort r #'string< :key #'car)))

  (defvar *spv-int-tiles* nil)

  (defun spv-int-tiles ()
    "integer operations on uvec4, comparisons to bvec4, selects and logical
     operations on bvec4"
    (or *spv-int-tiles*
        (setq *spv-int-tiles*
              (remove nil
                      (append
                       (mapcar (lambda (o)
                                 (multiple-value-bind (params body) (lane-lambda (car (last (cddr (cdr o)))))
                                   (and params (list :op (car o) :rkind :u32 :params params
                                                     :okinds (mapcar (constantly :u32) params) :body body))))
                               (spirv-int-ops))
                       (mapcar (lambda (op) (spv-tile op :bool '(:u32 :u32)))
                               '("OpIEqual" "OpINotEqual" "OpUGreaterThan" "OpUGreaterThanEqual"
                                 "OpULessThan" "OpULessThanEqual" "OpSGreaterThan" "OpSGreaterThanEqual"
                                 "OpSLessThan" "OpSLessThanEqual"))
                       (list (spv-tile "OpSelect" :u32 '(:bool :u32 :u32))
                             (spv-tile "OpLogicalNot" :bool '(:bool) :ops nil)
                             (spv-tile "OpLogicalAnd" :bool '(:bool :bool) :ops nil)
                             (spv-tile "OpLogicalOr" :bool '(:bool :bool) :ops nil)))))))

  (defvar *spv-float-tiles* nil "((fenv . tiles) ...)")

  (defun spv-float-tiles (fenv)
    "float operations on vec4, ordered comparisons to bvec4, the select, the logical operations on bvec4,
     under the float environment FENV"
    (or (cdr (assoc fenv *spv-float-tiles* :test #'equal))
        (let ((tiles (remove nil
                             (append
                              (mapcar (lambda (op) (spv-tile op :f32 '(:f32 :f32) :fenv fenv))
                                      '("OpFAdd" "OpFSub" "OpFMul" "OpFDiv" (glsl "Pow")))
                              (mapcar (lambda (op) (spv-tile op :f32 '(:f32) :fenv fenv))
                                      '("OpFNegate" (glsl "FAbs") (glsl "Floor") (glsl "Sqrt") (glsl "InverseSqrt")
                                        (glsl "Exp2") (glsl "Log2") (glsl "Sin") (glsl "Cos")))
                              (mapcar (lambda (op) (spv-tile op :bool '(:f32 :f32) :fenv fenv))
                                      '("OpFOrdEqual" "OpFOrdNotEqual" "OpFUnordNotEqual" "OpFOrdLessThan"
                                        "OpFOrdGreaterThan" "OpFOrdLessThanEqual" "OpFOrdGreaterThanEqual"))
                              (list (spv-tile "OpSelect" :f32 '(:bool :f32 :f32) :fenv fenv)
                                    ;; the logical operations on the comparisons' bvec4s
                                    (spv-tile "OpLogicalNot" :bool '(:bool) :ops nil)
                                    (spv-tile "OpLogicalAnd" :bool '(:bool :bool) :ops nil)
                                    (spv-tile "OpLogicalOr" :bool '(:bool :bool) :ops nil))))))
          (push (cons fenv tiles) *spv-float-tiles*)
          tiles)))

  (defun spv-tile-cost (op kind)
    "the build-time GPU cost model (docs/cost.md), in cost units, of SPIR-V
     operation OP with result lane KIND; an operation the model cannot run
     is priced out"
    (let ((f (find-symbol "SPV-OP-COST-UNITS" :isa.spirv)))
      (if (and f (fboundp f))
          (or (funcall f op (spv-lane-type kind)) 1000000)
          1)))

  (defun spv-operand-value (kind x)
    "operand X as a tile sees it, for an operand of lane KIND (PLAN-EXPR's
     OPERAND): a 32-bit lane its 32 bits, a boolean lane its 0 or 1"
    (if (member kind '(:u32 :f32)) `(wrap 32 ,x) x))

  (defun spv-float-leaf-p (expr kind leaves)
    "a free operand of a float lane: a lane variable or a constant's bits"
    (and (eq kind :f32) (or (member expr leaves) (integerp expr))))

  (defun spv-emit-step (step type-of)
    "the form writing one SSA step (%n op args...) of a plan in the SPIR-V
     module of SH (a shade builder), its result type (TYPE-OF op)"
    (destructuring-bind (var op &rest args) step
      (declare (ignore var))
      (when (and (consp op) (eq (car op) :window))
        (error "the window's accesses are emitted by the translator of step 9c, not here"))
      (let ((type (funcall type-of op)))
        (if (consp op)
            `(isa.spirv::sps-glsl sh ,(intern (string-upcase (second op)) :isel) ,type ,@args)
            `(isa.spirv:spv-op (isa.spirv::sps-m sh) ,(intern (string-upcase op) :isa.spirv) ,type :new ,@args)))))

  ;; the host tables (tile.lisp): the integer set, and the float set under a
  ;; module's float environment
  (define-isel-host :spv-int
    :tiles spv-int-tiles :cost spv-tile-cost :operand spv-operand-value :emitter spv-emit-step)

  (defun spv-float-host (fenv)
    "the host table of the float tiles under the float environment FENV"
    (list :tiles (lambda () (spv-float-tiles fenv)) :leaf-p #'spv-float-leaf-p :cost #'spv-tile-cost
          :operand #'spv-operand-value :emitter #'spv-emit-step))

  ;; ---- scalar tiles (header) -----------------------------------------------------

  (defvar *spv-scalar-int-tiles* nil)

  (defun spv-scalar-int-tiles ()
    "SPV-INT-TILES's set on the scalar types: integer operations on uint,
     comparisons to bool, the select and the logical operations on bool"
    (or *spv-scalar-int-tiles*
        (setq *spv-scalar-int-tiles*
              (remove nil
                      (append
                       (mapcar (lambda (o)
                                 (multiple-value-bind (params body) (spv-lambda-body (cdr o) 1)
                                   (and params (list :op (car o) :rkind :u32 :params params
                                                     :okinds (mapcar (constantly :u32) params) :body body
                                                     :lanes 1))))
                               (spirv-int-ops 'isa.spirv::i32))
                       (mapcar (lambda (op) (spv-tile op :bool '(:u32 :u32) :lanes 1))
                               '("OpIEqual" "OpINotEqual" "OpUGreaterThan" "OpUGreaterThanEqual"
                                 "OpULessThan" "OpULessThanEqual" "OpSGreaterThan" "OpSGreaterThanEqual"
                                 "OpSLessThan" "OpSLessThanEqual"))
                       (list (spv-tile "OpSelect" :u32 '(:bool :u32 :u32) :lanes 1)
                             (spv-tile "OpLogicalNot" :bool '(:bool) :ops nil :lanes 1)
                             (spv-tile "OpLogicalAnd" :bool '(:bool :bool) :ops nil :lanes 1)
                             (spv-tile "OpLogicalOr" :bool '(:bool :bool) :ops nil :lanes 1)
                             (spv-tile "OpLogicalNotEqual" :bool '(:bool :bool) :ops nil :lanes 1)))))))

  (defvar *spv-scalar-float-tiles* nil "((fenv . tiles) ...)")

  (defun spv-scalar-float-tiles (fenv)
    "SPV-FLOAT-TILES's set on the scalar types, under the float environment FENV"
    (or (cdr (assoc fenv *spv-scalar-float-tiles* :test #'equal))
        (let ((tiles (remove nil
                             (append
                              (mapcar (lambda (op) (spv-tile op :f32 '(:f32 :f32) :fenv fenv :lanes 1))
                                      '("OpFAdd" "OpFSub" "OpFMul" "OpFDiv" (glsl "Pow")))
                              (mapcar (lambda (op) (spv-tile op :f32 '(:f32) :fenv fenv :lanes 1))
                                      '("OpFNegate" (glsl "FAbs") (glsl "Floor") (glsl "Sqrt") (glsl "InverseSqrt")
                                        (glsl "Exp2") (glsl "Log2") (glsl "Sin") (glsl "Cos")))
                              (mapcar (lambda (op) (spv-tile op :bool '(:f32 :f32) :fenv fenv :lanes 1))
                                      '("OpFOrdEqual" "OpFOrdNotEqual" "OpFUnordNotEqual" "OpFOrdLessThan"
                                        "OpFOrdGreaterThan" "OpFOrdLessThanEqual" "OpFOrdGreaterThanEqual"))
                              (list (spv-tile "OpSelect" :f32 '(:bool :f32 :f32) :fenv fenv :lanes 1))))))
          (push (cons fenv tiles) *spv-scalar-float-tiles*)
          tiles)))

  (defun spv-scalar-tile-cost (op kind)
    "SPV-TILE-COST of OP on the scalar type of KIND; a window tile's
     (:window op...) the sum of its operations' on uint"
    (let ((f (find-symbol "SPV-OP-COST-UNITS" :isa.spirv)))
      (cond ((not (and f (fboundp f))) 1)
            ((and (consp op) (eq (car op) :window))
             (reduce #'+ (mapcar (lambda (o) (or (funcall f o 'isa.spirv::i32) 1000000)) (cdr op))))
            (t (or (funcall f op (spv-lane-type kind 1)) 1000000)))))

  ;; ---- the storage-buffer window (header, isa/spirv/mem.lisp) -------------------
  ;; The guest's flat memory is a storage buffer of one uint run-time array
  ;; at offset 0 (step 9's Q9 (a)): its byte at offset a is the guest's at
  ;; address a, little-endian as the guest's (DEFMEM :order :le). A word
  ;; access is OpShiftRightLogical of the address by 2, OpAccessChain to that
  ;; element, and OpLoad or OpStore; its meaning comes from those DEFSPVs
  ;; composed, and its reads and writes of the window are the host memory
  ;; forms the prover and HOST-MEMORY-MODEL know (host.lisp's X86-MEM and
  ;; X86-STORE: the w-bit little-endian value at a guest offset, which the
  ;; window is). So a word access is at A's word, A with its low two bits
  ;; clear: a guest access the cover cannot show aligned is not covered.

  (defparameter *spv-window-ptr* '(:ptr :storage-buffer (:struct (:array 0 isa.spirv::i32))))

  (defun spv-window-address (a)
    "the offset of the word OpShiftRightLogical A by 2 and OpAccessChain lead to"
    (let ((shr (canon (isa.spirv:spv-sem-lambda "OpShiftRightLogical" 'isa.spirv::i32)))
          (chain (isa.spirv:spv-sem-lambda "OpAccessChain" '(:ptr :storage-buffer isa.spirv::i32)
                                           :ops (list *spv-window-ptr* 'isa.spirv::i32 'isa.spirv::i32)
                                           :lits '(0 nil))))
      (sublis (list (cons (first (second chain)) 0)
                    (cons (third (second chain)) (sublis (mapcar #'cons (second shr) (list a 2))
                                                         (car (last shr)))))
              (car (last chain)))))

  (defun spv-window-form (form)
    "FORM with the window's reads and writes (SPV-SPACE-READ and -WRITE of
     :storage-buffer) as the host memory forms (header)"
    (cond ((atom form) form)
          ((and (eq (car form) 'isa.spirv::spv-space-read) (eq (second form) :storage-buffer))
           `(x86-mem ,(third form) ,(spv-window-form (fourth form))))
          ((and (eq (car form) 'isa.spirv::spv-space-write) (eq (second form) :storage-buffer))
           `(x86-store ,(third form) ,(spv-window-form (fourth form)) ,(spv-window-form (fifth form))))
          (t (mapcar #'spv-window-form form))))

  (defun spv-window-tiles ()
    "the word load and the word store through the window (header): a load's
     operand is the address, a store's the address and the value"
    (let* ((addr (spv-window-address 'addr))
           (load (isa.spirv:spv-sem-lambda "OpLoad" 'isa.spirv::i32 :ops '((:ptr :storage-buffer isa.spirv::i32))))
           (store (isa.spirv:spv-sem-lambda "OpStore" 'isa.spirv::void
                                            :ops '((:ptr :storage-buffer isa.spirv::i32) isa.spirv::i32))))
      ;; :spec the DEFSPVs composed, :body the same with the address as
      ;; A's word (proved equal in the test isel_sm53spv), the form a
      ;; guest's aligned access has
      (list (list :op '(:window "OpShiftRightLogical" "OpAccessChain" "OpLoad") :rkind :u32
                  :params '(addr) :okinds '(:u32) :lanes 1
                  :spec (spv-window-form (sublis (list (cons (first (second load)) addr)) (car (last load))))
                  :body '(x86-mem 32 (logand (wrap 32 addr) #xFFFFFFFC)))
            (list :op '(:window "OpShiftRightLogical" "OpAccessChain" "OpStore") :rkind :effect
                  :params '(addr value) :okinds '(:u32 :u32) :lanes 1
                  :spec (spv-window-form
                         (sublis (list (cons (first (second store)) addr) (cons (second (second store)) 'value))
                                 ;; OpStore's form is (progn writes nil): the effect is the write
                                 (second (car (last store)))))
                  :body '(x86-store 32 (logand (wrap 32 addr) #xFFFFFFFC) (wrap 32 value))))))

  ;; ---- the scalar host: the SPIR-V view of a DEFINSN guest (header) -------------

  (defun spv-scalar-leaf-p (expr kind leaves)
    "a free operand of the SPIR-V view (header): for a uint, a register
     ((:reg f), (:rf F n)), a state slot ((:slot s)), an integer of 32 bits
     or what the instruction knows when it is translated (*STATIC-P*, a
     constant); for a bool, the constants 0 and 1"
    (declare (ignore leaves))
    (case kind
      (:u32 (or (and (integerp expr) (<= 0 expr #xFFFFFFFF))
                (and (consp expr) (member (car expr) '(:reg :rf :slot)))
                (spv-scalar-array-word-p expr)
                ;; a field (a symbol) or a form of fields and constants
                (and (or (symbolp expr) (consp expr)) *static-p* (funcall *static-p* expr)
                     (not (mentions-p expr '(if))))))
      (:bool (and (integerp expr) (<= 0 expr 1)))
      (t nil)))

  (defun spv-scalar-array-word-p (expr)
    "is EXPR a word of a guest's global array of 32-bit words at an index
     known when the instruction is translated, (aref *array* index)? It is a
     uint leaf (header): SM53's constant buffer word c[bank][offset]. Where
     the array lives in the module is the translator's (spvxl.lisp, :arrays)"
    (and (consp expr) (eq (car expr) 'aref) (= (length expr) 3)
         (symbolp (second expr)) (boundp (second expr))
         (typep (symbol-value (second expr)) '(simple-array (unsigned-byte 32) (*)))
         *static-p* (funcall *static-p* (third expr))))

  (defun spv-scalar-alternatives (expr kind)
    "the forms the SPIR-V view also covers EXPR as (the host's
     :alternatives): the vocabulary's, and a bit of a value, (bit-at x k), as
     a field of one bit, (bit-field x k 1), which OpBitFieldUExtract reads
     (a predicate of PR, a flag of CC); a word of a guest's array
     (SPV-SCALAR-ARRAY-WORD-P) wrapped to 32 bits or more, the word; a
     value of one bit where a bool is read (OpSelect's condition), its test
     against 0, (b2i (/= x 0)), which OpINotEqual makes (a predicate of PR
     read by SEL). Each an identity"
    (let ((out (vocabulary-alternatives expr kind)))
      (cond ((and (eq kind :bool) (not (integerp expr)) (not (and (consp expr) (eq (car expr) 'b2i)))
                  (eql (uwidth expr) 1))
             (cons `(b2i (/= ,expr 0)) out))
            ((and (consp expr) (eq (car expr) 'bit-at) (= (length expr) 3))
             (cons `(bit-field ,(second expr) ,(third expr) 1) out))
            ((and (consp expr) (eq (car expr) 'wrap) (integerp (second expr)) (>= (second expr) 32)
                  (spv-scalar-array-word-p (third expr)))
             (cons (third expr) out))
            (t out))))

  (defun spv-scalar-write-kind (target)
    "the cover's kind of a write to TARGET in the SPIR-V view (header): a
     store an effect, every register and slot a uint"
    (if (member (car target) '(:store :sstore)) :effect :u32))

  (defun spv-scalar-host (&optional fenv)
    "the host table of the SPIR-V view (header): the scalar integer tiles,
     and with the float environment FENV the scalar float tiles"
    (list :tiles (if fenv
                     (lambda () (append (spv-scalar-int-tiles) (spv-window-tiles) (spv-scalar-float-tiles fenv)))
                     #'spv-scalar-mem-tiles)
          :leaf-p #'spv-scalar-leaf-p :cost #'spv-scalar-tile-cost :operand #'spv-operand-value
          :write-kind #'spv-scalar-write-kind :alternatives #'spv-scalar-alternatives :emitter #'spv-emit-step
          :memory '(:order :le :read x86-mem :write x86-store :address-width 32)))

  (defvar *spv-scalar-mem-tiles* nil)

  (defun spv-scalar-mem-tiles ()
    "the scalar integer tiles and the window's"
    (or *spv-scalar-mem-tiles*
        (setq *spv-scalar-mem-tiles* (append (spv-scalar-int-tiles) (spv-window-tiles)))))

  (define-isel-host :spv-scalar
    :tiles spv-scalar-mem-tiles :leaf-p spv-scalar-leaf-p :cost spv-scalar-tile-cost
    :operand spv-operand-value :write-kind spv-scalar-write-kind :alternatives spv-scalar-alternatives
    :emitter spv-emit-step
    :memory (:order :le :read x86-mem :write x86-store :address-width 32)))
