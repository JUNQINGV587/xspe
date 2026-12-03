;;;; package.lisp - the ISA.GXM package: the PS Vita's GPU (SGX543MP4+) as the SceGxm interface drives it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.gxm
  (:use :cl :core :lib)
  (:export
    ;; programs: the GXP container (gxp.lisp)
    #:+gxp-magic+ #:gxp-p #:gxp-fragment-p #:gxp-flags #:gxp-size #:gxp-param-count #:gxp-param #:gxp-param-name
    #:gxp-param-category #:gxp-param-type #:gxp-param-components #:gxp-param-container #:gxp-param-semantic
    #:gxp-param-semantic-index #:gxp-param-array-size #:gxp-param-resource #:gxp-param-words
    #:gxp-default-uniform-words #:gxp-type-bytes #:gxp-attribute-location #:gxp-container-words
    #:+gxp-flag-discard+ #:+gxp-flag-depth+ #:+gxp-flag-native-color+ #:+gxp-flag-frag-color+
    #:+gxp-default-container+ #:+gxp-texture-container+
    ;; formats (format.lisp)
    #:gxm-texture-format #:gxm-texture-swizzle #:gxm-color-format #:gxm-color-bytes #:gxm-depth-format
    #:gxm-attribute-format #:gxm-format-bytes #:gxm-format-block-side #:gxm-texture-class
    #:+gxm-class-plain+ #:+gxm-class-palette4+ #:+gxm-class-palette8+ #:+gxm-class-yuv420p2+
    #:+gxm-class-yuv420p3+ #:+gxm-class-none+
    ;; layouts (layout.lisp)
    #:gxm-morton-yx #:gxm-tile32 #:gxm-swizzle-index #:gxm-tiled-index #:*gxm-layout-forms*
    #:gxm-texture-levels #:gxm-level-offset #:gxm-level-stride #:gxm-level-bytes #:gxm-cube-face-bytes
    #:gxm-pow2
    ;; texture control words (texture.lisp)
    #:gxm-tex-type #:gxm-tex-width #:gxm-tex-height #:gxm-tex-format #:gxm-tex-data #:gxm-tex-palette
    #:gxm-tex-levels #:gxm-tex-min-filter #:gxm-tex-mag-filter #:gxm-tex-mip-filter #:gxm-tex-uaddr
    #:gxm-tex-vaddr #:gxm-tex-stride #:gxm-tex-lod-bias #:gxm-tex-gamma #:gxm-tex-pow2-p
    #:+tex-swizzled+ #:+tex-cube+ #:+tex-linear+ #:+tex-tiled+ #:+tex-swizzled-arbitrary+
    #:+tex-linear-strided+ #:+tex-cube-arbitrary+
    ;; the machine (state.lisp)
    #:sgx #:make-sgx #:*sgx* #:sgx-gfx #:gxm-event #:gxm-reset
    #:+gxm-event-draw+ #:+gxm-event-scene-begin+ #:+gxm-event-scene-end+
    ;; the derivation (derive.lisp)
    #:gxm-derive #:gxm-derive-texture #:gxm-trace-draw))
