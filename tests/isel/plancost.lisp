;; The price of a plan that holds a subplan more than once (src/isel/x86.lisp, X86-PLAN-COST). The cover
;; prices every candidate it meets, and an SPU single's FPSCR flags make plans whose subplans are shared
;; over and over (isel_spux86's fa: 63 nodes, 2466 as a tree). The price stays the tree's, each reach of a
;; subplan counted, but it is had without walking the tree: a plan of D levels whose every node reads one
;; subplan twice is lowered, penalized and priced as its tree copy is, walking D nodes, not 2^D.
(in-package :isel)
(setq *print-pretty* nil)

(defun pc-chain (d node leaf)
  "D levels of (NODE p p) over LEAF, each level's two operands one subplan"
  (let ((p leaf))
    (dotimes (i d p) (setq p (funcall node p)))))

(defun pc-count (name thunk)
  "-> THUNK's values and how many times it called NAME"
  (let ((orig (fdefinition name)) (n 0))
    (setf (fdefinition name) (lambda (&rest args) (incf n) (apply orig args)))
    (unwind-protect (let ((r (multiple-value-list (funcall thunk)))) (values r n))
      (setf (fdefinition name) orig))))

(defun pc-tree-nodes (p)
  (if (or (null p) (not (consp p)) (eq (car p) :leaf))
      0
      (1+ (loop for c in (if (eq (car p) :static) (cddr p) (cddddr p)) sum (pc-tree-nodes c)))))

(defun pc-check (what plan kind)
  "PLAN and its tree copy: the same instructions for MCA, fallbacks and price, and the forms each walks"
  (let ((tree (copy-tree plan)))
    (flet ((lowered (p)
             (setq *x86-plan-costs* nil)
             (x86-mca-reset-fallback)
             (multiple-value-bind (r emitted) (pc-count 'x86-pack-deps (lambda () (x86-plan-lower-mca p kind)))
               (list r emitted (x86-mca-fallback-list))))
           (penalty (p)
             ;; each walk from nothing: the sums kept from other plans (X86-PLAN-NODE-SUMS) would hide its length
             (setq *x86-plan-node-sums* nil)
             (multiple-value-bind (r walked) (pc-count 'x86-vec-encoding-penalty (lambda () (x86-plan-evex-penalty p)))
               (list (first r) walked)))
           (price (p)
             (setq *x86-plan-costs* nil)
             (x86-mca-reset-fallback)
             (list (x86-plan-cost p kind) (x86-mca-fallback-list))))
      (let ((ld (lowered plan)) (lt (lowered tree)) (pd (penalty plan)) (pt (penalty tree))
            (cd (price plan)) (ct (price tree)))
        (format t "~A: ~D nodes as a tree; ~D instructions, the tree copy's (~A), fallbacks the same (~A)~%"
                what (pc-tree-nodes plan) (length (first (first ld))) (equal (first ld) (first lt))
                (equal (third ld) (third lt)))
        (format t "~A: forms lowered ~D (the tree copy ~D), penalty ~D the tree's (~A) walking ~D forms (the tree copy ~D)~%"
                what (second ld) (second lt) (first pd) (= (first pd) (first pt)) (second pd) (second pt))
        (format t "~A: price ~D the tree copy's (~A), fallbacks the same (~A)~%"
                what (first cd) (= (first cd) (first ct)) (equal (second cd) (second ct)))))))

;; 1. a legacy SSE form (its destination read: a MOVDQA before each), 10 levels
(pc-check "paddd, 10 levels"
          (pc-chain 10 (lambda (p) (list :op 'isa.x86::paddd.xmm.xmm/m128 :v128 '(:v128 :v128) p p))
                    '(:leaf (:reg ra)))
          :v128)
;; 2. a VEX form, each level a static choice between it and the subplan alone
(pc-check "vpaddd under a static choice, 6 levels"
          (pc-chain 6 (lambda (p) (list :static '(= i 0)
                                         (list :op 'isa.x86::vpaddd.xmm.xmm.xmm/m128 :v128 '(:v128 :v128) p p)
                                         p))
                    '(:leaf (:reg ra)))
          :v128)
;; 3. a form with no MCA price (CPUID: the fallback's scalar cost, noted at each reach) under a priced one
(pc-check "add over cpuid, 8 levels"
          (pc-chain 8 (lambda (p) (list :op 'isa.x86::add.r/m64.r64 :i64 '(:i64 :i64) p p))
                    '(:op isa.x86::add.r/m64.r64 :i64 (:i64 :i64) (:op isa.x86::cpuid :i64 ()) (:leaf (:reg ra))))
          :i64)
;; 4. one instruction's search (SEARCH-VARIANTS' *PLAN-COST-SCOPE*) prices its candidates many times over: its
;;    scope keeps every plan it priced (more than the 1024 the memo once held, past which it started again), the
;;    EVEX penalty walks a subplan once for all the plans that hold it, and the next scope starts again
(let* ((sub (pc-chain 6 (lambda (p) (list :op 'isa.x86::vpaddd.xmm.xmm.xmm/m128 :v128 '(:v128 :v128) p p))
                      '(:leaf (:reg ra))))
       (top (lambda (i) (list :op 'isa.x86::vpsubd.xmm.xmm.xmm/m128 :v128 '(:v128 :v128) sub (list :leaf (list :reg i)))))
       (plans (loop for i below 1100 collect (funcall top i))))
  (let ((*plan-cost-scope* (list 'one)))
    (dolist (p plans) (x86-plan-cost p :v128))
    (format t "1100 plans priced in one scope, the first again: priced ~D times~%"
            (nth-value 1 (pc-count 'x86-plan-cost-1 (lambda () (x86-plan-cost (first plans) :v128)))))
    (format t "a new plan over their subplan of 6 forms: the penalty walks ~D of its 7~%"
            (nth-value 1 (pc-count 'x86-vec-encoding-penalty (lambda () (x86-plan-evex-penalty (funcall top 5000)))))))
  (let ((*plan-cost-scope* (list 'two)))
    (format t "the next scope, the first plan again: priced ~D times~%"
            (nth-value 1 (pc-count 'x86-plan-cost-1 (lambda () (x86-plan-cost (first plans) :v128)))))))
