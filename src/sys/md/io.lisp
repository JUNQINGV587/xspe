;;;; io.lisp - the Mega Drive's I/O chip: the version register, the controller ports, a 3-button pad on port 1.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "I/O", [PLUTIEDEV] "Reading the controllers". The I/O area is
;;;; A10000h-A1001Fh, a byte register at each odd address (mem.lisp):
;;;;
;;;;   A10001h  the version: bit 7 an export console, bit 6 PAL, bit 5 no
;;;;            expansion unit (Mega-CD), bits 3-0 the hardware's version, 0
;;;;            a console without TMSS (this description's choice: mem.lisp)
;;;;   A10003h, A10005h, A10007h   the data of ports 1, 2 and the expansion
;;;;            port: bit 6 is TH, bits 5-0 the pins TL TR and the four
;;;;            directions
;;;;   A10009h, A1000Bh, A1000Dh   their control: a bit set makes its pin an
;;;;            output, the data register's bit then driven; bit 7 enables
;;;;            the TH interrupt (not described)
;;;;   A1000Fh-A1001Fh             the ports' serial registers: not described
;;;;            (they read their power-on values, $FF for a transmit buffer,
;;;;            0 else; writes are kept and do nothing)
;;;;
;;;; The 3-button pad answers on its pins by TH, a pressed button 0
;;;; [PLUTIEDEV] "3-button controller":
;;;;
;;;;   TH 1:  TH  C  B  Right  Left  Down  Up
;;;;   TH 0:  TH  Start  A  0  0  Down  Up
;;;;
;;;; A pin that is an input with nothing driving it reads 1 (TH as an input
;;;; of the console, port 2 with no pad). Bit 7 reads the data register's.
;;;; The 6-button pad (its TH counter) is not described yet.
;;;;
;;;; The host's pad (docs/run.md, "Window, pad and audio"): A square, B
;;;; cross, C circle, Start start, the d-pad; read once a frame at the
;;;; frame's end (loop.lisp).

(in-package :sys.md)

(declaim (type (simple-array (unsigned-byte 8) (3)) *port-data* *port-ctrl*)
         (type (simple-array (unsigned-byte 8) (16)) *serial*)
         (type u8 *pad*))
(defparameter *port-data* (make-array 3 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *port-ctrl* (make-array 3 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *serial* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *pad* 0)                  ; port 1's pad, pressed: bits 0-7 Up Down Left Right B C A Start

(defun version-reg ()
  (logior (ash *overseas* 7) (ash *pal* 6) #x20))

(defun pad-lines (th)
  "the 3-button pad's pins 5-0 (and TH as given) for TH 1 or 0"
  (declare (type u8 th))
  (let ((n (logxor *pad* #xFF)))        ; released 1
    (declare (type u8 n))
    (if (= th 1)
        (logior #x40 (logand n #x3F))
        (logior (logand n 3) (ash (logand (ash n -6) 1) 4) (ash (logand (ash n -7) 1) 5)))))

(defun port-read (p)
  "port P's data register as read: the outputs' bits as written, the inputs' from what is plugged in"
  (declare (type u8 p))
  (let* ((ctrl (aref *port-ctrl* p)) (data (aref *port-data* p))
         (th (if (logbitp 6 ctrl) (logand (ash data -6) 1) 1))
         (lines (if (= p 0) (pad-lines th) #x7F)))
    (declare (type u8 ctrl data th lines))
    (logior (logand data (logior ctrl #x80)) (logand lines (logand (lognot ctrl) #x7F)))))

(defun io-read8 (a)
  "the I/O register at A10000h + (A & 1Fh) (an odd address; an even one reads the same)"
  (declare (type u32 a))
  (let ((r (logand (ash a -1) #xF)))
    (declare (type u8 r))
    (case r
      (0 (version-reg))
      ((1 2 3) (port-read (- r 1)))
      ((4 5 6) (aref *port-ctrl* (- r 4)))
      (t (aref *serial* r)))))

(defun io-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (let ((r (logand (ash a -1) #xF)))
    (declare (type u8 r))
    (case r
      (0 nil)
      ((1 2 3) (setf (aref *port-data* (- r 1)) v))
      ((4 5 6) (setf (aref *port-ctrl* (- r 4)) v))
      (t (setf (aref *serial* r) v))))
  nil)

(defun pad-set (digital)
  "the host pad's digital bits (src/lib/hosts.lisp's layout) onto port 1's buttons"
  (declare (type u32 digital))
  (setq *pad* (pad-map digital (up 0) (down 1) (left 2) (right 3) (cross 4) (circle 5) (square 6) (start 7)))
  nil)

(defun io-power-on ()
  (dotimes (p 3) (setf (aref *port-data* p) 0 (aref *port-ctrl* p) 0))
  (dotimes (r 16) (setf (aref *serial* r) 0))
  ;; the serial registers' power-on values: each port's transmit buffer $FF
  (setf (aref *serial* 7) #xFF (aref *serial* 10) #xFF (aref *serial* 13) #xFF)
  (setq *pad* 0)
  nil)
