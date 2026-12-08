;;;; n64.lisp - the N64's VR4300 recompiled: its code and RDRAM in the map, the step entry, the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine's part of the VR4300's recompiler (the MIPS glue is
;;;; mips.lisp, loaded before this). A block runs only from KSEG0 or KSEG1
;;;; code in RDRAM (an address whose physical one the CPU's mapping does not
;;;; change) and marks the 256-byte lines it read (sys.n64's *CODE-LINES*):
;;;; a write to one drops the blocks that may hold it before the next block
;;;; runs (REC-CODE-CHECK). The run loop (sys.n64's CPU-STEPS, redefined
;;;; here) steps the instructions no block holds, and one in a delay slot
;;;; when it starts there (bd), so Count is exact when an MFC0 reads it.
;;;; The blocks link (block.lisp's header): a block's normal end goes on into
;;;; the next within the run loop's budget, as REC-RUN-BLOCKS would run it,
;;;; since a normal end leaves what it asks before the next block: no
;;;; instruction to step (a device access leaves the block before it), no
;;;; delay slot, no exception and no interrupt to take (an interpreted
;;;; instruction that raises one leaves), RDRAM code (a linked block was made
;;;; at the loop's pc). A self-loop's block is never gone on into: the loop
;;;; runs it at once (REC-SELF-LOOP), and fills no cell at its pc.

(in-package :rec)

(defun rec-phys (pc)
  "the physical address of PC when it is KSEG0 or KSEG1 code in RDRAM, else
   #xFFFFFFFF. An unaligned PC is not code: its fetch raises an address
   error (the interpreter's), and no block starts there"
  (declare (type u64 pc))
  (let ((p (logand pc #x1FFFFFFF)))
    (if (and (>= pc #x80000000) (< pc #xC0000000) (< p sys.n64::*rdram-size*) (= (logand pc 3) 0))
        p
        #xFFFFFFFF)))

(defun rec-fetch (addr)
  "the instruction word at ADDR (a block's: KSEG0 or KSEG1 code in RDRAM); its page marked"
  (declare (type u64 addr))
  (let ((p (rec-phys addr)))
    (if (= p #xFFFFFFFF)
        0
        (progn (setf (aref sys.n64::*code-lines* (ash p -8)) 1)
               (isa.mips::mips-bus-read32 p)))))

;;; A load from RDRAM. The machine's host map (src/sys/n64/rdram.lisp): a
;;; KSEG0 or KSEG1 address whose physical one is in RDRAM is at guest
;;; memory's host address + (address AND 1FFFFFFFh) (REC-X86-MEM's operand),
;;; its bytes in the guest's order (big-endian): ((va AND DFFFFFFFh) -
;;; 80000000h) below the RDRAM's size selects it. The block tests that the
;;; address is a sign-extended 32-bit one, aligned and in RDRAM, reads and
;;; swaps the bytes. The hosts differ in two places: x86-64 tests the
;;; address whole and reads a doubleword into one register; IA-32 has the
;;; address's low half and the base's guard from the plans
;;; (src/isel/mipsi386.lisp), tests the guard, and reads a doubleword as two
;;; words, the loaded bits' halves (:reg +LOADED-REG+) and (:reg
;;; +LOADED-HIGH-REG+).
(defun rec-mem-read (n)
  "the N-bit load at the address in the kept register (REC-LOAD-ADDR's, on
   IA-32 the base's guard in the second): out to the interpreter's way (REC-
   OUT) unless the address is RDRAM's as above; read into the kept register"
  (declare (type u32 n))
  ;; K1: the offset in RDRAM, on IA-32 after the guard it holds
  (let* ((k0 (aref *rec-kept* 0)) (k1 (rec-host-case :x86-64 ((rec-temp)) :i386 ((aref *rec-kept* 1)))))
    (declare (type u8 k0 k1))
    ;; a sign-extended 32-bit address
    (rec-host-case
      :x86-64 ((rec-x86 (rec-form movsxd.r64.r/m32) k1 k0 0 0)
               (rec-x86 (rec-form cmp.r/m64.r64) k0 k1 0 0)
               (rec-out (rec-form jne.rel32)))
      :i386 ((rec-x86 (rec-form test.r/m32.r32) k1 k1 0 0)
             (rec-out (rec-form je.rel32))))
    ;; aligned
    (when (> n 8)
      (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
      (rec-out (rec-form jne.rel32)))
    ;; in RDRAM: the 32-bit operations leave the offset zero-extended
    (rec-mov k1 k0)
    (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #xDFFFFFFF)
    (rec-x86 (rec-form sub.r/m32.imm32) 0 k1 0 #x80000000)
    (rec-x86 (rec-form cmp.r/m32.imm32) 0 k1 0 sys.n64::*rdram-size*)
    (rec-out (rec-form jae.rel32))
    ;; the bytes, big-endian
    (case n
      (8 (rec-x86-mem (rec-form movzx.r32.r/m8) k0 k1 0 0))
      (16 (rec-x86-mem (rec-form movzx.r32.r/m16) k0 k1 0 0)
          (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
          (rec-x86 (rec-form shr.r/m32.imm8) 0 k0 0 16))
      (32 (rec-x86-mem (rec-form mov.r32.r/m32) k0 k1 0 0)
          (rec-x86 (rec-form bswap.r32) 0 k0 0 0))
      (t (rec-host-case
           :x86-64 ((rec-x86-mem (rec-form mov.r64.r/m64) k0 k1 0 0)
                    (rec-x86 (rec-form bswap.r64) 0 k0 0 0))
           ;; the low word (at +4) into K0, then the high one over the offset
           :i386 ((rec-emit-m (rec-form mov.r32.r/m32) k0 k1 (rec-no-index) 1
                              (sext 32 (wrap 32 (+ (sext 32 (host-mem-base)) 4))) 0 0)
                  (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
                  (rec-x86-mem (rec-form mov.r32.r/m32) k1 k1 0 0)
                  (rec-x86 (rec-form bswap.r32) 0 k1 0 0))))))
  nil)

;; the interpreter for one instruction, called from recompiled code: one
;; step at (mips-pc cpu) (pc, npc and nnpc made exact by the block); true
;; when the block must be left (an exception, the instruction went
;; elsewhere than the next one, it wrote translated code, or an interrupt
;; is to be taken: the run loop takes it before the next step). INSN, the
;; word, is decoded again by the step.
(declaim (type u8 *rec-unrun* *rec-step-next*) (type u64 *rec-io-exits*))
(defparameter *rec-unrun* 0 "1: the block left before its last instruction (REC-STEP)")
(defparameter *rec-step-next* 0 "1: the run loop steps the next instruction (one a block left unrun)")
(defparameter *rec-io-exits* 0 "blocks left before a load or store not in RDRAM")

(defun rec-io-p (insn cpu)
  "does INSN, a load or store, access anything but RDRAM through KSEG0 or
   KSEG1 (a device, the cartridge, a TLB-mapped address)? (1 from REC-VADDR:
   no access)"
  (declare (type u32 insn) (type isa.mips::mips cpu))
  (let ((v (rec-vaddr insn cpu)))
    (and (/= v 1)
         (or (/= v (wrap 64 (sext 32 v))) (= (rec-phys (wrap 32 v)) #xFFFFFFFF)))))

(define-entry rec-step "rec_step" (cpu insn)
  (declare (type isa.mips::mips cpu) (type u32 insn))
  (let ((pc (isa.mips::mips-pc cpu)))
    ;; a device access: the block leaves before it, so that the run loop
    ;; brings time, the RSP and the events up to it first and steps it
    (if (rec-io-p insn cpu)
        (progn (setq *rec-unrun* 1 *rec-io-exits* (+ *rec-io-exits* 1))
               t)
        (progn
          (isa.mips::vr4300-step cpu)
          (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4)))
              ;; a store into translated code (the next instruction may be new), or
              ;; one that raised an interrupt the CPU takes before the next
              (/= sys.n64::*code-ndirty* 0) (/= sys.n64::*code-overflow* 0)
              (isa.mips::vr4300-interrupt-p cpu))))))

(defun rec-step-address (insn)
  (declare (type u32 insn) (ignore insn))
  (entry-address rec-step))

;; a block of VR4300 code: uint32_t (*)(mips *cpu, uint8_t *mem) -> the
;; instructions run. A Lisp runs no machine code: the reference interprets
;; the instructions the block was made from, with its exit rules.
(defhost host-code-run ((entry u32) (cpu isa.mips::mips)) u32
  (rec-reference-run entry cpu))

;; the blocks link (the header): the block at ENTRY and those its normal ends go on into, within LEFT
;; instructions (hosts.lisp)
(defun rec-links-p () t)

(define-rec-reference-links isa.mips::mips (isa.mips::mips-pc cpu) (rec-step cpu 0) (= *rec-unrun* 1))

(defhost host-code-run-chain ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rec-reference-links entry cpu left))

(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (isa.mips::mips-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (isa.mips::mips-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu 0) (return n)))))

;;; ---- the N64's run loop ------------------------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the machine interprets, as without src/rec")
(declaim (type u64 *rec-idle* *rec-dropped*))
(defparameter *rec-dropped* 0 "code lines whose blocks were dropped (REC-CODE-CHECK)")
(defparameter *rec-idle* 0 "instructions of self-loops run at once (REC-SELF-LOOP-P)")

(defun rec-code-check ()
  "drop the blocks whose code may have changed (sys.n64's *CODE-DIRTY*): a
   block holds at most +REC-MAX-INSNS+ words, so those that start up to that
   far before a written line, through its end, in KSEG0 and KSEG1; every
   block when the queue overflowed"
  (when (/= sys.n64::*code-overflow* 0)
    ;; the RSP's thread out of its window (REC-STOP-WORLD, below)
    (rec-stop-world)
    (rec-lock)
    (rec-reset)
    (host-rec-unlock)
    (rec-resume-world)
    (dotimes (i 32768) (setf (aref sys.n64::*code-lines* i) 0))
    (setq sys.n64::*code-overflow* 0 sys.n64::*code-ndirty* 0 *rec-resets* (+ *rec-resets* 1)))
  (dotimes (k sys.n64::*code-ndirty*)
    (let* ((p (ash (aref sys.n64::*code-dirty* k) 8))
           (from (if (> p (* 4 +rec-max-insns+)) (- p (* 4 +rec-max-insns+)) 0)))
      (declare (type u32 p from))
      (loop for a of-type u32 from from below (+ p 256) by 4
            do (rec-drop (logior #x80000000 a))
               (rec-drop (logior #xA0000000 a)))
      (setq *rec-dropped* (+ *rec-dropped* 1))))
  (setq sys.n64::*code-ndirty* 0)
  (rec-unlink-dropped)
  nil)

;; The self-loop: a branch or jump to its own address (B ., J to itself, or
;; a conditional branch with offset -1: a poll of a register, BEQ v0, r0, .)
;; whose delay slot is the canonical NOP (SLL r0, r0, 0, which writes r0:
;; nothing). Once it is taken, nothing in the loop changes what it reads (its
;; condition's registers; a link is the same value each time): each pair of
;; steps is the same until an interrupt. So the run loop runs an even number
;; of its instructions at once, as many as fit before the next thing the CPU
;; would see (N64-BUDGET): the same instructions, Count and events as
;; stepping them, in one step of the loop. A conditional one is stepped
;; once first (the branch and its slot), and runs at once only when it was
;; taken. A recognition of two words, named here (CLAUDE.md: a pattern only
;; where the description has no rule; [OPTN64] core/hle/unit.s finds
;; unconditional ones); what the words do is the description's, and the
;; branch is one the blocks hold (REC-BRANCH-KIND, its static target).
(defun rec-self-loop (pc)
  "0: the code at PC (KSEG0 or KSEG1 in RDRAM) is no self-loop (above); 1:
   an unconditional one; 2: a conditional one"
  (declare (type u64 pc))
  (let ((p (rec-phys pc)))
    (if (and (/= p #xFFFFFFFF) (< (+ p 4) sys.n64::*rdram-size*) (= (isa.mips::mips-bus-read32 (+ p 4)) 0))
        (let* ((w (isa.mips::mips-bus-read32 p)) (kind (rec-branch-kind w)))
          (if (and (/= kind 0) (= (rec-branch-target w (wrap 32 pc)) (wrap 64 (sext 32 pc))))
              (if (= (logand kind 3) 2) 1 2)
              0))
        0)))

(defun rec-step-one (cpu)
  (declare (type isa.mips::mips cpu))
  (isa.mips::vr4300-step cpu)
  (sys.n64::n64-exception cpu)
  1)

;; sys.n64's CPU-STEPS (loop.lisp): a block at the pc when one may run there
;; and fits in the budget, else one step
(defun sys.n64::cpu-steps (cpu cpi)
  (declare (type isa.mips::mips cpu) (type u32 cpi))
  ;; the drop the RSP's thread wanted, before anything else (REC-ROOM-WANTED)
  (unless (= *rec-room-wanted* 0) (rec-room-wanted))
  (let ((pc (isa.mips::mips-pc cpu)))
    (progn
      (cond ((or (= *rec-enabled* 0) (/= (isa.mips::mips-bd cpu) 0) (= (rec-phys pc) #xFFFFFFFF)
                 (= *rec-step-next* 1))
             (setq *rec-step-next* 0)
             (rec-step-one cpu))
            ((/= (rec-self-loop pc) 0)
             (let ((b (sys.n64::n64-budget cpu cpi)))
               (cond ((< b 4) (rec-step-one cpu))
                     ((= (rec-self-loop pc) 1)
                      (let ((n (logand b #xFFFFFFFE))) (setq *rec-idle* (+ *rec-idle* n)) n))
                     (t
                      ;; the branch: taken, then its slot, then the rest at once
                      (rec-step-one cpu)
                      (if (or (= (isa.mips::mips-jmp cpu) 0) (/= (isa.mips::mips-pc cpu) (wrap 32 (+ pc 4))))
                          1
                          (progn
                            (rec-step-one cpu)
                            (if (/= (isa.mips::mips-pc cpu) pc)
                                2
                                (let ((n (logand (- b 2) #xFFFFFFFE)))
                                  (setq *rec-idle* (+ *rec-idle* n))
                                  (+ n 2)))))))))
            (t (rec-run-blocks cpu (sys.n64::n64-budget cpu cpi)))))))

;; The RSP's thread (src/sys/n64/rspthr.lisp, a run on host threads)
;; translates and runs blocks of its own (n64x86.lisp) while this thread runs
;; the VR4300's, in the same code region. A translation of either takes the
;; translation lock (N64-REC-LOOKUP here, the RSP's lookup there), and every
;; block is dropped only while the RSP's thread is out of its window:
;; REC-STOP-WORLD is RSP-SYNC, which waits for the window's end, and a block
;; the RSP's thread cannot fit drops nothing there: it asks this thread
;; (*REC-ROOM-WANTED*), which drops them at its next step (CPU-STEPS). In step
;; (--deterministic, a build without host threads) there is one thread and
;; RSP-SYNC does nothing.
(defun rec-stop-world () (sys.n64::rsp-sync) nil)
(defun rec-resume-world () nil)

(declaim (type u8 *rec-room-wanted*) (type u32 *rec-room-gen*))
(defparameter *rec-room-wanted* 0 "why the RSP's thread wanted every block dropped (rec-full-cause), 0: it did not")
(defparameter *rec-room-gen* 0 "the table's generation it found full")

(defun rec-room-wanted ()
  "the drop the RSP's thread wanted (above), on this thread: its window over first"
  (let ((cause *rec-room-wanted*) (gen *rec-room-gen*))
    (declare (type u8 cause) (type u32 gen))
    (setq *rec-room-wanted* 0)
    (rec-room gen cause))
  nil)

(defun n64-rec-lookup (pc)
  "the slot of the VR4300's block at PC, translated if need be under the
   translation lock; one that does not fit drops every block (rec-room,
   the RSP's thread out of its window) and is translated again"
  (declare (type u64 pc))
  (let ((slot (rec-slot pc)) (key (wrap 64 (+ pc 1))))
    (declare (type u32 slot) (type u64 key))
    (if (= (host-rec-tag *rec-tag* slot) key)
        slot
        (loop
          (rec-lock)
          (let* ((s (rec-slot pc))
                 (r (if (= (host-rec-tag *rec-tag* s) key) s (rec-translate-key pc pc 0)))
                 (gen *rec-gen*) (cause *rec-room-cause*))
            (declare (type u32 s r gen) (type u8 cause))
            (host-rec-unlock)
            (if (= r +rec-no-room+) (rec-room gen cause) (return r)))))))

;; Blocks one after the other, in one step of the run loop: as long as the
;; next block fits in what is left of BUDGET (nothing the CPU would see
;; happens before its end: N64-BUDGET) and the last one left nothing for
;; the loop to do: no exception, no interrupt to take, no instruction to
;; step (a device access, a delay slot, code outside RDRAM, a self-loop).
;; The RSP then runs after them all (as after one block, loop.lisp): what
;; the CPU sees of it comes through the devices, and each device access
;; first returns to the loop. A block's normal end goes on into the next
;; through its cell within the budget (the header), so a run here is
;; often many blocks; the loop's pc is never a self-loop's, so its fills
;; never name one.
(defun rec-run-blocks (cpu budget)
  "run blocks from the pc (above) -> the instructions run (one stepped
   when no block fits)"
  (declare (type isa.mips::mips cpu) (type u32 budget))
  (let ((total 0) (go t))
    (declare (type u32 total))
    (loop
      (unless go (return))
      (setq go nil)
      (rec-code-check)
      (let* ((pc (isa.mips::mips-pc cpu)) (slot (n64-rec-lookup pc)) (len (aref *rec-len* slot)))
        (rec-link-after pc slot len)
        (when (and (> len 0) (<= len (- budget total)))
          (let ((n (progn (setq *rec-entered* (+ *rec-entered* 1))
                          (host-code-run-chain (aref *rec-entry* slot) cpu (- budget total)))))
            (declare (type u32 n))
            (when (= *rec-unrun* 1)
              ;; it left before its last instruction, a device access
              (setq *rec-unrun* 0 n (- n 1) *rec-step-next* 1))
            (rec-count-chain len n (isa.mips::mips-pc cpu))
            (setq total (+ total n))
            (if (/= (isa.mips::mips-exc cpu) 0)
                (sys.n64::n64-exception cpu)
                (let ((at (isa.mips::mips-pc cpu)))
                  (setq go (and (= *rec-step-next* 0) (= (isa.mips::mips-bd cpu) 0)
                                (/= (rec-phys at) #xFFFFFFFF) (= (rec-self-loop at) 0)
                                (not (isa.mips::vr4300-interrupt-p cpu))))))))))
    (if (= total 0)
        (progn (setq *rec-step-next* 0) (rec-step-one cpu))
        total)))

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (host-write-string "rec: blocks ") (host-write-udec *rec-blocks*)
  (host-write-string " (") (host-write-udec *rec-native*) (host-write-string " native, ")
  (host-write-udec *rec-fallback*) (host-write-string " interpreter calls), resets ") (host-write-udec *rec-resets*)
  (host-write-string ", lines dropped ") (host-write-udec *rec-dropped*)
  (host-write-string ", branches ") (host-write-udec *rec-branches*)
  (host-write-string " (native slots ") (host-write-udec *rec-slots-native*) (host-write-string ")")
  (host-write-string ", device exits ") (host-write-udec *rec-io-exits*)
  (host-write-string "; entered blocks ") (host-write-udec (rec-entered)) (host-write-string " times (")
  (host-write-udec (rec-linked)) (host-write-string " went on through links; cells emptied for a dropped block ")
  (host-write-udec *rec-unlinked*) (host-write-string "), ran ")
  (host-write-udec (rec-ran)) (host-write-string " instructions (") (host-write-udec (rec-ran-native))
  (host-write-string " native), self-loops ") (host-write-udec *rec-idle*)
  (host-write-string ", stepped ") (host-write-udec (- sys.n64::*insns* (+ (rec-ran) *rec-idle*)))
  (host-newline)
  nil)
