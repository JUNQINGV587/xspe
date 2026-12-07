;;;; gpuvk.lisp - the GameCube's GX drawn through the presenter: GX's host hooks bound to the pair GX -> Vulkan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after src/isel/gxvk.lisp.
;;;; With the presenter open, GX's triangles go to Vulkan and the EFB is the
;;;; GPU's (src/isel/gxvk.lisp's header: what the CPU's side sees, and when), and
;;;; its copies are drawn and kept there, written back where memory is touched;
;;;; with --raster-check N the reference rasterizer draws them too, and every
;;;; N-th sync compares. With no presenter (--no-gpu, no device) the
;;;; reference rasterizer draws alone, as it does without this file. The
;;;; vertices' transform is timed on the host's clock for the summary.

(in-package :sys.gc)

(defun isa.gx:gx-host-triangle (g ia ib ic)
  (declare (type isa.gx:flipper g) (type (unsigned-byte 2) ia ib ic))
  (if (= (present:pr-open present:*present*) 0)
      (isa.gx:gx-triangle g ia ib ic)
      (progn
        (unless (= gxvk:*gv-check-every* 0) (isa.gx:gx-triangle g ia ib ic))
        (gxvk:present-gx-triangle g ia ib ic)))
  nil)

(defun isa.gx:gx-host-sync (g)
  (declare (type isa.gx:flipper g))
  (gxvk:present-gx-sync g)
  nil)

(defun isa.gx:gx-host-sync-depth (g)
  (declare (type isa.gx:flipper g))
  (gxvk:present-gx-sync-depth g)
  nil)

(defun isa.gx:gx-host-poked (g depth)
  (declare (type isa.gx:flipper g) (type (unsigned-byte 1) depth))
  (gxvk:present-gx-poked g depth)
  nil)

(defun isa.gx:gx-host-copy (g)
  (declare (type isa.gx:flipper g))
  (gxvk:present-gx-copy g))

(defun isa.gx:gx-host-write-back (g pa bytes)
  (declare (type isa.gx:flipper g) (type u32 pa bytes))
  (gxvk:present-gx-write-back g pa bytes)
  nil)

(defun isa.gx:gx-host-clear (g x0 y0 w h)
  (declare (type isa.gx:flipper g) (type u32 x0 y0 w h))
  (gxvk:present-gx-clear g x0 y0 w h)
  nil)

(defun isa.gx:gx-host-flush (g)
  (declare (type isa.gx:flipper g))
  (gxvk:present-gx-flush g)
  nil)

(defun isa.gx:gx-host-clock ()
  (run:host-real-usec))
