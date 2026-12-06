;;;; norec.lisp - recglue.lisp's functions in a build whose guests run in their interpreters only
;;;; (XSPE_MACHINE_INTERP): there is no recompiler, so there is nothing to set, reset or count.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.ps3.rec
  (:use :cl :core :lib)
  (:export #:ps3-rec-built #:ps3-rec-options #:ps3-spu-rec-on #:ps3-spu-lockstep-on #:ps3-rec-reset
           #:ps3-rec-status #:ps3-rec-summary #:ps3-rec-lockstep-summary))

(in-package :sys.ps3.rec)

(defun ps3-rec-options (ppu spu lockstep)
  (declare (type u8 ppu spu lockstep) (ignore ppu spu lockstep))
  nil)
;; 1 when the build has the recompiler
(defun ps3-rec-built () 0)
(defun ps3-spu-rec-on () 0)
(defun ps3-spu-lockstep-on () 0)
(defun ps3-rec-reset () nil)
(defun ps3-rec-status () nil)
(defun ps3-rec-summary () nil)
(defun ps3-rec-lockstep-summary () nil)
