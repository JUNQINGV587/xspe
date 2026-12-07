;;;; region.lisp - disjoint-region and non-alias queries over guest memory.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A region is the bytes an access reads or writes: SIZE bytes from an
;;;; address expression in the core vocabulary, in a space of 2^BITS bytes
;;;; (every address wraps there). The questions are the ones a load and store
;;;; fusion asks before it joins or moves accesses (issue #329):
;;;;
;;;;  - REGION-ALIAS: :disjoint, :overlap (one byte or more in common, for
;;;;    every input) or :unknown, with the reason;
;;;;  - REGION-DELTA: the constant distance from one start to the other;
;;;;  - REGION-ADJACENT-P: B starts where A stops (two stores into one);
;;;;  - REGION-CONTAINS-P: B inside A (a load that a store gives);
;;;;  - REGION-DISJOINT-TEST: the assumption "disjoint" as a test, for the
;;;;    :assume of PROVE-SAME and PROVE-STORE-SAME.
;;;;
;;;; The light tests come first, from facts that isel has already
;;;; (tools/ctil/src/region.c, %REGION-ALIAS):
;;;;
;;;;  - the address as an affine form: OFF + the sum of COEFF * ATOM mod 2^BITS
;;;;    (REGION-AFFINE). Two addresses with the same terms differ by a
;;;;    constant, and the offsets decide exactly. When the terms differ, the
;;;;    polynomial prover (poly.lisp) can still show that the difference is
;;;;    one constant;
;;;;  - the known bits and the range of the start, from the block contracts
;;;;    of fuse.lisp (FUSE-BLOCK-CONTRACTS): an alignment, a mask, a narrow
;;;;    index.
;;;;
;;;; Only when they give no answer, and the caller asks (:prove t), does the
;;;; SAT prover (prove.lisp) get REGION-DISJOINT-TEST. A :disjoint or
;;;; :overlap is a proof; :unknown is no answer, never a refutation.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(region region-p region-addr region-size region-bits region-space
            region-of-access region-affine region-facts
            region-alias region-lisp-alias region-disjoint-p region-overlap-p
            region-delta region-adjacent-p region-contains-p
            region-disjoint-test regions-disjoint-test regions-disjoint-p region-given-test
            *region-stats*)))

  (defstruct (region (:constructor %make-region))
    space       ; the memory: :flat, :wide, a space's bit width, or a host's space
    (bits 64)   ; addresses wrap at 2^BITS
    (size 0)    ; bytes
    addr        ; the start, an expression
    terms       ; the affine part of ADDR: ((atom . coeff) ...), coeff mod 2^BITS
    (off 0)     ; the constant part of ADDR, mod 2^BITS
    (k0 0)      ; bits of the start proved 0
    (k1 0)      ; bits of the start proved 1
    lo          ; the start is one of LO .. LO + SPAN (mod 2^BITS), or nil
    span
    given)      ; what the caller said of the leaves: (leaf-known leaf-range)

  (defvar *region-stats* (list 0 0 0 0)
    "(asked light sat unknown): the questions REGION-DISJOINT-P got, the ones
     the light tests answered, the ones SAT answered, and the rest")

  (defun region-mask (bits) (1- (ash 1 bits)))

  ;; ---- the affine form ------------------------------------------------------

  (defun region-affine (x bits)
    "-> (values terms off): X mod 2^BITS as OFF + the sum of COEFF * ATOM over
     TERMS ((atom . coeff) ...). An operation that is not a ring operation of
     the integers mod 2^BITS is an atom, compared with EQUAL."
    (let ((m (region-mask bits)) (terms nil) (off 0))
      (labels ((term (atom k)
                 (let ((cell (assoc atom terms :test #'equal)))
                   (if cell
                       (setf (cdr cell) (logand (+ (cdr cell) k) m))
                       (push (cons atom (logand k m)) terms))))
               (walk (x k)
                 (cond
                   ((integerp x) (setq off (logand (+ off (* k x)) m)))
                   ((atom x) (term x k))
                   ((and (eq (car x) '%plan-node) (= (length x) 3)) (walk (third x) k))
                   ;; a wrap at BITS or above keeps the address mod 2^BITS
                   ((and (eq (car x) 'wrap) (= (length x) 3) (integerp (second x)) (>= (second x) bits))
                    (walk (third x) k))
                   ((eq (car x) '+) (dolist (a (cdr x)) (walk a k)))
                   ((and (eq (car x) '-) (= (length x) 2)) (walk (second x) (- k)))
                   ((and (eq (car x) '-) (> (length x) 2))
                    (walk (second x) k)
                    (dolist (a (cddr x)) (walk a (- k))))
                   ((and (eq (car x) '*) (= (length x) 3) (integerp (second x))) (walk (third x) (* k (second x))))
                   ((and (eq (car x) '*) (= (length x) 3) (integerp (third x))) (walk (second x) (* k (third x))))
                   ((and (eq (car x) 'ash) (= (length x) 3) (integerp (third x)) (<= 0 (third x) bits))
                    (walk (second x) (* k (ash 1 (third x)))))
                   ;; (lognot x) is -x - 1
                   ((and (eq (car x) 'lognot) (= (length x) 2))
                    (walk (second x) (- k))
                    (setq off (logand (- off k) m)))
                   (t (term x k)))))
        (walk x 1)
        (values (remove-if (lambda (c) (zerop (cdr c))) terms) off))))

  (defun region-terms-equal (a b)
    (and (= (length a) (length b))
         (every (lambda (c) (let ((d (assoc (car c) b :test #'equal))) (and d (= (cdr c) (cdr d))))) a)))

  ;; ---- the facts of the start (fuse.lisp's block contracts) -----------------

  (defun region-facts (x bits &key leaf-known leaf-range)
    "-> (values k0 k1 lo span) of X mod 2^BITS, from FUSE-BLOCK-CONTRACTS: the
     bits proved 0 and 1, and the arc LO .. LO + SPAN that holds X (LO nil
     when there is no range). LEAF-KNOWN ((leaf . (k0 . k1)) ...) and
     LEAF-RANGE ((leaf . (lo . hi)) ...) are what the caller knows of a leaf,
     mod 2^BITS. Only ring and bitwise operations are nodes: they commute with
     the wrap at 2^BITS. Any other form is a leaf."
    (let ((m (region-mask bits)) (n 0) (memo (make-hash-table :test 'equal))
          (nodes nil) (ik0 nil) (ik1 nil) (tlo nil) (thi nil) (ranges (<= bits 62)))
      (labels ((node (op a b kv ww leaf)
                 (let ((lk (and leaf (assoc leaf leaf-known :test #'equal)))
                       (lr (and leaf (assoc leaf leaf-range :test #'equal))))
                   (push (list op a b -1 kv 0.0 -1 0 ww) nodes)
                   (push (if lk (logand (cadr lk) m) 0) ik0)
                   (push (if lk (logand (cddr lk) m) 0) ik1)
                   (push (if (and lr (<= 0 (cadr lr) (cddr lr) m)) (cadr lr) 0) tlo)
                   (push (if (and lr (<= 0 (cadr lr) (cddr lr) m)) (cddr lr) m) thi)
                   (prog1 n (incf n))))
               (chain (op args)
                 (let ((r (build (car args))))
                   (dolist (a (cdr args) r) (setq r (node op r (build a) 0 0 nil)))))
               (build (x)
                 (multiple-value-bind (hit found) (gethash x memo)
                   (when found (return-from build hit)))
                 (setf (gethash x memo)
                       (cond
                         ((integerp x) (node :const -1 -1 (logand x m) 0 nil))
                         ((atom x) (node :var -1 -1 0 0 x))
                         ((and (eq (car x) '%plan-node) (= (length x) 3)) (build (third x)))
                         ((and (eq (car x) 'wrap) (= (length x) 3) (integerp (second x)) (>= (second x) bits))
                          (build (third x)))
                         ((and (eq (car x) 'wrap) (= (length x) 3) (integerp (second x)) (<= 1 (second x)))
                          (node :wrap (build (third x)) -1 0 (second x) nil))
                         ((and (member (car x) '(+ * logand logior logxor)) (>= (length x) 3))
                          (chain (ecase (car x) (+ :add) (* :mul) (logand :and) (logior :or) (logxor :xor)) (cdr x)))
                         ((and (eq (car x) '-) (= (length x) 2)) (node :neg (build (second x)) -1 0 0 nil))
                         ((and (eq (car x) '-) (> (length x) 2)) (chain :sub (cdr x)))
                         ((and (eq (car x) 'lognot) (= (length x) 2)) (node :not (build (second x)) -1 0 0 nil))
                         ((and (eq (car x) 'ash) (= (length x) 3) (integerp (third x)) (<= 0 (third x)))
                          (if (< (third x) bits)
                              (node :shl (build (second x)) (build (third x)) 0 0 nil)
                              (build 0)))
                         (t (node :var -1 -1 0 0 x))))))
        (let* ((root (build x))
               (nv (coerce (reverse nodes) 'vector))
               (bc (fuse-block-contracts nv (make-array n :initial-element bits)
                                         (and ranges (coerce (reverse tlo) 'vector))
                                         (and ranges (coerce (reverse thi) 'vector))
                                         (coerce (reverse ik0) 'vector) (coerce (reverse ik1) 'vector) nil))
               (ranged (and ranges (svref (first bc) root))))
          (values (logand (svref (fourth bc) root) m) (logand (svref (fifth bc) root) m)
                  (and ranged (svref (second bc) root))
                  (and ranged (- (svref (third bc) root) (svref (second bc) root))))))))

  ;; ---- regions ----------------------------------------------------------------

  (defun region (addr size &key (bits 64) (space :flat) leaf-known leaf-range)
    "the SIZE bytes from ADDR in SPACE, a space of 2^BITS bytes"
    (multiple-value-bind (terms off) (region-affine addr bits)
      (multiple-value-bind (k0 k1 lo span) (region-facts addr bits :leaf-known leaf-known :leaf-range leaf-range)
        (%make-region :space space :bits bits :size size :addr addr :terms terms :off off
                      :k0 k0 :k1 k1 :lo lo :span span
                      :given (and (or leaf-known leaf-range) (list leaf-known leaf-range))))))

  (defun region-given-test (&rest regions)
    "the facts the callers gave of the leaves of REGIONS (:leaf-known,
     :leaf-range), as a test in the core vocabulary, or t: what a proof must
     assume when it relies on an answer that used them"
    (let ((tests nil))
      (dolist (r regions)
        (let ((bits (region-bits r)))
          (dolist (lk (first (region-given r)))
            (pushnew `(= (logand (wrap ,bits ,(car lk)) ,(logior (cadr lk) (cddr lk))) ,(cddr lk))
                     tests :test #'equal))
          (dolist (lr (second (region-given r)))
            (pushnew `(<= ,(cadr lr) (wrap ,bits ,(car lr)) ,(cddr lr)) tests :test #'equal))))
      (cond ((null tests) t)
            ((null (cdr tests)) (car tests))
            (t `(and ,@(reverse tests))))))

  (defun region-of-access (x &key leaf-known leaf-range)
    "the region a load or a store X reads or writes, or nil when its width or
     space is not a constant: MEM-READ, LE-MEM, WMEM-READ, SMEM-READ, X86-SMEM,
     HOST-MEM-READn, MEM-WRITE, LE-STORE, WMEM-WRITE, SMEM-WRITE, X86-SSTORE (the
     forms prove.lisp knows)"
    (let ((name (head-name x)))
      (flet ((make (n addr bits space)
               (and n bits (region addr (floor n 8) :bits bits :space space
                                                    :leaf-known leaf-known :leaf-range leaf-range)))
             (host-bits (sp) (cond ((eq sp :wide) 64) ((integerp sp) 64) (t nil))))
        (cond
          ((null name) nil)
          ((eq (car x) '%plan-node) (region-of-access (third x) :leaf-known leaf-known :leaf-range leaf-range))
          ((member name '("MEM-READ" "LE-MEM") :test #'string=)
           (make (const-int (second x) nil) (third x) 32 :flat))
          ((member name '("MEM-WRITE" "LE-STORE") :test #'string=)
           (make (const-int (second x) nil) (third x) 32 :flat))
          ((member name '("WMEM-READ" "WMEM-WRITE") :test #'string=)
           (make (const-int (second x) nil) (third x) 64 :wide))
          ((string= name "SMEM-READ")
           (let ((bits (const-int (fourth x) nil))) (make (const-int (second x) nil) (third x) bits bits)))
          ((string= name "SMEM-WRITE")
           (let ((bits (const-int (fifth x) nil))) (make (const-int (second x) nil) (third x) bits bits)))
          ;; the host's access is linear: [base + addr], 64 bits, no wrap at the space's end
          ((string= name "X86-SMEM")
           (make (const-int (second x) nil) (third x) (host-bits (fourth x)) (fourth x)))
          ((string= name "X86-SSTORE")
           (make (const-int (second x) nil) (third x) (host-bits (fifth x)) (fifth x)))
          ((and (> (length name) 13) (string= (subseq name 0 13) "HOST-MEM-READ"))
           (make (parse-integer (subseq name 13)) (second x) 32 :flat))
          (t nil)))))

  ;; ---- the light tests: %REGION-ALIAS and its reference ------------------------

  (defun region-c-form (r base)
    (list base (region-off r) (region-size r) (region-k0 r) (region-k1 r) (region-lo r) (region-span r)))

  (defun region-lisp-start-arc (k0 k1 lo span m)
    "the reference of region.c's start_arc -> (s . l)"
    (let ((s1 0) (l1 m))
      (when (zerop (logand k0 k1 m))
        (setq s1 (logand k1 m) l1 (- (logand m (lognot k0)) (logand k1 m))))
      (when lo
        (let ((s2 (logand lo m)) (l2 (min span m)))
          (cond ((<= l2 (- m s2))
                 (let ((a (max s1 s2)) (b (min (+ s1 l1) (+ s2 l2))))
                   (if (> a b)
                       (return-from region-lisp-start-arc (cons 0 m))
                       (setq s1 a l1 (- b a)))))
                ((< l2 l1) (setq s1 s2 l1 l2)))))
      (cons s1 l1)))

  (defun region-lisp-alias (a b bits)
    "the Common Lisp reference of %REGION-ALIAS (tools/ctil/src/region.c): A and B
     are (base off size k0 k1 lo span) -> (kind why)"
    (let ((m (region-mask bits)))
      (labels ((arcs-disjoint (sa la sb lb mask)
                 (and (> (logand (- sb sa) mask) la) (> (logand (- sa sb) mask) lb)))
               (known-low (r)
                 (let ((unknown (logand m (lognot (logior (fourth r) (fifth r))))))
                   (cond ((/= 0 (logand (fourth r) (fifth r) m)) 0)
                         ((zerop unknown) bits)
                         (t (1- (integer-length (logand unknown (- unknown)))))))))
        (destructuring-bind (ba offa sza k0a k1a loa spa) a
          (destructuring-bind (bb offb szb k0b k1b lob spb) b
            (when (or (zerop sza) (zerop szb)) (return-from region-lisp-alias (list :disjoint :empty)))
            (let ((la (min (1- sza) m)) (lb (min (1- szb) m)))
              (when (>= la (- m lb)) (return-from region-lisp-alias (list :overlap :full)))
              (when (and (>= ba 0) (= ba bb))
                (return-from region-lisp-alias
                  (list (if (arcs-disjoint (logand offa m) la (logand offb m) lb m) :disjoint :overlap) :base)))
              (let ((arca (region-lisp-start-arc k0a k1a (and spa loa) spa m))
                    (arcb (region-lisp-start-arc k0b k1b (and spb lob) spb m)))
                (when (and (zerop (cdr arca)) (zerop (cdr arcb)))
                  (return-from region-lisp-alias
                    (list (if (arcs-disjoint (car arca) la (car arcb) lb m) :disjoint :overlap) :const)))
                (when (arcs-disjoint (car arca) (min m (+ (cdr arca) la)) (car arcb) (min m (+ (cdr arcb) lb)) m)
                  (return-from region-lisp-alias (list :disjoint :range)))
                (let ((k (min (known-low a) (known-low b))))
                  (when (>= k 1)
                    (let ((mk (region-mask k)))
                      (when (arcs-disjoint (logand k1a mk) (min la mk) (logand k1b mk) (min lb mk) mk)
                        (return-from region-lisp-alias (list :disjoint :align))))))
                (list :unknown nil))))))))

  (defun region-same-base (ra rb)
    "the offsets of RA and RB when their starts differ by one constant: the same
     affine terms, or a difference that the polynomial prover shows is
     constant -> (values off-a off-b), else nil"
    (let ((bits (region-bits ra)))
      (cond ((region-terms-equal (region-terms ra) (region-terms rb))
             (values (region-off ra) (region-off rb)))
            ((poly-identity-p `(- ,(region-addr rb) ,(region-addr ra))
                              (logand (- (region-off rb) (region-off ra)) (region-mask bits))
                              bits)
             (values (region-off ra) (region-off rb)))
            (t nil))))

  (defun region-comparable-p (ra rb)
    (and (equal (region-space ra) (region-space rb)) (= (region-bits ra) (region-bits rb))))

  (defun region-c-pair (ra rb)
    "the two regions as %REGION-ALIAS takes them: one base id when they differ
     by a constant (REGION-SAME-BASE)"
    (multiple-value-bind (oa ob) (region-same-base ra rb)
      (if oa
          (values (region-c-form ra 0) (let ((f (region-c-form rb 0))) (setf (second f) ob) f))
          (values (region-c-form ra 0) (region-c-form rb 1)))))

  (defun region-alias (ra rb)
    "-> (values kind why): :disjoint when RA and RB have no byte in common for
     every input, :overlap when they have one or more for every input, else
     :unknown (WHY nil). WHY is :empty, :full, :base, :const, :range or :align
     (tools/ctil/src/region.c). Regions of two spaces or two widths: :unknown."
    (if (not (region-comparable-p ra rb))
        (values :unknown nil)
        (multiple-value-bind (a b) (region-c-pair ra rb)
          (let ((r #+ctil (%region-alias a b (region-bits ra))
                   #-ctil (region-lisp-alias a b (region-bits ra))))
            (values (first r) (second r))))))

  (defun region-delta (ra rb)
    "START(RB) - START(RA) mod 2^bits when it is one constant for every input, else nil"
    (when (region-comparable-p ra rb)
      (multiple-value-bind (a b) (region-c-pair ra rb)
        #+ctil (%region-delta a b (region-bits ra))
        #-ctil (let ((m (region-mask (region-bits ra))))
                 (cond ((= (first a) (first b)) (logand (- (second b) (second a)) m))
                       (t (let ((sa (region-lisp-start-arc (fourth a) (fifth a) (and (seventh a) (sixth a)) (seventh a) m))
                                (sb (region-lisp-start-arc (fourth b) (fifth b) (and (seventh b) (sixth b)) (seventh b) m)))
                            (and (zerop (cdr sa)) (zerop (cdr sb)) (logand (- (car sb) (car sa)) m)))))))))

  (defun region-adjacent-p (ra rb)
    "T when RB starts at the byte after the last byte of RA, for every input"
    (let ((d (region-delta ra rb)))
      (and d (= d (logand (region-size ra) (region-mask (region-bits ra)))))))

  (defun region-contains-p (ra rb)
    "T when each byte of RB is a byte of RA, for every input"
    (and (region-comparable-p ra rb)
         (multiple-value-bind (a b) (region-c-pair ra rb)
           #+ctil (%region-contains a b (region-bits ra))
           #-ctil (let* ((m (region-mask (region-bits ra))) (d (region-delta ra rb)))
                    (cond ((zerop (region-size rb)) t)
                          ((zerop (region-size ra)) nil)
                          ((>= (1- (region-size ra)) m) t)
                          (t (let ((la (1- (region-size ra))) (lb (min m (1- (region-size rb)))))
                               (and d (<= d la) (<= lb (- la d))))))))))

  ;; ---- the assumption, and the prover after the light tests ---------------------

  (defun region-disjoint-test (ra rb)
    "a test in the core vocabulary that holds exactly when RA and RB have no byte
     in common: the :assume of PROVE-SAME or PROVE-STORE-SAME for a fusion that
     needs it. With D = START(RB) - START(RA) mod 2^bits: SIZE(RA) <= D <=
     2^bits - SIZE(RB)."
    (let ((bits (region-bits ra)) (sa (region-size ra)) (sb (region-size rb)))
      (cond ((or (zerop sa) (zerop sb)) t)
            ((> (+ sa sb) (ash 1 bits)) nil)
            (t `(let ((region-d (wrap ,bits (- ,(region-addr rb) ,(region-addr ra)))))
                  (and (>= region-d ,sa) (<= region-d ,(- (ash 1 bits) sb))))))))

  (defun regions-disjoint-test (regions)
    "the test that the REGIONS are pairwise disjoint (REGION-DISJOINT-TEST)"
    (let ((tests (loop for (a . rest) on regions
                       nconc (loop for b in rest collect (region-disjoint-test a b)))))
      (cond ((member nil tests) nil)
            (t (let ((left (remove t tests)))
                 (if left `(and ,@left) t))))))

  (defun region-disjoint-p (ra rb &key prove assume fields (reg-width 64) slots (isa *prove-isa*))
    "-> (values disjoint why): T when RA and RB are proved disjoint for every
     input that the facts of the leaves allow (REGION-GIVEN-TEST). The light
     tests first (REGION-ALIAS); then, with PROVE, the SAT prover on
     REGION-DISJOINT-TEST where ASSUME and those facts hold (WHY :sat). The
     other keys are PROVE-SAME's."
    (incf (first *region-stats*))
    (multiple-value-bind (kind why) (region-alias ra rb)
      (cond ((eq kind :disjoint) (incf (second *region-stats*)) (values t why))
            ((eq kind :overlap) (incf (second *region-stats*)) (values nil why))
            ((and prove (region-comparable-p ra rb)
                  (eq (car (prove-same `(if ,(region-disjoint-test ra rb) 1 0) 1
                                       :assume (let ((given (region-given-test ra rb)))
                                                 (cond ((eq given t) assume)
                                                       ((null assume) given)
                                                       (t `(and ,assume ,given))))
                                       :fields fields :reg-width reg-width
                                       :slots slots :isa isa))
                      :proved))
             (incf (third *region-stats*))
             (values t :sat))
            (t (incf (fourth *region-stats*)) (values nil nil)))))

  (defun region-overlap-p (ra rb)
    "T when RA and RB have one byte or more in common for every input (the light tests)"
    (eq (region-alias ra rb) :overlap))

  (defun regions-disjoint-p (regions &key prove assume fields (reg-width 64) slots (isa *prove-isa*))
    "-> (values t) when the REGIONS are pairwise disjoint, else (values nil i j)
     for the first pair (I < J) that is not proved"
    (loop for (a . rest) on regions for i from 0
          do (loop for b in rest for j from (1+ i)
                   unless (region-disjoint-p a b :prove prove :assume assume :fields fields
                                                 :reg-width reg-width :slots slots :isa isa)
                     do (return-from regions-disjoint-p (values nil i j))))
    t)
