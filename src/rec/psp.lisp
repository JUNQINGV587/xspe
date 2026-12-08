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
    (setf (aref sys.psp::*code-lines* (ash (- p sys.psp:+ram-base+) -8)) 1)
    (mem-read 32 p :le)))

;;; A load from RAM. The machine's map (src/sys/psp/bus.lisp): an address
;;; whose physical one (AND 1FFFFFFFh: its kernel, uncached and mirror bits
;;; dropped) is in RAM is at guest memory's host address + that physical
;;; address (REC-X86-MEM's operand), its bytes in the guest's order, which is
;;; the host's (little-endian). The read is zero-extended, as the value's
;;; plans take it (:reg +LOADED-REG+).
(defun rec-mem-read (n)
  "the N-bit load at the address in the kept register (REC-LOAD-ADDR's): out
   to the interpreter's way (REC-OUT) unless it is RAM's and aligned; read
   into the kept register"
  (declare (type u32 n))
  (let ((k0 (aref *rec-kept* 0)) (k1 (rec-temp)))
    (declare (type u8 k0 k1))
    (when (> n 8)
      (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
      (rec-out (rec-form jne.rel32)))
    (rec-x86 (rec-form mov.r32.r/m32) k1 k0 0 0)
    (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #x1FFFFFFF)
    (rec-x86 (rec-form cmp.r/m32.imm32) 0 k1 0 sys.psp:+ram-base+)
    (rec-out (rec-form jb.rel32))
    (rec-x86 (rec-form cmp.r/m32.imm32) 0 k1 0 sys.psp:+ram-end+)
    (rec-out (rec-form jae.rel32))
    (case n
      (8 (rec-x86-mem (rec-form movzx.r32.r/m8) k0 k1 0 0))
      (16 (rec-x86-mem (rec-form movzx.r32.r/m16) k0 k1 0 0))
      (t (rec-x86-mem (rec-form mov.r32.r/m32) k0 k1 0 0))))
  nil)

;;; ---- the step entry ----------------------------------------------------------------------------------

;; the interpreter for one instruction, called from recompiled code: one
;; step at (mips-pc cpu) (pc, npc and nnpc made exact by the block); true
;; when the block must be left: an exception, the instruction went
;; elsewhere than the next one, it wrote translated code, or it started an
;; FPU compare's hazard (header). INSN, the word, is decoded again by the
;; step.
(define-entry rec-step "rec_step" (cpu insn)
  (declare (type isa.mips::mips cpu) (type u32 insn) (ignore insn))
  (let ((pc (isa.mips::mips-pc cpu)))
    (declare (type u32 pc))
    (isa.mips::allegrex-step cpu)
    (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
        ;; a store into translated code (the next instruction may be new)
        (/= sys.psp::*code-ndirty* 0) (/= sys.psp::*code-overflow* 0)
        (/= (isa.mips::mips-fcch cpu) 0))))

(defun rec-step-address (insn)
  (declare (type u32 insn) (ignore insn))
  (entry-address rec-step))

;; a block of Allegrex code: uint32_t (*)(mips *cpu, uint8_t *mem, chain *c) ->
;; the instructions run, the block's and those of the blocks its normal end
;; went on into (the header; hosts.lisp). A Lisp runs no machine code: the
;; reference interprets the instructions the blocks were made from, with
;; their exit rules.
(defun rec-links-p () t)

(define-rec-reference-links isa.mips::mips (isa.mips::mips-pc cpu)
  (rec-step cpu (rec-fetch (isa.mips::mips-pc cpu))))

(defhost host-code-run-chain ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rec-reference-links entry cpu left))

;;; ---- the PSP's run loop ------------------------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the machine interprets, as without src/rec")
(declaim (type u64 *rec-dropped* *rec-fit-steps*))
(defparameter *rec-dropped* 0 "code lines whose blocks were dropped (REC-CODE-CHECK)")
(defparameter *rec-fit-steps* 0 "steps run because a block did not fit in what was left of the run")

(defun rec-code-check ()
  "drop the blocks whose code may have changed (sys.psp's *CODE-DIRTY*): a
   block holds at most +REC-MAX-INSNS+ words, so those that start up to that
   far before a written line, through its end, in the segments 00000000h
   and 80000000h; every block when the queue overflowed"
  (when (/= sys.psp::*code-overflow* 0)
    (rec-reset)
    (dotimes (i 131072) (setf (aref sys.psp::*code-lines* i) 0))
    (setq sys.psp::*code-overflow* 0 sys.psp::*code-ndirty* 0 *rec-resets* (+ *rec-resets* 1)))
  (dotimes (k sys.psp::*code-ndirty*)
    (let* ((p (+ sys.psp:+ram-base+ (ash (aref sys.psp::*code-dirty* k) 8)))
           (from (- p (* 4 +rec-max-insns+))))
      (declare (type u32 p from))
      (loop for a of-type u32 from from below (+ p 256) by 4
            do (rec-drop a)
               (rec-drop (logior #x80000000 a)))
      (setq *rec-dropped* (+ *rec-dropped* 1))))
  (setq sys.psp::*code-ndirty* 0)
  (rec-unlink-dropped)
  nil)

(defun rec-may-run-p (cpu)
  "may a block run at the pc (header)?"
  (declare (type isa.mips::mips cpu))
  (and (= *rec-enabled* 1) (= (isa.mips::mips-bd cpu) 0) (= (isa.mips::mips-slotk cpu) 0)
       (= (isa.mips::mips-fcch cpu) 0) (/= (rec-phys (isa.mips::mips-pc cpu)) #xFFFFFFFF)))

;; sys.psp's CPU-STEPS (cpu.lisp): blocks one after another, and those they
;; link to, while they fit in MAX, else one step, until an exception -> the
;; instructions run
(defun sys.psp::cpu-steps (cpu max)
  (declare (type isa.mips::mips cpu) (type u32 max))
  (if (= *rec-enabled* 0)
      (isa.mips::allegrex-run cpu #xFFFFFFFF max)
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
                        (t (setq *rec-entered* (+ *rec-entered* 1))
                           (let ((n (host-code-run-chain (aref *rec-entry* slot) cpu (- max total))))
                             (declare (type u32 n))
                             (setq ran (rec-count-chain len n (isa.mips::mips-pc cpu)))))))
                (rec-link-forget))
            (when (= ran 0)
              (isa.mips::allegrex-step cpu)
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
  (host-write-string " native), stepped ") (host-write-udec (- sys.psp:*cpu-insns* (rec-ran)))
  (host-write-string " (a block too long for the run's rest ") (host-write-udec *rec-fit-steps*)
  (host-write-string ")")
  (host-newline)
  nil)
