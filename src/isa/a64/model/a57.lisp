;;;; a57.lisp - the A64 model of the Cortex-A57 at EL0 to EL3 (the Switch's CCPLEX): ARMv8.0-A AArch64.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ARMv8.0-A's AArch64 [SAILARM] as the Cortex-A57 implements it [A57TRM]:
;;;; EL0 to EL3 all implemented and all AArch64 (AArch32 at any exception
;;;; level is refused by name, el.lisp); a stage-1 MMU with the 4 KiB
;;;; granule (mmu.lisp); the generic timer; the GIC CPU interface as system
;;;; registers absent (the T210's GIC-400 is memory mapped: GICv2). Its
;;;; features, read with A64-HAS and FEATURE-CASE:
;;;;
;;;;   :el3 :el2   the exception levels above EL1, so EL1 too (el.lisp):
;;;;               PSTATE, the banked SPs, the exception entry and return,
;;;;               the interrupts, the system registers of sreg.lisp
;;;;   :mmu        stage-1 translation of every access, the TLB (mmu.lisp),
;;;;               and every physical access through the bus (bus.lisp)
;;;;
;;;; The properties are its IMPLEMENTATION DEFINED values [A57TRM]
;;;; *(unverified: from memory)*, each checked against QEMU's cortex-a57
;;;; ([QEMU-M68K]'s tree, target/arm/cpu-max.c aarch64_aa32_a57_init) and
;;;; against qemu-system-aarch64 -cpu cortex-a57 by tests/isa/a64/qsys
;;;; (where QEMU differs, the line says so):
;;;;
;;;;   :midr       MIDR_EL1, r1p1 (#x411FD071): the Tegra X1's revision
;;;;               *(unverified)*; QEMU's is r1p0 (#x411FD070)
;;;;   :ctr :dczid CTR_EL0 (64-byte lines, VIPT L1I) and DCZID_EL0 (64 bytes)
;;;;   :clidr      L1 I and D separate, L2 unified; LoUU 1, LoC 2, LoUIS 1
;;;;   :ccsidr     the L1 D (32 KiB, 2-way; QEMU says 4-way), L1 I (48 KiB,
;;;;               3-way) and L2 (2 MiB, 16-way) CCSIDR_EL1, 64-byte lines
;;;;   :id-aa64    ID_AA64PFR0 (EL0-EL3 AArch64 and AArch32, FP and
;;;;               AdvSIMD, no GIC system registers), DFR0, ISAR0 (AES with
;;;;               PMULL, SHA1, SHA256, CRC32), MMFR0 (PARange 44 bits,
;;;;               16-bit ASIDs, 4 KiB and 64 KiB granules, no 16 KiB)
;;;;   :id-a32     the AArch32 ID registers (ID_PFR0 .. MVFR2), read at EL1
;;;;   :pa-bits    44, ID_AA64MMFR0_EL1.PARange 4
;;;;   :sctlr      the reset values of SCTLR_EL1, EL2, EL3 (the RES1 bits)

(in-package :isa.a64)

(defmodel a57 :family a64 :isa a64
  :doc "Cortex-A57 AArch64 at EL0-EL3: ARMv8.0-A, EL2 and EL3, stage-1 MMU, generic timer"
  :features (:el2 :el3 :mmu)
  :midr #x411FD071
  :revidr 0
  :ctr #x8444C004
  :dczid 4
  :clidr #x0A200023
  :ccsidr (#x701FE00A #x201FE012 #x70FFE07A)
  ;; ID_AA64PFR0 PFR1 DFR0 DFR1 AFR0 AFR1 ISAR0 ISAR1 MMFR0 MMFR1
  :id-aa64 (#x2222 0 #x10305106 0 0 0 #x11120 0 #x1124 0)
  ;; ID_PFR0 PFR1 DFR0 AFR0 MMFR0 MMFR1 MMFR2 MMFR3 ISAR0 ISAR1 ISAR2 ISAR3 ISAR4 ISAR5 MVFR0 MVFR1 MVFR2
  :id-a32 (#x131 #x11011 #x03010066 0 #x10101105 #x40000000 #x01260000 #x02102211
           #x02101110 #x13112111 #x21232042 #x01112131 #x00011142 #x00011121
           #x10110222 #x12111111 #x43)
  :pa-bits 44
  ;; SCTLR_EL1, SCTLR_EL2, SCTLR_EL3 at reset
  :sctlr (#x00C50838 #x30C50838 #x00C50838))
