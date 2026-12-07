;;;; bus.lisp - the Xbox's bus: RAM, the NV2A's register blocks, the APU's, by address.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine owns the bus (the contract of src/isa/nv2a/README.md, on
;;;; branch nv2a): an access of the CPU at an address goes to RAM (either
;;;; view, params.lisp), to the NV2A's MMIO BAR at FD000000h (16 MiB), to
;;;; the APU's at FE800000h, or to nothing.
;;;;
;;;;   (bus-read a size) -> the value     SIZE 1, 2 or 4 bytes, little-endian
;;;;   (bus-write a size v)
;;;;   (gpu-mmio-read off size) -> u32    the NV2A's: OFF from the BAR's base
;;;;   (gpu-mmio-write off size v)
;;;;
;;;; GPU-MMIO-READ and GPU-MMIO-WRITE are notinline: until the NV2A's area
;;;; (src/isa/nv2a) is in the build, they count each access by the register
;;;; block it falls in, name each block one time, and read 0; a build with
;;;; it defines them again with nv2a-mmio-read and nv2a-mmio-write. The
;;;; blocks and their offsets are [XEMU-XBOX]'s (hw/xbox/nv2a/nv2a.c, its
;;;; table of blocks). The APU's accesses are counted and read 0: no APU is
;;;; described yet.
;;;;
;;;; The IA-32 guest reaches the bus through src/isa/i386/bus.lisp (the
;;;; i386-bus switch, which machine.cmake sets): the CPU's fetches, loads
;;;; and stores are I386-BUS-READ8 .. I386-BUS-WRITE64, defined again at
;;;; the end of this file with BUS-READ and BUS-WRITE (an access of 8 bytes
;;;; is two of 4, low first).

(in-package :sys.xbox)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; the NV2A's register blocks: name, offset, size ([XEMU-XBOX] nv2a.c); PRAMIN is the instance memory
  (defparameter *nv2a-blocks*
    '(("PMC" #x000000 #x1000) ("PBUS" #x001000 #x1000) ("PFIFO" #x002000 #x2000) ("PRMA" #x007000 #x1000)
      ("PVIDEO" #x008000 #x1000) ("PTIMER" #x009000 #x1000) ("PCOUNTER" #x00A000 #x1000) ("PVPE" #x00B000 #x1000)
      ("PTV" #x00D000 #x1000) ("PRMVIO" #x0C0000 #x1000) ("PFB" #x100000 #x1000) ("PSTRAPS" #x101000 #x1000)
      ("PGRAPH" #x400000 #x2000) ("PCRTC" #x600000 #x1000) ("PRMCIO" #x601000 #x1000) ("PRAMDAC" #x680000 #x1000)
      ("PRMDIO" #x681000 #x1000) ("PRAMIN" #x700000 #x100000) ("USER" #x800000 #x800000))))

(defconstant +gpu-blocks+ 20)        ; the blocks above, and one for an offset in none of them

(declaim (type (simple-array u64 (20)) *gpu-reads* *gpu-writes*)
         (type (simple-array u8 (20)) *gpu-said*)
         (type u64 *apu-reads* *apu-writes* *bus-none*))
(defparameter *gpu-reads* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *gpu-writes* (make-array 20 :element-type 'u64 :initial-element 0))
(defparameter *gpu-said* (make-array 20 :element-type 'u8 :initial-element 0))
(defparameter *apu-reads* 0)
(defparameter *apu-writes* 0)
(defparameter *bus-none* 0)

;; (gpu-block off) -> the block's index; (say-gpu-block i) its name
(defmacro define-gpu-blocks ()
  `(progn
     (defun gpu-block (off)
       (declare (type u32 off))
       (cond ,@(loop for (nil at size) in *nv2a-blocks* for i from 0
                     collect `((and (>= off ,at) (< off ,(+ at size))) ,i))
             (t ,(length *nv2a-blocks*))))
     (defun say-gpu-block (i)
       (declare (type u32 i))
       (case i
         ,@(loop for (name) in *nv2a-blocks* for i from 0 collect `(,i (host-write-string ,name)))
         (otherwise (host-write-string "(no block)")))
       nil)))
(define-gpu-blocks)

(defun gpu-count (off write)
  (declare (type u32 off) (type u8 write))
  (let ((b (gpu-block off)))
    (declare (type u32 b))
    (if (= write 1)
        (setf (aref *gpu-writes* b) (+ (aref *gpu-writes* b) 1))
        (setf (aref *gpu-reads* b) (+ (aref *gpu-reads* b) 1)))
    (when (= (aref *gpu-said* b) 0)
      (setf (aref *gpu-said* b) 1)
      (host-write-string "bus: the NV2A's block ") (say-gpu-block b)
      (say 0 " is not described (no src/isa/nv2a in the build): reads 0, writes are counted; first at "
           (hex off 6))))
  nil)

(declaim (notinline gpu-mmio-read gpu-mmio-write))
(defun gpu-mmio-read (off size)
  "a read of the NV2A's BAR at OFF, SIZE bytes: counted, 0"
  (declare (type u32 off size) (ignorable size))
  (gpu-count off 0)
  0)
(defun gpu-mmio-write (off size v)
  "a write of the NV2A's BAR at OFF: counted"
  (declare (type u32 off size v) (ignorable size v))
  (gpu-count off 1)
  nil)

(declaim (notinline bus-none))
(defun bus-none (a write)
  "an access at A that no device has (WRITE 1: a store): counted; the first said at --log 1, each at
   --log 2. cpu.lisp defines it again with the instruction's address"
  (declare (type u32 a) (type u8 write) (ignorable write))
  (setq *bus-none* (+ *bus-none* 1))
  (when (or (= *bus-none* 1) (>= *fmt-verbose* 2))
    (say 1 "bus: an access at " (hex a 8) " reaches no RAM and no device"))
  nil)

(defun bus-read (a size)
  "the SIZE bytes (1, 2 or 4) at guest address A, little-endian"
  (declare (type u32 a size))
  (cond ((or (< a +ram-size+) (and (>= a +ram-mirror+) (< a (+ +ram-mirror+ +ram-size+))))
         (case size (1 (rd8 a)) (2 (rd16 a)) (otherwise (rd32 a))))
        ((and (>= a +nv2a-base+) (< a (+ +nv2a-base+ +nv2a-size+))) (gpu-mmio-read (- a +nv2a-base+) size))
        ((and (>= a +apu-base+) (< a (+ +apu-base+ +apu-size+))) (setq *apu-reads* (+ *apu-reads* 1)) 0)
        (t (bus-none a 0) 0)))

(defun bus-write (a size v)
  (declare (type u32 a size v))
  (cond ((or (< a +ram-size+) (and (>= a +ram-mirror+) (< a (+ +ram-mirror+ +ram-size+))))
         (case size (1 (wr8 a v)) (2 (wr16 a v)) (otherwise (wr32 a v))))
        ((and (>= a +nv2a-base+) (< a (+ +nv2a-base+ +nv2a-size+))) (gpu-mmio-write (- a +nv2a-base+) size v))
        ((and (>= a +apu-base+) (< a (+ +apu-base+ +apu-size+))) (setq *apu-writes* (+ *apu-writes* 1)))
        (t (bus-none a 1)))
  nil)

(defun bus-say-summary ()
  (dotimes (i +gpu-blocks+)
    (unless (= (+ (aref *gpu-reads* i) (aref *gpu-writes* i)) 0)
      (host-write-string "run: NV2A ") (say-gpu-block i)
      (say 0 " reads " (udec (aref *gpu-reads* i)) ", writes " (udec (aref *gpu-writes* i)))))
  (unless (= (+ *apu-reads* *apu-writes* *bus-none*) 0)
    (say 0 "run: APU reads " (udec *apu-reads*) ", writes " (udec *apu-writes*) "; accesses of nothing "
         (udec *bus-none*)))
  nil)

;; the IA-32 guest's accesses (src/isa/i386/bus.lisp): this machine's map
(defun i386-bus-read8 (a) (declare (type u32 a)) (bus-read a 1))
(defun i386-bus-read16 (a) (declare (type u32 a)) (bus-read a 2))
(defun i386-bus-read32 (a) (declare (type u32 a)) (bus-read a 4))
(defun i386-bus-read64 (a)
  (declare (type u32 a))
  (logior (bus-read a 4) (ash (bus-read (wrap 32 (+ a 4)) 4) 32)))
(defun i386-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (bus-write a 1 v))
(defun i386-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (bus-write a 2 v))
(defun i386-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (bus-write a 4 v))
(defun i386-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (bus-write a 4 (wrap 32 v))
  (bus-write (wrap 32 (+ a 4)) 4 (bit-field v 32 32)))
