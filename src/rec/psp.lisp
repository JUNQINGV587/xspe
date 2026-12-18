;;;; psp.lisp - the PSP's Allegrex recompiled: its code and RAM in the map, the step entry, the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine's part of the Allegrex's recompiler (the MIPS glue is
;;;; mips.lisp, loaded before this). The PSP's time is its instructions
;;;; (sys.psp's cpu.lisp: the clock is them at +cpu-hz+, the vblank comes
;;;; between two runs of the CPU), so a block runs when it fits in what is
;;;; left of the run's instructions, and a recompiled run is the interpreted
;;;; one instruction for instruction:
;;;;
;;;;  - Code. A block runs from RAM through the cached segments (00000000h,
;;;;    80000000h: the kernel's), never within a block's length of RAM's end
;;;;    (REC-PHYS), and marks the 256-byte lines it read (sys.psp's
;;;;    *CODE-LINES*): a store of the CPU into one drops the blocks that may
;;;;    hold it before the next block runs (REC-CODE-CHECK), and a block that
;;;;    stores into one leaves; an HLE call's stores count as the CPU's
;;;;    (bus.lisp, HLE-WRITE). The loader writes its code before the CPU runs.
;;;;  - Loads. A load whose address is in RAM (any of its eight mirrors,
;;;;    sys.psp's PSP-MAP) reads it natively (REC-MEM-READ); VRAM, the
;;;;    scratchpad and an address with nothing (a bus error) are the
;;;;    interpreter's, inside the block: the map has no device.
;;;;  - The Allegrex's own state. A block starts with no FPU compare's hazard
;;;;    counting down (fcch, allegrex.lisp: the step counts it, a native
;;;;    instruction does not) and outside a taken branch's slot (slotk), and
;;;;    leaves after an instruction the interpreter runs that starts the
;;;;    hazard (a compare). Its branch and slot leave bd, slotk and slota as
;;;;    the steps do (mips.lisp, "The branch at a block's end").
;;;;
;;;; The run loop's steps (sys.psp's CPU-STEPS, redefined here) run blocks one
;;;; after another while they fit, and step the instructions no block holds.
;;;; The blocks link (block.lisp's header): a block's normal end goes on into
;;;; the next within what is left of the run's instructions, as the run loop
;;;; would run it there, since a normal end leaves what the loop asks of a
;;;; block's start (REC-MAY-RUN-P): no delay slot (the branch's slot ran in
;;;; the block), no hazard (an interpreted compare that starts one leaves),
;;;; a stored line (a store into code leaves; its blocks are dropped and
;;;; unlinked before the next run), RAM code (a linked block was made at the
;;;; run loop's pc, which REC-PHYS passed).

(in-package :rec)

(defun rec-phys (pc)
  "the physical address of PC when a block may start there: aligned code in
   RAM through the segments 00000000h or 80000000h, a whole block's length
   (+rec-max-insns+ words) before its end, else #xFFFFFFFF"
  (declare (type u64 pc))
  (let ((seg (logand pc #xE0000000)) (p (logand pc #x1FFFFFFF)))
    (if (and (or (= seg 0) (= seg #x80000000)) (>= p sys.psp:+ram-base+)
             (< p (- sys.psp:+ram-end+ (* 4 +rec-max-insns+))) (= (logand pc 3) 0))
        p
        #xFFFFFFFF)))

(defun rec-fetch (addr)
  "the instruction word at ADDR (a block's: RAM, REC-PHYS); its line marked"
  (declare (type u64 addr))
  (let ((p (logand addr #x1FFFFFFC)))
    (sys.psp::code-mark p)
    (mem-read 32 p :le)))

;;; A load from RAM. The machine's map (src/sys/psp/bus.lisp): an address
;;; whose physical one (AND 1FFFFFFFh: its kernel, uncached and mirror bits
;;; dropped) is in RAM is at guest memory's host address + that physical
;;; address (REC-X86-MEM's operand), its bytes in the guest's order, which is
;;; the host's (little-endian). The read is zero-extended, as the value's
;;; plans take it (:reg +LOADED-REG+).
(define-rec-ram-read :align (:mask #x1FFFFFFF) (:in #x08000000 #x0A000000)) ; sys.psp:+ram-base+, +ram-end+
;; a store through the map: none (mips.lisp, DEFINE-REC-RAM-WRITE: RAM holds code)
(define-rec-ram-write)

;;; ---- the step entry ----------------------------------------------------------------------------------

;; the interpreter for one instruction, called from recompiled code: one
;; step at (mips-pc cpu) (pc, npc and nnpc made exact by the block); true
;; when the block must be left: an exception, the instruction went
;; elsewhere than the next one, it wrote translated code, or it started an
;; FPU compare's hazard (header).
(defmacro rec-step-body (form)
  `(let ((pc (isa.mips::mips-pc cpu)))
     (declare (type u32 pc))
     ,form
     (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
         ;; a store into translated code (the next instruction may be new)
         (/= sys.psp::*code-ndirty* 0) (/= sys.psp::*code-overflow* 0)
         (/= (isa.mips::mips-fcch cpu) 0))))

(define-entry rec-step "rec_step" (cpu insn)
  (declare (type isa.mips::mips cpu) (type u32 insn) (ignore insn))
  (rec-step-body (isa.mips::allegrex-step cpu)))

(define-mips-rec-steps :allegrex rec-step rec-step-body :pos nil)

;; a block of Allegrex code: uint32_t (*)(mips *cpu, uint8_t *mem, chain *c) ->
;; the instructions run, the block's and those of the blocks its normal end
;; went on into (the header; hosts.lisp). A Lisp runs no machine code: the
;; reference interprets the instructions the blocks were made from, with
;; their exit rules.
(defun rec-links-p () t)
(defun rec-link-ways () 2)

(define-rec-reference-links isa.mips::mips (isa.mips::mips-pc cpu)
  (rec-step cpu (rec-fetch (isa.mips::mips-pc cpu))))

(defhost host-code-run-chain ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rec-reference-links entry cpu left))

;;; ---- the PSP's run loop ------------------------------------------------------------------------

;; sys.psp's CPU-STEPS: blocks one after another, and those they link to, while they fit in MAX, else one
;; step, until an exception -> the instructions run (block.lisp, DEFINE-REC-SLICE-STEPS)
(define-rec-slice-steps sys.psp::cpu-steps isa.mips::mips :run isa.mips::allegrex-run :step isa.mips::allegrex-step)

;; the drop of the blocks of a written code line, from the machine's DEFINE-CODE-WATCH (block.lisp)
(define-rec-code-check :sys.psp isa.mips::mips)

(defun rec-may-run-p (cpu)
  "may a block run at the pc (header)?"
  (declare (type isa.mips::mips cpu))
  (and (= *rec-enabled* 1) (rec-boundary-clear-p isa.mips::mips cpu)
       (/= (rec-phys (isa.mips::mips-pc cpu)) #xFFFFFFFF)))

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (rec-say-blocks) (rec-say-mips-code)
  (host-write-string "; ") (rec-say-chains)
  (host-write-string "), stepped ") (host-write-udec (- sys.psp:*cpu-insns* (rec-ran)))
  (host-write-string " (a block too long for the run's rest ") (host-write-udec *rec-fit-steps*)
  (host-write-string ")")
  (host-newline)
  nil)
