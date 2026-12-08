;;;; md.lisp - the Mega Drive's 68000 recompiled: ROM/WRAM code, bus-cycle accounting, run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine's part of the m68000 -> x86-64 recompiler (m68kx86.lisp is
;;;; loaded before this). A recompiled run matches the interpreter
;;;; instruction for instruction, register for register, and cycle for cycle:
;;;;
;;;;  - Code. A block runs from even addresses in cartridge ROM (0..*rom-size*)
;;;;    or 68000 Work RAM (E00000h-FFFFFFh), at least one full block's length
;;;;    before the region's end. Any WRAM write to a translated 256-byte line
;;;;    marks *CODE-DIRTY* (sys.md's mem.lisp) and drops the code cache before
;;;;    the next block runs (REC-CODE-CHECK).
;;;;  - Time. Every native instruction in M68K-X86-TILINGS is a 1-word (2-byte)
;;;;    register or short-branch instruction whose exact bus cost is one
;;;;    opcode fetch (+BUS-CLOCKS+ = 28 master clocks). A block only runs when
;;;;    all of its leading native instructions finish strictly before
;;;;    *NEXT-EVENT*, when no interrupt is pending, SR.T1 (trace) is 0, and
;;;;    STOP is 0. REC-ACCOUNT charges those native instructions before any
;;;;    trailing interpreter step (REC-STEP) and when the block returns.
;;;;  - Fallback. A block with 0 native instructions is stepped directly via
;;;;    MD-STEP so fallback-only addresses do not bloat the block table.
;;;;  - Links. A block whose instructions all ran natively (it ended at BRA.S
;;;;    or at its length: an interpreted one always leaves) goes on into the
;;;;    next block through its cell (block.lisp's header) while that block's
;;;;    instructions fit in what is left of the run's: those whose opcode
;;;;    fetches all end before *NEXT-EVENT*, within the instruction limit. Its
;;;;    end leaves what MD-STEP-BLOCK asks of a block's start, as no native
;;;;    instruction stops the CPU, writes SR's system byte or touches the bus
;;;;    (no interrupt comes inside a run, a write to code is interpreted and
;;;;    leaves), and a linked block starts with a native instruction (the
;;;;    run loop made it there). The natives a run went through before an
;;;;    interpreted instruction are charged before it, its place in the run
;;;;    (block.lisp's REC-STEP-POS-P) being the natives before it.

(in-package :rec)

(defun rec-code-p (pc)
  "true when PC is an even address in cartridge ROM or Work RAM with room
   for a full block (+rec-max-insns+ words)"
  (declare (type u32 pc))
  (let ((a (logand pc #xFFFFFF))
        (margin (* 2 +rec-max-insns+)))
    (declare (type u32 a margin))
    (and (= (logand a 1) 0)
         (or (and (> sys.md::*rom-size* margin) (< a (- sys.md::*rom-size* margin)))
             (and (>= a #xE00000) (< (logand a #xFFFF) (- #x10000 margin)))))))

(defun rec-fetch (addr)
  "the 32-bit decoder word (w0 << 16 | w1) at 68000 address ADDR; marks
   WRAM code lines for self-modifying code invalidation"
  (declare (type u64 addr))
  (let ((a (logand addr #xFFFFFF)))
    (declare (type u32 a))
    (when (>= a #xE00000)
      (setf (aref sys.md::*code-lines* (ash (logand a #xFFFF) -8)) 1))
    (logior (ash (sys.md::md-peek16 a) 16)
            (sys.md::md-peek16 (logand (+ a 2) #xFFFFFF)))))

;;; ---- bus-cycle accounting and interpreter entry --------------------------------------------------

(declaim (type u8 *rec-enabled* *rec-stepped*)
         (type u32 *rec-charged*)
         (type u64 *rec-code-resets*))
(defparameter *rec-enabled* 1 "0: the machine interprets, as without src/rec (--interp)")
(defparameter *rec-charged* 0 "native instructions of the running run already charged to *NOW*")
(defparameter *rec-stepped* 0 "1: the run ended at an instruction the interpreter ran (REC-STEP)")
(defparameter *rec-code-resets* 0 "code cache resets caused by a write to translated Work RAM")

(defun rec-account (upto)
  "charge the running run's native instructions from *REC-CHARGED* to UPTO
   (+bus-clocks+ master clocks each)"
  (declare (type u32 upto))
  (when (> upto *rec-charged*)
    (let ((n (- upto *rec-charged*)))
      (declare (type u32 n))
      (setq *rec-charged* upto)
      (sys.md::md-cycles (* n sys.md::+bus-clocks+))))
  nil)

;; an interpreted instruction, the last its block runs: the POS instructions the run ran before it, all
;; native (header), charged first
(define-entry rec-step "rec_step" (cpu insn pos)
  (declare (type isa.m68k::m68k cpu) (type u32 insn pos) (ignore insn))
  (rec-account pos)
  (setq *rec-stepped* 1)
  (isa.m68k::m68000-step cpu)
  t)

(defun rec-step-address (insn)
  (declare (type u32 insn) (ignore insn))
  (entry-address rec-step))

;; a block of 68000 code: uint32_t (*)(m68k *cpu, uint8_t *mem, chain *c) -> the instructions run, its own and
;; those of the blocks its normal end went on into (header; hosts.lisp). A Lisp runs no machine code: the
;; reference interprets them, an instruction with no native code leaving its block as REC-STEP does
(defun rec-links-p () t)
(defun rec-step-pos-p () t)

(define-rec-reference-links isa.m68k::m68k (isa.m68k::m68k-pc cpu)
  (progn (isa.m68k::m68000-step cpu)
         (or (not (logbitp k mask)) (/= (isa.m68k::m68k-exc cpu) 0) (/= (isa.m68k::m68k-stop cpu) 0))))

(defhost host-code-run-chain ((entry u32) (cpu isa.m68k::m68k) (left u32)) u32
  (rec-reference-links entry cpu left))

(defun rec-code-check ()
  "drop the code cache if a Work RAM write touched any translated code line"
  (when (/= sys.md::*code-dirty* 0)
    (rec-reset)
    (dotimes (i 256) (setf (aref sys.md::*code-lines* i) 0))
    (setq sys.md::*code-dirty* 0
          *rec-code-resets* (+ *rec-code-resets* 1)))
  nil)

(defun rec-irq-pending-p (cpu)
  "true when an interrupt will be taken before the next instruction (exec.lisp)"
  (declare (type isa.m68k::m68k cpu))
  (let ((lvl (isa.m68k::m68k-irq cpu))
        (ipl (ldb (byte 3 8) (isa.m68k::m68k-sr cpu))))
    (declare (type u8 lvl ipl))
    (and (> lvl 0) (or (> lvl ipl) (and (= lvl 7) (/= (isa.m68k::m68k-irqlast cpu) 7))))))

(defun sys.md::md-step-block (cpu)
  "run a recompiled block at CPU's pc when possible, else one interpreted step"
  (declare (type isa.m68k::m68k cpu))
  (let* ((pc (isa.m68k::m68k-pc cpu))
         (a (logand pc #xFFFFFF)))
    (declare (type u32 pc a))
    (if (or (= *rec-enabled* 0)
            (/= (isa.m68k::m68k-stop cpu) 0)
            (/= (ldb (byte 1 15) (isa.m68k::m68k-sr cpu)) 0)  ; SR.T1 trace
            (rec-irq-pending-p cpu)
            (not (rec-code-p a))
            ;; Only enter a block when the first instruction is native
            (not (rec-native-idx-p (isa.m68k::m68000-decode
                                    (logior (ash (sys.md::md-peek16 a) 16)
                                            (sys.md::md-peek16 (logand (+ a 2) #xFFFFFF)))))))
        (progn (rec-link-forget)
               (sys.md::md-step cpu))
        (progn
          (rec-code-check)
          (let* ((slot (rec-lookup pc))
                 (len (aref *rec-len* slot))
                 (mask (aref *rec-mask* slot))
                 (k (logcount mask))
                 (budget (if (> sys.md::*next-event* sys.md::*now*)
                             (- sys.md::*next-event* sys.md::*now*)
                             0)))
            (declare (type u32 slot len k) (type u64 mask budget))
            (rec-link-after pc slot len)
            (if (and (> k 0) (< (* k sys.md::+bus-clocks+) budget)
                     (or (= sys.md::*insn-limit* 0)
                         (<= (+ sys.md::*insns* len) sys.md::*insn-limit*)))
                ;; the run's instructions (header): those whose fetches end before the event, within the limit; the
                ;; first block's natives among them, and its LEN within the limit
                (let* ((fit (floor (- budget 1) sys.md::+bus-clocks+))
                       (left (min #xFFFFFFFF (if (= sys.md::*insn-limit* 0)
                                                 fit
                                                 (min fit (- sys.md::*insn-limit* sys.md::*insns*))))))
                  (declare (type u64 fit left))
                  (setq *rec-charged* 0 *rec-stepped* 0 *rec-entered* (+ *rec-entered* 1))
                  (let ((ran (host-code-run-chain (aref *rec-entry* slot) cpu left)))
                    (declare (type u32 ran))
                    ;; all native, unless it ended at an interpreted one, which charged those before it
                    (when (= *rec-stepped* 0) (rec-account ran))
                    (rec-count-chain len ran (isa.m68k::m68k-pc cpu))
                    (setq sys.md::*insns* (wrap 64 (+ sys.md::*insns* ran)))
                    (when (= (isa.m68k::m68k-stop cpu) 1)
                      (sys.md::md-cycles (max sys.md::+bus-clocks+ (- sys.md::*next-event* sys.md::*now*))))))
                (sys.md::md-step cpu))))))
  nil)

(defun rec-summary ()
  "the recompiler's counts, after the run's summary"
  (let ((ran (rec-ran)) (nat (rec-ran-native)))
    (declare (type u64 ran nat))
    (host-write-string "rec: blocks ") (host-write-udec *rec-blocks*)
    (host-write-string " (") (host-write-udec *rec-native*) (host-write-string " native, ")
    (host-write-udec *rec-fallback*) (host-write-string " interpreter calls), resets ") (host-write-udec *rec-resets*)
    (host-write-string " (wram ") (host-write-udec *rec-code-resets*) (host-write-string ")")
    (host-write-string "; entered blocks ") (host-write-udec (rec-entered)) (host-write-string " times (")
    (host-write-udec (rec-linked)) (host-write-string " went on through links), ran ")
    (host-write-udec ran) (host-write-string " instructions (") (host-write-udec nat)
    (host-write-string " native), stepped ") (host-write-udec (- sys.md::*insns* ran))
    (host-newline))
  nil)
