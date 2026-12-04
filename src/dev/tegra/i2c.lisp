;;;; i2c.lisp - Tegra's I2C controller: normal mode (up to 8 bytes) and packet mode (FIFOs), driving an I2C bus.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The register layout and the use of each field as [HEKATE]
;;;; bdk/soc/i2c.c drives them (the T210 TRM "I2C", not read here:
;;;; *unverified* beyond that use):
;;;;
;;;;   00h CNFG: length less one (3:1), read (6), NORMAL_MODE_GO (9),
;;;;       PACKET_MODE_GO (10), NEW_MASTER_FSM (11), debounce (14:12)
;;;;   04h CMD_ADDR0: the slave's address (7:1) and read (0)
;;;;   0Ch CMD_DATA1, 10h CMD_DATA2: normal mode's bytes, the first in bits 7:0
;;;;   1Ch STATUS: the no-acknowledge code (3:0, 0 when every byte was
;;;;       acknowledged), busy (8)
;;;;   50h TX_FIFO, 54h RX_FIFO
;;;;   58h PACKET_TRANSFER_STATUS: the bytes of the last packet less one
;;;;       (15:4), packet complete (24)
;;;;   5Ch FIFO_CONTROL: flush RX (0), TX (1); 60h FIFO_STATUS: RX words (3:0),
;;;;       TX free (7:4)
;;;;   64h INT_EN, 68h INT_STATUS (write one to clear): no acknowledge (3),
;;;;       all packets complete (6), packet complete (7), bus clear done (11)
;;;;   84h BUS_CLEAR_CONFIG: enable (0); 88h BUS_CLEAR_STATUS: cleared (0)
;;;;   8Ch CONFIG_LOAD: master configuration load (0), clearing itself
;;;;
;;;; Normal mode: a GO writes CMD_DATA1/2's bytes, or reads into them, in one
;;;; transfer with its STOP. Packet mode: three header words in the TX FIFO
;;;; (the protocol, 4 for I2C; the payload's size less one; the I2C header:
;;;; the address (7:1), CONT_XFER (15), REP_START (16), IE (17), read (19)),
;;;; then the payload's words for a write; a write ends with a STOP unless it
;;;; asks for a repeated start, a read puts its bytes in the RX FIFO. Every
;;;; transfer ends in the access that starts it.

(in-package :dev.tegra)

(defstruct (tegra-i2c (:include dev) (:conc-name ti2c-))
  (bus (make-i2c-bus) :type i2c-bus)
  (rx (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (rxn 0 :type (unsigned-byte 32))        ; words in the RX FIFO
  (rxr 0 :type (unsigned-byte 32))        ; the next to read
  (hdr (make-array 3 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (3)))
  (stage 0 :type (unsigned-byte 32))      ; header words taken of the current packet, 3: payload
  (sent 0 :type (unsigned-byte 32))       ; payload bytes written of it
  (open 0 :type (unsigned-byte 32)))      ; 1: the last write packet left the bus for a repeated start

(defmacro ti2c-r (c off) `(dev-reg ,c ,off))

(defun ti2c-noack (c)
  (declare (type tegra-i2c c))
  (setf (ti2c-r c #x1C) (logior (logand (ti2c-r c #x1C) (lognot #xF)) 1))
  (setf (ti2c-r c #x68) (logior (ti2c-r c #x68) #x8))
  nil)

(defun ti2c-normal (c)
  "normal mode's transfer, as CNFG and CMD_ADDR0 set it"
  (declare (type tegra-i2c c))
  (let* ((cnfg (ti2c-r c #x00)) (n (+ (ldb (byte 3 1) cnfg) 1)) (bus (ti2c-bus c))
         (a (ti2c-r c #x04)) (read (if (logbitp 6 cnfg) 1 0)))
    (setf (ti2c-r c #x1C) 0)
    (if (= (i2c-start bus (ldb (byte 7 1) a) read) 0)
        (ti2c-noack c)
        (if (= read 1)
            (let ((d1 0) (d2 0))
              (dotimes (k n)
                (let ((b (i2c-get bus)))
                  (if (< k 4) (setq d1 (logior d1 (ash b (* 8 k)))) (setq d2 (logior d2 (ash b (* 8 (- k 4))))))))
              (setf (ti2c-r c #x0C) d1 (ti2c-r c #x10) d2))
            (dotimes (k n)
              (let ((b (if (< k 4) (ldb (byte 8 (* 8 k)) (ti2c-r c #x0C)) (ldb (byte 8 (* 8 (- k 4))) (ti2c-r c #x10)))))
                (when (= (i2c-put bus b) 0) (ti2c-noack c))))))
    (i2c-stop bus)
    (setf (ti2c-r c #x00) (logand (ti2c-r c #x00) (lognot #x200))))
  nil)

(defun ti2c-rx-push (c w)
  (declare (type tegra-i2c c) (type u32 w))
  (when (< (ti2c-rxn c) 8)
    (setf (aref (ti2c-rx c) (mod (+ (ti2c-rxr c) (ti2c-rxn c)) 8)) w (ti2c-rxn c) (+ (ti2c-rxn c) 1)))
  nil)

(defun ti2c-packet-done (c size)
  (declare (type tegra-i2c c) (type u32 size))
  (setf (ti2c-r c #x58) (logior (ash (ldb (byte 12 0) (- size 1)) 4) (ash 1 24))
        (ti2c-r c #x68) (logior (ti2c-r c #x68) #xC0)
        (ti2c-stage c) 0 (ti2c-sent c) 0)
  nil)

(defun ti2c-packet-read (c)
  "a read packet: its bytes to the RX FIFO"
  (declare (type tegra-i2c c))
  (let* ((bus (ti2c-bus c)) (size (+ (ldb (byte 12 0) (aref (ti2c-hdr c) 1)) 1))
         (h (aref (ti2c-hdr c) 2)))
    (if (= (i2c-start bus (ldb (byte 7 1) h) 1) 0)
        (ti2c-noack c)
        (let ((w 0) (k 0))
          (dotimes (i size)
            (setq w (logior w (ash (i2c-get bus) (* 8 k))) k (+ k 1))
            (when (= k 4) (ti2c-rx-push c w) (setq w 0 k 0)))
          (when (> k 0) (ti2c-rx-push c w))))
    (i2c-stop bus)
    (setf (ti2c-open c) 0)
    (ti2c-packet-done c size))
  nil)

(defun ti2c-tx (c w)
  "a word into the TX FIFO, in packet mode: a header word or payload"
  (declare (type tegra-i2c c) (type u32 w))
  (let ((bus (ti2c-bus c)))
    (if (< (ti2c-stage c) 3)
        (progn
          (setf (aref (ti2c-hdr c) (ti2c-stage c)) w (ti2c-stage c) (+ (ti2c-stage c) 1))
          (when (= (ti2c-stage c) 3)
            (let ((h (aref (ti2c-hdr c) 2)))
              (if (logbitp 19 h)
                  (ti2c-packet-read c)
                  (when (= (i2c-start bus (ldb (byte 7 1) h) 0) 0) (ti2c-noack c))))))
        (let ((size (+ (ldb (byte 12 0) (aref (ti2c-hdr c) 1)) 1)))
          (dotimes (k 4)
            (when (< (ti2c-sent c) size)
              (when (= (i2c-put bus (ldb (byte 8 (* 8 k)) w)) 0) (ti2c-noack c))
              (setf (ti2c-sent c) (+ (ti2c-sent c) 1))))
          (when (>= (ti2c-sent c) size)
            (if (logbitp 16 (aref (ti2c-hdr c) 2))
                (setf (ti2c-open c) 1)
                (progn (i2c-stop bus) (setf (ti2c-open c) 0)))
            (ti2c-packet-done c size)))))
  nil)

(defun ti2c-read (c off)
  (declare (type tegra-i2c c) (type u32 off))
  (cond ((= off #x54)
         (if (= (ti2c-rxn c) 0)
             0
             (let ((w (aref (ti2c-rx c) (ti2c-rxr c))))
               (setf (ti2c-rxr c) (mod (+ (ti2c-rxr c) 1) 8) (ti2c-rxn c) (- (ti2c-rxn c) 1))
               w)))
        ((= off #x60) (logior (ti2c-rxn c) (ash 8 4)))
        ((= off #x8C) 0)                                 ; the load is done at once
        (t (dev-read c off))))

(defun ti2c-write (c off v mask)
  (declare (type tegra-i2c c) (type u32 off v mask))
  (cond ((= off #x00)
         (dev-store c off v mask)
         (cond ((logbitp 9 (ti2c-r c #x00)) (ti2c-normal c))
               ((logbitp 10 (ti2c-r c #x00)) nil)
               (t (setf (ti2c-stage c) 0 (ti2c-sent c) 0))))
        ((= off #x50) (when (logbitp 10 (ti2c-r c #x00)) (ti2c-tx c v)))
        ((= off #x5C) (when (logbitp 0 v) (setf (ti2c-rxn c) 0 (ti2c-rxr c) 0))
                      (when (logbitp 1 v) (setf (ti2c-stage c) 0 (ti2c-sent c) 0)))
        ((= off #x68) (dev-w1c c off v mask))
        ((= off #x8C)
         ;; a configuration load with the bus clear enabled clears the bus: nine clocks, done
         (when (and (logbitp 0 v) (logbitp 0 (ti2c-r c #x84)))
           (setf (ti2c-r c #x68) (logior (ti2c-r c #x68) #x800)
                 (ti2c-r c #x88) 1
                 (ti2c-r c #x84) (logand (ti2c-r c #x84) (lognot 1)))))
        ((or (= off #x1C) (= off #x58) (= off #x88)) nil)  ; read only
        (t (dev-store c off v mask)))
  nil)
