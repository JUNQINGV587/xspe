;;;; package.lisp - the SYS.PS5 package: the PlayStation 5 machine (a stub: src/sys/ps5/README.md).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One package for the machine's own files: what the PS5 changes on top of
;;;; the Orbis loader and kernel it shares with the PS4.

(defpackage :sys.ps5
  (:use :cl :core :lib :sys.orbis)
  (:export
    #:*ps5-insns* #:*ps5-frames*
    ;; the HLE functions by NID (nid.lisp)
    #:defps5hle #:*ps5-hle* #:*ps5-hle-todo*))

(in-package :sys.ps5)

(declaim (type u64 *ps5-insns* *ps5-frames*))
(defparameter *ps5-insns* 0)            ; guest instructions run
(defparameter *ps5-frames* 0)           ; pictures flipped
