;;;; lle.lisp - Android arm64 scoped SoC LLE test: EL3->EL1, 4 KiB MMU, GICv2, Generic Timer PPI 30, PL011 UART, ARM64 Image boot.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :sys.android.lle)

(defun lle-emit32 (pa w)
  (declare (type u64 pa) (type u32 w))
  (lle-bus-write pa 0 4 w)
  (+ pa 4))

(defun lle-emit-mov64 (pa rd val)
  "Emit MOVZ + 3x MOVK into X<RD> at PA -> next PA."
  (declare (type u64 pa val) (type u32 rd))
  (let ((r (logand rd 31)))
    (declare (type u32 r))
    (setq pa (lle-emit32 pa (logior #xD2800000 (ash (ldb (byte 16 0) val) 5) r)))
    (setq pa (lle-emit32 pa (logior #xF2A00000 (ash (ldb (byte 16 16) val) 5) r)))
    (setq pa (lle-emit32 pa (logior #xF2C00000 (ash (ldb (byte 16 32) val) 5) r)))
    (setq pa (lle-emit32 pa (logior #xF2E00000 (ash (ldb (byte 16 48) val) 5) r)))
    pa))

(defun lle-emit-mov32 (pa rd val)
  "Emit MOVZ + MOVK into W<RD> at PA -> next PA."
  (declare (type u64 pa) (type u32 rd val))
  (let ((r (logand rd 31)))
    (declare (type u32 r))
    (setq pa (lle-emit32 pa (logior #x52800000 (ash (ldb (byte 16 0) val) 5) r)))
    (setq pa (lle-emit32 pa (logior #x72A00000 (ash (ldb (byte 16 16) val) 5) r)))
    pa))

(defun lle-uart-text ()
  (let ((s (make-string *lle-uart-len*)))
    (dotimes (i *lle-uart-len* s)
      (setf (char s i) (code-char (aref *lle-uart-buf* i))))))

(defun run-android-lle-test ()
  ;; ==== Part 1: EL3 cold reset -> ERET to Non-Secure EL1h -> 3-level 4 KiB MMU -> GICv2 -> Generic Timer PPI 30 IRQ -> PL011 UART -> shutdown ====
  (android-lle-reset)
  ;; Build 3-level 4 KiB page tables (T0SZ=25, 39-bit VA, starting at L1):
  ;;   L1 @ 0x40100000: [0] -> L2 @ 0x40101000, [1] -> 1 GiB identity DRAM block @ 0x40000000
  ;;   L2 @ 0x40101000: [0] -> L3 @ 0x40102000, [0x40] -> 2 MiB Device GIC @ 0x08000000, [0x48] -> 2 MiB Device UART/SoC @ 0x09000000
  ;;   L3 @ 0x40102000: [0x08] -> 4 KiB non-identity RAM page VA 0x00008000 -> PA 0x40020000
  (let ((l1 #x40100000) (l2 #x40101000) (l3 #x40102000) (vbar #x40010000) (el1 #x40000400))
    (declare (type u64 l1 l2 l3 vbar el1))
    (lle-bus-write (+ l1 (* 8 0)) 0 8 (logior l2 3))
    (lle-bus-write (+ l1 (* 8 1)) 0 8 (logior +lle-ram-base+ #x705))
    (lle-bus-write (+ l2 (* 8 0)) 0 8 (logior l3 3))
    (lle-bus-write (+ l2 (* 8 #x40)) 0 8 (logior +lle-gicd-base+ #x701))
    (lle-bus-write (+ l2 (* 8 #x48)) 0 8 (logior +lle-uart-base+ #x701))
    (lle-bus-write (+ l3 (* 8 #x08)) 0 8 (logior #x40020000 #x707))

    ;; EL3 boot code @ 0x40000000: SCR_EL3=#x501, HCR_EL2=1<<31, SPSR_EL3=#x3C5 (EL1h DAIF), ELR_EL3=el1, ERET
    (let ((pc +lle-ram-base+))
      (declare (type u64 pc))
      (setq pc (lle-emit-mov64 pc 0 #x501))
      (setq pc (lle-emit32 pc #xD51E1100)) ; msr scr_el3, x0
      (setq pc (lle-emit-mov64 pc 1 (ash 1 31)))
      (setq pc (lle-emit32 pc #xD51C1101)) ; msr hcr_el2, x1
      (setq pc (lle-emit-mov64 pc 2 #x3C5))
      (setq pc (lle-emit32 pc #xD51E4002)) ; msr spsr_el3, x2
      (setq pc (lle-emit-mov64 pc 3 el1))
      (setq pc (lle-emit32 pc #xD51E4023)) ; msr elr_el3, x3
      (setq pc (lle-emit32 pc #xD69F03E0))) ; eret

    ;; EL1 IRQ vector handler @ VBAR_EL1 + 0x280:
    ;;   read GICC_IAR (0x0801000C) -> W7, store W7 to VA 0x8008 (PA 0x40020008),
    ;;   disable CNTP_CTL_EL0 (0), write GICC_EOIR (0x08010010), set done=1 at VA 0x8004, ERET
    (let ((pc (+ vbar #x280)))
      (declare (type u64 pc))
      (setq pc (lle-emit-mov64 pc 6 +lle-gicc-base+))
      (setq pc (lle-emit32 pc #xB9400CC7)) ; ldr w7, [x6, #12] (GICC_IAR)
      (setq pc (lle-emit-mov64 pc 8 #x8000))
      (setq pc (lle-emit32 pc #xB9000907)) ; str w7, [x8, #8]  (VA 0x8008 -> PA 0x40020008)
      (setq pc (lle-emit-mov64 pc 1 0))
      (setq pc (lle-emit32 pc #xD51BE221)) ; msr cntp_ctl_el0, x1
      (setq pc (lle-emit32 pc #xB90010C7)) ; str w7, [x6, #16] (GICC_EOIR)
      (setq pc (lle-emit-mov32 pc 9 1))
      (setq pc (lle-emit32 pc #xB9000509)) ; str w9, [x8, #4]  (done = 1 at VA 0x8004)
      (setq pc (lle-emit32 pc #xD69F03E0))) ; eret

    ;; EL1 main @ 0x40000400:
    (let ((pc el1))
      (declare (type u64 pc))
      ;; Configure VBAR_EL1, MAIR_EL1, TCR_EL1, TTBR0_EL1 and enable MMU (SCTLR_EL1.M=1)
      (setq pc (lle-emit-mov64 pc 0 vbar))
      (setq pc (lle-emit32 pc #xD518C000)) ; msr vbar_el1, x0
      (setq pc (lle-emit-mov64 pc 1 #xFF04))
      (setq pc (lle-emit32 pc #xD518A201)) ; msr mair_el1, x1
      (setq pc (lle-emit-mov64 pc 2 (logior 25 (ash 1 23))))
      (setq pc (lle-emit32 pc #xD5182042)) ; msr tcr_el1, x2
      (setq pc (lle-emit-mov64 pc 3 l1))
      (setq pc (lle-emit32 pc #xD5182003)) ; msr ttbr0_el1, x3
      (setq pc (lle-emit32 pc #xD5381004)) ; mrs x4, sctlr_el1
      (setq pc (lle-emit32 pc #xB2400084)) ; orr x4, x4, #1
      (setq pc (lle-emit32 pc #xD5181004)) ; msr sctlr_el1, x4
      (setq pc (lle-emit32 pc #xD5033FDF)) ; isb
      ;; Write 0xCAFEBABE through non-identity VA 0x00008000 (-> PA 0x40020000)
      (setq pc (lle-emit-mov64 pc 6 #x8000))
      (setq pc (lle-emit-mov32 pc 5 #xCAFEBABE))
      (setq pc (lle-emit32 pc #xB90000C5)) ; str w5, [x6]
      ;; Configure GICv2 (Non-Secure Group 1): GICD_ISENABLER0 = 1<<30, GICD_CTLR = 1, GICC_PMR = 0xFF, GICC_CTLR = 1
      ;; Note: GICD_IGROUPR0 must be set from Secure state (we set Group 1 for PPI 30 via secure write before boot,
      ;; matching TF-A EL3 firmware GIC group setup).
      (setq pc (lle-emit-mov64 pc 6 +lle-gicd-base+))
      (setq pc (lle-emit-mov32 pc 5 (ash 1 +lle-ppi-cntp+)))
      (setq pc (lle-emit32 pc #xB90100C5)) ; str w5, [x6, #0x100] (GICD_ISENABLER0)
      (setq pc (lle-emit-mov32 pc 5 1))
      (setq pc (lle-emit32 pc #xB90000C5)) ; str w5, [x6] (GICD_CTLR NS)
      (setq pc (lle-emit-mov64 pc 6 +lle-gicc-base+))
      (setq pc (lle-emit-mov32 pc 5 #xFF))
      (setq pc (lle-emit32 pc #xB90004C5)) ; str w5, [x6, #4] (GICC_PMR)
      (setq pc (lle-emit-mov32 pc 5 1))
      (setq pc (lle-emit32 pc #xB90000C5)) ; str w5, [x6] (GICC_CTLR NS)
      ;; Arm ARM Generic Timer EL1 Physical (CNTP_TVAL_EL0 = 4, CNTP_CTL_EL0 = 1) and unmask IRQ
      (setq pc (lle-emit-mov64 pc 0 4))
      (setq pc (lle-emit32 pc #xD51BE200)) ; msr cntp_tval_el0, x0
      (setq pc (lle-emit-mov64 pc 1 1))
      (setq pc (lle-emit32 pc #xD51BE221)) ; msr cntp_ctl_el0, x1
      (setq pc (lle-emit32 pc #xD50342FF)) ; msr daifclr, #2
      ;; Wait in WFI until IRQ handler writes done=1 at VA 0x8004 (check done before WFI to avoid lost wake-up)
      (setq pc (lle-emit-mov64 pc 8 #x8000))
      (setq pc (lle-emit32 pc #xB9400507)) ; ldr w7, [x8, #4]
      (setq pc (lle-emit32 pc #x35000067)) ; cbnz w7, +12
      (setq pc (lle-emit32 pc #xD503207F)) ; wfi
      (setq pc (lle-emit32 pc #x17FFFFFD)) ; b -12
      ;; Emit "LLE OK\n" to PL011 UART (0x09000000)
      (setq pc (lle-emit-mov64 pc 6 +lle-uart-base+))
      (dolist (ch '(#x4C #x4C #x45 #x20 #x4F #x4B #x0A))
        (setq pc (lle-emit-mov32 pc 5 ch))
        (setq pc (lle-emit32 pc #xB90000C5))) ; str w5, [x6]
      ;; Read SOC_MAGIC (0x09010000) into VA 0x800C and trigger clean shutdown (exit code 42)
      (setq pc (lle-emit-mov64 pc 6 +lle-soc-base+))
      (setq pc (lle-emit32 pc #xB94000C7)) ; ldr w7, [x6] (SOC_MAGIC)
      (setq pc (lle-emit-mov64 pc 6 #x8000))
      (setq pc (lle-emit32 pc #xB9000CC7)) ; str w7, [x6, #12] (VA 0x800C -> PA 0x4002000C)
      (setq pc (lle-emit-mov64 pc 6 +lle-soc-base+))
      (setq pc (lle-emit-mov32 pc 5 #x5555002A))
      (setq pc (lle-emit32 pc #xB90004C5)))) ; str w5, [x6, #4] (SOC_SHUTDOWN exit=42)

  ;; Firmware EL3 GIC security setup: place PPI 30 in Group 1 + enable Group 1 forwarding & Non-Secure PMR floor
  (lle-bus-write (+ +lle-gicd-base+ #x80) 0 4 #xFFFFFFFF)
  (lle-bus-write +lle-gicd-base+ 0 4 3)
  (lle-bus-write (+ +lle-gicc-base+ #x04) 0 4 #xFF)
  (lle-bus-write +lle-gicc-base+ 0 4 3)

  ;; Run LLE SoC with 1000-cycle CPI so 19.2 MHz generic timer ticks quickly during WFI
  (let ((*cpi* 1000))
    (setq *insn-limit* 20000 *frame-limit* 0)
    (assert (= (a64-el *cpu*) 3))
    (android-lle-run))

  (let ((el (a64-el *cpu*))
        (mmu-val (lle-bus-read #x40020000 0 4))
        (done-val (lle-bus-read #x40020004 0 4))
        (iar-val (lle-bus-read #x40020008 0 4))
        (magic-val (lle-bus-read #x4002000C 0 4))
        (irqs *lle-irq-count*)
        (uart (lle-uart-text)))
    (assert (= *android-stop* 2))
    (assert (= *exit-code* 42))
    (assert (= el 1))
    (assert (= mmu-val #xCAFEBABE))
    (assert (= done-val 1))
    (assert (= iar-val +lle-ppi-cntp+))
    (assert (= magic-val +lle-soc-magic+))
    (assert (>= irqs 1))
    (assert (string= uart (format nil "LLE OK~%")))

    ;; ==== Part 2: Linux ARM64 Image header ("ARM\x64" at +0x38) + FDT v17 handoff in X0 ====
    (android-lle-reset)
    (let ((stage #x41000000))
      (dotimes (i 32) (wmem-write 32 (+ stage (* 4 i)) 0))
      ;; ARM64 Image header: code0 = B +0x40 (skip header -> 0x14000010), text_offset = 0x80000, magic = "ARM\x64"
      (wmem-write 32 (+ stage #x00) #x14000010) ; b #0x40
      (wmem-write 64 (+ stage #x08) #x80000)    ; text_offset
      (wmem-write 32 (+ stage #x38) #x644D5241) ; "ARM\x64"
      ;; Entry @ +0x40: read FDT magic [x0] -> W5, store to PA 0x40020010, shutdown exit=7
      (let ((pc (+ stage #x40)))
        (setq pc (lle-emit32 pc #xB9400005)) ; ldr w5, [x0]
        (setq pc (lle-emit-mov64 pc 6 #x40020010))
        (setq pc (lle-emit32 pc #xB90000C5)) ; str w5, [x6]
        (setq pc (lle-emit-mov64 pc 6 +lle-soc-base+))
        (setq pc (lle-emit-mov32 pc 5 #x55550007))
        (setq pc (lle-emit32 pc #xB90004C5)))
      (assert (= (android-lle-load-bytes stage #x80) 0))
      (android-lle-boot)
      (assert (= *lle-image-linux* 1))
      (assert (= (a64-el *cpu*) 1))
      (assert (= (a64-pc *cpu*) (+ +lle-ram-base+ #x80000)))
      (assert (= (aref (a64-x *cpu*) 0) +lle-dtb-base+))
      (setq *insn-limit* 1000 *frame-limit* 0)
      (android-lle-run)
      (assert (= *android-stop* 2))
      (assert (= *exit-code* 7))
      ;; FDT magic big-endian 0xD00DFEED reads little-endian as 0xEDFE0DD0
      (let ((fdt-le (lle-bus-read #x40020010 0 4)))
        (assert (= fdt-le #xEDFE0DD0))
        (format t "PASS: android_lle el=~D mmu=~8,'0X iar=~D irqs=~D magic=~8,'0X exit=~D linux_exit=~D fdt=~8,'0X uart=~A"
                el mmu-val iar-val irqs magic-val 42 *exit-code* fdt-le uart)))))

(run-android-lle-test)
