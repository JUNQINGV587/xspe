;;;; cp15.lisp - CP15, the system control coprocessor, of the privileged models: its registers, and the machine's hook.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A model with :cp15 describes its CP15 here: MRC and MCR to p15 (sync.lisp)
;;;; read and write these registers. A register is a word of the state's
;;;; CP15 array, its index a constant of the model (+CP15-...+). What a
;;;; register does to the machine (the memory map of a TCM, the protection
;;;; unit, a cache) is the machine's: after each MCR that writes a register,
;;;; and after a wait for interrupt, the step calls
;;;;
;;;;   (arm-cp15-written cpu key value)
;;;;
;;;; KEY is opc1:crn:crm:opc2 as #xOCMP (opc1 << 12 | crn << 8 | crm << 4 |
;;;; opc2: #x0910 is c9, c1, 0), VALUE the word as the register holds it.
;;;; The default does nothing; a machine area loaded after this redefines it
;;;; (as A32-COUNTER, sync.lisp). The ISA itself gives what is the
;;;; processor's: the control register's V bit sets ARM-VBASE (the high
;;;; vectors), and a wait for interrupt sets ARM-HALTED (mode.lisp: the step
;;;; runs nothing until the IRQ or FIQ line is 1).
;;;;
;;;; A register a model does not have is UNDEFINED (:illegal); every CP15
;;;; access in User mode is UNDEFINED but those a model lets User mode make
;;;; (the arm11's thread registers and barriers). MRC with Rt 15 sets N Z C
;;;; V from the value's bits 31-28 ([ARMARM5] A4.1.32).
;;;;
;;;; ---- the ARM946E-S ([ARM946TRM] chapter 2; the values and write masks as
;;;; [SCARLETNX]'s src/nds/cpu/cpu.c has them *(unverified against the TRM)*)
;;;;
;;;;   c0, c0, 0     main ID           read #x41059461
;;;;   c0, c0, 1     cache type        read #x0F0D2112
;;;;   c0, c0, 2     TCM size          read #x00140180
;;;;   c1, c0, 0     control           bits #x000FF085 written, #x78 read as 1:
;;;;                                   0 the protection unit, 2 the data cache,
;;;;                                   7 big-endian (refused: :unpredictable),
;;;;                                   12 the instruction cache, 13 V (the high
;;;;                                   vectors), 14 round-robin, 15 ARMv4
;;;;                                   loads of the pc, 16 DTCM enable, 17 DTCM
;;;;                                   load mode, 18 ITCM enable, 19 ITCM load mode
;;;;   c2, c0, 0-1   cacheable bits (data, instruction)
;;;;   c3, c0, 0     write buffer bits
;;;;   c5, c0, 0-3   access permissions (data, instruction; the extended ones)
;;;;   c6, cN, 0-1   the protection region N (0-7): base, size, enable
;;;;   c7, ...       cache operations: no effect here; c7, c0, 4 and c7, c8, 2
;;;;                 wait for interrupt
;;;;   c9, c0, 0-1   cache lockdown (data, instruction)
;;;;   c9, c1, 0     the DTCM region: base (31-12), size (5-1), mask #xFFFFF03E
;;;;   c9, c1, 1     the ITCM region: size (5-1), mask #x0000003E (its base is 0)
;;;;   c13, cN, 1    the trace process ID
;;;;
;;;; ---- the ARM11 MPCore ([ARM11MPTRM] chapter 3 *(unverified: the IDs and
;;;; the bits read as 1 from memory)*; [ARMARM7] B4 for ARMv6's registers)
;;;;
;;;;   c0, c0, 0     main ID           read #x410FB025
;;;;   c0, c0, 1     cache type        read #x1D192992
;;;;   c0, c0, 3     TLB type          read #x00000800
;;;;   c0, c0, 5     CPU ID            +CP15-MPIDR+: the machine writes the core's number
;;;;   c1, c0, 0     control           written whole, #x00050078 read as 1: 0 the
;;;;                                   MMU, 1 A, 2 the data cache, 7 B and 25 EE
;;;;                                   (big-endian: refused, :unpredictable),
;;;;                                   11 branch prediction, 12 the instruction
;;;;                                   cache, 13 V (the high vectors), 22 U, 23 XP
;;;;   c1, c0, 1-2   auxiliary control, coprocessor access control
;;;;   c2, c0, 0-2   TTBR0, TTBR1, TTBCR   c3, c0, 0  DACR
;;;;   c5, c0, 0-1   DFSR, IFSR            c6, c0, 0-1  FAR, WFAR
;;;;   c7, ...       the cache operations: nothing; c7, c0, 4 wait for
;;;;                 interrupt; c7, c5, 4 (ISB), c7, c10, 4 (DSB), c7,
;;;;                 c10, 5 (DMB): barriers, User mode too
;;;;   c8, ...       the TLB operations: nothing
;;;;   c10, c2, 0-1  PRRR, NMRR
;;;;   c13, c0, 0-4  FCSE PID, context ID, TPIDRURW (User mode reads and
;;;;                 writes), TPIDRURO (User mode reads), TPIDRPRW
;;;;
;;;; The registers are stored: the MMU, the caches and the TLB are not
;;;; described (the memory is the machine's flat map), nor the control
;;;; register's U and A (the alignment is the model's: ARMv6 with U 0).
;;;; The coprocessor access register does not gate the VFP.
;;;;
;;;; A TCM region's size is 512 << size bytes (ARM-TCM-SIZE); its base is
;;;; the register's bits 31-12 (ARM-TCM-BASE). The machine maps a TCM where
;;;; ARM-CP15-WRITTEN tells it the region or the control register changed.

(in-package :isa.a32)

;; the CP15 array's words (a :cp15 model's): the arm946e's
(defconstant +cp15-control+ 0)
(defconstant +cp15-dcacheable+ 1)
(defconstant +cp15-icacheable+ 2)
(defconstant +cp15-bufferable+ 3)
(defconstant +cp15-dap+ 4)            ; c5, c0, 0-3: 4-7
(defconstant +cp15-region+ 8)         ; c6, c0-c7: 8-15
(defconstant +cp15-dlock+ 16)
(defconstant +cp15-ilock+ 17)
(defconstant +cp15-dtcm+ 18)
(defconstant +cp15-itcm+ 19)
(defconstant +cp15-trace+ 20)
;; the arm11's
(defconstant +cp15-auxctrl+ 1)
(defconstant +cp15-cpacr+ 2)
(defconstant +cp15-ttbr0+ 3)
(defconstant +cp15-ttbr1+ 4)
(defconstant +cp15-ttbcr+ 5)
(defconstant +cp15-dacr+ 6)
(defconstant +cp15-dfsr+ 7)
(defconstant +cp15-ifsr+ 8)
(defconstant +cp15-far+ 9)
(defconstant +cp15-wfar+ 10)
(defconstant +cp15-prrr+ 11)
(defconstant +cp15-nmrr+ 12)
(defconstant +cp15-fcse+ 13)
(defconstant +cp15-contextid+ 14)
(defconstant +cp15-tpidrprw+ 15)
(defconstant +cp15-mpidr+ 16)

;; ARMv6's alignment (the arm11: a model with :armv6 and :cp15), from the
;; control register: U (bit 22) 1, LDR, STR, LDRH, STRH ... reach any
;; address and LDM, STM, SWP (and LDRD, STRD, the exclusives: always) need
;; a word-aligned one, else :alignment; U 0, the legacy behaviour of the
;; older models (ldst.lisp, ldm.lisp); A (bit 1) 1, every unaligned access
;; raises :alignment ([ARMARM7] appendix "ARMv6 differences", the
;; alignment table *(unverified: the section from memory)*). The machine
;; sets U (the 3DS's kernel boots with it 1). The arm7tdmi, arm946e, a9 and
;; a57 read neither.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun v6-align-p (env) (a32-has-in env :armv6 :cp15)))
(defmacro sctlr-u () `(ldb (byte 1 22) (aref (arm-cp15 cpu) +cp15-control+)))
(defmacro sctlr-a () `(ldb (byte 1 1) (aref (arm-cp15 cpu) +cp15-control+)))

;; a TCM region register's base and size in bytes
(defmacro arm-tcm-base (reg) `(logand ,reg #xFFFFF000))
(defmacro arm-tcm-size (reg) `(ash 512 (logand (ash ,reg -1) 31)))

(when-a32-has (:cp15)

(declaim (notinline arm-cp15-written))
(defun arm-cp15-written (cpu key value)
  "a CP15 register written by MCR (or a wait for interrupt, KEY #x0704 or #x0782):
   the machine's hook (the header); this default does nothing"
  (declare (type arm cpu) (type (unsigned-byte 16) key) (type (unsigned-byte 32) value) (ignore cpu key value))
  nil)

;; the CP15 array's index of KEY (a register the model stores), else -1
(defun arm-cp15-index (key)
  (declare (type (unsigned-byte 16) key))
  (with-isa (a32)
    (let ((crn (logand (ash key -8) 15)) (crm (logand (ash key -4) 15)) (op2 (logand key 7)))
      (model-case
        (:arm946e
         (cond ((>= key #x1000) -1)
               ((= key #x0100) +cp15-control+)
               ((= key #x0200) +cp15-dcacheable+)
               ((= key #x0201) +cp15-icacheable+)
               ((= key #x0300) +cp15-bufferable+)
               ((and (= crn 5) (= crm 0) (< op2 4)) (+ +cp15-dap+ op2))
               ((and (= crn 6) (< op2 2)) (+ +cp15-region+ (logand crm 7)))
               ((= key #x0900) +cp15-dlock+)
               ((= key #x0901) +cp15-ilock+)
               ((= key #x0910) +cp15-dtcm+)
               ((= key #x0911) +cp15-itcm+)
               ((and (= crn 13) (= op2 1) (< crm 2)) +cp15-trace+)
               (t -1)))
        (:arm11
         (cond ((= key #x0005) +cp15-mpidr+)
               ((= key #x0100) +cp15-control+)
               ((= key #x0101) +cp15-auxctrl+)
               ((= key #x0102) +cp15-cpacr+)
               ((= key #x0200) +cp15-ttbr0+)
               ((= key #x0201) +cp15-ttbr1+)
               ((= key #x0202) +cp15-ttbcr+)
               ((= key #x0300) +cp15-dacr+)
               ((= key #x0500) +cp15-dfsr+)
               ((= key #x0501) +cp15-ifsr+)
               ((= key #x0600) +cp15-far+)
               ((= key #x0601) +cp15-wfar+)
               ((= key #x0A20) +cp15-prrr+)
               ((= key #x0A21) +cp15-nmrr+)
               ((= key #x0D00) +cp15-fcse+)
               ((= key #x0D01) +cp15-contextid+)
               ((= key #x0D04) +cp15-tpidrprw+)
               (t -1)))
        (t -1)))))

;; the bits of a register that MCR writes, and those that read as 1
(defun arm-cp15-mask (index)
  (declare (type (signed-byte 16) index))
  (with-isa (a32)
    (model-case
      (:arm946e (cond ((= index +cp15-control+) #x000FF085)
                      ((= index +cp15-dtcm+) #xFFFFF03E)
                      ((= index +cp15-itcm+) #x0000003E)
                      (t #xFFFFFFFF)))
      (:arm11 (if (= index +cp15-mpidr+) 0 #xFFFFFFFF))
      (t #xFFFFFFFF))))
(defun arm-cp15-ones (index)
  (declare (type (signed-byte 16) index))
  (with-isa (a32)
    (model-case
      (:arm946e (if (= index +cp15-control+) #x78 0))
      (:arm11 (if (= index +cp15-control+) #x00050078 0))
      (t 0))))
;; the control register's bits that ask for big-endian data (refused)
(defun arm-cp15-big-endian (v)
  (declare (type (unsigned-byte 32) v))
  (with-isa (a32)
    (model-case
      (:arm11 (/= (logand v #x02000080) 0))
      (t (/= (logand v #x80) 0)))))

(defun arm-cp15-read (cpu key)
  "MRC p15: the register KEY's value; an UNDEFINED one raises :illegal"
  (declare (type arm cpu) (type (unsigned-byte 16) key))
  (with-isa (a32)
    (let ((i (arm-cp15-index key)) (user (= (logand (arm-cpsr cpu) 31) +mode-usr+)))
      (model-case
        (:arm946e
         (cond (user (raise :illegal) 0)
               ((>= i 0) (logior (aref (arm-cp15 cpu) i) (arm-cp15-ones i)))
               ((= key #x0000) #x41059461)
               ((= key #x0001) #x0F0D2112)
               ((= key #x0002) #x00140180)
               (t (raise :illegal) 0)))
        (:arm11
         (cond ((= key #x0D02) (arm-tpidrurw cpu))
               ((= key #x0D03) (arm-tpidruro cpu))
               (user (raise :illegal) 0)
               ((>= i 0) (logior (aref (arm-cp15 cpu) i) (arm-cp15-ones i)))
               ((= key #x0000) #x410FB025)
               ((= key #x0001) #x1D192992)
               ((= key #x0003) #x00000800)
               (t (raise :illegal) 0)))
        (t (raise :illegal) 0)))))

(defun arm-cp15-write (cpu key value)
  "MCR p15: VALUE into the register KEY, or the operation KEY; then the machine's hook.
   An UNDEFINED one raises :illegal"
  (declare (type arm cpu) (type (unsigned-byte 16) key) (type (unsigned-byte 32) value))
  (with-isa (a32)
    (let ((i (arm-cp15-index key)) (user (= (logand (arm-cpsr cpu) 31) +mode-usr+))
          (crn (logand (ash key -8) 15)))
      (cond ((model-case (:arm11 (= key #x0D02)) (t nil))
             (setf (arm-tpidrurw cpu) value)
             (arm-cp15-written cpu key value))
            ;; the arm11's barriers, User mode too: nothing more on one thread (sync.lisp)
            ((model-case (:arm11 (or (= key #x0754) (= key #x07A4) (= key #x07A5))) (t nil)) nil)
            (user (raise :illegal))
            ((= key #x0D03) (model-case (:arm11 (setf (arm-tpidruro cpu) value) (arm-cp15-written cpu key value))
                                        (t (raise :illegal))))
            ((and (>= i 0) (/= (arm-cp15-mask i) 0))
             (let ((v (logior (logand value (arm-cp15-mask i)) (arm-cp15-ones i))))
               (if (and (= i +cp15-control+) (arm-cp15-big-endian v))
                   (raise :unpredictable)          ; big-endian data: refused (the header)
                   (progn
                     (setf (aref (arm-cp15 cpu) i) v)
                     (when (= i +cp15-control+)
                       (setf (arm-vbase cpu) (if (= (logand v #x2000) 0) 0 #xFFFF0000)))
                     (arm-cp15-written cpu key v)))))
            ;; wait for interrupt
            ((or (= key #x0704) (model-case (:arm946e (= key #x0782)) (t nil)))
             (setf (arm-halted cpu) 1)
             (arm-cp15-written cpu key value))
            ;; the cache operations (c7), and the arm11's TLB operations (c8): no cache, no TLB here
            ((and (= crn 7) (< key #x1000)) nil)
            ((model-case (:arm11 (and (= crn 8) (< key #x1000))) (t nil)) nil)
            (t (raise :illegal))))))

) ; when-a32-has
