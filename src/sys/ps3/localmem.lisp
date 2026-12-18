;;;; localmem.lisp - the RSX's local memory, for a GPU host that draws the PS3's surfaces where the guest has them (the Adreno's, src/present/a8raster.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; a8raster.lisp maps the guest memory a machine's surfaces live in for the GPU and draws them there
;;;; (PRESENT-GUEST-BASE, -SIZE, -ARGB). On the PS3 that is the RSX's local memory, whose place LV2 gives
;;;; (gcmsys.lisp), so this file loads after LV2; its 32-bit surfaces, A8R8G8B8 and X8R8G8B8, are bytes A (or X)
;;;; R G B there.

(in-package :sys.ps3.present)

(defun present::present-guest-base () sys.ps3.lv2::rsx-local-base)
(defun present::present-guest-size () sys.ps3.lv2::rsx-local-size)

(defun present::present-guest-argb (code)
  (declare (type u32 code))
  (if (or (= code (texfmt-code rsx-surf-a8r8g8b8)) (= code (texfmt-code rsx-surf-x8r8g8b8-z))
          (= code (texfmt-code rsx-surf-x8r8g8b8-o)))
      1 0))
