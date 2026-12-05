;;;; host.lisp - the platform: a PICA200 reached through the 3DS's GSP, or none (the reference draws).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; On a 3DS a program does not write the GPU's registers itself: it puts a
;;;; command list (list.lisp) and its buffers in linear memory, flushes the
;;;; CPU's data cache over them, and asks the GSP to run the list and to
;;;; copy a colour buffer to the screen ([LIBCTRU] *(unverified)*: gspInit,
;;;; linearAlloc, GSPGPU_FlushDataCache, GX_ProcessCommandList, gspWaitForP3D,
;;;; GX_DisplayTransfer). A resolute gives these, no more:
;;;;
;;;;   (host-pica-open)                    ; 0 a GPU is there, -1 none
;;;;   (host-pica-alloc bytes)             ; the physical address of BYTES of linear memory, 0 none
;;;;   (host-pica-write32 pa v) (host-pica-read32 pa)   ; a word of that memory, by physical address
;;;;   (host-pica-flush pa bytes)          ; the CPU's writes there seen by the GPU
;;;;   (host-pica-submit pa bytes)         ; run the list of BYTES at PA -> 0, or -1
;;;;   (host-pica-wait)                    ; until the list's end raised P3D
;;;;   (host-pica-display pa width height format)  ; the colour buffer to the top screen -> 0, or -1
;;;;   (host-pica-close)
;;;;
;;;; Resolutes: tools/ctil/resolute/pica answers "no GPU" on unix; a 3DS
;;;; resolute (libctru) gives the calls above, each one of its calls. Without
;;;; a GPU the presenter runs the reference: the lists through PICA-CMD-RUN in
;;;; its own memory, the triangles through PICA-RASTER-BATCH (raster.lisp).

(in-package :isa.pica)

(defhost host-pica-open () s32 -1)
(defhost host-pica-alloc ((bytes u32)) u32 0)
(defhost host-pica-write32 ((pa u32) (v u32)) nil nil)
(defhost host-pica-read32 ((pa u32)) u32 0)
(defhost host-pica-flush ((pa u32) (bytes u32)) nil nil)
(defhost host-pica-submit ((pa u32) (bytes u32)) s32 -1)
(defhost host-pica-wait () nil nil)
(defhost host-pica-display ((pa u32) (width u32) (height u32) (format u32)) s32 -1)
(defhost host-pica-close () nil nil)
