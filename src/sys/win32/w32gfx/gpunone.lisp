;;;; gpunone.lisp - the Direct3D 12 frame hooks of a build with no presenter of the Vulkan kind: nothing is shown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As src/sys/xsx/gpunone.lisp: the bridge (src/os/win32/d3d) counts its clears and presents; these show nothing.

(in-package :os.win32)

(defun w3d-hook-clear (g)
  (declare (type core:gfx g) (ignorable g))
  nil)

(defun w3d-hook-show (gva width height format)
  (declare (type u64 gva) (type u32 width height format) (ignorable gva width height format))
  0)
