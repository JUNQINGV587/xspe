;;;; tsec.lisp - Tegra's TSEC: a Falcon microcontroller's host interface, its DMA into IMEM and DMEM, its mailboxes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As [HEKATE] bdk/sec/tsec.c and tsec_t210.h drive it (the T210 TRM "TSEC",
;;;; not read here: *unverified* beyond that use). Registers by byte:
;;;;
;;;;   1010h IRQMSET, 101Ch IRQDEST: kept
;;;;   1040h MAILBOX0, 1044h MAILBOX1: words the host and the Falcon share
;;;;   1048h ITFEN: kept
;;;;   1100h CPUCTL: STARTCPU (1) starts the Falcon at BOOTVEC; HALTED (4)
;;;;   1104h BOOTVEC
;;;;   1110h DMATRFBASE (the external base, in 256-byte units), 1114h
;;;;   DMATRFMOFFS (the offset in IMEM or DMEM), 111Ch DMATRFFBOFFS (the
;;;;   offset from the base), 1118h DMATRFCMD: IMEM (4) or DMEM, the size
;;;;   (10:8, 6: 256 bytes); writing it moves the bytes; IDLE (1) reads 1
;;;;
;;;; The DMA is described: IMEM (32 KiB) and DMEM (16 KiB) receive what it
;;;; moves (the sizes *unverified*). The Falcon itself is not: its ISA is
;;;; not in src/isa, and the firmware it runs is signed and needs keys the
;;;; model does not have. STARTCPU is refused (said once): the Falcon halts
;;;; at once (CPUCTL HALTED) and leaves the mailboxes as they were, so a
;;;; driver that waits for a mailbox times out, as on a TSEC that fails.

(in-package :dev.tegra)

(defstruct (tegra-tsec (:include dev) (:conc-name ttsec-))
  (imem (make-array #x8000 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32768)))
  (dmem (make-array #x4000 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (16384))))

(defmacro ttsec-r (t0 off) `(dev-reg ,t0 ,off))

(defun ttsec-dma (ts)
  "DMATRFCMD's transfer: from DMATRFBASE * 256 + DMATRFFBOFFS to IMEM or DMEM at DMATRFMOFFS"
  (declare (type tegra-tsec ts))
  (let* ((cmd (ttsec-r ts #x1118)) (n (ash 4 (ldb (byte 3 8) cmd)))
         (src (+ (* 256 (ttsec-r ts #x1110)) (ttsec-r ts #x111C))) (dst (ttsec-r ts #x1114)))
    (if (logbitp 4 cmd)
        (dotimes (i n) (setf (aref (ttsec-imem ts) (logand (+ dst i) #x7FFF)) (dev-dma-read8 (+ src i))))
        (dotimes (i n) (setf (aref (ttsec-dmem ts) (logand (+ dst i) #x3FFF)) (dev-dma-read8 (+ src i))))))
  nil)

(defun ttsec-read (ts off)
  (declare (type tegra-tsec ts) (type u32 off))
  (cond ((= off #x1118) (logior (ttsec-r ts off) 2))
        (t (dev-read ts off))))

(defun ttsec-write (ts off v mask)
  (declare (type tegra-tsec ts) (type u32 off v mask))
  (dev-store ts off v mask)
  (cond ((= off #x1118) (ttsec-dma ts))
        ((and (= off #x1100) (logbitp 1 (ttsec-r ts off)))
         (dev-refuse ts 0 "tegra tsec: the Falcon is not described (no ISA, signed firmware): it halts at once")
         (setf (ttsec-r ts off) #x10)))
  nil)
