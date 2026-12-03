;;;; fields.lisp - the fields of the Voodoo's registers, from the bit tables of the specifications.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The bit tables of section 5 are prose in a table ("12:10 Color Combine Unit control (cc_mselect
;;;; mux control: ...)"): their rows are generated (gen/<model>.lisp, VD-BIT-TABLE), their names are
;;;; not. Each field is named here once, with the section of each specification it comes from;
;;;; tests/isa/voodoo (voodoo_regs) checks every field against a row of the generated bit table
;;;; of its register's section, with the same bits.
;;;;
;;;;   (defvdfields fbzColorPath ("5.16" "5.17") (rgbselect 0 2) ... (clamp 28 1 :models (voodoo2)))
;;;;   (vd-field fbzColorPath cc-mselect v)        ; (ldb (byte 3 10) v)
;;;;   (vd-set-field fbzColorPath cc-mselect v 4)  ; V with the field 4
;;;;
;;;; The sections are [SST1]'s then [V2SPEC]'s. A field with :models is in those models only.

(in-package :isa.voodoo)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vd-fields* nil "((register sections (field lo width models) ...) ...)")

  (defun vd-fields (register)
    "the fields of REGISTER: ((field lo width models) ...)"
    (or (cddr (find (string register) *vd-fields* :key (lambda (e) (string (car e))) :test #'string-equal))
        (error "no fields of the Voodoo register ~A (fields.lisp)" register)))

  (defun vd-field-list ()
    "every (register sections fields) DEFVDFIELDS declared"
    *vd-fields*)

  (defun vd-find-field (register field)
    (or (find (string field) (vd-fields register) :key (lambda (f) (string (car f))) :test #'string-equal)
        (error "the Voodoo register ~A has no field ~A (fields.lisp)" register field))))

(defmacro defvdfields (register sections &rest fields)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *vd-fields*
           (append (remove ',register *vd-fields* :key #'car)
                   (list '(,register ,sections
                           ,@(mapcar (lambda (f) (list (first f) (second f) (third f) (getf (cdddr f) :models)))
                                     fields)))))
     ',register))

(defmacro vd-field (register field value)
  "FIELD of a value of REGISTER"
  (let ((f (vd-find-field register field)))
    `(ldb (byte ,(third f) ,(second f)) ,value)))

(defmacro vd-set-field (register field value new)
  "VALUE of REGISTER with FIELD set to NEW"
  (let ((f (vd-find-field register field)))
    `(dpb ,new (byte ,(third f) ,(second f)) ,value)))

;;; ---- the pixel pipeline ([SST1] 5.16 - 5.30, [V2SPEC] 5.17 - 5.33) ---------------------------

(defvdfields fbzColorPath ("5.16" "5.17")
  (rgbselect 0 2) (aselect 2 2) (cc-localselect 4 1) (cca-localselect 5 2) (cc-localselect-override 7 1)
  (cc-zero-other 8 1) (cc-sub-clocal 9 1) (cc-mselect 10 3) (cc-reverse-blend 13 1) (cc-add-clocal 14 1)
  (cc-add-alocal 15 1) (cc-invert-output 16 1)
  (cca-zero-other 17 1) (cca-sub-clocal 18 1) (cca-mselect 19 3) (cca-reverse-blend 22 1)
  (cca-add-clocal 23 1) (cca-add-alocal 24 1) (cca-invert-output 25 1)
  (param-adjust 26 1) (texture-enable 27 1)
  (clamp 28 1 :models (voodoo2)) (antialias 29 1 :models (voodoo2)))

(defvdfields fogMode ("5.17" "5.18")
  (enable 0 1) (fogadd 1 1) (fogmult 2 1) (fogalpha 3 1) (fogz 4 1) (fogconstant 5 1)
  (fogdither 6 1 :models (voodoo2)) (fogzones 7 1 :models (voodoo2)))

(defvdfields alphaMode ("5.18" "5.19")
  (alpha-test 0 1) (alpha-func 1 3) (alpha-blend 4 1) (antialias 5 1 :models (sst1)) ; reserved on the Voodoo2
  (src-rgb 8 4) (dst-rgb 12 4) (src-alpha 16 4) (dst-alpha 20 4) (alpha-ref 24 8))

(defvdfields fbzMode ("5.19" "5.20")
  (clip 0 1) (chroma 1 1) (stipple 2 1) (wbuffer 3 1) (depth 4 1) (depth-func 5 3) (dither 8 1)
  (rgb-write 9 1) (aux-write 10 1) (dither-2x2 11 1) (stipple-pattern 12 1) (alpha-mask 13 1)
  (draw-buffer 14 2) (depth-bias 16 1) (y-origin 17 1) (alpha-planes 18 1) (dither-subtract 19 1)
  (depth-source 20 1) (depth-float-z 21 1 :models (voodoo2)))

(defvdfields lfbMode ("5.20" "5.21")
  (write-format 0 4) (write-buffer 4 2) (read-buffer 6 2) (pipeline 8 1) (lanes 9 2) (word-swap 11 1)
  (byte-swizzle 12 1) (y-origin 13 1) (w-select 14 1) (read-word-swap 15 1) (read-byte-swizzle 16 1))

(defvdfields nopCMD ("5.22" "5.23")
  (clear-counters 0 1))

(defvdfields swapbufferCMD ("5.24" "5.25")
  (vsync 0 1) (interval 1 8))

;;; ---- textures ([SST1] 5.50 - 5.53, [V2SPEC] 5.86 - 5.89) ----------------------------------

(defvdfields textureMode ("5.50" "5.86")
  (tpersp-st 0 1) (tminfilter 1 1) (tmagfilter 2 1) (tclampw 3 1) (tloddither 4 1) (tnccselect 5 1)
  (tclamps 6 1) (tclampt 7 1) (tformat 8 4)
  (tc-zero-other 12 1) (tc-sub-clocal 13 1) (tc-mselect 14 3) (tc-reverse-blend 17 1) (tc-add-clocal 18 1)
  (tc-add-alocal 19 1) (tc-invert-output 20 1)
  (tca-zero-other 21 1) (tca-sub-clocal 22 1) (tca-mselect 23 3) (tca-reverse-blend 26 1)
  (tca-add-clocal 27 1) (tca-add-alocal 28 1) (tca-invert-output 29 1) (trilinear 30 1) (seq-8-downld 31 1))

(defvdfields tLOD ("5.51" "5.87")
  (lodmin 0 6) (lodmax 6 6) (lodbias 12 6) (lod-odd 18 1) (lod-tsplit 19 1) (lod-s-is-wider 20 1)
  (lod-aspect 21 2) (lod-zerofrac 23 1) (tmultibaseaddr 24 1) (tdata-swizzle 25 1) (tdata-swap 26 1)
  (tdirect-write 27 1))

(defvdfields tDetail ("5.52" "5.88")
  (detail-max 0 8) (detail-bias 8 6) (detail-scale 14 3))

;;; ---- the video side ([SST1] 5.42 - 5.46, [V2SPEC] 5.52 - 5.58) --------------------------

(defvdfields fbiInit1 ("5.43" "5.53")
  (lfb-reads 3 1) (tiles 4 4) (video-reset 8 1) (tiles-5 24 1 :models (voodoo2)))

(defvdfields fbiInit2 ("5.44" "5.54")
  (triple-buffer 4 1) (buffer-offset 11 9))

(defvdfields fbiInit3 ("5.45" "5.55")
  (remap 0 1) (disable-texture 6 1) (y-origin-swap 22 10))

(defvdfields fbiInit6 ("" "5.58")
  (tiles-0 30 1 :models (voodoo2)))

;;; ---- triangle setup ([V2SPEC] 5.69) ------------------------------------------------------

(defvdfields sSetupMode ("" "5.69")
  (setup-rgb 0 1 :models (voodoo2)) (setup-alpha 1 1 :models (voodoo2)) (setup-z 2 1 :models (voodoo2))
  (setup-wb 3 1 :models (voodoo2)) (setup-w0 4 1 :models (voodoo2)) (setup-st0 5 1 :models (voodoo2))
  (setup-w1 6 1 :models (voodoo2)) (setup-st1 7 1 :models (voodoo2)) (fan 16 1 :models (voodoo2))
  (cull 17 1 :models (voodoo2)) (cull-negative 18 1 :models (voodoo2)) (no-ping-pong 19 1 :models (voodoo2)))
