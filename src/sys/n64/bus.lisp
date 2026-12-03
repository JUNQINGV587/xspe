;;;; bus.lisp - the N64's physical memory map: RDRAM, the RCP's devices, the cartridge, the PIF; the CPU's and RSP's accesses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/memory/bus.c, include/aether64/bus.h and
;;;; src/cpu/r4300.c (the cartridge bus's narrow loads, the ebus test
;;;; mode's reads) ([N64BREW] "Memory map"). Physical addresses:
;;;;
;;;;   0000_0000h  RDRAM (4 or 8 MiB; past it, up to 03EF_FFFFh, reads 0)
;;;;   03F0_0000h  the RDRAM chips' registers (rdram.lisp)
;;;;   0400_0000h  SP DMEM, IMEM, mirrored to 0403_FFFFh; 0404_0000h the SP
;;;;               registers, 0408_0000h SP_PC (sp.lisp)
;;;;   0410_0000h  the DP's command registers, 0420_0000h its span
;;;;               registers (dp.lisp)
;;;;   0430_0000h  MI, 0440_0000h VI, 0450_0000h AI, 0460_0000h PI,
;;;;               0470_0000h RI, 0480_0000h SI: 1 MiB windows, mirrored
;;;;   0500_0000h  the cartridge: domain 2 address 1 (64DD registers),
;;;;               0600_0000h domain 1 address 1 (64DD IPL), 0800_0000h
;;;;               domain 2 address 2 (SRAM, FlashRAM), 1000_0000h domain
;;;;               1 address 2 (the ROM) (pi.lisp)
;;;;   1FC0_0000h  the PIF's ROM and, at 1FC0_07C0h, its RAM (pif.lisp)
;;;;   1FD0_0000h  the cartridge: domain 1 address 3
;;;;
;;;; Anything else reads 0; writes there are dropped. The RCP's side is word
;;;; oriented: a device sees an aligned 32-bit word and, for a write, the
;;;; mask of the bytes written (a narrower store is a word with its lanes,
;;;; big-endian: byte 0 is the most significant). RDRAM is read and written
;;;; directly in the core's guest memory (big-endian, at the physical
;;;; address). The cartridge bus is 16 bits wide and the PI fetches two
;;;; halfwords from the even address it is given: a byte or halfword load
;;;; at offset 2 or 3 of a word returns data of the next halfword pair.
;;;;
;;;; The functions of src/isa/mips/bus.lisp are defined again here: every
;;;; load, store and fetch of the VR4300 comes here with a PHYSICAL address
;;;; (the model translates, the contract in README.md), and the value as
;;;; the CPU sees it. The RSP reaches DMEM and IMEM directly; its COP0 is
;;;; the SP and DP registers (RSP-COP0-READ, -WRITE).
;;;;
;;;; LLE only: the hidden ninth bits a CPU write drives, and the ebus test
;;;; mode's reads of them (MI_MODE bit 8): only the boot ROM and test
;;;; programs use them.

(in-package :sys.n64)

;;; ---- the RCP's side: words with a byte mask ------------------------------------------------------

(defun bus-read32 (p)
  "the word at physical P (aligned)"
  (declare (type u32 p))
  (if (< p #x03F00000)
      (if (< p *rdram-size*) (mem-read 32 p) 0)
      (case (ash p -20)
        (#x3F (rdram-reg-read p))
        (#x40 (if (< p #x04040000) (sp-mem-read p) (sp-reg-read p)))
        (#x41 (dp-reg-read p))
        (#x42 (dp-span-read p))
        (#x43 (mi-read p))
        (#x44 (vi-read p))
        (#x45 (ai-read p))
        (#x46 (pi-read p))
        (#x47 (ri-read p))
        (#x48 (si-read p))
        (t (cond ((and (>= p +pif-rom+) (< p (+ +pif-rom+ #x800))) (pif-read p))
                 ((>= p #x05000000) (pi-cart-read p))
                 (t 0))))))

(defun bus-write32 (p v mask)
  "the bytes MASK selects of word V to physical P (aligned)"
  (declare (type u32 p v mask))
  (if (< p #x03F00000)
      (when (< p *rdram-size*)
        (mem-write 32 p (if (= mask #xFFFFFFFF) v (logior (logand (mem-read 32 p) (lognot mask)) (logand v mask)))))
      (case (ash p -20)
        (#x3F (rdram-reg-write p v mask))
        (#x40 (if (< p #x04040000) (sp-mem-write p v mask) (sp-reg-write p v)))
        (#x41 (dp-reg-write p v))
        (#x42 (dp-span-write p v))
        (#x43 (mi-write p v))
        (#x44 (vi-write p v mask))
        (#x45 (ai-write p v))
        (#x46 (pi-write p v))
        (#x47 (ri-write p v mask))
        (#x48 (si-write p v))
        (t (cond ((and (>= p +pif-rom+) (< p (+ +pif-rom+ #x800))) (pif-write p v mask))
                 ((>= p #x05000000) (pi-cart-write p v mask))
                 (t nil)))))
  nil)

;;; ---- the CPU's accesses ----------------------------------------------------------------------------

(defmacro on-cart-bus-p (p) `(and (>= ,p #x05000000) (< ,p +pif-rom+)))

(defmacro ebus-test-p (p)
  "MI_MODE's ebus test mode on, and P in RDRAM: a read answers with the hidden bits"
  `(build-case (:hle nil) (t (and (logbitp 8 *mi-mode*) (< ,p *rdram-size*)))))

(defun ebus-read (p size)
  "the hidden bits as a SIZE-byte read at P sees them in the ebus test mode"
  (declare (type u32 p size))
  (let ((bits (rdp-hidden-read32 *rdp* p)))
    (cond ((= size 4) bits)
          ((= size 8) (logior (ash bits 32) (rdp-hidden-read32 *rdp* (+ p 4))))
          (t (logand (ash bits (- (* 8 (- 4 size (logand p 3))))) (- (ash 1 (* 8 size)) 1))))))

(defun mips-bus-read8 (a)
  (declare (type u32 a))
  (cond ((ebus-test-p a) (ebus-read a 1))
        ((< a *rdram-size*) (mem-read 8 a))
        ((on-cart-bus-p a) (logand (ash (pi-cart-read (logand a #xFFFFFFFE)) (- (* 8 (- 3 (logand a 3))))) #xFF))
        (t (logand (ash (bus-read32 (logand a #xFFFFFFFC)) (- (* 8 (- 3 (logand a 3))))) #xFF))))

(defun mips-bus-read16 (a)
  (declare (type u32 a))
  (cond ((ebus-test-p a) (ebus-read a 2))
        ((< a *rdram-size*) (mem-read 16 a))
        ((on-cart-bus-p a) (logand (ash (pi-cart-read a) (- (* 8 (- 2 (logand a 2))))) #xFFFF))
        (t (logand (ash (bus-read32 (logand a #xFFFFFFFC)) (- (* 8 (- 2 (logand a 2))))) #xFFFF))))

(defun mips-bus-read32 (a)
  (declare (type u32 a))
  (cond ((ebus-test-p a) (ebus-read a 4))
        ((< a *rdram-size*) (mem-read 32 a))
        (t (bus-read32 (logand a #xFFFFFFFC)))))

(defun mips-bus-read64 (a)
  (declare (type u32 a))
  (cond ((ebus-test-p a) (ebus-read a 8))
        ((< a *rdram-size*) (mem-read 64 a))
        (t (logior (ash (bus-read32 a) 32) (bus-read32 (+ a 4))))))

(defun mips-bus-read128 (a) (declare (type u32 a) (ignore a)) 0)

(defmacro hidden-write (a word mask)
  ;; LLE: the ninth bits a CPU write drives (only the boot ROM and test programs read them back)
  `(build-case (:hle nil) (t (rdp-hidden-write32 *rdp* ,a ,word ,mask))))

(defun mips-bus-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (let ((s (* 8 (- 3 (logand a 3)))))
    (cond ((< a *rdram-size*) (mem-write 8 a v) (hidden-write a (ash v s) (ash #xFF s)))
          ((< a #x03F00000) nil)
          (t (bus-write32 (logand a #xFFFFFFFC) (ash v s) (ash #xFF s)))))
  nil)

(defun mips-bus-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (let ((s (* 8 (- 2 (logand a 2)))))
    (cond ((< a *rdram-size*) (mem-write 16 a v) (hidden-write a (ash v s) (ash #xFFFF s)))
          ((< a #x03F00000) nil)
          (t (bus-write32 (logand a #xFFFFFFFC) (ash v s) (ash #xFFFF s)))))
  nil)

(defun mips-bus-write32 (a v)
  (declare (type u32 a v))
  (cond ((< a *rdram-size*) (mem-write 32 a v) (hidden-write a v #xFFFFFFFF))
        (t (bus-write32 (logand a #xFFFFFFFC) v #xFFFFFFFF)))
  nil)

(defun mips-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (cond ((< a *rdram-size*)
         (mem-write 64 a v)
         (hidden-write a (wrap 32 (ash v -32)) #xFFFFFFFF)
         (hidden-write (+ a 4) (wrap 32 v) #xFFFFFFFF))
        ;; a device sees one 32-bit write: the upper word ([AETHER64] r4300.c phys_store64)
        (t (bus-write32 a (wrap 32 (ash v -32)) #xFFFFFFFF)))
  nil)

(defun mips-bus-write128 (a v) (declare (type u32 a) (type u128 v) (ignore a v)) nil)

;;; ---- the RSP's COP0: the SP and DP registers -------------------------------------------------------

;; src/isa/mips declares them notinline for the RSP model (a store of 16
;; registers there, for its tests); these are the machine's: 0-7 the SP's
;; registers, 8-15 the DP's command registers ([AETHER64] rsp_core.c)
(defun rsp-cop0-read (n)
  (declare (type u32 n))
  (let ((r (logand n 15)))
    (if (< r 8)
        (sp-reg-read (+ #x04040000 (* 4 r)))
        (dp-reg-read (+ #x04100000 (* 4 (- r 8)))))))

(defun rsp-cop0-write (n v)
  (declare (type u32 n v))
  (let ((r (logand n 15)))
    (if (< r 8)
        (sp-reg-write (+ #x04040000 (* 4 r)) v)
        (dp-reg-write (+ #x04100000 (* 4 (- r 8))) v))
    ;; a write that halted the RSP ends its run after this instruction
    (when (and (= r 4) (/= (logand *sp-status* sp-halt) 0))
      (setf (mips-exc *rsp*) +rsp-halt+)))
  nil)
