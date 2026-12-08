;;;; ps2.lisp - the PS2's R5900 recompiled: its code and RAM in the map, the step entry, the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine's part of the EE's recompiler (the MIPS glue is mips.lisp,
;;;; loaded before this). The EE's time is its instructions (sys.ps2's
;;;; run.lisp: a slice of them at +ee-cpi+ cycles each, the events and
;;;; interrupts between two slices), so a block runs when it fits in what is
;;;; left of the slice, and a recompiled run is the interpreted one
;;;; instruction for instruction:
;;;;
;;;;  - Code. A block runs from RAM through the user segment's first 32 MiB
;;;;    (00000000h) or kseg0 (80000000h), never within a block's length of
;;;;    RAM's end (REC-PHYS), and marks the 256-byte lines it read (sys.ps2's
;;;;    *CODE-LINES*): any write into one (the EE's stores, DMA, the IPU, the
;;;;    SIF, the IOP's modules, the kernel: mem.lisp) drops the blocks that
;;;;    may hold it before the next block runs (REC-CODE-CHECK), and a block
;;;;    that stores into one leaves.
;;;;  - Loads. A load whose address is in RAM through the segments 00000000h
;;;;    and 20000000h (any of RAM's mirrors there, sys.ps2's EE-MAP) reads it
;;;;    natively (REC-MEM-READ); the scratchpad, the registers, the other
;;;;    segments are the interpreter's, inside the block.
;;;;  - The clock in a slice. The step counts each instruction in
;;;;    mips-retired, which the machine's clock reads in the middle of a slice
;;;;    (sys.ps2's EE-NOW: a timer's register, COP0's Count): before each
;;;;    instruction the interpreter runs in a block, and at its end, the
;;;;    count is the run's start's plus the instructions the run ran before
;;;;    it, which the block hands the step (block.lisp's REC-STEP-POS-P): a
;;;;    run goes on from block to block through their links.
;;;;  - VU0. After VCALLMS, the next 32-bit read of the bus runs VU0's
;;;;    program first (sys.ps2's vu.lisp); a block leaves after an interpreted
;;;;    instruction that starts one, and none starts while one waits.
;;;;
;;;; The run loop's steps (sys.ps2's CPU-STEPS, redefined here) run blocks one
;;;; after another while they fit, and step the instructions no block holds.
;;;; The blocks link (block.lisp's header): a block's normal end goes on into
;;;; the next within what is left of the slice, as the run loop would run it
;;;; there, since a normal end leaves what the loop asks of a block's start
;;;; (REC-MAY-RUN-P): no delay slot (the branch's slot ran in the block), no
;;;; VU0 program waiting (an interpreted VCALLMS leaves), a stored line (a
;;;; store into code leaves; its blocks are dropped and unlinked before the
;;;; next run), RAM code (a linked block was made at the loop's pc).

(in-package :rec)

(defun rec-phys (pc)
  "the physical address of PC when a block may start there: aligned code in
   RAM through 00000000h or 80000000h (no mirror), a whole block's length
   (+rec-max-insns+ words) before its end, else #xFFFFFFFF"
  (declare (type u64 pc))
  (let ((p (logand pc #x7FFFFFFF)))
    (if (and (or (< pc #x2000000) (and (>= pc #x80000000) (< pc #x82000000)))
             (< p (- #x2000000 (* 4 +rec-max-insns+))) (= (logand pc 3) 0))
        p
        #xFFFFFFFF)))

(defun rec-fetch (addr)
  "the instruction word at ADDR (a block's: RAM, REC-PHYS); its line marked"
  (declare (type u64 addr))
  (let ((p (logand addr #x1FFFFFC)))
    (setf (aref sys.ps2::*code-lines* (ash p -8)) 1)
    (bswap 32 (mem-read 32 p))))

;;; A load from RAM. The machine's map (src/sys/ps2/mem.lisp): an address of
;;; the segments 00000000h and 20000000h (bits 31, 30 and 28 clear) is RAM,
;;; mirrored every 32 MiB, at guest memory's host address + the address AND
;;; 1FFFFFFh (REC-X86-MEM's operand), its bytes in the guest's order, which
;;; is the host's (little-endian). The read is zero-extended, as the value's
;;; plans take it (:reg +LOADED-REG+).
(defun rec-mem-read (n)
  "the N-bit load at the address in the kept register (REC-LOAD-ADDR's): out
   to the interpreter's way (REC-OUT) unless it is RAM's as above and
   aligned; read into the kept register"
  (declare (type u32 n))
  (let ((k0 (aref *rec-kept* 0)) (k1 (rec-temp)))
    (declare (type u8 k0 k1))
    (when (> n 8)
      (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
      (rec-out (rec-form jne.rel32)))
    (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 #xD0000000)
    (rec-out (rec-form jne.rel32))
    (rec-x86 (rec-form mov.r32.r/m32) k1 k0 0 0)
    (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #x1FFFFFF)
    (case n
      (8 (rec-x86-mem (rec-form movzx.r32.r/m8) k0 k1 0 0))
      (16 (rec-x86-mem (rec-form movzx.r32.r/m16) k0 k1 0 0))
      (32 (rec-x86-mem (rec-form mov.r32.r/m32) k0 k1 0 0))
      (t (rec-x86-mem (rec-form mov.r64.r/m64) k0 k1 0 0))))
  nil)

;;; ---- the step entry ----------------------------------------------------------------------------------

(declaim (type u64 *rec-blk-retired*))
(defparameter *rec-blk-retired* 0 "mips-retired as the running run of blocks started")

(defmacro rec-vu0-waits-p (cpu)
  "is a VU0 program started by VCALLMS waiting for the next read of the bus (sys.ps2's MIPS-BUS-READ32)?"
  `(logbitp 0 (aref (isa.mips::mips-cop2c ,cpu) 29)))

;; the interpreter for one instruction, called from recompiled code: one
;; step at (mips-pc cpu) (pc, npc and nnpc made exact by the block), the
;; instructions retired before it counted, POS of them in the run (header);
;; true when the block must be left: an exception, the instruction went
;; elsewhere than the next one, it wrote translated code, or it started a
;; VU0 program. INSN, the word, is decoded again by the step.
(define-entry rec-step "rec_step" (cpu insn pos)
  (declare (type isa.mips::mips cpu) (type u32 insn pos) (ignore insn))
  (let ((pc (isa.mips::mips-pc cpu)))
    (declare (type u32 pc))
    (setf (isa.mips::mips-retired cpu) (wrap 64 (+ *rec-blk-retired* pos)))
    (isa.mips::r5900-step cpu)
    (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
        ;; a store into translated code (the next instruction may be new)
        (/= sys.ps2::*code-ndirty* 0) (/= sys.ps2::*code-overflow* 0)
        (rec-vu0-waits-p cpu))))

(defun rec-step-address (insn)
  (declare (type u32 insn) (ignore insn))
  (entry-address rec-step))

;; a block of R5900 code: uint32_t (*)(mips *cpu, uint8_t *mem, chain *c) ->
;; the instructions run (hosts.lisp). The blocks link (the header), and an
;; interpreted instruction's entry takes its place in the run. A Lisp runs
;; no machine code: the reference interprets the instructions the blocks
;; were made from, with their exit rules.
(defun rec-links-p () t)
(defun rec-step-pos-p () t)

(define-rec-reference-links isa.mips::mips (isa.mips::mips-pc cpu)
  (rec-step cpu (rec-fetch (isa.mips::mips-pc cpu)) n))

(defhost host-code-run-chain ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rec-reference-links entry cpu left))

;;; ---- the PS2's run loop ------------------------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the machine interprets, as without src/rec")
(declaim (type u64 *rec-dropped* *rec-fit-steps*))
(defparameter *rec-dropped* 0 "code lines whose blocks were dropped (REC-CODE-CHECK)")
(defparameter *rec-fit-steps* 0 "steps run because a block did not fit in what was left of the slice")

(defun rec-code-check ()
  "drop the blocks whose code may have changed (sys.ps2's *CODE-DIRTY*): a
   block holds at most +REC-MAX-INSNS+ words, so those that start up to that
   far before a written line, through its end, at 00000000h and 80000000h;
   every block when the queue overflowed"
  (when (/= sys.ps2::*code-overflow* 0)
    (rec-reset)
    (dotimes (i 131072) (setf (aref sys.ps2::*code-lines* i) 0))
    (setq sys.ps2::*code-overflow* 0 sys.ps2::*code-ndirty* 0 *rec-resets* (+ *rec-resets* 1)))
  (dotimes (k sys.ps2::*code-ndirty*)
    (let* ((p (ash (aref sys.ps2::*code-dirty* k) 8))
           (from (if (> p (* 4 +rec-max-insns+)) (- p (* 4 +rec-max-insns+)) 0)))
      (declare (type u32 p from))
      (loop for a of-type u32 from from below (+ p 256) by 4
            do (rec-drop a)
               (rec-drop (logior #x80000000 a)))
      (setq *rec-dropped* (+ *rec-dropped* 1))))
  (setq sys.ps2::*code-ndirty* 0)
  (rec-unlink-dropped)
  nil)

(defun rec-may-run-p (cpu)
  "may a block run at the pc (header)?"
  (declare (type isa.mips::mips cpu))
  (and (= *rec-enabled* 1) (= (isa.mips::mips-bd cpu) 0) (not (rec-vu0-waits-p cpu))
       (/= (rec-phys (isa.mips::mips-pc cpu)) #xFFFFFFFF)))

;; sys.ps2's CPU-STEPS (run.lisp): blocks one after another, and those they
;; link to, while they fit in MAX, else one step, until an exception -> the
;; instructions run
(defun sys.ps2::cpu-steps (cpu max)
  (declare (type isa.mips::mips cpu) (type u32 max))
  (if (= *rec-enabled* 0)
      (isa.mips::r5900-run cpu #xFFFFFFFF max)
      (let ((total 0))
        (declare (type u32 total))
        (loop
          (when (or (>= total max) (/= (isa.mips::mips-exc cpu) 0)) (return total))
          (rec-code-check)
          (let ((ran 0))
            (declare (type u32 ran))
            (if (rec-may-run-p cpu)
                (let* ((pc (isa.mips::mips-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
                  (declare (type u32 slot len))
                  (rec-link-after pc slot len)
                  (cond ((= len 0))
                        ((> len (- max total)) (setq *rec-fit-steps* (+ *rec-fit-steps* 1)))
                        (t (setq *rec-entered* (+ *rec-entered* 1)
                                 *rec-blk-retired* (isa.mips::mips-retired cpu))
                           (let ((n (host-code-run-chain (aref *rec-entry* slot) cpu (- max total))))
                             (declare (type u32 n))
                             (setq ran (rec-count-chain len n (isa.mips::mips-pc cpu))))
                           (setf (isa.mips::mips-retired cpu) (wrap 64 (+ *rec-blk-retired* ran))))))
                (rec-link-forget))
            (when (= ran 0)
              (isa.mips::r5900-step cpu)
              (setq ran 1))
            (setq total (+ total ran)))))))

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (host-write-string "rec: blocks ") (host-write-udec *rec-blocks*)
  (host-write-string " (") (host-write-udec *rec-native*) (host-write-string " native, ")
  (host-write-udec *rec-fallback*) (host-write-string " interpreter calls), resets ") (host-write-udec *rec-resets*)
  (host-write-string ", lines dropped ") (host-write-udec *rec-dropped*)
  (host-write-string ", branches ") (host-write-udec *rec-branches*)
  (host-write-string " (native slots ") (host-write-udec *rec-slots-native*) (host-write-string ")")
  (host-write-string "; entered blocks ") (host-write-udec (rec-entered)) (host-write-string " times (")
  (host-write-udec (rec-linked)) (host-write-string " went on through links; cells emptied for a dropped block ")
  (host-write-udec *rec-unlinked*) (host-write-string "), ran ")
  (host-write-udec (rec-ran)) (host-write-string " instructions (") (host-write-udec (rec-ran-native))
  (host-write-string " native), stepped ") (host-write-udec (- sys.ps2::*ee-insns* (rec-ran)))
  (host-write-string " (a block too long for the slice's rest ") (host-write-udec *rec-fit-steps*)
  (host-write-string ")")
  (host-newline)
  nil)
