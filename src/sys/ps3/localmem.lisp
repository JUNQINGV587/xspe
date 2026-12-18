;;;; localmem.lisp - the RSX's local memory, for a GPU host that writes the PS3's surfaces where the guest has them (the Adreno's draws, src/present/a8raster.lisp; the i915's clears, src/present/i9frame.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; a8raster.lisp maps the guest memory a machine's surfaces live in for the GPU and draws them there
;;;; (PRESENT-GUEST-BASE, -SIZE); it and i9frame.lisp's clears write a 32-bit surface's bytes in the order the
;;;; machine names (PRESENT-GUEST-BYTE-ORDER). On the PS3 that memory is the RSX's local memory, whose place LV2
;;;; gives (gcmsys.lisp), so this file loads after LV2; its 32-bit surfaces are bytes A (or X) R G B there
;;;; (A8R8G8B8, X8R8G8B8) or A (or X) B G R (A8B8G8R8, X8B8G8R8).

(in-package :sys.ps3.present)

(defun present::present-guest-base () sys.ps3.lv2::rsx-local-base)
(defun present::present-guest-size () sys.ps3.lv2::rsx-local-size)

(defun present::present-guest-byte-order (code)
  (declare (type u32 code))
  (cond ((or (= code (texfmt-code rsx-surf-a8r8g8b8)) (= code (texfmt-code rsx-surf-x8r8g8b8-z))
             (= code (texfmt-code rsx-surf-x8r8g8b8-o)))
         1)
        ((or (= code (texfmt-code rsx-surf-a8b8g8r8)) (= code (texfmt-code rsx-surf-x8b8g8r8-z))
             (= code (texfmt-code rsx-surf-x8b8g8r8-o)))
         2)
        (t 0)))
