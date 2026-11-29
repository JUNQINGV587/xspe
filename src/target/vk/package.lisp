;;;; package.lisp - the LPS3.VK package: host target Vulkan, described as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.vk
  (:use :cl :lps3)
  (:export
    ;; the abstract graphics state (gfxstate.lisp), shared with the RSX description
    #:defgfxenum #:defgfxstate #:gfx #:make-gfx #:copy-gfx #:gs #:gfx-ref #:gfx-code #:gfx-draw #:gfx-clear
    #:*gfx-fields* #:*gfx-enums*
    ;; the Vulkan ISA (defvk.lisp, cost.lisp)
    #:defvk #:vk-sem-body #:vk-writes #:vk-cost #:*vk-cost-hook* #:vk-state-change-plan
    ;; the registry and layouts (registry.lisp, layout.lisp)
    #:vk-value #:vk-sizeof #:vk-offsetof #:vk-find-type #:vk-find-command))
