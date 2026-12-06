;;;; pdraw.lisp - a programmable GPU's draw: the abstract state's vertex input, indices and dynamic state, with modules the machine gives.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine whose programs are translated at run time (the Switch's SM53
;;;; code: src/sys/nx/gpuvk.lisp) gives a draw's modules and binds its data
;;;; block (set 1 binding 2, HOST-VKP-BIND-GCN); the rest of the draw is the
;;;; abstract state's (src/core/gfx.lisp), and it names no GPU:
;;;;
;;;;   (present-draw p gfx vs fs) -> 1 when drawn, else 0, the draw skipped
;;;;                              (PRESENT-SKIP) and its reason in
;;;;                              *PRESENT-DRAW-WHY*
;;;;
;;;;   vertices   each enabled VERTEX-ATTRIBUTE i at location i (a program's
;;;;              attribute slot of index i: src/core/shade.lisp), its
;;;;              format the build's Vulkan format of its texfmt code (use
;;;;              :vertex); a format with no Vulkan format, or one whose
;;;;              bytes need a transform, is refused (reason 3). The
;;;;              VERTEX-BUFFERs of the bindings in use are staged
;;;;              (PRESENT-STAGE-VERTICES, input.lisp: their first 64 KiB); an
;;;;              enabled attribute whose binding has no buffer is refused
;;;;              (reason 3)
;;;;   indices    an indexed draw's COUNT indices from FIRST, staged; 8-bit
;;;;              indices are refused (reason 2: VK_EXT_index_type_uint8 is
;;;;              not in Vulkan's required set)
;;;;   targets    the pass of the state (PRESENT-PASS), the host's formats of
;;;;              its colour and depth targets
;;;;   state      the pipeline from the abstract state with the modules as
;;;;              the vertex and fragment programs (a program's PREFIX, a
;;;;              part the module already holds, is 0 in the pipeline's
;;;;              state); viewport 0 and scissor 0, depth, cull, the stencil
;;;;              references and the blend constants as dynamic state; one
;;;;              sample (a multisampled target is drawn at one sample)
;;;;
;;;; Reasons (PRESENT-SKIP's): 1 no target or an empty viewport or scissor,
;;;; 2 indices, 3 vertex input, 4 pipeline.

(in-package :present)

(declaim (type u32 *present-draw-why*))
(defparameter *present-draw-why* 0)     ; the last skipped draw's reason (PRESENT-SKIP's numbering)

(defun present-draw-skip (p why)
  (declare (type present p) (type u8 why))
  (setq *present-draw-why* why)
  (present-skip p why)
  0)

(defun present-draw-indices (p gfx)
  "an indexed draw's indices staged -> their offset in the upload space, #xFFFFFFFF when refused"
  (declare (type present p) (type gfx gfx))
  (let* ((type (gfx-ref gfx index type))
         (size (if (= type (gfx-code index-type uint16)) 2 4))
         (bytes (* size (gfx-ref gfx draw count)))
         (from (* size (gfx-ref gfx draw first))))
    (declare (type u32 type size) (type u64 bytes from))
    (if (or (= type (gfx-code index-type uint8)) (= (gfx-ref gfx index address) 0) (= bytes 0)
            (> (+ from bytes) (gfx-ref gfx index size)) (> bytes +present-input-most+))
        #xFFFFFFFF
        (present-stage p (+ (gfx-ref gfx index address) from) bytes))))

(defun present-draw-state (p pg gfx vs fs)
  "the pipeline's state PG from GFX with the modules VS and FS -> 0, or the reason the draw is refused"
  (declare (type present p) (type gfx pg gfx) (type u64 vs fs))
  (present-copy-gfx pg gfx)
  (dotimes (s 6) (setf (gfx-ref pg program s identity) 0 (gfx-ref pg program s prefix) 0))
  (setf (gfx-ref pg program (gfx-code shade-stage vertex) identity) vs
        (gfx-ref pg program (gfx-code shade-stage fragment) identity) fs)
  (dotimes (i 16)
    (when (= (gfx-ref gfx vertex-attribute i enable) 1)
      (let ((code (gfx-ref gfx vertex-attribute i format)))
        (declare (type u32 code))
        (when (or (= (vk-format-of code :vertex) 0) (/= (vk-format-transform code :vertex) 0))
          (return-from present-draw-state 3))
        (setf (gfx-ref pg vertex-attribute i format) (vk-format-of code :vertex)))))
  (dotimes (i 4)
    (setf (gfx-ref pg color-target i format)
          (if (= (aref (pr-pass-color p) i) 0) 0 (present-surface-vk-format (gfx-ref gfx color-target i format)))))
  (setf (gfx-ref pg viewport count) 1 (gfx-ref pg scissor count) 1 (gfx-ref pg multisample samples) 1
        (gfx-ref pg depth-target format) (present-surface-vk-format (gfx-ref gfx depth-target format))
        (gfx-ref pg depth-target stencil-format) (present-surface-vk-format (gfx-ref gfx depth-target stencil-format)))
  (when (= (pr-pass-depth p) 0)
    (setf (gfx-ref pg depth-target format) 0 (gfx-ref pg depth test) 0 (gfx-ref pg depth write) 0
          (gfx-ref pg depth-target stencil-format) 0))
  (when (= (gfx-ref pg depth-target stencil-format) 0) (setf (gfx-ref pg stencil test) 0))
  0)

(defun present-draw (p gfx vs fs)
  "the draw of GFX with the vertex module VS and the fragment module FS (the machine bound the data block) -> 1, or
   0 when it was skipped"
  (declare (type present p) (type gfx gfx) (type u64 vs fs))
  (present-frame p)
  (let ((a *present-arena*) (pg *present-gfx*) (indexed (= (gfx-ref gfx draw kind) (gfx-code draw-kind indexed)))
        (at #xFFFFFFFF))
    (declare (type u32 at))
    (let ((vw (gfx-ref gfx viewport 0 width)) (vh (gfx-ref gfx viewport 0 height)))
      (unless (and (> (abs vw) 0.5) (> (abs vh) 0.5) (< (abs vw) 32768.0) (< (abs vh) 32768.0)
                   (> (gfx-ref gfx scissor 0 width) 0) (> (gfx-ref gfx scissor 0 height) 0))
        (return-from present-draw (present-draw-skip p 1))))
    (when indexed
      (setq at (present-draw-indices p gfx))
      (when (= at #xFFFFFFFF) (return-from present-draw (present-draw-skip p 2))))
    (present-stage-vertices p gfx)
    ;; every enabled attribute's binding has its buffer (Vulkan reads it)
    (dotimes (i 16)
      (when (and (= (gfx-ref gfx vertex-attribute i enable) 1)
                 (or (>= (gfx-ref gfx vertex-attribute i binding) (gfx-ref gfx vertex-binding count))
                     (= (gfx-ref gfx vertex-buffer (gfx-ref gfx vertex-attribute i binding) buffer) 0)))
        (return-from present-draw (present-draw-skip p 3))))
    (when (= (present-pass p gfx) 0) (return-from present-draw (present-draw-skip p 1)))
    (let ((why (present-draw-state p pg gfx vs fs)))
      (declare (type u32 why))
      (unless (= why 0) (return-from present-draw (present-draw-skip p why))))
    (let ((pipeline (present-pipeline p pg)))
      (when (= pipeline 0) (return-from present-draw (present-draw-skip p 4)))
      (unless (= pipeline (pr-pipeline p))
        (vk-emit-bind-pipeline a (pr-cb p) pipeline)
        (setf (pr-pipeline p) pipeline)))
    (let ((cb (pr-cb p)))
      (vk-emit-viewport a cb 0 (gfx-ref gfx viewport 0 x) (gfx-ref gfx viewport 0 y) (gfx-ref gfx viewport 0 width)
                        (gfx-ref gfx viewport 0 height) (gfx-ref gfx viewport 0 min-depth)
                        (gfx-ref gfx viewport 0 max-depth))
      (let ((x (min (max (gfx-ref gfx scissor 0 x) 0) (pr-pass-width p)))
            (y (min (max (gfx-ref gfx scissor 0 y) 0) (pr-pass-height p))))
        (declare (type u32 x y))
        (vk-emit-scissor a cb 0 x y (min (gfx-ref gfx scissor 0 width) (- (pr-pass-width p) x))
                         (min (gfx-ref gfx scissor 0 height) (- (pr-pass-height p) y))))
      (vk-emit-depth a cb (gfx-ref pg depth test) (gfx-ref pg depth write) (gfx-ref gfx depth compare))
      (vk-emit-raster a cb (gfx-ref gfx raster cull-mode) (gfx-ref gfx raster front-face))
      (vk-emit-stencil-reference a cb 1 (gfx-ref gfx stencil-face 0 reference))
      (vk-emit-stencil-reference a cb 2 (gfx-ref gfx stencil-face 1 reference))
      (vk-emit-blend-constants a cb (gfx-ref gfx blend-constant r) (gfx-ref gfx blend-constant g)
                               (gfx-ref gfx blend-constant b) (gfx-ref gfx blend-constant a))
      (dotimes (b (gfx-ref gfx vertex-binding count))
        (unless (= (gfx-ref gfx vertex-buffer b buffer) 0)
          (vk-emit-vertex-buffer a cb b (gfx-ref gfx vertex-buffer b buffer) (gfx-ref gfx vertex-buffer b offset))))
      (if indexed
          (progn
            (vk-emit-index-buffer a cb (present-upload-buffer-of p at) (present-upload-local p at)
                                  (gfx-ref gfx index type))
            (vk-emit-draw-indexed a cb (gfx-ref gfx draw count) (max 1 (gfx-ref gfx draw instances)) 0
                                  (gfx-ref gfx draw vertex-offset) (gfx-ref gfx draw first-instance)))
          (vk-emit-draw a cb (gfx-ref gfx draw count) (max 1 (gfx-ref gfx draw instances)) (gfx-ref gfx draw first)
                        (gfx-ref gfx draw first-instance))))
    (vka-reset a)
    (setf (pr-draws p) (+ (pr-draws p) 1))
    1))
