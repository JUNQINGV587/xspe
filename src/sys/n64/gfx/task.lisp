;;;; task.lisp - a graphics task in HLE: the microcode identified, rspboot, the display list loop, the task's end.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; When the CPU starts the RSP (sp.lisp RSP-HLE-START) on a task of type
;;;; M_GFXTASK at IMEM 0, rspboot runs on the RSP as on the hardware, and
;;;; the HLE watches its steps (RSP-HLE-BOOTED). At rspboot's jump to the
;;;; microcode's start (IMEM 0x1080) the text in IMEM is known or not. A
;;;; known one: the HLE takes the task, the RSP's instructions wait, and at
;;;; the event EV-SP-TASK RSP-HLE-FINISH does the task: the microcode's
;;;; start, its display list loop and its end (f3dex2.lisp), its DMAs and
;;;; RDP lists all at that time. The task's end as the CPU sees it (SIG2,
;;;; the RSP halted as on the microcode's BREAK, the SP and DP interrupts)
;;;; comes later by the task's modelled time on the RSP (GFX-TASK-TIME). Another task (audio, JPEG, an unknown microcode)
;;;; goes on on the RSP; each unknown text is named once.
;;;;
;;;; The microcode is known by the FNV-1a hash of the 0xF48 bytes of its
;;;; text at IMEM 0x1080 to 0x1FC8 (what rspboot and G_LOAD_UCODE load), as
;;;; 32-bit big-endian words, before an overlay writes there. A G_LOAD_UCODE
;;;; of an unknown microcode gives the rest of the task to the RSP at the
;;;; new microcode's start, as the microcode itself would go on
;;;; (GFX-HANDOFF); so does a command byte that is not one of the
;;;; microcode's commands (at the address its jump table has), named once.
;;;;
;;;; Named differences from the RSP (README.md "Exactness"): the time (the
;;;; task's DMAs and RDP lists all at its start, its end by a model of its
;;;; time; a yield the CPU asks for after the start is not seen); the RSP's
;;;; PC after the task (where the CPU leaves it: the OS writes SP_PC before
;;;; each task).
;;;;
;;;; LLE only: nothing (an HLE area).

(in-package :sys.n64.gfx)


;;; ---- the microcodes known ------------------------------------------------------------------

;; the texts measured in the games (README.md "Microcodes"); the options
;; of each are [F3DEX2] ucodes_database.mk's
(defun gfx-ucode-options (h)
  "the options (+UC-...+) of the microcode of text hash H, or -1"
  (declare (type u32 h))
  (case h
    ;; F3DEX2_2.08PL (Paper Mario)
    (#x79DCFC6B +uc-point-lighting+)
    ;; F3DEX2_2.04H (Smash, Kirby 64)
    (#x308ADECF (logior +uc-old-tri-write+ +uc-special-1-mvp+ +uc-clip-descending+ +uc-dont-skip-first+
                        +uc-bug-clip-sum-zero+ +uc-bug-no-clamp-z+ +uc-bug-texgen-st+ +uc-bug-carry-init+))
    ;; F3DZEX_NoN_2.06H (Ocarina of Time)
    (#x8E5F6840 (logior +uc-branch-w+ +uc-non+ +uc-old-tri-write+ +uc-bug-vzero-init+ +uc-bug-carry-init+))
    (t -1)))

(defun gfx-text-hash-imem ()
  "the FNV-1a hash of IMEM 0x1080 to 0x1FC8"
  (let ((h #x811C9DC5))
    (declare (type u32 h))
    (dotimes (i (ash #xF48 -2))
      (setq h (wrap 32 (* (logxor h (mem-read 32 (+ +imem+ #x80 (* 4 i)))) 16777619))))
    h))

;; the unknown texts named, once each
(declaim (type (simple-array (unsigned-byte 32) (16)) *gfx-unknown*) (type u32 *gfx-unknown-n*))
(defvar *gfx-unknown* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gfx-unknown-n* 0)

(defun gfx-name-unknown (h a)
  "say once that the microcode of text hash H (text at RDRAM A) runs on the RSP"
  (declare (type u32 h a))
  (dotimes (i *gfx-unknown-n*)
    (when (= (aref *gfx-unknown* i) h) (return-from gfx-name-unknown nil)))
  (when (< *gfx-unknown-n* 16)
    (setf (aref *gfx-unknown* *gfx-unknown-n*) h)
    (setq *gfx-unknown-n* (+ *gfx-unknown-n* 1)))
  (say 0 "n64 gfx: microcode text " (hex h 8) " at " (hex a 8) " not known: on the RSP")
  nil)

;; the text hash of the microcode the task runs (the overlays write IMEM later)
(declaim (type u32 *gfx-hash*))
(defparameter *gfx-hash* 0)

;; the command bytes given to the RSP, named once each
(declaim (type (simple-array (unsigned-byte 8) (256)) *gfx-cmd-named*))
(defvar *gfx-cmd-named* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))

(defun gfx-name-command (c)
  "say once that command byte C is not one the HLE describes: the rest of the task on the RSP"
  (declare (type u32 c))
  (when (= (aref *gfx-cmd-named* c) 0)
    (setf (aref *gfx-cmd-named* c) 1)
    (say 0 "n64 gfx: command " (hex c 2) " not described (microcode " (hex *gfx-hash* 8)
         "): the task's rest on the RSP at " (hex *handoff-pc* 4) ", field " (udec *frames*)))
  nil)

;;; ---- the RSP's state in and out -------------------------------------------------------------

(defun gfx-regs-from-rsp ()
  (dotimes (n 32) (setf (aref *r* n) (wrap 32 (aref (mips-gpr *rsp*) n))))
  (vu-from-rsp *rsp*)
  nil)

(defun gfx-regs-to-rsp ()
  (setf (aref *r* 0) 0)
  (dotimes (n 32) (setf (aref (mips-gpr *rsp*) n) (wrap 64 (sext 32 (aref *r* n)))))
  (vu-to-rsp *rsp*)
  nil)

;; the rest of the task to the RSP at IMEM PC, the HLE's registers its own
(defun gfx-handoff (pc)
  (declare (type u32 pc))
  (setq *gfx-handoffs* (+ *gfx-handoffs* 1))
  (rsp-set-pc *rsp* pc)
  (gfx-regs-to-rsp)
  nil)

;;; ---- the display list loop --------------------------------------------------------------------

(defun gfx-command ()
  "the command in w0 w1, its routine by command byte; the label next"
  (let ((c (ash (r cmdw0) -24)))
    (case c
      (#x00 (rdp-cmd 0))
      (#x01 (g-vtx))
      (#x02 (g-modifyvtx))
      (#x03 (g-culldl))
      (#x04 (g-branch-wz))
      (#x05 (g-tri1))
      ((#x06 #x07) (g-tri2))
      ((#x08 #xD3 #xD4 #xE0) go-next)
      (#xD5 (if (uc +uc-special-1-mvp+) (g-special-1) go-next))
      (#xD6 (g-dma-io))
      (#xD7 (save-words dm-texsettings1 dm-texsettings2))
      (#xD8 (g-popmtx))
      (#xD9 (g-geometrymode))
      (#xDA (g-mtx))
      (#xDB (g-moveword))
      (#xDC (g-movemem))
      (#xDD go-ovl0)                                ; G_LOAD_UCODE: $1 is 0
      (#xDE (g-dl))
      (#xDF (g-enddl))
      (#xE1 (save-words 0 dm-rdphalf1val))
      (#xE2 (g-setothermode 0))
      (#xE3 (g-setothermode 1))
      ((#xE4 #xE5) (save-words dm-texrectword1 (+ dm-texrectword1 4)))
      ((#xE6 #xE7 #xE8 #xE9) (rdp-cmd 0))
      (#xED (set-dmem32 dm-scissor (r cmdw0)) (set-dmem32 (+ dm-scissor 4) (r cmdw1)) (rdp-cmd 1))
      (#xEF (set-dmem32 dm-othermode0 (r cmdw0)) (set-dmem32 dm-othermode1 (r cmdw1)) (rdp-cmd 1))
      (#xF1 (g-rdphalf-2))
      ((#xFD #xFE #xFF) (segmented-to-physical) (rdp-cmd 1))
      ((#xEA #xEB #xEC #xEE #xF0 #xF2 #xF3 #xF4 #xF5 #xF6 #xF7 #xF8 #xF9 #xFA #xFB #xFC) (rdp-cmd 1))
      (t
       ;; the jump table's halfword for this byte: not one of the microcode's commands
       (setq *handoff-pc* (logand (dmem16 (+ dm-cmdjumptable (* 2 (sext 8 c)))) #xFFC))
       (gfx-name-command c)
       go-rsp))))

;; run_next_DL_command and what follows, to the end of the task; the
;; address the RSP goes on at, or 0 (the RSP halts)
(defun gfx-dl (next)
  (declare (type u8 next))
  (let ((go next))
    (declare (type u8 go))
    (loop
      (case go
        (1 (displaylist-dma) (setq go go-next))
        (2
         (let ((pc (gfx-ovl0)))
           (when (= pc 0) (return 0))
           ;; G_LOAD_UCODE: the new microcode is in IMEM, its data in DMEM
           (setq *gfx-hash* (gfx-text-hash-imem))
           (let ((uc (gfx-ucode-options *gfx-hash*)))
             (when (< uc 0)
               (gfx-name-unknown *gfx-hash* (dmem32 (+ dm-ostask #x10)))
               (setr 11 0)
               (return pc))
             (setq *uc* (wrap 32 uc))
             (gfx-start (if (= pc #x1080) 1 0))
             (setq go go-dma))))
        (3 (return *handoff-pc*))
        (t
         ;; run_next_DL_command
         (setr 1 (c0r c0-sp-status))
         (setr cmdw0 (dmem32 (+ dm-inputbufferend (r inputbufferpos))))
         (let ((empty (= (r inputbufferpos) 0)))
           (setr 1 (logand (r 1) #x80))             ; SP_STATUS_SIG0: the CPU asks for a yield
           (if empty
               (setq go go-dma)
               (progn
                 (setr 12 (ash (rs cmdw0) -24))
                 (setr cmdw1 (dmem32 (+ dm-inputbufferend 4 (r inputbufferpos))))
                 (if (/= (r 1) 0)
                     (setq go go-ovl0)
                     (progn
                       (setr inputbufferpos (+ (r inputbufferpos) 8))
                       (setq *gfx-cmds* (+ *gfx-cmds* 1))
                       (setq go (gfx-command)))))))))))
  )

;; the task from the microcode's start to BREAK (or to the RSP)
(defun gfx-task (uc)
  (declare (type u32 uc))
  (setq *gfx-tasks* (+ *gfx-tasks* 1) *uc* uc *ovl23* 3)
  (gfx-regs-from-rsp)
  (gfx-start 1)
  (let ((pc (gfx-dl go-dma)))
    (if (= pc 0)
        (progn
          (gfx-regs-to-rsp)
          (rsp-break))
        (gfx-handoff pc)))
  nil)

;;; ---- the hooks (sp.lisp) -----------------------------------------------------------------------

(declaim (type u32 *gfx-pending*))
(defparameter *gfx-pending* 0)             ; the options of the task taken

;; rspboot runs on the RSP, in its own time; the HLE watches its steps
;; (RSP-RUN-CYCLES calls RSP-HLE-BOOTED while *RSP-HLE* is 2) to its jump
;; to the microcode's start, IMEM 0x1080 (the RSP's PC 0x080: rspboot's
;; own code reaches 0x080 too, but from 0x07C). There the text in IMEM is
;; known, or not: then the RSP goes on.
(defconstant +rspboot-steps+ 4096)        ; rspboot's instructions at most, then the RSP goes on
(declaim (type u32 *gfx-boot-steps*))
(defparameter *gfx-boot-steps* 0)

(defun rsp-hle-start ()
  (if (and (= (dmem32 dm-ostask) 1)                 ; M_GFXTASK
           (= (mips-pc *rsp*) 0))                   ; rspboot at IMEM 0
      (progn (setq *rsp-hle* 2 *gfx-boot-steps* 0) 2)
      0))

(defun rsp-hle-booted (pc)
  "the RSP stepped from PC in rspboot: 1 when the HLE takes the task"
  (declare (type u32 pc))
  (setq *gfx-boot-steps* (+ *gfx-boot-steps* 1))
  (cond ((or (/= (logand *sp-status* 1) 0)        ; halted (a yield at the boot)
             (>= *gfx-boot-steps* +rspboot-steps+))
         (setq *rsp-hle* 0 *gfx-lle-tasks* (+ *gfx-lle-tasks* 1))
         0)
        ((or (/= (mips-pc *rsp*) #x080) (= pc #x07C)) 0)
        (t
         (let* ((h (gfx-text-hash-imem)) (uc (gfx-ucode-options h)))
           (setq *gfx-hash* h)
           (if (< uc 0)
               (progn
                 (setq *rsp-hle* 0 *gfx-lle-tasks* (+ *gfx-lle-tasks* 1))
                 (gfx-name-unknown h (dmem32 (+ dm-ostask #x10)))
                 0)
               (progn
                 (setq *gfx-pending* (wrap 32 uc) *rsp-hle* 1 *gfx-phase* 0)
                 ;; on the RSP's own thread, the event waits for the CPU at the edge (rspthr.lisp)
                 (rsp-hle-event)
                 1))))))

;; the task's time on the RSP, in PClocks (the RSP does two instructions
;; in three PClocks, sp.lisp RSP-RUN-CYCLES): a linear model of the RSP's
;; instructions from the task's work, fitted (non-negative least squares,
;; each task's error relative) to the instructions the RSP ran for the same
;; tasks in the check build (1537 tasks of 600 fields each of Paper Mario,
;; Smash Bros. and Ocarina of Time; README.md "Time")
(defconstant +t-task+ 158)
(defconstant +t-cmd+ 25)
(defconstant +t-vtx+ 142)
(defconstant +t-tri+ 4)
(defconstant +t-clip+ 755)

(defun gfx-task-time (cmds)
  (declare (type u32 cmds))
  (let ((steps (+ +t-task+ (* +t-cmd+ cmds) (* +t-vtx+ *t-vtx*) (* +t-tri+ *t-tri*) (* +t-clip+ *t-clip*))))
    (declare (type u64 steps))
    (wrap 32 (min #x7FFFFFFF (ash (* steps 3) -1)))))

;; what the task did to SP_STATUS and MI's interrupts at its end, applied
;; at the end of its time (EV-SP-TASK, phase 2)
(declaim (type u32 *gfx-set-status* *gfx-set-mi*) (type u8 *gfx-phase*))
(defparameter *gfx-set-status* 0)
(defparameter *gfx-set-mi* 0)
(defparameter *gfx-phase* 0)

;; EV-SP-TASK. Phase 1 (just after rspboot): the task runs, its DMAs and
;; RDP lists now; the bits it sets in SP_STATUS (SIG1, SIG2, HALT, BROKE)
;; and the interrupts it raises (SP, DP) wait for phase 2, its time on the
;; RSP later. Phase 2: they are set; the RSP halted, or (a task given to
;; the RSP part way) running again.
(defun rsp-hle-finish ()
  (if (= *gfx-phase* 0)
      (let ((s0 *sp-status*) (m0 *mi-intr*) (c0 *gfx-cmds*))
        (declare (type u32 s0 m0 c0))
        (setq *t-vtx* 0 *t-vtxl* 0 *t-tri* 0 *t-clip* 0 *t-mtx* 0)
        (build-case (:n64-gfx-check (gfx-check-task *gfx-pending*))
                    (t (gfx-task *gfx-pending*)))
        (setq *gfx-set-status* (logand *sp-status* (lognot s0))
              *gfx-set-mi* (logand *mi-intr* (lognot m0))
              *sp-status* (logand *sp-status* (lognot *gfx-set-status*))
              *mi-intr* (logand *mi-intr* (lognot *gfx-set-mi*))
              *gfx-phase* 1)
        (mi-update)
        (sched-in ev-sp-task (gfx-task-time (wrap 32 (- *gfx-cmds* c0)))))
      (progn
        (setq *sp-status* (logior *sp-status* *gfx-set-status*)
              *mi-intr* (logior *mi-intr* *gfx-set-mi*)
              *gfx-phase* 0 *rsp-hle* 0)
        (mi-update)))
  nil)

;; the counts at the end of a run (main.lisp MACHINE-SUMMARY); check.lisp's
;; comparisons after them, in a build with it
(declaim (notinline gfx-check-summary))
(defun gfx-check-summary () nil)

(defun gfx-summary ()
  (say 0 "gfx: tasks in HLE " (udec *gfx-tasks*) ", on the RSP " (udec *gfx-lle-tasks*)
       ", commands " (udec *gfx-cmds*) ", given to the RSP part way " (udec *gfx-handoffs*)
       ", RDP waits passed " (udec *gfx-waits*))
  (gfx-check-summary)
  nil)
