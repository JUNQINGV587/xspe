;;;; ppci386.lisp - the PPU on IA-32: the emitters, the state, the step entry and the run loops.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue of the PPU (src/isa/ppc) on the IA-32 host (a PS3 DOS build,
;;;; XSPE_MACHINE_INTERP off), with its register map (ppci386m.lisp); the
;;;; rest of src/rec is guest-neutral. As ppcx86.lisp, links included: a
;;;; block's normal exit goes on to the next block through its cell
;;;; (:chain t; hosts.lisp; emit.lisp's rec-emit-link, its IA-32 way; the
;;;; runtime's host_code_run_chain, tools/ctil/resolute/dos).
;;;;
;;;; The emitters come from the isel's plans (src/isel/ppci386.lisp,
;;;; PPU-I386-TILINGS: a register as two 32-bit halves, each variant proved);
;;;; an instruction with none (the FPU, VMX, 64-bit products and shifts, a
;;;; write of XER's high word) runs in the interpreter, called from the
;;;; block (emit.lisp, rec-emit-fallback).
;;;; Guest memory is [address + host-mem-base] (emit.lisp, rec-x86-mem).
;;;;
;;;; (rec-run cpu stop max) is a drop-in for (ppu-run cpu stop max), with
;;;; ppcx86.lisp's contract.

(in-package :rec)

;; the guest's names (its state, decoder and interpreter) in REC
(eval-when (:compile-toplevel :load-toplevel :execute)
  (use-package :isa.ppc :rec))

;;; ---- the emitters, from (ppu-x86-tilings) ------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ppu-hook-p (insn)
    "does INSN call the HLE's hooks (sc, an HLE thunk)? Those come only first
     in a block: a run loop that dispatches them itself (the loader's) then
     sees each one before it runs a block"
    (let ((hooks (list (find-symbol "LV2-SYSCALL" :isa.ppc) (find-symbol "HLE-TRAP" :isa.ppc))))
      (some (lambda (w)
              (let ((k (car w)))
                (and (consp k) (eq (car k) :effect) (member (second k) hooks))))
            (ppu-writes insn))))

  (defun ppu-ends-block-p (insn)
    "does INSN (may) change the flow of control: write npc, or call the HLE?
     Ending blocks there only avoids translating dead code: any instruction
     that branches leaves the block at run time"
    (or (ppu-hook-p insn)
        (some (lambda (w)
                (let ((k (car w)))
                  (and (consp k) (eq (car k) :place) (consp (second k)) (eq (car (second k)) 'ppu-npc))))
              (ppu-writes insn)))))

(defmacro ppu-step-body (fn)
  "one PPU instruction (its function FN) as ppu-step runs it, the decoding
   done: true when the block must be left (an exception, or the instruction
   went elsewhere than the next one; on the GameCube, ppc.lisp's)"
  `(with-isa (ppu)
     (let ((pc (ppu-pc cpu)))
       (gc-step-before cpu)
       (step-begin)
       (,fn cpu insn)
       (when (= (ppu-exc cpu) 0)
         (step-end))
       (or (/= (ppu-exc cpu) 0) (/= (ppu-pc cpu) (wrap 64 (+ pc 4))) (gc-step-leave-p cpu ,fn)))))


;;; ---- the state and the step entry ----------------------------------------------------

(defun rec-fetch (addr)
  "the instruction word at ADDR (ppc.lisp, REC-CODE-READ)"
  (declare (type u64 addr))
  (rec-code-read addr))

;; a GPR half (ppci386m.lisp): 0-31 a register's low word, 32-63 its high word, in the state's
;; 64-bit element (little-endian on the host: the low word first)
(defun rec-gpr-off (g)
  "the offset of guest GPR half G in the state"
  (declare (type u16 g))
  (if (< g 32)
      (+ (slot-offset ppu gpr) (* 8 g))
      (+ (slot-offset ppu gpr) (* 8 (- g 32)) 4)))

;; the interpreter for one instruction, called from recompiled code: one
;; step at (ppu-pc cpu); true when the block must be left (an exception,
;; or the instruction went elsewhere than the next one). INSN is the word
;; at pc, decoded already.
(define-entry rec-step "rec_step" (cpu insn)
  (declare (type ppu cpu) (type u32 insn) (ignore insn))
  (let ((pc (ppu-pc cpu)))
    (ppu-step cpu)
    (or (/= (ppu-exc cpu) 0) (/= (ppu-pc cpu) (wrap 64 (+ pc 4))))))

;; The PPU as a guest of the recompiler (guest.lisp), as on x86-64
;; (ppcx86.lisp), its plans the IA-32 ones (ppc.lisp, REC-PPU-GUEST).
(rec-ppu-guest (ppu-i386-tilings))

;; a block of PPU code: uint32_t (*)(ppu *cpu) -> the instructions run. A
;; Lisp runs no machine code: the reference interprets the guest
;; instructions the block was made from, with the block's exit rules.
(defhost host-code-run ((entry u32) (cpu ppu)) u32
  (rec-reference-run entry cpu))

;; the blocks' links (hosts.lisp): the block at ENTRY and those its normal exits link to, within LEFT
;; instructions; the reference follows the cells as the exits' code does
(defhost host-code-run-chain ((entry u32) (cpu ppu) (left u32)) u32
  (rec-reference-chain entry cpu left))

;;; ---- run loops (ppcx86.lisp's) -----------------------------------------------------------

(defun rec-link-pending (pc slot)
  "the run at PC (its block in SLOT) follows the exit the last run returned from: that exit's cell
   names this block, unless a drop came in between or the block starts with an HLE hook, which a
   run loop dispatches itself"
  (declare (type u64 pc) (type u32 slot))
  (let ((cell (host-rec-pending-cell)))
    (when (and (/= cell +code-full+) (= pc (host-rec-pending-pc)) (= (host-rec-pending-gen) *rec-gen*)
               (not (rec-hook-p (rec-fetch pc))))
      (host-code-link cell (aref *rec-entry* slot) pc (aref *rec-len* slot))))
  (host-rec-pending-set +code-full+ 0 0)
  nil)

(defun rec-run-one (cpu stop max)
  "run the block at pc, and the blocks its exits link to while they fit in MAX and STOP is not
   within reach; when the block would pass STOP or MAX (> 0), interpret its instructions up to
   them instead -> the instructions run"
  (declare (type ppu cpu) (type u64 stop) (type u32 max))
  (let* ((pc (ppu-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (rec-link-pending pc slot)
    (if (and (<= len max) (not (and (> stop pc) (< stop (+ pc (* 4 len))))))
        ;; a stop is never passed: with one, the first block alone
        (let ((n (host-code-run-chain (aref *rec-entry* slot) cpu (if (= stop #xFFFFFFFFFFFFFFFF) max len))))
          (host-rec-count-add +rec-count-entered+ 1)
          (when (> n len) (host-rec-count-add +rec-count-linked+ 1))
          (host-rec-count-add +rec-count-ran+ n)
          (host-rec-count-add +rec-count-ran-native+ (host-code-chain-native))
          (host-rec-pending-set (host-code-last-cell) (ppu-pc cpu) *rec-gen*)
          n)
        ;; the block at each next address reaches at least as far as this
        ;; one, so it would not fit either: stepping here translates none
        (let ((n 0))
          (declare (type u32 n))
          (loop
            (ppu-step cpu)
            (setq n (+ n 1))
            (when (or (>= n max) (>= n len) (= (ppu-pc cpu) stop) (/= (ppu-exc cpu) 0)
                      (/= (ppu-pc cpu) (wrap 64 (+ pc (* 4 n)))))
              (return n)))))))

(defun rec-run (cpu stop max)
  "ppu-run's contract, with recompiled blocks"
  (declare (type ppu cpu) (type u64 stop) (type u32 max))
  (let ((n 0))
    (declare (type u32 n))
    (loop
      (when (or (= (ppu-pc cpu) stop) (/= (ppu-exc cpu) 0) (>= n max)) (return n))
      (setq n (+ n (rec-run-one cpu stop (- max n)))))))

;; the reference of host-code-run (hosts.lisp): what the block's code does,
;; by the interpreter, for a Lisp that cannot run machine code
(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (ppu-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (ppu-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu 0) (return n)))))

;; the reference of host-code-run-chain: the blocks run as above, one after the other through the
;; cells, as the exits' code takes them. An exit is the normal end when every instruction the
;; interpreter stood in for went on to the next one (a native branch ends the block normally)
(declaim (type u8 *ref-normal*))
(defparameter *ref-normal* 0)

(defun rec-reference-block (slot cpu)
  "the block in SLOT run by the interpreter -> its instructions; *ref-normal* 1 when it ended normally"
  (let ((len (aref *rec-len* slot)) (mask (aref *rec-mask* slot)) (n 0))
    (setq *ref-normal* 1)
    (loop
      (when (>= n len) (return n))
      (let ((leave (rec-step cpu 0)))
        (setq n (+ n 1))
        (when (and leave (not (logbitp (- n 1) mask)))
          (setq *ref-normal* 0)
          (return n))))))

(defun rec-reference-chain (entry cpu left)
  (setq *ref-chain-total* 0 *ref-chain-left* left *ref-chain-last* +code-full+ *ref-chain-native* 0)
  (let ((slot (rec-slot (ppu-pc cpu))))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (ppu-pc cpu) entry))
    (loop
      (let* ((mask (aref *rec-mask* slot)) (n (rec-reference-block slot cpu))
             (native (logcount (if (>= n 64) mask (logand mask (- (ash 1 n) 1))))))
        (when (= *ref-normal* 0)
          ;; an early exit: the instruction that left was interpreted
          (setq *ref-chain-native* (+ *ref-chain-native* native))
          (return (+ *ref-chain-total* n)))
        (setq *ref-chain-total* (+ *ref-chain-total* n) *ref-chain-left* (- *ref-chain-left* n)
              *ref-chain-native* (+ *ref-chain-native* native))
        (let* ((cell (aref *rec-cell* slot)) (e (aref *ref-link-entry* cell)) (pc (ppu-pc cpu)))
          (if (and (/= e 0) (= (aref *ref-link-pc* cell) pc) (<= (aref *ref-link-len* cell) *ref-chain-left*))
              (setq slot (rec-slot pc))
              (progn (setq *ref-chain-last* cell)
                     (return *ref-chain-total*))))))))

;;; ---- the HLE scheduler's step ---------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: the scheduler interprets, as without src/rec")

;; when the HLE is part of the build, its scheduler's step (sched-step, in
;; src/sys/ps3/lv2/sched.lisp: the ordinary instructions at pc) runs a block
(defmacro define-sched-step ()
  (let ((name (and (find-package :sys.ps3.lv2) (find-symbol "SCHED-STEP" :sys.ps3.lv2)))
        (insn (and (find-package :sys.ps3.lv2) (find-symbol "*SCHED-INSN*" :sys.ps3.lv2))))
    (when name
      `(defun ,name (cpu max)
         (declare (type ppu cpu) (type u64 max))
         (if (= *rec-enabled* 0)
             (progn (ppu-step cpu) 1)
             (let ((n (rec-run-one cpu #xFFFFFFFFFFFFFFFF (min max #xFFFFFFFF))))
               ;; a fault's report names the instruction that faulted (pc stays on it), not the
               ;; first of the block or chain the slice took the word of
               ,@(when insn `((unless (= (ppu-exc cpu) 0) (setq ,insn (rec-fetch (ppu-pc cpu))))))
               n))))))

(define-sched-step)

;;; ---- the GameCube (ppc.lisp) ---------------------------------------------------------

(define-gc-block)
