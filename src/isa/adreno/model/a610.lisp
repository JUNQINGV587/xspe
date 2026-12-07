;;;; a610.lisp - the Adreno model a610: an a6xx (gen 1, low tier), the Snapdragon 662's GPU (the Poco M3's).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :chip is the register database's variant (A6XX, 6: gen/regs.lisp's :chip), :isa-gen ir3's
;;;; generation as isaspec counts it (100 times the chip, ir3_shader.c's compiler->gen * 100:
;;;; gen/ir3.lisp's :gen). The rest are Mesa's freedreno_devices.py for GPUId(610) ([MESAFD]):
;;;; a6xx_base and a6xx_gen1_low, num_ccu 1, tiles aligned to 32 x 16 and at most 1024 x 1024, 16 VSC
;;;; pipes, 16 KiB of compute shared memory, wave granularity 1, 2048 fibers per SP. Qualcomm's KGSL
;;;; ([QCKGSL], adreno-gpulist.h, adreno_gpu_core_a610) gives the same GPU 132 KiB of GMEM (SZ_128K +
;;;; SZ_4K) and a highest bank bit of 14, where Mesa's table says 13 (not used here yet). :chip-id is
;;;; the id the kernel reports, core 6, major 1, minor 0 (KGSL's DEFINE_ADRENO_REV(ADRENO_REV_A610, 6, 1,
;;;; 0, ANY_ID)), its patch byte not compared (kmd.lisp). :f16-denormals is what a 16-bit float instruction
;;;; does with a denormal (alu.lisp): :flush, as turnip's shaderDenormFlushToZeroFloat16 says of every chip
;;;; before the a8xx (tu_device.cc). :dp4acc-compliant is Mesa's has_compliant_dp4acc (its table gives the
;;;; a6xx gen 1 low tier neither dot product at all: has_dp2acc and has_dp4acc are unset).

(in-package :isa.adreno)

(defmodel a610 :family adreno :isa adreno :role :gpu
  :doc "Adreno 610 (a6xx gen 1, low tier): the Snapdragon 662's GPU"
  :chip 6 :isa-gen 600 :gpu-id 610 :chip-id #x06010000
  :num-ccu 1 :tile-align-w 32 :tile-align-h 16 :tile-max-w 1024 :tile-max-h 1024 :num-vsc-pipes 16
  :cs-shared-mem-size 16384 :wave-granularity 1 :fibers-per-sp 2048 :gmem-size 135168
  :f16-denormals :flush :dp4acc-compliant nil)
