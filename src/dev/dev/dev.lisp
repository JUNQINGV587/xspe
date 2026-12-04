;;;; dev.lisp - the baseline device: a register file of 32-bit words behind a bus, its interrupt lines, its DMA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every device of src/dev derives from DEV, by DEFSTRUCT's :INCLUDE: a
;;;; family (an SD host controller, an I2C controller, a GPIO block) includes
;;;; it, and a part of a family (Tegra's SDMMC, a MAX77620) includes the
;;;; family. What the baseline describes is what every memory-mapped device
;;;; has:
;;;;
;;;;   * a register file: +DEV-WORDS+ words of 32 bits, at byte offsets from
;;;;     the device's window (16 KiB: the largest window of the devices
;;;;     modelled so far, Tegra's DC with its window registers at word
;;;;     800h and its TSEC at byte 1118h). A register with no behaviour of
;;;;     its own reads what was last written (DEV-READ, DEV-STORE);
;;;;   * accesses of 8, 16 or 32 bits: the machine's bus makes each an
;;;;     aligned word and a mask of the byte lanes it touches
;;;;     (DEV-LANE-MASK, little-endian: lane 0 is bits 7:0); a write merges
;;;;     the lanes (DEV-MERGE), a read gives the whole word, from which the
;;;;     bus takes its lanes (DEV-LANE-VALUE);
;;;;   * write-one-to-clear status registers (DEV-W1C);
;;;;   * interrupt lines, a bit each (DEV-IRQ): the device sets and clears
;;;;     them, the machine routes them to its interrupt controller;
;;;;   * DMA into the machine's physical memory, which is the core's wide
;;;;     space at the physical address, little-endian (DEV-DMA-*): a machine
;;;;     with devices places its RAM there;
;;;;   * what it cannot do yet, refused once per reason and named
;;;;     (DEV-REFUSE): a bit of DEV-REFUSED for each.
;;;;
;;;; A device's own read and write functions take the word's byte offset;
;;;; they describe the registers that do something and leave the others to
;;;; the baseline. The bus calls them by name for each window (the machine's
;;;; memory map): there is no dispatch on a device's type at run time.
;;;; An operation that a register starts (a transfer, a calculation)
;;;; completes in the access that starts it unless the device describes its
;;;; time: a driver that polls a busy bit then reads it clear at once, which
;;;; is a state the hardware also passes through.

(in-package :dev)

(defconstant +dev-words+ 4096)

(defstruct (dev (:conc-name dev-))
  (regs (make-array +dev-words+ :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4096)))
  (irq 0 :type (unsigned-byte 32))        ; the interrupt lines it drives, a bit each
  (refused 0 :type (unsigned-byte 32)))   ; the reasons already said, a bit each

(defmacro dev-reg (d off)
  "the register word at byte offset OFF of device D (a place)"
  `(aref (dev-regs ,d) (logand (ash ,off -2) (- +dev-words+ 1))))

(defmacro dev-merge (old v mask)
  "word OLD with the byte lanes MASK selects taken from V"
  `(wrap 32 (logior (logand ,old (lognot ,mask)) (logand ,v ,mask))))

(defun dev-read (d off)
  "the plain register: what was last written"
  (declare (type dev d) (type u32 off))
  (dev-reg d off))

(defun dev-store (d off v mask)
  "the plain register: the lanes MASK selects of V written"
  (declare (type dev d) (type u32 off v mask))
  (setf (dev-reg d off) (dev-merge (dev-reg d off) v mask))
  nil)

(defun dev-write (d off v mask)
  "the baseline's write: DEV-STORE"
  (declare (type dev d) (type u32 off v mask))
  (dev-store d off v mask))

(defun dev-w1c (d off v mask)
  "a write-one-to-clear register: the bits written 1 in the lanes MASK selects are cleared"
  (declare (type dev d) (type u32 off v mask))
  (setf (dev-reg d off) (logand (dev-reg d off) (wrap 32 (lognot (logand v mask)))))
  nil)

(defun dev-set-bits (d off bits)
  (declare (type dev d) (type u32 off bits))
  (setf (dev-reg d off) (logior (dev-reg d off) bits))
  nil)

(defun dev-clear-bits (d off bits)
  (declare (type dev d) (type u32 off bits))
  (setf (dev-reg d off) (logand (dev-reg d off) (wrap 32 (lognot bits))))
  nil)

(defun dev-reset (d)
  "every register 0, no interrupt line up"
  (declare (type dev d))
  (dotimes (i +dev-words+) (setf (aref (dev-regs d) i) 0))
  (setf (dev-irq d) 0)
  nil)

(defmacro dev-refuse (d bit &rest items)
  "say ITEMS (as SAY takes them) the first time device D refuses reason BIT"
  `(unless (logbitp ,bit (dev-refused ,d))
     (setf (dev-refused ,d) (logior (dev-refused ,d) (ash 1 ,bit)))
     (say 0 ,@items)))

;;; ---- byte lanes ------------------------------------------------------------------------

(defun dev-lane-mask (addr size)
  "the byte lanes of the aligned word that an access of SIZE bytes (1, 2, 4) at ADDR touches"
  (declare (type u64 addr) (type u32 size))
  (wrap 32 (ash (if (= size 4) #xFFFFFFFF (if (= size 2) #xFFFF #xFF)) (* 8 (logand addr 3)))))

(defun dev-lane-shift (addr)
  (declare (type u64 addr))
  (* 8 (logand addr 3)))

(defun dev-lane-value (word addr size)
  "the SIZE bytes at ADDR out of the aligned WORD read there"
  (declare (type u32 word size) (type u64 addr))
  (logand (ash word (- (dev-lane-shift addr))) (if (= size 4) #xFFFFFFFF (if (= size 2) #xFFFF #xFF))))

(defun dev-bswap32 (x)
  (declare (type u32 x))
  (logior (ash (ldb (byte 8 0) x) 24) (ash (ldb (byte 8 8) x) 16) (ash (ldb (byte 8 16) x) 8) (ldb (byte 8 24) x)))

;;; ---- DMA ---------------------------------------------------------------------------------
;;; Physical memory is the wide space at the physical address, little-endian.

(defmacro dev-dma-read8 (pa) `(wmem-read 8 ,pa :le))
(defmacro dev-dma-read32 (pa) `(wmem-read 32 ,pa :le))
(defmacro dev-dma-write8 (pa v) `(wmem-write 8 ,pa ,v :le))
(defmacro dev-dma-write32 (pa v) `(wmem-write 32 ,pa ,v :le))

(defun dev-dma-to-flat (pa ea n)
  "N bytes of physical memory at PA copied to the flat space at EA"
  (declare (type u64 pa) (type u32 ea n))
  (dotimes (i n) (mem-write 8 (+ ea i) (dev-dma-read8 (+ pa i))))
  nil)

(defun dev-dma-from-flat (pa ea n)
  "N bytes of the flat space at EA copied to physical memory at PA"
  (declare (type u64 pa) (type u32 ea n))
  (dotimes (i n) (dev-dma-write8 (+ pa i) (mem-read 8 (+ ea i))))
  nil)
