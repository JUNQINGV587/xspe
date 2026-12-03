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

(defun vd-config-eval (config in)
  "the colour unit under CONFIG on the guest inputs IN (a list in *VD-GUEST-INPUTS*'s order)"
  (destructuring-bind (&key rgbselect aselect localselect alocalselect zero-other sub-local mselect reverse add invert
                            (shade-scale 1))
      config
    (let ((src (mapcar (lambda (s) (if (symbolp s) (nth (position s *vd-guest-inputs*) in)
                                       (min 255 (* 2 (nth (position 'sh *vd-guest-inputs*) in)))))
                       (vd-config-sources rgbselect aselect localselect alocalselect shade-scale))))
      (isa.voodoo::vd-combine (first src) (second src) (third src) (fourth src) (fifth src) (sixth src)
                              zero-other sub-local mselect reverse add invert))))

(defun vd-guest-eval (expr in)
  "the guest's EXPR on the inputs IN"
  (let ((env (mapcar #'cons *vd-guest-inputs* in)))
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
      (let ((err 0))
        (loop for in in ins for w in want
              do (setq err (max err (abs (- (vd-config-eval c in) w)))))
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
