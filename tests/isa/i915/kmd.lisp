;;;; kmd.lisp - the i915 driver's interface (src/isa/i915/kmd.lisp): every request number on Linux and FreeBSD, every struct.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Printed, so that a change shows; kmdlayout.lisp checks them against the headers in REGEN mode.

(in-package :isa.i915)

(dolist (i *i915-ioctls*)
  (format t "~A: Linux ~8,'0X, FreeBSD ~8,'0X~%" (first i) (i915-ioctl-number (first i) :linux)
          (i915-ioctl-number (first i) :freebsd)))
(dolist (s (reverse *kmd-structs*))
  (format t "~A: ~D bytes~{ ~{~A@~D~}~}~%" (first s) (second s)
          (mapcar (lambda (f) (list (first f) (second f))) (fourth s))))
(format t "~D constants; I915_EXEC_RENDER ~D, I915_EXEC_NO_RELOC ~X, the macros: ~8,'0X ~8,'0X~%"
        (length *i915-kmd-constants*) (i915-kmd-const "I915_EXEC_RENDER") (i915-kmd-const "I915_EXEC_NO_RELOC")
        (i915-ioctl "DRM_IOCTL_I915_GEM_EXECBUFFER2") (i915-ioctl "DRM_IOCTL_I915_GEM_EXECBUFFER2" :freebsd))
