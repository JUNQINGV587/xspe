;;;; regs.lisp - Liverpool's (gfx7) register spaces and the registers the command processor names.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Registers are numbered by dword offset (byte address / 4), as the PM4
;;;; SET_*_REG packets give them relative to their space's base:
;;;;
;;;;   config   #x2000  SET_CONFIG_REG   (privileged; the GPU's own set-up)
;;;;   sh       #x2C00  SET_SH_REG       persistent state of the shader stages
;;;;   context  #xA000  SET_CONTEXT_REG  the draw context (targets, viewport, blend...)
;;;;   uconfig  #xC000  SET_UCONFIG_REG  user config (primitive type, index type...)
;;;;
;;;; The machine keeps every register of the 64 Ki dword space (state.lisp);
;;;; only those below are named. Offsets from AMD's Sea Islands register
;;;; reference as Mesa's register database spells them (src/amd/registers,
;;;; gfx7.json; sid.h) and shadPS4's src/video_core/amdgpu/regs*.h
;;;; [SHADPS4]; the Gnm driver's helpers write the same offsets.

(in-package :isa.pm4)

(defconstant +reg-config+ #x2000)
(defconstant +reg-sh+ #x2C00)
(defconstant +reg-context+ #xA000)
(defconstant +reg-uconfig+ #xC000)

;; context: depth, colour targets, scissors, viewports, blend
(defconstant +db-render-control+ #xA000)
(defconstant +db-depth-view+ #xA002)
(defconstant +db-depth-clear+ #xA00B)
(defconstant +pa-sc-screen-scissor-tl+ #xA00C)
(defconstant +pa-sc-screen-scissor-br+ #xA00D)
(defconstant +db-z-info+ #xA010)
(defconstant +db-stencil-info+ #xA011)
(defconstant +db-z-read-base+ #xA012)
(defconstant +db-z-write-base+ #xA014)
(defconstant +db-depth-size+ #xA016)
(defconstant +pa-sc-window-offset+ #xA080)
(defconstant +pa-sc-window-scissor-tl+ #xA081)
(defconstant +pa-sc-window-scissor-br+ #xA082)
(defconstant +cb-target-mask+ #xA08E)
(defconstant +cb-shader-mask+ #xA08F)
(defconstant +pa-sc-generic-scissor-tl+ #xA090)
(defconstant +pa-sc-generic-scissor-br+ #xA091)
(defconstant +pa-sc-vport-scissor-0-tl+ #xA094)      ; 16 pairs
(defconstant +pa-sc-vport-zmin-0+ #xA0B4)            ; 16 pairs (min, max)
(defconstant +cb-blend-red+ #xA105)
(defconstant +pa-cl-vport-xscale+ #xA10F)            ; 16 of 6: xscale xoffset yscale yoffset zscale zoffset
(defconstant +spi-ps-input-cntl-0+ #xA191)           ; 32
(defconstant +spi-vs-out-config+ #xA1B1)
(defconstant +spi-ps-input-ena+ #xA1B3)
(defconstant +spi-ps-input-addr+ #xA1B4)
(defconstant +spi-ps-in-control+ #xA1B6)
(defconstant +spi-shader-pos-format+ #xA1C3)
(defconstant +spi-shader-z-format+ #xA1C4)
(defconstant +spi-shader-col-format+ #xA1C5)
(defconstant +cb-blend0-control+ #xA1E0)             ; 8
(defconstant +db-depth-control+ #xA200)
(defconstant +db-eqaa+ #xA201)
(defconstant +cb-color-control+ #xA202)
(defconstant +db-shader-control+ #xA203)
(defconstant +pa-cl-clip-cntl+ #xA204)
(defconstant +pa-su-sc-mode-cntl+ #xA205)
(defconstant +pa-cl-vte-cntl+ #xA206)
(defconstant +pa-cl-vs-out-cntl+ #xA207)
(defconstant +pa-sc-mode-cntl-0+ #xA292)
(defconstant +vgt-shader-stages-en+ #xA2D5)
(defconstant +cb-color0-base+ #xA318)                ; 8 targets of 15 registers:
(defconstant +cb-color-stride+ 15)                   ;  base pitch slice view info attrib - cmask
                                                     ;  cmask-slice fmask fmask-slice clear-word0 clear-word1
;; sh: the stages' programs and user data
(defconstant +spi-shader-pgm-lo-ps+ #x2C08)
(defconstant +spi-shader-pgm-rsrc1-ps+ #x2C0A)
(defconstant +spi-shader-user-data-ps-0+ #x2C0C)     ; 16
(defconstant +spi-shader-pgm-lo-vs+ #x2C48)
(defconstant +spi-shader-pgm-rsrc1-vs+ #x2C4A)
(defconstant +spi-shader-user-data-vs-0+ #x2C4C)     ; 16
(defconstant +compute-num-thread-x+ #x2E07)
(defconstant +compute-pgm-lo+ #x2E0C)
(defconstant +compute-pgm-rsrc1+ #x2E12)
(defconstant +compute-user-data-0+ #x2E40)           ; 16
;; uconfig
(defconstant +vgt-primitive-type+ #xC242)
(defconstant +vgt-index-type+ #xC243)
;; SQ_THREAD_TRACE_USERDATA_2 and _3 (gfx10: Mesa's gfx103.json [MESAREGS], #x30D08 and #x30D0C)
(defconstant +uconfig-userdata-2+ #x342)
(defconstant +reg-userdata-2+ #xC342)
(defconstant +reg-userdata-3+ #xC343)
(defconstant +vgt-num-instances+ #xC24D)
