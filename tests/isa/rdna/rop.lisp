;;;; rop.lisp - the ROCm host's combinations and who runs the pixel output in each (rdna_rop).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isa.rdna)

(dolist (isas '((vk spirv rdna) (rdna spirv vk) ("RDNA") (rdna)))
  (multiple-value-bind (plan why) (rocm-rop-plan isas)
    (format t "~(~S~): ~(~S~), ~(~S~)~%  ~A~%" isas (getf (rocm-combination-roles isas) :name) plan why)))
(dolist (isas '((vk rdna) (spirv vk) ()))
  (format t "~(~S~): ~(~S~)~%" isas (rocm-combination-roles isas)))
;; a set that is no combination is refused with its ISAs and the ones there are
(rocm-rop-plan '(vk rdna))
