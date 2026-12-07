;;;; stateget.lisp - the getters of the NVN state objects, which read the fields that state.lisp packs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; After ScarletNX's src/nx/gpu/nvn/nvn_object.c and nvn.hook ([SCARLETNX]).
;;;;
;;;; Each getter gives back what the setter of state.lisp stored, in the
;;;; same bits: a game that reads a state back gets its own value, not the 0
;;;; of a lookup with no hook. A stencil getter of the back face reads the
;;;; back fields, of any other face the front ones, as ScarletNX does. An
;;;; output through a pointer is an enum (4 bytes), an NVNboolean (1 byte)
;;;; or a ptrdiff_t (8 bytes).

(in-package :sys.nx.nvn)

;;; ---- NVNblendState --------------------------------------------------------------------------------------------

(defun nvn-blend-state-get-blend-target (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 3 0) (nr64 s)))

(defun nvn-blend-state-get-blend-func (s src dst src-a dst-a)
  (declare (type (unsigned-byte 64) s src dst src-a dst-a))
  (let ((w (nr64 s)))
    (declare (type (unsigned-byte 64) w))
    (nw32 src (ldb (byte 7 3) w))
    (nw32 dst (ldb (byte 7 10) w))
    (nw32 src-a (ldb (byte 7 17) w))
    (nw32 dst-a (ldb (byte 7 24) w)))
  nil)

(defun nvn-blend-state-get-blend-equation (s rgb alpha)
  (declare (type (unsigned-byte 64) s rgb alpha))
  (let ((w (nr64 s)))
    (declare (type (unsigned-byte 64) w))
    (nw32 rgb (ldb (byte 3 31) w))
    (nw32 alpha (ldb (byte 3 34) w)))
  nil)

;;; ---- NVNcolorState and NVNchannelMaskState --------------------------------------------------------------------

(defun nvn-color-state-get-blend-enable (s i)
  "target I's blend enable: 0 for I outside 0..7"
  (declare (type (unsigned-byte 64) s) (type (signed-byte 32) i))
  (if (and (>= i 0) (< i 8)) (ldb (byte 1 i) (nr32 s)) 0))

(defun nvn-color-state-get-logic-op (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 4 8) (nr32 s)))

(defun nvn-color-state-get-alpha-test (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 4 12) (nr32 s)))

(defun nvn-channel-mask-state-get-channel-mask (s i r g b a)
  "target I's four channel enables, each an NVNboolean: all 0 for I outside 0..7"
  (declare (type (unsigned-byte 64) s r g b a) (type (signed-byte 32) i))
  (let ((m (if (and (>= i 0) (< i 8)) (ldb (byte 4 (* 4 i)) (nr32 s)) 0)))
    (declare (type (unsigned-byte 32) m))
    (nw8 r (ldb (byte 1 0) m))
    (nw8 g (ldb (byte 1 1) m))
    (nw8 b (ldb (byte 1 2) m))
    (nw8 a (ldb (byte 1 3) m)))
  nil)

;;; ---- NVNdepthStencilState -------------------------------------------------------------------------------------

(defun nvn-depth-stencil-state-get-depth-test-enable (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 1 0) (nr64 s)))

(defun nvn-depth-stencil-state-get-depth-write-enable (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 1 1) (nr64 s)))

(defun nvn-depth-stencil-state-get-depth-func (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 4 2) (nr64 s)))

(defun nvn-depth-stencil-state-get-stencil-test-enable (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 1 6) (nr64 s)))

(defun nvn-depth-stencil-state-get-stencil-func (s face)
  (declare (type (unsigned-byte 64) s) (type (signed-byte 32) face))
  (if (= face +nvn-face-back+) (ldb (byte 4 11) (nr64 s)) (ldb (byte 4 7) (nr64 s))))

(defun nvn-depth-stencil-state-get-stencil-op (s face fail zfail zpass)
  (declare (type (unsigned-byte 64) s fail zfail zpass) (type (signed-byte 32) face))
  (let ((w (nr64 s)))
    (declare (type (unsigned-byte 64) w))
    (if (= face +nvn-face-back+)
        (progn (nw32 fail (ldb (byte 4 27) w)) (nw32 zfail (ldb (byte 4 31) w)) (nw32 zpass (ldb (byte 4 35) w)))
        (progn (nw32 fail (ldb (byte 4 15) w)) (nw32 zfail (ldb (byte 4 19) w)) (nw32 zpass (ldb (byte 4 23) w)))))
  nil)

;;; ---- NVNpolygonState and NVNmultisampleState ------------------------------------------------------------------

(defun nvn-polygon-state-get-cull-face (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 2 0) (nr32 s)))

(defun nvn-polygon-state-get-front-face (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 1 2) (nr32 s)))

(defun nvn-polygon-state-get-polygon-mode (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 2 3) (nr32 s)))

(defun nvn-polygon-state-get-polygon-offset-enables (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 3 5) (nr32 s)))

(defun nvn-multisample-state-get-multisample-enable (s)
  (declare (type (unsigned-byte 64) s))
  (if (= (nr8 s) 0) 0 1))

(defun nvn-multisample-state-get-samples (s)
  (declare (type (unsigned-byte 64) s))
  (nr8 (+ s 1)))

(defun nvn-multisample-state-get-alpha-to-coverage-enable (s)
  (declare (type (unsigned-byte 64) s))
  (if (= (nr8 (+ s 2)) 0) 0 1))

;;; ---- NVNvertexAttribState and NVNvertexStreamState ------------------------------------------------------------

(defun nvn-vertex-attrib-state-get-format (s format offset)
  "the format (an NVNformat, 4 bytes) and the offset (a ptrdiff_t, 8 bytes)"
  (declare (type (unsigned-byte 64) s format offset))
  (let ((w (nr32 s)))
    (declare (type (unsigned-byte 32) w))
    (nw32 format (ldb (byte 8 0) w))
    (nw64 offset (ldb (byte 19 8) w)))
  nil)

(defun nvn-vertex-attrib-state-get-stream-index (s)
  (declare (type (unsigned-byte 64) s))
  (ldb (byte 5 27) (nr32 s)))

(defun nvn-vertex-stream-state-get-stride (s)
  (declare (type (unsigned-byte 64) s))
  (nr32 s))

(defun nvn-vertex-stream-state-get-divisor (s)
  (declare (type (unsigned-byte 64) s))
  (nr32 (+ s 4)))

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defhook nvn-blend-state-get-blend-target (s) (nvn-blend-state-get-blend-target s))
(defhook nvn-blend-state-get-blend-func (s src dst src-a dst-a) (nvn-blend-state-get-blend-func s src dst src-a dst-a))
(defhook nvn-blend-state-get-blend-equation (s rgb alpha) (nvn-blend-state-get-blend-equation s rgb alpha))
(defhook nvn-color-state-get-blend-enable (s i) (nvn-color-state-get-blend-enable s i))
(defhook nvn-color-state-get-logic-op (s) (nvn-color-state-get-logic-op s))
(defhook nvn-color-state-get-alpha-test (s) (nvn-color-state-get-alpha-test s))
(defhook nvn-channel-mask-state-get-channel-mask (s i r g b a) (nvn-channel-mask-state-get-channel-mask s i r g b a))
(defhook nvn-depth-stencil-state-get-depth-test-enable (s) (nvn-depth-stencil-state-get-depth-test-enable s))
(defhook nvn-depth-stencil-state-get-depth-write-enable (s) (nvn-depth-stencil-state-get-depth-write-enable s))
(defhook nvn-depth-stencil-state-get-depth-func (s) (nvn-depth-stencil-state-get-depth-func s))
(defhook nvn-depth-stencil-state-get-stencil-test-enable (s) (nvn-depth-stencil-state-get-stencil-test-enable s))
(defhook nvn-depth-stencil-state-get-stencil-func (s face) (nvn-depth-stencil-state-get-stencil-func s face))
(defhook nvn-depth-stencil-state-get-stencil-op (s face fail zfail zpass)
  (nvn-depth-stencil-state-get-stencil-op s face fail zfail zpass))
(defhook nvn-polygon-state-get-cull-face (s) (nvn-polygon-state-get-cull-face s))
(defhook nvn-polygon-state-get-front-face (s) (nvn-polygon-state-get-front-face s))
(defhook nvn-polygon-state-get-polygon-mode (s) (nvn-polygon-state-get-polygon-mode s))
(defhook nvn-polygon-state-get-polygon-offset-enables (s) (nvn-polygon-state-get-polygon-offset-enables s))
(defhook nvn-multisample-state-get-multisample-enable (s) (nvn-multisample-state-get-multisample-enable s))
(defhook nvn-multisample-state-get-samples (s) (nvn-multisample-state-get-samples s))
(defhook nvn-multisample-state-get-alpha-to-coverage-enable (s) (nvn-multisample-state-get-alpha-to-coverage-enable s))
(defhook nvn-vertex-attrib-state-get-format (s format offset) (nvn-vertex-attrib-state-get-format s format offset))
(defhook nvn-vertex-attrib-state-get-stream-index (s) (nvn-vertex-attrib-state-get-stream-index s))
(defhook nvn-vertex-stream-state-get-stride (s) (nvn-vertex-stream-state-get-stride s))
(defhook nvn-vertex-stream-state-get-divisor (s) (nvn-vertex-stream-state-get-divisor s))
