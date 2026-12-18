;;;; vddisp.lisp - MS-DOS direct 3dfx Voodoo2 LFB display fallback when XSPE_GPU is not voodoo.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by src/present/files.cmake when XSPE_PLATFORM=dos and XSPE_GPU != voodoo: there is no
;;;; Vulkan/window presenter on MS-DOS, so any machine's DEFINE-PICTURE-SHOW routes pictures to a
;;;; Voodoo2 card through isa.voodoo:vd-display-* and restores VGA pass-through in PRESENT-CLOSE.

(in-package :present)

(declaim (type u8 *vdd-shown*) (type u32 *vdd-w* *vdd-x* *vdd-y* *vdd-p0*))
(defparameter *vdd-shown* 0 "0 not tried, 1 card active, 2 no card")
(defparameter *vdd-w* 0) (defparameter *vdd-x* 0) (defparameter *vdd-y* 0) (defparameter *vdd-p0* 0)

(defun present-picture (width height)
  (declare (type u32 width height))
  (when (= *vdd-shown* 0)
    (setq *vdd-shown* (if (= (isa.voodoo:vd-display-open) 1) 1 2))
    (when (= *vdd-shown* 2)
      (lib:say 0 "show: no Voodoo2 card: the pictures are not shown")))
  (if (or (/= *vdd-shown* 1) (= width 0) (= height 0))
      0
      (progn (isa.voodoo:vd-display-begin width height)
             (setq *vdd-w* width *vdd-x* 0 *vdd-y* 0 *vdd-p0* 0) 1)))

(defun present-picture-put (i rgba)
  (declare (type u32 i rgba) (ignore i))
  (let ((c (isa.voodoo:vd-rgb565 (bswap 32 rgba))) (x *vdd-x*) (y *vdd-y*))
    (declare (type u32 c x y))
    (if (= (logand x 1) 0)
        (progn (setq *vdd-p0* c)
               (when (= (+ x 1) *vdd-w*) (isa.voodoo:vd-display-put2 x y c 0)))
        (isa.voodoo:vd-display-put2 (- x 1) y *vdd-p0* c))
    (if (= (+ x 1) *vdd-w*) (setq *vdd-x* 0 *vdd-y* (+ y 1)) (setq *vdd-x* (+ x 1))))
  nil)

(defun present-show () (when (= *vdd-shown* 1) (isa.voodoo:vd-display-swap)) nil)
(defun present-show-black () nil)
(defun present-close ()
  (when (= *vdd-shown* 1) (isa.voodoo:vd-display-close) (setq *vdd-shown* 0)) nil)
