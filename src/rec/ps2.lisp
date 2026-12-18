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
;;;;    and 20000000h (any of RAM's mirrors there, sys.ps2's EE-MAP) or in the
;;;;    scratchpad reads it natively (REC-MEM-READ); the registers and the
;;;;    other segments are the interpreter's, inside the block.
;;;;  - Stores. A store to the scratchpad or to RAM where a load reads it
;;;;    writes it natively (REC-MEM-WRITE); a store to RAM first tests its
;;;;    code line, and one that a block holds code of is the interpreter's,
;;;;    as a store elsewhere is, inside the block.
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
    (sys.ps2::code-mark p)
    (bswap 32 (mem-read 32 p))))

;;; A load from RAM. The machine's map (src/sys/ps2/mem.lisp): an address of
;;; the segments 00000000h and 20000000h (bits 31, 30 and 28 clear) is RAM,
;;; mirrored every 32 MiB, at guest memory's host address + the address AND
;;; 1FFFFFFh (REC-X86-MEM's operand), its bytes in the guest's order, which
;;; is the host's (little-endian). The scratchpad, 16 KiB at 70000000h, is
;;; held in guest memory at that same address (mem.lisp, +SPR-FLAT+): a load
;;; there reads it natively too (the window step). The read is zero-extended,
;;; as the value's plans take it (:reg +LOADED-REG+).
(define-rec-ram-read :align (:window #x70000000 #x4000) (:clear #xD0000000) (:mask #x1FFFFFF))
;; A store is written natively where a load is read (mips.lisp, DEFINE-REC-RAM-WRITE): the EE's bus writes RAM
;; and the scratchpad as guest memory, nothing else but RAM's code lines (mem.lisp, EE-BUS-WRITE, CODE-WRITE).
;; No block runs from the scratchpad (REC-PHYS: RAM only), so a store there changes no code; a store to RAM
;; tests the line it writes (the code step: a line a block holds code of goes the interpreter's way, which drops
;; the blocks). Any other address is the interpreter's, inside the block.
(define-rec-ram-write :align (:window #x70000000 #x4000) (:clear #xD0000000) (:mask #x1FFFFFF) (:code :sys.ps2))

;;; ---- the step entry ----------------------------------------------------------------------------------

(declaim (type u64 *rec-blk-retired*))
(defparameter *rec-blk-retired* 0 "mips-retired as the running run of blocks started")

(defmacro rec-vu0-waits-p (cpu)
  "is a VU0 program started by VCALLMS waiting for the next read of the bus (sys.ps2's MIPS-BUS-READ32)?"
  `(logbitp 0 (aref (isa.mips::mips-cop2c ,cpu) 29)))

;; the interpreter for one instruction, called from recompiled code: FORM, a
;; step of it at (mips-pc cpu) (pc, npc and nnpc made exact by the block),
;; the instructions retired before it counted, POS of them in the run
;; (header); true when the block must be left: an exception, the
;; instruction went elsewhere than the next one, it wrote translated code,
;; or it started a VU0 program
(defmacro rec-step-body (form)
  `(let ((pc (isa.mips::mips-pc cpu)))
     (declare (type u32 pc))
     (setf (isa.mips::mips-retired cpu) (wrap 64 (+ *rec-blk-retired* pos)))
     (setq *rec-calls-run* (+ *rec-calls-run* 1))
     ,form
     (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
         ;; a store into translated code (the next instruction may be new)
         (/= sys.ps2::*code-ndirty* 0) (/= sys.ps2::*code-overflow* 0)
         (rec-vu0-waits-p cpu))))

;; the whole step, which fetches INSN again and decodes it: for a word no
;; instruction decodes, and for the reference (below)
(define-entry rec-step "rec_step" (cpu insn pos)
  (declare (type isa.mips::mips cpu) (type u32 insn pos) (ignore insn))
  (rec-step-body (isa.mips::r5900-step cpu)))

;; each instruction's own entry, its word decoded when the block was made
;; (mips.lisp, DEFINE-MIPS-REC-STEPS: no fetch, no decoding switch)
(define-mips-rec-steps :r5900 rec-step rec-step-body)

;; a block of R5900 code: uint32_t (*)(mips *cpu, uint8_t *mem, chain *c) ->
;; the instructions run (hosts.lisp). The blocks link (the header), and an
;; interpreted instruction's entry takes its place in the run. A Lisp runs
;; no machine code: the reference interprets the instructions the blocks
;; were made from, with their exit rules.
(defun rec-links-p () t)
(defun rec-link-ways () 2)
(defun rec-step-pos-p () t)

(define-rec-reference-links isa.mips::mips (isa.mips::mips-pc cpu)
  (rec-step cpu (rec-fetch (isa.mips::mips-pc cpu)) n))

(defhost host-code-run-chain ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rec-reference-links entry cpu left))

;;; ---- the PS2's run loop ------------------------------------------------------------------------

;; sys.ps2's CPU-STEPS: blocks one after another, and those they link to, while they fit in MAX, else one
;; step, until an exception -> the instructions run (block.lisp, DEFINE-REC-SLICE-STEPS)
(define-rec-slice-steps sys.ps2::cpu-steps isa.mips::mips :run isa.mips::r5900-run :step isa.mips::r5900-step :retired (isa.mips::mips-retired cpu))

;; the drop of the blocks of a written code line, from the machine's DEFINE-CODE-WATCH (block.lisp)
(define-rec-code-check :sys.ps2 isa.mips::mips)

(defun rec-may-run-p (cpu)
  "may a block run at the pc (header)?"
  (declare (type isa.mips::mips cpu))
  (and (= *rec-enabled* 1) (rec-boundary-clear-p isa.mips::mips cpu) (not (rec-vu0-waits-p cpu))
       (/= (rec-phys (isa.mips::mips-pc cpu)) #xFFFFFFFF)))

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (rec-say-blocks) (rec-say-mips-code)
  (host-write-string "; ") (rec-say-chains)
  (host-write-string "), interpreter calls ") (host-write-udec *rec-calls-run*)
  (host-write-string ", stepped ") (host-write-udec (- sys.ps2::*ee-insns* (rec-ran)))
  (host-write-string " (a block too long for the slice's rest ") (host-write-udec *rec-fit-steps*)
  (host-write-string ")")
  (host-newline)
  nil)
