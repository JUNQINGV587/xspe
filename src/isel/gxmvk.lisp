;;;; gxmvk.lisp - the pair GXM -> Vulkan: the PS Vita GPU's scenes and draws through the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Package GXMVK. The machine calls PRESENT-VITA-SCENE-BEGIN, -DRAW and
;;;; -SCENE-END from its GXM-EVENT (src/sys/vita/gpu.lisp).

(defpackage :gxmvk
  (:use :cl :core :isa.gxm :isa.vk :present)
  (:export #:present-vita-draw #:present-vita-scene-begin #:present-vita-scene-end #:present-vita-target-image
           #:*vita-draws* #:*vita-skips*))

(in-package :gxmvk)

(declaim (type u32 *vita-draws* *vita-skips*))
(defparameter *vita-draws* 0)
(defparameter *vita-skips* 0)

(defun present-vita-scene-begin (g) (declare (type sgx g) (ignorable g)) nil)
(defun present-vita-scene-end (g) (declare (type sgx g) (ignorable g)) nil)
(defun present-vita-draw (g) (declare (type sgx g) (ignorable g)) nil)
(defun present-vita-target-image (address) (declare (type u64 address) (ignorable address)) 0)
