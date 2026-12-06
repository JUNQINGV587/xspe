;;;; arm7.lisp - the HLE ARM7 on requests of its own: the sound commands' numbering by SDK build, power request 61h.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Only the static subset (docs/lisp.md): ctil evaluates it (nds_arm7, with
;;;; runarm7.lisp) and lowers it to C (lower_nds_arm7); both must print
;;;; tests/golden/nds_arm7.out. No card image: the direct boot starts the ARM9
;;;; at a loop of its own, and the requests go to the ARM7's side of the FIFO
;;;; (ARM7-SEND, arm7/hooks.lisp) as the ARM9's words would.
;;;;
;;;; - The sound driver's numbering (arm7/sound.lisp): an SDK 2.0 program of
;;;;   build 7531h sends the shared block's command as 1Ah (three short from
;;;;   2), one of build 7532h as 1Bh (two short) *(unverified)*. The list with
;;;;   that command alone is sent and run; the driver then knows the shared
;;;;   block and counts the list in its first word (1). Read the other way, the
;;;;   command is a free range and the count stays 0: Castlevania: Dawn of
;;;;   Sorrow (7532h) hung with its eight lists in flight.
;;;; - Power request 61h (arm7/pxi.lisp), the later SDKs' utility, as Spirit
;;;;   Tracks sends it (words 80184408h, 40400048h: 6110h, then 0001h, the
;;;;   power light steady): answered 0300E100h, as melonDS's melonHLE has it
;;;;   in a branch it does not take *(unverified)*. Unanswered, the game spun
;;;;   on its flag at frame 27.

(in-package :sys.nds)

(defconstant +t-org+ #x02000000)
(defconstant +t-list+ #x02080000)
(defconstant +t-shared+ #x02090000)

(defun t-hex (name v digits)
  (declare (type u32 v digits))
  (host-write-string name)
  (host-write-string " ")
  (host-write-hex v digits)
  (host-newline)
  nil)

(defun t-shared-block (build raw)
  "boot as an SDK 2.0 program of BUILD, send a list of the one command RAW (the shared block), run it"
  (declare (type u32 build raw))
  (setq *sdk-version* (logior #x02000000 build))
  (sound-reset)
  (dotimes (i 8) (bus-write 32 (+ +t-shared+ (* 4 i)) 0))
  (bus-write 32 +t-list+ 0)
  (bus-write 32 (+ +t-list+ 4) raw)
  (bus-write 32 (+ +t-list+ 8) +t-shared+)
  (dotimes (i 3) (bus-write 32 (+ +t-list+ 12 (* 4 i)) 0))
  (arm7-send (logior 7 (wrap 32 (ash +t-list+ 6))))
  (arm7-send 7)
  (host-write-string "build ")
  (host-write-hex build 4)
  (host-write-string ", command ")
  (host-write-hex raw 2)
  (host-write-string ": library version ")
  (host-write-udec *snd-version*)
  (host-write-string ", lists counted ")
  (host-write-udec (bus-read 32 +t-shared+))
  (host-newline)
  nil)

(define-entry main "main" ()
  (setq *fmt-verbose* 0)
  (board-power-on)
  (bus-write 32 +t-org+ #xEAFFFFFE)         ; b .
  (setq *arm9-entry* +t-org+)
  (board-boot)
  (t-shared-block #x7531 #x1A)
  (t-shared-block #x7532 #x1B)
  (t-shared-block #x7533 #x1B)
  ;; power request 61h
  (let ((before *ipc-replied*))
    (declare (type u64 before))
    (arm7-send #x80184408)
    (arm7-send #x40400048)
    (host-write-string "power 61h: answers ")
    (host-write-udec (- *ipc-replied* before))
    (host-newline)
    (when (> *ipc-replied* before)
      (t-hex "answer" (aref *ipc-recv* (logand (+ *ipc-at* *ipc-count* -1) 63)) 8)))
  0)
