;;;; combine.lisp - the Voodoo's combine units, as one declared equation.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The colour combine unit, the alpha combine unit ([SST1] 5.16, its figure) and each TMU's
;;;; texture combine units ([SST1] 5.50) are one circuit: on 8-bit channels,
;;;;
;;;;   A    = 0 when zero_other, else OTHER
;;;;   B    = LOCAL when sub_clocal, else 0
;;;;   F    = mselect's factor: 0, LOCAL, A_OTHER, A_LOCAL, F4 or F5 (the colour unit: the
;;;;          texel's alpha, the texel's RGB [V2SPEC]; a TMU: the detail factor, the LOD's
;;;;          fraction); F XOR #xFF when reverse_blend is 0; then F + 1 (0.9.0)
;;;;   out  = clamp(((A - B) * F) >> 8 + D, 0, 255), D = 0, LOCAL or A_LOCAL (add_clocal,
;;;;          add_alocal); out XOR #xFF when invert_output
;;;;
;;;; (the order of the steps and the + 1: [MAME] voodoo_render.cpp, combine_color). The alpha
;;;; units are the same with OTHER = A_OTHER and LOCAL = A_LOCAL. *VD-COMBINE-EXPR* is that
;;;; equation, an integer expression of the channel's inputs and the unit's controls; VD-COMBINE
;;;; is the function made from it (the reference rasterizer's), and the combine matcher
;;;; (src/isel/vd.lisp) proves a guest's combination equal to it, by the same expression.

(in-package :isa.voodoo)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *vd-combine-inputs* '(other local aother alocal f4 f5)
    "a channel's inputs, 8 bits each")
  (defparameter *vd-combine-controls* '((zero-other . 1) (sub-local . 1) (mselect . 3) (reverse . 1) (add . 2) (invert . 1))
    "a unit's controls and their widths: ADD 0 none, 1 LOCAL, 2 A_LOCAL")
  (defparameter *vd-combine-expr*
    '(let* ((a (if (= zero-other 1) 0 other))
            (b (if (= sub-local 1) local 0))
            (f (if (= mselect 0) 0
                   (if (= mselect 1) local
                       (if (= mselect 2) aother
                           (if (= mselect 3) alocal
                               (if (= mselect 4) f4 f5))))))
            (f1 (+ (if (= reverse 1) f (- 255 f)) 1))
            (d (if (= add 1) local (if (= add 2) alocal 0)))
            (v (+ (ash (* (- a b) f1) -8) d))
            (c (min (max v 0) 255)))
       (if (= invert 1) (- 255 c) c))
    "one channel of a combine unit [SST1] 5.16, 5.50"))

(defmacro define-vd-combine ()
  `(defun vd-combine (other local aother alocal f4 f5 zero-other sub-local mselect reverse add invert)
     "one channel of a combine unit: *VD-COMBINE-EXPR*"
     (declare (type u8 other local aother alocal f4 f5) (type u8 zero-other sub-local mselect reverse add invert))
     ,*vd-combine-expr*))
(define-vd-combine)

(defun vd-combine-expr () *vd-combine-expr*)

;;; ---- a unit's controls, from its register ----------------------------------------------
;;; fbzColorPath's colour unit, its alpha unit; textureMode's two units. Each: the six controls
;;; of *VD-COMBINE-CONTROLS* packed as zero-other | sub-local << 1 | mselect << 2 | reverse << 5 |
;;; add << 6 | invert << 8 (VD-CC).

(defmacro vd-cc (zero sub msel rev add inv)
  `(logior ,zero (ash ,sub 1) (ash ,msel 2) (ash ,rev 5) (ash ,add 6) (ash ,inv 8)))

(defun vd-cc-color (fcp)
  "fbzColorPath's colour unit's controls"
  (declare (type u32 fcp))
  (vd-cc (vd-field fbzColorPath cc-zero-other fcp) (vd-field fbzColorPath cc-sub-clocal fcp)
         (vd-field fbzColorPath cc-mselect fcp) (vd-field fbzColorPath cc-reverse-blend fcp)
         (logior (vd-field fbzColorPath cc-add-clocal fcp) (ash (vd-field fbzColorPath cc-add-alocal fcp) 1))
         (vd-field fbzColorPath cc-invert-output fcp)))

(defun vd-cc-alpha (fcp)
  "fbzColorPath's alpha unit's controls (mselect 1 and 3 both A_LOCAL; add A_LOCAL)"
  (declare (type u32 fcp))
  (vd-cc (vd-field fbzColorPath cca-zero-other fcp) (vd-field fbzColorPath cca-sub-clocal fcp)
         (vd-field fbzColorPath cca-mselect fcp) (vd-field fbzColorPath cca-reverse-blend fcp)
         (ash (logior (vd-field fbzColorPath cca-add-clocal fcp) (vd-field fbzColorPath cca-add-alocal fcp)) 1)
         (vd-field fbzColorPath cca-invert-output fcp)))

(defun vd-tc-color (tm)
  "textureMode's colour unit's controls"
  (declare (type u32 tm))
  (vd-cc (vd-field textureMode tc-zero-other tm) (vd-field textureMode tc-sub-clocal tm)
         (vd-field textureMode tc-mselect tm) (vd-field textureMode tc-reverse-blend tm)
         (logior (vd-field textureMode tc-add-clocal tm) (ash (vd-field textureMode tc-add-alocal tm) 1))
         (vd-field textureMode tc-invert-output tm)))

(defun vd-tc-alpha (tm)
  (declare (type u32 tm))
  (vd-cc (vd-field textureMode tca-zero-other tm) (vd-field textureMode tca-sub-clocal tm)
         (vd-field textureMode tca-mselect tm) (vd-field textureMode tca-reverse-blend tm)
         (ash (logior (vd-field textureMode tca-add-clocal tm) (vd-field textureMode tca-add-alocal tm)) 1)
         (vd-field textureMode tca-invert-output tm)))

(defun vd-combine-cc (other local aother alocal f4 f5 cc)
  "a channel through a unit with packed controls CC"
  (declare (type u8 other local aother alocal f4 f5) (type u16 cc))
  (vd-combine other local aother alocal f4 f5 (ldb (byte 1 0) cc) (ldb (byte 1 1) cc) (ldb (byte 3 2) cc)
              (ldb (byte 1 5) cc) (ldb (byte 2 6) cc) (ldb (byte 1 8) cc)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vd-config-register (c)
    "fbzColorPath from a configuration of src/isel/vd.lisp's VD-COMBINE-MATCH (a plist: its keys are
     fields.lisp's names); at build time too (the presenter's colour path, src/present/vdraster.lisp)"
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
      v)))
