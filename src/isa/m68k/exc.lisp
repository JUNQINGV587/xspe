;;;; exc.lisp - 680x0 exception processing: the stack frames of each model, RTE, interrupts, trace.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] 6.2 (the frames), [MC68000UM] 6 (the 68000's), [MC68010UM]
;;;; 5, [MC68020UM] 6, [MC68030UM] 8, [MC68040UM] 8, [MC68060UM] 8,
;;;; [CPU32RM] 6. An exception: the SR copied, S set and T1 T0 cleared (and
;;;; the IPL raised for an interrupt), the frame pushed on the supervisor
;;;; stack (the master stack when M is set, interrupts excepted), the
;;;; vector read at VBR + 4 * vector (supervisor data space), the PC loaded
;;;; from it.
;;;;
;;;; The PC stacked: for a fault (illegal, privilege, line A/F, format, a
;;;; bus or address error from the 68010 on) the faulting instruction's
;;;; address; for a trap of an instruction (TRAP, TRAPV, TRAPcc, CHK, CHK2,
;;;; division by zero) and a trace, the next instruction's; for an
;;;; interrupt, the next instruction's.
;;;;
;;;; The frames (offset: word or long), by the model's :frames:
;;;;   :m68000 :scc68070  6 bytes: SR, PC. Bus and address errors 14:
;;;;        0 access word (R/W bit 4, 1 read; I/N bit 3, 1 not an
;;;;        instruction fetch; FC 2-0), 2 the access address, 6 IR, 8 SR,
;;;;        10 PC. The SCC68070's are the 68000's *(unverified: its own
;;;;        frames are longer, [SCC68070UM] is not at hand)*.
;;;;   from the 68010: 0 SR, 2 PC, 6 format (bits 15-12) and vector offset.
;;;;        Format 0 (8 bytes), 1 the throwaway frame of the 68020 to 68040
;;;;        (8), 2 (12: 8 an address), 3 (12, the 68040's FP post-
;;;;        instruction: 8 the EA), 4 (16: the 68040's and 68060's FP disabled /
;;;;        unimplemented: 8 the EA, 12 the PC of the faulted instruction; the
;;;;        68060's access error: 8 the fault address, 12 the FSLW), 7 (60,
;;;;        the 68040's access error), 8 (58, the 68010's bus and address
;;;;        error), 9 (20, the 68020's and 68030's coprocessor mid-
;;;;        instruction), A (32) and B (92) (the 68020's and 68030's short
;;;;        and long bus fault), C (24, the CPU32's bus error).
;;;; Fields that hold the processor's internal state are written 0
;;;; *(unverified layouts; the manuals' frame figures)*.
;;;;
;;;; Bus and address errors restart: the step put the registers back as
;;;; the instruction found them (exec.lisp) on the models that continue a
;;;; faulted instruction (from the 68010), and the PC stacked is the
;;;; instruction's address; RTE of the fault frame runs the instruction
;;;; again from its start. Gap: a handler that edits the frame's internal
;;;; state or data buffers (to complete the access for the processor) gets
;;;; no effect; the access is made again. The 68000 cannot continue: it
;;;; stacks a PC 2 to 10 bytes past the instruction's first word, which
;;;; depends on its prefetch: here the instruction's address + 2
;;;; *(unverified)*, and the registers as the fault left them.
;;;;
;;;; A fault while a frame is pushed: a bus or address error during the
;;;; processing of a bus error, address error or reset halts the processor
;;;; (the double bus fault, [M68000PM] 6.? "Halt") (stop 2); during another
;;;; exception the processor takes the bus error, which is not described
;;;; yet: refused (+refused-nested+).
;;;;
;;;; Trace (T1): after an instruction that completes, vector 9; an
;;;; instruction that traps (TRAP ...) is traced after the trap's stacking,
;;;; with the handler's address stacked; an instruction that faults is not
;;;; traced. T0 (trace on a change of flow, the 68020 to 68040): refused
;;;; (+refused-t0+), the step does not tell a branch from a fall-through.
;;;;
;;;; Interrupts: the machine sets irq (the level, 0-7) and, when it
;;;; acknowledges, ivec: a vector number, +ivec-autovector+ (vector 24 +
;;;; level), +ivec-spurious+ (24) or +ivec-uninitialized+ (15). A level
;;;; above the IPL is taken before the next instruction, level 7 on its
;;;; rising edge only (non-maskable). STOP waits for one. On the 68020 to
;;;; 68040 with M set, the frame goes to the master stack, then M is
;;;; cleared and a throwaway frame (format 1) goes to the interrupt stack.

(in-package :isa.m68k)

(defconstant +ivec-autovector+ #x100)
(defconstant +ivec-spurious+ #x101)
(defconstant +ivec-uninitialized+ #x102)

;; the vector of a pending code
(defmacro exc-vector (code)
  `(let ((c ,code))
     (cond ((= c +exc-trap+) (+ 32 (logand (m68k-ir cpu) 15)))
           (t (logand c #xFF)))))

;; does code C stack the next instruction's address?
(defmacro post-insn-p (c)
  `(let ((c ,c))
     (or (= c +exc-zero-divide+) (= c +exc-chk+) (= c +exc-trapv+) (= c +exc-trace+)
         (= c +exc-trap+) (and (>= c 48) (<= c 54)) (= c +exc-fp-unimp+))))

;; does code C use the address-carrying format 2 (the 68020 and later)?
(defmacro format2-p (c)
  `(let ((c ,c))
     (or (= c +exc-zero-divide+) (= c +exc-chk+) (= c +exc-trapv+) (= c +exc-trace+)
         (= c +exc-fp-unimp+))))

;; supervisor mode for an exception: S set, T1 T0 cleared; -> the old SR
(defm68kfn (enter (unsigned-byte 16)) ()
  (let ((old (reg sr)))
    (mcall set-sr (logand (logior old #x2000) #x3FFF))
    old))

;; push a frame of SIZE bytes: SP lowered, then the fields written at sp + offset
(defmacro with-frame ((sp size) &body body)
  `(let ((,sp (wrap 32 (- (reg a 7) ,size))))
     (set-reg a 7 ,sp)
     ,@body))
(defmacro fw16 (sp off v) `(wr 16 (+ ,sp ,off) ,v))
(defmacro fw32 (sp off v) `(wr 32 (+ ,sp ,off) ,v))

;; the format word
(defmacro fmtvec (fmt vec) `(logior (ash ,fmt 12) (* 4 ,vec)))

;; the SR/PC/format head of a 68010-and-later frame
(defmacro frame-head (sp sr pc fmt vec)
  `(progn (fw16 ,sp 0 ,sr) (fw32 ,sp 2 ,pc) (fw16 ,sp 6 (fmtvec ,fmt ,vec))))

;; load the PC from vector VEC
(defmacro vector-jump (vec)
  `(let ((to (rd 32 (wrap 32 (+ (reg vbr) (* 4 ,vec))))))
     (setf (m68k-pc cpu) to (m68k-npc cpu) to)))

;; the access of a bus or address error, from its code: read, write, fetch;
;; FC the function code it used (the mode before the exception)
(defmacro fault-write-p (code) `(= (bit-at ,code 8) 1))
(defmacro fault-fetch-p (code) `(= (bit-at ,code 9) 1))
(defmacro fault-fc (code oldsr)
  `(if (= (bit-at ,oldsr 13) 1)
       (if (fault-fetch-p ,code) 6 5)
       (if (fault-fetch-p ,code) 2 1)))

;; the frame of a bus or address error (CODE 2 or 3 with the access bits)
(defm68kfn fault-frame ((code (unsigned-byte 16)) (oldsr (unsigned-byte 16)) (vec (unsigned-byte 8)))
  (let ((pc (m68k-pc cpu)) (fa (m68k-faddr cpu)) (fc (fault-fc code oldsr))
        (rw (if (fault-write-p code) 0 1))
        ;; an MMU fault's status bits (mmu.lisp), 0 for a bus error
        (mmu (m68k-fssw cpu)))
    (declare (ignorable mmu))
    (setf (m68k-fssw cpu) 0)
    (prop-case :frames
      ((:m68000 :scc68070)
       (with-frame (sp 14)
         (fw16 sp 0 (logior (ash rw 4) (ash (if (fault-fetch-p code) 0 1) 3) fc))
         (fw32 sp 2 fa) (fw16 sp 6 (m68k-ir cpu)) (fw16 sp 8 oldsr)
         (fw32 sp 10 (wrap 32 (+ pc 2)))))
      (:m68010
       ;; SSW: RR 15, IF 13, DF 12, RW 8, FC 2-0
       (with-frame (sp 58)
         (frame-head sp oldsr pc 8 vec)
         (fw16 sp 8 (logior (if (fault-fetch-p code) #x2000 #x1000) (ash rw 8) fc))
         (fw32 sp 10 fa)))
      (:m68020
       ;; SSW: FB 14 RB 12 (stage B, a fetch), DF 8 (a data cycle), RW 6, FC 2-0;
       ;; format B for a fetch, A for data *(unverified choice)*
       (if (fault-fetch-p code)
           (with-frame (sp 92)
             (frame-head sp oldsr pc #xB vec)
             (fw16 sp 10 (logior #x5000 fc))
             (fw32 sp #x24 fa))
           (with-frame (sp 32)
             (frame-head sp oldsr pc #xA vec)
             (fw16 sp 10 (logior #x100 (ash rw 6) fc))
             (fw32 sp 16 fa))))
      (:m68040
       ;; an address error (an odd PC): format 2; an access error: format 7,
       ;; SSW ATC 10 (an MMU fault), RW 8, TM 2-0 (the FC)
       (if (= vec 3)
           (with-frame (sp 12) (frame-head sp oldsr pc 2 vec) (fw32 sp 8 fa))
           (with-frame (sp 60)
             (frame-head sp oldsr pc 7 vec)
             (fw32 sp 8 fa)
             (fw16 sp 12 (logior mmu (ash rw 8) fc))
             (fw32 sp 20 fa))))
      (:m68060
       ;; access error: format 4, 8 the address, 12 the FSLW (RW 24-23: 01
       ;; write 10 read, TM 18-16) *(unverified)*; an MMU fault's IO PF SP WP
       ;; (15 9 8 7, [LINUX-M68K-TRAPS] MMU060_*)
       (if (= vec 3)
           (with-frame (sp 12) (frame-head sp oldsr pc 2 vec) (fw32 sp 8 fa))
           (with-frame (sp 16)
             (frame-head sp oldsr pc 4 vec)
             (fw32 sp 8 fa)
             (fw32 sp 12 (logior mmu (ash (if (= rw 1) 2 1) 23) (ash fc 16))))))
      (t
       ;; CPU32: format C, 8 the address, 16 the instruction's PC, 22 SSW (RW 6, FC 2-0)
       (with-frame (sp 24)
         (frame-head sp oldsr pc #xC vec)
         (fw32 sp 8 fa) (fw32 sp 16 pc)
         (fw16 sp 22 (logior (ash rw 6) fc)))))
    0))

;; deliver the pending exception CODE (exc already cleared); -> 0
(defm68kfn exception ((code (unsigned-byte 16)))
  (let* ((vec (exc-vector code))
         (oldsr (mcall enter))
         (pc (if (post-insn-p code) (m68k-npc cpu) (m68k-pc cpu))))
    (if (or (= vec 2) (= vec 3))
        (mcall fault-frame code oldsr vec)
        (prop-case :frames
          ((:m68000 :scc68070)
           (with-frame (sp 6) (fw16 sp 0 oldsr) (fw32 sp 2 pc)))
          (:m68010
           (with-frame (sp 8) (frame-head sp oldsr pc 0 vec)))
          (t
           (cond ((= code +exc-fp-disabled+)
                  ;; format 4: the EA (not computed: 0) and the instruction's PC
                  (with-frame (sp 16) (frame-head sp oldsr pc 4 vec) (fw32 sp 8 0) (fw32 sp 12 (m68k-pc cpu))))
                 ((format2-p code)
                  ;; the instruction's address; an unimplemented FP instruction's
                  ;; <ea> ([IFPSP060] fpsp.S, fpu.lisp)
                  (with-frame (sp 12) (frame-head sp oldsr pc 2 vec)
                    (fw32 sp 8 (if (= code +exc-fp-unimp+) (m68k-faddr cpu) (m68k-pc cpu)))))
                 (t (with-frame (sp 8) (frame-head sp oldsr pc 0 vec)))))))
    (exit-if-raised)
    (vector-jump vec)
    0))

;; the vector of the acknowledge of LEVEL, in m68k-ivec's encoding: with a
;; machine's bus (the m68k-bus switch, bus.lisp) the acknowledge is its bus
;; cycle, and the device answers; else the state's m68k-ivec
(defmacro iack-vector (level)
  (if (build-has :m68k-bus)
      `(m68k-bus-iack ,level (m68k-ivec cpu))
      `(m68k-ivec cpu)))

;; take interrupt LEVEL; -> 0
(defm68kfn interrupt ((level (unsigned-byte 3)))
  (let* ((iv (iack-vector level))
         (vec (cond ((= iv +ivec-autovector+) (+ 24 level))
                    ((= iv +ivec-spurious+) 24)
                    ((= iv +ivec-uninitialized+) 15)
                    (t (wrap 8 iv))))
         (oldsr (mcall enter))
         (pc (m68k-npc cpu)))
    (set-reg-field sr ipl level)
    (setf (m68k-stop cpu) 0)
    (prop-case :frames
      ((:m68000 :scc68070) (with-frame (sp 6) (fw16 sp 0 oldsr) (fw32 sp 2 pc)))
      (t
       (with-frame (sp 8) (frame-head sp oldsr pc 0 vec))
       (when (and (model-has :msp) (= (reg-field sr m) 1))
         ;; the throwaway frame on the interrupt stack, its SR the one with M cleared
         (mcall set-sr (logand (reg sr) #xEFFF))
         (with-frame (sp 8) (frame-head sp (reg sr) pc 1 vec)))))
    (exit-if-raised)
    (vector-jump vec)
    0))

;; the size of a frame of format FMT in the model, or 0 (not one of its formats)
(defmacro frame-size (fmt &environment env)
  (let ((sizes (ecase (env-model-prop env :frames)
                 ((:m68000 :scc68070) '())
                 (:m68010 '((0 8) (8 58)))
                 (:m68020 '((0 8) (1 8) (2 12) (9 20) (#xA 32) (#xB 92)))
                 (:m68040 '((0 8) (1 8) (2 12) (3 12) (4 16) (7 60)))
                 (:m68060 '((0 8) (2 12) (3 12) (4 16)))
                 (:cpu32 '((0 8) (2 12) (#xC 24))))))
    `(case ,fmt ,@(mapcar (lambda (s) `(,(first s) ,(second s))) sizes) (t 0))))

;; RTE (privileged): the frame's SR and PC, the frame removed by its
;; format; a format the model does not have: a format error (vector 14)
(defm68k rte (:doc "RTE (privileged)")
  (supervisor-only
    (prop-case :frames
      ((:m68000 :scc68070)
       (let* ((sp (reg a 7)) (sr (rd 16 sp)) (to (rd 32 (+ sp 2))))
         (set-reg a 7 (wrap 32 (+ sp 6)))
         (mcall set-sr sr)
         (branch-to to)))
      (t
       (let ((done 0))
         ;; a throwaway frame (format 1) is popped and the RTE goes on with the new stack
         (loop while (= done 0)
               do (let* ((sp (reg a 7)) (sr (rd 16 sp)) (to (rd 32 (+ sp 2)))
                         (fmt (bit-field (rd 16 (+ sp 6)) 12 4))
                         (size (frame-size fmt)))
                    (if (= size 0)
                        (progn (setq done 1) (raise :format-error))
                        (progn
                          (set-reg a 7 (wrap 32 (+ sp size)))
                          (mcall set-sr sr)
                          (unless (= fmt 1)
                            (setq done 1)
                            (branch-to to)))))))))))
