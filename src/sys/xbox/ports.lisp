;;;; ports.lisp - the Xbox's I/O ports: what IN and OUT reach (src/isa/i386's port space).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The IA-32 guest's IN and OUT call I386-PORT-IN and I386-PORT-OUT
;;;; (src/isa/i386/state.lisp), defined again here over the retail Xbox's
;;;; I/O map ([XBOXDEVWIKI] "Memory", the I/O port map):
;;;;
;;;;   8000h-80FFh  the MCPX's ACPI block ("LPC PM"); its GPIO registers are
;;;;                at C0h, 26 of them ([XEMU] hw/xbox/acpi_xbox.c): 80C0h ..
;;;;                80D9h, bytes that keep what is written (D3D writes 80C0h,
;;;;                its interrupt routine reads it). XEMU's read of register
;;;;                0 gives a field bit (5) that changes at each read, marked
;;;;                as a guess there ("field pin from tv encoder?"): not
;;;;                described, the register reads what was written.
;;;;
;;;; Not described yet, so refused by name (the first access said at log 1,
;;;; each at log 2; reads give 0, writes are dropped): the rest of the ACPI
;;;; block, the SMBus at C000h (the SMC, the video encoder, the EEPROM, the
;;;; temperature sensor: the kernel's HalReadSMBusValue answers for them),
;;;; the PCI configuration ports CF8h and CFCh (HalReadWritePCISpace), and
;;;; every other port. Mafia reaches only 80C0h.

(in-package :sys.xbox)

(defconstant +gpio-port+ #x80C0)
(defconstant +gpio-count+ 26)

(declaim (type (simple-array u8 (26)) *gpio*)
         (type u64 *gpio-reads* *gpio-writes* *port-refused*))
(defparameter *gpio* (make-array 26 :element-type 'u8 :initial-element 0))
(defparameter *gpio-reads* 0)
(defparameter *gpio-writes* 0)
(defparameter *port-refused* 0)

(defun ports-reset ()
  (dotimes (i +gpio-count+) (setf (aref *gpio* i) 0))
  (setq *gpio-reads* 0 *gpio-writes* 0 *port-refused* 0)
  nil)

(defun port-gpio-p (port w)
  "the access of W bits at PORT is within the GPIO registers"
  (declare (type u32 port) (type u8 w))
  (and (>= port +gpio-port+) (<= (+ port (floor w 8)) (+ +gpio-port+ +gpio-count+))))

(defun port-refuse (port w write)
  (declare (type u32 port) (type u8 w write))
  (setq *port-refused* (+ *port-refused* 1))
  (when (or (= *port-refused* 1) (>= *fmt-verbose* 2))
    (if (= write 1) (say-on 1 "port: OUT") (say-on 1 "port: IN"))
    (say 1 " at " (hex port 4) " (" (udec w) " bits) reaches no port described: reads give 0, writes are dropped;"
         " the instruction at " (hex (i386-eip (cpu)) 8) ", thread " (udec *cur*)))
  nil)

(defun port-read (port w)
  "W bits at PORT"
  (declare (type u32 port) (type u8 w))
  (if (port-gpio-p port w)
      (let ((v 0))
        (declare (type u32 v))
        (setq *gpio-reads* (+ *gpio-reads* 1))
        (dotimes (i (floor w 8)) (setq v (logior v (ash (aref *gpio* (+ (- port +gpio-port+) i)) (* 8 i)))))
        v)
      (progn (port-refuse port w 0) 0)))

(defun port-write (port w v)
  "W bits V at PORT"
  (declare (type u32 port v) (type u8 w))
  (if (port-gpio-p port w)
      (progn (setq *gpio-writes* (+ *gpio-writes* 1))
             (dotimes (i (floor w 8))
               (setf (aref *gpio* (+ (- port +gpio-port+) i)) (ldb (byte 8 (* 8 i)) v))))
      (port-refuse port w 1))
  nil)

(defun ports-say-summary ()
  (unless (= (+ *gpio-reads* *gpio-writes* *port-refused*) 0)
    (say 0 "run: ports: GPIO reads " (udec *gpio-reads*) ", writes " (udec *gpio-writes*) "; refusals "
         (udec *port-refused*)))
  nil)

;; the guest's IN and OUT (src/isa/i386/state.lisp)
(defun isa.i386:i386-port-in (c w port)
  (declare (type i386 c) (type u8 w) (type u32 port) (ignorable c))
  (port-read port w))
(defun isa.i386:i386-port-out (c w port v)
  (declare (type i386 c) (type u8 w) (type u32 port v) (ignorable c))
  (port-write port w v))
