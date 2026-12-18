;;;; vtpre.lisp - win32_vtable: the vtable builders' helpers, replaced by records (tests.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Read before src/os/win32/d3d/d3dvt.lisp: D3D-ALLOC gives its size as the vtable's address, D3D-THUNK the
;;;; function's name, D3D-SLOT keeps (index . name), so vtable.lisp can call a builder with no guest memory.

(in-package :os.win32)

(defvar *vt-slots* nil)
(defun d3-alloc (n) n)
(defun d3-thunk (dll name) (declare (ignore dll)) name)
(defun d3-slot (v i name) (declare (ignore v)) (push (cons i name) *vt-slots*))
