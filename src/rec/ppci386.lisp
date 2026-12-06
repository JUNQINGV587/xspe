;;;; ppci386.lisp - the PPU on IA-32: the emitters, the state, the step entry and the run loops.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue of the PPU (src/isa/ppc) on the IA-32 host (a PS3 DOS build,
;;;; XSPE_MACHINE_INTERP off), with its register map (ppci386m.lisp); the
;;;; rest of src/rec is guest-neutral. As ppcx86.lisp, without links: a
;;;; block's normal exit returns to the run loop (:chain nil; hosts.lisp's
;;;; cells and their exit code are x86-64's).
;;;;
;;;; The emitters come from the isel's plans (src/isel/ppci386.lisp,
;;;; PPU-I386-TILINGS: a register as two 32-bit halves, each variant proved);
;;;; an instruction with none (branches, the FPU, VMX, a write of a 64-bit
;;;; slot's high word, a record form with no plan yet) runs in the
;;;; interpreter, called from the block (emit.lisp, rec-emit-fallback).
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
   went elsewhere than the next one)"
  `(with-isa (ppu)
     (let ((pc (ppu-pc cpu)))
       (step-begin)
       (,fn cpu insn)
       (when (= (ppu-exc cpu) 0)
         (step-end))
       (or (/= (ppu-exc cpu) 0) (/= (ppu-pc cpu) (wrap 64 (+ pc 4)))))))


;;; ---- the state and the step entry ----------------------------------------------------

(defun rec-fetch (addr)
  (declare (type u64 addr))
  (mem-read 32 addr))

;; a GPR half (ppci386m.lisp): 0-31 a register's low word, 32-63 its high word, in the state's
;; 64-bit element (little-endian on the host: the low word first)
(defun rec-gpr-off (g)
  "the offset of guest GPR half G in the state"
  (declare (type u8 g))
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
;; (ppcx86.lisp), its plans the IA-32 ones and no links.
(define-rec-guest :ppu :isa ppu :prefix rec :decode ppu-decode :fetch rec-fetch
  :plans (ppu-i386-tilings) :ends-block-p ppu-ends-block-p :hook-p ppu-hook-p
  :step ppu-step-body :step-default rec-step :chain nil)

;; a block of PPU code: uint32_t (*)(ppu *cpu) -> the instructions run. A
;; Lisp runs no machine code: the reference interprets the guest
;; instructions the block was made from, with the block's exit rules.
(defhost host-code-run ((entry u32) (cpu ppu)) u32
  (rec-reference-run entry cpu))

;;; ---- run loops ------------------------------------------------------------------------

(defun rec-run-one (cpu stop max)
  "run the block at pc; when it would pass STOP or MAX (> 0), interpret its
   instructions up to them instead -> the instructions run"
  (declare (type ppu cpu) (type u64 stop) (type u32 max))
  (let* ((pc (ppu-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (if (and (<= len max) (not (and (> stop pc) (< stop (+ pc (* 4 len))))))
        (rec-count-run slot (host-code-run (aref *rec-entry* slot) cpu))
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
