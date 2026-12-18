;;;; featpre.lisp - win32_feature: guest memory and the log, replaced by records (tests.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Read before src/os/win32/d3d/d3dobj.lisp: MEM-WRITE keeps each 32-bit word in a table by its address and
;;;; MEM-READ gives it back (0 when not written), so feature.lisp can call CheckFeatureSupport's helpers with no
;;;; guest memory; SAY names nothing.

(in-package :os.win32)

(defvar *ft-mem* (make-hash-table))
(defmacro mem-write (n ea value &optional order)
  (declare (ignore n order))
  `(setf (gethash ,ea *ft-mem*) ,value))
(defmacro mem-read (n ea &optional order)
  (declare (ignore n order))
  `(gethash ,ea *ft-mem* 0))
(defmacro say (&rest args) (declare (ignore args)) nil)
;; the reference state and the graphics state d3dobj.lisp makes at load: no records here (the helpers under test
;; read neither)
(defun isa.dx12::make-dx12-state () nil)
(defun make-gfx () nil)
