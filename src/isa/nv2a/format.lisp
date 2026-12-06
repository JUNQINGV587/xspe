;;;; format.lisp - the NV2A's texture, vertex attribute and surface formats, as core texel formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each format the Kelvin class reads or writes, in the core's terms
;;;; (src/core/texfmt.lisp): its little-endian words, their fields, and what a
;;;; texture fetch yields (CHANNELS, in the order R G B A). A host derives its
;;;; formats and conversions from these; nothing here names a host.
;;;;
;;;; Codes (canonical format codes, the NV2A's range):
;;;;   #x19000 + c        texture colour format c (SET_TEXTURE_FORMAT bits 8..15)
;;;;   #x19100 + 16t + n  vertex array of type t with n components (SET_VERTEX_DATA_ARRAY_FORMAT)
;;;;   #x19200 + c        colour surface format c (SET_SURFACE_FORMAT bits 0..3)
;;;;   #x19300 + z        zeta surface format z (bits 4..7): 1 Z16, 2 Z24S8
;;;;
;;;; Facts: [XEMU] nv2a_regs.h (the format numbers), pgraph/texture.c
;;;; (kelvin_color_format_info_map: bytes, linear or swizzled, depth) and
;;;; pgraph/vk/constants.h (each format's channels as xemu reads them). A
;;;; texture whose format is swizzled lies in Morton order (core :morton, x bit
;;;; first: [XEMU] pgraph/swizzle.c's masks). Not described: the palette format
;;;; SZ_I8_A8R8G8B8 (its CLUT), the YUV formats LC_IMAGE_*, the float depth
;;;; textures (their encodings are *unverified*); these codes stay 0, and the
;;;; texture unit refuses them by name (kelvin.lisp).

(in-package :isa.nv2a)

(defmacro define-nv2a-texture-formats (&rest rows)
  "(c name swizzled (channels...) word...) or (c name swizzled :codec codec :block block)"
  `(progn
     ,@(mapcar (lambda (r)
                 (destructuring-bind (code name swizzled &rest spec) r
                   (declare (ignore swizzled))
                   (if (eq (car spec) :codec)
                       `(deftexfmt ,name (:code ,(+ #x19000 code) :usage (:texture) :codec ,(second spec)
                                          :block ,(fourth spec) :channels (r g b a) :props (:endian :little)))
                       `(deftexfmt ,name (:code ,(+ #x19000 code) :usage (:texture) :channels ,(car spec)
                                          :props (:endian :little))
                          ,@(cdr spec)))))
               rows)
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (defparameter *nv2a-swizzled-formats* ',(loop for r in rows when (third r) collect (first r))))))

(define-nv2a-texture-formats
  (#x00 nv2a-tex-sz-y8 t (y y y 1) (8 (y 8 unorm)))
  (#x01 nv2a-tex-sz-ay8 t (y y y y) (8 (y 8 unorm)))
  (#x02 nv2a-tex-sz-a1r5g5b5 t (r g b a) (16 (a 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x03 nv2a-tex-sz-x1r5g5b5 t (r g b 1) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x04 nv2a-tex-sz-a4r4g4b4 t (r g b a) (16 (a 4 unorm) (r 4 unorm) (g 4 unorm) (b 4 unorm)))
  (#x05 nv2a-tex-sz-r5g6b5 t (r g b 1) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
  (#x06 nv2a-tex-sz-a8r8g8b8 t (r g b a) (32 (a 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x07 nv2a-tex-sz-x8r8g8b8 t (r g b 1) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  ;; DXT blocks lie as BC1/BC2/BC3 blocks, in 4x4 blocks in rows ([XEMU] texture.c: not swizzled)
  (#x0C nv2a-tex-dxt1 nil :codec "BC1_RGBA" :block (4 4 8))
  (#x0E nv2a-tex-dxt23 nil :codec "BC2" :block (4 4 16))
  (#x0F nv2a-tex-dxt45 nil :codec "BC3" :block (4 4 16))
  (#x10 nv2a-tex-lu-a1r5g5b5 nil (r g b a) (16 (a 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x11 nv2a-tex-lu-r5g6b5 nil (r g b 1) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
  (#x12 nv2a-tex-lu-a8r8g8b8 nil (r g b a) (32 (a 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x13 nv2a-tex-lu-y8 nil (y y y 1) (8 (y 8 unorm)))
  (#x17 nv2a-tex-lu-g8b8 nil (b g b g) (16 (g 8 unorm) (b 8 unorm)))
  (#x19 nv2a-tex-sz-a8 t (1 1 1 a) (8 (a 8 unorm)))
  (#x1A nv2a-tex-sz-a8y8 t (y y y a) (16 (a 8 unorm) (y 8 unorm)))
  (#x1B nv2a-tex-lu-ay8 nil (y y y y) (8 (y 8 unorm)))
  (#x1C nv2a-tex-lu-x1r5g5b5 nil (r g b 1) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x1D nv2a-tex-lu-a4r4g4b4 nil (r g b a) (16 (a 4 unorm) (r 4 unorm) (g 4 unorm) (b 4 unorm)))
  (#x1E nv2a-tex-lu-x8r8g8b8 nil (r g b 1) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x1F nv2a-tex-lu-a8 nil (1 1 1 a) (8 (a 8 unorm)))
  (#x20 nv2a-tex-lu-a8y8 nil (y y y a) (16 (a 8 unorm) (y 8 unorm)))
  (#x28 nv2a-tex-sz-g8b8 t (b g b g) (16 (g 8 unorm) (b 8 unorm)))
  (#x29 nv2a-tex-sz-r8b8 t (r b b r) (16 (r 8 unorm) (b 8 unorm)))
  (#x2C nv2a-tex-sz-depth-y16 t (d 0 0 0) (16 (d 16 unorm)))
  (#x30 nv2a-tex-lu-depth-y16 nil (d 0 0 0) (16 (d 16 unorm)))
  (#x32 nv2a-tex-sz-y16 t (1 h l 1) (16 (h 8 unorm) (l 8 unorm)))
  (#x35 nv2a-tex-lu-y16 nil (1 h l 1) (16 (h 8 unorm) (l 8 unorm)))
  (#x3A nv2a-tex-sz-a8b8g8r8 t (r g b a) (32 (a 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
  (#x3B nv2a-tex-sz-b8g8r8a8 t (r g b a) (32 (b 8 unorm) (g 8 unorm) (r 8 unorm) (a 8 unorm)))
  (#x3C nv2a-tex-sz-r8g8b8a8 t (r g b a) (32 (r 8 unorm) (g 8 unorm) (b 8 unorm) (a 8 unorm)))
  (#x3F nv2a-tex-lu-a8b8g8r8 nil (r g b a) (32 (a 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
  (#x40 nv2a-tex-lu-b8g8r8a8 nil (r g b a) (32 (b 8 unorm) (g 8 unorm) (r 8 unorm) (a 8 unorm)))
  (#x41 nv2a-tex-lu-r8g8b8a8 nil (r g b a) (32 (r 8 unorm) (g 8 unorm) (b 8 unorm) (a 8 unorm))))

(defmacro define-nv2a-texture-format-fns ()
  (let ((known (loop for x in *texfmts* when (<= #x19000 (tf-code x) #x190FF) collect (- (tf-code x) #x19000))))
    `(progn
       (defun nv2a-texture-format-code (c)
         "the format code of texture colour format C, 0 for one that is not described"
         (declare (type u8 c))
         (case c (,known (+ #x19000 c)) (otherwise 0)))
       (defun nv2a-texture-swizzled (c)
         "1 when texture colour format C lies in Morton order"
         (declare (type u8 c))
         (case c (,*nv2a-swizzled-formats* 1) (otherwise 0))))))
(define-nv2a-texture-format-fns)

;;; ---- vertex arrays ([XEMU] pgraph.c, SET_VERTEX_DATA_ARRAY_FORMAT) ---------------------------------

;; type: (code kind bits): 0 UB_D3D (bytes in the order B G R A), 1 S1 (snorm 16), 2 F, 4 UB_OGL,
;; 5 S32K (sscaled 16), 6 CMP (one packed word: x 11, y 11, z 10 bits, signed normalised)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *nv2a-vertex-types* '((1 snorm 16) (2 sfloat 32) (4 unorm 8) (5 sscaled 16))))

(defmacro define-nv2a-vertex-formats ()
  `(progn
     ,@(loop for (type kind bits) in *nv2a-vertex-types*
             nconc (loop for n from 1 to 4
                         collect `(deftexfmt ,(intern (format nil "NV2A-VTX-~D-~D" type n) :isa.nv2a)
                                      (:code ,(+ #x19100 (* 16 type) n) :usage (:vertex) :props (:endian :little)
                                       :channels ,(append (subseq '(x y z w) 0 n) (subseq '(0 0 0 1) n)))
                                    ,@(loop for c in (subseq '(x y z w) 0 n)
                                            collect `(,bits (,c ,bits ,kind))))))
     ;; UB_D3D: a D3DCOLOR, the bytes B G R A in memory: x is the third byte
     ,@(loop for n from 1 to 4
             collect `(deftexfmt ,(intern (format nil "NV2A-VTX-0-~D" n) :isa.nv2a)
                          (:code ,(+ #x19100 n) :usage (:vertex) :props (:endian :little)
                           :channels ,(append (subseq '(x y z w) 0 n) (subseq '(0 0 0 1) n)))
                        (32 (w 8 unorm) (x 8 unorm) (y 8 unorm) (z 8 unorm))))
     (deftexfmt nv2a-vtx-cmp (:code ,(+ #x19100 (* 16 6) 3) :usage (:vertex) :props (:endian :little)
                              :channels (x y z 1))
       (32 (z 10 snorm) (y 11 snorm) (x 11 snorm)))))
(define-nv2a-vertex-formats)

(defun nv2a-vertex-format-code (type size)
  "the format code of a vertex array of TYPE with SIZE components, 0 when there is none"
  (declare (type u8 type size))
  (cond ((= size 0) 0)
        ((= type 6) (if (= size 1) (+ #x19100 (* 16 6) 3) 0))
        ((and (<= size 4) (case type ((0 1 2 4 5) t) (otherwise nil))) (+ #x19100 (* 16 type) size))
        (t 0)))

(defun nv2a-vertex-format-bytes (type size)
  "the bytes of one element of a vertex array of TYPE with SIZE components"
  (declare (type u8 type size))
  (case type
    (0 4) (1 (* 2 size)) (2 (* 4 size)) (4 size) (5 (* 2 size)) (6 4)
    (otherwise 0)))

;;; ---- surfaces ([XEMU] pgraph.c, SET_SURFACE_FORMAT) ------------------------------------------------

(defmacro define-nv2a-surface-formats (&rest rows)
  `(progn
     ,@(mapcar (lambda (r)
                 (destructuring-bind (code name usage channels &rest words) r
                   `(deftexfmt ,name (:code ,code :usage ,usage :channels ,channels :props (:endian :little))
                      ,@words)))
               rows)))

(define-nv2a-surface-formats
  (#x19201 nv2a-surf-x1r5g5b5-z (:color) (r g b x) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x19202 nv2a-surf-x1r5g5b5-o (:color) (r g b x) (16 (x 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
  (#x19203 nv2a-surf-r5g6b5 (:color) (r g b 1) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
  (#x19204 nv2a-surf-x8r8g8b8-z (:color) (r g b x) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x19205 nv2a-surf-x8r8g8b8-o (:color) (r g b x) (32 (x 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x19208 nv2a-surf-a8r8g8b8 (:color) (r g b a) (32 (a 8 unorm) (r 8 unorm) (g 8 unorm) (b 8 unorm)))
  (#x19209 nv2a-surf-b8 (:color) (b 0 0 1) (8 (b 8 unorm)))
  (#x1920A nv2a-surf-g8b8 (:color) (b g 0 1) (16 (g 8 unorm) (b 8 unorm)))
  (#x19301 nv2a-surf-z16 (:depth) (d 0 0 1) (16 (d 16 unorm)))
  (#x19302 nv2a-surf-z24s8 (:depth) (d 0 0 1) (32 (d 24 unorm) (s 8 uint))))

(defmacro define-nv2a-surface-format-codes ()
  (flet ((codes (lo hi) (loop for x in *texfmts* when (<= lo (tf-code x) hi) collect (tf-code x))))
    `(progn
       (defun nv2a-color-format-code (c)
         "the format code of surface colour format C, 0 for none"
         (declare (type u8 c))
         (case (+ #x19200 c) (,(codes #x19200 #x192FF) (+ #x19200 c)) (otherwise 0)))
       (defun nv2a-zeta-format-code (z)
         "the format code of surface zeta format Z (1 Z16, 2 Z24S8), 0 for none"
         (declare (type u8 z))
         (case (+ #x19300 z) (,(codes #x19300 #x193FF) (+ #x19300 z)) (otherwise 0))))))
(define-nv2a-surface-format-codes)

(defmacro define-nv2a-format-bytes ()
  `(defun nv2a-format-bytes (code)
     "the bytes of one block (a texel, a vertex element, a pixel) of format CODE, 0 for an unknown code"
     (declare (type u32 code))
     (case code
       ,@(loop for x in *texfmts* when (<= #x19000 (tf-code x) #x193FF)
               collect `(,(tf-code x) ,(texfmt-block-bytes x)))
       (otherwise 0))))
(define-nv2a-format-bytes)
