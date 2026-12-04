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

;; a TCM region register's base and size in bytes
(defmacro arm-tcm-base (reg) `(logand ,reg #xFFFFF000))
(defmacro arm-tcm-size (reg) `(ash 512 (logand (ash ,reg -1) 31)))

(when-a32-has (:cp15)

(defun arm-cp15-written (cpu key value)
  "a CP15 register written by MCR (or a wait for interrupt, KEY #x0704 or #x0782):
   the machine's hook (the header); this default does nothing"
  (declare (type arm cpu) (type (unsigned-byte 16) key) (type (unsigned-byte 32) value) (ignore cpu key value))
  nil)

;; the CP15 array's index of KEY (a register the model stores), else -1
(defun arm-cp15-index (key)
  (declare (type (unsigned-byte 16) key))
  (with-isa (a32)
    (model-case
      (:arm946e
       (let ((crn (logand (ash key -8) 15)) (crm (logand (ash key -4) 15)) (op2 (logand key 7)))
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
               (t -1))))
      (t -1))))

;; the bits of a register that MCR writes, and those that read as 1
(defun arm-cp15-mask (index)
  (declare (type (signed-byte 16) index))
  (with-isa (a32)
    (model-case
      (:arm946e (cond ((= index +cp15-control+) #x000FF085)
                      ((= index +cp15-dtcm+) #xFFFFF03E)
                      ((= index +cp15-itcm+) #x0000003E)
                      (t #xFFFFFFFF)))
      (t #xFFFFFFFF))))
(defun arm-cp15-ones (index)
  (declare (type (signed-byte 16) index))
  (with-isa (a32)
    (model-case
      (:arm946e (if (= index +cp15-control+) #x78 0))
      (t 0))))

(defun arm-cp15-read (cpu key)
  "MRC p15: the register KEY's value; an UNDEFINED one raises :illegal"
  (declare (type arm cpu) (type (unsigned-byte 16) key))
  (with-isa (a32)
    (let ((i (arm-cp15-index key)) (user (= (logand (arm-cpsr cpu) 31) +mode-usr+)))
      (cond (user (raise :illegal) 0)
            ((>= i 0) (logior (aref (arm-cp15 cpu) i) (arm-cp15-ones i)))
            (t (model-case
                 (:arm946e
                  (cond ((= key #x0000) #x41059461)
                        ((= key #x0001) #x0F0D2112)
                        ((= key #x0002) #x00140180)
                        (t (raise :illegal) 0)))
                 (t (raise :illegal) 0)))))))

(defun arm-cp15-write (cpu key value)
  "MCR p15: VALUE into the register KEY, or the operation KEY; then the machine's hook.
   An UNDEFINED one raises :illegal"
  (declare (type arm cpu) (type (unsigned-byte 16) key) (type (unsigned-byte 32) value))
  (with-isa (a32)
    (let ((i (arm-cp15-index key)) (user (= (logand (arm-cpsr cpu) 31) +mode-usr+)))
      (cond (user (raise :illegal))
            ((>= i 0)
             (let ((v (logior (logand value (arm-cp15-mask i)) (arm-cp15-ones i))))
               (if (and (= i +cp15-control+) (= (logand v #x80) #x80))
                   (raise :unpredictable)          ; big-endian data: refused (the header)
                   (progn
                     (setf (aref (arm-cp15 cpu) i) v)
                     (when (= i +cp15-control+)
                       (setf (arm-vbase cpu) (if (= (logand v #x2000) 0) 0 #xFFFF0000)))
                     (arm-cp15-written cpu key v)))))
            ;; wait for interrupt
            ((or (= key #x0704) (= key #x0782))
             (setf (arm-halted cpu) 1)
             (arm-cp15-written cpu key value))
            ;; the cache operations: no cache here
            ((= (logand (ash key -8) 15) 7) nil)
            (t (raise :illegal))))))

) ; when-a32-has
