;;;; rdna.lisp - the ROCm host layer: RDNA's VALU operations on one 32-bit lane as tiles, for a guest whose invocation is one lane.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ROCm runs AMD GPU code: an RDNA (gfx10) code object launched through
;;;; the HSA runtime. This is its host table for the generic front
;;;; (front.lisp), as spv.lisp's :spv-scalar is SPIR-V's: a guest whose
;;;; invocation is one lane (SM53) is one lane of a wave here, each of its
;;;; registers a VGPR. A tile is one VALU opcode, its lane body the opcode's
;;;; semantics (ISA.RDNA's DEFRDNASEM, read from the RDNA 2 guide by
;;;; tools/gcngen and checked on the device by rdna_sem_gpu), with the lane
;;;; kinds of spv.lisp:
;;;;
;;;;   :u32   a 32-bit lane (a VGPR)
;;;;   :bool  a lane's bit of a mask (VCC or an SGPR of wave32), 0 or 1
;;;;
;;;; The tiles are every opcode RDNA-INT-VALU accepts (32-bit integer VALU
;;;; operations that read their sources and VCC and write D): the sources
;;;; are :u32 operands S0 ... S(n-1); VCC, where an opcode reads it
;;;; (v_cndmask_b32), a :bool operand after them; a compare's result is
;;;; :bool. A lane's VCC bit is 0 or 1, so the semantics' (/= vcc 0) is
;;;; written (= vcc 1), the spelling of the cover's other selects (an
;;;; identity on a :bool operand).
;;;;
;;;; The guest's view (what a leaf is, the identities the cover also tries,
;;;; the kind of a write) is the one every scalar GPU host shares, and
;;;; spv.lisp has it: SPV-SCALAR-LEAF-P, SPV-SCALAR-ALTERNATIVES,
;;;; SPV-SCALAR-WRITE-KIND, SPV-OPERAND-VALUE; this host takes them as they
;;;; are. Memory (LDG, STG) has no tiles here yet: a guest access is not
;;;; covered.
;;;;
;;;; The price of a tile is its ucas class's (docs/cost.md) under the
;;;; build's GPU cost model, as SPV-OP-CLASS prices a SPIR-V operation: the
;;;; RX 6700 XT's (navi22, RDNA 2) here. RDNA-OP-CLASS says which class an
;;;; opcode is, by its name; an opcode it does not know is priced out.
;;;;
;;;; The table has no :emitter: the translator (rdnaxl.lisp) writes a plan's
;;;; tiles as dwords with ISA.RDNA's encoder.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(rdna-tile rdna-tiles rdna-op-class rdna-tile-cost rdna-scalar-host))

  (defun rdna-tile (s)
    "the tile of S, an ISA.RDNA semantics (RDNA-INT-VALU's), or nil (header)"
    (multiple-value-bind (value n cmp vcc) (isa.rdna:rdna-int-valu s)
      (when value
        (let* ((srcs (subseq '(s0 s1 s2) 0 n))
               (subst (append (loop for i below n collect (cons (list 'isa.rdna::rdna-s i) (nth i srcs)))
                              (list (cons '(isa.rdna::rdna-vcc) 'vcc))))
               (body (sublis subst value :test #'equal))
               (body (sublis '(((/= vcc 0) . (= vcc 1))) body :test #'equal)))
          (list :op (string-downcase (string (isa.rdna:rdnas-name s)))
                :rkind (if cmp :bool :u32)
                :params (if vcc (append srcs '(vcc)) srcs)
                :okinds (append (make-list n :initial-element :u32) (if vcc '(:bool) nil))
                :body (canon (let-inline body))
                :lanes 1)))))

  (defvar *rdna-tiles* nil)

  (defun rdna-tiles ()
    "the tiles of every 32-bit integer VALU opcode (header), by name"
    (or *rdna-tiles*
        (setq *rdna-tiles* (sort (remove nil (mapcar #'rdna-tile (isa.rdna:rdna-sem-list)))
                                 #'string< :key (lambda (x) (getf x :op))))))

  (defun rdna-op-class (op)
    "-> the ucas class of RDNA opcode OP (a name) and the factor on its price, or nil: by the name's operation,
     as SPV-OP-CLASS does for SPIR-V's. The 24-bit multiplies are the float multiplier's, at its rate (the
     guide: 'as efficient as basic single-precision opcodes'); the 32-bit ones are :imul"
    (flet ((has (&rest parts) (some (lambda (p) (search p op)) parts))
           (starts (p) (eql (search p op) 0)))
      (cond ((starts "v_cmp_") (values :cmp 1))
            ((starts "v_cndmask") (values :select 1))
            ((has "_u24" "_i24") (values :fmul 1))
            ((has "v_mul_") (values :imul 1))
            ((has "v_min_" "v_max_") (values :minmax 1))
            ((has "v_bfe_") (values :bfe 1))
            ((has "v_bfi_") (values :bfi 1))
            ((has "lsh" "ashr" "align" "v_bfm_") (values :shift 1))
            ((has "v_add" "v_sub" "v_xad") (values :iadd 1))
            ((has "v_and" "v_or" "v_xor" "v_xnor" "v_not" "v_mov") (values :logic 1))
            (t nil))))

  (defun rdna-tile-cost (op kind)
    "the price of tile OP (cost units, docs/cost.md) under the build's GPU cost model: its class's
     (RDNA-OP-CLASS), a class the model lacks by its fallback (:bfe, :bfi as :shift), an opcode with no class
     priced out; 1 in a build with no GPU model"
    (declare (ignore kind))
    (if (null *cost-gpu*)
        1
        (multiple-value-bind (class factor) (rdna-op-class op)
          (let ((e (and class (or (cost-class-entry *cost-gpu* class)
                                  (and (member class '(:bfe :bfi)) (cost-class-entry *cost-gpu* :shift))))))
            (if e (* factor (cost-units e)) 1000000)))))

  (defun rdna-scalar-host ()
    "the host table of the ROCm host's lane view (header)"
    (list :tiles #'rdna-tiles :leaf-p #'spv-scalar-leaf-p :cost #'rdna-tile-cost :operand #'spv-operand-value
          :write-kind #'spv-scalar-write-kind :alternatives #'spv-scalar-alternatives))

  (define-isel-host :rdna-scalar
    :tiles rdna-tiles :leaf-p spv-scalar-leaf-p :cost rdna-tile-cost :operand spv-operand-value
    :write-kind spv-scalar-write-kind :alternatives spv-scalar-alternatives))
