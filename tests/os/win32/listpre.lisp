;;;; listpre.lisp - win32_lists: the bridge's helpers with no guest, after src/os/win32/d3d (tests.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Read after d3dobj.lisp, on the core's guest memory: each kind's vtable a fixed address (no vtable is built,
;;;; so no thunk is named), VM-ALLOC a bump of 64 KiB regions from 400000h, and the reference state a fresh
;;;; record.

(in-package :os.win32)

(defvar *lp-next* #x400000)
(defun vm-alloc (size)
  (let ((p *lp-next*))
    (setq *lp-next* (+ *lp-next* (* #x10000 (ceiling (max size 1) #x10000))))
    p))
(dotimes (k +d3-kinds+) (setf (aref *d3-vts* k) (+ #x900000 (* k #x1000))))
(setq *d3-dx12* (isa.dx12::make-dx12-state))
;; src/sys/x64/pe.lisp's ALIGN-UP (that file is not loaded here)
(defun align-up (x a) (declare (type u64 x a)) (logand (+ x a -1) (lognot (- a 1))))
