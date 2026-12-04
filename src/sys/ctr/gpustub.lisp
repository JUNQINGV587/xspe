;;;; gpustub.lisp - stand-ins of the PICA200's functions, until the pica branch's own: counted, said once.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 3DS's GPU (its registers, the GX commands GSP runs, the LCDs'
;;;; frame buffers) is the pica branch's guest (src/gpu/pica). The machine
;;;; calls it through five functions, agreed between the branches:
;;;;
;;;;   (ctr-gpu-io-read addr) / (ctr-gpu-io-write addr value): a GPU register,
;;;;     physical #x1EF00000-#x1EF01FFF (GSP's WriteHWRegs and ReadHWRegs);
;;;;   (ctr-gx-run cmd): the GX command of 8 words at the guest address CMD
;;;;     (id in the first word's low byte: 1 ProcessCommandList, 2
;;;;     MemoryFill, 3 DisplayTransfer, 4 TextureCopy, 5 FlushCacheRegions;
;;;;     0 RequestDma is the machine's own) -> a mask of the GSP interrupts it
;;;;     raises when done (bit 0 PSC0, 1 PSC1, 2 VBlankTop, 3 VBlankBottom, 4
;;;;     PPF, 5 P3D, 6 DMA);
;;;;   (ctr-lcd-set-fb screen left right stride format): a screen's (0 top, 1
;;;;     bottom) frame buffers, physical addresses;
;;;;   (ctr-gpu-take-irq): after GSP's register writes -> the mask of the GSP
;;;;     interrupts the GPU raised since the last call (a memory fill or a
;;;;     transfer started by register);
;;;;   (ctr-gpu-vblank): once a frame;
;;;;   (gpu-say-summary): the run's last lines.
;;;;
;;;; Here none draws. A GX command is not run, and answers the interrupts the
;;;; console raises at its end [SCARLETNX src/3ds/services/gsp.c] so that a
;;;; program waiting for them goes on: P3D for a command list, PSC0 and PSC1
;;;; for a fill (each half that has an address), PPF for a transfer or a copy,
;;;; none for a flush. The pica branch's file replaces this one in the build
;;;; (machine.cmake).

(in-package :sys.ctr)

(declaim (type u32 *gpu-io-writes* *gpu-io-reads* *gx-runs* *fb-sets* *gpu-said*))
(defparameter *gpu-io-writes* 0)
(defparameter *gpu-io-reads* 0)
(defparameter *gx-runs* 0)
(defparameter *fb-sets* 0)
(defparameter *gpu-said* 0)

(defun gpu-say-once ()
  (when (= *gpu-said* 0)
    (setq *gpu-said* 1)
    (say 0 "ctr: the PICA200 is not described yet (src/sys/ctr/gpustub.lisp): GPU registers, GX commands and"
         " frame buffers are counted, nothing is drawn")))

(defun ctr-gpu-io-read (addr)
  (declare (type u32 addr) (ignore addr))
  (gpu-say-once)
  (setq *gpu-io-reads* (+ *gpu-io-reads* 1))
  0)

(defun ctr-gpu-io-write (addr value)
  (declare (type u32 addr value) (ignore addr value))
  (gpu-say-once)
  (setq *gpu-io-writes* (+ *gpu-io-writes* 1))
  nil)

(defun ctr-gx-run (cmd)
  (declare (type u32 cmd))
  (gpu-say-once)
  (setq *gx-runs* (+ *gx-runs* 1))
  (case (logand (rd32 cmd) #xFF)
    (1 #x20)
    (2 (logior (if (= (rd32 (+ cmd 4)) 0) 0 1) (if (= (rd32 (+ cmd 16)) 0) 0 2)))
    ((3 4) #x10)
    (t 0)))

(defun ctr-lcd-set-fb (screen left right stride format)
  (declare (type u32 screen left right stride format) (ignore screen left right stride format))
  (setq *fb-sets* (+ *fb-sets* 1))
  nil)

(defun ctr-gpu-take-irq ()
  0)

(defun ctr-gpu-vblank ()
  nil)

(defun gpu-say-summary ()
  (say 0 "run: gpu (stub) register writes " (udec *gpu-io-writes*) ", reads " (udec *gpu-io-reads*)
       ", GX commands " (udec *gx-runs*) ", frame buffers set " (udec *fb-sets*)))
