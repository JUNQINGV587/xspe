;;;; format.lisp - the RSX's texture, vertex attribute and surface formats, as core texel formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each format the RSX reads or writes is described in the core's terms
;;;; (src/core/texfmt.lisp): its words as they lie in guest memory (big-
;;;; endian), its fields, and what a texture fetch yields. A host's side
;;;; derives its formats and conversions from these (src/isa/vk/format.lisp);
;;;; nothing here names a host.
;;;;
;;;; Uses: :texture; the depth texture formats also :shadow (sampled with a
;;;; depth compare); :vertex; :color and :depth (render surfaces).
;;;;
;;;; Codes (canonical format codes, guest range):
;;;;   #x10000 + f        texture format f (TEXTURE_FORMAT bits 8..15 without LN and UN)
;;;;   #x11000 + 16t + n  vertex array of type t with n components (SET_VERTEX_DATA_ARRAY_FORMAT)
;;;;   #x12000 + c        colour surface format c (SET_SURFACE_FORMAT bits 0..4)
;;;;   #x12100 + z + 4f   depth surface format z (bits 5..7), f: the depth buffer holds floats
;;;;
;;;; Texture channels. The RSX's texture unit reads four source channels A
;;;; R G B from a texel; the remap (CONTROL1) then picks among them. What
;;;; each format puts in its source channels (the "expansion": B8 is 1 B B
;;;; B, G8B8 is G B G B, ...) is the format's CHANNELS here, in the order R
;;;; G B A. Facts: .claude/skills/ps3-rsx/references/formats.md; RPCS3 was
;;;; read for the expansions (behaviour only). Unverified on hardware: the
;;;; float depth encodings, B8 and G8B8 as render targets.

(in-package :isa.rsx)

(defmacro define-rsx-texture-formats (&rest rows)
  "(code name (channels...) word...) or (code name :codec c :block b): texture format CODE"
  `(progn
     ,@(mapcar (lambda (r)
                 (destructuring-bind (code name &rest spec) r
                   (if (eq (car spec) :codec)
                       `(deftexfmt ,name (:code ,(+ #x10000 code) :usage (:texture) :codec ,(second spec)
                                          :block ,(fourth spec) :channels (r g b a)))
                       `(deftexfmt ,name (:code ,(+ #x10000 code) :channels ,(car spec)
                                          :usage ,(if (<= #x90 code #x93) '(:texture :shadow) '(:texture)))
                          ,@(cdr spec)))))
               rows)))

(define-rsx-texture-formats
  (#x81 rsx-tex-b8 (b b b 1) (8 (b 8 unorm)))
  (#x82 rsx-tex-a1r5g5b5 (r g b a) (16 (a 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x83 rsx-tex-a4r4g4b4 (r g b a) (16 (a 4 unorm) (r 4 unorm) (g 4 unorm) (b 4 unorm)))
  (#x84 rsx-tex-r5g6b5 (r g b 1) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
  (#x85 rsx-tex-a8r8g8b8 (r g b a) (32 (a 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  ;; DXT blocks are little-endian inside: their bytes are BC1/BC2/BC3 blocks as they are
  (#x86 rsx-tex-dxt1 :codec "BC1_RGBA" :block (4 4 8))
  (#x87 rsx-tex-dxt23 :codec "BC2" :block (4 4 16))
  (#x88 rsx-tex-dxt45 :codec "BC3" :block (4 4 16))
  (#x8B rsx-tex-g8b8 (b g b g) (16 (g 8 unorm) (b 8 unorm)))
  (#x8F rsx-tex-r6g5b5 (r g b 1) (16 (r 6 unorm) (g 5 unorm) (b 5 unorm)))
  (#x90 rsx-tex-depth24-d8 (d d d d) (32 (d 24 unorm) (s 8 uint)))
  (#x91 rsx-tex-depth24-d8-float (d d d d) (32 (d 24 ufloat) (s 8 uint)))   ; encoding unverified
  (#x92 rsx-tex-depth16 (d d d d) (16 (d 16 unorm)))
  (#x93 rsx-tex-depth16-float (d d d d) (16 (d 16 sfloat)))                  ; encoding unverified
  (#x94 rsx-tex-x16 (1 x 1 x) (16 (x 16 unorm)))
  (#x95 rsx-tex-y16-x16 (x y x y) (32 (y 16 unorm) (x 16 unorm)))
  (#x97 rsx-tex-r5g5b5a1 (r g b a) (16 (r 5 unorm) (g 5 unorm) (b 5 unorm) (a 1 unorm)))
  (#x98 rsx-tex-hilo8 (h l h l) (16 (h 8 unorm) (l 8 unorm)))
  (#x99 rsx-tex-hilo-s8 (h l h l) (16 (h 8 snorm) (l 8 snorm)))
  (#x9A rsx-tex-w16-z16-y16-x16-float (r g b a)
   (16 (r 16 sfloat)) (16 (g 16 sfloat)) (16 (b 16 sfloat)) (16 (a 16 sfloat)))
  (#x9B rsx-tex-w32-z32-y32-x32-float (r g b a)
   (32 (r 32 sfloat)) (32 (g 32 sfloat)) (32 (b 32 sfloat)) (32 (a 32 sfloat)))
  (#x9C rsx-tex-x32-float (x x x x) (32 (x 32 sfloat)))
  (#x9D rsx-tex-d1r5g5b5 (r g b 1) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x9E rsx-tex-d8r8g8b8 (r g b 1) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x9F rsx-tex-y16-x16-float (x y x y) (32 (y 16 sfloat) (x 16 sfloat))))

(defun rsx-texture-format-code (format)
  "the format code of TEXTURE_FORMAT bits 8..15 (LN and UN masked off), 0 for an unknown format"
  (declare (type u8 format))
  (let ((f (logand format #x9F)))
    (if (rsx-texture-format-known-p f) (+ #x10000 f) 0)))

(defmacro define-rsx-texture-format-known-p ()
  `(defun rsx-texture-format-known-p (f)
     (declare (type u8 f))
     (case f (,(loop for x in *texfmts* when (<= #x10000 (tf-code x) #x100FF) collect (- (tf-code x) #x10000)) t)
       (otherwise nil))))
(define-rsx-texture-format-known-p)

;;; ---- vertex arrays ---------------------------------------------------------------------------------

;; type: (code kind bits) per component; CMP (6) is one packed word of three
;; signed normalised fields, x in the low bits (unverified)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rsx-vertex-types*
    '((1 snorm 16) (2 sfloat 32) (3 sfloat 16) (4 unorm 8) (5 sscaled 16) (7 uscaled 8))))

(defmacro define-rsx-vertex-formats ()
  `(progn
     ,@(loop for (type kind bits) in *rsx-vertex-types*
             nconc (loop for n from 1 to 4
                         collect `(deftexfmt ,(intern (format nil "RSX-VTX-~D-~D" type n) :isa.rsx)
                                      (:code ,(+ #x11000 (* 16 type) n) :usage (:vertex)
                                       :channels ,(append (subseq '(x y z w) 0 n) (subseq '(0 0 0 1) n)))
                                    ,@(loop for c in (subseq '(x y z w) 0 n)
                                            collect `(,bits (,c ,bits ,kind))))))
     (deftexfmt rsx-vtx-cmp (:code ,(+ #x11000 (* 16 6) 1) :usage (:vertex) :channels (x y z 1))
       (32 (z 10 snorm) (y 11 snorm) (x 11 snorm)))))
(define-rsx-vertex-formats)

(defun rsx-vertex-format-code (type size)
  "the format code of a vertex array of TYPE with SIZE components, 0 when there is none"
  (declare (type u8 type size))
  (cond ((= size 0) 0)
        ((= type 6) (+ #x11000 (* 16 6) 1))
        ((and (<= size 4) (case type ((1 2 3 4 5 7) t) (otherwise nil))) (+ #x11000 (* 16 type) size))
        (t 0)))

;;; ---- surfaces --------------------------------------------------------------------------------------

;; X fields are written as the shader's alpha (TODO: as 0 or 1, the Z/O variants, on write-back)
(defmacro define-rsx-surface-formats (&rest rows)
  `(progn
     ,@(mapcar (lambda (r)
                 (destructuring-bind (code name usage channels &rest words) r
                   `(deftexfmt ,name (:code ,code :usage ,usage :channels ,channels) ,@words)))
               rows)))

(define-rsx-surface-formats
  (#x12001 rsx-surf-x1r5g5b5-z (:color) (r g b x) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x12002 rsx-surf-x1r5g5b5-o (:color) (r g b x) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x12003 rsx-surf-r5g6b5 (:color) (r g b 1) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
  (#x12004 rsx-surf-x8r8g8b8-z (:color) (r g b x) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x12005 rsx-surf-x8r8g8b8-o (:color) (r g b x) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x12008 rsx-surf-a8r8g8b8 (:color) (r g b a) (32 (a 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x12009 rsx-surf-b8 (:color) (b 0 0 1) (8 (b 8 unorm)))                      ; unverified
  (#x1200A rsx-surf-g8b8 (:color) (b g 0 1) (16 (g 8 unorm) (b 8 unorm)))       ; unverified
  (#x1200B rsx-surf-f-w16z16y16x16 (:color) (r g b a)
   (16 (r 16 sfloat)) (16 (g 16 sfloat)) (16 (b 16 sfloat)) (16 (a 16 sfloat)))
  (#x1200C rsx-surf-f-w32z32y32x32 (:color) (r g b a)
   (32 (r 32 sfloat)) (32 (g 32 sfloat)) (32 (b 32 sfloat)) (32 (a 32 sfloat)))
  (#x1200D rsx-surf-f-x32 (:color) (x 0 0 1) (32 (x 32 sfloat)))
  (#x1200E rsx-surf-x8b8g8r8-z (:color) (r g b x) (32 (x 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
  (#x1200F rsx-surf-x8b8g8r8-o (:color) (r g b x) (32 (x 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
  (#x12010 rsx-surf-a8b8g8r8 (:color) (r g b a) (32 (a 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
  (#x12101 rsx-surf-z16 (:depth) (d 0 0 1) (16 (d 16 unorm)))
  (#x12102 rsx-surf-z24s8 (:depth) (d 0 0 1) (32 (d 24 unorm) (s 8 uint)))
  (#x12105 rsx-surf-z16-float (:depth) (d 0 0 1) (16 (d 16 sfloat)))           ; unverified
  (#x12106 rsx-surf-z24s8-float (:depth) (d 0 0 1) (32 (d 24 ufloat) (s 8 uint)))) ; unverified

(defmacro define-rsx-surface-format-codes ()
  (flet ((codes (lo hi)
           (loop for x in *texfmts* when (<= lo (tf-code x) hi) collect (tf-code x))))
    `(progn
       (defun rsx-color-format-code (format)
         "the format code of a CELL_GCM_SURFACE_ colour format, 0 for none"
         (declare (type u8 format))
         (case (+ #x12000 format) (,(codes #x12001 #x1201F) (+ #x12000 format)) (otherwise 0)))
       (defun rsx-depth-format-code (depth float)
         "the format code of depth format DEPTH (1 Z16, 2 Z24S8), FLOAT 1 for a float depth buffer"
         (declare (type u8 depth) (type u1 float))
         (let ((c (+ #x12100 depth (* 4 float))))
           (case c (,(codes #x12101 #x12107) c) (otherwise 0)))))))
(define-rsx-surface-format-codes)

(defmacro define-rsx-format-bytes ()
  `(defun rsx-format-bytes (code)
     "the bytes of one block (a texel, a vertex element, a pixel) of format CODE, 0 for an unknown code"
     (declare (type u32 code))
     (case code
       ,@(loop for x in *texfmts* when (>= (tf-code x) #x10000)
               collect `(,(tf-code x) ,(texfmt-block-bytes x)))
       (otherwise 0))))
(define-rsx-format-bytes)
