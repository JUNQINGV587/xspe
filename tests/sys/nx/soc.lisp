;;;; soc.lisp - tests of the T210's CCPLEX blocks on the bus (src/sys/nx/soc), in the order fusee drives them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; No CPU: physical accesses through SOC-READ32 and SOC-WRITE32 as [AMS]
;;;; fusee_cpu.cpp's SetupCpu and StartCpu make them (the power partitions,
;;;; RAM repair, the reset vector, the resets), and EnableTsc's SysCtr0
;;;; writes. The expected values: the register semantics soc.lisp states,
;;;; worked out by hand (19.2 MHz: 19 200 counts in 1 000 µs).

(in-package :sys.nx.soc)

(defun check (label got want)
  (if (equal got want)
      (format t "ok ~A~%" label)
      (error "FAIL ~A: got ~S, want ~S" label got want)))

(defconstant +all+ #xFFFFFFFF)
(defun w32 (pa v) (soc-write32 pa v +all+))

(defun power-on (part)
  (w32 #x7000E430 (logior #x100 part)))

(defun test-cpu-start ()
  (soc-reset)
  (check "at power on, core 0 is held" (soc-cpu-running 0) 0)
  (power-on 0) (power-on 15) (power-on 14)
  (check "PWRGATE_STATUS: CRAIL, C0NC, CE0 on" (soc-read32 #x7000E438) (logior 1 (ash 1 15) (ash 1 14)))
  (check "PWRGATE_TOGGLE: START reads 0" (logand (soc-read32 #x7000E430) #x100) 0)
  (w32 #x60007040 1)
  (check "FLOW RAM_REPAIR: STS done" (soc-read32 #x60007040) 3)
  (w32 #x6000C230 #x40030001)
  (w32 #x6000C234 0)
  (check "SB_AA64_RESET_LOW/HIGH: the reset vector, bit 0 not part of it" (soc-cpu-reset-vector) #x40030000)
  (w32 #x60006454 (ash 1 29))
  (check "NONCPURESET cleared: core 0 still held" (soc-cpu-running 0) 0)
  (w32 #x60006454 (logior 1 (ash 1 16) (ash 1 30) (ash 1 24)))
  (check "CPURESET0, CORERESET0 cleared: core 0 runs, core 1 held" (list (soc-cpu-running 0) (soc-cpu-running 1)) '(1 0))
  (w32 #x60006450 1)
  (check "RST_CPUG_CMPLX_SET CPURESET0: held again" (soc-cpu-running 0) 0)
  (w32 #x60006454 2) (w32 #x60006454 (ash 1 17))
  (check "core 1 out of reset without CE1: not running" (soc-cpu-running 1) 0)
  (power-on 9)
  (check "CE1 on: core 1 runs" (soc-cpu-running 1) 1)
  (power-on 9)
  (check "a second toggle of CE1 turns it off" (soc-cpu-running 1) 0))

(defun test-sysctr ()
  (soc-reset)
  (w32 #x700F0020 19200000)
  (w32 #x700F0008 1000)
  (w32 #x700F000C 2)
  (soc-advance 500)
  (check "disabled: the count holds" (list (soc-read32 #x700F0008) (soc-read32 #x700F000C)) '(1000 2))
  (w32 #x700F0000 3)
  (soc-advance 1000)
  (check "enabled for 1000 us: 19200 counts" (soc-counter) (+ (ash 2 32) 1000 19200))
  (w32 #x700F0000 0)
  (soc-advance 1000)
  (check "disabled again: the count holds" (soc-read32 #x700F0008) 20200)
  (check "CNTFID0 holds the frequency written" (soc-read32 #x700F0020) 19200000))

(defun test-gic-window ()
  (soc-reset)
  (setq *soc-cpu* 2)
  (check "GICD_ITARGETSR0 through the bus: the accessing CPU's bit" (soc-read32 #x5004181C) #x04040404)
  (setq *soc-cpu* 0)
  (w32 #x50042004 #x80)
  (setq *soc-ns* 1)
  (check "GICC_PMR 80h read non-secure: shifted left, 0" (soc-read32 #x50042004) 0)
  (setq *soc-ns* 0)
  (check "GICC_PMR secure" (soc-read32 #x50042004) #x80)
  (check "GICC_IIDR: the GIC-400's" (soc-read32 #x500420FC) #x0202143B))

(defun test-tzram ()
  (soc-reset)
  (w32 #x7C01FFFC #xC0FFEE11)
  (soc-write #x7C010001 1 #xAB)
  (check "TZRAM: memory, not a device page" (list (soc-read32 #x7C01FFFC) (soc-read #x7C010001 1) *soc-unmapped*)
         '(#xC0FFEE11 #xAB 0)))

(test-cpu-start)
(test-tzram)
(test-sysctr)
(test-gic-window)
(format t "nx_soc: all passed~%")
