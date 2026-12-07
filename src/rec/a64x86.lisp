;;;; a64x86.lisp - A64 on x86-64: the emitters, state, step entries and run loops.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue of the A64 guest (src/isa/a64, the models el0 and a78c: a
;;;; program at EL0 under Horizon) on the x86-64 host, with its register map
;;;; (a64x86m.lisp): its DEFINE-REC-GUEST (guest.lisp), its fetch, step body
;;;; and run loops; the rest of src/rec is guest-neutral (docs/rec.md, "A64").
;;;;
;;;; The PowerPC's glue (ppcx86.lisp) is its model: one instruction set of
;;;; words, so blocks keyed by their address alone, translated by one host
;;;; thread at a time and run by several (Horizon's threads on host threads),
;;;; linked through their cells. What differs is memory: A64's is the wide
;;;; space (DEFMEM :space 39), which a block reads at [membase + address]
;;;; with the base of the wide space in membase (DEFINE-REC-WIDE-SPACE,
;;;; space.lisp; host-code-run-wide), each address masked to the space's bits
;;;; by its plan, as the interpreter masks it.
;;;;
;;;; (rec-run cpu stop max) is a drop-in for (a64-run cpu stop max)
;;;; (src/isa/a64/exec.lisp): run until pc = STOP, an exception is pending, or
;;;; MAX instructions ran -> the number run. Horizon's OS-RUN
;;;; (src/sys/horizon/kernel/thread.lisp: a thread's code, up to an SVC, a
;;;; fault or a jump to 0) is redefined here to run it. An SVC (Horizon's,
;;;; or the nn hooks' trap) raises :syscall in its interpreter entry, which
;;;; leaves the block with the SVC counted and the pc on it, as a64-run
;;;; leaves it, so the kernel answers it between two runs.
;;;;
;;;; The a57 model (the Switch's lle: EL0 to EL3, the MMU, interrupts between
;;;; two instructions) is not translated: a build of it with this pair is
;;;; refused below; src/sys/nx/machine.cmake names no recompiler in lle.

(in-package :rec)

;; the guest's names (its state, decoder and interpreter) in REC
(eval-when (:compile-toplevel :load-toplevel :execute)
  (use-package :isa.a64 :rec)
  (when (isa.a64::a64-has :el3)
    (error "the A64 recompiler (src/rec/a64x86.lisp) runs EL0 code in the wide space (the models el0 and a78c); ~
            this build's model is ~(~A~), with exception levels, an MMU and interrupts it does not translate: ~
            -DXSPE_MACHINE_INTERP=ON interprets it"
           (isa-model 'isa.a64::a64))))

(define-rec-wide-space isa.a64::a64)

;;; ---- the emitters, from (a64-x86-tilings) ----------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a64-hook-p (insn)
    "no A64 instruction is a hook a run loop dispatches before a block: an SVC leaves its block by
     raising (the run returns with it pending)"
    (declare (ignore insn))
    nil)

  (defun a64-ends-block-p (insn)
    "does INSN change the flow of control: may it write the next pc (a branch), or does it always raise
     (SVC, BRK, HLT, UDF)? Ending blocks there only avoids translating code past them: an instruction
     that raises for some of its fields (an undefined shift, a system register EL0 has not) leaves its
     block at run time when it does, so it ends none, and the blocks of the code around it stay whole"
    (labels ((npc-p (x)
               (cond ((symbolp x) (and x (string= (symbol-name x) "A64-NPC")))
                     ((atom x) nil)
                     ((eq (car x) 'quote) nil)
                     (t (or (npc-p (car x)) (npc-p (cdr x)))))))
      (or (npc-p (isel::insn-canon insn))
          (some (lambda (f) (and (consp f) (symbolp (car f)) (string= (symbol-name (car f)) "RAISE")))
                (insn-body insn))))))

(defmacro a64-step-body (fn)
  "one A64 instruction (its function FN) as a64-step runs it at EL0, the decoding done: true when the
   block must be left (an exception, or the instruction went elsewhere than the next one)"
  `(with-isa (a64)
     (let ((pc (a64-pc cpu)))
       (step-begin)
       (,fn cpu insn)
       (when (= (a64-exc cpu) 0)
         (step-end))
       (or (/= (a64-exc cpu) 0) (/= (a64-pc cpu) (wrap 64 (+ pc 4)))))))

;;; ---- the state and the step entry ----------------------------------------------------

(defun rec-fetch (addr)
  "the instruction word at ADDR, as a64-step fetches it (the wide space, the address masked)"
  (declare (type u64 addr))
  (with-isa (a64) (mem 32 addr)))

;; the interpreter for one instruction, called from recompiled code for a word no instruction
;; decodes: one step at (a64-pc cpu), which raises :illegal; true when the block must be left
(define-entry rec-step "rec_step" (cpu insn)
  (declare (type a64 cpu) (type u32 insn) (ignore insn))
  (let ((pc (a64-pc cpu)))
    (a64-step cpu)
    (or (/= (a64-exc cpu) 0) (/= (a64-pc cpu) (wrap 64 (+ pc 4))))))

;; A64 as a guest of the recompiler (guest.lisp): its emitters from (a64-x86-tilings), its block
;; ends, an interpreter entry per instruction (rec_step_<index>: a direct call the host predicts),
;; its translator and lookup, its blocks linked
(define-rec-guest :a64 :isa a64 :prefix rec :decode a64-decode :fetch rec-fetch
  :plans (a64-x86-tilings) :ends-block-p a64-ends-block-p :hook-p a64-hook-p
  :step a64-step-body :step-default rec-step :chain t)

;; a block of A64 code: uint32_t (*)(a64 *cpu, uint8_t *wmem) -> the instructions run. A Lisp
;; runs no machine code: the reference interprets the guest instructions the block was made
;; from, with the block's exit rules (rec-reference-run), which is what the code must do
(defhost host-code-run-wide ((entry u32) (cpu a64)) u32
  (rec-reference-run entry cpu))

;; the block at ENTRY and those its normal exits link to, within LEFT instructions; the
;; reference follows the cells as the exits' code does
(defhost host-code-run-chain-wide ((entry u32) (cpu a64) (left u32)) u32
  (rec-reference-chain entry cpu left))

;;; ---- run loops ------------------------------------------------------------------------

(defun rec-link-pending (pc slot)
  "the run at PC (its block in SLOT) follows the exit the last run returned from: that exit's cell
   names this block, unless a drop came in between. The exit is this host thread's
   (host-rec-pending-cell)"
  (declare (type u64 pc) (type u32 slot))
  (let ((cell (host-rec-pending-cell)))
    (when (and (/= cell +code-full+) (= pc (host-rec-pending-pc)) (= (host-rec-pending-gen) *rec-gen*))
      (host-code-link cell (aref *rec-entry* slot) pc (aref *rec-len* slot))))
  (host-rec-pending-set +code-full+ 0 0)
  nil)

(defun rec-chain-room (stop max len)
  "the instructions a run that starts with a block of LEN may take through links: MAX when no linked
   block can hold STOP, else LEN (the first block alone). None can when STOP is none (all ones) or
   0: the run loop never enters a block at STOP, so no cell names one there, and a block that held
   address 0 would start at it"
  (declare (type u64 stop) (type u32 max len))
  (if (or (= stop #xFFFFFFFFFFFFFFFF) (= stop 0)) max len))

(defun rec-run-one (cpu stop max)
  "run the block at pc, and the blocks its exits link to while they fit in MAX and cannot pass STOP;
   when the block would pass STOP or MAX (> 0), interpret its instructions up to them instead -> the
   instructions run"
  (declare (type a64 cpu) (type u64 stop) (type u32 max))
  (let* ((pc (a64-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (rec-link-pending pc slot)
    (if (and (<= len max) (not (and (> stop pc) (< stop (+ pc (* 4 len))))))
        (let ((n (host-code-run-chain-wide (aref *rec-entry* slot) cpu (rec-chain-room stop max len))))
          (host-rec-count-add +rec-count-entered+ 1)
          (when (> n len) (host-rec-count-add +rec-count-linked+ 1))
          (host-rec-count-add +rec-count-ran+ n)
          (host-rec-count-add +rec-count-ran-native+ (host-code-chain-native))
          (host-rec-pending-set (host-code-last-cell) (a64-pc cpu) *rec-gen*)
          n)
        ;; the block at each next address reaches at least as far as this one, so it would not
        ;; fit either: stepping here rather than through the run loop translates none of them
        (let ((n 0))
          (declare (type u32 n))
          (loop
            (a64-step cpu)
            (setq n (+ n 1))
            (when (or (>= n max) (>= n len) (= (a64-pc cpu) stop) (/= (a64-exc cpu) 0)
                      (/= (a64-pc cpu) (wrap 64 (+ pc (* 4 n)))))
              (return n)))))))

(defun rec-run (cpu stop max)
  "a64-run's contract, with recompiled blocks"
  (declare (type a64 cpu) (type u64 stop) (type u32 max))
  (let ((n 0))
    (declare (type u32 n))
    (loop
      (when (or (= (a64-pc cpu) stop) (/= (a64-exc cpu) 0) (>= n max)) (return n))
      (setq n (+ n (rec-run-one cpu stop (- max n)))))))

;; the reference of host-code-run-wide (hosts.lisp): what the block's code does, by the
;; interpreter, for a Lisp that cannot run machine code
(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (a64-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (a64-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu 0) (return n)))))

;; the reference of host-code-run-chain-wide: the blocks run as above, one after the other
;; through the cells, as the exits' code takes them. An exit is the normal end when every
;; instruction the interpreter stood in for went on to the next one (a native branch ends the
;; block normally)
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
  (let ((slot (rec-slot (a64-pc cpu))))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (a64-pc cpu) entry))
    (loop
      (let* ((mask (aref *rec-mask* slot)) (n (rec-reference-block slot cpu))
             (native (logcount (if (>= n 64) mask (logand mask (- (ash 1 n) 1))))))
        (when (= *ref-normal* 0)
          ;; an early exit: the instruction that left was interpreted
          (setq *ref-chain-native* (+ *ref-chain-native* native))
          (return (+ *ref-chain-total* n)))
        (setq *ref-chain-total* (+ *ref-chain-total* n) *ref-chain-left* (- *ref-chain-left* n)
              *ref-chain-native* (+ *ref-chain-native* native))
        (let* ((cell (aref *rec-cell* slot)) (e (aref *ref-link-entry* cell)) (pc (a64-pc cpu)))
          (if (and (/= e 0) (= (aref *ref-link-pc* cell) pc) (<= (aref *ref-link-len* cell) *ref-chain-left*))
              (setq slot (rec-slot pc))
              (progn (setq *ref-chain-last* cell)
                     (return *ref-chain-total*))))))))

;;; ---- Horizon's thread runs ------------------------------------------------------------

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: Horizon's threads interpreted (--interp), as without src/rec")

;; the kernel's OS-RUN (src/sys/horizon/kernel/thread.lisp: a thread's A64 code up to an exception,
;; a jump to 0 or MAX instructions) runs blocks. Without the kernel (a build with the services
;; switch off) nothing would run them: the CPU would be interpreted while the run's first line says
;; recompiled, so that build is refused
(declaim (type u8 *rec-stale*))
(defparameter *rec-stale* 0 "1: guest code went (Horizon's OS-CODE-GONE): every block is dropped before the next run")

(defun rec-drop-stale ()
  "every block dropped, as rec-room drops them (the other host threads stopped, the translation lock held), when
   guest code went since the last drop. The table is keyed by address alone and the exits' cells link blocks by
   address: a block of code that went, or a cell into it, would run in place of the code that comes to the same
   addresses later (ldr:ro's next NRO there)"
  (rec-stop-world)
  (rec-lock)
  (when (= *rec-stale* 1)
    (setq *rec-stale* 0)
    (rec-reset))
  (host-rec-unlock)
  (rec-resume-world)
  nil)

(defmacro define-os-run ()
  (let ((name (and (find-package :sys.horizon.kernel) (find-symbol "OS-RUN" :sys.horizon.kernel)))
        (gone (and (find-package :sys.horizon.kernel) (find-symbol "OS-CODE-GONE" :sys.horizon.kernel))))
    (unless name
      (error "the A64 recompiler runs Horizon's threads (OS-RUN of src/sys/horizon/kernel/thread.lisp), and ~
              this build has no kernel (the services switch is off): -DXSPE_MACHINE_INTERP=ON interprets"))
    `(progn
       ;; a thread's run first drops the blocks of code that went: it holds no lock of the kernel here, as a
       ;; lookup that calls rec-room holds none
       (defun ,name (cpu max)
         (declare (type a64 cpu) (type u32 max))
         (when (/= *rec-stale* 0) (rec-drop-stale))
         (if (= *rec-enabled* 0)
             (a64-run cpu 0 max)
             (rec-run cpu 0 max)))
       ;; the kernel's OS-CODE-GONE (an SVC's or a service's, with the kernel's lock held): the drop waits for
       ;; the next run
       ,@(when gone
           `((defun ,gone (a size)
               (declare (type (unsigned-byte 64) a size) (ignorable a size))
               (setq *rec-stale* 1)
               nil))))))

(define-os-run)
