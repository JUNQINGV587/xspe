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

(defun test-irq-lines ()
  "the SE's interrupt (Exosphère's id 90, SPI 58) at the GIC: pending after a microsecond, gone when cleared"
  (soc-reset)
  (w32 #x7001200C #x10)                       ; INT_ENABLE: OP_DONE
  (w32 #x70012014 #x200C)                     ; CONFIG: RNG to the SRK
  (w32 #x70012304 #x8)                        ; CRYPTO_CONFIG: the random input
  (w32 #x70012008 1)                          ; OPERATION: START
  (check "before the microsecond: not pending" (logbitp 26 (soc-read32 #x50041208)) nil)
  (soc-advance 1)
  (check "GICD_ISPENDR2 bit 26: id 90 pending" (logbitp 26 (soc-read32 #x50041208)) t)
  (w32 #x70012010 #x10)                       ; INT_STATUS: OP_DONE cleared
  (soc-advance 1)
  (check "cleared: the level line low, not pending" (logbitp 26 (soc-read32 #x50041208)) nil))

(defun test-spi4 ()
  "SPI1-4 at 7000_D400h + 200h each ([T210TRM] 2.1), the six-axis sensor on SPI4's chip select 0, its interrupt
   93 (interrupt id 125, [T210TRM] 3.2 Table 9) at the GIC"
  (soc-reset)
  (check "SPI1 and SPI4: FIFO_STATUS at its reset value"
         (list (soc-read32 #x7000D414) (soc-read32 #x7000DA14) *soc-unmapped*) '(#x00400005 #x00400005 0))
  (w32 #x7000DA0C #x20)                       ; TIMING2: CS0 active between packets
  (w32 #x7000DA20 #x20000000)                 ; DMA_CTL: IE_RX
  (w32 #x7000DB08 #x8F)                       ; TX_FIFO: read WHO_AM_I
  (w32 #x7000DB08 0)
  (w32 #x7000DA24 1)                          ; two packets
  (w32 #x7000DA00 #xC0401807)                 ; PIO, master, CS0 by hardware, Tx_EN, Rx_EN, 8 bits
  (check "SPI4: the sensor's WHO_AM_I (69h) in the RX FIFO" (list (soc-read32 #x7000DB88) (soc-read32 #x7000DB88))
         '(#xFF #x69))
  (soc-advance 1)
  (check "GICD_ISPENDR3 bit 29: id 125 pending" (logbitp 29 (soc-read32 #x5004120C)) t)
  (w32 #x7000DA10 #x40FF0000)                 ; RDY cleared
  (soc-advance 1)
  (check "RDY cleared: not pending" (logbitp 29 (soc-read32 #x5004120C)) nil))

(defun test-smmu-clients ()
  "the SE and SDMMC1 as the MC's SMMU clients (MC at 7001_9000h): ASID 5's directory at 8010_0000h, its entry 200h
   a table at 8010_1000h whose entry 3 maps 8000_3000h to 8023_4000h; SE_ASID (ABCh) and SDMMC1A_ASID (A94h) ASID 5"
  (soc-reset)
  (dev-dma-write32 (+ #x80100000 (* 4 #x200)) (logior #xF0000000 (ash #x80101000 -12)))
  (dev-dma-write32 (+ #x80101000 (* 4 3)) (logior #xE0000000 (ash #x80234000 -12)))
  (w32 #x7001901C 5)
  (w32 #x70019020 (logior #xE0000000 (ash #x80100000 -12)))
  (w32 #x70019ABC (logior #x80000000 5))
  (w32 #x70019A94 (logior #x80000000 #x05050505))
  (check "smmu off: the SE's address physical" (dev.tegra:tse-iova *se* #x80003010) #x80003010)
  (w32 #x70019010 1)
  (check "the SE's linked list address translated (spl's device space)" (dev.tegra:tse-iova *se* #x80003010) #x80234010)
  (check "the SE's address below DRAM (TZRAM) as it is" (dev.tegra:tse-iova *se* #x7C010040) #x7C010040)
  (check "SDMMC1's DMA address translated" (sdhci-iova *sdmmc1* #x80003010) #x80234010)
  (check "SDMMC2 (its ASID register clear) not translated" (sdhci-iova *sdmmc2* #x80003010) #x80003010))

(defun keys-file (name text)
  "the keys file TEXT as the host file NAME -> its name's flat address"
  (let ((ea (stage-alloc 64)))
    (ref-host-file-put name (map 'list #'char-code text))
    (loop for ch across name for k from 0 do (mem-write 8 (+ ea k) (char-code ch)))
    ea))

(defun test-sbk ()
  "key slot 14 (the SBK) from --keys' secure_boot_key, zeros without one"
  (soc-reset)
  (let ((nl (string #\Newline)))
    (nx-load-keys (keys-file "/test/a.keys" (concatenate 'string "secure_boot_key = 000102030405060708090a0b0c0d0e0f" nl)) 12)
    (check "secure_boot_key: slot 14's words" (loop for i below 4 collect (aref (tse-keys *se*) (+ (* 16 14) i)))
           '(#x03020100 #x07060504 #x0B0A0908 #x0F0E0D0C))
    (nx-load-keys (keys-file "/test/b.keys" (concatenate 'string "tsec_key = 000102030405060708090a0b0c0d0e0f" nl)) 12)
    (check "no secure_boot_key: slot 14 zeros" (loop for i below 4 collect (aref (tse-keys *se*) (+ (* 16 14) i)))
           '(0 0 0 0))))

(test-cpu-start)
(test-irq-lines)
(test-spi4)
(test-smmu-clients)
(test-sbk)
(test-tzram)
(test-sysctr)
(test-gic-window)
(format t "nx_soc: all passed~%")
