;;;; ppc.lisp - the PowerPC's blocks on every host of the x86 family: what the GameCube's loop needs of them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded before the host's glue (ppcx86.lisp, ppci386.lisp: files.cmake); in a build without the GameCube's
;;;; machine (src/sys/gc) every macro here expands to what the PS3's blocks had, so they keep it.
;;;;
;;;; The GameCube's Gekko (the ppc-bus switch: every access the machine's, behind the BATs) runs its blocks
;;;; through CPU-BLOCK (below): src/sys/gc's loop (loop.lisp, GC-STEPS) asks it to run the block at the pc,
;;;; where the machine says a block may hold the code (CODE-BLOCK-P, bus.lisp), the code read through its bus
;;;; (CODE-READ). It runs when no event comes due before its last instruction (CPU-BLOCK-FITS); the cycles of
;;;; its instructions are passed before each interpreted one (REC-GC-BEFORE) and after it; an interpreted load
;;;; lets the block go on only while the loop would not act (REC-GC-AFTER), and any other interpreted
;;;; instruction leaves it (GC-STEP-LEAVE-P). Its blocks do not link: the loop looks at its events and
;;;; interrupts between them. Before a block is looked up, the blocks that may hold a line of MEM1 a store
;;;; reached since are dropped, at both its effective addresses (REC-CODE-DROPS).

(in-package :rec)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (use-package :isa.ppc :rec))

;; (rec-gc name): the symbol NAME of the GameCube's machine (src/sys/gc) in a build of it, else nil: what this
;; glue does differently there is chosen when it is translated
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rec-gc (name) (and (find-package :sys.gc) (find-symbol name :sys.gc)))

  (defun ppu-pure-load-p (insn)
    "does INSN only load: every call with an effect in its body a read of the bus (PPC-BUS-READn, one at least) or
     an exception's raise, every place it writes a register (a GPR, an FPR and its paired single)?"
    (let ((reads 0) (ok t) (isel::*pure-fns* (isel::ppu-readers)))
      (labels ((place-ok-p (p)
                 (and (consp p)
                      (or (eq (car p) :reg)
                          (and (eq (car p) :rf) (string= (symbol-name (second p)) "FPR"))
                          (and (eq (car p) 'aref) (consp (second p)) (symbolp (car (second p)))
                               (string= (symbol-name (car (second p))) "PPU-PS1")))))
               (walk (x)
                 (cond ((atom x))
                       ((eq (car x) 'quote))
                       ((member (car x) '(let let*))
                        (dolist (b (second x)) (when (consp b) (walk (second b))))
                        (mapc #'walk (cddr x)))
                       ((eq (car x) 'setf)
                        (loop for (p v) on (cdr x) by #'cddr
                              do (unless (place-ok-p p) (setq ok nil)) (walk v)))
                       ((eq (car x) 'setq) (loop for (nil v) on (cdr x) by #'cddr do (walk v)))
                       ((eq (car x) 'case) (walk (second x)) (dolist (c (cddr x)) (mapc #'walk (cdr c))))
                       ((eq (car x) 'cond) (dolist (c (cdr x)) (mapc #'walk c)))
                       ((symbolp (car x))
                        (let ((n (symbol-name (car x))))
                          (cond ((and (> (length n) 12) (string= (subseq n 0 12) "PPC-BUS-READ")) (incf reads))
                                ((string= n "RAISE"))
                                ((isel::effectful-p (car x)) (setq ok nil))))
                        (mapc #'walk (cdr x)))
                       (t (mapc #'walk x)))))
        (walk (isel::insn-canon insn))
        (and ok (> reads 0))))))

;; the GameCube's hooks in an interpreted instruction of a block: its block's instructions before it passed, and
;; after it whether the block must be left; elsewhere nothing
(defmacro gc-step-before (cpu)
  (if (rec-gc "CPU-BLOCK") `(rec-gc-before ,cpu) nil))
(defmacro gc-step-leave-p (cpu fn)
  (if (rec-gc "CPU-BLOCK")
      (if (ppu-pure-load-p (find fn (isa-insn-list 'ppu) :key #'insn-fn))
          `(rec-gc-after ,cpu)
          t)
      nil))

(defmacro rec-code-read (addr)
  "the instruction word at guest address ADDR: guest memory's, or the GameCube's bus's (CODE-READ)"
  (if (rec-gc "CODE-READ") `(,(rec-gc "CODE-READ") (wrap 32 ,addr)) `(mem-read 32 ,addr)))

;; on the GameCube a block ends at a 128 KiB boundary (a BAT's smallest block) or where CODE-BLOCK-P says
;; no block may hold the code (guest.lisp, :stop-p)
(defmacro rec-gc-stop-p (a)
  (if (rec-gc "CODE-BLOCK-P")
      `(let ((e (wrap 32 ,a))) (or (= (logand e #x1FFFF) 0) (not (,(rec-gc "CODE-BLOCK-P") e))))
      nil))
(defun rec-stop-p (a) (declare (type u64 a) (ignorable a)) (rec-gc-stop-p a))

(defmacro rec-ppu-guest (plans)
  "the PPU as a guest of the recompiler (guest.lisp), its plans PLANS: the PS3's blocks linked, the GameCube's
   not, ending at REC-GC-STOP-P"
  `(define-rec-guest :ppu :isa ppu :prefix rec :decode ppu-decode :fetch rec-fetch
     :plans ,plans :ends-block-p ppu-ends-block-p :hook-p ppu-hook-p
     :step ppu-step-body :step-default rec-step :chain ,(not (rec-gc "CPU-BLOCK"))
     :stop-p ,(and (rec-gc "CPU-BLOCK") 'rec-stop-p)
     ;; --explore's assembler (src/rec/explore.lisp): the PPU's own (src/isa/ppc/asm.lisp)
     :asm (isa.ppc::ppu-explore-asm-entries)))

;; the GameCube's runner (above), expanded at the end of the host's glue, where its blocks' table and run are
(defmacro define-gc-block ()
  (when (rec-gc "CPU-BLOCK")
    (flet ((g (n) (rec-gc n)))
      `(progn
         (declaim (type u64 *rec-gc-pc* *rec-lines-dropped* *rec-code-resets*) (type u32 *rec-gc-n* *rec-gc-charged*))
         (defparameter *rec-gc-pc* 0 "the address of the block the loop runs")
         (defparameter *rec-gc-n* 0 "its instructions")
         (defparameter *rec-gc-charged* 0 "how many of its first instructions have their cycles passed")
         (defparameter *rec-lines-dropped* 0 "lines of code a store reached, their blocks dropped")
         (defparameter *rec-code-resets* 0 "times a store to code dropped every block")

         (defun rec-gc-before (cpu)
           "the block's interpreted instruction at CPU's pc about to run: the instructions before it passed"
           (declare (type ppu cpu))
           (let ((i (wrap 32 (ash (wrap 64 (- (ppu-pc cpu) *rec-gc-pc*)) -2))))
             (declare (type u32 i))
             (,(g "CPU-BLOCK-CLOCK") (- i *rec-gc-charged*))
             (setq *rec-gc-charged* i))
           nil)

         (defun rec-gc-after (cpu)
           "after the block's interpreted load (REC-GC-BEFORE's), which went on to the next: true when the block
            must be left there, the loop to act before one of the instructions after it (CPU-LOOP-ACTS-P), or a
            store the read made (a device's DMA) reached code a block holds, this one's maybe"
           (declare (type ppu cpu))
           (let ((left (- *rec-gc-n* *rec-gc-charged* 1)))
             (declare (type u32 left))
             (cond ((= left 0) nil)
                   ((/= ,(g "*CODE-STORED*") 0) t)
                   (t (,(g "CPU-LOOP-ACTS-P") cpu left)))))

         (defun rec-code-drops ()
           "the blocks that may hold a line of MEM1 a store reached since the last block: those that start up to
            a block's length before it, through its end, at 80000000h and C0000000h above it; every block when
            more lines were reached than the machine kept"
           (setq ,(g "*CODE-STORED*") 0)
           (loop
             (let ((pa (,(g "CODE-DIRTY-NEXT"))))
               (declare (type u32 pa))
               (cond ((= pa ,(g "+CODE-NONE+")) (return))
                     ((= pa ,(g "+CODE-ALL+"))
                      (rec-reset)
                      (setq *rec-code-resets* (+ *rec-code-resets* 1)))
                     (t
                      (setq *rec-lines-dropped* (+ *rec-lines-dropped* 1))
                      (loop for a of-type u32 from (if (< pa (* 4 +rec-max-insns+)) 0 (- pa (* 4 +rec-max-insns+)))
                              below (+ pa 256) by 4
                            do (rec-drop (logior a #x80000000))
                               (rec-drop (logior a #xC0000000)))))))
           nil)

         (defun ,(g "CPU-BLOCK") (cpu)
           (declare (type ppu cpu))
           (let ((pc (wrap 32 (ppu-pc cpu))))
             (declare (type u32 pc))
             (if (or (= *rec-enabled* 0) (/= (logand pc 3) 0) (not (,(g "CODE-BLOCK-P") pc)))
                 0
                 (progn
                   (unless (= ,(g "*CODE-STORED*") 0) (rec-code-drops))
                   (let* ((slot (rec-lookup pc)) (n (aref *rec-len* slot)))
                     (declare (type u32 slot n))
                     (if (and (> n 0) (,(g "CPU-BLOCK-FITS") n))
                         (progn
                           (setq *rec-gc-pc* pc *rec-gc-n* n *rec-gc-charged* 0 *rec-entered* (+ *rec-entered* 1))
                           (let ((ran (host-code-run (aref *rec-entry* slot) cpu)))
                             (declare (type u32 ran))
                             (,(g "CPU-BLOCK-CLOCK") (- ran *rec-gc-charged*))
                             (rec-count-run slot ran)
                             (,(g "CPU-EXCEPTION") cpu)
                             ran))
                         0))))))

         (defun ,(g "CPU-BLOCK-SAY") ()
           (when (>= ,(find-symbol "*FMT-VERBOSE*" :lib) 1)
             (host-write-string "run: code lines stored to with blocks ") (host-write-udec *rec-lines-dropped*)
             (host-write-string ", every block dropped for a store ") (host-write-udec *rec-code-resets*)
             (host-write-string " times") (host-newline))
           nil)))))
