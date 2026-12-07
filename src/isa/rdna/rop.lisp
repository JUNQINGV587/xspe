;;;; rop.lisp - the ROCm host's combinations: RDNA beside Vulkan, or alone; who runs the pixel output in each.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ROCm runs compute: a guest shader's arithmetic and its compute
;;;; dispatches as RDNA code objects through the HSA runtime. A GPU has ROP
;;;; hardware (blend, depth and stencil, the render target's writes), and
;;;; ROCm, as CUDA, does not expose it. So the ROCm host comes in the two
;;;; combinations CUDA's does (src/isa/cuda/rop.lisp), the maintainer's
;;;; choice for #569:
;;;;
;;;;   :vk-spirv-rocm  (XSPE_GPU=vk-rocm: Vulkan + SPIR-V + RDNA)
;;;;     Vulkan owns the graphics pipelines, the hardware ROPs and the
;;;;     presentation; the shaders' arithmetic and the compute dispatches may
;;;;     run as RDNA through ROCm, the pixel output stays Vulkan's.
;;;;
;;;;   :rocm           (XSPE_GPU=rocm: RDNA alone)
;;;;     everything in compute: the shaders and the ROPs emulated (depth,
;;;;     stencil, logic op, blend, colour write mask) on core's gfx state,
;;;;     with no Vulkan in the build.
;;;;
;;;; ROCM-ROP-PLAN says which of the two a build's GPU ISAs make and why
;;;; (the line cmake prints at configure, src/files.cmake, is the same
;;;; sentence). The emulated ROPs' semantics are not written a second time
;;;; here: CUDA's (CUDA-ROP-DEPTH-TEST ... in src/isa/cuda/rop.lisp) are on
;;;; core's canonical enumerants and no CUDA form, and where the two hosts
;;;; share them is the open point this file's README names. No machine
;;;; dispatches through ROCm yet: the modes choose what a build loads.

(in-package :isa.rdna)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defparameter *rocm-combinations*
    '((:vk-spirv-rocm
       :gpu "vk-rocm"
       :isas (vk spirv rdna)
       :shaders (spirv rdna)
       :rops :vulkan
       :present :vulkan
       :doc "Vulkan + SPIR-V + ROCm: the pixel output on Vulkan's hardware ROPs, the shaders' arithmetic and the compute dispatches on SPIR-V or RDNA")
      (:rocm
       :gpu "rocm"
       :isas (rdna)
       :shaders (rdna)
       :rops :emulated
       :present :rocm
       :doc "ROCm alone: the shaders and the emulated ROPs in compute, no Vulkan"))
    "the GPU host combinations that have the RDNA ISA (header)")

  (defun rocm-combination-roles (isas)
    "the roles (:name :gpu :isas :shaders :rops :present :doc) of the combination whose ISAs are the set ISAS
     (names or symbols, any order, any case), or nil"
    (flet ((norm (l) (sort (remove-duplicates (mapcar (lambda (x) (string-downcase (string x))) l) :test #'string=)
                           #'string<)))
      (let ((e (find (norm isas) *rocm-combinations* :key (lambda (e) (norm (getf (cdr e) :isas))) :test #'equal)))
        (and e (list* :name (car e) (cdr e))))))

  (defun rocm-rop-plan (isas)
    "who runs the pixel output for the GPU ISAs ISAS, and why: :hardware-vk or :emulated-rocm, and the
     sentence; a set that is no combination of the ROCm host is an error naming it and the ones there are"
    (let ((roles (rocm-combination-roles isas)))
      (unless roles
        (error "the GPU ISAs ~(~S~) are no combination of the ROCm host: ~{~(~S~)~^ or ~}" isas
               (mapcar (lambda (e) (getf (cdr e) :isas)) *rocm-combinations*)))
      (if (eq (getf roles :rops) :vulkan)
          (values :hardware-vk
                  (format nil "XSPE_GPU=~A: the pixel output on Vulkan's hardware ROPs, as the build has Vulkan; ROCm for the shaders' arithmetic and the compute dispatches"
                          (getf roles :gpu)))
          (values :emulated-rocm
                  (format nil "XSPE_GPU=~A: the pixel output in compute with emulated ROPs, as the build has no Vulkan; ROCm for everything"
                          (getf roles :gpu)))))))
