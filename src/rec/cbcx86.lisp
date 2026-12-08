;;;; cbcx86.lisp - the C bitcode on x86-64: the emitters, the step entries and the run loops.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The glue of the cbc guest (src/isa/cbc: what tools/xcc lowers C to) on
;;;; the x86-64 host, with its register map (cbcx86m.lisp): its
;;;; DEFINE-REC-GUEST (guest.lisp), its fetch, step body and run loops; the
;;;; rest of src/rec is guest-neutral. The PowerPC's glue (ppcx86.lisp) is
;;;; its model: blocks of words keyed by their address, memory the flat
;;;; memory. What differs: a word is 8 bytes (the recompiler takes the
;;;; guest's width, DEFCONTROL :insn-bytes), and the bitcode has no HLE: its
;;;; system calls (sys, src/isa/cbc/sys.lisp) run in the interpreter, which
;;;; calls the resolute.
;;;;
;;;; (rec-run cpu stop max) is a drop-in for (cbc-run cpu max), with a stop
;;;; address: run until pc = STOP, an exception is pending (halt and exit
;;;; are :breakpoint), or MAX instructions ran -> the number run. With
;;;; *rec-enabled* 0 (--interp) it interprets.

(in-package :rec)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (use-package :isa.cbc :rec))

;; in the native memory mode (XSPE_CBC_NATIVE, src/isa/cbc/state.lisp) the memory is the wide space whole at
;; base 0: a plan's access is [membase + addr], and an ahead-of-time object's runtime gives membase 0
;; (tools/cbcaot)
(defmacro define-cbc-rec-space ()
  (when (member :cbc-native (core::build-features))
    '(define-rec-wide-space isa.cbc::cbc)))
(define-cbc-rec-space)

;;; ---- the emitters, from (cbc-x86-tilings) ----------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun cbc-hook-p (insn)
    "the bitcode has no HLE hooks"
    (declare (ignore insn))
    nil)

  (defun cbc-ends-block-p (insn)
    "does INSN change the flow of control: a branch, a call, a jump through a register (they write
     npc), halt, or sys (it leaves the machine)?"
    (labels ((npc-p (x)
               (cond ((symbolp x) (and x (string= (symbol-name x) "CBC-NPC")))
                     ((atom x) nil)
                     ((eq (car x) 'quote) nil)
                     (t (or (npc-p (car x)) (npc-p (cdr x)))))))
      (or (member (symbol-name (insn-name insn)) '("SYS" "HCALL" "HALT") :test #'string=)
          (npc-p (isel::insn-canon insn))))))

(defmacro cbc-step-body (fn)
  "one cbc instruction (its function FN) as cbc-step runs it, the decoding done: true when the block
   must be left (an exception, or the instruction went elsewhere than the next one)"
  `(with-isa (cbc)
     (let ((pc (cbc-pc cpu)))
       (step-begin)
       (,fn cpu insn)
       (when (= (cbc-exc cpu) 0)
         (step-end))
       (or (/= (cbc-exc cpu) 0) (/= (cbc-pc cpu) (wrap 64 (+ pc 8)))))))

;;; ---- the state and the step entry ----------------------------------------------------

;; the ahead-of-time translator (aot.lisp) reads the image's words instead
(declaim (notinline rec-fetch))
(defun rec-fetch (addr)
  "the instruction word at ADDR: 64 bits, little-endian, as cbc-step fetches it"
  (declare (type u64 addr))
  (cbc-fetch addr))

;; the interpreter for one instruction, called from recompiled code for a word no instruction
;; decodes: one step at (cbc-pc cpu), which raises :illegal; true when the block must be left
(define-entry rec-step "rec_step" (cpu insn)
  (declare (type cbc cpu) (type u64 insn) (ignore insn))
  (cbc-step-leaves cpu))

;; cbc as a guest of the recompiler (guest.lisp): its emitters from (cbc-x86-tilings), its block
;; ends, an interpreter entry per instruction, its translator and lookup, its blocks linked
(define-rec-guest :cbc :isa cbc :prefix rec :decode cbc-decode :fetch rec-fetch
  :plans (cbc-x86-tilings) :ends-block-p cbc-ends-block-p :hook-p cbc-hook-p
  :step cbc-step-body :step-default rec-step :chain t)

;; a block of cbc code: uint32_t (*)(cbc *cpu, uint8_t *mem) -> the instructions run. A Lisp runs no
;; machine code: the reference interprets the guest instructions the block was made from, with the
;; block's exit rules (rec-reference-run), which is what the code must do
(defhost host-code-run ((entry u32) (cpu cbc)) u32
  (rec-reference-run entry cpu))

(defhost host-code-run-chain ((entry u32) (cpu cbc) (left u32)) u32
  (rec-reference-chain entry cpu left))

;;; ---- run loops ------------------------------------------------------------------------

(defun rec-link-pending (pc slot)
  "the run at PC (its block in SLOT) follows the exit the last run returned from: that exit's cell
   names this block, unless a drop came in between"
  (declare (type u64 pc) (type u32 slot))
  (let ((cell (host-rec-pending-cell)))
    (when (and (/= cell +code-full+) (= pc (host-rec-pending-pc)) (= (host-rec-pending-gen) *rec-gen*))
      (host-code-link cell (aref *rec-entry* slot) pc (aref *rec-len* slot))))
  (host-rec-pending-set +code-full+ 0 0)
  nil)

(defun rec-run-one (cpu stop max)
  "run the block at pc, and the blocks its exits link to while they fit in MAX and STOP is not within
   reach; when the block would pass STOP or MAX, interpret its instructions up to them instead -> the
   instructions run"
  (declare (type cbc cpu) (type u64 stop) (type u32 max))
  (let* ((pc (cbc-pc cpu)) (slot (rec-lookup pc)) (len (aref *rec-len* slot)))
    (rec-link-pending pc slot)
    (if (and (<= len max) (not (and (> stop pc) (< stop (+ pc (* 8 len))))))
        (let ((n (host-code-run-chain (aref *rec-entry* slot) cpu (if (= stop #xFFFFFFFFFFFFFFFF) max len))))
          (host-rec-count-add +rec-count-entered+ 1)
          (when (> n len) (host-rec-count-add +rec-count-linked+ 1))
          (host-rec-count-add +rec-count-ran+ n)
          (host-rec-count-add +rec-count-ran-native+ (host-code-chain-native))
          (host-rec-pending-set (host-code-last-cell) (cbc-pc cpu) *rec-gen*)
          n)
        (let ((n 0))
          (declare (type u32 n))
          (loop
            (cbc-step cpu)
            (setq n (+ n 1))
            (when (or (>= n max) (>= n len) (= (cbc-pc cpu) stop) (/= (cbc-exc cpu) 0)
                      (/= (cbc-pc cpu) (wrap 64 (+ pc (* 8 n)))))
              (return n)))))))

(declaim (type u8 *rec-enabled*))
(defparameter *rec-enabled* 1 "0: rec-run interprets (the run interface's --interp), as without src/rec")

(defun rec-run (cpu stop max)
  "cbc-run's contract, with a stop address, with recompiled blocks"
  (declare (type cbc cpu) (type u64 stop) (type u32 max))
  (let ((n 0))
    (declare (type u32 n))
    (loop
      (when (or (= (cbc-pc cpu) stop) (/= (cbc-exc cpu) 0) (>= n max)) (return n))
      (if (= *rec-enabled* 0)
          (progn (cbc-step cpu) (setq n (+ n 1)))
          (setq n (+ n (rec-run-one cpu stop (- max n))))))))

;; the reference of host-code-run (hosts.lisp): what the block's code does, by the interpreter
(defun rec-reference-run (entry cpu)
  (let* ((slot (rec-slot (cbc-pc cpu))) (len (aref *rec-len* slot)) (n 0))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (cbc-pc cpu) entry))
    (loop
      (when (>= n len) (return n))
      (setq n (+ n 1))
      (when (rec-step cpu 0) (return n)))))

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
  (let ((slot (rec-slot (cbc-pc cpu))))
    (unless (= (aref *rec-entry* slot) entry)
      (error "no block at ~X has entry ~D" (cbc-pc cpu) entry))
    (loop
      (let* ((mask (aref *rec-mask* slot)) (n (rec-reference-block slot cpu))
             (native (logcount (if (>= n 64) mask (logand mask (- (ash 1 n) 1))))))
        (when (= *ref-normal* 0)
          (setq *ref-chain-native* (+ *ref-chain-native* native))
          (return (+ *ref-chain-total* n)))
        (setq *ref-chain-total* (+ *ref-chain-total* n) *ref-chain-left* (- *ref-chain-left* n)
              *ref-chain-native* (+ *ref-chain-native* native))
        (let* ((cell (aref *rec-cell* slot)) (e (aref *ref-link-entry* cell)) (pc (cbc-pc cpu)))
          (if (and (/= e 0) (= (aref *ref-link-pc* cell) pc) (<= (aref *ref-link-len* cell) *ref-chain-left*))
              (setq slot (rec-slot pc))
              (progn (setq *ref-chain-last* cell)
                     (return *ref-chain-total*))))))))
