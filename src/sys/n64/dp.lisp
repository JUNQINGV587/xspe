;;;; dp.lisp - the RDP's command registers (DPC) and span registers (DPS); a command list handed to the RDP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/rdp/rdp.c, its register interface ([N64BREW]
;;;; "Reality Display Processor/Interface"). At 0410_0000h:
;;;;
;;;;   00h DPC_START     the list's start (sets START_VALID; while that is
;;;;                     set a second write is ignored)
;;;;   04h DPC_END       the list's end; writing it starts the RDP: CURRENT
;;;;                     goes to START if START_VALID was set
;;;;   08h DPC_CURRENT   where the RDP reads
;;;;   0Ch DPC_STATUS    read: XBUS (0), FREEZE (1), FLUSH (2), START_GCLK
;;;;                     (3), TMEM busy (4), PIPE_BUSY (5), CMD busy (6),
;;;;                     CBUF_READY (7), DMA busy (8), END_VALID (9),
;;;;                     START_VALID (10); written: clear/set bits for XBUS,
;;;;                     FREEZE, FLUSH, and clears of TMEM, PIPEBUSY,
;;;;                     BUFBUSY and the clock
;;;;   10h DPC_CLOCK     the RCP's clock (2/3 of PClock) in 24 bits, from
;;;;                     its last clear
;;;;   14h DPC_BUFBUSY, 18h DPC_PIPEBUSY, 1Ch DPC_TMEM
;;;;
;;;; The RDP (src/isa/rdp, the contract in README.md) reads the list from
;;;; RDRAM, or from DMEM with XBUS, as soon as END is written (not while
;;;; FREEZE is set; unfreezing resumes), and runs it to the end: it always
;;;; looks idle. CURRENT only moves forward: an END below it (Ocarina of
;;;; Time writes 0) leaves the RDP nothing to do. Writing END starts the
;;;; pipeline's clock: PIPE_BUSY and START_GCLK stay set until a SYNC_FULL,
;;;; which also raises the DP interrupt (RDP-SYNC-FULL).
;;;;
;;;; The span registers at 0420_0000h (04h test mode, 08h the span
;;;; buffer's address, 0Ch its word; four words an entry: two of colour,
;;;; eight bits of coverage, one that does not exist) are LLE only: the
;;;; buffer is the rasterizer's own and only test programs read it; here
;;;; it keeps what was written to it. In HLE they read 0.
;;;;
;;;; LLE only: the span registers.

(in-package :sys.n64)

(defconstant dpc-xbus #x1)
(defconstant dpc-freeze #x2)
(defconstant dpc-flush #x4)
(defconstant dpc-start-gclk #x8)
(defconstant dpc-pipe-busy #x20)
(defconstant dpc-cbuf-ready #x80)
(defconstant dpc-start-valid #x400)

(declaim (type u32 *dpc-start* *dpc-end* *dpc-current* *dpc-status* *dpc-bufbusy* *dpc-pipebusy* *dpc-tmem*
               *dps-test* *dps-addr*)
         (type u64 *dpc-clock-zero*)
         (type (simple-array (unsigned-byte 32) (128)) *dps-span*))
(defparameter *dpc-start* 0)
(defparameter *dpc-end* 0)
(defparameter *dpc-current* 0)
(defparameter *dpc-status* dpc-cbuf-ready)
(defparameter *dpc-bufbusy* 0)
(defparameter *dpc-pipebusy* 0)
(defparameter *dpc-tmem* 0)
(defparameter *dpc-clock-zero* 0)
(defparameter *dps-test* 0)
(defparameter *dps-addr* 0)
(defparameter *dps-span* (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0))

(defun dp-reset ()
  (setq *dpc-start* 0 *dpc-end* 0 *dpc-current* 0 *dpc-status* dpc-cbuf-ready *dpc-bufbusy* 0
        *dpc-pipebusy* 0 *dpc-tmem* 0 *dpc-clock-zero* 0 *dps-test* 0 *dps-addr* 0)
  (dotimes (i 128) (setf (aref *dps-span* i) 0))
  nil)

;; the RDP's SYNC_FULL (src/isa/rdp declares it notinline; this is the machine's)
(defun rdp-sync-full ()
  "everything drawn: the pipeline idle, the DP interrupt"
  (setq *dpc-status* (logand *dpc-status* (lognot (logior dpc-pipe-busy dpc-start-gclk))))
  (mi-raise +mi-dp+))

(defun dp-process ()
  "the list from CURRENT to END to the RDP, unless frozen"
  (when (and (= (logand *dpc-status* dpc-freeze) 0) (< *dpc-current* *dpc-end*))
    (setq *dpc-current* (rdp-process *rdp* *dpc-current* *dpc-end* (logand *dpc-status* dpc-xbus))))
  nil)

(defun rcp-cycles () (floor (* *now* 2) 3))

(defun dp-reg-read (p)
  (declare (type u32 p))
  (rsp-sync)                            ; the RSP drives these too
  (case (ash (logand p #x1F) -2)
    (0 *dpc-start*)
    (1 *dpc-end*)
    (2 *dpc-current*)
    (3 *dpc-status*)
    (4 (logand (- (rcp-cycles) *dpc-clock-zero*) #xFFFFFF))
    (5 *dpc-bufbusy*)
    (6 *dpc-pipebusy*)
    (t *dpc-tmem*)))

(defun dp-reg-write (p v)
  (declare (type u32 p v))
  (rsp-sync)
  (case (ash (logand p #x1F) -2)
    (0 (when (= (logand *dpc-status* dpc-start-valid) 0)
         (setq *dpc-start* (logand v #x00FFFFF8)))
       (setq *dpc-status* (logior *dpc-status* dpc-start-valid)))
    (1 (setq *dpc-end* (logand v #x00FFFFF8))
       (when (/= (logand *dpc-status* dpc-start-valid) 0)
         (setq *dpc-current* *dpc-start* *dpc-status* (logand *dpc-status* (lognot dpc-start-valid))))
       (setq *dpc-status* (logior *dpc-status* dpc-pipe-busy dpc-start-gclk))
       (dp-process))
    (3 (when (logbitp 0 v) (setq *dpc-status* (logand *dpc-status* (lognot dpc-xbus))))
       (when (logbitp 1 v) (setq *dpc-status* (logior *dpc-status* dpc-xbus)))
       (when (logbitp 2 v) (setq *dpc-status* (logand *dpc-status* (lognot dpc-freeze))))
       (when (logbitp 3 v) (setq *dpc-status* (logior *dpc-status* dpc-freeze)))
       (when (logbitp 4 v) (setq *dpc-status* (logand *dpc-status* (lognot dpc-flush))))
       (when (logbitp 5 v) (setq *dpc-status* (logior *dpc-status* dpc-flush)))
       (when (logbitp 6 v) (setq *dpc-tmem* 0))
       (when (logbitp 7 v) (setq *dpc-pipebusy* 0))
       (when (logbitp 8 v) (setq *dpc-bufbusy* 0))
       (when (logbitp 9 v) (setq *dpc-clock-zero* (rcp-cycles)))
       (when (logbitp 2 v) (dp-process)))         ; unfreezing resumes a list
    (t nil))                                      ; the counters are read only
  nil)

(defun span-mask (i)
  (declare (type u32 i))
  (case (logand i 3) (2 #xFF) (3 0) (t #xFFFFFFFF)))

(defun dp-span-read (p)
  (declare (type u32 p))
  ;; LLE: the span registers (the rasterizer's buffer; only test programs read it)
  (build-case
    (:hle 0)
    (t (case (ash (logand p #xF) -2)
         (1 *dps-test*)
         (2 *dps-addr*)
         (3 (logand (aref *dps-span* *dps-addr*) (span-mask *dps-addr*)))
         (t 0)))))

(defun dp-span-write (p v)
  (declare (type u32 p v))
  ;; LLE: the span registers (see dp-span-read)
  (build-case
    (:hle nil)
    (t (case (ash (logand p #xF) -2)
         (1 (setq *dps-test* (logand v 1)))
         (2 (setq *dps-addr* (logand v #x7F)))
         (3 (setf (aref *dps-span* *dps-addr*) (logand v (span-mask *dps-addr*))))
         (t nil))))
  nil)
