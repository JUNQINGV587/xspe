;;;; gpustub.lisp - stubs of the DS GPU's interface (the ndsgpu branch's files define them): each counts its calls and says once that it is not described yet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The names are the DS port's brief's: the board sends the display's, the 2D
;;;; engines', the capture's, the brightness' and the 3D engine's registers
;;;; (04000000h-0400006Fh but DISPSTAT and VCOUNT, 04001000h-0400106Fh,
;;;; POWCNT1 at 04000304h, 04000320h-040006A3h with the geometry FIFO and the
;;;; command ports) to NDS-GPU-IO-READ and NDS-GPU-IO-WRITE, calls
;;;; NDS-GPU-LINE at each line's horizontal blank (0-262) and NDS-GPU-VBLANK at
;;;; line 192, and asks NDS-GX-FIFO-WANTS-DMA for a DMA channel of the start
;;;; mode "geometry FIFO". Until the GPU is in the tree, these keep the machine
;;;; building and running: the registers read 0, and the geometry FIFO takes
;;;; what it is sent, as [SCARLETNX-NDS]'s geometry engine takes commands as
;;;; they come. This file goes when ndsgpu's files come in.

(in-package :sys.nds)

(declaim (type u64 *gpu-stub-reads* *gpu-stub-writes* *gpu-stub-lines* *gpu-stub-vblanks*))
(defparameter *gpu-stub-reads* 0)
(defparameter *gpu-stub-writes* 0)
(defparameter *gpu-stub-lines* 0)
(defparameter *gpu-stub-vblanks* 0)

(defun gpu-stub-say ()
  (when (once 40)
    (say 0 "nds: the GPU (the 2D engines, the 3D engine, the display) is not described yet: its registers read 0"))
  nil)

(defun nds-gpu-io-read (width addr)
  "WIDTH bits of the GPU's register at ADDR"
  (declare (type u8 width) (type u32 addr) (ignore width addr))
  (setq *gpu-stub-reads* (+ *gpu-stub-reads* 1))
  (gpu-stub-say)
  0)

(defun nds-gpu-io-write (width addr value)
  "WIDTH bits of VALUE to the GPU's register at ADDR"
  (declare (type u8 width) (type u32 addr value) (ignore width addr value))
  (setq *gpu-stub-writes* (+ *gpu-stub-writes* 1))
  (gpu-stub-say)
  nil)

(defun nds-gpu-line (line)
  "line LINE's horizontal blank begins"
  (declare (type u32 line) (ignore line))
  (setq *gpu-stub-lines* (+ *gpu-stub-lines* 1))
  nil)

(defun nds-gpu-vblank ()
  "line 192 begins: the frame is whole"
  (setq *gpu-stub-vblanks* (+ *gpu-stub-vblanks* 1))
  nil)

(defun nds-gx-fifo-wants-dma ()
  "1 while the geometry FIFO takes a DMA channel's words, else 0"
  1)

(defun gpu-say-summary ()
  (say 1 "nds: GPU stub: register reads " (udec *gpu-stub-reads*) ", writes " (udec *gpu-stub-writes*)
       ", lines " (udec *gpu-stub-lines*) ", vblanks " (udec *gpu-stub-vblanks*))
  nil)
