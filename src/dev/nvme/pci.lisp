;;;; pci.lisp - the NVMe controller's PCI Express function: its configuration space, MSI-X table and interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NVME14] 2 gives the configuration space of an NVMe controller on PCI
;;;; Express. The MSI-X table's entries and the capability's bits were
;;;; checked against [PCIREGS] (Linux's pci_regs.h, as QEMU carries it) and
;;;; [FBSDPCI] (FreeBSD's pcireg.h); MSI-X's masking and pending bits are
;;;; [NVME14] 7.5.2's, the rest of their behaviour [QEMU]'s (hw/pci/msix.c,
;;;; read for facts), the PCI specifications not being public.
;;;;
;;;; The configuration space's 256 bytes (NVME-CFG-READ, NVME-CFG-WRITE: a
;;;; word's byte offset and the byte lanes a write touches; the extended
;;;; space above reads 0: no extended capability):
;;;;
;;;;   00h  ID: the machine's Vendor and Device IDs (NVME-SET-IDS), RO
;;;;   04h  CMD: IOSE, MSE, BME, SEE, ID written (2.1.2); STS: CL 1, IS the
;;;;        interrupt status, RMA set by a master abort and cleared by a 1
;;;;   08h  RID 0, CC 010802h: mass storage, NVM, NVM Express I/O (2.1.5)
;;;;   0Ch  CLS written; MLT, HTYPE (single function), BIST 0
;;;;   10h  MLBAR: BAR0, 16 KiB anywhere in 64 bits (BA 31:14 written, TP 10b)
;;;;   14h  MUBAR: its upper 32 bits, written
;;;;   2Ch  SS: the machine's Subsystem IDs
;;;;   34h  CAP 40h; 3Ch INTR: ILINE written, IPIN 1 (INTA#)
;;;;   40h  PMCAP (2.2): version 3 (PCI PM 1.2, [QEMU]'s value for it), no
;;;;        D1, D2 or PME; PMCS:
;;;;        PS written D0 or D3hot, NSFRST 1 (D3hot to D0 resets nothing).
;;;;        D1 and D2 (not supported) are refused, the state kept, said
;;;;        once. In D3hot BAR0 is off and interrupts are blocked (2.2.3):
;;;;        the line low, MSI-X messages pending until D0
;;;;   50h  MSI-X (2.4): 17 vectors, the table at BAR0 2000h, the PBA at
;;;;        BAR0 3000h; MXC's MXE and FM written
;;;;   60h  PCI Express (2.5): version 2, an endpoint; PXDCAP FLRC and RER,
;;;;        128-byte payloads; PXDC's MRRS (reset 512 bytes), ENS, ERO
;;;;        (reset 1: both resets left to the implementation, this
;;;;        description's choice) and the error reporting enables written,
;;;;        IFLR written 1
;;;;        a Function Level Reset (reads 0); PXLCAP and PXLS one 2.5 GT/s
;;;;        lane; PXLC's ECPM, ES, CCC, RCB and ASPMC written; PXDCAP2 CTDS;
;;;;        PXDC2's LTRME and CTD written. No MSI or AER capability.
;;;;
;;;; - A Function Level Reset is a Controller Level Reset ([NVME14] 7.3.2)
;;;;   with the configuration space and the MSI-X table at their reset
;;;;   values.
;;;; - Interrupts (7.5). With MSI-X disabled the controller drives INTA#:
;;;;   the interrupt status IS has a bit for each vector whose completion
;;;;   queues (interrupts enabled) hold entries the host has not
;;;;   acknowledged with a head doorbell, its INTMS bit clear (7.5.1); the
;;;;   line is IS's bit 0 while CMD.ID is clear, and STS.IS shows IS's bit
;;;;   0. The baseline's line 0 (DEV-IRQ) is the line (NVME-LINE).
;;;; - With MSI-X enabled (MXE) INTx is not used (2.4.2). A completion
;;;;   posted to a queue with interrupts enabled sends its vector's
;;;;   message, unless the vector is masked (FM, or its entry's Mask bit),
;;;;   bus mastering is off or the function is in D3hot: then its pending
;;;;   bit is set in the PBA, and the message goes when that ends (7.5.2).
;;;;   A message sent is the baseline's interrupt bit of its vector
;;;;   (DEV-IRQ, a bit a vector): the machine delivers it to its interrupt
;;;;   controller as the entry's Message Address and Data
;;;;   (NVME-MSIX-ADDRESS, NVME-MSIX-DATA) and takes it (NVME-TAKE). A
;;;;   pending bit stays set when the host acknowledges the entries first
;;;;   ([QEMU]'s). An entry's Mask bit is set at reset, its Message
;;;;   Address dword aligned, the rest of Vector Control reserved.
;;;; - Interrupt coalescing (5.21.1.8) is kept and read back, and every
;;;;   interrupt is sent at once: "an implementation may ignore these
;;;;   fields" (7.5).

(in-package :dev.nvme)

(defconstant +cfg-cmd-rw+ #x0507)        ; IOSE, MSE, BME, SEE, ID
(defconstant +sts-is+ #x80000)
(defconstant +sts-rma+ #x20000000)

(defun cfg-rw (w)
  "the bits of configuration word W that a write sets"
  (declare (type u32 w))
  (case w
    (1 +cfg-cmd-rw+)
    (3 #xFF)                              ; CLS
    (4 #xFFFFC000)                        ; MLBAR's BA: 16 KiB
    (5 #xFFFFFFFF)                        ; MUBAR
    (15 #xFF)                             ; ILINE
    (17 #x3)                              ; PMCS.PS
    (20 #xC0000000)                       ; MXC.MXE, MXC.FM
    (26 #x781F)                           ; PXDC: MRRS, ENS, ERO, URRE, FERE, NFERE, CERE
    (28 #x01CB)                           ; PXLC: ECPM, ES, CCC, RCB, ASPMC
    (34 #x0410)                           ; PXDC2: LTRME, CTD
    (t 0)))

(defun cfg-reset (o)
  "the configuration space, the MSI-X table and PBA at their reset values; no interrupt"
  (declare (type nvme o))
  (let ((c (nvme-cfg o)))
    (dotimes (k 64) (setf (aref c k) 0))
    (setf (aref c 0) (logior (nvme-vid o) (ash (nvme-did o) 16))
          (aref c 1) #x00100000               ; STS.CL
          (aref c 2) #x01080200               ; class 01h, subclass 08h, interface 02h
          (aref c 4) #x00000004               ; a 64-bit memory BAR
          (aref c 11) (logior (nvme-ssvid o) (ash (nvme-ssid o) 16))
          (aref c 13) #x40
          (aref c 15) #x0100                  ; IPIN INTA#
          (aref c 16) #x00035001              ; PMCAP: next 50h, version 3
          (aref c 17) #x0008                  ; PMCS: NSFRST
          (aref c 20) (logior #x6011 (ash (- +nvme-vectors+ 1) 16)) ; MSI-X: next 60h, TS 16
          (aref c 21) +r-msix+                ; the table: BAR0 2000h
          (aref c 22) +r-pba+                 ; the PBA: BAR0 3000h
          (aref c 24) #x00020010              ; PCI Express: version 2, an endpoint
          (aref c 25) #x10008000              ; PXDCAP: FLRC, RER
          (aref c 26) #x2010                  ; PXDC: MRRS 512 bytes, ERO
          (aref c 27) #x00000011              ; PXLCAP: 2.5 GT/s, x1
          (aref c 28) #x00110000              ; PXLS: 2.5 GT/s, x1
          (aref c 33) #x10))                  ; PXDCAP2: CTDS
  (dotimes (v +nvme-vectors+)
    (let ((e (+ +r-msix+ (* 16 v))))
      (declare (type u32 e))
      (setf (breg o e) 0 (breg o (+ e 4)) 0 (breg o (+ e 8)) 0 (breg o (+ e 12)) 1)))
  (setf (nvme-pba o) 0 (dev-irq o) 0)
  nil)

(defun nvme-cfg-read (o off)
  "the configuration word at byte offset OFF"
  (declare (type nvme o) (type u32 off))
  (if (< off 256) (aref (nvme-cfg o) (ash off -2)) 0))

(defun nvme-cfg-write (o off v mask)
  "the configuration word at byte offset OFF written V in the byte lanes MASK"
  (declare (type nvme o) (type u32 off v mask))
  (when (< off 256)
    (let* ((w (ash off -2)) (c (nvme-cfg o)) (old (aref c w)) (rw (cfg-rw w))
           (new (logior (logand old (wrap 32 (lognot rw))) (logand (dev-merge old v mask) rw))))
      (declare (type u32 w old rw new))
      (cond ((= w 1)
             ;; STS.RMA: a 1 written clears it
             (setq new (logand new (wrap 32 (lognot (logand (logand v mask) +sts-rma+)))))
             (setf (aref c 1) new)
             (irq-update o)
             (when (and (logbitp 2 new) (not (logbitp 2 old)))
               (msix-retry o)
               (run-all o)))
            ((= w 17)
             (let ((ps (ldb (byte 2 0) new)))
               (declare (type u32 ps))
               (if (or (= ps 1) (= ps 2))
                   (dev-refuse o +rf-power-state+ "nvme: PMCS.PS written D" (udec ps)
                               ", not supported (D1S, D2S 0): it stays D" (udec (ldb (byte 2 0) old)))
                   (progn (setf (aref c 17) new)
                          (irq-update o)
                          (msix-retry o)))))
            ((= w 20)
             (setf (aref c 20) new)
             (when (/= (logand new #x80000000) (logand old #x80000000)) (setf (dev-irq o) 0))
             (irq-update o)
             (msix-retry o))
            ((= w 26)
             (if (and (logbitp 15 v) (logbitp 15 mask))
                 (function-reset o)
                 (setf (aref c 26) new)))
            (t (setf (aref c w) new)))))
  nil)

(defun function-reset (o)
  "a Function Level Reset ([NVME14] 2.5.4, 7.3.2): unlike a Controller Reset, AQA, ASQ and ACQ reset too"
  (declare (type nvme o))
  (cfg-reset o)
  (controller-reset o)
  (dotimes (k 5) (setf (breg o (+ +r-aqa+ (* 4 k))) 0))
  nil)

(defun bar-on-p (o)
  "BAR0 answers: memory space enabled, the function in D0"
  (declare (type nvme o))
  (and (logbitp 1 (aref (nvme-cfg o) 1)) (= (ldb (byte 2 0) (aref (nvme-cfg o) 17)) 0)))

(defun msix-enabled-p (o) (declare (type nvme o)) (logbitp 31 (aref (nvme-cfg o) 20)))

(defun vector-held-p (o v)
  "vector V's message cannot go now: masked (FM or its entry's Mask), bus mastering off, or D3hot"
  (declare (type nvme o) (type u32 v))
  (or (logbitp 30 (aref (nvme-cfg o) 20)) (logbitp 0 (breg o (+ +r-msix+ (* 16 v) 12)))
      (not (logbitp 2 (aref (nvme-cfg o) 1))) (/= (ldb (byte 2 0) (aref (nvme-cfg o) 17)) 0)))

(defun signal-vector (o v)
  "a completion posted to a queue of vector V with interrupts enabled"
  (declare (type nvme o) (type u32 v))
  (if (msix-enabled-p o)
      (if (vector-held-p o v)
          (setf (nvme-pba o) (logior (nvme-pba o) (ash 1 v)))
          (setf (dev-irq o) (logior (dev-irq o) (ash 1 v))))
      (irq-update o))
  nil)

(defun msix-retry (o)
  "the pending vectors no longer held: their messages sent ([NVME14] 7.5.2)"
  (declare (type nvme o))
  (when (msix-enabled-p o)
    (dotimes (v +nvme-vectors+)
      (when (and (logbitp v (nvme-pba o)) (not (vector-held-p o v)))
        (setf (nvme-pba o) (logand (nvme-pba o) (wrap 32 (lognot (ash 1 v))))
              (dev-irq o) (logior (dev-irq o) (ash 1 v))))))
  nil)

(defun irq-update (o)
  "INTA# and STS.IS from the completion queues' unacknowledged entries ([NVME14] 7.5.1); nothing with MSI-X"
  (declare (type nvme o))
  (let ((c (nvme-cfg o)))
    (if (msix-enabled-p o)
        (setf (aref c 1) (logand (aref c 1) (wrap 32 (lognot +sts-is+))))
        (let ((is 0))
          (declare (type u32 is))
          (dotimes (q +nvme-queues+)
            (when (and (logbitp q (nvme-cqs o)) (= (aref (nvme-cq-ien o) q) 1)
                       (/= (aref (nvme-cq-head o) q) (aref (nvme-cq-tail o) q)))
              (setq is (logior is (ash 1 (aref (nvme-cq-iv o) q))))))
          (setq is (logand is (wrap 32 (lognot (nvme-intm o)))))
          (setf (aref c 1) (if (logbitp 0 is)
                               (logior (aref c 1) +sts-is+)
                               (logand (aref c 1) (wrap 32 (lognot +sts-is+)))))
          (setf (dev-irq o) (if (and (logbitp 0 is) (not (logbitp 10 (aref c 1)))
                                     (= (ldb (byte 2 0) (aref c 17)) 0))
                                1 0)))))
  nil)

(defun msix-table-write (o off v mask)
  "the MSI-X table's word at OFF written: the address dword aligned, of Vector Control only the Mask bit"
  (declare (type nvme o) (type u32 off v mask))
  (let ((k (logand off 15)) (m (dev-merge (breg o off) v mask)))
    (declare (type u32 k m))
    (setf (breg o off) (cond ((= k 0) (logand m #xFFFFFFFC)) ((= k 12) (logand m 1)) (t m)))
    (when (= k 12) (msix-retry o)))
  nil)

(defun nvme-line (o)
  "INTA#: 1 while asserted; 0 with MSI-X enabled"
  (declare (type nvme o))
  (if (msix-enabled-p o) 0 (dev-irq o)))

(defun nvme-take (o)
  "the MSI-X messages sent since the last take, a bit a vector, taken"
  (declare (type nvme o))
  (if (msix-enabled-p o)
      (let ((v (dev-irq o))) (declare (type u32 v)) (setf (dev-irq o) 0) v)
      0))

(defun nvme-msix-address (o v)
  "vector V's Message Address, 64 bits"
  (declare (type nvme o) (type u32 v))
  (let ((e (+ +r-msix+ (* 16 (min v (- +nvme-vectors+ 1))))))
    (declare (type u32 e))
    (logior (breg o e) (ash (breg o (+ e 4)) 32))))

(defun nvme-msix-data (o v)
  "vector V's Message Data"
  (declare (type nvme o) (type u32 v))
  (breg o (+ +r-msix+ (* 16 (min v (- +nvme-vectors+ 1))) 8)))
