;;;; psxgpuvd.lisp - the PS1 GPU's pair with the Voodoo: its primitives drawn by Voodoo writes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS1 GPU (src/isa/psxgpu) leaves each primitive in the abstract state and calls
;;;; GPU-DRAWN; VRAM's other changes call GPU-WRITTEN. Here, for each:
;;;;
;;;;   state    what the Voodoo's state must be, as abstract fields (the scissor of the drawing
;;;;            area, the dither, no depth, RGB writes), planned into register writes by
;;;;            VD-STATE-PLAN (splan.lisp): no table of PS1 modes
;;;;   colour   the colour unit's configuration that computes the PS1's colour, found by
;;;;            VD-COMBINE-MATCH (src/isel/vd.lisp): the shade, as the PS1's untextured colour
;;;;   blend    the PS1's semi-transparency ((A - B) * C >> 7) + D on the stored pixel, matched
;;;;            onto the Voodoo's blend (alphaMode's factors, the iterated alpha a constant) by
;;;;            search, exact on every (source, destination) pair: VD-BLEND-MATCH; else a
;;;;            sequence of passes (VD-BLEND-SEQUENCE: B - F is invert, add, invert); else
;;;;            refused with that reason
;;;;   geometry the CPU side (the hybrid of docs/gfx.md): triangle setup (start values and
;;;;            gradients from the vertices: the SST-1 has no setup unit), the PS1's pixel
;;;;            corners as the Voodoo's centres (every vertex moved by half a pixel: a centre
;;;;            test of the moved triangle is the corner test of the PS1's), lines and
;;;;            rectangles as triangles
;;;;   VRAM     a rectangle written otherwise (fill, copy, upload) copied by LFB writes (the
;;;;            CPU side: [SST1] 5.20 format 2, lanes ABGR for the PS1's red-low pixels)
;;;;
;;;; VRAM is the Voodoo's buffer 0 one to one: rows of 1024 pixels (the Voodoo2's 32 tiles of 32),
;;;; buffers 256 pages apart. Refused and counted (*PV-REFUSED*): textured primitives (their
;;;; CPU side, CLUT expansion and the upload into texture memory, is not written yet), the
;;;; mask bit, blend modes no sequence of passes makes.

(in-package :isa.voodoo)

(defvar *pv-vd* nil)
(defvar *pv-refused* nil "((reason . count) ...)")
(defvar *pv-writes* 0)
(defvar *pv-blends* nil "(mode-key . plan) memo")

(defun pv-refuse (why)
  (let ((e (assoc why *pv-refused* :test #'string=)))
    (if e (incf (cdr e)) (push (cons why 1) *pv-refused*))))

(defun pv-w (name v)
  (incf *pv-writes*)
  (vd-write *pv-vd* (second (vd-find-register (vd-build-table) name)) (logand v #xFFFFFFFF)))

(defun pv-init ()
  (setq *pv-vd* (make-vd) *pv-refused* nil *pv-writes* 0)
  ;; rows of 1024 pixels: the Voodoo2's 32 tiles of 32 ([V2SPEC] 5.53: tiles-5, tiles, tiles-0);
  ;; the SST-1's rows end at 15 tiles of 64, 960 pixels ([SST1] 5.43): VRAM does not fit
  (with-model (voodoo)
    (feature-case
     (:setup (pv-w "fbiInit1" (vd-set-field fbiInit1 tiles-5 0 1)))
     (t (pv-refuse "the SST-1's rows hold 960 pixels, VRAM's 1024")
        (pv-w "fbiInit1" (vd-set-field fbiInit1 tiles 0 15)))))
  (pv-w "fbiInit2" (vd-set-field fbiInit2 buffer-offset 0 256)))

;;; ---- the blend: a search over alphaMode's factors and a constant alpha -----------------

(defun pv-guest-blend (a b c d s dd)
  "the PS1's equation on 8-bit channels: ((A - B) * C >> 7) + D, clamped ([PSXSPX] semi-transparency)"
  (flet ((pick (x) (cond ((= x (gfx-code combine-color source)) s) ((= x (gfx-code combine-color destination)) dd) (t 0))))
    (min 255 (max 0 (+ (ash (* (- (pick a) (pick b)) c) -7) (pick d))))))

(defun pv-voodoo-blend (sf df alpha s dd)
  "alphaMode's blend of the source S (alpha ALPHA) with the destination DD (raster.lisp's equation)"
  (let ((vd *pv-vd*))
    (declare (ignorable vd))
    (vd-ch (vd-blend-1 sf df alpha s dd) 0)))

(defun vd-blend-1 (sf df alpha s dd)
  (let ((src (vd-argb alpha s s s)) (dst (vd-argb 255 dd dd dd)))
    (logior (ash (vd-clamp (ash (+ (* s (if (= sf 15) (+ (min alpha 1) 1) (vd-blend-factor sf alpha 255 src dst src 0)))
                                   (* dd (vd-blend-factor df alpha 255 src src src 0))) -8) 0 255) 0))))

(defun vd-blend-match (a b c d)
  "the factors and the alpha that make the PS1's equation exactly on all 65536 pairs, or nil"
  (let ((key (list a b c d)))
    (or (cdr (assoc key *pv-blends* :test #'equal))
        (let ((found nil))
          (dolist (alpha (remove-duplicates (list (max 0 (- (* 2 c) 1)) (min 255 (* 2 c)) 255 0)))
            (dolist (sf '(0 1 2 3 4 5 6 7))
              (dolist (df '(0 1 2 3 4 5 6 7))
                (when (and (not found)
                           (loop for k below 256    ; samples first: (s, d) on a 16 x 16 grid
                                 always (let ((s (* 17 (ldb (byte 4 0) k))) (dd (* 17 (ldb (byte 4 4) k))))
                                          (= (pv-voodoo-blend sf df alpha s dd) (pv-guest-blend a b c d s dd)))))
                  ;; then every pair
                  (when (loop for k below 65536
                              always (let ((s (ldb (byte 8 0) k)) (dd (ldb (byte 8 8) k)))
                                       (= (pv-voodoo-blend sf df alpha s dd) (pv-guest-blend a b c d s dd))))
                    (setq found (list sf df alpha)))))))
          (push (cons key (or found :none)) *pv-blends*)
          (or found :none)))))

;;; ---- more passes: a search over sequences of blends -----------------------------------
;;;
;;; When no single pass makes the guest's equation, the same primitive is drawn more than
;;; once, each pass a blend of the stored pixel with a source that is either the primitive's
;;; colour or white (the shade set to #xFFFFFF). A breadth-first search over sequences of up
;;; to *VD-PASS-DEPTH* passes, sequences that compute the same function on the samples kept
;;; once; a sequence equal on the samples is then checked on all 65536 pairs. The alphabet:
;;; the factors that do not read alpha (zero, colour, one, one minus colour). Example: B - F
;;; (the PS1's mode 2) is 255 - ((255 - B) + F), three passes: invert, add, invert.

(defparameter *vd-pass-depth* 3)
(defparameter *vd-pass-factors* '(0 2 4 6))

(defun vd-pass-apply (pass s dd)
  "one pass (white sf df) on the source S and the stored DD"
  (pv-voodoo-blend (second pass) (third pass) 255 (if (= (first pass) 1) 255 s) dd))

(defun vd-seq-apply (seq s dd)
  (dolist (p seq dd) (setq dd (vd-pass-apply p s dd))))

(defun vd-blend-sequence (a b c d)
  "the shortest sequence of passes making the PS1's equation exactly, or nil"
  (let* ((samples (loop for k below 256 collect (cons (* 17 (ldb (byte 4 0) k)) (* 17 (ldb (byte 4 4) k)))))
         (target (mapcar (lambda (x) (pv-guest-blend a b c d (car x) (cdr x))) samples))
         (alphabet (loop for w in '(0 1) append
                         (loop for sf in *vd-pass-factors* append
                               (loop for df in *vd-pass-factors* collect (list w sf df)))))
         (seen (make-hash-table :test #'equal))
         (level (list (cons nil (mapcar #'cdr samples)))))
    (dotimes (depth *vd-pass-depth*)
      (let ((next nil))
        (dolist (st level)
          (dolist (p alphabet)
            (let ((vals (mapcar (lambda (x v) (vd-pass-apply p (car x) v)) samples (cdr st)))
                  (seq (append (car st) (list p))))
              (unless (gethash vals seen)
                (setf (gethash vals seen) t)
                (when (and (equal vals target)
                           (loop for k below 65536
                                 always (let ((s (ldb (byte 8 0) k)) (dd (ldb (byte 8 8) k)))
                                          (= (vd-seq-apply seq s dd) (pv-guest-blend a b c d s dd)))))
                  (return-from vd-blend-sequence seq))
                (push (cons seq vals) next)))))
        (setq level next)))
    nil))

;;; ---- the state ---------------------------------------------------------------------------

(defun pv-passes (gfx)
  "the passes ((white sf df alpha) ...) for the primitive's blend: one when no blend or one
   blend makes it, more from VD-BLEND-SEQUENCE, nil (refused) when none makes it"
  (if (= (gs combine enable) 0)
      (list (list 0 nil nil 255))
      (let* ((key (list (gs combine a) (gs combine b) (gs combine fixed) (gs combine d)))
             (m (apply #'vd-blend-match key)))
        (if (not (eq m :none))
            (list (list 0 (first m) (second m) (third m)))
            (let ((e (assoc (cons :seq key) *pv-blends* :test #'equal)))
              (unless e
                (setq e (cons (cons :seq key) (apply #'vd-blend-sequence key)))
                (push e *pv-blends*))
              (or (mapcar (lambda (p) (list (first p) (second p) (third p) 255)) (cdr e))
                  (progn (pv-refuse (format nil "semi-transparency ~{~D~^ ~}: no sequence of ~D passes makes it"
                                            key *vd-pass-depth*))
                         nil)))))))

(defun pv-state (gfx pass)
  "plan and write the Voodoo's state for one PASS of the PS1's primitive in GFX"
  (let ((wants `(((depth test) 0) ((blend 0 write-mask) 7) ((raster dither) ,(gs raster dither))
                 ((coordinates origin-bottom) 0) ((scissor count) 1)
                 ((scissor 0 x) ,(gs scissor 0 x)) ((scissor 0 y) ,(gs scissor 0 y))
                 ((scissor 0 width) ,(gs scissor 0 width)) ((scissor 0 height) ,(gs scissor 0 height)))))
    (setq wants (append wants (if (null (second pass))
                                  '(((blend 0 enable) 0))
                                  `(((blend 0 enable) 1) ((blend 0 src-color) ,(vd-blend-code (second pass) t))
                                    ((blend 0 dst-color) ,(vd-blend-code (third pass) nil))))))
    (multiple-value-bind (writes refused) (vd-state-plan *pv-vd* wants)
      (dolist (r refused) (pv-refuse (third r)))
      (dolist (w writes)
        (unless (= (cdr w) (vd-current *pv-vd* (car w))) (pv-w (car w) (cdr w)))))
    ;; the colour: the unit's configuration for the PS1's untextured colour, the shade
    (let ((c (second (vd-combine-match-memo 'isel::sh))))
      (pv-w "fbzColorPath" (vd-config-register c)))
    (fourth pass)))

(defvar *pv-combines* nil)
(defun vd-combine-match-memo (guest)
  (or (cdr (assoc guest *pv-combines* :test #'equal))
      (let ((r (isel::vd-combine-match guest))) (push (cons guest r) *pv-combines*) r)))

(defun vd-config-register (c)
  "fbzColorPath from a configuration's fields (its keys are fields.lisp's names)"
  (let ((v 0))
    (setq v (vd-set-field fbzColorPath rgbselect v (getf c :rgbselect))
          v (vd-set-field fbzColorPath aselect v (getf c :aselect))
          v (vd-set-field fbzColorPath cc-localselect v (getf c :localselect))
          v (vd-set-field fbzColorPath cca-localselect v (getf c :alocalselect))
          v (vd-set-field fbzColorPath cc-zero-other v (getf c :zero-other))
          v (vd-set-field fbzColorPath cc-sub-clocal v (getf c :sub-local))
          v (vd-set-field fbzColorPath cc-mselect v (getf c :mselect))
          v (vd-set-field fbzColorPath cc-reverse-blend v (getf c :reverse))
          v (vd-set-field fbzColorPath cc-add-clocal v (logand (getf c :add) 1))
          v (vd-set-field fbzColorPath cc-add-alocal v (ash (getf c :add) -1))
          v (vd-set-field fbzColorPath cc-invert-output v (getf c :invert)))
    v))

;;; ---- geometry: triangle setup on the CPU ------------------------------------------------

(defun pv-triangle (v0 v1 v2 alpha)
  "a triangle of (x y colour) vertices in whole pixels: setup, then triangleCMD"
  (let ((vs (sort (list v0 v1 v2) #'< :key #'second)))
    (destructuring-bind ((x0 y0 c0) (x1 y1 c1) (x2 y2 c2)) vs
      (let ((det (- (* (- x1 x0) (- y2 y0)) (* (- x2 x0) (- y1 y0)))))
        (unless (= det 0)
          (dolist (ch '((0 "startR" "dRdX" "dRdY") (8 "startG" "dGdX" "dGdY") (16 "startB" "dBdX" "dBdY")))
            (let* ((s (first ch)) (a (ldb (byte 8 s) c0)) (b (ldb (byte 8 s) c1)) (c (ldb (byte 8 s) c2))
                   (dx (round (* 4096 (- (* (- b a) (- y2 y0)) (* (- c a) (- y1 y0)))) det))
                   (dy (round (* 4096 (- (* (- c a) (- x1 x0)) (* (- b a) (- x2 x0)))) det)))
              (pv-w (second ch) (ash a 12)) (pv-w (third ch) dx) (pv-w (fourth ch) dy)))
          (pv-w "startA" (ash alpha 12)) (pv-w "dAdX" 0) (pv-w "dAdY" 0)
          ;; half a pixel: the PS1's corner test as the Voodoo's centre test
          (pv-w "vertexAx" (+ (* 16 x0) 8)) (pv-w "vertexAy" (+ (* 16 y0) 8))
          (pv-w "vertexBx" (+ (* 16 x1) 8)) (pv-w "vertexBy" (+ (* 16 y1) 8))
          (pv-w "vertexCx" (+ (* 16 x2) 8)) (pv-w "vertexCy" (+ (* 16 y2) 8))
          (pv-w "triangleCMD" 0))))))

(defun pv-drawn (gpu)
  (let* ((gfx (isa.psxgpu::gpu-gfx gpu)) (n (gs immediate count)) (top (gs primitive topology)))
    (flet ((vx (i) (list (gs immediate i x) (gs immediate i y)
                         (if (= (gs raster shade-model) (gfx-code shade-model flat)) (gs immediate 0 color)
                             (gs immediate i color)))))
      (cond
        ((= (gs texture 0 enable) 1) (pv-refuse "textured: the CPU's CLUT expansion and upload are not written"))
        (t
         (dolist (pass (pv-passes gfx))
           (let ((alpha (pv-state gfx pass)) (white (= (first pass) 1)))
             (flet ((vx (i) (let ((v (vx i))) (if white (list (first v) (second v) #xFFFFFF) v))))
             (cond
               ((= top (gfx-code topology rectangle-list))
                (let ((a (vx 0)) (b (vx 1)))
                  (pv-triangle a (list (first b) (second a) (third a)) (list (first a) (second b) (third a)) alpha)
                  (pv-triangle (list (first b) (second a) (third a)) b (list (first a) (second b) (third a)) alpha)))
               ((= top (gfx-code topology line-list))
                ;; a line as a parallelogram one pixel across its minor axis, its last pixel included
                (destructuring-bind (x0 y0 c0) (vx 0)
                  (destructuring-bind (x1 y1 c1) (vx 1)
                    (if (>= (abs (- x1 x0)) (abs (- y1 y0)))
                        (let ((e (if (>= x1 x0) 1 -1)))
                          (pv-triangle (list x0 y0 c0) (list (+ x1 e) y1 c1) (list (+ x1 e) (+ y1 1) c1) alpha)
                          (pv-triangle (list x0 y0 c0) (list (+ x1 e) (+ y1 1) c1) (list x0 (+ y0 1) c0) alpha))
                        (let ((e (if (>= y1 y0) 1 -1)))
                          (pv-triangle (list x0 y0 c0) (list x1 (+ y1 e) c1) (list (+ x1 1) (+ y1 e) c1) alpha)
                          (pv-triangle (list x0 y0 c0) (list (+ x1 1) (+ y1 e) c1) (list (+ x0 1) y0 c0) alpha))))))
               (t (pv-triangle (vx 0) (vx 1) (vx 2) alpha)
                  (when (= n 4) (pv-triangle (vx 1) (vx 2) (vx 3) alpha))))))))))))

(defun pv-written (gpu x y w h)
  "VRAM's rectangle copied into the Voodoo's buffer 0 by LFB writes (format 2, lanes ABGR)"
  (pv-w "lfbMode" (logior (vd-set-field lfbMode write-format 0 2) (vd-set-field lfbMode lanes 0 1)))
  (dotimes (j h)
    (dotimes (i w)
      (let ((px (logand (+ x i) 1023)) (py (logand (+ y j) 511)))
        (vd-lfb-write16 *pv-vd* px py (isa.psxgpu::vram-ref gpu px py))))))
