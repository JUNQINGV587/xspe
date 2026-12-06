;;;; pica.lisp - the PICA200 as a host: its shader instructions as tiles, a lane expression covered and assembled.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host layer of the PICA's shader units (src/isa/pica). Its tiles are
;;;; made from its own semantics, the lane maps of guest-pica.lisp, never by
;;;; hand: each instruction that writes an FMAP of f32 lanes is a tile whose
;;;; body is its lane body (ADD, MUL with the PICA's product, MAD, MADI,
;;;; MAX, MIN, SGE, SLT, FLR, MOV ...). An instruction that reads only its
;;;; source's x (RCP, RSQ, EX2, LG2) is no lane map and no tile.
;;;;
;;;; Kinds: every value is an :f32 lane. The register an operand comes from
;;;; is the encoding's: a 5-bit source field reaches the inputs v0-v15 and
;;;; the temporaries r0-r15, a 7-bit one the float uniforms c0-c95 too
;;;; (ops.lisp's PICA-REGISTER). A leaf of class :uniform (a constant, a
;;;; value given per draw) binds only to a 7-bit field: *BIND-TARGET*
;;;; refuses it elsewhere, so the cover finds MUL then ADD where MAD cannot
;;;; take two uniforms. The prices are the PICA cost model's (src/isa/pica/
;;;; cost.lisp: one instruction a cycle).
;;;;
;;;;   (pica-cover expr '((p . :input) (k . :uniform) (b . :uniform)))  -> cost, plan
;;;;   (pica-program plan out inputs uniforms)  -> the program's words and its operand descriptor
;;;;
;;;; PICA-PROGRAM assembles a plan with ASM.LISP's encoder: each node's
;;;; result in a temporary, the root's in output OUT; the inputs and
;;;; uniforms by the registers the caller gives; one operand descriptor
;;;; (xyzw everywhere), then END.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(pica-tiles pica-cover pica-program *pica-leaf-classes*))

  (defvar *pica-tiles* nil)

  (defun pica-tiles ()
    "the tiles of the PICA's lane-map instructions: (:op name :rkind :f32 :params :okinds :body :widths
     ((param . source field width) ...) :sources ((param . source number) ...))"
    (or *pica-tiles*
        (setq *pica-tiles*
              (loop for insn in (isa-insn-list 'isa.pica::pica)
                    for (params body args) = (multiple-value-list (pica-lane-map insn))
                    when (and params
                              (notany (lambda (a) (string= (symbol-name (car a)) "PICA-SRCX")) args))
                      collect (list :op (insn-name insn) :rkind :f32 :params params
                                    :okinds (mapcar (constantly :f32) params) :body body
                                    :widths (loop for p in params for a in args
                                                  collect (cons p (third (find (symbol-name (third a)) (insn-fields insn)
                                                                               :key (lambda (f) (symbol-name (first f)))
                                                                               :test #'string=))))
                                    :sources (loop for p in params for a in args collect (cons p (second a))))))))

  (defvar *pica-leaf-classes* nil "((leaf . :input or :uniform) ...) of the expression being covered")

  (defun pica-leaf-p (expr kind leaves)
    "a free operand: a lane variable, or a constant's bits (a uniform)"
    (and (eq kind :f32) (or (member expr leaves) (integerp expr))))

  (defun pica-uniform-p (x)
    (or (integerp x) (eq (cdr (assoc x *pica-leaf-classes*)) :uniform)))

  (defun pica-bind-target (tile var kind subtree)
    "a uniform reaches only a 7-bit source field"
    (declare (ignore kind))
    (if (and (pica-uniform-p subtree) (/= (cdr (assoc var (getf tile :widths))) 7))
        :reject
        subtree))

  (defun pica-tile-cost (op kind)
    "the PICA cost model's price of instruction OP (cost.lisp), 1 without one"
    (declare (ignore kind))
    (let ((f (find-symbol "PICA-INSN-COST-UNITS" :isa.pica)))
      (if (and f (fboundp f)) (funcall f op) 1)))

  (define-isel-host :pica
    :tiles pica-tiles :leaf-p pica-leaf-p :cost pica-tile-cost :bind-target pica-bind-target)

  ;; Identities the cover may use on the PICA, declared here and bound only while the PICA is covered: a
  ;; sum and a product are the same with their operands swapped (core's fadd and fmul give the default NaN
  ;; for any NaN operand: src/core/float.lisp), and so is the PICA's product (its lane body, inlined, is
  ;; symmetric in A and B: float.lisp's PICA-MUL-LANE). A 5-bit source field then takes the other operand.
  (defparameter *pica-rewrites*
    (list (list 'fadd-commutes '(a b) '(fadd :f32 :rne a b) '(fadd :f32 :rne b a))
          (list 'fmul-commutes '(a b) '(fmul :f32 :rne a b) '(fmul :f32 :rne b a))
          (let ((m (lambda (a b) (canon (pica-inline-lanes `(isa.pica::pica-mul-lane ,a ,b))))))
            (list 'pica-mul-commutes '(a b) (explicit-conditions (funcall m 'a 'b)) (explicit-conditions (funcall m 'b 'a))))))

  (defun pica-cover (expr classes)
    "-> cost and plan of the cheapest cover of the f32 lane expression EXPR by PICA instructions; CLASSES
     ((leaf . :input or :uniform) ...) its free operands"
    (let ((*pica-leaf-classes* classes) (*uwidth-leaf* nil) (*rewrites* (append *rewrites* *pica-rewrites*)))
      (with-isel-host ((isel-host :pica))
        (cover (canon (pica-inline-lanes expr)) :f32 (mapcar #'car classes) (make-hash-table :test 'equal)))))

  (defun pica-program (plan out inputs uniforms)
    "PLAN's instructions: each node's result in a temporary (r0 up), the root's in output register OUT (0-15);
     INPUTS ((leaf . v register 0-15) ...), UNIFORMS ((leaf or constant bits . c register 0-95) ...) -> the
     words, END last, and the operand descriptor 0 they use (all xyzw)"
    (let ((words nil) (next 0))
      (labels ((reg (p)
                 ;; a source operand's register number: v k, r k (#x10 + k), c k (#x20 + k)
                 (if (eq (car p) :leaf)
                     (let ((x (second p)))
                       (cond ((assoc x inputs) (cdr (assoc x inputs)))
                             ((assoc x uniforms :test #'equal) (+ #x20 (cdr (assoc x uniforms :test #'equal))))
                             (t (error "pica-program: no register for the leaf ~S" x))))
                     (+ #x10 (node p nil))))
               (node (p root)
                 (destructuring-bind (op kind okinds &rest kids) (rest p)
                   (declare (ignore kind okinds))
                   (let* ((tile (find op (pica-tiles) :key (lambda (tl) (getf tl :op))))
                          (srcs (mapcar #'reg kids))
                          (dest (if root out (+ #x10 (prog1 next (incf next)))))
                          (fields (list :dest dest :desc 0 :addr 0)))
                     (loop for param in (getf tile :params) for r in srcs
                           do (setq fields (list* (intern (format nil "SRC~D" (cdr (assoc param (getf tile :sources)))) :keyword)
                                                  r fields)))
                     (push (apply #'isa.pica:pica-assemble op fields) words)
                     (if root dest (- dest #x10))))))
        (if (eq (car plan) :leaf)
            (push (isa.pica:pica-assemble 'isa.pica::mov :dest out :src1 (reg plan) :src2 0 :desc 0 :addr 0) words)
            (node plan t))
        (push (isa.pica:pica-assemble 'isa.pica::end) words)
        (values (nreverse words) (isa.pica:pica-opdesc-word))))))

;;; ---- the blend unit: a guest's write of a pixel matched onto the PICA's blend, by proof ----------------
;;;
;;; A guest GPU that blends on its target's stored channels (docs/gfx.md, "Combining": the PS1's
;;; ((A - B) * C >> 7) + D on 5-bit channels) states one channel's stored result as an integer
;;; expression of
;;;
;;;   S8   the primitive's colour channel, 8 bits (the PICA's fragment colour: the TEV's output)
;;;   D5   the target's stored channel, 5 bits (RGB5A1)
;;;   DM   the target's stored 1-bit alpha (RGB5A1's A)
;;;
;;; The PICA's blend of a channel is one declared expression (src/isa/pica/frag.lisp: *PICA-BLEND-EXPR*
;;; and *PICA-BLEND-FACTOR-EXPR*, PICA-BLEND-FORM) between the colour buffer's read and write of the
;;; format (format.lisp: *PICA-C5TO8-EXPR*, *PICA-C8TO5-EXPR*). PICA-BLEND-MATCH searches its
;;; configurations: the equation (5), the source and destination factors (15 each) and, where a factor
;;; reads it, the constant colour's channel KC or alpha KA (0-255 each; one constant register, so KC is
;;; the same in the three colour channels):
;;;
;;;   1. samples: the configuration and the guest's expression on 16 inputs, then on every input of the
;;;      domain (2^14, or 2^11 with the source FLAT: its low 3 bits 0); a constant read by the source
;;;      factor is first tried where D5 is 0 and one read by the destination factor where S8 is 0 (there
;;;      the other factor's product is 0, so the other constant does not count)
;;;   2. proof: PROVE-SAME (prove.lisp, by SAT) of the guest's expression and the blend's, over the
;;;      fields S8 D5 DM (FLAT: S8's low 3 bits 0 assumed)
;;;
;;; -> (:exact (:eq e :sf f :df g :kc k :ka a)) or (:none): no configuration is equal on the domain.
;;; PICA-BLEND-ALPHA-MATCH is the same for the alpha channel: the stored bit (RGB5A1's A, the mask bit
;;; of a guest that keeps one there) as an expression of DM, the constant's alpha the colour's KA.
;;; Nothing here is a table from a guest's modes to configurations: the presenter gives the guest's
;;; expression (src/present/pcraster.lisp) and refuses, by name, what has no configuration.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(pica-blend-match pica-blend-alpha-match))

  (defparameter *pica-blend-fields* '((s8 . 8) (d5 . 5) (dm . 1)))

  (defun pica-blend-host (eq sf df kc ka sa)
    "a colour channel's stored result under the configuration: the blend of S8 over D5 as the buffer reads
     it, the destination alpha DM's, the source alpha SA; written back as 5 bits"
    (isa.pica::pica-c8to5-form
     (isa.pica::pica-blend-form eq sf df 's8 (isa.pica::pica-c5to8-form 'd5) sa (isa.pica::pica-c1to8-form 'dm) kc ka 0)))

  (defun pica-blend-alpha-host (eq sf df ka sa)
    "the alpha channel's stored bit under the configuration: the blend of the source alpha SA over DM as the
     buffer reads it, written back as 1 bit (the constant's alpha KA its factors' constant)"
    (let ((da (isa.pica::pica-c1to8-form 'dm)))
      (isa.pica::pica-c8to1-form (isa.pica::pica-blend-form eq sf df sa da sa da ka ka 1))))

  (defun pica-blend-domain (flat)
    (let ((out nil))
      (dotimes (dm 2)
        (dotimes (d5 32)
          (dotimes (s8 256)
            (when (or (not flat) (= (logand s8 7) 0))
              (push (list s8 d5 dm) out)))))
      (nreverse out)))

  (defun pica-blend-samples (domain)
    "16 points of DOMAIN: its corners, then a 32-bit LCG's picks"
    (let ((n (length domain)) (x 12345) (out nil))
      (push (first domain) out)
      (push (car (last domain)) out)
      (dotimes (i 14 (nreverse out))
        (setq x (logand (+ (* x 1103515245) 12345) #xFFFFFFFF))
        (push (nth (mod (ash x -8) n) domain) out))))

  (defun pica-blend-reads (code) (cond ((member code '(10 11)) :kc) ((member code '(12 13)) :ka)))

  (defun pica-blend-match (guest &key flat (sa 0))
    "the PICA blend configuration whose stored channel equals GUEST (an expression of S8 D5 DM) on the
     domain (FLAT: S8's low 3 bits 0), the source alpha SA -> (:exact config :tried n) or (:none :tried n)"
    (let* ((domain (pica-blend-domain flat))
           (samples (pica-blend-samples domain))
           (gfn (eval `(function (lambda (s8 d5 dm) (declare (ignorable s8 d5 dm)) ,guest))))
           (hfn (eval `(function (lambda (s8 d5 dm eq sf df kc ka)
                                   (declare (ignorable s8 d5 dm eq sf df kc ka))
                                   ,(pica-blend-host 'eq 'sf 'df 'kc 'ka sa)))))
           (want (make-hash-table :test #'equal))
           (tried 0))
      (dolist (p domain) (setf (gethash p want) (apply gfn p)))
      (flet ((ok (points e sf df kc ka)
               (dolist (p points t)
                 (unless (= (funcall hfn (first p) (second p) (third p) e sf df kc ka) (gethash p want))
                   (return nil))))
             (values-of (r) (if r (loop for k below 256 collect k) (list 0))))
        (let ((src-pts (pica-blend-samples (remove-if-not (lambda (p) (= (second p) 0)) domain)))
              (dst-pts (pica-blend-samples (remove-if-not (lambda (p) (= (first p) 0)) domain))))
          (dotimes (e 5)
            (dotimes (sf 15)
              (dotimes (df 15)
                (let* ((rs (pica-blend-reads sf)) (rd (pica-blend-reads df))
                       (kcs (values-of (or (eq rs :kc) (eq rd :kc))))
                       (kas (values-of (or (eq rs :ka) (eq rd :ka)))))
                  ;; two constants: each first where the other factor's product is 0
                  (when (and rs rd (not (eq rs rd)))
                    (progn
                      (if (eq rs :kc)
                          (setq kcs (remove-if-not (lambda (k) (ok src-pts e sf df k 0)) kcs)
                                kas (remove-if-not (lambda (k) (ok dst-pts e sf df 0 k)) kas))
                          (setq kas (remove-if-not (lambda (k) (ok src-pts e sf df 0 k)) kas)
                                kcs (remove-if-not (lambda (k) (ok dst-pts e sf df k 0)) kcs)))))
                  (dolist (kc kcs)
                    (dolist (ka kas)
                      (when (and (ok samples e sf df kc ka) (ok domain e sf df kc ka))
                        (incf tried)
                        (let ((r (prove-same guest (pica-blend-host e sf df kc ka sa)
                                             :fields *pica-blend-fields*
                                             :assume (and flat '(= (logand s8 7) 0)))))
                          (when (eq (car r) :proved)
                            (return-from pica-blend-match
                              (list :exact (list :eq e :sf sf :df df :kc kc :ka ka) :tried tried))))))))))))
        (list :none :tried tried))))

  (defun pica-blend-alpha-match (guest &key (sa 0) (ka 0))
    "the alpha channel's configuration whose stored bit equals GUEST (an expression of DM), the source alpha
     SA and the constant's alpha KA fixed -> (:exact (:eq e :sf f :df g)) or (:none)"
    (let ((gfn (eval `(function (lambda (dm) (declare (ignorable dm)) ,guest))))
          (hfn (eval `(function (lambda (dm eq sf df) (declare (ignorable dm eq sf df))
                                  ,(pica-blend-alpha-host 'eq 'sf 'df ka sa))))))
      (dotimes (e 5)
        (dotimes (sf 15)
          (dotimes (df 15)
            (when (and (= (funcall hfn 0 e sf df) (funcall gfn 0)) (= (funcall hfn 1 e sf df) (funcall gfn 1))
                       (eq (car (prove-same guest (pica-blend-alpha-host e sf df ka sa) :fields '((dm . 1))))
                           :proved))
              (return-from pica-blend-alpha-match (list :exact (list :eq e :sf sf :df df)))))))
      (list :none))))

;;; ---- the texture combiner: a guest's texel and colour matched onto a TEV stage --------------------
;;;
;;; A guest that combines a texel's channel with the primitive's colour (the PS1's texel * colour / 128 on
;;; a 5-bit texel channel T5 and an 8-bit colour channel C8, saturated) states one channel's stored result
;;; as an integer expression of T5 and C8. The PICA's is one TEV stage (src/isa/pica/frag.lisp:
;;; *PICA-TEV-OP-EXPR*, *PICA-TEV-SCALE-EXPR*) on its operands A (the texture's channel) and B, C (the
;;; primary colour's channel P), written back as 5 bits (format.lisp: *PICA-C8TO5-EXPR*). The texel's 8-bit
;;; value is the presenter's texture conversion's: one of ENCODINGS (expressions of T5: the texture
;;; formats' expansions of a 5-bit channel). The primary colour P is the presenter's choice per draw: for
;;; each C8 a P that gives the guest's result on every T5 (a table), as the guest's colour is constant
;;; over a flat primitive. PICA-TEV-MATCH searches the operation (the channel-wise ones), the scale and the
;;; encoding; each configuration's table is checked on its whole domain (32 x 256 points: the check is
;;; exhaustive, so it is the proof):
;;;
;;;   -> (:op op :scale s :enc k :table (p0 ... p255)), an entry nil where no P gives the guest's channel
;;;      for that C8; the configuration with the most entries, the first such (nil: none at all)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(pica-tev-match))

  (defun pica-tev-match (guest &key (encodings (list (isa.pica::pica-c5to8-form 't5))))
    "the TEV stage and the primary colour table whose stored channel equals GUEST (an expression of T5 and
     C8) -> (:op :scale :enc :table) or nil"
    (let* ((gfn (eval `(function (lambda (t5 c8) (declare (ignorable t5 c8)) ,guest))))
           (want (make-array (* 32 256)))
           ;; the texel values tried first: the ends, then the middle (a wrong P fails soonest)
           (order (append '(31 1 16 8 24 4 12 20 28) (loop for t5 below 32 unless (member t5 '(31 1 16 8 24 4 12 20 28)) collect t5)))
           (best nil) (best-n -1))
      (dotimes (c8 256) (dotimes (t5 32) (setf (aref want (+ (* 256 t5) c8)) (funcall gfn t5 c8))))
      (loop for enc in encodings for k from 0
            do (let ((efn (eval `(function (lambda (t5) ,enc)))))
                 (let ((a8 (make-array 32)))
                   (dotimes (t5 32) (setf (aref a8 t5) (funcall efn t5)))
                   (dolist (op '(1 0 8 9 2 3 4 5))
                     (dolist (scale '(1 2 4))
                       (flet ((host (t5 p) (isa.pica:pica-c8to5
                                            (isa.pica::pica-tev-scale (isa.pica::pica-tev-op op (aref a8 t5) p p) scale))))
                         ;; a configuration that can no longer beat the best one is left
                         (let* ((misses 0)
                                (table (loop for c8 below 256
                                             while (< misses (- 256 best-n))
                                             collect (let ((p (loop for p below 256
                                                                    when (every (lambda (t5) (= (host t5 p) (aref want (+ (* 256 t5) c8))))
                                                                                order)
                                                                      return p)))
                                                       (unless p (incf misses))
                                                       p))))
                           (let ((n (if (= (length table) 256) (count-if-not #'null table) -1)))
                             (when (> n best-n)
                               (setq best-n n best (list :op op :scale scale :enc k :table table)))
                             (when (= n 256) (return-from pica-tev-match best))))))))))
      (and (> best-n 0) best))))
