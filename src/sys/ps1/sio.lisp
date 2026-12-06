;;;; sio.lisp - SIO0: the controller and memory card ports at 1F801040h.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PSXSPX] "Serial Interfaces (SIO)" and "Controllers and Memory Cards":
;;;; DR (1F801040h) sends and receives a byte at once, SR (44h) its status,
;;;; MR (48h) the mode, CR (4Ah) the control (bit 1 DTR, the selected port's
;;;; /CS; bit 13 the port; bit 4 acknowledges SR.9; bit 6 resets; bit 12
;;;; the DSR, ie /ACK, interrupt), BR (4Eh) the baud reload. A byte takes
;;;; 8 x BR cycles (MUL1); the device's answer is then in the RX FIFO, and
;;;; when the device acknowledges it (/ACK low, SR.7) a little later IRQ7
;;;; rises (with CR.12).
;;;;
;;;; Port 1 holds an analog pad, the PSX one with the Analog button
;;;; ("Controllers - Configuration Commands", type 01h), starting in digital
;;;; mode ("Communication Sequence": 01h -> Hi-Z, 42h -> ID 41h, 00h -> 5Ah,
;;;; 00h -> switches 0-7, 00h -> switches 8-15, each acknowledged but the
;;;; last); in analog mode its ID is 73h and the sticks follow (right x, right
;;;; y, left x, left y, 80h centred). 43h with 01h enters the config mode, ID
;;;; F3h and 9 bytes, where 44h sets the mode, 45h answers the type and the
;;;; LED, 46h 47h 48h 4Ch the constants psx-spx gives, 4Dh the rumble bytes
;;;; (the old ones answered, FFh after reset), and 43h with 00h leaves it.
;;;; Buttons and sticks are the platform's (host-pad-state, active low on the
;;;; wire, and host-pad-axes). Address 81h selects
;;;; the port's memory card when one is inserted (card.lisp); port 2 has no
;;;; pad; nothing there: no acknowledgement, FFh.

(in-package :sys.ps1)

(declaim (type u32 *sio-ctrl* *sio-mode* *sio-baud* *sio-stat* *sio-rx* *sio-tx* *sio-step* *sio-dev*
               *sio-ack* *sio-rx-full*)
         (type u64 *sio-done-at* *sio-ack-at*))
(defparameter *sio-ctrl* 0)
(defparameter *sio-mode* 0)
(defparameter *sio-baud* #x88)
(defparameter *sio-stat* 5)            ; bits 3, 9 (sticky); 0 and 2 computed
(defparameter *sio-rx* #xFF)
(defparameter *sio-rx-full* 0)
(defparameter *sio-tx* 0)               ; the byte being sent
(defparameter *sio-step* 0)             ; the byte number in the device's sequence
(defparameter *sio-dev* 0)              ; 0 none selected yet, 1 the pad, 2 nothing (no ack)
(defparameter *sio-ack* 0)              ; 1: the device acknowledges the byte being sent
(defparameter *sio-done-at* #xFFFFFFFFFFFFFFFF)
(declaim (type u32 *pad-config* *pad-analog* *pad-cmd* *pad-mode* *pad-p3*)
         (type (simple-array (unsigned-byte 8) (6)) *pad-rumble*))
(defparameter *pad-config* 0)          ; 1: config mode
(defparameter *pad-analog* 0)          ; 1: analog mode (LED on)
(defparameter *pad-cmd* 0)             ; this transfer's command
(defparameter *pad-mode* 0)            ; its ID byte (41h, 73h, F3h), from the mode at its start
(defparameter *pad-p3* 0)              ; the byte received with the reply's byte 3
(defparameter *pad-rumble* (make-array 6 :element-type '(unsigned-byte 8) :initial-element #xFF))
(defparameter *sio-ack-at* #xFFFFFFFFFFFFFFFF)

(defun pad-reset ()
  (setq *pad-config* 0 *pad-analog* 0 *pad-cmd* 0 *pad-mode* #x41 *pad-p3* 0)
  (dotimes (i 6) (setf (aref *pad-rumble* i) #xFF))
  nil)

(defun pad-answer (step b)
  "the pad's reply to byte B, the transfer's byte STEP from 1 (0 is the address) -> the reply, plus 100h when
   the pad acknowledges it (every byte but the transfer's last)"
  (declare (type u32 step b))
  (when (= step 1)
    (setq *pad-cmd* b *pad-mode* (cond ((= *pad-config* 1) #xF3) ((= *pad-analog* 1) #x73) (t #x41))))
  (when (= step 3) (setq *pad-p3* b))
  (let* ((cmd *pad-cmd*) (last (if (= *pad-mode* #x41) 4 8)) (sw (pad-switches-wire)) (axes (host-pad-axes 0))
         (data (or (/= *pad-mode* #xF3) (= cmd #x42)))
         (r (cond ((= step 1) *pad-mode*)
                  ((= step 2) #x5A)
                  ((> step last) #xFF)
                  (data (case step (3 (logand sw #xFF)) (4 (ash sw -8))
                          (t (logand (ash axes (- (* 8 (- 8 step)))) #xFF))))
                  ((= cmd #x45) (case step (3 1) (4 2) (5 *pad-analog*) (6 2) (7 1) (t 0)))
                  ((= cmd #x46) (if (> *pad-p3* 1) 0
                                    (case step (5 1) (6 (if (= *pad-p3* 0) 2 1)) (7 *pad-p3*)
                                      (8 (if (= *pad-p3* 0) #x0A #x14)) (t 0))))
                  ((= cmd #x47) (case step (5 2) (7 1) (t 0)))
                  ((= cmd #x48) (if (and (= step 7) (<= *pad-p3* 1)) 1 0))
                  ((= cmd #x4C) (if (= step 6) (case *pad-p3* (0 4) (1 7) (t 0)) 0))
                  ((= cmd #x4D) (let ((old (aref *pad-rumble* (- step 3))))
                                  (setf (aref *pad-rumble* (- step 3)) (logand b #xFF))
                                  old))
                  (t 0))))
    (declare (type u32 last sw axes r))
    ;; the mode changes take effect as their byte comes: this transfer's ID was taken at its start
    (when (= step 3)
      (cond ((= cmd #x43) (setq *pad-config* (if (= b 1) 1 0)))
            ((and (= cmd #x44) (= *pad-mode* #xF3) (<= b 1)) (setq *pad-analog* b))))
    (logior r (if (< step last) #x100 0))))

(defun sio-reset ()
  "the port's reset (CR bit 6): the pad behind it keeps its mode"
  (setq *sio-ctrl* 0 *sio-mode* 0 *sio-baud* #x88 *sio-stat* 0 *sio-rx* #xFF *sio-rx-full* 0
        *sio-step* 0 *sio-dev* 0 *sio-done-at* ev-never *sio-ack-at* ev-never)
  nil)

(defun sio-schedule ()
  (sched-at ev-sio (min *sio-done-at* *sio-ack-at*)))

(defun pad-switches-wire ()
  "pad 1's switch halfword as sent: active low"
  (let ((s (host-pad-state 0)))
    (logand (lognot s) #xFFFF)))

(defun sio-answer (b)
  "the device's answer to byte B -> the byte; *SIO-ACK* says whether it acknowledges"
  (declare (type u32 b))
  (let ((step *sio-step*) (port (if (logbitp 13 *sio-ctrl*) 1 0)))
    (setq *sio-step* (+ step 1) *sio-ack* 0)
    (if (= step 0)
        (cond ((and (= b 1) (= port 0) (logbitp 32 (host-pad-state 0)))
               (setq *sio-dev* 1 *sio-ack* 1)
               #xFF)
              ((and (= b #x81) (= (aref *card-on* port) 1))
               (setq *sio-dev* 3 *sio-ack* 1)
               #xFF)
              (t (setq *sio-dev* 2) #xFF))
        (case *sio-dev*
          (1 (let ((r (pad-answer step b)))
               (setq *sio-ack* (if (>= r 256) 1 0))
               (logand r #xFF)))
          (3 (let ((r (card-answer port step b)))
               (setq *sio-ack* (if (>= r 256) 1 0))
               (logand r #xFF)))
          (t #xFF)))))

(defun sio-event ()
  (when (<= *sio-done-at* *now*)
    (setq *sio-done-at* ev-never
          *sio-rx* (sio-answer *sio-tx*) *sio-rx-full* 1)
    (when (= *sio-ack* 1)
      (setq *sio-ack-at* (+ *now* 100))))
  (when (<= *sio-ack-at* *now*)
    (setq *sio-ack-at* ev-never)
    (when (logbitp 12 *sio-ctrl*)
      (setq *sio-stat* (logior *sio-stat* #x200))
      (irq-raise +irq-sio+)))
  (sio-schedule))

(defun sio-read (o)
  "the port at offset O (40h-4Fh) as 32 bits"
  (declare (type u32 o))
  (case (logand o #xC)
    (0 (let ((v *sio-rx*))
         (setq *sio-rx-full* 0)
         (logior v (* #x01010100 #xFF))))
    (4 (logior (logand *sio-stat* #x208)
               (if (= *sio-done-at* ev-never) 5 1)
               (ash *sio-rx-full* 1)
               (if (< *sio-ack-at* ev-never) #x80 0)))
    (8 (logior *sio-mode* (ash *sio-ctrl* 16)))
    (t (ash *sio-baud* 16))))

(defun sio-write (o v)
  (declare (type u32 o v))
  (case (logand o #xE)
    (0 (setq *sio-tx* (logand v #xFF) *sio-done-at* (+ *now* (* 8 (max 1 *sio-baud*))))
       (sio-schedule))
    (8 (setq *sio-mode* (logand v #x1FF)))
    (#xA (let ((old *sio-ctrl*))
           (setq *sio-ctrl* (logand v #x3F2F))
           (when (logbitp 4 v) (setq *sio-stat* (logand *sio-stat* (lognot #x208))))
           (when (logbitp 6 v) (sio-reset))
           ;; deselected (DTR off) or another port: the next byte starts a new sequence
           (when (or (not (logbitp 1 *sio-ctrl*)) (/= (logand old #x2000) (logand *sio-ctrl* #x2000)))
             (setq *sio-step* 0 *sio-dev* 0))))
    (#xE (setq *sio-baud* (logand v #xFFFF)))
    (t nil))
  nil)
