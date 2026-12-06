;;;; bios7.lisp - the HLE BIOS7: the ARM7's interrupt entry and software interrupts, for an ARM7 that runs its program.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; No BIOS7 image is read: as the ARM9's (bios.lisp), the BIOS is the
;;;; machine's. The ARM7 (arm7cpu.lisp) takes its exceptions to the vectors
;;;; at 0 and gives every pc below 4000h to BIOS7-CALL, while *CPU* is its
;;;; state and the board's interrupt controller its own (src/sys/gbads):
;;;;
;;;; - 18h, the IRQ vector: src/sys/gbads/bios.lisp's stub with the ARM7's
;;;;   places, the handler the game left at 0380FFFCh, R0 04000000h, the
;;;;   return 138h (GBATEK "DS BIOS Functions" *(unverified)*).
;;;; - 08h, the SWI vector: the call's number from the instruction, as the
;;;;   ARM9's. Halt (06h) and CustomHalt (1Fh, R2 HALTCNT's value) halt the
;;;;   ARM7 until IE AND IF; IntrWait (04h) and VBlankIntrWait (05h) wait as
;;;;   the ARM9's do, with the flags the handler keeps at 0380FFF8h, their
;;;;   loop at 348h, the return at 170h; WaitByLoop (03h) waits 4 bus cycles a
;;;;   loop *(unverified)*. Div (09h), CpuSet (0Bh), CpuFastSet (0Ch), Sqrt
;;;;   (0Dh), BitUnPack (10h), the decompressors (11h-15h) are the board's
;;;;   (src/sys/gbads/bios.lisp), GetCRC16 (0Eh) the ARM9's (BIOS-CRC16),
;;;;   IsDebugger (0Fh) 0, SoundBias (08h) SOUNDBIAS at once (0 or 200h).
;;;;   SoftReset, Sleep, the sound tables (1Ah-1Ch), GetBootProcs and the
;;;;   numbers the BIOS7 does not have are said once each and return.

(in-package :sys.nds)

(defconstant +bios7-irq-return+ #x0138)
(defconstant +bios7-swi-return+ #x0170)
(defconstant +bios7-intr-wait+ #x0348)

(defun bios-crc16 (crc at n)
  "GetCRC16: the CRC-16 (polynomial A001h, reflected) from CRC over the N bytes at AT"
  (declare (type u32 crc at n))
  (let ((c (logand crc #xFFFF)))
    (declare (type u32 c))
    (dotimes (i n)
      (setq c (logxor c (cr8 (wrap 32 (+ at i)))))
      (dotimes (b 8) (setq c (if (logbitp 0 c) (logxor (ash c -1) #xA001) (ash c -1)))))
    c))

(defun bios7-swi (number)
  "the ARM7's call NUMBER, on its registers -> 1 when it waits (its frames made), else 0"
  (declare (type u32 number))
  (setq *bios-calls* (+ *bios-calls* 1))
  (case number
    (#x03 (setq *arm7-cycles* (+ *arm7-cycles* (* 4 (gr 0)))) 0)
    ((#x04 #x05)
     (when (= number 5) (setf (gr 0) 1 (gr 1) 1))
     (let ((discard (/= (gr 0) 0)))
       (bios-wait-enter)
       (setf (arm-pc *arm7*) +bios7-intr-wait+)
       (setq *arm7-halted* 1)
       (when discard (intr-check))
       (setq *ime* 1))
     1)
    (#x06 (setq *arm7-halted* 1) 0)
    (#x08 (spu-write 16 #x04000504 (if (= (gr 0) 0) 0 #x200)) 0)
    (#x09 (bios-div (sext 32 (gr 0)) (sext 32 (gr 1))) 0)
    (#x0B (bios-cpu-set (gr 0) (gr 1) (gr 2) 0) 0)
    (#x0C (bios-cpu-set (gr 0) (gr 1) (gr 2) 1) 0)
    (#x0D (setf (gr 0) (bios-sqrt (gr 0))) 0)
    (#x0E (setf (gr 0) (bios-crc16 (gr 0) (gr 1) (gr 2))) 0)
    (#x0F (setf (gr 0) 0) 0)
    (#x10 (bios-bit-unpack (gr 0) (gr 1) (gr 2)) 0)
    (#x11 (bios-lz77 (gr 0) (gr 1) 0) 0)
    (#x12 (bios-lz77 (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x13 (bios-huffman (gr 0) (gr 1)) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x14 (bios-run-length (gr 0) (gr 1) 0) 0)
    (#x15 (bios-run-length (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x1F (when (= (ldb (byte 2 6) (gr 2)) 2) (setq *arm7-halted* 1)) 0)
    (t (setq *bios-unknown* (+ *bios-unknown* 1) *bios-unknown-last* number)
       (when (once (+ 24 (logand number 15)))
         (say 0 "bios7: SWI " (hex number 2) " is not described: it returns at once, the registers as they were"))
       0)))

(defun bios7-call (pc)
  (declare (type u32 pc))
  (case pc
    (#x18 (bios-irq-enter) t)
    (#x138 (bios-irq-return) t)                ; +BIOS7-IRQ-RETURN+
    (#x08
     (let* ((back (gr 14)) (thumb (logbitp 5 (cpu-spsr)))
            (number (if thumb (logand (cr16 (- back 2)) #xFF) (ldb (byte 8 16) (cr32 (- back 4))))))
       (declare (type u32 back number))
       (when (= (bios7-swi number) 0)
         (cpu-cpsr-set (cpu-spsr))
         (setf (arm-pc *arm7*) back)))
     t)
    (#x348                                     ; +BIOS7-INTR-WAIT+
     (if (/= (intr-check) 0) (bios-wait-return) (setq *arm7-halted* 1))
     t)
    (#x170 (bios-wait-return) t)               ; +BIOS7-SWI-RETURN+
    (t nil)))
