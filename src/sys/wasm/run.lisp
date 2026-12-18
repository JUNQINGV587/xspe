;;;; run.lisp - running the store's functions: the ISA's executor over a module's code, its frames and blocks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; WASM-CALL runs a store function on one ISA state (*WR-CPU*, src/isa/wasm): each instruction is fetched from
;;;; the module's bytes in guest memory (WASM-FETCH) and run by WASM-EXECUTE, as the ISA's reference runner
;;;; (WASM-RUN) does it, here with the state of arrays a kit keeps:
;;;;
;;;;   blocks   a block, loop or if pushes an entry (its kind, where a branch to it goes, the stack height under
;;;;            it, its results: 0 or 1). Its end and its else are found by reading ahead once it is entered.
;;;;            A branch taken keeps the label's results and drops the rest; one to the function's own label
;;;;            returns. A block type that is a type index (several values) is an instance trap (16).
;;;;   frames   a call pushes a frame (the function, where to return, its blocks' and its stack's bases, its
;;;;            locals' count): its parameters leave the stack for its locals, the caller's locals are saved
;;;;            and come back on its return, its results go to its stack base. A tail call (return_call...)
;;;;            reuses the frame. Past +WR-FRAMES+ frames or the saved locals' room: a stack trap (8).
;;;;   calls    call names the instance's function index; call_indirect and call_ref a reference, which here
;;;;            is #x40000000 + the store function (the ISA's ref.func tag over the store's address, so a table
;;;;            or a global holds functions of any instance). call_indirect compares the types: a mismatch is
;;;;            trap +WR-TYPE-MISMATCH+.
;;;;   instances  the ISA state holds one instance's globals, table 0 and memory 0 (at its base, WASM-MEM-BASE).
;;;;            A call into another instance writes the state back to the store and loads the other's, and so
;;;;            does its return. memory.grow and table.grow go to the store (WASM-MEM-GROW: their room).
;;;;   host     a call of a function of *WR-HOST-INST* (wasi.lisp) runs WASI-CALL on the caller's stack and memory.
;;;;
;;;; WASM-CALL has *WR-FUEL* instructions; past them it ends (+WR-FUEL+). A machine runs a call in slices instead:
;;;; WASM-CALL-BEGIN, then WASM-CALL-RESUME with a slice's instructions until it answers other than +WR-MORE+. A
;;;; trap ends it with the ISA's exception kind in *WR-TRAP*; what it wrote stays. memory.init, data.drop,
;;;; table.init and elem.drop work on the instance's segments as link.lisp keeps them; the GC array forms over
;;;; segments, throw and the waits are instance traps (16).

(in-package :sys.wasm)

(defconstant +wr-frames+ 256)
(defconstant +wr-blocks+ 4096)
(defconstant +wr-saved+ 16384)
(defconstant +wr-values+ 16 "the arguments and results a call from the host takes")

;;; a call's outcome
(defconstant +wr-done+ 0)        ; returned: *WR-NRESULTS* results in *WR-RESULTS*
(defconstant +wr-trap+ 1)        ; trapped: the kind in *WR-TRAP* (the ISA's, src/isa/wasm/state.lisp, or below)
(defconstant +wr-exit+ 2)        ; proc_exit: its code in *WR-EXIT-CODE*
(defconstant +wr-fuel+ 3)        ; ran *WR-FUEL* instructions
(defconstant +wr-bad-call+ 4)    ; not a function of the module's, or not its argument count (in *WR-ARG*)
(defconstant +wr-more+ 255)      ; still running (inside)

(defconstant +wr-type-mismatch+ 32)   ; a trap beyond the ISA's kinds: call_indirect's type

(declaim (type u32 *wr-trap* *wr-exit-code* *wr-arg* *wr-nresults* *wr-depth* *wr-nc* *wr-nsaved* *wr-inst*
               *wr-mem* *wr-table* *wr-host-inst* *wr-m-end* *wr-m-else* *wr-call-nres*)
         (type u64 *wr-fuel* *wr-fuel-left* *wr-ran*))
(defparameter *wr-fuel* 100000000 "the instructions one WASM-CALL may run")
(defparameter *wr-fuel-left* 0)
(defparameter *wr-trap* 0)
(defparameter *wr-exit-code* 0)
(defparameter *wr-arg* 0)
(defparameter *wr-nresults* 0)
(defparameter *wr-call-nres* 0 "the running call's results' count")
(defparameter *wr-ran* 0 "the instructions every call ran (WASM-CALL-RESUME's)")
(defparameter *wr-depth* 0 "the frames: 1 .. *WR-DEPTH*")
(defparameter *wr-nc* 0 "the blocks open, every frame's")
(defparameter *wr-nsaved* 0 "the saved locals' entries in use")
(defparameter *wr-inst* 0 "the instance the ISA state holds, 0 none")
(defparameter *wr-mem* 0 "its memory 0 in the store, 0 none")
(defparameter *wr-table* 0 "its table 0 in the store, 0 none")
(defparameter *wr-host-inst* 0 "the instance whose functions are the host's (wasi.lisp), 0 none")
(defparameter *wr-m-end* 0 "WR-MATCH's answer: the address after the block's end, 0 none found")
(defparameter *wr-m-else* 0 "and after its else, 0 none")

(declaim (type wasm *wr-cpu* *wr-scan*))
(defvar *wr-cpu* (make-wasm) "the ISA state the calls run on")
(defvar *wr-scan* (make-wasm) "the state the reading ahead fetches with")

(define-wl-arrays
  ;; a frame: its function, where its caller goes on, the end of its code, its first block, its stack base, where
  ;; its caller's locals were saved, its locals' count, its results' count
  (*wr-f-func* 257 u32) (*wr-f-ret* 257 u32) (*wr-f-end* 257 u32) (*wr-f-cbase* 257 u32) (*wr-f-sbase* 257 u32)
  (*wr-f-lsave* 257 u32) (*wr-f-nlocals* 257 u32) (*wr-f-nres* 257 u32)
  ;; a block: 0 block, 1 loop, 2 if; a loop's start, the address after its end, the stack under it, its results
  (*wr-c-kind* 4096 u32) (*wr-c-start* 4096 u32) (*wr-c-end* 4096 u32) (*wr-c-height* 4096 u32)
  (*wr-c-arity* 4096 u32)
  ;; a call's arguments and results (their bits)
  (*wr-args* 16 u64) (*wr-results* 16 u64))
(declaim (type (simple-array v128 (16384)) *wr-saved*))
(defvar *wr-saved* (make-array 16384 :element-type 'v128 :initial-element 0) "the callers' locals")

(defmacro wr-trap (kind) `(progn (setq *wr-trap* ,kind) +wr-trap+))

(defun wr-next (cpu)
  (declare (type wasm cpu))
  (setf (wasm-pc cpu) (wasm-npc cpu))
  +wr-more+)

;;; ---- the instance the ISA state holds ----------------------------------------------------------------------

(defun wr-ref-out (type v)
  "a store value of value type TYPE as the ISA state holds it: a function reference tagged"
  (declare (type u32 type) (type u64 v))
  (if (and (= type #x70) (/= v 0)) (logior #x40000000 v) v))

(defun wr-ref-in (type v)
  (declare (type u32 type) (type u64 v))
  (if (= type #x70) (wrap 30 v) v))

(defun wr-leave (cpu)
  "the ISA state's globals and table written back to the store (its memory's pages are there already)"
  (declare (type wasm cpu))
  (let ((inst *wr-inst*))
    (declare (type u32 inst))
    (unless (= inst 0)
      (dotimes (k (aref *wl-i-ng* inst))
        (let ((g (wasm-global-addr inst k)))
          (declare (type u32 g))
          (when (= (aref *wl-g-mut* g) 1)
            (setf (aref *wl-g-val* g) (wr-ref-in (aref *wl-g-type* g) (wrap 64 (aref (wasm-globals cpu) k)))))))
      (unless (= *wr-table* 0)
        (let ((tt *wr-table*))
          (declare (type u32 tt))
          (setf (aref *wl-t-size* tt) (wasm-size cpu))
          (dotimes (k (wasm-size cpu))
            (setf (aref *wl-elems* (+ (aref *wl-t-base* tt) k))
                  (wrap 32 (wr-ref-in (aref *wl-t-type* tt) (aref (wasm-table cpu) k))))))))
    (setq *wr-inst* 0 *wr-mem* 0 *wr-table* 0)
    nil))

(defun wr-enter (cpu inst)
  "instance INST's globals, table 0 and memory 0 into the ISA state -> +WR-MORE+, or an instance trap when they
   do not fit it (more than 256 globals, a table of more than 1024 elements)"
  (declare (type wasm cpu) (type u32 inst))
  (let ((tt (if (> (aref *wl-i-nt* inst) 0) (wasm-table-addr inst 0) 0))
        (mm (if (> (aref *wl-i-nm* inst) 0) (wasm-mem-addr inst 0) 0)))
    (declare (type u32 tt mm))
    (if (or (> (aref *wl-i-ng* inst) 256) (and (/= tt 0) (> (aref *wl-t-room* tt) 1024)))
        (wr-trap 16)
        (progn
          (dotimes (k (aref *wl-i-ng* inst))
            (let ((g (wasm-global-addr inst k)))
              (declare (type u32 g))
              (setf (aref (wasm-globals cpu) k) (wr-ref-out (aref *wl-g-type* g) (aref *wl-g-val* g)))))
          (setf (wasm-size cpu) (if (= tt 0) 0 (aref *wl-t-size* tt)))
          (unless (= tt 0)
            (dotimes (k (aref *wl-t-size* tt))
              (setf (aref (wasm-table cpu) k)
                    (wrap 32 (wr-ref-out (aref *wl-t-type* tt) (aref *wl-elems* (+ (aref *wl-t-base* tt) k)))))))
          (if (= mm 0)
              (setf (wasm-mem-base cpu) 0 (wasm-pages cpu) 0 (wasm-limit cpu) 0)
              (setf (wasm-mem-base cpu) (wrap 32 (aref *wl-m-base* mm)) (wasm-pages cpu) (aref *wl-m-pages* mm)
                    (wasm-limit cpu) (aref *wl-m-room* mm)))
          (setq *wr-inst* inst *wr-mem* mm *wr-table* tt)
          +wr-more+))))

(defun wr-switch (cpu inst)
  (declare (type wasm cpu) (type u32 inst))
  (if (= inst *wr-inst*)
      +wr-more+
      (progn (wr-leave cpu) (wr-enter cpu inst))))

;;; ---- blocks ------------------------------------------------------------------------------------------------

(defun wr-match (at fend)
  "the end (and else) of the block whose body starts at AT, read ahead up to FEND: *WR-M-END* and *WR-M-ELSE*,
   the addresses after them (0: none; *WR-M-END* 0 for a body that does not end)"
  (declare (type u32 at fend))
  (setq *wr-m-end* 0 *wr-m-else* 0)
  (let ((p at) (depth 0) (more 1))
    (declare (type u32 p depth more))
    (loop while (= more 1) do
      (if (>= p fend)
          (setq more 0)
          (let ((w (wasm-fetch *wr-scan* p)))
            (declare (type u64 w))
            (if (= *wasm-bad* 1)
                (setq more 0)
                (progn
                  (case w
                    ((2 3 4 #x1F) (setq depth (+ depth 1)))
                    (5 (when (= depth 0) (setq *wr-m-else* (wasm-npc *wr-scan*))))
                    (#x0B (if (= depth 0)
                              (setq *wr-m-end* (wasm-npc *wr-scan*) more 0)
                              (setq depth (- depth 1)))))
                  (setq p (wasm-npc *wr-scan*))))))))
  nil)

(defun wr-block (cpu word pc fend)
  "block, loop or if at PC: its entry pushed, then the ISA's instruction (if takes its condition)"
  (declare (type wasm cpu) (type u64 word) (type u32 pc fend))
  (let ((b (mem-read 8 (+ pc 1))))
    (declare (type u32 b))
    ;; a value type or none is one byte with bit 6 set; else a type index
    (if (not (and (< b #x80) (logbitp 6 b)))
        (wr-trap 16)
        (progn
          (wr-match (wasm-npc cpu) fend)
          (cond ((= *wr-m-end* 0) (wr-trap 1))
                ((>= *wr-nc* +wr-blocks+) (wr-trap 8))
                ((and (= word 4) (= (wasm-sp cpu) 0)) (wr-trap 8))
                (t (let ((c *wr-nc*))
                     (declare (type u32 c))
                     (setf (aref *wr-c-kind* c) (case word (3 1) (4 2) (t 0))
                           (aref *wr-c-start* c) (wasm-npc cpu) (aref *wr-c-end* c) *wr-m-end*
                           (aref *wr-c-height* c) (- (wasm-sp cpu) (if (= word 4) 1 0))
                           (aref *wr-c-arity* c) (if (= b #x40) 0 1))
                     (setq *wr-nc* (+ c 1))
                     ;; a false condition goes past the else, or to the end (which closes the entry)
                     (when (= word 4)
                       (setf (wasm-target cpu) (if (/= *wr-m-else* 0) *wr-m-else* (- *wr-m-end* 1))))
                     (wasm-execute cpu (wrap 40 word))
                     (if (= (wasm-exc cpu) 0) (wr-next cpu) (wr-trap (wasm-exc cpu))))))))))

(defun wr-table-label (cpu pc)
  "br_table at PC: the label its index (the stack's top) chooses"
  (declare (type wasm cpu) (type u32 pc))
  (let* ((sp (wasm-sp cpu)) (i (if (> sp 0) (wrap 32 (aref (wasm-stack cpu) (- sp 1))) 0)) (label 0))
    (declare (type u32 sp i label))
    (setq *wasm-at* (+ pc 1))
    (let ((n (wrap 32 (wasm-fetch-leb 32 0))))
      (declare (type u32 n))
      (dotimes (k (+ n 1))
        (let ((v (wrap 32 (wasm-fetch-leb 32 0))))
          (declare (type u32 v))
          (when (or (= k i) (and (= k n) (>= i n))) (setq label v)))))
    label))

(defun wr-branch (cpu word pc)
  "else, br, br_if or br_table at PC: the label's target given, the ISA's instruction, then, when taken, the
   label's results kept and its blocks closed (a loop's kept), or the function's return"
  (declare (type wasm cpu) (type u64 word) (type u32 pc))
  (let* ((open (- *wr-nc* (aref *wr-f-cbase* *wr-depth*)))
         (depth (case word (5 0) (#x0E (wr-table-label cpu pc)) (t (wrap 32 (wasm-imm cpu))))))
    (declare (type u32 open depth))
    (if (> depth open)
        (wr-trap 1)
        (let* ((e (if (< depth open) (- *wr-nc* 1 depth) 0))
               (loopp (and (< depth open) (= (aref *wr-c-kind* e) 1))))
          (declare (type u32 e))
          (setf (wasm-target cpu)
                (cond ((= depth open) (wasm-npc cpu)) (loopp (aref *wr-c-start* e)) (t (aref *wr-c-end* e))))
          (wasm-execute cpu (wrap 40 word))
          (cond ((/= (wasm-exc cpu) 0) (wr-trap (wasm-exc cpu)))
                ((= (wasm-taken cpu) 0) (wr-next cpu))
                ((= depth open) (wr-return cpu))
                (t (let* ((arity (if loopp 0 (aref *wr-c-arity* e))) (h (aref *wr-c-height* e))
                          (sp (wasm-sp cpu)) (s (wasm-stack cpu)))
                     (declare (type u32 arity h sp))
                     (if (< sp (+ h arity))
                         (wr-trap 8)
                         (progn
                           (dotimes (i arity) (setf (aref s (+ h i)) (aref s (+ (- sp arity) i))))
                           (setf (wasm-sp cpu) (+ h arity))
                           (setq *wr-nc* (if loopp (+ e 1) e))
                           (wr-next cpu))))))))))

;;; ---- frames ------------------------------------------------------------------------------------------------

(defun wr-frame (cpu f ret tail)
  "store function F's frame (TAIL 1: in place of the current one), its parameters from the stack into its
   locals, the instance it belongs to in the ISA state, PC at its code -> +WR-MORE+ or a trap"
  (declare (type wasm cpu) (type u32 f ret tail))
  (let* ((fi (aref *wl-f-inst* f)) (m (aref *wl-i-mod* fi)) (ix (aref *wl-i-ix* fi))
         (ty (+ (mem-read 32 (+ ix wmod-ix-types)) (* wmod-type-size (aref *wl-f-type* f))))
         (np (mem-read 32 ty)) (nr (mem-read 32 (+ ty 8)))
         (ce (+ (mem-read 32 (+ ix wmod-ix-code)) (* wmod-code-size (aref *wl-f-code* f))))
         (start (+ m (mem-read 32 ce))) (size (mem-read 32 (+ ce 4)))
         (nl np) (sp (wasm-sp cpu)) (s (wasm-stack cpu)) (l (wasm-locals cpu)))
    (declare (type u32 fi m ix ty np nr ce start size nl sp))
    ;; its locals' declaration ([WASM3] 5.5.13)
    (setq *wmod-p* 0 *wmod-bad* 0)
    (dotimes (k (wrap 32 (wmod-leb start size 32 0)))
      (setq nl (wrap 32 (+ nl (wmod-leb start size 32 0))))
      (wmod-u8 start size))
    (cond ((= *wmod-bad* 1) (wr-trap 1))
          ((> nl 256) (wr-trap 16))
          ((< sp np) (wr-trap 8))
          ((and (= tail 0) (>= *wr-depth* +wr-frames+)) (wr-trap 8))
          ((and (= tail 0) (> (+ *wr-nsaved* (if (= *wr-depth* 0) 0 (aref *wr-f-nlocals* *wr-depth*))) +wr-saved+))
           (wr-trap 8))
          (t
           (let ((d *wr-depth*) (base (- sp np)))
             (declare (type u32 d base))
             (if (= tail 0)
                 ;; the caller's locals saved
                 (let ((cn (if (= d 0) 0 (aref *wr-f-nlocals* d))))
                   (declare (type u32 cn))
                   (setq d (+ d 1))
                   (setf (aref *wr-f-ret* d) ret (aref *wr-f-lsave* d) *wr-nsaved*)
                   (dotimes (i cn) (setf (aref *wr-saved* (+ *wr-nsaved* i)) (aref l i)))
                   (setq *wr-nsaved* (+ *wr-nsaved* cn)))
                 ;; a tail call: the frame's blocks closed, its stack from its base
                 (setq *wr-nc* (aref *wr-f-cbase* d) base (aref *wr-f-sbase* d)))
             (dotimes (i np) (setf (aref l i) (aref s (+ (- sp np) i))))
             (loop for i from np below nl do (setf (aref l i) 0))
             (setf (wasm-sp cpu) base)
             (setf (aref *wr-f-func* d) f (aref *wr-f-end* d) (+ start size) (aref *wr-f-cbase* d) *wr-nc*
                   (aref *wr-f-sbase* d) base (aref *wr-f-nlocals* d) nl (aref *wr-f-nres* d) nr)
             (setq *wr-depth* d)
             (setf (wasm-pc cpu) (+ start *wmod-p*))
             (wr-switch cpu fi))))))

(defun wr-return (cpu)
  "the current frame's return: its results to its stack base, its caller's locals and instance back"
  (declare (type wasm cpu))
  (let* ((d *wr-depth*) (nr (aref *wr-f-nres* d)) (sb (aref *wr-f-sbase* d)) (sp (wasm-sp cpu))
         (s (wasm-stack cpu)) (l (wasm-locals cpu)))
    (declare (type u32 d nr sb sp))
    (if (< sp (+ sb nr))
        (wr-trap 8)
        (progn
          (dotimes (i nr) (setf (aref s (+ sb i)) (aref s (+ (- sp nr) i))))
          (setf (wasm-sp cpu) (+ sb nr))
          (setq *wr-nc* (aref *wr-f-cbase* d) *wr-depth* (- d 1) *wr-nsaved* (aref *wr-f-lsave* d))
          (dotimes (i (if (= d 1) 0 (aref *wr-f-nlocals* (- d 1))))
            (setf (aref l i) (aref *wr-saved* (+ *wr-nsaved* i))))
          (if (= *wr-depth* 0)
              +wr-done+
              (progn (setf (wasm-pc cpu) (aref *wr-f-ret* d))
                     (wr-switch cpu (aref *wl-f-inst* (aref *wr-f-func* *wr-depth*)))))))))

(defun wr-call (cpu word tail)
  "the ISA's call exit of WORD: the store function it names, its type checked for call_indirect, then its frame,
   or, for the host's, WASI-CALL"
  (declare (type wasm cpu) (type u64 word) (type u32 tail))
  (let* ((op (logand word #xFF)) (inst *wr-inst*) (target (wasm-target cpu)) (f 0))
    (declare (type u32 op inst target f))
    (setf (wasm-exc cpu) 0)
    (if (or (= op #x10) (= op #x12))
        (when (< target (aref *wl-i-nf* inst)) (setq f (wasm-func-addr inst target)))
        ;; call_indirect and call_ref left the table index or the reference on the stack
        (progn (setf (wasm-sp cpu) (- (wasm-sp cpu) 1))
               (when (<= target *wl-nfunc*) (setq f target))))
    (cond ((= f 0) (wr-trap 1))
          ((and (or (= op #x11) (= op #x13))
                (= (wl-type= (aref *wl-i-mod* inst) (aref *wl-i-ix* inst) (wrap 32 (wasm-imm cpu))
                             (aref *wl-i-mod* (aref *wl-f-inst* f)) (aref *wl-i-ix* (aref *wl-f-inst* f))
                             (aref *wl-f-type* f))
                   0))
           (wr-trap +wr-type-mismatch+))
          ((and (/= *wr-host-inst* 0) (= (aref *wl-f-inst* f) *wr-host-inst*))
           (let ((r (wasi-call cpu (aref *wl-f-code* f))))
             (declare (type u32 r))
             (cond ((/= r +wr-more+) r) ((= tail 1) (wr-return cpu)) (t (wr-next cpu)))))
          (t (wr-frame cpu f (wasm-npc cpu) tail)))))

;;; ---- the store's growth, references -------------------------------------------------------------------------

(defun wr-memory-grow (cpu)
  "memory.grow through the store (WASM-MEM-GROW: within its room, the new pages zero)"
  (declare (type wasm cpu))
  (let ((sp (wasm-sp cpu)) (mm *wr-mem*))
    (declare (type u32 sp mm))
    (if (= sp 0)
        (wr-trap 8)
        (let ((old (if (= mm 0) #xFFFFFFFF (wasm-mem-grow mm (wrap 32 (aref (wasm-stack cpu) (- sp 1)))))))
          (declare (type u32 old))
          (unless (= mm 0) (setf (wasm-pages cpu) (aref *wl-m-pages* mm)))
          (setf (aref (wasm-stack cpu) (- sp 1)) old)
          (wr-next cpu)))))

(defun wr-table-grow (cpu)
  "table.grow within the table's room (and the ISA state's 1024)"
  (declare (type wasm cpu))
  (let ((sp (wasm-sp cpu)) (tt *wr-table*))
    (declare (type u32 sp tt))
    (if (< sp 2)
        (wr-trap 8)
        (let* ((n (wrap 32 (aref (wasm-stack cpu) (- sp 1)))) (v (wrap 32 (aref (wasm-stack cpu) (- sp 2))))
               (old (wasm-size cpu)) (room (if (= tt 0) 0 (min 1024 (aref *wl-t-room* tt)))) (r #xFFFFFFFF))
          (declare (type u32 n v old room r))
          (when (<= (+ old n) room)
            (dotimes (k n) (setf (aref (wasm-table cpu) (+ old k)) v))
            (setf (wasm-size cpu) (+ old n))
            (setq r old))
          (setf (aref (wasm-stack cpu) (- sp 2)) r (wasm-sp cpu) (- sp 1))
          (wr-next cpu)))))

(defun wr-ref-func (cpu)
  "ref.func: the store function tagged, as a table holds it"
  (declare (type wasm cpu))
  (let ((sp (wasm-sp cpu)) (i (wrap 32 (wasm-imm cpu))))
    (declare (type u32 sp i))
    (cond ((>= i (aref *wl-i-nf* *wr-inst*)) (wr-trap 1))
          ((>= sp 1024) (wr-trap 8))
          (t (setf (aref (wasm-stack cpu) sp) (logior #x40000000 (wasm-func-addr *wr-inst* i)) (wasm-sp cpu) (+ sp 1))
             (wr-next cpu)))))

;;; ---- the segments ------------------------------------------------------------------------------------------

(defun wr-segment (cpu word)
  "memory.init, data.drop, table.init or elem.drop ([WASM3] 4.4.7, 4.4.6) on the instance's segments, as link.lisp
   keeps them: a dropped one is empty"
  (declare (type wasm cpu) (type u64 word))
  (setf (wasm-exc cpu) 0)
  (let* ((inst *wr-inst*) (x (wrap 32 (wasm-imm cpu)))
         (datap (or (= word #x08FC) (= word #x09FC))) (initp (or (= word #x08FC) (= word #x0CFC)))
         (count (if datap (aref *wl-i-nd* inst) (aref *wl-i-ne* inst)))
         (s (+ (if datap (aref *wl-i-dx* inst) (aref *wl-i-ex* inst)) 1 x)))
    (declare (type u32 inst x count s))
    (cond ((>= x count) (wr-trap 1))
          ;; memory.init's memory, table.init's table: the ISA state holds memory 0 and table 0
          ((/= (wasm-index cpu) 0) (wr-trap 16))
          ((not initp)
           (if datap (setf (aref *wl-ds-len* s) 0) (setf (aref *wl-es-len* s) 0))
           (wr-next cpu))
          ((< (wasm-sp cpu) 3) (wr-trap 8))
          (t
           (let* ((sp (wasm-sp cpu)) (st (wasm-stack cpu))
                  (d (wrap 32 (aref st (- sp 3)))) (from (wrap 32 (aref st (- sp 2)))) (n (wrap 32 (aref st (- sp 1))))
                  (len (if datap (aref *wl-ds-len* s) (aref *wl-es-len* s)))
                  (room (if datap (* (wasm-pages cpu) +wl-page+) (wasm-size cpu))))
             (declare (type u32 sp d from n len) (type u64 room))
             (if (or (> (+ from n) len) (> (+ d n) room))
                 (wr-trap 6)
                 (progn
                   (if datap
                       (guest-move (+ (wasm-mem-base cpu) d) (+ (aref *wl-ds-addr* s) from) n)
                       (let ((type (if (= *wr-table* 0) #x70 (aref *wl-t-type* *wr-table*))))
                         (declare (type u32 type))
                         (dotimes (k n)
                           (setf (aref (wasm-table cpu) (+ d k))
                                 (wrap 32 (wr-ref-out type (aref *wl-es-refs* (+ (aref *wl-es-base* s) from k))))))))
                   (setf (wasm-sp cpu) (- sp 3))
                   (wr-next cpu))))))))

;;; ---- the loop ----------------------------------------------------------------------------------------------

(defun wr-exec (cpu word)
  "the ISA's instruction, then its exit: a call, a tail call, a return, or a trap"
  (declare (type wasm cpu) (type u64 word))
  (wasm-execute cpu (wrap 40 word))
  (case (wasm-exc cpu)
    (0 (wr-next cpu))
    (12 (wr-call cpu word 0))
    (13 (wr-call cpu word 1))
    (17 (setf (wasm-exc cpu) 0) (wr-return cpu))
    (t (wr-trap (wasm-exc cpu)))))

(defun wr-step (cpu)
  "one instruction -> +WR-MORE+, or the call's outcome"
  (declare (type wasm cpu))
  (if (= *wr-fuel-left* 0)
      +wr-fuel+
      (let ((pc (wasm-pc cpu)) (fend (aref *wr-f-end* *wr-depth*)))
        (declare (type u32 pc fend))
        (setq *wr-fuel-left* (- *wr-fuel-left* 1))
        (if (>= pc fend)
            (wr-trap 1)
            (let ((word (wasm-fetch cpu pc)))
              (declare (type u64 word))
              (setf (wasm-taken cpu) 0)
              (cond ((or (= *wasm-bad* 1) (> (wasm-npc cpu) fend)) (wr-trap 1))
                    ;; the segments' instructions: the fetch's instance exit for a segment other than 0 is the
                    ;; ISA state's (it holds one segment of each kind), not this runner's
                    ((or (= word #x08FC) (= word #x09FC) (= word #x0CFC) (= word #x0DFC)) (wr-segment cpu word))
                    ((/= (wasm-exc cpu) 0) (wr-trap (wasm-exc cpu)))
                    (t (case word
                         ((2 3 4) (wr-block cpu word pc fend))
                         ((5 #x0C #x0D #x0E) (wr-branch cpu word pc))
                         (#x0B (if (> *wr-nc* (aref *wr-f-cbase* *wr-depth*))
                                   (progn (setq *wr-nc* (- *wr-nc* 1)) (wr-next cpu))
                                   (wr-return cpu)))
                         (#x40 (wr-memory-grow cpu))
                         (#x0FFC (wr-table-grow cpu))
                         (#xD2 (wr-ref-func cpu))
                         ;; the GC's array forms over segments
                         ((#x09FB #x0AFB #x12FB #x13FB) (wr-trap 16))
                         (t (wr-exec cpu word))))))))))

(defun wr-finish (status)
  "the call ended with STATUS: its results kept when it returned, the ISA state's instance written back (what the
   call changed stays in the store, a trap's too) -> STATUS"
  (declare (type u32 status))
  (let ((cpu *wr-cpu*))
    (declare (type wasm cpu))
    (when (= status +wr-done+)
      (setq *wr-nresults* *wr-call-nres*)
      (dotimes (i *wr-call-nres*) (setf (aref *wr-results* i) (wrap 64 (aref (wasm-stack cpu) i)))))
    (wr-leave cpu)
    status))

(defun wasm-call-begin (f nargs)
  "store function F called with the NARGS values in *WR-ARGS*, none of its instructions run yet -> +WR-MORE+ (it
   goes on in WASM-CALL-RESUME), or its outcome when it cannot start: not a module's function, or not its
   parameters' count (*WR-ARG*), +WR-BAD-CALL+; a trap"
  (declare (type u32 f nargs))
  (setq *wr-nresults* 0 *wr-trap* 0 *wr-exit-code* 0 *wr-arg* 0)
  (if (or (= f 0) (> f *wl-nfunc*) (= (aref *wl-f-inst* f) *wr-host-inst*))
      +wr-bad-call+
      (let* ((cpu *wr-cpu*) (fi (aref *wl-f-inst* f)) (ix (aref *wl-i-ix* fi))
             (ty (+ (mem-read 32 (+ ix wmod-ix-types)) (* wmod-type-size (aref *wl-f-type* f))))
             (np (mem-read 32 ty)) (nr (mem-read 32 (+ ty 8))) (status +wr-more+))
        (declare (type wasm cpu) (type u32 fi ix ty np nr status))
        (if (or (/= nargs np) (> np +wr-values+) (> nr +wr-values+))
            (progn (setq *wr-arg* np) +wr-bad-call+)
            (progn
              (setf (wasm-sp cpu) 0 (wasm-exc cpu) 0)
              (setq *wr-depth* 0 *wr-nc* 0 *wr-nsaved* 0 *wr-call-nres* nr)
              (dotimes (i np) (setf (aref (wasm-stack cpu) i) (aref *wr-args* i)))
              (setf (wasm-sp cpu) np)
              (setq status (wr-frame cpu f 0 0))
              (if (= status +wr-more+) status (wr-finish status)))))))

(defun wasm-call-resume (n)
  "at most N more instructions of the call WASM-CALL-BEGIN began -> +WR-MORE+ when it goes on, else its outcome
   (*WR-RAN* counts the instructions)"
  (declare (type u64 n))
  (let ((cpu *wr-cpu*) (status +wr-more+))
    (declare (type wasm cpu) (type u32 status))
    (setq *wr-fuel-left* n)
    (loop while (= status +wr-more+) do (setq status (wr-step cpu)))
    (setq *wr-ran* (+ *wr-ran* (- n *wr-fuel-left*)))
    (if (= status +wr-fuel+) +wr-more+ (wr-finish status))))

(defun wasm-call (f nargs)
  "store function F called with the NARGS values in *WR-ARGS*, run to its end or *WR-FUEL* instructions -> its
   outcome (+WR-DONE+: *WR-NRESULTS* results in *WR-RESULTS*)"
  (declare (type u32 f nargs))
  (let ((s (wasm-call-begin f nargs)))
    (declare (type u32 s))
    (if (/= s +wr-more+)
        s
        (let ((r (wasm-call-resume *wr-fuel*)))
          (declare (type u32 r))
          (if (= r +wr-more+) (wr-finish +wr-fuel+) r)))))

(defun wasm-func-type-entry (f)
  "store function F's type entry in its module's index (src/lib/wasmmod.lisp's: the parameters' count and the
   offset of their value types, the results' count and theirs)"
  (declare (type u32 f))
  (let ((ix (aref *wl-i-ix* (aref *wl-f-inst* f))))
    (declare (type u32 ix))
    (+ (mem-read 32 (+ ix wmod-ix-types)) (* wmod-type-size (aref *wl-f-type* f)))))

(defun wasm-func-value-type (f result k)
  "store function F's parameter K's value type (RESULT 0) or result K's (RESULT 1): its byte ([WASM3] 5.3.4)"
  (declare (type u32 f result k))
  (let ((e (wasm-func-type-entry f)) (m (aref *wl-i-mod* (aref *wl-f-inst* f))))
    (declare (type u32 e m))
    (mem-read 8 (+ m (mem-read 32 (+ e (if (= result 1) 12 4))) k))))

(defun wasm-func-arity (f result)
  "store function F's parameters' count (RESULT 0) or results' (RESULT 1)"
  (declare (type u32 f result))
  (mem-read 32 (+ (wasm-func-type-entry f) (if (= result 1) 8 0))))

(defun wasm-call-export (inst addr len nargs)
  "instance INST's function exported under the LEN bytes at guest ADDR, called as WASM-CALL"
  (declare (type u32 inst addr len nargs))
  (let ((i (wasm-export-index inst addr len 0)))
    (declare (type u32 i))
    (if (= i #xFFFFFFFF)
        (progn (setq *wr-arg* i) +wr-bad-call+)
        (wasm-call (wasm-func-addr inst i) nargs))))

(defun wasm-run-start (inst)
  "instance INST's start function run ([WASM3] 4.5.4), when its module has one -> its outcome"
  (declare (type u32 inst))
  (let ((s (mem-read 32 (+ (aref *wl-i-ix* inst) wmod-ix-start))))
    (declare (type u32 s))
    (if (= s 0) +wr-done+ (wasm-call (wasm-func-addr inst (- s 1)) 0))))
