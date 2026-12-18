;;;; grvxl.lisp - unified host-neutral GPU shader translator front end: gpuxl/gpuxlf -> core:grv RVSDG graphs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Replaces bespoke per-IR run-time translators (rdnaxl.lisp, and next dxilxl.lisp / spvxl.lisp) with one
;;;; host-neutral front end over gpuxl.lisp and gpuxlf.lisp:
;;;;   1. Build time: DEFINE-GRV-TRANSLATOR searches the guest ISA's DEFINSN semantics against core:grv's own
;;;;      declared node kinds (:grv-gpu-int, built from grvop.lisp's GRV-OP-TILES and host-gpu.lisp's scalar
;;;;      guest view) and compiles each instruction into gpuxl step-table rows.
;;;;   2. Run time (static Lisp, C99-lowerable):
;;;;      - Pass 1 (dry = 1): walks control flow (gpuxlf.lisp), discovers blocks, validates plans/banks, and
;;;;        records the exact set of touched and written guest registers/slots.
;;;;      - Pass 2 (dry = 0): builds a pure SSA core:grv RVSDG graph (straight-line SSA for single-block
;;;;        shaders, or a single theta loop with a balanced binary gamma block dispatcher carrying only the
;;;;        written guest state for arbitrary multi-block CFGs, loops, conditional exits, and BRX switches).
;;;;      - Hands the finished core:grv graph to the selected grv back end (:rdna -> grvrdna-compile;
;;;;        extensible to :dxil / :spv / :sm89 / :adreno).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(grv-gpu-int-tiles grv-gpu-int-host define-grv-translator define-rdna-translator))

  ;; ---- build time: the :grv-gpu-int host view -----------------------------------------------------

  (defvar *grv-gpu-int-tiles* nil)

  (defun grv-gpu-int-tiles ()
    "32-bit integer and boolean core:grv kinds (from GRV-OP-TILES) as 1-lane GPU tiles."
    (or *grv-gpu-int-tiles*
        (setq *grv-gpu-int-tiles*
              (loop for tl in (grv-op-tiles)
                    when (and (member (getf tl :rkind) '(:u32 :bool))
                              (every (lambda (k) (member k '(:u32 :bool))) (getf tl :okinds))
                              (not (member (getf tl :op) '("udiv" "urem" "sdiv" "srem") :test #'string=)))
                      collect (append tl (list :lanes 1))))))

  (defun grv-gpu-int-cost (op kind)
    "Uniform tile cost for host-neutral core:grv selection (back ends optimize & fuse on the RVSDG)."
    (declare (ignore op kind))
    1)

  (defun grv-gpu-alternatives (expr kind)
    "Host-neutral core:grv scalar alternatives: flip > and >= to < and <= with swapped operands, plus GPU-SCALAR-ALTERNATIVES."
    (let ((base (gpu-scalar-alternatives expr kind)))
      (if (and (consp expr) (eq (car expr) 'b2i) (= (length expr) 2)
               (consp (second expr)) (= (length (second expr)) 3))
          (let ((cmp (second expr)))
            (case (first cmp)
              (>  (cons `(b2i (< ,(third cmp) ,(second cmp))) base))
              (>= (cons `(b2i (<= ,(third cmp) ,(second cmp))) base))
              (t base)))
          base)))

  (defun grv-gpu-int-host ()
    "Host table of the host-neutral 32-bit integer core:grv lane view (:grv-gpu-int)."
    (list :tiles #'grv-gpu-int-tiles :leaf-p #'gpu-scalar-leaf-p :cost #'grv-gpu-int-cost
          :operand #'gpu-operand-value :write-kind #'gpu-scalar-write-kind
          :unify-hook #'grv-op-unify-hook :alternatives #'grv-gpu-alternatives))

  (define-isel-host :grv-gpu-int
    :tiles grv-gpu-int-tiles :leaf-p gpu-scalar-leaf-p :cost grv-gpu-int-cost
    :operand gpu-operand-value :write-kind gpu-scalar-write-kind
    :unify-hook grv-op-unify-hook :alternatives grv-gpu-alternatives)

  ;; ---- build time: gpuxl emitter hooks onto core:grv ----------------------------------------------

  (defun grvxl-leaf-form (name x kind arrays)
    "Form emitting a core:grv node (encoded as id + 1, 0 = none) for gpuxl leaf X of KIND."
    (flet ((s (suffix) (gpuxl-sym name suffix)))
      (cond ((integerp x)
             (if (eq kind :bool)
                 `(,(s "CONST-BOOL") x ,(if (= x 0) 0 1))
                 `(,(s "CONST-U32") x ,(ldb (byte 32 0) x))))
            (t (or (gpuxl-common-leaf-form name x kind arrays :io-p nil)
                   (if (eq kind :bool)
                       `(,(s "CONST-BOOL") x (if (= ,x 0) 0 1))
                       `(,(s "CONST-U32") x (wrap 32 ,x))))))))

  (defun grvxl-op-form (name key)
    "Form emitting one core:grv step operation KEY = (op kind nargs) -> encoded node id (+ id 1)."
    (destructuring-bind (op kind nargs) key
      (declare (ignore kind))
      (cond
        ((and (consp op) (eq (car op) :array))
         (let ((k (position (second op) *gpuxl-arrays* :key #'car)))
           (unless k (error "define-grv-translator ~S: undeclared array ~S" name (second op)))
           `(,(gpuxl-sym name "ARRAY-AT") x ,k a)))
        (t
         (let ((args (loop for sym in (subseq '(a b c d e f) 0 nargs) collect `(- ,sym 1))))
           `(if (= (,(gpuxl-sym name "DRY") x) 1)
                1
                (+ 1 (grv ,op ,@args))))))))

  (defun grvxl-emitter ()
    "GPUXL emitter hooks for building core:grv RVSDG nodes."
    (list :leaf-form #'grvxl-leaf-form
          :bind (lambda (name) (declare (ignore name)) nil)
          :declare nil
          :bound nil
          :begin (lambda (name) (declare (ignore name)) nil)))

  ;; ---- build time: control-flow forms over gpuxlf.lisp --------------------------------------------

  (defun grvxl-flow-slots (code-words)
    `(,@(gpuxlf-slots code-words)
      (cnd 0 :type u32) (sel 0 :type u32) (next-blk 0 :type u32) (lastb 0 :type u32)))

  (defun grvxl-flow-forms (name isa host tilings arrays skip decode bytes gzero &key allow-discard)
    (let* ((disc (and allow-discard (gpuxl-discard-slot isa)))
           (disc-k (and disc (gpuxl-slot-index name disc))))
      (multiple-value-bind (shared flow) (gpuxlf-forms name isa host tilings arrays skip decode bytes gzero)
        (values
         (append
          shared
          (xlf-rename
           name
           `((defun xl-bool (x u)
               "Convert encoded u32/bool grv node ref U (+ id 1) to a raw core:grv +grv-bool+ node id."
               (declare (type xl-xl x) (type u32 u))
               (if (or (= (xl-dry x) 1) (= u 0))
                   0
                   (let ((n (- u 1)))
                     (declare (type u32 n))
                     (if (= (aref *grv-type* n) +grv-bool+)
                         n
                         (grv "ne" n (grv "const" :imm 0))))))

             (defun xl-cond-id (x index word pc eff c)
               "Raw core:grv +grv-bool+ node id of INDEX's guard AND condition of EFF (C its static value)."
               (declare (type xl-xl x) (type s32 index) (type (unsigned-byte ,(* 8 bytes)) word) (type u64 pc)
                        (type u8 eff) (type s64 c))
               (let* ((g-ref (if (= (xl-guard-static word) -1) (xl-guard-emit x word) 0))
                      (c-ref (if (= c -1) (xl-cond-emit x index word pc eff) 0)))
                 (declare (type u32 g-ref c-ref))
                 (if (= (xl-dry x) 1)
                     0
                     (let ((gb (if (/= g-ref 0) (xl-bool x g-ref) +grv-none+))
                           (cb (if (/= c-ref 0) (xl-bool x c-ref) +grv-none+)))
                       (declare (type u32 gb cb))
                       (cond ((and (/= gb +grv-none+) (/= cb +grv-none+)) (grv "band" gb cb))
                             ((/= gb +grv-none+) gb)
                             ((/= cb +grv-none+) cb)
                             (t (grv-make (grv-kind "const") +grv-bool+ 1 0 0 0 0)))))))

             (defun xl-select (x c a b)
               "Encoded u32 grv select on raw bool node C between encoded refs A and B."
               (declare (type xl-xl x) (type u32 c a b))
               (if (= (xl-dry x) 1)
                   1
                   (+ 1 (grv "select" c (- a 1) (- b 1)))))

             ,(gpuxlf-discard-form bytes disc-k 1 '(xl-const-u32 x 1))

             ;; Stub dynamic stack hooks (PR 1 refuses dynamic stack before emit; PR 2 enables dynamic CRS)
             (defun xl-dyn-push (x c kind target)
               (declare (type xl-xl x) (type u32 c kind target) (ignore x c kind target))
               nil)

             (defun xl-emit-block (x b n)
               "Emit guest basic block B into core:grv (or dry-run when XL-DRY=1) and set XL-NEXT-BLK."
               (declare (type xl-xl x) (type u32 b n))
               (let ((e (aref (xl-b-end x) b)))
                 (declare (type u32 e))
                 ,@(gpuxlf-block-body-forms
                    bytes skip '(xl-const-u32 x (xl-other x e))
                    :tail
                    `((when (= (xl-dry x) 0)
                        (cond ((= tm ,+xlt-none+) (setf (xl-next-blk x) (grv "const" :imm next)))
                              ((= tm ,+xlt-goto+)
                               (setf (xl-next-blk x)
                                     (grv "const" :imm (aref (xl-i-block x) (aref (xl-i-a x) e)))))
                              ((= tm ,+xlt-cond+)
                               (setf (xl-next-blk x)
                                     (grv "select" (xl-cnd x)
                                          (grv "const" :imm (aref (xl-i-block x) (aref (xl-i-a x) e)))
                                          (grv "const" :imm next))))
                              ((= tm ,+xlt-cexit+)
                               (setf (xl-next-blk x)
                                     (grv "select" (xl-cnd x)
                                          (grv "const" :imm (xl-exitb x))
                                          (grv "const" :imm next))))
                              ((= tm ,+xlt-switch+)
                               (let ((first (aref (xl-i-vals x) e))
                                     (nc (aref (xl-i-nvals x) e))
                                     (nb-node (grv "const" :imm next))
                                     (sv (- (xl-sel x) 1)))
                                 (declare (type u32 first nc nb-node sv))
                                 (dotimes (k nc)
                                   (let* ((addr (aref (xl-vals x) (+ first k)))
                                          (rv (aref (xl-rvals x) (+ first k)))
                                          (tg (aref (xl-i-block x) (xl-index addr n))))
                                     (declare (type u32 addr rv tg))
                                     (setq nb-node (grv "select" (grv "eq" sv (grv "const" :imm rv))
                                                        (grv "const" :imm tg) nb-node))))
                                 (setf (xl-next-blk x) nb-node)))
                              (t (setf (xl-next-blk x) (grv "const" :imm (xl-exitb x)))))))))
               nil))))
         flow))))

  ;; ---- build time: backend compile form dispatch --------------------------------------------------

  (defun grvxl-backend-compile-form (name backend max-dwords)
    (flet ((s (suffix) (gpuxl-sym name suffix)))
      (ecase backend
        (:rdna
         `(progn
            (setq *grvrdna-no-params* 1)
            (let ((ndw (grvrdna-compile)))
              (declare (type u32 ndw))
              (setq *grvrdna-no-params* 0)
              (cond ((= ndw 0)
                     (,(s "FAIL") x (if (= *grvrdna-why* 1) ,+gpuxl-why-plan+ ,+gpuxl-why-room+)))
                    ((> ndw ,max-dwords)
                     (,(s "FAIL") x ,+gpuxl-why-room+))
                    (t
                     (dotimes (i ndw) (setf (aref (,(s "OUT") x) i) (aref *rd-code* i)))
                     (setf (,(s "COUNT") x) ndw
                           (,(s "VGPRS") x) *grvrdna-vgprs*
                           (,(s "SGPRS") x) *grvrdna-sgprs*))))))))))

;;; ---- build time: DEFINE-GRV-TRANSLATOR macro -----------------------------------------------------

(defmacro define-grv-translator (name &key isa (host :grv-gpu-int) (backend :rdna)
                                             decode guard skip arrays names
                                             (combine 2) (code-words 4096) (max-dwords 16384)
                                             (max-banks 2))
    "Generate a host-neutral static-Lisp run-time translator NAME from guest ISA onto core:grv, lowered by BACKEND."
    (let* ((gpr (gpuxl-gpr-file isa))
           (gcount (core::rf-count gpr))
           (gzero (core::rf-zero gpr))
           (width (core::isa-width (core::find-isa isa)))
           (bytes (floor width 8))
           (end (gpuxl-end-slot isa))
           (slots (remove-if (lambda (s) (or (eq (car s) 'npc) (and end (eq (car s) end))))
                             (guest-slots isa)))
           (nslots (length slots))
           (hregs (min 128 (- 128 nslots)))
           (host-tab (gpuxl-array-host (if (keywordp host) (isel-host host) host) arrays
                                       (lambda (d) (declare (ignore d)) 4)))
           (tilings (guest-search isa host-tab :names names :combine combine))
           (tab (gpuxl-sym name "STEPS")))
      (let ((*gpuxl-slots* slots)
            (*gpuxl-ufiles* nil)
            (*gpuxl-arrays* arrays)
            (*gpuxl-io* nil)
            (*gpuxl-rows* nil) (*gpuxl-ops* nil) (*gpuxl-max-steps* 0) (*gpuxl-max-tests* 0)
            (*gpuxl-emitter* (grvxl-emitter)))
        (multiple-value-bind (flow-forms flow)
            (grvxl-flow-forms name isa host-tab tilings arrays skip decode bytes gzero)
          (let* ((guard-forms (gpuxl-guard-forms name (and guard (gpuxl-guard-plan isa host-tab guard)) arrays width))
                 (fns nil) (cases nil))
            (dolist (x (remove-if (lambda (x) (member (insn-index (find-insn isa (car x))) flow)) tilings))
              (let* ((insn (find-insn isa (car x)))
                     (fn (gpuxl-sym name (format nil "I~D" (insn-index insn)))))
                (push (gpuxl-insn-emitter name fn insn (cdr x) end 'npc arrays +gpuxl-why-plan+ width) fns)
                (push `(,(insn-index insn) (,fn x word pc)) cases)))
            (let* ((rows (reverse *gpuxl-rows*))
                   (ops (reverse *gpuxl-ops*))
                   (flat (loop for r in rows append r))
                   (msteps (max *gpuxl-max-steps* 1))
                   (mtests (max *gpuxl-max-tests* 1))
                   (arr-words (mapcar (lambda (d) (or (getf (cdr d) :bank-words) 16384)) arrays)))
              (flet ((s (suffix) (gpuxl-sym name suffix)))
                `(progn
                   (defstruct (,(s "XL") (:conc-name ,(intern (format nil "~A-" (symbol-name name)) :isel)))
                     ,(gpuxl-arr-slot 'code (intern (format nil "U~D" width) :keyword) code-words)
                     ,(gpuxl-arr-slot 'out :u32 max-dwords)
                     (count 0 :type u32) (vgprs 1 :type u32) (sgprs 24 :type u32)
                     (why 0 :type u8) (fail-pc 0 :type u32) (fail-op -1 :type s32)
                     (pc 0 :type u32) (op -1 :type s32)
                     (dry 0 :type u1) (guard-node 0 :type u32)
                     ,(gpuxl-arr-slot 'ids :u32 msteps)
                     ,(gpuxl-arr-slot 'live :u8 msteps)
                     ,(gpuxl-arr-slot 'tv :u8 mtests)
                     ,(gpuxl-arr-slot 'gpr :u32 gcount)
                     ,(gpuxl-arr-slot 'gpr-used :u8 gcount)
                     ,(gpuxl-arr-slot 'gpr-wr :u8 gcount)
                     ,(gpuxl-arr-slot 'slots :u32 (max nslots 1))
                     ,(gpuxl-arr-slot 'slot-used :u8 (max nslots 1))
                     ,(gpuxl-arr-slot 'slot-wr :u8 (max nslots 1))
                     (hbase 0 :type u32) (mem 0 :type u32)
                     ,(gpuxl-arr-slot 'live-kind :u8 256)
                     ,(gpuxl-arr-slot 'live-idx :u32 256)
                     (nvars 0 :type u32)
                     ,(gpuxl-arr-slot 'save-vals :u32 3072)
                     ,@(grvxl-flow-slots code-words))

                   (declaim (type (simple-array (unsigned-byte 32) (,(length flat))) ,tab))
                   (defparameter ,tab
                     (make-array ,(length flat) :element-type '(unsigned-byte 32) :initial-contents ',flat))

                   ,(gpuxl-fail-form name)

                   (defun ,(s "CONST-U32") (x v)
                     (declare (type ,(s "XL") x) (type u32 v))
                     (if (= (,(s "DRY") x) 1) 1 (+ 1 (grv "const" :imm v))))

                   (defun ,(s "CONST-BOOL") (x v)
                     (declare (type ,(s "XL") x) (type u32 v))
                     (if (= (,(s "DRY") x) 1)
                         1
                         (+ 1 (grv-make (grv-kind "const") +grv-bool+ (if (= v 0) 0 1) 0 0 0 0))))

                   (defun ,(s "GPR-LOAD") (x r)
                     (declare (type ,(s "XL") x) (type u32 r))
                     (cond ((>= r ,gcount) (,(s "FAIL") x ,+gpuxl-why-file+))
                           ,@(and gzero `(((= r ,gzero) (,(s "CONST-U32") x 0))))
                           ((= (,(s "DRY") x) 1)
                            (setf (aref (,(s "GPR-USED") x) r) 1)
                            1)
                           (t (+ 1 (aref (,(s "GPR") x) r)))))

                   (defun ,(s "GPR-STORE") (x r v)
                     (declare (type ,(s "XL") x) (type u32 r v))
                     (cond ((>= r ,gcount) (,(s "FAIL") x ,+gpuxl-why-file+))
                           ,@(and gzero `(((= r ,gzero) 0)))
                           ((= (,(s "DRY") x) 1)
                            (setf (aref (,(s "GPR-USED") x) r) 1
                                  (aref (,(s "GPR-WR") x) r) 1)
                            0)
                           (t
                            (let ((nv (- v 1)) (gn (,(s "GUARD-NODE") x)))
                              (declare (type u32 nv gn))
                              (setf (aref (,(s "GPR") x) r)
                                    (if (/= gn 0)
                                        (grv "select" (- gn 1) nv (aref (,(s "GPR") x) r))
                                        nv)))
                            0)))

                   (defun ,(s "SLOT-LOAD") (x k)
                     (declare (type ,(s "XL") x) (type u32 k))
                     (cond ((>= k ,(max nslots 1)) (,(s "FAIL") x ,+gpuxl-why-file+))
                           ((= (,(s "DRY") x) 1)
                            (setf (aref (,(s "SLOT-USED") x) k) 1)
                            1)
                           (t (+ 1 (aref (,(s "SLOTS") x) k)))))

                   (defun ,(s "SLOT-STORE") (x k v)
                     (declare (type ,(s "XL") x) (type u32 k v))
                     (cond ((>= k ,(max nslots 1)) (,(s "FAIL") x ,+gpuxl-why-file+))
                           ((= (,(s "DRY") x) 1)
                            (setf (aref (,(s "SLOT-USED") x) k) 1
                                  (aref (,(s "SLOT-WR") x) k) 1)
                            0)
                           (t
                            (let ((nv (- v 1)) (gn (,(s "GUARD-NODE") x)))
                              (declare (type u32 nv gn))
                              (setf (aref (,(s "SLOTS") x) k)
                                    (if (/= gn 0)
                                        (grv "select" (- gn 1) nv (aref (,(s "SLOTS") x) k))
                                        nv)))
                            0)))

                   (defun ,(s "ARRAY-LOAD") (x k index)
                     "Load static word INDEX from constant array K (bank = floor(index / bank-words))."
                     (declare (type ,(s "XL") x) (type u32 k index))
                     (let ((bw (case k ,@(loop for w in arr-words for i from 0 collect `(,i ,w)) (otherwise 0))))
                       (declare (type u32 bw))
                       (if (= bw 0)
                           (,(s "FAIL") x ,+gpuxl-why-range+)
                           (let ((bank (floor index bw)) (word (mod index bw)))
                             (declare (type u32 bank word))
                             (if (>= bank ,max-banks)
                                 (,(s "FAIL") x ,+gpuxl-why-range+)
                                 (if (= (,(s "DRY") x) 1)
                                     1
                                     (+ 1 (grv "load" (grv "state0" :imm (+ 1 bank))
                                               (grv "const" :imm (* 4 word))
                                               :imm (+ 1 bank)))))))))

                   (defun ,(s "ARRAY-AT") (x k idx-ref)
                     "Load dynamic word IDX-REF from constant array K."
                     (declare (type ,(s "XL") x) (type u32 k idx-ref))
                     (let ((bw (case k ,@(loop for w in arr-words for i from 0 collect `(,i ,w)) (otherwise 0))))
                       (declare (type u32 bw))
                       (if (= bw 0)
                           (,(s "FAIL") x ,+gpuxl-why-range+)
                           (if (= (,(s "DRY") x) 1)
                               1
                               (let* ((idx (- idx-ref 1))
                                      (mask (- bw 1))
                                      (sh (if (= bw 16384) 14 0))
                                      (off (grv "shl" (grv "and" idx (grv "const" :imm mask)) (grv "const" :imm 2)))
                                      (v0 (grv "load" (grv "state0" :imm 1) off :imm 1)))
                                 (declare (type u32 idx mask sh off v0))
                                 (if (and (> ,max-banks 1) (/= sh 0))
                                     (let* ((bk (grv "shr" idx (grv "const" :imm sh)))
                                            (v1 (grv "load" (grv "state0" :imm 2) off :imm 2)))
                                       (declare (type u32 bk v1))
                                       (+ 1 (grv "select" (grv "eq" bk (grv "const" :imm 0)) v0 v1)))
                                     (+ 1 v0)))))))

                   (defun ,(s "STEP-OP") (x op a b c d e f)
                     (declare (type ,(s "XL") x) (type u32 op a b c d e f) (ignorable a b c d e f))
                     (case op
                       ,@(loop for key in ops for i from 0 collect `(,i ,(grvxl-op-form name key)))
                       (otherwise 0)))

                   ,@(gpuxl-run-forms name tab)
                   ,@guard-forms
                   ,@(reverse fns)
                   ,(gpuxl-dispatch-form name width cases)

                   (defun ,(s "INSN") (x index word pc)
                     (declare (type ,(s "XL") x) (type s32 index) (type (unsigned-byte ,width) word) (type u64 pc))
                     (let ((g (,(s "GUARD-STATIC") word)))
                       (declare (type s64 g))
                       (cond ((= g 0) 0)
                             ((= g -2) (,(s "FAIL") x ,+gpuxl-why-guard+))
                             ((= g 1)
                              (setf (,(s "GUARD-NODE") x) 0)
                              (,(s "DISPATCH") x index word pc))
                             (t
                              (let ((ge (,(s "GUARD-EMIT") x word)))
                                (declare (type u32 ge))
                                (when (= (,(s "WHY") x) 0)
                                  (setf (,(s "GUARD-NODE") x)
                                        (if (= (,(s "DRY") x) 1) 0 (+ 1 (,(s "BOOL") x ge))))
                                  (,(s "DISPATCH") x index word pc)
                                  (setf (,(s "GUARD-NODE") x) 0))
                                0)))))

                   ,@flow-forms

                   (defun ,(s "LIVE-GET") (x k)
                     (declare (type ,(s "XL") x) (type u32 k))
                     (let ((kind (aref (,(s "LIVE-KIND") x) k))
                           (idx (aref (,(s "LIVE-IDX") x) k)))
                       (declare (type u8 kind) (type u32 idx))
                       (if (= kind 0) (aref (,(s "GPR") x) idx) (aref (,(s "SLOTS") x) idx))))

                   (defun ,(s "LIVE-SET") (x k val)
                     (declare (type ,(s "XL") x) (type u32 k val))
                     (let ((kind (aref (,(s "LIVE-KIND") x) k))
                           (idx (aref (,(s "LIVE-IDX") x) k)))
                       (declare (type u8 kind) (type u32 idx))
                       (if (= kind 0)
                           (setf (aref (,(s "GPR") x) idx) val)
                           (setf (aref (,(s "SLOTS") x) idx) val)))
                     nil)

                   (defun ,(s "EMIT-DISPATCH") (x lo hi n blk depth)
                     "Balanced binary gamma tree dispatching active block BLK in [LO, HI)."
                     (declare (type ,(s "XL") x) (type u32 lo hi n blk depth))
                     (cond
                       ((>= depth 11) (,(s "FAIL") x ,+gpuxl-why-room+))
                       ((<= (- hi lo) 1) (,(s "EMIT-BLOCK") x lo n))
                       (t
                        (let* ((mid (ash (+ lo hi) -1))
                               (nv (,(s "NVARS") x))
                               (sb (* depth 256))
                               (p (grv "ult" blk (grv "const" :imm mid))))
                          (declare (type u32 mid nv sb p))
                          (dotimes (k nv) (setf (aref (,(s "SAVE-VALS") x) (+ sb k)) (,(s "LIVE-GET") x k)))
                          (setf (aref (,(s "SAVE-VALS") x) (+ sb nv)) (,(s "MEM") x))
                          (let ((rt (grv-region-open)))
                            (declare (type u32 rt))
                            (,(s "EMIT-DISPATCH") x lo mid n blk (+ depth 1))
                            (grv-stage 0 (,(s "NEXT-BLK") x))
                            (dotimes (k nv) (grv-stage (+ 1 k) (,(s "LIVE-GET") x k)))
                            (grv-stage (+ 1 nv) (,(s "MEM") x))
                            (grv-region-close rt (+ nv 2))
                            (dotimes (k nv) (,(s "LIVE-SET") x k (aref (,(s "SAVE-VALS") x) (+ sb k))))
                            (setf (,(s "MEM") x) (aref (,(s "SAVE-VALS") x) (+ sb nv)))
                            (let ((re (grv-region-open)))
                              (declare (type u32 re))
                              (,(s "EMIT-DISPATCH") x mid hi n blk (+ depth 1))
                              (grv-stage 0 (,(s "NEXT-BLK") x))
                              (dotimes (k nv) (grv-stage (+ 1 k) (,(s "LIVE-GET") x k)))
                              (grv-stage (+ 1 nv) (,(s "MEM") x))
                              (grv-region-close re (+ nv 2))
                              (let ((g (grv-gamma p rt re)))
                                (declare (type u32 g))
                                (setf (,(s "NEXT-BLK") x) (grv-out g 0 +grv-u32+))
                                (dotimes (k nv) (,(s "LIVE-SET") x k (grv-out g (+ 1 k) +grv-u32+)))
                                (setf (,(s "MEM") x) (grv-out g (+ 1 nv) +grv-state+))))))))
                     nil)

                   (defun ,(s "HARNESS-COPY") (x)
                     "Emit 1-VGPR theta loop copying all 128 harness words in[0..127] -> out[128..255]."
                     (declare (type ,(s "XL") x))
                     (let* ((hb (,(s "HBASE") x))
                            (m0 (,(s "MEM") x))
                            (r (grv-theta-open 2))
                            (k (grv-arg r 0 +grv-u32+))
                            (s (grv-arg r 1 +grv-state+))
                            (off (grv "add" hb (grv "shl" k (grv "const" :imm 2))))
                            (ld (grv "load" s off :imm 0)))
                       (declare (type u32 hb m0 r k s off ld))
                       (grv-stage 0 s)
                       (grv-stage 1 ld)
                       (let* ((jn (grv-join 2))
                              (st (grv "store" jn (grv "add" off (grv "const" :imm 512)) ld :imm 0))
                              (kn (grv "add" k (grv "const" :imm 1)))
                              (rep (grv "ult" kn (grv "const" :imm 128))))
                         (declare (type u32 jn st kn rep))
                         (grv-stage 0 kn)
                         (grv-stage 1 st)
                         (grv-stage 2 rep)
                         (grv-region-close r 3)
                         (grv-stage 0 (grv "const" :imm 0))
                         (grv-stage 1 m0)
                         (let ((th (grv-theta r 2)))
                           (declare (type u32 th))
                           (setf (,(s "MEM") x) (grv-out th 1 +grv-state+)))))
                     nil)

                   (defun ,(s "HARNESS-INIT") (x)
                     "Copy untouched harness words, then load all touched guest registers and slots into SSA."
                     (declare (type ,(s "XL") x))
                     (let* ((gid (grv "add" (grv "shl" (grv "group-id" :imm 0) (grv "const" :imm 6))
                                      (grv "local-id" :imm 0)))
                            (hb (grv "shl" gid (grv "const" :imm 10))))
                       (declare (type u32 gid hb))
                       (setf (,(s "HBASE") x) hb (,(s "MEM") x) (grv "state0" :imm 0))
                       (,(s "HARNESS-COPY") x)
                       (let ((m0 (,(s "MEM") x)) (nld 0) (c0 (grv "const" :imm 0)))
                         (declare (type u32 m0 nld c0))
                         (grv-stage 0 m0)
                         (dotimes (r ,gcount)
                           (when (= (aref (,(s "GPR-USED") x) r) 1)
                             (if (and (< r ,hregs) ,(if gzero `(/= r ,gzero) t))
                                 (let ((ld (grv "load" m0 (grv "add" hb (grv "const" :imm (* 4 r))) :imm 0)))
                                   (declare (type u32 ld))
                                   (setf (aref (,(s "GPR") x) r) ld)
                                   (setq nld (+ nld 1))
                                   (grv-stage nld ld))
                                 (setf (aref (,(s "GPR") x) r) c0))))
                         (dotimes (k ,(max nslots 1))
                           (when (= (aref (,(s "SLOT-USED") x) k) 1)
                             (if (< (+ ,hregs k) 128)
                                 (let ((ld (grv "load" m0 (grv "add" hb (grv "const" :imm (* 4 (+ ,hregs k)))) :imm 0)))
                                   (declare (type u32 ld))
                                   (setf (aref (,(s "SLOTS") x) k) ld)
                                   (setq nld (+ nld 1))
                                   (grv-stage nld ld))
                                 (setf (aref (,(s "SLOTS") x) k) c0))))
                         (when (> nld 0)
                           (setf (,(s "MEM") x) (grv-join (+ 1 nld))))))
                     nil)

                   (defun ,(s "HARNESS-FINI") (x)
                     "Store all written guest registers and slots to harness words 128..255 and set grv-root."
                     (declare (type ,(s "XL") x))
                     (let ((hb (,(s "HBASE") x)) (st (,(s "MEM") x)))
                       (declare (type u32 hb st))
                       (dotimes (r ,hregs)
                         (when (and (< r ,gcount) ,(if gzero `(/= r ,gzero) t) (= (aref (,(s "GPR-WR") x) r) 1))
                           (setq st (grv "store" st (grv "add" hb (grv "const" :imm (+ 512 (* 4 r))))
                                         (aref (,(s "GPR") x) r) :imm 0))))
                       (dotimes (k ,(max nslots 1))
                         (when (and (< (+ ,hregs k) 128) (= (aref (,(s "SLOT-WR") x) k) 1))
                           (setq st (grv "store" st (grv "add" hb (grv "const" :imm (+ 512 (* 4 (+ ,hregs k)))))
                                         (aref (,(s "SLOTS") x) k) :imm 0))))
                       (setf (,(s "MEM") x) st)
                       (grv-root st))
                     nil)

                   (defun ,(s "COLLECT-LIVE") (x)
                     "Collect all written guest registers/slots into LIVE-KIND / LIVE-IDX for CFG theta/gamma."
                     (declare (type ,(s "XL") x))
                     (let ((nv 0))
                       (declare (type u32 nv))
                       (dotimes (r ,gcount)
                         (when (and (= (aref (,(s "GPR-WR") x) r) 1) ,(if gzero `(/= r ,gzero) t))
                           (if (>= nv 252)
                               (,(s "FAIL") x ,+gpuxl-why-room+)
                               (progn (setf (aref (,(s "LIVE-KIND") x) nv) 0
                                            (aref (,(s "LIVE-IDX") x) nv) r)
                                      (setq nv (+ nv 1))))))
                       (dotimes (k ,(max nslots 1))
                         (when (= (aref (,(s "SLOT-WR") x) k) 1)
                           (if (>= nv 252)
                               (,(s "FAIL") x ,+gpuxl-why-room+)
                               (progn (setf (aref (,(s "LIVE-KIND") x) nv) 1
                                            (aref (,(s "LIVE-IDX") x) nv) k)
                                      (setq nv (+ nv 1))))))
                       (setf (,(s "NVARS") x) nv))
                     nil)

                   (defun ,(s "TRANSLATE") (x n)
                     "Translate words 0..N-1 of NAME-CODE via core:grv -> backend output count, or 0 on refusal."
                     (declare (type ,(s "XL") x) (type u32 n))
                     (setf (,(s "COUNT") x) 0 (,(s "WHY") x) 0 (,(s "FAIL-PC") x) 0 (,(s "FAIL-OP") x) -1
                           (,(s "PC") x) 0 (,(s "OP") x) -1 (,(s "DYNAMIC") x) 0
                           (,(s "DRY") x) 1 (,(s "GUARD-NODE") x) 0 (,(s "NVARS") x) 0
                           (,(s "VGPRS") x) 1 (,(s "SGPRS") x) 24)
                     (dotimes (r ,gcount)
                       (setf (aref (,(s "GPR") x) r) 0 (aref (,(s "GPR-USED") x) r) 0 (aref (,(s "GPR-WR") x) r) 0))
                     (dotimes (k ,(max nslots 1))
                       (setf (aref (,(s "SLOTS") x) k) 0 (aref (,(s "SLOT-USED") x) k) 0 (aref (,(s "SLOT-WR") x) k) 0))
                     (let ((m (min n ,code-words)))
                       (declare (type u32 m))
                       ;; Pass 1: CFG walk + dry run to validate every instruction and discover touched/written state
                       (,(s "DISCOVER") x m 0)
                       (when (and (= (,(s "WHY") x) 0) (= (,(s "RESTART") x) 1))
                         (,(s "FAIL") x ,+gpuxl-why-dynamic+))
                       (when (= (,(s "WHY") x) 0) (,(s "NUMBER-BLOCKS") x m 0))
                       (when (= (,(s "WHY") x) 0)
                         (dotimes (b (,(s "EXITB") x))
                           (when (= (,(s "WHY") x) 0) (,(s "EMIT-BLOCK") x b m))))
                       ;; Pass 2: build core:grv RVSDG graph and lower through target back end
                       (when (= (,(s "WHY") x) 0)
                         (setf (,(s "DRY") x) 0)
                         (grv-reset)
                         (setq *grv-group-log2* 6)
                         (,(s "HARNESS-INIT") x)
                         (let* ((nb (,(s "EXITB") x))
                                (straight (if (and (= nb 1)
                                                   (= (aref (,(s "I-TERM") x) (aref (,(s "B-END") x) 0)) ,+xlt-exit+))
                                              1 0)))
                           (declare (type u32 nb) (type u1 straight))
                           (if (= straight 1)
                               (,(s "EMIT-BLOCK") x 0 m)
                               (progn
                                 (,(s "COLLECT-LIVE") x)
                                 (when (= (,(s "WHY") x) 0)
                                   (let* ((nv (,(s "NVARS") x))
                                          (ncarry (+ nv 2))
                                          (r (grv-theta-open ncarry))
                                          (blk (grv-arg r 0 +grv-u32+)))
                                     (declare (type u32 nv ncarry r blk))
                                     ;; Save initial values in SAVE-VALS[0..nv] while emitting body
                                     (dotimes (k nv) (setf (aref (,(s "SAVE-VALS") x) k) (,(s "LIVE-GET") x k)))
                                     (setf (aref (,(s "SAVE-VALS") x) nv) (,(s "MEM") x))
                                     (dotimes (k nv) (,(s "LIVE-SET") x k (grv-arg r (+ 1 k) +grv-u32+)))
                                     (setf (,(s "MEM") x) (grv-arg r (+ 1 nv) +grv-state+))
                                     (,(s "EMIT-DISPATCH") x 0 nb m blk 1)
                                     (when (= (,(s "WHY") x) 0)
                                       (let ((rep (grv "ne" (,(s "NEXT-BLK") x) (grv "const" :imm nb))))
                                         (declare (type u32 rep))
                                         (grv-stage 0 (,(s "NEXT-BLK") x))
                                         (dotimes (k nv) (grv-stage (+ 1 k) (,(s "LIVE-GET") x k)))
                                         (grv-stage (+ 1 nv) (,(s "MEM") x))
                                         (grv-stage ncarry rep)
                                         (grv-region-close r (+ ncarry 1))
                                         (grv-stage 0 (grv "const" :imm 0))
                                         (dotimes (k nv) (grv-stage (+ 1 k) (aref (,(s "SAVE-VALS") x) k)))
                                         (grv-stage (+ 1 nv) (aref (,(s "SAVE-VALS") x) nv))
                                         (let ((th (grv-theta r ncarry)))
                                           (declare (type u32 th))
                                           (dotimes (k nv) (,(s "LIVE-SET") x k (grv-out th (+ 1 k) +grv-u32+)))
                                           (setf (,(s "MEM") x) (grv-out th (+ 1 nv) +grv-state+))))))))))
                         (when (= (,(s "WHY") x) 0)
                           (,(s "HARNESS-FINI") x)
                           (if (/= *grv-full* 0)
                               (,(s "FAIL") x ,+gpuxl-why-room+)
                               ,(grvxl-backend-compile-form name backend max-dwords)))))
                     (when (/= (,(s "WHY") x) 0) (setf (,(s "COUNT") x) 0))
                     (,(s "COUNT") x))))))))))

(defmacro define-rdna-translator (name &key isa (host :grv-gpu-int) decode guard skip arrays names
                                            (combine 2) (code-words 4096) (max-dwords 16384))
  "Backward-compatible wrapper lowering guest ISA through core:grv (DEFINE-GRV-TRANSLATOR) onto grvrdna."
  `(define-grv-translator ,name :isa ,isa :host ,host :backend :rdna
     :decode ,decode :guard ,guard :skip ,skip :arrays ,arrays :names ,names
     :combine ,combine :code-words ,code-words :max-dwords ,max-dwords :max-banks 2))
