;;;; a830.lisp - the Adreno model a830: an a8xx (gen 1), the Snapdragon 8 Elite's GPU (the POCO F8's).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :chip is the register database's variant (A8XX, 8), :isa-gen ir3's generation as isaspec counts
;;;; it (800). The rest are Mesa's freedreno_devices.py ([MESAFD]) for the chip ids 0xffff44050000,
;;;; 0xffff44050001 and 0x44050001 (the last the id KGSL reports): a7xx_base, a7xx_gen3, a8xx_base,
;;;; a8xx_gen1, 6 CCUs in 3 slices, tiles aligned to 96 x 32 and at most 16416 x 16384, 32 VSC pipes,
;;;; 32 KiB of compute shared memory, wave granularity 2, 4096 fibers per SP. :f16-denormals: an a8xx keeps
;;;; 16-bit denormals (turnip's shaderDenormPreserveFloat16, tu_device.cc); 32-bit ones flush on every chip.
;;;; :dp4acc-compliant is a7xx_gen3's has_compliant_dp4acc: dp4acc with a signed second source and a (sat)
;;;; that works for unsigned bytes (alu.lisp).

(in-package :isa.adreno)

(defmodel a830 :family adreno :isa adreno :role :gpu
  :doc "Adreno 830 (a8xx gen 1): the Snapdragon 8 Elite's GPU"
  :chip 8 :isa-gen 800 :chip-id #x44050001
  :num-ccu 6 :num-slices 3 :tile-align-w 96 :tile-align-h 32 :tile-max-w 16416 :tile-max-h 16384
  :num-vsc-pipes 32 :cs-shared-mem-size 32768 :wave-granularity 2 :fibers-per-sp 4096
  :f16-denormals :keep :dp4acc-compliant t)
