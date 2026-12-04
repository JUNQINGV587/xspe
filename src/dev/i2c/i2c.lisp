;;;; i2c.lisp - an I2C bus of register-addressed slaves: start, address, register pointer, data, stop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The I2C-bus spec (NXP UM10204, *unverified*), 3.1: a transfer is a START, the slave's 7-bit address and the
;;;; direction bit, the bytes each acknowledged, and a STOP; a repeated START
;;;; begins the next transfer without a STOP. A slave that does not answer
;;;; its address leaves the bus high: no acknowledge.
;;;;
;;;; The slaves of this bus are register-addressed, as nearly every I2C
;;;; peripheral is (the baseline slave): the first byte a write transfer
;;;; sends sets the register pointer, the next bytes are written from the
;;;; pointer on and a read transfer reads from it, the pointer advancing
;;;; after each byte. A part (a PMIC, a charger, a fuel gauge) is a kind of
;;;; this slave: its reset values, its registers of 16 bits, its registers
;;;; that do something when written (the files named for each part). Each
;;;; slave has 512 bytes of registers: 256 of 8 bits, or 256 of 16 bits.
;;;;
;;;; The bus is what a controller drives: I2C-START answers whether a slave
;;;; acknowledged its address, I2C-PUT and I2C-GET move one byte. Time on
;;;; the bus (100 or 400 kHz) is the controller's to describe.

(in-package :dev.i2c)

(defconstant +i2c-slaves+ 8)

;; the parts: which baseline slave a slave is a kind of
(defconstant +i2c-generic+ 0)            ; 8-bit registers, nothing else
(defconstant +max77620+ 1)               ; MAX77620: the PMIC
(defconstant +max77620-rtc+ 2)           ; its real-time clock, at an address of its own
(defconstant +max77621+ 3)               ; MAX77621: a CPU or GPU regulator
(defconstant +bq24193+ 4)                ; BQ24193: the charger
(defconstant +max17050+ 5)               ; MAX17050: the fuel gauge: 16-bit registers
(defconstant +tmp451+ 6)                 ; TMP451: the temperature sensor

(defstruct (i2c-bus (:conc-name i2c-))
  (addr (make-array +i2c-slaves+ :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (8)))           ; 7-bit address, 0 where no slave
  (kind (make-array +i2c-slaves+ :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (8)))
  (mem (make-array (* +i2c-slaves+ 512) :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (4096)))        ; each slave's registers
  (ptr (make-array +i2c-slaves+ :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (8)))           ; its register pointer
  (half (make-array +i2c-slaves+ :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (8)))           ; a 16-bit register's next byte: 0 low, 1 high
  (cur #xFF :type (unsigned-byte 8))                     ; the slave of the transfer, #xFF none
  (dir 0 :type (unsigned-byte 8))                        ; 0 write, 1 read
  (first 0 :type (unsigned-byte 8)))                     ; 1 while the next byte written is the pointer

(defun i2c-wide-p (kind)
  "a part whose registers are 16 bits, low byte first on the bus"
  (declare (type u32 kind))
  (= kind +max17050+))

(defmacro i2c-reg8 (bus i reg)
  "8-bit register REG of slave I (a place)"
  `(aref (i2c-mem ,bus) (+ (* ,i 512) ,reg)))

(defun i2c-reg16 (bus i reg)
  (declare (type i2c-bus bus) (type u32 i reg))
  (logior (aref (i2c-mem bus) (+ (* i 512) (* 2 reg))) (ash (aref (i2c-mem bus) (+ (* i 512) (* 2 reg) 1)) 8)))

(defun i2c-set-reg16 (bus i reg v)
  (declare (type i2c-bus bus) (type u32 i reg v))
  (setf (aref (i2c-mem bus) (+ (* i 512) (* 2 reg))) (ldb (byte 8 0) v)
        (aref (i2c-mem bus) (+ (* i 512) (* 2 reg) 1)) (ldb (byte 8 8) v))
  nil)

(defun i2c-find (bus addr)
  "the slave answering 7-bit ADDR, or #xFF"
  (declare (type i2c-bus bus) (type u32 addr))
  (let ((r #xFF))
    (dotimes (i +i2c-slaves+)
      (when (and (= r #xFF) (/= addr 0) (= (aref (i2c-addr bus) i) addr)) (setq r i)))
    r))

(defun i2c-attach (bus addr kind)
  "a slave of KIND at 7-bit ADDR on BUS, at its reset values -> its index, #xFF when the bus is full"
  (declare (type i2c-bus bus) (type u32 addr kind))
  (let ((r #xFF))
    (dotimes (i +i2c-slaves+)
      (when (and (= r #xFF) (= (aref (i2c-addr bus) i) 0)) (setq r i)))
    (when (/= r #xFF)
      (setf (aref (i2c-addr bus) r) addr (aref (i2c-kind bus) r) kind
            (aref (i2c-ptr bus) r) 0 (aref (i2c-half bus) r) 0)
      (dotimes (k 512) (setf (aref (i2c-mem bus) (+ (* r 512) k)) 0))
      (cond ((= kind +max77620+) (max77620-reset bus r))
            ((= kind +max77620-rtc+) (max77620-rtc-reset bus r))
            ((= kind +max77621+) (max77621-reset bus r))
            ((= kind +bq24193+) (bq24193-reset bus r))
            ((= kind +max17050+) (max17050-reset bus r))
            ((= kind +tmp451+) (tmp451-reset bus r))))
    r))

(defun i2c-start (bus addr read)
  "a START (or repeated START) and the address byte: 7-bit ADDR, READ 1 for a read -> 1 when a slave acknowledged"
  (declare (type i2c-bus bus) (type u32 addr read))
  (let ((i (i2c-find bus addr)))
    (setf (i2c-cur bus) i (i2c-dir bus) read (i2c-first bus) (if (= read 0) 1 0))
    (when (/= i #xFF) (setf (aref (i2c-half bus) i) 0))
    (if (= i #xFF) 0 1)))

(defun i2c-put (bus b)
  "a byte written to the slave of the transfer -> 1 when acknowledged"
  (declare (type i2c-bus bus) (type u32 b))
  (let ((i (i2c-cur bus)))
    (cond ((or (= i #xFF) (= (i2c-dir bus) 1)) 0)
          ((= (i2c-first bus) 1)
           (setf (aref (i2c-ptr bus) i) (ldb (byte 8 0) b) (i2c-first bus) 0 (aref (i2c-half bus) i) 0)
           1)
          (t (let ((kind (aref (i2c-kind bus) i)) (reg (aref (i2c-ptr bus) i)))
               (if (i2c-wide-p kind)
                   (if (= (aref (i2c-half bus) i) 0)
                       (setf (aref (i2c-mem bus) (+ (* i 512) (* 2 reg))) (ldb (byte 8 0) b)
                             (aref (i2c-half bus) i) 1)
                       (progn
                         (setf (aref (i2c-mem bus) (+ (* i 512) (* 2 reg) 1)) (ldb (byte 8 0) b)
                               (aref (i2c-half bus) i) 0)
                         (i2c-slave-written bus i kind reg)
                         (setf (aref (i2c-ptr bus) i) (ldb (byte 8 0) (+ reg 1)))))
                   (progn
                     (setf (i2c-reg8 bus i reg) (ldb (byte 8 0) b))
                     (i2c-slave-written bus i kind reg)
                     (setf (aref (i2c-ptr bus) i) (ldb (byte 8 0) (+ reg 1)))))
               1)))))

(defun i2c-get (bus)
  "a byte read from the slave of the transfer (#xFF, the bus left high, when there is none)"
  (declare (type i2c-bus bus))
  (let ((i (i2c-cur bus)))
    (if (or (= i #xFF) (= (i2c-dir bus) 0))
        #xFF
        (let ((kind (aref (i2c-kind bus) i)) (reg (aref (i2c-ptr bus) i)))
          (if (i2c-wide-p kind)
              (let ((b (aref (i2c-mem bus) (+ (* i 512) (* 2 reg) (aref (i2c-half bus) i)))))
                (if (= (aref (i2c-half bus) i) 0)
                    (setf (aref (i2c-half bus) i) 1)
                    (setf (aref (i2c-half bus) i) 0 (aref (i2c-ptr bus) i) (ldb (byte 8 0) (+ reg 1))))
                b)
              (let ((b (i2c-reg8 bus i reg)))
                (setf (aref (i2c-ptr bus) i) (ldb (byte 8 0) (+ reg 1)))
                b))))))

(defun i2c-stop (bus)
  (declare (type i2c-bus bus))
  (setf (i2c-cur bus) #xFF)
  nil)

(defun i2c-slave-written (bus i kind reg)
  "register REG of slave I, of KIND, was written: what the part does then"
  (declare (type i2c-bus bus) (type u32 i kind reg))
  (when (= kind +max77620-rtc+) (max77620-rtc-written bus i reg))
  nil)
