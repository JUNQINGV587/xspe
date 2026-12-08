;;;; ps1.lisp - the PS1's R3000A recompiled: its code and RAM in the map, the time a block takes, the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine's part of the R3000A's recompiler (the MIPS glue is
;;;; mips.lisp, loaded before this). A recompiled run is the interpreter's
;;;; run instruction for instruction, its time too (src/sys/ps1/sched.lisp):
;;;;
;;;;  - Code. A block runs from RAM's first 2 MiB through KUSEG (00000000h),
;;;;    KSEG0 (80000000h) or KSEG1 (A0000000h), never within a block's
;;;;    length of its end (REC-PHYS), and marks the 256-byte lines it read
;;;;    (sys.ps1's *CODE-LINES*): a write to one (any RAM-WRITE: the CPU, DMA,
;;;;    the HLE BIOS) drops the blocks that may hold it before the next block
;;;;    runs (REC-CODE-CHECK), and a store a block makes into one leaves it.
;;;;  - Loads. A load whose address is in RAM (any mirror and segment but
;;;;    KSEG2) reads it natively (REC-MEM-READ); the scratchpad and anything
;;;;    else go to the interpreter's way, which a device's access (a port,
;;;;    the ROM, the expansion regions, KSEG2) leaves the block before: the
;;;;    run loop brings time and the events up to it and steps it (REC-STEP).
;;;;  - Time. Each instruction costs what the interpreter's step charges: its
;;;;    fetch through the instruction cache (sys.ps1's FETCH-CYCLES, the
;;;;    cache's tags changed as the fetches go), its loads' wait (6 for RAM),
;;;;    the multiplier's and the GTE's waits. A block's native instructions
;;;;    are charged after they ran, in order, from the block's start
;;;;    (REC-ACCOUNT): before each instruction the interpreter runs inside
;;;;    the block, which then runs and is charged as a step is (so *NOW* is
;;;;    exact when the multiplier or the GTE reads it), and at the block's
;;;;    end. Nothing else reads the time or the cache inside a block: a
;;;;    device's access leaves it first.
;;;;  - Events and interrupts. A block runs only when the most its
;;;;    instructions but the last could cost (REC-WORST: 7 cycles a fetch, an
;;;;    uncached RAM word; 6 more a load; 45 more an instruction that waits
;;;;    for the multiplier or the GTE, which keep themselves busy 36 and 44
;;;;    cycles at the most, a divide and NCDT, timing3k.lisp) ends
;;;;    before the next event, so every event falls between two blocks as
;;;;    between the same two steps; when no interrupt is pending, no DMA
;;;;    burst runs (a CPU read would wait for it), the cache is not isolated
;;;;    (SR.IsC), no load is in flight (lfv is ldv, as the step leaves it but
;;;;    after a load to r0) and the pc is no delay slot. Inside,
;;;;    only an instruction the interpreter runs can make an interrupt
;;;;    pending (MTC0, RFE): the block leaves after it.
;;;;
;;;; The run loop's step (sys.ps1's PS1-CPU-RUN, redefined here) runs one
;;;; block, or one step when none may run.

(in-package :rec)

(defun rec-phys (pc)
  "the physical address of PC when a block may start there: aligned code in
   RAM's first 2 MiB through KUSEG, KSEG0 or KSEG1, a whole block's length
   (+rec-max-insns+ words) before its end, else #xFFFFFFFF"
  (declare (type u64 pc))
  (let ((seg (logand pc #xE0000000)) (p (logand pc #x1FFFFFFF)))
    (if (and (or (= seg 0) (= seg #x80000000) (= seg #xA0000000))
             (< p (- #x200000 (* 4 +rec-max-insns+))) (= (logand pc 3) 0))
        p
        #xFFFFFFFF)))

(defun rec-fetch (addr)
  "the instruction word at ADDR (a block's: RAM, REC-PHYS); its line marked"
  (declare (type u64 addr))
  (let ((p (logand addr #x1FFFFC)))
    (setf (aref sys.ps1::*code-lines* (ash p -8)) 1)
    (sys.ps1::ram-read32 p)))

;;; A load from RAM. The machine's map (src/sys/ps1/bus.lisp): an address
;;; below C0000000h whose physical one (AND 1FFFFFFFh) is below 800000h is
;;; RAM, mirrored every 2 MiB: guest memory's host address + (address AND
;;; 1FFFFFh) (REC-X86-MEM's operand), its bytes in the guest's order, which
;;; is the host's (little-endian). The read is zero-extended, as the value's
;;; plans take it (:reg +LOADED-REG+).
(defun rec-mem-read (n)
  "the N-bit load at the address in the kept register (REC-LOAD-ADDR's): out
   to the interpreter's way (REC-OUT) unless it is RAM's and aligned; read
   into the kept register"
  (declare (type u32 n))
  (let ((k0 (aref *rec-kept* 0)) (k1 (rec-temp)))
    (declare (type u8 k0 k1))
    (rec-x86 (rec-form cmp.r/m32.imm32) 0 k0 0 #xC0000000)
    (rec-out (rec-form jae.rel32))
    (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 #x1F800000)
    (rec-out (rec-form jne.rel32))
    (when (> n 8)
      (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
      (rec-out (rec-form jne.rel32)))
    (rec-x86 (rec-form mov.r32.r/m32) k1 k0 0 0)
    (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #x1FFFFF)
    (case n
      (8 (rec-x86-mem (rec-form movzx.r32.r/m8) k0 k1 0 0))
      (16 (rec-x86-mem (rec-form movzx.r32.r/m16) k0 k1 0 0))
      (t (rec-x86-mem (rec-form mov.r32.r/m32) k0 k1 0 0))))
  nil)

;;; ---- time ----------------------------------------------------------------------------------------

(declaim (type u32 *rec-blk-pc* *rec-acc*) (type u64 *rec-blk-loads*))
(defparameter *rec-blk-pc* 0 "the address of the block that runs")
(defparameter *rec-blk-loads* 0 "its loads with a native way (REC-LOAD-MASK's, bit i the i-th)")
(defparameter *rec-acc* 0 "its instructions charged so far (REC-ACCOUNT)")

(defmacro define-ps1-slot-tables ()
  "a block's loads with a native way and its worst cost (REC-WORST), by its slot in the table"
  (let ((n (ash 1 (rec-slot-bits))))
    `(progn
       (declaim (type (simple-array u64 (,n)) *rec-loads*) (type (simple-array u32 (,n)) *rec-worst*))
       (defparameter *rec-loads* (make-array ,n :element-type '(unsigned-byte 64) :initial-element 0)
         "the loads with a native way of the block in each slot (bit i: its i-th instruction)")
       (defparameter *rec-worst* (make-array ,n :element-type '(unsigned-byte 32) :initial-element 0)
         "the most cycles the instructions of the block in each slot but its last may take (REC-WORST)"))))

(define-ps1-slot-tables)

(defun rec-account (upto)
  "the running block's instructions from *REC-ACC* to UPTO (not included)
   ran natively: each one's cycles on *NOW*, as the interpreter's step
   charges them (sys.ps1's PS1-CPU-CHARGE): its fetch through the cache, and
   a load's 6 (RAM's); with --cpi N, N. The step's own record of the last
   one (its fetch's and its loads' cycles, its word) as the step leaves it"
  (declare (type u32 upto))
  (let ((f 0) (d 0) (a 0))
    (declare (type u32 f d a))
    (loop
      (when (>= *rec-acc* upto) (return))
      (setq a (wrap 32 (+ *rec-blk-pc* (* 4 *rec-acc*)))
            f (sys.ps1::fetch-cycles a (logand a #x1FFFFFFF))
            d (if (logbitp *rec-acc* *rec-blk-loads*) 6 0))
      (setq sys.ps1::*now* (+ sys.ps1::*now* (if (= sys.ps1::*cpi* 0) (+ f d) sys.ps1::*cpi*)))
      (setq *rec-acc* (+ *rec-acc* 1)))
    (unless (= f 0)
      (setq sys.ps1::*fetch-cycles* f sys.ps1::*data-cycles* d
            sys.ps1::*fetch-word* (sys.ps1::ram-read32 (logand a #x1FFFFC)))))
  nil)

(defun rec-worst (pc len)
  "the most cycles the first LEN - 1 instructions of the block at PC may
   take (header): with --cpi N, N each"
  (declare (type u64 pc) (type u32 len))
  (let ((sum 0))
    (declare (type u32 sum))
    (dotimes (j (- len 1))
      (let* ((w (rec-fetch (wrap 32 (+ pc (* 4 j))))) (op (ash w -26)))
        (declare (type u32 w op))
        (setq sum (+ sum (if (= sys.ps1::*cpi* 0)
                             (+ 7
                                ;; a load (LB LH LWL LW LBU LHU LWR, LWC2)
                                (if (or (and (>= op #x20) (<= op #x26)) (= op #x32)) 6 0)
                                (if (or (= (isa.mips::r3k-reads-hilo w) 1) (= (isa.mips::r3k-waits-gte w) 1)) 45 0))
                             sys.ps1::*cpi*)))))
    sum))

;;; ---- the step entry ----------------------------------------------------------------------------------

;; the interpreter for one instruction, called from recompiled code: one
;; step at (mips-pc cpu) (pc, npc and nnpc made exact by the block), with
;; the block's native instructions before it charged first and its own
;; cycles after it (header); true when the block must be left: an
;; exception, the instruction went elsewhere than the next one, it wrote
;; translated code, or an interrupt is pending (the run loop takes it before
;; the next step). INSN, the word, is decoded again by the step. A device's
;; access is not run: the block leaves before it.
(declaim (type u8 *rec-unrun* *rec-step-next*) (type u64 *rec-io-exits* *rec-worst-steps*))
(defparameter *rec-unrun* 0 "1: the block left before its last instruction (REC-STEP)")
(defparameter *rec-step-next* 0 "1: the run loop steps the next instruction (one a block left unrun)")
(defparameter *rec-io-exits* 0 "blocks left before a load or store of a device")
(defparameter *rec-worst-steps* 0 "steps run because a block's worst cost passed the next event")

(defun rec-io-p (insn cpu)
  "does INSN, a load or store, access anything but RAM and the scratchpad (a
   port, the ROM, an expansion region, KSEG2)? (1 from REC-VADDR: no access)"
  (declare (type u32 insn) (type isa.mips::mips cpu))
  (let ((v (rec-vaddr insn cpu)))
    (declare (type u64 v))
    (and (/= v 1)
         (let ((a (wrap 32 v)))
           (or (>= a #xC0000000)
               (let ((p (logand a #x1FFFFFFF)))
                 (not (or (< p #x800000) (and (>= p #x1F800000) (< p #x1F800400))))))))))

(define-entry rec-step "rec_step" (cpu insn)
  (declare (type isa.mips::mips cpu) (type u32 insn))
  (let* ((pc (isa.mips::mips-pc cpu)) (i (ash (wrap 32 (- pc *rec-blk-pc*)) -2)))
    (declare (type u32 pc i))
    (rec-account i)
    (if (rec-io-p insn cpu)
        (progn (setq *rec-unrun* 1 *rec-io-exits* (+ *rec-io-exits* 1))
               t)
        (progn
          (setq sys.ps1::*fetch-cycles* 1 sys.ps1::*data-cycles* 0 sys.ps1::*fetch-word* 0)
          (isa.mips::r3000a-step cpu)
          (sys.ps1::ps1-cpu-charge cpu)
          (setq *rec-acc* (+ i 1))
          (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
              ;; a store into translated code (the next instruction may be new)
              (/= sys.ps1::*code-ndirty* 0) (/= sys.ps1::*code-overflow* 0)
              (isa.mips::r3000a-interrupt-pending-p cpu))))))

(defun rec-step-address (insn)
  (declare (type u32 insn) (ignore insn))
  (entry-address rec-step))

;; a block of R3000A code: uint32_t (*)(mips *cpu, uint8_t *mem) -> the
;; instructions run. A Lisp runs no machine code: the reference interprets
;; the instructions the block was made from, with its exit rules.
(defhost host-code-run ((entry u32) (cpu isa.mips::mips)) u32
  (rec-reference-run entry cpu))

(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (isa.mips::mips-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (isa.mips::mips-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu (rec-fetch (isa.mips::mips-pc cpu))) (return n)))))

;;; ---- the PS1's run loop ------------------------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the machine interprets, as without src/rec")
(declaim (type u64 *rec-dropped*))
(defparameter *rec-dropped* 0 "code lines whose blocks were dropped (REC-CODE-CHECK)")

(defun rec-code-check ()
  "drop the blocks whose code may have changed (sys.ps1's *CODE-DIRTY*): a
   block holds at most +REC-MAX-INSNS+ words, so those that start up to that
   far before a written line, through its end, in KUSEG, KSEG0 and KSEG1;
   every block when the queue overflowed"
  (when (/= sys.ps1::*code-overflow* 0)
    (rec-reset)
    (dotimes (i 8192) (setf (aref sys.ps1::*code-lines* i) 0))
    (setq sys.ps1::*code-overflow* 0 sys.ps1::*code-ndirty* 0 *rec-resets* (+ *rec-resets* 1)))
  (dotimes (k sys.ps1::*code-ndirty*)
    (let* ((p (ash (aref sys.ps1::*code-dirty* k) 8))
           (from (if (> p (* 4 +rec-max-insns+)) (- p (* 4 +rec-max-insns+)) 0)))
      (declare (type u32 p from))
      (loop for a of-type u32 from from below (+ p 256) by 4
            do (rec-drop a)
               (rec-drop (logior #x80000000 a))
               (rec-drop (logior #xA0000000 a)))
      (setq *rec-dropped* (+ *rec-dropped* 1))))
  (setq sys.ps1::*code-ndirty* 0)
  nil)

(defun rec-may-run-p (cpu)
  "may a block run at the pc (header)?"
  (declare (type isa.mips::mips cpu))
  (and (= *rec-enabled* 1) (= *rec-step-next* 0)
       (= (isa.mips::mips-bd cpu) 0) (= (isa.mips::mips-bt cpu) 0) (= (isa.mips::mips-ldr cpu) 0)
       ;; lfv is the step's copy of ldv: they differ only after a load to r0, which the next step evens
       (= (isa.mips::mips-lfv cpu) (isa.mips::mips-ldv cpu))
       (/= (rec-phys (isa.mips::mips-pc cpu)) #xFFFFFFFF)
       (not (logbitp 16 (aref (isa.mips::mips-cop0 cpu) 12)))
       (<= sys.ps1::*dma-busy-until* sys.ps1::*now*)
       (not (isa.mips::r3000a-interrupt-pending-p cpu))))

(defun rec-run-block (cpu)
  "the block at the pc, when its worst cost ends before the next event, else
   one step: its instructions charged and counted, an exception it left
   taken"
  (declare (type isa.mips::mips cpu))
  (rec-code-check)
  (let* ((pc (isa.mips::mips-pc cpu)) (made *rec-blocks*) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (declare (type u32 pc slot len) (type u64 made))
    (unless (= made *rec-blocks*)
      ;; translated now: its loads and its worst cost
      (setf (aref *rec-loads* slot) *rec-load-mask*
            (aref *rec-worst* slot) (rec-worst pc len)))
    (cond
      ;; an instruction no block holds (JR, a branch with no plan) at the pc
      ((= len 0) (sys.ps1::ps1-cpu-step cpu))
      ((>= (+ sys.ps1::*now* (aref *rec-worst* slot)) sys.ps1::*next-event*)
       (setq *rec-worst-steps* (+ *rec-worst-steps* 1))
       (sys.ps1::ps1-cpu-step cpu))
      (t
       (setq *rec-blk-pc* pc *rec-blk-loads* (aref *rec-loads* slot) *rec-acc* 0
             *rec-entered* (+ *rec-entered* 1))
       (let ((n (host-code-run (aref *rec-entry* slot) cpu)))
         (declare (type u32 n))
         (when (= *rec-unrun* 1)
           ;; it left before its last instruction, a device's access
           (setq *rec-unrun* 0 n (- n 1) *rec-step-next* 1))
         (rec-account n)
         (rec-count-run slot n)
         (setq sys.ps1::*insns* (+ sys.ps1::*insns* n))
         (unless (= (isa.mips::mips-exc cpu) 0)
           (isa.mips::r3000a-take-exception cpu))))))
  nil)

;; sys.ps1's PS1-CPU-RUN (sched.lisp): a block when one may run, else one step
(defun sys.ps1::ps1-cpu-run (cpu)
  (declare (type isa.mips::mips cpu))
  (if (rec-may-run-p cpu)
      (rec-run-block cpu)
      (progn (setq *rec-step-next* 0)
             (sys.ps1::ps1-cpu-step cpu))))

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (host-write-string "rec: blocks ") (host-write-udec *rec-blocks*)
  (host-write-string " (") (host-write-udec *rec-native*) (host-write-string " native, ")
  (host-write-udec *rec-fallback*) (host-write-string " interpreter calls), resets ") (host-write-udec *rec-resets*)
  (host-write-string ", lines dropped ") (host-write-udec *rec-dropped*)
  (host-write-string ", branches ") (host-write-udec *rec-branches*)
  (host-write-string " (native slots ") (host-write-udec *rec-slots-native*) (host-write-string ")")
  (host-write-string ", device exits ") (host-write-udec *rec-io-exits*)
  (host-write-string "; ran ") (host-write-udec (rec-entered)) (host-write-string " blocks, ")
  (host-write-udec (rec-ran)) (host-write-string " instructions (") (host-write-udec (rec-ran-native))
  (host-write-string " native), stepped ") (host-write-udec (- sys.ps1::*insns* (rec-ran)))
  (host-write-string " (for an event ") (host-write-udec *rec-worst-steps*) (host-write-string ")")
  (host-newline)
  nil)
