;;;; sst1.lisp - the Voodoo Graphics (SST-1): one FBI and one TREX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SST1] Revision 1.61. What this board is, of what the specification allows:
;;;;   :tmus 1            one TREX (section 3.1: one to three; the common boards had one)
;;;;   :clock-mhz 50      the graphics clock of the performance figures (section 2)
;;;;   :clip-bits 10      the clip registers' edges, 9:0 and 25:16 (5.21)
;;;;   :fb-bytes          4 MiB of frame buffer memory, the maximum (3.3, "Memory Architecture")
;;;;   :tex-bytes         4 MiB of texture memory for the TREX (3.3: 1 to 8 MiB)
;;;;   :max-width 960     fbiInit1 bits 7:4 hold the tiles across divided by 2, 15 at most, a tile
;;;;                      32 pixels wide (5.43): 15 * 2 * 32
;;;;   :table sst1        the register table of section 5 (gen/sst1.lisp)
;;;; and its features:
;;;;   :fastfill-2x       FASTFILL writes two pixels a clock (3.3)
;;;; What it does not have (the Voodoo2's): triangle setup, a second TMU on the board, the CMDFIFO,
;;;; the 2D blitter, parameter clamping (fbzColorPath bit 28), chromaRange, fog dither and zones,
;;;; texture mirroring.

(in-package :isa.voodoo)

(defmodel sst1 :family voodoo :isa voodoo :role :gpu
  :doc "3dfx Voodoo Graphics (SST-1): one FBI, one TREX"
  :endian :little
  :features (:fastfill-2x)
  :tmus 1
  :clock-mhz 50
  :clip-bits 10
  :fb-bytes #x400000
  :tex-bytes #x400000
  :max-width 960
  :table sst1
  :pci-device #x0001)
