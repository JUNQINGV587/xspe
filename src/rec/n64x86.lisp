;;;; n64x86.lisp - the N64's RSP on x86-64: its emitters, its DMEM accesses, its code by content, its runs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The N64's second MIPS guest on x86-64 (the first, the VR4300, is
;;;; mips.lisp's and n64.lisp's on every host of the family): the RSP's
;;;; scalar unit (the model rsp, src/isa/mips/rsp.lisp), its register map
;;;; n64x86m.lisp's :rsp. IA-32 has no map of it, and no such file: the RSP
;;;; runs in its interpreter there.
;;;;
;;;; Its emitters and its branches with their delay slots are mips.lisp's
;;;; (DEFINE-MIPS-EMITTERS, DEFINE-MIPS-BLOCK-GLUE: the RSP-REC- functions),
;;;; from the plans of src/isel/mipsx86.lisp's pair (:x86 :rsp): an instruction with
;;;; one GPR result, the conditions of the branches a block holds, and the
;;;; loads and stores of DMEM, a window of guest memory at 0400_0000h whose
;;;; offset is cut to 12 bits (src/isel/guest-mips.lisp, "Windows"). A load
;;;; or store whose bytes do not wrap at DMEM's end is one host access at
;;;; guest memory + 0400_0000h + the offset, its bytes swapped (the guest's
;;;; order is big-endian); one that wraps is the interpreter's (RSP-REC-
;;;; EMIT-WINDOW). COP0 (MFC0, MTC0: the SP's and DP's registers, whose
;;;; effects are the machine's: DMA, the RDP, the semaphore), BREAK and the
;;;; vector unit (COP2) run in a block through the interpreter, whose entry
;;;; RSP-REC-STEP leaves the block on a stop request (BREAK, a halt) or
;;;; when a write reached a block's code.
;;;;
;;;; Its code is IMEM, 4 KiB that DMA and the CPU rewrite while games run
;;;; (one microcode after another, overlays): its blocks are kept by their
;;;; words (lcode.lisp's table, one instance; the SPU's way), and every
;;;; write into IMEM is told to it (sys.n64's RSP-IMEM-WRITTEN, defined
;;;; here), so that a block whose words changed is compared again. Its pc
;;;; is a 12-bit offset: the targets and npc it stores are cut to it
;;;; (*REC-PC-MASK*, FFCh as RSP-STEP-POST cuts them).
;;;;
;;;; The run (sys.n64's RSP-BLOCK-STEPS, defined here): the RSP runs a block
;;;; when the instruction at its pc starts one, it is not in a delay slot
;;;; and the block fits in what is left of its budget (sp.lisp,
;;;; RSP-RUN-CYCLES: one RCP cycle an instruction), so that it runs the same
;;;; instructions in the same cycles as the steps it stands for; else the
;;;; run steps one. Its blocks link (hosts.lisp, the local table's way: a
;;;; cell per instance, which holds while its target's IMEM pages were not
;;;; written since it was filled): a block's normal end goes on into the next
;;;; within what is left of the budget, as RSP-REC-STEPS would run it, since
;;;; a normal end leaves what it asks: no delay slot, no exception, no write
;;;; over code (an interpreted instruction that makes one leaves), a block
;;;; that starts at its pc (the cell's).

(in-package :rec)

;;; ---- its emitters and its branches (mips.lisp) ------------------------------------------------

(define-mips-emitters :isa 'isa.mips::rsp :prefix rsp-rec :key :x86 :mask #xFFC :access :window)

(defun rsp-rec-window-p (insn)
  "is INSN a DMEM access with a native way whose plans hold under its
   fields (a guard, as a base or a register r0 may fail one: then it is the
   interpreter's whole)? Counts their registers (the first pass)"
  (declare (type u32 insn))
  (and (/= (rsp-rec-window-bits insn) 0) (rsp-rec-window-addr insn nil) (rsp-rec-window-value insn nil)))

(defun rsp-rec-window-count (insn)
  "an access's temporaries, the first pass (RSP-REC-WINDOW-P counted its registers)"
  (declare (type u32 insn) (ignore insn))
  (rec-need-temps 3)
  nil)

;; A load or store of DMEM: the offset's plans into (:keep 0) (K0), a
;; store's register's into (:keep 1) (K1). Bytes that wrap at DMEM's end
;; (an offset past 1000h less the access's bytes; a byte never wraps) are
;; the interpreter's, called from the block, after the aliases are stored
;; (as mips.lisp's REC-EMIT-LOAD does). Else one host access at guest
;; memory + 0400_0000h + K0: a load reads into K0, swaps its bytes into the
;; value's (big-endian), and gives them to the value's plans as the loaded
;; bits; a store swaps K1's and writes them.
(defun rsp-rec-emit-window (at i insn prev)
  "the DMEM access INSN at AT, the block's I-th (RSP-REC-WINDOW-P: its plans
   hold), natively, or through the interpreter where its bytes wrap; PREV
   unused (the RSP has no load delay)"
  (declare (type u64 at) (type u32 i insn) (type u8 prev) (ignore prev))
  (let ((n (rsp-rec-window-bits insn)) (store (rsp-rec-window-store-p insn)) (slow 0) (done 0)
        (base isa.mips:+rsp-dmem+))
    (declare (type u32 n slow done base))
    (when (> n 8) (rec-flush-dirty))
    ;; the temporaries free again: RSP-REC-WINDOW-P counted the plans
    (setq *rec-reserved* 0)
    (rec-begin-insn)
    (rsp-rec-window-addr insn t)
    (when store (rsp-rec-window-value insn t))
    (let ((k0 (aref *rec-kept* 0)) (k1 (aref *rec-kept* 1)) (m (rec-reg :membase)))
      (declare (type u8 k0 k1 m))
      (when (> n 8)
        (rec-x86 (rec-form cmp.r/m32.imm32) 0 k0 0 (- #x1000 (ash n -3)))
        (rec-x86 (rec-form ja.rel32) 0 0 0 0)
        (setq slow *rec-pos*))
      (if store
          (case n
            (8 (rec-emit-m (rec-form mov.r/m8.r8) k1 m k0 1 base 0 0))
            (16 (rec-x86 (rec-form rol.r/m16.imm8) 0 k1 0 8)
                (rec-emit-m (rec-form mov.r/m16.r16) k1 m k0 1 base 0 0))
            (t (rec-x86 (rec-form bswap.r32) 0 k1 0 0)
               (rec-emit-m (rec-form mov.r/m32.r32) k1 m k0 1 base 0 0)))
          (progn
            (case n
              (8 (rec-emit-m (rec-form movzx.r32.r/m8) k0 m k0 1 base 0 0))
              (16 (rec-emit-m (rec-form movzx.r32.r/m16) k0 m k0 1 base 0 0)
                  (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
                  (rec-x86 (rec-form shr.r/m32.imm8) 0 k0 0 16))
              (t (rec-emit-m (rec-form mov.r32.r/m32) k0 m k0 1 base 0 0)
                 (rec-x86 (rec-form bswap.r32) 0 k0 0 0)))
            (setf (aref *rec-loaded* 0) k0)
            (setq *rec-reserved* 0)
            (rec-reserve k0)
            (rsp-rec-window-value insn t)))
      (setq *rec-reserved* 0)
      (when (> n 8)
        (let ((dirty *rec-dirty*))
          (declare (type u64 dirty))
          (rec-x86 (rec-form jmp.rel32) 0 0 0 0)
          (setq done *rec-pos*)
          ;; the interpreter's way; after it the aliases are what the state
          ;; holds, so the native way's dirty ones stay right
          (rec-patch-rel32 slow)
          (rec-emit-fallback at i insn (rsp-rec-step-address insn))
          (setq *rec-dirty* dirty)
          (rec-patch-rel32 done)))))
  t)

(define-mips-block-glue rsp-rec :isa 'isa.mips::rsp :map :rsp :step-address rsp-rec-step-address :mask #xFFC
  :access-p rsp-rec-window-p :count-access rsp-rec-window-count :emit-access rsp-rec-emit-window)

;;; ---- its code: IMEM, by content (lcode.lisp) --------------------------------------------------

(defun rsp-rec-fetch (mem addr)
  "the RSP's instruction word at IMEM offset ADDR (guest memory at 0400_1000h,
   big-endian; MEM, the table's memory, names none: IMEM is guest memory).
   Read where it is, as the RSP's own fetch reads it (rsp.lisp, RSP-FETCH),
   never through the CPU's bus: there IMEM is the RSP's to share, and on
   the RSP's thread its wait for the RSP's window (sys.n64's RSP-SYNC)
   would wait for itself"
  (declare (type u32 mem addr) (ignore mem))
  (mem-read 32 (+ isa.mips:+rsp-imem+ (logand addr #xFFC))))

;; one RSP: one instance; IMEM's 1024 words fill a fast table
(define-local-code isa.mips::rsp :instances 1 :space 12 :fetch rsp-rec-fetch :mem-type u32
  :slot-bits 14 :pool-bits 16)

;; whether a block starts at each IMEM word (RSP-REC-BLOCK-AT): known not
;; to, remembered until the word or the one after it (a branch's slot) is
;; written
(declaim (type (simple-array u8 (1024)) *rsp-rec-start*))
(defparameter *rsp-rec-start* (make-array 1024 :element-type '(unsigned-byte 8) :initial-element 0)
  "each IMEM word: 1 no block starts there (an instruction no block holds, or a branch whose slot none does),
   0 not known")

;; every write into IMEM (sp.lisp: a DMA, the CPU's stores, the reset and
;; the boot): the blocks on the pages it touched are compared again, and a
;; block that is running leaves after the instruction that made the write
;; (an MTC0 that started a DMA: RSP-REC-STEP)
(defun sys.n64::rsp-imem-written (addr nbytes)
  (declare (type u32 addr nbytes))
  (when (lcode-wrote 0 addr nbytes) (host-lcode-leave-set 1))
  ;; the words written and the one before (whose slot one may be) are not known any more
  (let ((w (logand (- (ash addr -2) 1) 1023)))
    (declare (type u32 w))
    (dotimes (k (min 1024 (+ (ash (+ nbytes 3) -2) 2)))
      (setf (aref *rsp-rec-start* (logand (+ w k) 1023)) 0)))
  nil)

;;; ---- the interpreter entries ---------------------------------------------------------------

;; An RSP instruction a block calls the interpreter for, at its pc (made
;; exact by the block): true when the block must be left (a stop request:
;; BREAK or a halt, which the run takes; the instruction went elsewhere
;; than the next one, or began a branch, whose delay slot the run then
;; steps; or a write reached a block's code). So an instruction whose
;; writes symexec cannot follow (the vector unit's lanes) may stand in a
;; block: whatever it did to the flow of control, the block ends there.
(defmacro rsp-rec-step-body (form)
  "FORM, a step of the RSP at its pc, then whether the block must be left (above)"
  `(let ((pc (isa.mips::mips-pc cpu)))
     ,form
     (or (/= (isa.mips::mips-exc cpu) 0) (/= (isa.mips::mips-pc cpu) (logand (+ pc 4) #xFFC))
         (/= (isa.mips::mips-jmp cpu) 0) (/= (host-lcode-leave) 0))))

;; a word no instruction encodes: the whole step (which fetches it again: RSP-RESERVED)
(define-entry rsp-rec-step "rsp_rec_step" (cpu insn)
  (declare (type isa.mips::mips cpu) (type u32 insn) (ignore insn))
  (rsp-rec-step-body (isa.mips::rsp-step cpu)))

;; each instruction's own entry (C name rsp_rec_step_<index>), its word
;; decoded when the block was translated: the step around the instruction's
;; function (exec.lisp, MIPS-INSN-STEP), no fetch and no decoding
(defmacro define-rsp-rec-steps ()
  (let ((insns (isa-insn-list 'isa.mips::rsp)))
    (flet ((name (i) (intern (format nil "RSP-REC-STEP/~A" (symbol-name (insn-name i))) :rec)))
      `(progn
         ,@(loop for i in insns
                 collect `(define-entry ,(name i) ,(format nil "rsp_rec_step_~D" (insn-index i)) (cpu insn)
                            (declare (type isa.mips::mips cpu) (type u32 insn))
                            (rsp-rec-step-body (isa.mips::mips-insn-step :rsp (,(insn-fn i) cpu insn)))))
         (defun rsp-rec-step-address (insn)
           "the interpreter entry for INSN: (cpu insn) -> true to leave the block"
           (declare (type u32 insn))
           (case (isa.mips::rsp-decode insn)
             ,@(loop for i in insns collect `(,(insn-index i) (entry-address ,(name i))))
             (t (entry-address rsp-rec-step))))))))

(define-rsp-rec-steps)

;;; ---- translating ---------------------------------------------------------------------------------

(declaim (type u8 *rsp-rec-enabled*) (type u64 *rsp-rec-native* *rsp-rec-fallback*))
(defparameter *rsp-rec-enabled* 1 "0: the RSP runs in its interpreter")
(defparameter *rsp-rec-native* 0 "instructions translated natively")
(defparameter *rsp-rec-fallback* 0 "instructions translated as interpreter calls")

(defun rsp-rec-slot-ok (mem at insn)
  "is INSN at AT a branch a block holds with its delay slot, the next word,
   which is neither outside nor such a branch (the two end the block)?"
  (declare (type u32 mem at insn))
  (and (rsp-rec-delay-branch-p at insn)
       (let* ((sa (logand (+ at 4) #xFFC)) (slot (rsp-rec-fetch mem sa)))
         (not (or (rsp-rec-outside-p slot) (rsp-rec-delay-branch-p sa slot))))))

(defun rsp-rec-starts-p (pc)
  "does a block start at PC: the instruction there is one a block holds?"
  (declare (type u32 pc))
  (let ((insn (rsp-rec-fetch 0 pc)))
    (if (/= (rsp-rec-branch-kind insn) 0)
        (rsp-rec-slot-ok 0 pc insn)
        (not (rsp-rec-outside-p insn)))))

(defun rsp-rec-translate (inst mem pc)
  "translate the RSP's block at PC, an IMEM offset (INST and MEM the
   table's: one instance, its memory guest memory) -> its slot, or
   +rec-no-room+. As block.lisp's REC-TRANSLATE-KEY: a pass that counts the
   registers, up to an instruction no block holds or a branch and its slot,
   then the code"
  (declare (type u32 inst mem pc))
  (let ((n 0) (end nil) (at pc))
    (declare (type u32 n at))
    (dotimes (g *rec-gprs-held*) (setf (aref *rec-uses* g) 0))
    (setq *rec-temps-max* 0 *rec-chain* 1 *rec-cell-per-inst* 1 *rec-chain-guard* -1 *rec-step-pos* 0)
    (rec-vbegin-block)
    (rsp-rec-block-begin 0)
    (loop
      (when (or end (>= n +rec-max-insns+)) (return))
      (let ((insn (rsp-rec-fetch mem at)))
        (cond
          ((and (/= (rsp-rec-branch-kind insn) 0) (<= (+ n 2) +rec-max-insns+) (rsp-rec-slot-ok mem at insn))
           (dotimes (k 2)
             (let ((w (rsp-rec-fetch mem at)))
               (setq *rec-insn-pc* at)
               (rsp-rec-count-one w)
               (setq at (logand (+ at 4) #xFFC) n (+ n 1))))
           (setq end t))
          ((rsp-rec-outside-p insn) (setq end t))
          (t
           (setq *rec-insn-pc* at)
           (rsp-rec-count-one insn)
           (setq at (logand (+ at 4) #xFFC) n (+ n 1))))))
    (rec-choose-hot)
    (rsp-rec-block-begin 0)
    (let ((entry (rec-emit-prologue)) (mask 0) (cell 0))
      (declare (type u64 mask) (type u32 cell))
      (setq at pc)
      (dotimes (i n)
        (let ((insn (rsp-rec-fetch mem at)))
          (rec-begin-insn)
          (setq *rec-insn-pc* at *rec-insn-index* i *rec-native-before* (logcount mask))
          (if (rsp-rec-emit-one at i insn)
              (setq *rsp-rec-native* (+ *rsp-rec-native* 1) mask (logior mask (ash 1 i)))
              (setq *rsp-rec-fallback* (+ *rsp-rec-fallback* 1)))
          (setq at (logand (+ at 4) #xFFC))))
      ;; a cell per instance (one RSP), its normal end's
      (setq cell (rec-new-cells +lcode-instances+))
      (setq *rec-cell-now* cell *rec-native-before* (logcount mask))
      (rec-emit-end at n (rsp-rec-block-end-pc at))
      (lcode-commit inst mem pc n entry mask cell))))

(defun rsp-rec-lookup (inst mem pc)
  "the slot of the RSP's block at PC, translated if need be under the
   translation lock (lcode.lisp's lookup, as define-rec-guest makes it for a
   local table), or +lcode-none+: on the RSP's own thread a block that does
   not fit drops nothing, the VR4300's thread may be in one of its blocks;
   it asks that thread to (n64.lisp, *REC-ROOM-WANTED*), and the RSP steps
   until it has"
  (declare (type u32 inst mem pc))
  (let ((slot (lcode-find inst mem pc)))
    (if (= slot +lcode-none+)
        (loop
          (rec-lock)
          (let* ((s (lcode-find inst mem pc))
                 (r (if (= s +lcode-none+) (rsp-rec-translate inst mem pc) s))
                 (gen *rec-gen*) (cause *rec-room-cause*))
            (declare (type u32 s r gen) (type u8 cause))
            (host-rec-unlock)
            (cond ((/= r +rec-no-room+) (return r))
                  ((sys.n64::rsp-side-p)
                   (setq *rec-room-gen* gen *rec-room-wanted* cause)
                   (return +lcode-none+))
                  (t (rec-room gen cause)))))
        slot)))

;;; ---- running -------------------------------------------------------------------------------------

;; a block of RSP code: uint32_t (*)(mips *cpu, uint8_t *mem, chain *c) ->
;; the instructions run, its own and those of the blocks its normal end went
;; on into through the cells of the instance the run named
;; (host-code-chain-ctx; the header). A Lisp runs no machine code: the
;; reference interprets the instructions the blocks were made from, with
;; their exit rules
(defhost host-code-run-chain-rsp ((entry u32) (cpu isa.mips::mips) (left u32)) u32
  (rsp-rec-reference-chain entry cpu left))

(defun rsp-rec-reference-chain (entry cpu left)
  (declare (type u32 entry left) (type isa.mips::mips cpu))
  (setq *ref-chain-total* 0 *ref-chain-left* left *ref-chain-last* +code-full+ *ref-chain-native* 0)
  (let ((slot (lcode-find 0 0 (isa.mips::mips-pc cpu))))
    (declare (type u32 slot))
    (unless (= (aref *lcode-entry* slot) entry)
      (error "no RSP block at ~X has entry ~D" (isa.mips::mips-pc cpu) entry))
    (loop
      (let ((len (aref *lcode-len* slot)) (mask (aref *lcode-mask* slot)) (k 0) (early nil))
        (declare (type u32 len k) (type u64 mask))
        (loop
          (when (or early (>= k len)) (return))
          (let ((leave (rsp-rec-step cpu 0)))
            (setq k (+ k 1))
            (when (and leave (or (< k len) (not (logbitp (- k 1) mask)))) (setq early t))))
        (when early
          (setq *ref-chain-native* (+ *ref-chain-native* (logcount (logand mask (- (ash 1 (- k 1)) 1)))))
          (return (+ *ref-chain-total* k)))
        (setq *ref-chain-native* (+ *ref-chain-native* (logcount (if (>= k 64) mask (logand mask (- (ash 1 k) 1)))))
              *ref-chain-total* (+ *ref-chain-total* k) *ref-chain-left* (- *ref-chain-left* k))
        (let* ((cell (aref *lcode-cell* slot)) (e (aref *ref-link-entry* cell)) (pc (isa.mips::mips-pc cpu))
               (next (lcode-find 0 0 pc)))
          (declare (type u32 cell e next))
          (if (and (/= e 0) (= (aref *ref-link-pc* cell) pc) (<= (aref *ref-link-len* cell) *ref-chain-left*)
                   (/= next +lcode-none+))
              (setq slot next)
              (progn (setq *ref-chain-last* cell)
                     (return *ref-chain-total*))))))))

(defun rsp-rec-link-pending (pc slot)
  "the run at PC (its block in SLOT) follows the exit the last run returned from: that exit's cell, the
   instance's own, names this block with the instance's epoch now and the block's pages, unless every block
   was dropped in between (host-rec-pending-cell, this host thread's)"
  (declare (type u32 pc slot))
  (let ((cell (host-rec-pending-cell)))
    (when (and (/= cell +code-full+) (= pc (host-rec-pending-pc)) (= (host-rec-pending-gen) *rec-gen*))
      (let* ((len (aref *lcode-len* slot))
             (end (+ pc (- (* +lcode-insn-bytes+ len) 1)))
             (p0 (ash (logand pc +lcode-addr-mask+) (- +lcode-page-shift+)))
             (p1 (ash (logand end +lcode-addr-mask+) (- +lcode-page-shift+))))
        (declare (type u32 len end p0 p1))
        (host-code-link-own cell (aref *lcode-entry* slot) pc len (aref *lcode-epoch* 0) (logior p0 (ash p1 8))))))
  (host-rec-pending-set +code-full+ 0 0)
  nil)

(defun rsp-rec-block-at (pc)
  "the slot of the RSP's block at PC, translated if need be, or +lcode-none+
   where none starts (remembered: *rsp-rec-start*), or while the code
   region waits to be emptied (RSP-REC-LOOKUP). A block found by its words
   started there when it was translated, from the same words"
  (declare (type u32 pc))
  (let ((slot (lcode-find 0 0 pc)))
    (cond ((/= slot +lcode-none+) slot)
          ((/= *rec-room-wanted* 0) +lcode-none+)
          ((rsp-rec-starts-p pc) (rsp-rec-lookup 0 0 pc))
          (t (setf (aref *rsp-rec-start* (ash pc -2)) 1) +lcode-none+))))

(defun rsp-rec-steps (cpu max)
  "the RSP's blocks from its pc, one after another, each when one starts at
   the pc, it is not in a delay slot, the last one ran whole with no stop
   request, and it has at most what is left of MAX instructions -> the
   instructions they ran; 0: none ran, the run steps one (sp.lisp). Nothing
   the run does between two steps changes then (a stop or a halt is a stop
   request: sp.lisp's RSP-RUN-CYCLES), so this is as many steps"
  (declare (type isa.mips::mips cpu) (type u32 max))
  (let ((ran 0) (entered 0) (native 0) (linked 0) (go (= *rsp-rec-enabled* 1)))
    (declare (type u32 ran entered native linked))
    (host-lcode-leave-set 0)
    ;; a cell is filled by the run that follows its exit, in this call: none carries over from another
    (host-rec-pending-set +code-full+ 0 0)
    (loop
      (unless go (return))
      (setq go nil)
      (let ((pc (isa.mips::mips-pc cpu)))
        (when (and (= (isa.mips::mips-bd cpu) 0) (= (aref *rsp-rec-start* (ash pc -2)) 0))
          (let ((slot (rsp-rec-block-at pc)))
            (when (/= slot +lcode-none+)
              (let ((len (aref *lcode-len* slot)))
                (rsp-rec-link-pending pc slot)
                (when (<= len (- max ran))
                  (host-code-chain-ctx 0 *lcode-stamp*)
                  (let ((n (host-code-run-chain-rsp (aref *lcode-entry* slot) cpu (- max ran))))
                    (declare (type u32 n))
                    (setq ran (+ ran n) entered (+ entered 1) native (+ native (host-code-chain-native))
                          linked (+ linked (if (> n len) 1 0)))
                    ;; a normal end that did not go on (its cell recorded) leaves the run to the next block, whose
                    ;; run fills that cell; an early one ends it
                    (host-rec-pending-set (host-code-last-cell) (isa.mips::mips-pc cpu) *rec-gen*)
                    (setq go (and (/= (host-code-last-cell) +code-full+) (= (isa.mips::mips-exc cpu) 0)
                                  (= (host-lcode-leave) 0)))))))))))
    (host-lcode-leave-set 0)
    (host-rec-pending-set +code-full+ 0 0)
    (unless (= entered 0)
      (host-rec-count-add +lcode-count-entered+ entered)
      (host-rec-count-add +lcode-count-ran+ ran)
      (host-rec-count-add +lcode-count-ran-native+ native)
      (host-rec-count-add +lcode-count-linked+ linked))
    ran))

(defun sys.n64::rsp-block-steps (cpu max)
  (declare (type isa.mips::mips cpu) (type u32 max))
  (rsp-rec-steps cpu max))

(defun rsp-rec-summary ()
  "the RSP's recompiler counts, after the run's summary (src/sys/n64/main.lisp)"
  (host-write-string "rec: RSP blocks ") (host-write-udec *lcode-blocks*)
  (host-write-string " (") (host-write-udec *rsp-rec-native*) (host-write-string " native, ")
  (host-write-udec *rsp-rec-fallback*) (host-write-string " interpreter calls), found by content ")
  (host-write-udec (lcode-found)) (host-write-string ", IMEM writes over code ") (host-write-udec (lcode-bumps))
  (host-write-string ", branches ") (host-write-udec *rsp-rec-branches*)
  (host-write-string " (native slots ") (host-write-udec *rsp-rec-slots-native*) (host-write-string ")")
  (host-write-string "; ran ") (host-write-udec (lcode-entered)) (host-write-string " blocks, ")
  (host-write-udec (lcode-ran)) (host-write-string " instructions (") (host-write-udec (lcode-ran-native))
  (host-write-string " native)")
  (host-newline)
  nil)
