;;;; drmxe.lisp - smoke.lisp's program evaluated with the reference node's driver xe: the steps of xe (a VM, a queue, binds, syncobjs).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(setq *drm-ref-driver* "xe")
(main)
