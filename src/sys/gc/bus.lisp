;;;; bus.lisp - the GameCube's memory map: the 750's BATs in front, MEM1, the locked cache, the devices' registers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Gekko's loads, stores and fetches come here (src/isa/ppc/bus.lisp,
;;;; the ppc-bus switch) with an effective address, which the 750's BATs
;;;; translate (src/isa/ppc/oea.lisp PPC-TRANSLATE: data through the
;;;; DBATs, fetches through the IBATs, the address as it is in real mode).
;;;; An address no BAT maps is not described (the page table walk is not):
;;;; it is said and the run stops; the access reads 0. The physical map
;;;; ([DOLPHIN] Source/Core/Core/HW/Memmap.cpp, MMIO registration of each
;;;; device):
;;;;
;;;;   00000000-017FFFFF  MEM1, 24 MiB, big-endian (guest memory at the
;;;;                      same address)
;;;;   0C000000  CP, 0C001000 PE, 0C002000 VI, 0C004000 MI, 0C005000 DSP:
;;;;             16-bit registers (a 32-bit access is two, the high one first)
;;;;   0C003000  PI, 0C006000 DI, 0C006400 SI, 0C006800 EXI, 0C006C00 AI:
;;;;             32-bit registers (a narrower read takes its part of the
;;;;             word; a narrower write is not described but the SI's buffer's)
;;;;   0C008000  the graphics FIFO's write-gather pipe (writes, gx.lisp)
;;;;   08000000-0BFFFFFF  the EFB as the CPU reads and writes it (words, gx.lisp)
;;;;   E0000000-E0003FFF  the locked cache's 16 KiB (guest memory at the same
;;;;             address; HID2[LCE] is not checked)
;;;;
;;;; Any other physical address is not described: counted, said the first
;;;; time (64 places at most), a read gives 0. The MI's registers
;;;; (0C004000h, the memory protection) are kept as written: no region is
;;;; protected (a gap).
;;;;
;;;; Every access to MEM1 here, the CPU's loads, stores and fetches and the
;;;; DMAs', first checks the 4 KiB pages it lands on for copies GX keeps on
;;;; the GPU (ISA.GX:GX-TOUCH, src/isa/gx/state.lisp): one there that the
;;;; access overlaps is written back before it, as the console's copy would
;;;; have been in memory all along.

(in-package :sys.gc)

(defconstant +mem1-size+ #x01800000)
(defconstant +lc-base+ #xE0000000)
(defconstant +lc-size+ #x4000)

(declaim (type (simple-array (unsigned-byte 16) (64)) *mi-regs*) (type u64 *gc-unmapped*) (type u8 *bat-said*))
(defparameter *mi-regs* (make-array 64 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *gc-unmapped* 0)         ; accesses no device answered
(defparameter *bat-said* 0)

(defun bus-reset ()
  (dotimes (i 64) (setf (aref *mi-regs* i) 0))
  (setq *gc-unmapped* 0 *bat-said* 0)
  nil)

(defun unmapped (pa width write value)
  (declare (type u32 pa value) (type u8 width write))
  (setq *gc-unmapped* (+ *gc-unmapped* 1))
  (io-unknown +dev-bus+ pa width write value)
  nil)

;;; the devices' registers by physical address

(defun io16-read (pa)
  "a 16-bit device register at PA (#x0C00xxxx)"
  (declare (type u32 pa))
  (let ((blk (logand (ash pa -12) #xFFFFF)) (off (logand pa #xFFF)))
    (declare (type u32 blk off))
    (case blk
      (#x0C000 (cp-read16 off))
      (#x0C001 (pe-read16 off))
      (#x0C002 (vi-read16 off))
      (#x0C004 (if (< off #x80) (aref *mi-regs* (ash off -1)) (progn (io-unknown +dev-mi+ off 16 0 0) 0)))
      (#x0C005 (dsp-read16 off))
      (t (unmapped pa 16 0 0) 0))))

(defun io16-write (pa v)
  (declare (type u32 pa) (type u16 v))
  (let ((blk (logand (ash pa -12) #xFFFFF)) (off (logand pa #xFFF)))
    (declare (type u32 blk off))
    (case blk
      (#x0C000 (cp-write16 off v))
      (#x0C001 (pe-write16 off v))
      (#x0C002 (vi-write16 off v))
      (#x0C004 (if (< off #x80) (setf (aref *mi-regs* (ash off -1)) v) (io-unknown +dev-mi+ off 16 1 v)))
      (#x0C005 (dsp-write16 off v))
      (t (unmapped pa 16 1 v))))
  nil)

(defun io32-read (pa)
  "a 32-bit device register at PA (#x0C003xxx, #x0C006xxx)"
  (declare (type u32 pa))
  (let ((off (logand pa #xFFF)))
    (declare (type u32 off))
    (cond ((= (logand pa #xFFFFF000) #x0C003000) (pi-read32 off))
          ((< off #x400) (di-read32 off))
          ((< off #x800) (si-read32 (- off #x400)))
          ((< off #xC00) (exi-read32 (- off #x800)))
          (t (ai-read32 (- off #xC00))))))

(defun io32-write (pa v)
  (declare (type u32 pa v))
  (let ((off (logand pa #xFFF)))
    (declare (type u32 off))
    (cond ((= (logand pa #xFFFFF000) #x0C003000) (pi-write32 off v))
          ((< off #x400) (di-write32 off v))
          ((< off #x800) (si-write32 (- off #x400) v))
          ((< off #xC00) (exi-write32 (- off #x800) v))
          (t (ai-write32 (- off #xC00) v))))
  nil)

(defmacro io32-p (pa) `(let ((b (logand ,pa #xFFFFF000))) (or (= b #x0C003000) (= b #x0C006000))))
(defmacro io16-p (pa)
  `(let ((b (logand ,pa #xFFFFF000)))
     (or (= b #x0C000000) (= b #x0C001000) (= b #x0C002000) (= b #x0C004000) (= b #x0C005000))))
(defmacro mem1-p (pa n) `(<= (+ ,pa ,(floor n 8)) +mem1-size+))
(defmacro lc-p (pa n) `(and (>= ,pa +lc-base+) (<= (+ ,pa ,(floor n 8)) (+ +lc-base+ +lc-size+))))
;; an access of N bits to MEM1 at PA: GX's copies kept on the GPU there written back first, then the access
(defmacro mem1-read (n pa) `(progn (isa.gx:gx-touch *gx* ,pa ,(floor n 8)) (mem-read ,n ,pa)))
(defmacro mem1-write (n pa v) `(progn (isa.gx:gx-touch *gx* ,pa ,(floor n 8)) (mem-write ,n ,pa ,v)))
(defmacro pipe-p (pa) `(= (logand ,pa #xFFFFF000) #x0C008000))

;;; physical accesses (the DMAs' too)

(defun gc-read32 (pa)
  (declare (type u32 pa))
  (cond ((mem1-p pa 32) (mem1-read 32 pa))
        ((lc-p pa 32) (mem-read 32 pa))
        ((io32-p pa) (io32-read (logand pa #xFFFFFFFC)))
        ((io16-p pa) (logior (ash (io16-read pa) 16) (io16-read (+ pa 2))))
        ((efb-p pa) (efb-read32 pa))
        (t (unmapped pa 32 0 0) 0)))

(defun gc-read16 (pa)
  (declare (type u32 pa))
  (cond ((mem1-p pa 16) (mem1-read 16 pa))
        ((lc-p pa 16) (mem-read 16 pa))
        ((io16-p pa) (io16-read pa))
        ((io32-p pa) (ldb (byte 16 (- 16 (* 8 (logand pa 2)))) (io32-read (logand pa #xFFFFFFFC))))
        (t (unmapped pa 16 0 0) 0)))

(defun gc-read8 (pa)
  (declare (type u32 pa))
  (cond ((mem1-p pa 8) (mem1-read 8 pa))
        ((lc-p pa 8) (mem-read 8 pa))
        ((io16-p pa) (ldb (byte 8 (- 8 (* 8 (logand pa 1)))) (io16-read (logand pa #xFFFFFFFE))))
        ((io32-p pa) (ldb (byte 8 (- 24 (* 8 (logand pa 3)))) (io32-read (logand pa #xFFFFFFFC))))
        (t (unmapped pa 8 0 0) 0)))

(defun gc-read64 (pa)
  (declare (type u32 pa))
  (cond ((mem1-p pa 64) (mem1-read 64 pa))
        ((lc-p pa 64) (mem-read 64 pa))
        (t (logior (ash (gc-read32 pa) 32) (gc-read32 (+ pa 4))))))

(defun gc-write32 (pa v)
  (declare (type u32 pa v))
  (cond ((mem1-p pa 32) (mem1-write 32 pa v))
        ((lc-p pa 32) (mem-write 32 pa v))
        ((pipe-p pa) (gx-fifo-write 4 v))
        ((efb-p pa) (efb-write32 pa v))
        ((io32-p pa) (io32-write (logand pa #xFFFFFFFC) v))
        ((io16-p pa) (io16-write pa (ash v -16)) (io16-write (+ pa 2) (logand v #xFFFF)))
        (t (unmapped pa 32 1 v)))
  nil)

(defun gc-write16 (pa v)
  (declare (type u32 pa) (type u16 v))
  (cond ((mem1-p pa 16) (mem1-write 16 pa v))
        ((lc-p pa 16) (mem-write 16 pa v))
        ((pipe-p pa) (gx-fifo-write 2 v))
        ((io16-p pa) (io16-write pa v))
        ;; the SI's communication buffer takes a halfword in its word
        ((and (= (logand pa #xFFFFFF80) #x0C006480) (< (logand pa #x7F) #x80))
         (let* ((w (logand pa #xFFFFFFFC)) (old (io32-read w)) (sh (- 16 (* 8 (logand pa 2)))))
           (declare (type u32 w old))
           (io32-write w (logior (logandc2 old (ash #xFFFF sh)) (ash v sh)))))
        (t (unmapped pa 16 1 v)))
  nil)

(defun gc-write8 (pa v)
  (declare (type u32 pa) (type u8 v))
  (cond ((mem1-p pa 8) (mem1-write 8 pa v))
        ((lc-p pa 8) (mem-write 8 pa v))
        ((pipe-p pa) (gx-fifo-write 1 v))
        (t (unmapped pa 8 1 v)))
  nil)

(defun gc-write64 (pa v)
  (declare (type u32 pa) (type u64 v))
  (cond ((mem1-p pa 64) (mem1-write 64 pa v))
        ((lc-p pa 64) (mem-write 64 pa v))
        ((pipe-p pa) (gx-fifo-write 8 v))
        (t (gc-write32 pa (ash v -32)) (gc-write32 (+ pa 4) (logand v #xFFFFFFFF))))
  nil)

;;; the CPU's accesses: translated first

(defconstant +no-pa+ #xFFFFFFFF)       ; a miss: reads 0, writes go nowhere

(defun bat-miss (ea fetch)
  "EA maps through no BAT: said once, the run stops"
  (declare (type u32 ea) (type u8 fetch))
  (when (= *bat-said* 0)
    (setq *bat-said* 1)
    (if (= fetch 1)
        (say 0 "gc: the fetch at " (hex ea 8) " maps through no IBAT (MSR " (hex (ppu-msr *cpu*) 8)
             "): the page table walk is not described, the run stops")
        (say 0 "gc: the access at " (hex ea 8) " maps through no DBAT (MSR " (hex (ppu-msr *cpu*) 8) ", pc "
             (hex (wrap 32 (ppu-pc *cpu*)) 8) "): the page table walk is not described, the run stops")))
  (setq *gc-stop* 3)
  +no-pa+)

(defun data-pa (ea)
  (declare (type u32 ea))
  (let ((pa (ppc-translate *cpu* ea 0)))
    (declare (type u64 pa))
    (if (= pa +ppc-no-bat+) (bat-miss ea 0) pa)))

(defun ppc-bus-read8 (a) (declare (type u32 a)) (let ((pa (data-pa a))) (if (= pa +no-pa+) 0 (gc-read8 pa))))
(defun ppc-bus-read16 (a) (declare (type u32 a)) (let ((pa (data-pa a))) (if (= pa +no-pa+) 0 (gc-read16 pa))))
(defun ppc-bus-read32 (a) (declare (type u32 a)) (let ((pa (data-pa a))) (if (= pa +no-pa+) 0 (gc-read32 pa))))
(defun ppc-bus-read64 (a) (declare (type u32 a)) (let ((pa (data-pa a))) (if (= pa +no-pa+) 0 (gc-read64 pa))))
(defun ppc-bus-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (let ((pa (data-pa a))) (unless (= pa +no-pa+) (gc-write8 pa v))) nil)
(defun ppc-bus-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (let ((pa (data-pa a))) (unless (= pa +no-pa+) (gc-write16 pa v))) nil)
(defun ppc-bus-write32 (a v)
  (declare (type u32 a) (type u32 v))
  (let ((pa (data-pa a))) (unless (= pa +no-pa+) (gc-write32 pa v))) nil)
(defun ppc-bus-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (let ((pa (data-pa a))) (unless (= pa +no-pa+) (gc-write64 pa v))) nil)

;; a fetch: through the IBATs, from MEM1 or the locked cache alone
(defun ppc-bus-fetch32 (a)
  (declare (type u32 a))
  (let ((pa (ppc-translate *cpu* a 1)))
    (declare (type u64 pa))
    (cond ((= pa +ppc-no-bat+) (bat-miss a 1) 0)
          ((mem1-p pa 32) (mem1-read 32 (wrap 32 pa)))
          ((lc-p pa 32) (mem-read 32 pa))
          (t (when (= (logand *bat-said* 2) 0)
               (setq *bat-said* (logior *bat-said* 2))
               (say 0 "gc: a fetch at " (hex a 8) " reads physical " (hex pa 8)
                    ", which holds no code (not MEM1): the run stops"))
             (setq *gc-stop* 3)
             0))))
