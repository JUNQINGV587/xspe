;;;; list.lisp - writing a PICA200 command list: the inverse of cmd.lisp's reader.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A list is written into *PICA-LIST* (words) in cmd.lisp's form: a
;;;; value, then its header (the register, the byte enable, the count of
;;;; extra values, consecutive or not), the extra values, padded to 8 bytes.
;;;;
;;;;   (pica-list-begin)
;;;;   (pica-list-put id value)                     ; one write, every byte
;;;;   (pica-list-head id value extra group)         ; then EXTRA (pica-list-more v) and (pica-list-align)
;;;;   (pica-list-finish request)                   ; the end: an IRQ request, 16-byte padded -> bytes
;;;;
;;;; The finish writes register IRQ_REQUEST (#x010) and pads the list to 16
;;;; bytes with writes of a register that does nothing, as libctru's
;;;; GPUCMD_Split does [LIBCTRU] *(unverified)*, with the caller's REQUEST
;;;; value: P3D is raised when a byte of it equals IRQ_COMPARE's (cmd.lisp),
;;;; and the caller knows the compare value it set (libctru's 0x12345678
;;;; *(unverified)*).

(in-package :isa.pica)

(defconstant +pica-list-max+ 65536)  ; words
(declaim (type (simple-array u32 (65536)) *pica-list*) (type u32 *pica-list-n* *pica-list-over*))
(defvar *pica-list* (make-array 65536 :element-type 'u32 :initial-element 0))
(defparameter *pica-list-n* 0)
(defparameter *pica-list-over* 0)    ; words that did not fit (the list is refused then)

(defun pica-list-begin ()
  (setq *pica-list-n* 0 *pica-list-over* 0)
  nil)

(defun pica-list-word-out (v)
  (declare (type u32 v))
  (if (< *pica-list-n* +pica-list-max+)
      (progn (setf (aref *pica-list* *pica-list-n*) v) (setq *pica-list-n* (+ *pica-list-n* 1)))
      (setq *pica-list-over* (+ *pica-list-over* 1)))
  nil)

(defun pica-list-head (id value extra group)
  "a command: VALUE to register ID, EXTRA more values to follow (PICA-LIST-MORE), to consecutive registers
   when GROUP is 1"
  (declare (type u32 id value extra group))
  (pica-list-word-out value)
  (pica-list-word-out (logior (ldb (byte 16 0) id) (ash 15 16) (ash (ldb (byte 8 0) extra) 20) (ash (logand group 1) 31)))
  nil)

(defun pica-list-more (v) (declare (type u32 v)) (pica-list-word-out v) nil)

(defun pica-list-align ()
  "the list padded to 8 bytes (after a command's extra values)"
  (when (= (logand *pica-list-n* 1) 1) (pica-list-word-out 0))
  nil)

(defun pica-list-put (id value)
  "VALUE to register ID"
  (declare (type u32 id value))
  (pica-list-head id value 0 0)
  nil)

(defun pica-list-finish (request)
  "the list's end: the interrupt REQUEST, then padding to 16 bytes -> the list's size in bytes, or 0 when
   it did not fit"
  (declare (type u32 request))
  (pica-list-put +r-irq-request+ request)
  (loop (when (= (logand *pica-list-n* 3) 0) (return))
        ;; register 0 is no register that acts (cmd.lisp: PICA-ACT): a write of it is padding
        (pica-list-put 0 0))
  (if (= *pica-list-over* 0) (* 4 *pica-list-n*) 0))
