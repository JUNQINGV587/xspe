;;;; bios.lisp - the HLE BIOS's functions on hand-made calls: the memory card sector functions and their status.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each case sets the argument registers, calls the function of the B
;;;; table as the trap does (CALL-B), and prints the result in v0, the
;;;; events the call raised (delivered at the next interrupt) and what
;;;; B(5Ch) _card_status answers next. The values are those of [PSXSPX]
;;;; "BIOS Memory Card Functions": B(4Eh) _card_write and B(4Fh) _card_read
;;;; return 1 when the transfer starts and 0 only for an invalid sector (400h
;;;; is taken); without a card the transfer ends in a timeout, EvSpTIMOUT
;;;; (100h) of the classes F4000001h (SwCARD) and F0000011h (HwCARD), status
;;;; 11h; a card answers sector 400h with its end byte FFh=BadSector ("Memory
;;;; Card Read/Write Commands"), EvSpERROR (8000h), status 21h.


(in-package :sys.ps1.bios)

(defvar *fails* 0)

(defun want (what got expected)
  (format t "~60A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun b-call (n a0 a1 a2)
  "B(N) with A0..A2, the events raised before it dropped -> v0"
  (setq *async-n* 0)
  (set-reg r-a0 a0) (set-reg r-a1 a1) (set-reg r-a2 a2) (set-reg r-ra #x80001234)
  (call-b n)
  (reg r-v0))

(defun want-events (what pairs)
  "the events the last call raised, as PAIRS of class and spec"
  (want (format nil "~A: events raised" what) *async-n* (length pairs))
  (loop for p in pairs for i from 0
        do (want (format nil "~A: event ~D class" what i) (aref *async* (* 2 i)) (first p))
           (want (format nil "~A: event ~D spec" what i) (aref *async* (+ 1 (* 2 i))) (second p))))

(defun bios-main ()
  (ps1-reset)
  (setf (aref *card-on* 0) 0 (aref *card-on* 1) 0)
  ;; no card in slot 1: the write starts, and ends in a timeout
  (want "no card: B(4Eh)(00h, 3Fh, buf) returns" (b-call #x4E 0 #x3F #x80010000) 1)
  (want "no card: back at ra" (mips-pc *cpu*) #x80001234)
  (want-events "no card" '((#xF4000001 #x100) (#xF0000011 #x100)))
  (want "no card: B(5Ch)(0) _card_status" (b-call #x5C 0 0 0) #x11)
  (want "no card: B(5Dh)(0) _card_wait" (b-call #x5D 0 0 0) #x11)
  (want "no card: B(4Fh)(00h, 0, buf) returns" (b-call #x4F 0 0 #x80010000) 1)
  ;; an invalid sector: refused, nothing raised
  (want "sector 401h: B(4Eh) returns" (b-call #x4E 0 #x401 #x80010000) 0)
  (want-events "sector 401h" nil)
  (want "sector FFFFFFFFh: B(4Fh) returns" (b-call #x4F 0 #xFFFFFFFF #x80010000) 0)
  ;; a card in slot 2: a frame read, status ready; sector 400h, taken, ends in an error
  (setf (aref *card-on* 1) 1)
  (dotimes (i 128) (setf (aref *card-data* (+ card-bytes (* 3 128) i)) (logand (+ i #x40) #xFF)))
  (want "card: B(4Fh)(10h, 3, buf) returns" (b-call #x4F #x10 3 #x80010000) 1)
  (want "card: the frame's byte 5 in buf" (rd8 #x80010005) #x45)
  (want-events "card" '((#xF4000001 #x4) (#xF0000011 #x4)))
  (want "card: B(5Ch)(1) _card_status" (b-call #x5C 1 0 0) 1)
  (want "card, sector 400h: B(4Eh)(10h, 400h, buf) returns" (b-call #x4E #x10 #x400 #x80010000) 1)
  (want-events "card, sector 400h" '((#xF4000001 #x8000) (#xF0000011 #x8000)))
  (want "card, sector 400h: B(5Ch)(1) _card_status" (b-call #x5C 1 0 0) #x21)
  (want "slot 1 still: B(5Ch)(0) _card_status" (b-call #x5C 0 0 0) #x11)
  (format t "~D wrong~%" *fails*)
  nil)

(bios-main)
