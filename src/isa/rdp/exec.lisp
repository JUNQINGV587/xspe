;;;; exec.lisp - the command list: RDP-PROCESS, the executor, the syncs, the tail of a fill rectangle.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/rdp/rdp.c (process_list, fetch_word, execute) and
;;;; src/rdp/rdp_render.c ("Colours set behind a rectangle"), translated.
;;;;
;;;; (rdp-process rdp start end xbus): the machine's DP command registers
;;;; (DPC_START/END/CURRENT/STATUS) are its own; when END is written (or
;;;; FREEZE cleared) it calls this with CURRENT as START. Words are read
;;;; from guest memory: RDRAM at physical (address & FFFFF8h), 0 past
;;;; RDRAM, or with XBUS 1 (DPC_STATUS.XBUS_DMEM_DMA) SP DMEM at 0400_0000h
;;;; + (address & FF8h). Every complete command runs; a partial one stays
;;;; in the buffer for the next call (lists may be split). The result is
;;;; the new CURRENT; it never goes back (an END below START reads
;;;; nothing).
;;;;
;;;; (rdp-sync-full): Sync Full, notinline with an empty body (the
;;;; contract of src/sys/n64/README.md); the machine, which holds its RDP,
;;;; defines it again to lower DPC_STATUS's PIPE_BUSY and
;;;; START_GCLK and raise the DP interrupt (MI_INTR_DP), as [AETHER64] does.
;;;;
;;;; (rdp-flush rdp): draws what the RDP still holds (only the LLE tail
;;;; below; HLE holds nothing). The machine calls it at each vertical blank
;;;; and before it reads RDRAM the RDP draws to otherwise, as [AETHER64]
;;;; calls rdp_flush.
;;;;
;;;; LLE (grep ';; LLE:'):
;;;;   - the tail. The pixel pipeline runs behind the command decoder: a
;;;;     rectangle's command is done with while its last pixels have yet
;;;;     to read their colours, so a Set Env Color that follows it without
;;;;     a Sync Pipe colours those pixels too. Measured on a console with
;;;;     snapper64's "RDP Rect No-Sync-Env" tests ([AETHER64]), in the RDP's
;;;;     cycles: a pixel takes one cycle in 1-cycle mode and two in 2-cycle
;;;;     mode; a row at least 8 (1-cycle) or 6 (2-cycle), and 1 or 3 more go
;;;;     by before the next row; each command after the rectangle takes one
;;;;     cycle; the first Set Env Color is seen by the pixels that read the
;;;;     colour in the rectangle's last 24 cycles (1-cycle) or 22 (2-cycle),
;;;;     the second by one fewer, and so on; in 2-cycle mode the
;;;;     combiner's second cycle reads it a cycle later. Only fill
;;;;     rectangles, Set Env Color, 1- and 2-cycle mode are known; any other
;;;;     command ends it. Here the rectangle waits (RDP-TAIL-BEGIN), each Set
;;;;     Env Color cuts a piece off its end (RDP-TAIL-TAKE), and the next
;;;;     other command draws the pieces, each with its colour
;;;;     (RDP-TAIL-END). No game is known to depend on it.

(in-package :isa.rdp)

;;; ---- the executor -----------------------------------------------------------------------------

(defun rdp-unknown (cpu insn)
  "an opcode no command has: refused (no source describes it), counted, said one time"
  (declare (type rdp cpu) (type u64 insn) (ignore insn))
  (rdp-gap cpu +gap-opcode+))

(define-executor rdp-execute rdp :illegal rdp-unknown)

(defmacro define-rdp-words ()
  `(defun rdp-words (insn)
     "the number of 64-bit words of the command whose first word is INSN"
     (declare (type u64 insn))
     ,(decode-tree (isa-insn-list 'rdp) 0
                   (lambda (i)
                     (let ((form (cdr (assoc (insn-name i) *rdp-words*))))
                       `(let ,(mapcar (lambda (f) `(,(first f) (ldb (byte ,(third f) ,(second f)) insn)))
                                      (insn-fields i))
                          (declare (ignorable ,@(mapcar #'first (insn-fields i))))
                          ,form)))
                   1)))

(defmacro define-rdp-names ()
  `(defun rdp-command-name (insn)
     "the index of INSN's command in definition order, or -1 (an unknown opcode)"
     (declare (type u64 insn))
     ,(decode-tree (isa-insn-list 'rdp) 0 (lambda (i) (insn-index i)) -1)))

(define-rdp-words)
(define-rdp-names)

;;; ---- the syncs ----------------------------------------------------------------------------------

(declaim (notinline rdp-sync-full))

(defun rdp-sync-full ()
  "Sync Full: all drawn; the machine defines this again (the DP interrupt)"
  nil)

;;; ---- fill rectangles and the tail ---------------------------------------------------------------

(defun rdp-fill-now (rdp w)
  "Fill Rectangle W drawn whole"
  (declare (type rdp rdp) (type u64 w))
  (px-init rdp 0 (rdp-seq rdp))
  (with-pair rdp (pair-fill-rect rdp w) (draw-fill-rect rdp w -1 0)))

(defun reads-env (mux cycle)
  "whether combiner cycle CYCLE of combine word MUX reads the environment colour"
  (declare (type u64 mux) (type u8 cycle))
  (let* ((one (= cycle 1))
         (sub-a (ldb (byte 4 (if one 37 52)) mux)) (sub-b (ldb (byte 4 (if one 24 28)) mux))
         (mul (ldb (byte 5 (if one 32 47)) mux)) (add (ldb (byte 3 (if one 6 15)) mux)))
    (or (= sub-a 5) (= sub-b 5) (= mul 5) (= mul 12) (= add 5)
        (= (ldb (byte 3 (if one 21 44)) mux) 5) (= (ldb (byte 3 (if one 3 12)) mux) 5)
        (= (ldb (byte 3 (if one 18 41)) mux) 5) (= (ldb (byte 3 (if one 0 9)) mux) 5))))

(defun rdp-tail-begin (rdp w)
  "LLE: Fill Rectangle W in 1- or 2-cycle mode waits: the Set Env Colors right after it may
   still reach its last pixels"
  (declare (type rdp rdp) (type u64 w))
  (let ((two (= (other-bits rdp 53 52) +cycle-2+)))
    (setf (rdp-tail-live rdp) 1 (rdp-tail-rect rdp) w (rdp-tail-sets rdp) 0 (rdp-tail-n rdp) 0
          (rdp-tail-reach rdp) (if (and two (reads-env (rdp-combine rdp) 1) (not (reads-env (rdp-combine rdp) 0)))
                                   24
                                   (if two 23 25))
          (aref (rdp-tail-env rdp) 0) (rdp-env rdp) (aref (rdp-tail-seq rdp) 0) (rdp-seq rdp))
    nil))

(defun rdp-tail-end (rdp)
  "LLE: the waiting rectangle drawn, in its pieces: piece 0 with the colour it was given, each
   later piece (the pixels a Set Env Color reached) with that colour"
  (declare (type rdp rdp))
  (when (on (rdp-tail-live rdp))
    (setf (rdp-tail-live rdp) 0)
    (let ((env (rdp-env rdp)) (n (rdp-tail-n rdp)) (cut (rdp-tail-cut rdp)))
      (loop for k from 0 to n do
        (setf (rdp-env rdp) (aref (rdp-tail-env rdp) k))
        (px-init rdp 0 (aref (rdp-tail-seq rdp) k))
        (cond ((= n 0) (draw-fill-rect rdp (rdp-tail-rect rdp) -1 0))
              ((= k 0) (draw-fill-rect rdp (rdp-tail-rect rdp) (aref cut 1) #x7FFFFFFF))
              (t (draw-fill-rect rdp (rdp-tail-rect rdp) (if (< k n) (aref cut (+ k 1)) 0) (aref cut k)))))
      (setf (rdp-env rdp) env)))
  nil)

(defun rdp-tail-take (rdp)
  "LLE: a Set Env Color right after the waiting rectangle: the pixels that read their colour in
   its last cycles (one fewer each time) take it"
  (declare (type rdp rdp))
  (when (on (rdp-tail-live rdp))
    (setf (rdp-tail-sets rdp) (+ (rdp-tail-sets rdp) 1))
    (let ((cut (- (rdp-tail-reach rdp) (rdp-tail-sets rdp))))
      (if (<= cut 0)
          ;; this one reaches no pixel; the pieces so far keep their colours
          (rdp-tail-end rdp)
          (let ((n (+ (rdp-tail-n rdp) 1)))
            (setf (rdp-tail-n rdp) n (aref (rdp-tail-env rdp) n) (rdp-env rdp)
                  (aref (rdp-tail-seq rdp) n) (rdp-seq rdp) (aref (rdp-tail-cut rdp) n) cut)))))
  nil)

(defun rdp-flush (rdp)
  "draw what the RDP still holds: the machine calls it at each vertical blank"
  (declare (type rdp rdp) (ignorable rdp))
  (build-case (:hle nil) (t (rdp-tail-end rdp)))
  nil)

;;; ---- the command list ---------------------------------------------------------------------------

(defun rdp-run (rdp)
  "the complete command in the buffer: counted, the tail ended unless it is a Set Env Color,
   then executed"
  (declare (type rdp rdp))
  (let ((w (aref (rdp-cmd rdp) 0)))
    (setf (rdp-commands rdp) (wrap 64 (+ (rdp-commands rdp) 1)))
    ;; LLE: any command but Set Env Color ends the tail
    (build-case (:hle nil)
                (t (unless (= (ldb (byte 6 56) w) #x3B) (rdp-tail-end rdp))))
    (rdp-execute rdp w)))

(defun fetch-word (rdp addr xbus)
  "the command word at ADDR: SP DMEM with XBUS, else RDRAM (0 past it)"
  (declare (type rdp rdp) (type u64 addr) (type u8 xbus))
  (if (on xbus)
      (mem-read 64 (+ #x04000000 (logand addr #xFF8)))
      (let ((a (logand addr #xFFFFF8)))
        (if (<= (+ a 8) (rdp-rdram-size rdp)) (mem-read 64 a) (beyond rdp)))))

(defun rdp-process (rdp start end xbus)
  "run the command words from START up to END (DMEM when XBUS is 1); -> the new current address"
  (declare (type rdp rdp) (type u32 start end) (type u8 xbus))
  (with-pair rdp (pair-list-begin rdp))
  (let ((cur start))
    (declare (type u64 cur))
    (loop while (< cur end) do
      (let ((n (rdp-cmd-len rdp)))
        (setf (aref (rdp-cmd rdp) n) (fetch-word rdp cur xbus)
              (rdp-cmd-len rdp) (+ n 1))
        (setq cur (+ cur 8))
        (when (>= (rdp-cmd-len rdp) (rdp-words (aref (rdp-cmd rdp) 0)))
          (rdp-run rdp)
          (setf (rdp-cmd-len rdp) 0))))
    (wrap 32 cur)))
