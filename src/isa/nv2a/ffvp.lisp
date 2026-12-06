;;;; ffvp.lisp - the NV2A's fixed vertex path (TRANSFORM_EXECUTION_MODE 0): the part that is described.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Without a vertex program the transform engine runs a fixed path set by
;;;; the Kelvin state ([XEMU] pgraph/glsl/vsh-ff.c and vsh.c, read for facts
;;;; only). Its matrices and vectors are transform constants (kelvin.lisp:
;;;; CMAT0 rows 0-3, VPOFF row 59). Described here, on the shading machine's
;;;; inputs (attribute i in input i) and outputs (the vertex program's
;;;; numbering: 0 oPos, 3 oD0, 4 oD1, 5 oFog, 9-12 oT0-oT3):
;;;;
;;;;  - the position: P = v0 times the composite matrix, component j the dot
;;;;    product of v0 with constant row j; w clamped away from zero and
;;;;    infinity (positive or +0: to [bits #x1F800000, #x5F800000], else to
;;;;    [#xDF800000, #x9F800000]); x and y divided by w, plus VPOFF's x and y;
;;;;    z and w as they are (the window coordinates the rasterizer takes);
;;;;  - without lighting: oD0 = the diffuse colour (attribute 3), oD1 = the
;;;;    specular colour (attribute 4);
;;;;  - with the texture generation off and no texture matrix: oTn = attribute 9 + n.
;;;;
;;;; Refused by name (said once, counted each vertex): skinning (SKIN_MODE not 0),
;;;; lighting (LIGHTING_ENABLE), texture coordinate generation (a TEXGEN_* not
;;;; 0, DISABLE) and texture matrices (TEXTURE_MATRIX_ENABLE), fog (FOG_ENABLE:
;;;; its coordinate generation), point parameters (POINT_PARAMS_ENABLE). The
;;;; rounding of the screen coordinates ([XEMU] roundScreenCoords) is not
;;;; described *(unverified on hardware)*.

(in-package :isa.nv2a)

(deflane ffvp-clamp-w (w)
  "W away from zero and infinity: positive or +0 to [#x1F800000, #x5F800000], else to [#xDF800000, #x9F800000]"
  (if (= (flt :f32 0 w) 1)
      (fclamp w #x1F800000 #x5F800000)
      (if (= w 0) (fclamp w #x1F800000 #x5F800000) (fclamp w #xDF800000 #x9F800000))))

(defmacro ffvp-row (c r)
  "transform constant row R of the constants C as a vec4"
  `(vec4-bits (aref ,c (* 4 ,r)) (aref ,c (+ (* 4 ,r) 1)) (aref ,c (+ (* 4 ,r) 2)) (aref ,c (+ (* 4 ,r) 3))))

(defun ffvp-refusals (nv2a)
  "the fixed path's state this file does not describe: counted and named once -> 1 when any"
  (declare (type nv2a nv2a))
  (let ((any 0) (texgen 0) (texmat 0))
    (dotimes (u 4)
      (setq texgen (logior texgen (kreg NV097_SET_TEXGEN_S u) (kreg NV097_SET_TEXGEN_T u)
                           (kreg NV097_SET_TEXGEN_R u) (kreg NV097_SET_TEXGEN_Q u))
            texmat (logior texmat (kreg NV097_SET_TEXTURE_MATRIX_ENABLE u))))
    (when (/= (kreg NV097_SET_SKIN_MODE) 0)
      (setq any 1) (kel-refuse nv2a #x328 "the fixed vertex path with skinning (SET_SKIN_MODE)"))
    (when (/= (kreg NV097_SET_LIGHTING_ENABLE) 0)
      (setq any 1) (kel-refuse nv2a #x314 "the fixed vertex path with lighting (SET_LIGHTING_ENABLE)"))
    (when (/= texgen 0)
      (setq any 1) (kel-refuse nv2a #x3C0 "the fixed vertex path with texture coordinate generation (SET_TEXGEN_*)"))
    (when (/= texmat 0)
      (setq any 1) (kel-refuse nv2a #x420 "the fixed vertex path with texture matrices (SET_TEXTURE_MATRIX_ENABLE)"))
    (when (/= (kreg NV097_SET_FOG_ENABLE) 0)
      (setq any 1) (kel-refuse nv2a #x2A4 "the fixed vertex path with fog (its coordinate generation)"))
    (when (/= (kreg NV097_SET_POINT_PARAMS_ENABLE) 0)
      (setq any 1) (kel-refuse nv2a #x318 "the fixed vertex path with point parameters (SET_POINT_PARAMS_ENABLE)"))
    any))

(defun nv2a-ff-vertex (nv2a sh)
  "one vertex through the fixed path: SH's inputs (the attributes) to its outputs -> 1, or 0 when a part of
   the state is refused (the outputs are then those of the described parts)"
  (declare (type nv2a nv2a) (type shade sh))
  (let* ((c (nv2a-constants nv2a))
         (v (shade-in sh 0))
         (x (vec4-dot 4 v (ffvp-row c 0))) (y (vec4-dot 4 v (ffvp-row c 1)))
         (z (vec4-dot 4 v (ffvp-row c 2))) (w (ffvp-clamp-w (vec4-dot 4 v (ffvp-row c 3)))))
    (declare (type u32 x y z w))
    (shade-set-out sh 0 (vec4-bits (fadd :f32 :rne (fdiv :f32 :rne x w) (aref c (* 4 59)))
                                   (fadd :f32 :rne (fdiv :f32 :rne y w) (aref c (+ (* 4 59) 1)))
                                   z w))
    (shade-set-out sh 3 (shade-in sh 3))
    (shade-set-out sh 4 (shade-in sh 4))
    (dotimes (n 4) (shade-set-out sh (+ 9 n) (shade-in sh (+ 9 n))))
    (- 1 (ffvp-refusals nv2a))))
