;;;; vd.lisp - a guest's colour combination matched onto the Voodoo's combine unit, by proof.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A guest GPU states what a pixel's colour is as an integer expression of its inputs, one
;;;; channel, 8 bits each (docs/gfx.md, "Combine stages"):
;;;;
;;;;   T TA   the texel and its alpha (TMU0's output, passed through: textureMode #x08241000)
;;;;   S SA   the shade: the iterated colour and alpha
;;;;   K KA   a constant colour and alpha (the Voodoo's color0 and color1 both hold it)
;;;;
;;;; The Voodoo's colour combine unit is one declared expression (src/isa/voodoo/combine.lisp,
;;;; *VD-COMBINE-EXPR*) of its controls and of sources fbzColorPath selects. VD-COMBINE-MATCH
;;;; searches every configuration (rgbselect, aselect, cc_localselect, cca_localselect and the
;;;; six controls: 10368 on the Voodoo2, whose mselect has the texel's RGB, 8640 on the SST-1),
;;;; each with the shade as the guest's or doubled at setup (the pair's choice): twice that:
;;;;
;;;;   1. samples: the configuration and the guest's expression on 48 pseudo-random inputs
;;;;      (the guest's evaluated from its expression); those equal on all are candidates
;;;;   2. proof: PROVE-SAME (prove.lisp, by SAT over all 2^48 inputs) of the guest's expression
;;;;      and the unit's with the configuration's sources substituted
;;;;   3. failing an exact one: the configuration of the least largest error on the samples,
;;;;      whose bound is then proved (|guest - unit| <= e, PROVE-SAME of the test against 1)
;;;;
;;;; -> (:exact config), (:within e config) or (:none e config): CONFIG a plist of the fields.
;;;; Nothing here is a table from guest combinations to configurations: the same search finds
;;;; the PS1's and an N64-style combiner's (tests/isel voodoo_combine).

(in-package :isel)

(defparameter *vd-guest-inputs* '(tx ta sh sa kc ka)
  "the inputs of a guest's channel expression: texel, its alpha, shade, its alpha, constant, its alpha")

(defun vd-config-sources (rgbsel asel lsel alsel &optional (scale 1))
  "the guest inputs the colour unit's OTHER, LOCAL, A_OTHER, A_LOCAL, F4 (texel alpha) and F5
   (texel RGB) read under the four selects ([SST1] 5.16); SCALE 2: the pair iterates twice the
   shade's colour, saturated (its start and gradients doubled at setup)"
  (let ((shade (if (= scale 2) '(min 255 (ash sh 1)) 'sh)))
   (list (case rgbsel (0 shade) (1 'tx) (t 'kc))
        (if (= lsel 0) shade 'kc)
        (case asel (0 'sa) (1 'ta) (t 'ka))
        (if (= alsel 0) 'sa 'ka)
        'ta 'tx)))

(defun vd-config-expr (config)
  "the colour unit under CONFIG as an expression of the guest's inputs"
  (destructuring-bind (&key rgbselect aselect localselect alocalselect zero-other sub-local mselect reverse add invert
                            (shade-scale 1))
      config
    (let ((src (vd-config-sources rgbselect aselect localselect alocalselect shade-scale)))
      ;; the unit's own names (its package's), bound to the sources and the controls
      `(let (,@(mapcar #'list isa.voodoo::*vd-combine-inputs* src)
             ,@(mapcar #'list (mapcar #'car isa.voodoo::*vd-combine-controls*)
                       (list zero-other sub-local mselect reverse add invert)))
         ,(isa.voodoo::vd-combine-expr)))))

(defun vd-config-evaluator (config)
  "the colour unit under CONFIG as a function of the guest inputs IN (a list in *VD-GUEST-INPUTS*'s
   order); CONFIG's fields and its sources' places in IN are read once, not at each input"
  (destructuring-bind (&key rgbselect aselect localselect alocalselect zero-other sub-local mselect reverse add invert
                            (shade-scale 1))
      config
    (let ((places (mapcar (lambda (s) (if (symbolp s) (position s *vd-guest-inputs*) :doubled-shade))
                          (vd-config-sources rgbselect aselect localselect alocalselect shade-scale)))
          (sh (position 'sh *vd-guest-inputs*)))
      (lambda (in)
        (let ((src (mapcar (lambda (k) (if (eq k :doubled-shade) (min 255 (* 2 (nth sh in))) (nth k in))) places)))
          (isa.voodoo::vd-combine (first src) (second src) (third src) (fourth src) (fifth src) (sixth src)
                                  zero-other sub-local mselect reverse add invert))))))

(defun vd-guest-eval (expr in &optional (names *vd-guest-inputs*))
  "the guest's EXPR on the inputs IN, named NAMES"
  (let ((env (mapcar #'cons names in)))
    (labels ((ev (x)
               (cond ((integerp x) x)
                     ((symbolp x) (or (cdr (assoc x env)) (error "vd-guest-eval: free ~S" x)))
                     ((eq (car x) 'let)
                      (let ((saved env))
                        (dolist (b (second x)) (push (cons (first b) (ev (second b))) env))
                        (prog1 (ev (third x)) (setq env saved))))
                     (t (let ((a (mapcar #'ev (cdr x))))
                          (ecase (car x)
                            (+ (apply #'+ a)) (- (apply #'- a)) (* (apply #'* a))
                            (ash (ash (first a) (second a))) (min (apply #'min a)) (max (apply #'max a))
                            (logand (apply #'logand a)) (floor (floor (first a) (second a)))))))))
      (ev expr))))

(defun vd-configs (mselects)
  "every configuration of the colour unit, MSELECTS factors"
  (let ((out nil))
   (dolist (sc '(1 2))
    (dotimes (rgbsel 3)
      (dotimes (asel 3)
        (dotimes (lsel 2)
          (dotimes (alsel 2)
            (dotimes (zo 2)
              (dotimes (sl 2)
                (dotimes (ms mselects)
                  (dotimes (rv 2)
                    (dotimes (ad 3)
                      (dotimes (iv 2)
                        (push (list :shade-scale sc :rgbselect rgbsel :aselect asel :localselect lsel :alocalselect alsel
                                    :zero-other zo :sub-local sl :mselect ms :reverse rv :add ad :invert iv)
                              out))))))))))))
    (nreverse out)))

(defvar *vd-sample-seed* 12345)

(defun vd-samples (n)
  "N input lists, pseudo-random (a 32-bit LCG), plus the corners 0 and 255"
  (let ((x *vd-sample-seed*) (out (list (make-list 6 :initial-element 0) (make-list 6 :initial-element 255))))
    (dotimes (i n out)
      (push (loop repeat 6 collect (progn (setq x (logand (+ (* x 1103515245) 12345) #xFFFFFFFF))
                                         (ldb (byte 8 16) x)))
            out))))

(defun vd-combine-match (guest &key (mselects (if (vd-voodoo2-p) 6 5)) (samples 48))
  "the colour unit's configuration that computes the guest's channel expression GUEST"
  (let* ((ins (vd-samples samples))
         (want (mapcar (lambda (in) (vd-guest-eval guest in)) ins))
         (fields (mapcar (lambda (s) (cons s 8)) *vd-guest-inputs*))
         (best nil) (best-err nil) (tried 0) (candidates 0))
    (dolist (c (vd-configs mselects))
      (let ((err 0) (ev (vd-config-evaluator c)))
        ;; a configuration whose error already reaches the best one's is neither a candidate nor the
        ;; best: its other samples change nothing
        (loop for in in ins for w in want
              until (and best-err (> err 0) (>= err best-err))
              do (setq err (max err (abs (- (funcall ev in) w)))))
        (when (= err 0)
          (incf candidates) (incf tried)
          (let ((r (prove-same guest (vd-config-expr c) :fields fields)))
            (when (eq (car r) :proved)
              (return-from vd-combine-match (list :exact c :candidates candidates)))))
        (when (or (null best-err) (< err best-err)) (setq best c best-err err))))
    ;; no exact one: prove the best's bound, the samples' largest error first, then up to 3 more
    ;; (a refutation is a counterexample the samples missed)
    (loop for e from best-err to (+ best-err 3)
          do (let ((r (prove-same `(if (<= (abs (- ,guest ,(vd-config-expr best))) ,e) 1 0) 1 :fields fields)))
               (when (eq (car r) :proved)
                 (return-from vd-combine-match (list :within e best :candidates candidates)))
               (unless (eq (car r) :refuted)
                 (return-from vd-combine-match (list :none best-err best :prover (car r))))))
    (list :none (+ best-err 4) best :candidates candidates)))

(defun vd-voodoo2-p ()
  (string= (symbol-name (isa-model 'isa.voodoo::voodoo)) "VOODOO2"))

;;; ---- two constants: the units' outputs as a table over samples --------------------------
;;;
;;; A guest with two constant colours (the N64's primitive and environment colours) has them
;;; in color0 and color1, apart. The inputs of its channels, 8 bits each (*VD2-INPUTS*):
;;;
;;;   TX TA SH SA   the texel and its alpha, the shade and its alpha, as above
;;;   K0 K0A        color0 and its alpha (LOCAL when cc_localselect is 1, A_LOCAL when
;;;                 cca_localselect is 1)
;;;   K1 K1A        color1 and its alpha (OTHER when rgbselect is 2, A_OTHER when aselect is 2)
;;;
;;; The pair may also iterate the shade times a constant (:shade 1: each vertex's colour and
;;; alpha times color0's, 2: times color1's; VD2-SHADE-PRODUCT, the unit's own product
;;; (x * (k + 1)) >> 8), for a guest whose channel has three factors.
;;;
;;; VD2-TABLES runs every configuration of the colour unit (3 shades x 3 rgbselect x 3
;;; aselect x 2 x 2 local selects x 288 controls: 31104 on the Voodoo2) and of the alpha unit
;;; (3 x 3 x 2 x 288) on a fixed set of samples, once. VD2-MATCH looks a guest's channels up
;;; by their outputs on the same samples: the configurations equal on every sample are the
;;; candidates; failing one, the configuration of the least largest error. The colour and
;;; the alpha unit share the shade's form, aselect and cca_localselect. VD2-PROVE then proves
;;; the answer's bound for every input, as VD-COMBINE-MATCH does.

(defparameter *vd2-inputs* '(tx ta sh sa k0 k0a k1 k1a))
(defparameter *vd2-sample-count* 40)

(defvar *vd2-samples* nil "the samples: lists of 8 inputs in *VD2-INPUTS*'s order")
(defvar *vd2-colour* nil "(config . outputs) for every colour configuration")
(defvar *vd2-colour-index* nil "outputs -> the colour configurations that give them")
(defvar *vd2-alpha* nil "(config . outputs) for every alpha configuration")
(defvar *vd2-alpha-index* nil)

(defmacro vd2-shade-product (x k) `(ash (* ,x (+ ,k 1)) -8))

(defun vd2-sources (shade rgbsel asel lsel alsel in)
  "the units' sources (OTHER LOCAL A_OTHER A_LOCAL) on the inputs IN (a list)"
  (destructuring-bind (tx ta sh sa k0 k0a k1 k1a) in
    (declare (ignore ta))
    (let ((sh (case shade (0 sh) (1 (vd2-shade-product sh k0)) (t (vd2-shade-product sh k1))))
          (sa (case shade (0 sa) (1 (vd2-shade-product sa k0a)) (t (vd2-shade-product sa k1a)))))
      (list (case rgbsel (0 sh) (1 tx) (t k1)) (if (= lsel 0) sh k0)
            (case asel (0 sa) (1 (second in)) (t k1a)) (if (= alsel 0) sa k0a)))))

(defun vd2-controls ()
  "every setting of a unit's six controls, as lists in *VD-COMBINE-CONTROLS*'s order"
  (let ((out nil))
    (dotimes (zo 2)
      (dotimes (sl 2)
        (dotimes (ms (if (vd-voodoo2-p) 6 5))
          (dotimes (rv 2)
            (dotimes (ad 3)
              (dotimes (iv 2)
                (push (list zo sl ms rv ad iv) out)))))))
    (nreverse out)))

(defun vd2-samples (n)
  "N lists of 8 inputs from the LCG of VD-SAMPLES, plus all 0 and all 255"
  (let ((x *vd-sample-seed*) (out (list (make-list 8 :initial-element 0) (make-list 8 :initial-element 255))))
    (dotimes (i n (nreverse out))
      (push (loop repeat 8 collect (progn (setq x (logand (+ (* x 1103515245) 12345) #xFFFFFFFF))
                                         (ldb (byte 8 16) x)))
            out))))

(defun vd2-colour-out (c in)
  "the colour unit under configuration C on the inputs IN"
  (destructuring-bind (&key shade rgbselect aselect localselect alocalselect controls) c
    (destructuring-bind (other local aother alocal) (vd2-sources shade rgbselect aselect localselect alocalselect in)
      (apply #'isa.voodoo::vd-combine other local aother alocal (second in) (first in) controls))))

(defun vd2-alpha-out (c in)
  "the alpha unit under configuration C on the inputs IN"
  (destructuring-bind (&key shade aselect alocalselect controls) c
    (destructuring-bind (other local aother alocal) (vd2-sources shade 0 aselect 0 alocalselect in)
      (declare (ignore other local))
      (apply #'isa.voodoo::vd-combine aother alocal aother alocal (second in) (second in) controls))))

(defun vd2-tables ()
  "the outputs of every configuration of both units on the samples (once)"
  (unless *vd2-colour*
    (setq *vd2-samples* (vd2-samples *vd2-sample-count*)
          *vd2-colour-index* (make-hash-table :test #'equal) *vd2-alpha-index* (make-hash-table :test #'equal))
    (let ((ctl (vd2-controls)))
      (dotimes (shade 3)
        (dotimes (asel 3)
          (dotimes (alsel 2)
            (dolist (k ctl)
              (let* ((c (list :shade shade :aselect asel :alocalselect alsel :controls k))
                     (v (mapcar (lambda (in) (vd2-alpha-out c in)) *vd2-samples*)))
                (push (cons c v) *vd2-alpha*)
                (push c (gethash (list* shade asel alsel v) *vd2-alpha-index*))))
            (dotimes (rgbsel 3)
              (dotimes (lsel 2)
                (dolist (k ctl)
                  (let* ((c (list :shade shade :rgbselect rgbsel :aselect asel :localselect lsel
                                  :alocalselect alsel :controls k))
                         (v (mapcar (lambda (in) (vd2-colour-out c in)) *vd2-samples*)))
                    (push (cons c v) *vd2-colour*)
                    (push c (gethash v *vd2-colour-index*)))))))))
      (setq *vd2-colour* (nreverse *vd2-colour*) *vd2-alpha* (nreverse *vd2-alpha*))))
  nil)

(defun vd2-error (a b)
  (let ((e 0)) (loop for x in a for y in b do (setq e (max e (abs (- x y))))) e))

(defun vd2-match (colour alpha &key (shades '(0 1 2)))
  "the units' configurations for a guest whose channels give COLOUR and ALPHA (functions of
   an input list) -> (:colour c :alpha a :error (ec ea)): ERROR the largest on the samples,
   (0 0) for configurations equal to the guest on every sample; SHADES the shade's forms the
   pair allows"
  (vd2-tables)
  (let* ((wc (mapcar colour *vd2-samples*)) (wa (mapcar alpha *vd2-samples*))
         (exact (gethash wc *vd2-colour-index*)))
    (dolist (c (reverse exact))
      (let ((a (and (member (getf c :shade) shades)
                    (gethash (list* (getf c :shade) (getf c :aselect) (getf c :alocalselect) wa) *vd2-alpha-index*))))
        (when a (return-from vd2-match (list :colour c :alpha (car (last a)) :error (list 0 0))))))
    ;; the least error: the colour unit first, then the alpha unit with its shared selects
    (let ((best nil) (best-e nil))
      (dolist (e *vd2-colour*)
        (let ((err (if (member (getf (car e) :shade) shades) (vd2-error (cdr e) wc) 1000)))
          (when (or (null best-e) (< err (first best-e)))
            (setq best (list (car e)) best-e (list err)))
          (when (and best-e (= err (first best-e)) (not (member (car e) best)))
            (push (car e) best))))
      (let ((pick nil) (pick-e nil))
        (dolist (c best)
          (dolist (e *vd2-alpha*)
            (let ((a (car e)))
              (when (and (= (getf a :shade) (getf c :shade)) (= (getf a :aselect) (getf c :aselect))
                         (= (getf a :alocalselect) (getf c :alocalselect)))
                (let ((err (vd2-error (cdr e) wa)))
                  (when (or (null pick-e) (< err pick-e))
                    (setq pick (list c a) pick-e err)))))))
        (list :colour (first pick) :alpha (second pick) :error (list (first best-e) pick-e))))))

(defun vd2-unit-expr (c alpha)
  "the colour unit (ALPHA nil) or the alpha unit under C as an expression of *VD2-INPUTS*"
  (destructuring-bind (&key shade (rgbselect 0) aselect (localselect 0) alocalselect controls) c
    (flet ((prod (x k) `(ash (* ,x (+ ,k 1)) -8)))
      (let* ((sh (case shade (0 'sh) (1 (prod 'sh 'k0)) (t (prod 'sh 'k1))))
             (sa (case shade (0 'sa) (1 (prod 'sa 'k0a)) (t (prod 'sa 'k1a))))
             (aother (case aselect (0 sa) (1 'ta) (t 'k1a))) (alocal (if (= alocalselect 0) sa 'k0a))
             (src (if alpha
                      (list aother alocal aother alocal 'ta 'ta)
                      (list (case rgbselect (0 sh) (1 'tx) (t 'k1)) (if (= localselect 0) sh 'k0)
                            aother alocal 'ta 'tx))))
        `(let (,@(mapcar #'list isa.voodoo::*vd-combine-inputs* src)
               ,@(mapcar #'list (mapcar #'car isa.voodoo::*vd-combine-controls*) controls))
           ,(isa.voodoo::vd-combine-expr))))))

(defun vd2-prove (guest config alpha e)
  "is |GUEST - the unit under CONFIG| <= E for every input? GUEST an expression of
   *VD2-INPUTS* -> :proved, :refuted or the prover's answer"
  (car (prove-same `(if (<= (abs (- ,guest ,(vd2-unit-expr config alpha))) ,e) 1 0) 1
                   :fields (mapcar (lambda (s) (cons s 8)) *vd2-inputs*))))
