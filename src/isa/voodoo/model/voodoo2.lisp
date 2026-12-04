;;;; voodoo2.lisp - the Voodoo2: one Chuck (the FBI) and two Bruces (TMUs).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [V2SPEC] Revision 1.16. What this board is:
;;;;   :tmus 2            two texture units (section 1: "two texture mapping units")
;;;;   :clock-mhz 75      the graphics clock of the performance figures (section 2)
;;;;   :clip-bits 12      the clip registers' edges, 11:0 and 27:16
;;;;   :fb-bytes          4 MiB of frame buffer memory (section 1: up to 4 MiB)
;;;;   :tex-bytes         4 MiB of texture memory for each TMU
;;;;   :max-width 2016    the tiles across are a 6-bit number {fbiInit1[24], fbiInit1[7:4],
;;;;                      fbiInit6[30]} (5.53), 63 tiles of 32 pixels
;;;;   :table voodoo2     the register table of section 5 (gen/voodoo2.lisp)
;;;; and its features:
;;;;   :fastfill-2x       FASTFILL writes two pixels a clock (section 2's table)
;;;;   :setup             the triangle setup unit: sSetupMode, sVx ... sDrawTriCMD (5.69 - 5.85)
;;;;   :clamp             fbzColorPath bit 28: RGBA, Z and W clamped, not wrapped (5.17)
;;;;   :tmu-rgb-factor    cc_mselect 5, the texture's RGB as the factor (5.17)
;;;;   :fog-dither        fogMode bits 6 and 7 (5.18)

(in-package :isa.voodoo)

(defmodel voodoo2 :family voodoo :isa voodoo :role :gpu
  :doc "3dfx Voodoo2: one Chuck, two Bruces"
  :endian :little
  :features (:fastfill-2x :setup :clamp :tmu-rgb-factor :fog-dither)
  :tmus 2
  :clock-mhz 75
  :clip-bits 12
  :fb-bytes #x400000
  :tex-bytes #x400000
  :max-width 2016
  :table voodoo2
  :pci-device #x0002)
