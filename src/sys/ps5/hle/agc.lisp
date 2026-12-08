;;;; agc.lisp - libSceAgc, the PS5's graphics library: declared, not described.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; libSceAgc takes the place of the PS4's libSceGnmDriver: command
;;;; buffers in the gfx10 command processor's PM4 packets, shaders in the
;;;; RDNA ISA. Nothing of it is described yet: sceAgcInit (NID kW3GLb7QfPg,
;;;; checked against AnyPS5's docs/dev/debt/libSceAgc.md [ANYPS5]) says so
;;;; once, is counted as a TODO call, and returns ORBIS_KERNEL_ERROR_ENOSYS
;;;; (#x8002004E, shadPS4's src/core/libraries/kernel/orbis_error.h
;;;; [SHADPS4]), so that a program that needs the GPU stops there rather
;;;; than draws nothing in silence.

(in-package :sys.ps5)

(defconstant +orbis-enosys+ #x8002004E)

(declaim (type u8 *agc-said*))
(defparameter *agc-said* 0)

(defhle "libSceAgc" "sceAgcInit" ()
  (setq *hle-todo-calls* (+ *hle-todo-calls* 1))
  (when (= *agc-said* 0)
    (setq *agc-said* 1)
    (say 0 "hle: libSceAgc::sceAgcInit: the PS5's GPU is not described yet"))
  +orbis-enosys+)
