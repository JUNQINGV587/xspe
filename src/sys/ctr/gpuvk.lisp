;;;; gpuvk.lisp - the 3DS's GPU drawn through the presenter: the PICA's hooks bound to the pair PICA -> Vulkan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after gpu.lisp and src/isel/picavk.lisp. Without this file the
;;;; machine runs the GPU's lists and only counts their triangles (the
;;;; hooks' own bodies); with it the triangles are drawn and the CPU's
;;;; transfers, fills and vblanks see what was drawn.

(in-package :sys.ctr)

(defun isa.pica:pica-triangles (g b)
  "the batch's triangles drawn by the presenter (counted, as without it)"
  (declare (type isa.pica:pica-gpu g) (type isa.pica:pica-batch b))
  (setf (isa.pica:pb-triangles b) (wrap 32 (+ (isa.pica:pb-triangles b) (floor (isa.pica:pb-count b) 3))))
  (picavk:present-pica-draw g b)
  nil)

(defun ctr-gpu-sync (va bytes)
  "before the CPU reads or writes BYTES at VA for the GPU: what the presenter drew there written back
   (VA 0 and BYTES 0: all of memory)"
  (declare (type u32 va bytes))
  (if (= bytes 0)
      (picavk:present-pica-sync 0 0)
      (let ((pa (ctr-gsp-va->pa va)))
        (unless (= pa 0) (picavk:present-pica-sync pa bytes))))
  nil)

(defun ctr-gpu-say-host ()
  "the presenter's draws, skips, textures and write-backs"
  (picavk:pica-vk-say-status)
  nil)
