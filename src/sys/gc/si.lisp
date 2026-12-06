;;;; si.lisp - the serial interface: four channels, their poll, the communication buffer, and the controllers on them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [DOLPHIN] Source/Core/Core/HW/SI/SI.cpp and .h, SI_Device.cpp and
;;;; .h, SI_DeviceGCController.cpp and .h, InputCommon/GCPadStatus.h. The
;;;; registers at 0C006400h, 32 bits each:
;;;;
;;;;   00 + 0Ch n  SICnOUTBUF: the poll command (bits 16-23) and its two
;;;;               bytes, the first the analog mode
;;;;   04, 08 + 0Ch n  SICnINBUFH, SICnINBUFL: the last poll's 8 bytes; a
;;;;               read clears the channel's RDST
;;;;   30 SIPOLL   ENn (bits 7-4, channel 0 first), X and Y
;;;;   34 SICOMCSR TSTART (0), CHANNEL (1-2), INLNGTH (8-14), OUTLNGTH
;;;;               (16-22, 0 meaning 128), RDSTINTMSK (27), RDSTINT (28),
;;;;               COMERR (29), TCINTMSK (30), TCINT (31); RDSTINT and TCINT
;;;;               are cleared by a write of 1
;;;;   38 SISR     per channel (n = 0 in bits 24-29, 3 in bits 0-5): NOREP,
;;;;               COLL, OVRUN, UNRUN (cleared by a write of 1), WRST, RDST;
;;;;               WR (31)
;;;;   3C SIEXILK  kept as written
;;;;   80-FF       the communication buffer, 128 bytes
;;;;
;;;; A transfer (TSTART) sends OUTLNGTH bytes of the buffer to CHANNEL's
;;;; device, writes its answer at the buffer's start and is done at once
;;;; (TCINT; COMERR and the channel's NOREP when no device answers). The
;;;; poll runs at each field's end (vi.lisp): each channel whose EN is set
;;;; reads its controller into INBUFH and INBUFL and sets RDST, or NOREP
;;;; and ERRSTAT/ERRLATCH when none is there. The line to the PI is
;;;; RDSTINT (any RDST) with its mask, or TCINT with its mask. Not
;;;; described (a gap): the poll's X and Y (it is once a field), the
;;;; transfers' time, WR's copy of the output buffers on a vertical blank.
;;;;
;;;; A standard controller is on each channel whose host pad is connected
;;;; (host-pad-state, src/lib/hosts.lisp): its type #x0900 00, its origin
;;;; (the sticks centred), its state as SI_DeviceGCController.cpp packs it
;;;; (INBUFH: the buttons with PAD_USE_ORIGIN, then the stick's X and Y;
;;;; INBUFL by the analog mode). The host pad's buttons map so: cross A,
;;;; square B, circle X, triangle Y, start START, L2 L, R2 R, R1 Z, the
;;;; d-pad the d-pad; its left stick the stick, its right stick the C
;;;; stick, each Y up larger (256 - the host's, at most 255: the centre
;;;; #x80 stays #x80). The mapping is ours, not the console's.

(in-package :sys.gc)

(declaim (type (simple-array (unsigned-byte 32) (12)) *si-chan*)
         (type (simple-array (unsigned-byte 8) (128)) *si-buffer*)
         (type u32 *si-poll* *si-csr* *si-sr* *si-exilk* *si-said*))
(defparameter *si-chan* (make-array 12 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *si-buffer* (make-array 128 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *si-poll* 0)
(defparameter *si-csr* 0)
(defparameter *si-sr* 0)
(defparameter *si-exilk* 0)
(defparameter *si-said* 0)

(defun si-reset ()
  (dotimes (i 12) (setf (aref *si-chan* i) 0))
  (dotimes (i 128) (setf (aref *si-buffer* i) 0))
  (setq *si-poll* 0 *si-csr* 0 *si-sr* 0 *si-exilk* 0 *si-said* 0)
  nil)

;; channel n's bit k of SISR (k 0 UNRUN .. 5 RDST)
(defmacro si-sr-bit (n k) `(ash 1 (+ (* 8 (- 3 ,n)) ,k)))

(defun si-update-interrupts ()
  (let ((rdst 0))
    (declare (type u8 rdst))
    (dotimes (n 4) (when (/= (logand *si-sr* (si-sr-bit n 5)) 0) (setq rdst 1)))
    (setq *si-csr* (if (= rdst 1) (logior *si-csr* (ash 1 28)) (logandc2 *si-csr* (ash 1 28))))
    (pi-set +int-si+ (if (or (and (logbitp 28 *si-csr*) (logbitp 27 *si-csr*))
                             (and (logbitp 31 *si-csr*) (logbitp 30 *si-csr*)))
                         1 0)))
  nil)

;;; the controller on channel n

(defun pad-present-p (n)
  (declare (type u32 n))
  (logbitp 32 (host-pad-state n)))

(defun pad-buttons (n)
  "channel N's controller's buttons, PAD_BUTTON_* and PAD_TRIGGER_* bits"
  (declare (type u32 n))
  (let ((s (host-pad-state n)) (b 0))
    (declare (type u64 s) (type u32 b))
    (when (logbitp 14 s) (setq b (logior b #x0100)))        ; cross: A
    (when (logbitp 15 s) (setq b (logior b #x0200)))        ; square: B
    (when (logbitp 13 s) (setq b (logior b #x0400)))        ; circle: X
    (when (logbitp 12 s) (setq b (logior b #x0800)))        ; triangle: Y
    (when (logbitp 3 s) (setq b (logior b #x1000)))         ; start
    (when (logbitp 4 s) (setq b (logior b #x0008)))         ; up
    (when (logbitp 6 s) (setq b (logior b #x0004)))         ; down
    (when (logbitp 7 s) (setq b (logior b #x0001)))         ; left
    (when (logbitp 5 s) (setq b (logior b #x0002)))         ; right
    (when (logbitp 8 s) (setq b (logior b #x0040)))         ; L2: L
    (when (logbitp 9 s) (setq b (logior b #x0020)))         ; R2: R
    (when (logbitp 11 s) (setq b (logior b #x0010)))        ; R1: Z
    b))

(defun pad-hi (n)
  "INBUFH: the buttons with PAD_USE_ORIGIN, the stick's X and Y (up larger)"
  (declare (type u32 n))
  (let ((ax (host-pad-axes n)))
    (declare (type u32 ax))
    (logior (ash (logior (pad-buttons n) #x80) 16) (ash (logand (ash ax -8) #xFF) 8)
            (min 255 (- 256 (logand ax #xFF))))))

(defun pad-lo (n mode)
  "INBUFL in analog MODE: the C stick, the triggers (L2 and R2 fully pressed or not), A and B's analog 0"
  (declare (type u32 n mode))
  (let* ((ax (host-pad-axes n)) (cx (logand (ash ax -24) #xFF)) (cy (min 255 (- 256 (logand (ash ax -16) #xFF))))
         (s (host-pad-state n)) (tl (if (logbitp 8 s) 255 0)) (tr (if (logbitp 9 s) 255 0)))
    (declare (type u32 ax cx cy tl tr) (type u64 s))
    (case mode
      (1 (logior (ash tr 8) (ash tl 16) (ash (ash cy -4) 24) (ash (ash cx -4) 28)))
      (2 (logior (ash (ash tr -4) 16) (ash (ash tl -4) 20) (ash (ash cy -4) 24) (ash (ash cx -4) 28)))
      (3 (logior tr (ash tl 8) (ash cy 16) (ash cx 24)))
      (4 (logior (ash cy 16) (ash cx 24)))
      (t (logior (ash (ash tr -4) 8) (ash (ash tl -4) 12) (ash cy 16) (ash cx 24))))))

(defun si-command (n len)
  "the command in the buffer's first LEN bytes to channel N's device, its answer at the buffer's start
   -> the answer's length, or 0 for none and -1 when no device answers"
  (declare (type u32 n len) (ignore len))
  (if (not (pad-present-p n))
      -1
      (let ((cmd (aref *si-buffer* 0)))
        (cond ((or (= cmd #x00) (= cmd #xFF))
               ;; the type, SI_GC_CONTROLLER's first 3 bytes
               (setf (aref *si-buffer* 0) #x09 (aref *si-buffer* 1) 0 (aref *si-buffer* 2) 0)
               3)
              ((= cmd #x40)
               (let ((hi (pad-hi n)) (lo (pad-lo n (logand (aref *si-buffer* 1) 7))))
                 (declare (type u32 hi lo))
                 (dotimes (i 4)
                   (setf (aref *si-buffer* i) (ldb (byte 8 (- 24 (* 8 i))) hi)
                         (aref *si-buffer* (+ i 4)) (ldb (byte 8 (- 24 (* 8 i))) lo))))
               8)
              ((or (= cmd #x41) (= cmd #x42))
               ;; the origin: no buttons, both sticks centred, the triggers and the rest 0
               (dotimes (i 10) (setf (aref *si-buffer* i) 0))
               (setf (aref *si-buffer* 2) #x80 (aref *si-buffer* 3) #x80
                     (aref *si-buffer* 4) #x80 (aref *si-buffer* 5) #x80)
               10)
              ((= cmd #x1D) 0)                    ; the game's ID: no answer
              (t (when (= (logand *si-said* 1) 0)
                   (setq *si-said* (logior *si-said* 1))
                   (say 1 "si: the controller's command " (hex cmd 2) " is not described: no answer"))
                 -1)))))

(defun si-transfer ()
  (let* ((ch (logand (ash *si-csr* -1) 3))
         (out (+ 1 (logand (- (logand (ash *si-csr* -16) #x7F) 1) #x7F)))
         (r (si-command ch out)))
    (declare (type u32 ch out) (type (signed-byte 32) r))
    (setq *si-csr* (logandc2 *si-csr* 1))
    (if (< r 0)
        (setq *si-csr* (logior *si-csr* (ash 1 29)) *si-sr* (logior *si-sr* (si-sr-bit ch 3)))
        (setq *si-csr* (logandc2 *si-csr* (ash 1 29))))
    (setq *si-csr* (logior *si-csr* (ash 1 31)))
    (si-update-interrupts))
  nil)

(defun si-poll-field ()
  "the poll at a field's end: each enabled channel's controller read"
  (dotimes (n 4)
    (when (logbitp (- 7 n) *si-poll*)
      (if (pad-present-p n)
          (setf (aref *si-chan* (+ 1 (* 3 n))) (pad-hi n)
                (aref *si-chan* (+ 2 (* 3 n))) (pad-lo n (logand (ash (aref *si-chan* (* 3 n)) -8) 7))
                *si-sr* (logior *si-sr* (si-sr-bit n 5)))
          (setf (aref *si-chan* (+ 1 (* 3 n))) (logior (aref *si-chan* (+ 1 (* 3 n))) #xC0000000)
                *si-sr* (logior *si-sr* (si-sr-bit n 3))))))
  (si-update-interrupts)
  nil)

(defun si-read32 (off)
  (declare (type u32 off))
  (cond ((< off #x30)
         (let ((n (floor off #x0C)) (r (floor (mod off #x0C) 4)))
           (declare (type u32 n r))
           (when (> r 0)
             (setq *si-sr* (logandc2 *si-sr* (si-sr-bit n 5)))
             (si-update-interrupts))
           (aref *si-chan* (+ (* 3 n) r))))
        ((= off #x30) *si-poll*)
        ((= off #x34) *si-csr*)
        ((= off #x38) *si-sr*)
        ((= off #x3C) *si-exilk*)
        ((and (>= off #x80) (< off #x100))
         (let ((i (- off #x80)))
           (declare (type u32 i))
           (logior (ash (aref *si-buffer* i) 24) (ash (aref *si-buffer* (+ i 1)) 16)
                   (ash (aref *si-buffer* (+ i 2)) 8) (aref *si-buffer* (+ i 3)))))
        (t (io-unknown +dev-si+ off 32 0 0) 0)))

(defun si-write32 (off v)
  (declare (type u32 off v))
  (cond ((< off #x30) (setf (aref *si-chan* (+ (* 3 (floor off #x0C)) (floor (mod off #x0C) 4))) v))
        ((= off #x30) (setq *si-poll* v))
        ((= off #x34)
         ;; CHANNEL, the lengths and the masks as written; RDSTINT and TCINT written 1 cleared
         (setq *si-csr* (logior (logand v (logior #x6 (ash #x7F 8) (ash #x7F 16) (ash 1 27) (ash 1 30)))
                                (logand *si-csr* (logior 1 (ash 1 28) (ash 1 29) (ash 1 31)))))
         (when (logbitp 31 v) (setq *si-csr* (logandc2 *si-csr* (ash 1 31))))
         (when (logbitp 0 v) (setq *si-csr* (logior *si-csr* 1)) (si-transfer))
         (si-update-interrupts))
        ((= off #x38)
         ;; the error bits written 1 cleared; WR: each channel's output buffer sent at once, WRST 0
         (dotimes (n 4)
           (setq *si-sr* (logandc2 *si-sr* (logand v (* (si-sr-bit n 0) #xF)))))
         (setq *si-sr* (logandc2 *si-sr* (logior (ash 1 31) (si-sr-bit 0 4) (si-sr-bit 1 4) (si-sr-bit 2 4)
                                                 (si-sr-bit 3 4)))))
        ((= off #x3C) (setq *si-exilk* v))
        ((and (>= off #x80) (< off #x100))
         (let ((i (- off #x80)))
           (declare (type u32 i))
           (setf (aref *si-buffer* i) (ldb (byte 8 24) v) (aref *si-buffer* (+ i 1)) (ldb (byte 8 16) v)
                 (aref *si-buffer* (+ i 2)) (ldb (byte 8 8) v) (aref *si-buffer* (+ i 3)) (ldb (byte 8 0) v))))
        (t (io-unknown +dev-si+ off 32 1 v)))
  nil)
