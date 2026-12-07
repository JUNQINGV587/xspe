;;;; mi.lisp - the MIPS interface: the RCP's interrupt lines, their mask, MI_MODE, the version.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/interfaces/mi.c ([N64BREW] "MIPS Interface"). At
;;;; 0430_0000h, mirrored through its 1 MiB window every 16 bytes:
;;;;
;;;;   00h MI_MODE       init length (6:0), init mode (7), ebus test (8),
;;;;                     RDRAM register mode (9); written as clear/set bits,
;;;;                     and bit 11 acknowledges the DP interrupt
;;;;   04h MI_VERSION    02020102h (RSP, RDP, RAC, IO revisions)
;;;;   08h MI_INTERRUPT  the pending lines (read only)
;;;;   0Ch MI_MASK       the enabled lines; written as pairs, bit 2n clears
;;;;                     and bit 2n+1 sets line n
;;;;
;;;; Each RCP block raises its own line (SP, SI, AI, VI, PI, DP) and clears
;;;; it through its own registers, except the DP's, cleared through MI_MODE.
;;;; The MI's lines that are both pending and enabled drive the CPU's
;;;; interrupt line 2 (Cause.IP2) through vr4300-set-ip (src/isa/mips, the
;;;; contract in src/sys/n64/README.md).
;;;;
;;;; LLE only: nothing here (the ebus test mode's reads are the bus's,
;;;; bus.lisp).

(in-package :sys.n64)

(defconstant +mi-sp+ 0)
(defconstant +mi-si+ 1)
(defconstant +mi-ai+ 2)
(defconstant +mi-vi+ 3)
(defconstant +mi-pi+ 4)
(defconstant +mi-dp+ 5)

(defconstant +mi-version+ #x02020102)

(declaim (type u32 *mi-mode* *mi-intr* *mi-mask*))
(defparameter *mi-mode* 0)
(defparameter *mi-intr* 0)
(defparameter *mi-mask* 0)

(defun mi-update ()
  "the CPU's interrupt line 2 from the pending and enabled lines"
  (vr4300-set-ip *cpu* 2 (if (/= (logand *mi-intr* *mi-mask*) 0) 1 0))
  nil)

;; from the RSP's thread (rspthr.lisp) a line's change waits for the CPU at the edge: the CPU's
;; thread alone writes the lines and the CPU's Cause
(defun mi-raise (line)
  (declare (type u8 line))
  (if (rsp-side-p)
      (rsp-mi-change line 1)
      (progn (setq *mi-intr* (logior *mi-intr* (ash 1 line)))
             (mi-update))))

(defun mi-clear (line)
  (declare (type u8 line))
  (if (rsp-side-p)
      (rsp-mi-change line 2)
      (progn (setq *mi-intr* (logand *mi-intr* (lognot (ash 1 line)) #x3F))
             (mi-update))))

(defun mi-reset ()
  (setq *mi-mode* 0 *mi-intr* 0 *mi-mask* 0)
  nil)

(defun mi-read (p)
  (declare (type u32 p))
  (case (ash (logand p #xF) -2)
    (0 *mi-mode*)
    (1 +mi-version+)
    (2 *mi-intr*)
    (t *mi-mask*)))

(defun mi-write (p v)
  (declare (type u32 p v))
  (case (ash (logand p #xF) -2)
    (0
     (setq *mi-mode* (logior (logand *mi-mode* (lognot #x7F)) (logand v #x7F)))   ; init length
     (when (logbitp 7 v) (setq *mi-mode* (logand *mi-mode* (lognot #x80))))       ; clear init mode
     (when (logbitp 8 v) (setq *mi-mode* (logior *mi-mode* #x80)))                ; set init mode
     (when (logbitp 9 v) (setq *mi-mode* (logand *mi-mode* (lognot #x100))))      ; clear ebus test
     (when (logbitp 10 v) (setq *mi-mode* (logior *mi-mode* #x100)))              ; set ebus test
     (when (logbitp 11 v) (mi-clear +mi-dp+))                                     ; acknowledge DP
     (when (logbitp 12 v) (setq *mi-mode* (logand *mi-mode* (lognot #x200))))     ; clear RDRAM register mode
     (when (logbitp 13 v) (setq *mi-mode* (logior *mi-mode* #x200))))             ; set it
    (3
     (dotimes (i 6)
       (when (logbitp (* 2 i) v) (setq *mi-mask* (logand *mi-mask* (lognot (ash 1 i)))))
       (when (logbitp (+ (* 2 i) 1) v) (setq *mi-mask* (logior *mi-mask* (ash 1 i)))))
     (mi-update))
    (t nil))
  nil)
