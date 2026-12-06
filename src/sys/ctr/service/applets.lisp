;;;; applets.lisp - the library applets the kit plays: the software keyboard and the Mii selector.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game starts one through APT (apt.lisp) to ask the player; with no box
;;;; over the game to ask in, each answers at once, in the player's place.
;;;; After ScarletNX's src/3ds/services/swkbd.c and mii_selector.c [SCARLETNX],
;;;; ports of Azahar's core/hle/applets/swkbd and mii_selector [AZAHAR]
;;;; (unverified on a console).
;;;;
;;;; The software keyboard (401h, 201h): StartLibraryApplet gives its
;;;; configuration (400h bytes: libctru's SwkbdState) and the memory block
;;;; its text goes in. It answers the game's own initial text, else the
;;;; console's user name (cfg's, "xspe"), cut to the game's length, with the
;;;; rightmost button (OK); a text that breaks the configuration's input rule
;;;; or a filter (digits, @, %, \) is answered with Cancel where the keyboard
;;;; has one. The configuration comes back as the parameter of the applet's
;;;; exit (WakeupByExit, 10): the button's result at 138h, the text's offset
;;;; (0) at 144h and length at 148h; the text, NUL-terminated, at the block's
;;;; start. A game that checks the text itself (the callback filter, 20h)
;;;; first gets it as a Message (5), and answers with its verdict at 14Ch:
;;;; OK takes the text, Close ends with BannedInput (30), Continue with
;;;; Cancel (or BannedInput with no Cancel). WakeupByCancel (12) closes it.
;;;;
;;;; The Mii selector (402h, 202h): StartLibraryApplet gives its
;;;; configuration (104h bytes); it answers at once with a Mii of the
;;;; console's database, the kit's own (ScarletNX's Baguette, made of its
;;;; fields: no console's), its author the console's user name: the result
;;;; (84h bytes, its words big-endian) not cancelled, no Guest Mii, the Mii
;;;; with its CRC-16 (XMODEM) at 6Ah.

(in-package :sys.ctr.hle)

(declaim (type u32 *swkbd-config* *swkbd-text* *swkbd-buf* *mii-result*))
(defparameter *swkbd-config* 0)       ; the configuration (400h bytes of the staging area)
(defparameter *swkbd-text* 0)         ; the text block while the keyboard runs, 0 when closed
(defparameter *swkbd-buf* 0)          ; the answer's text being made (1000h bytes)
(defparameter *mii-result* 0)         ; the Mii selector's result (84h bytes)

(defun applets-reset ()
  (when (= *swkbd-config* 0)
    (setq *swkbd-config* (stage-alloc #x400) *swkbd-buf* (stage-alloc #x1004) *mii-result* (stage-alloc #x84)))
  (setq *swkbd-text* 0)
  nil)

;;; ---- the software keyboard -----------------------------------------------------------------------

(defun swkbd-cfg32 (off) (declare (type u32 off)) (rd32 (+ *swkbd-config* off)))
(defun swkbd-cfg16 (off) (declare (type u32 off)) (rd16 (+ *swkbd-config* off)))

(defun swkbd-most ()
  "the most units the keyboard answers: the game's max_text_length (0: FDE8h, libctru's), what the block holds
   ahead of a terminator, 2047"
  (let ((most (swkbd-cfg16 #x20)) (units (floor (ob *swkbd-text*) 2)))
    (declare (type u32 most units))
    (when (= most 0) (setq most #xFDE8))
    (min most (if (> units 0) (- units 1) 0) 2047)))

(defun swkbd-initial (most)
  "the game's initial text into *SWKBD-BUF*, up to MOST units -> its units, 0 for none"
  (declare (type u32 most))
  (let ((off (swkbd-cfg32 #x120)) (size (ob *swkbd-text*)) (n 0) (go t))
    (declare (type u32 off size n))
    (unless (or (= off #xFFFFFFFF) (>= off size))
      (let ((va (+ (block-va *swkbd-text*) off)) (units (floor (- size off) 2)))
        (declare (type u32 va units))
        (loop while (and go (< n units) (< n most))
              do (let ((u (rd16 (+ va (* 2 n)))))
                   (if (= u 0) (setq go nil) (progn (wr16 (+ *swkbd-buf* (* 2 n)) u) (setq n (+ n 1))))))))
    n))

(defun swkbd-broken (n most)
  "why the N units of *SWKBD-BUF* break the configuration's input rule or a filter, said; 0 when they break none"
  (declare (type u32 n most))
  (let ((rule (swkbd-cfg32 8)) (filters (swkbd-cfg32 #x18)) (most-digits (swkbd-cfg16 #x24))
        (digits 0) (at 0) (percent 0) (backslash 0) (blank 1))
    (declare (type u32 rule filters most-digits digits at percent backslash blank))
    (dotimes (i n)
      (let ((u (rd16 (+ *swkbd-buf* (* 2 i)))))
        (declare (type u32 u))
        (when (and (>= u 48) (<= u 57)) (setq digits (+ digits 1)))
        (when (= u 64) (setq at (+ at 1)))
        (when (= u 37) (setq percent (+ percent 1)))
        (when (= u 92) (setq backslash (+ backslash 1)))
        (unless (or (= u 32) (= u #x3000) (and (>= u 9) (<= u 13))) (setq blank 0))))
    (cond ((and (logbitp 0 filters) (> digits most-digits))
           (say 1 "ctr: swkbd: the text has " (udec digits) " digits, the game takes " (udec most-digits) " at most") 1)
          ((and (logbitp 1 filters) (> at 0)) (say 1 "ctr: swkbd: the text has an @, which the game refuses") 1)
          ((and (logbitp 2 filters) (> percent 0)) (say 1 "ctr: swkbd: the text has a %, which the game refuses") 1)
          ((and (logbitp 3 filters) (> backslash 0)) (say 1 "ctr: swkbd: the text has a \\, which the game refuses") 1)
          ((and (= rule 4) (/= n most))
           (say 1 "ctr: swkbd: the text is " (udec n) " characters, the game asks for exactly " (udec most)) 1)
          ((and (or (= rule 1) (= rule 2)) (= n 0)) (say 1 "ctr: swkbd: the text is empty, which the game refuses") 1)
          ((and (or (= rule 3) (= rule 2)) (> n 0) (= blank 1))
           (say 1 "ctr: swkbd: the text is only spaces, which the game refuses") 1)
          (t 0))))

(defun swkbd-ok-result (buttons)
  "the rightmost button's result, which submits the text: none (FFFFFFFFh) with no button"
  (declare (type u32 buttons))
  (cond ((= buttons 3) #xFFFFFFFF) ((= buttons 0) 0) (t (- (* buttons 3) 1))))

(defun swkbd-cancel-result (buttons)
  "Cancel's result, the leftmost button; #xFFFFFFFF when the keyboard has no Cancel"
  (declare (type u32 buttons))
  (case buttons (1 1) (2 3) (t #xFFFFFFFF)))

(defun swkbd-put (n result)
  "the answer: RESULT, the text's place and its N units (of *SWKBD-BUF*) in the configuration, the text and its
   terminator at the block's start"
  (declare (type u32 n result))
  (wr32 (+ *swkbd-config* #x138) result)
  (wr32 (+ *swkbd-config* #x144) 0)
  (wr16 (+ *swkbd-config* #x148) n)
  (let ((va (block-va *swkbd-text*)))
    (declare (type u32 va))
    (unless (= n 0) (guest-move va *swkbd-buf* (* 2 n)))
    (wr16 (+ va (* 2 n)) 0))
  nil)

(defun swkbd-finish ()
  "the keyboard closes: the application wakes with the configuration as it is now"
  (let ((applet *apt-library*))
    (declare (type u32 applet))
    (unless (= *swkbd-text* 0) (obj-unref *swkbd-text*))
    (setq *swkbd-text* 0)
    (apt-library-closed)
    (apt-send applet +apt-wakeup-by-exit+ 0 *swkbd-config* #x400))
  nil)

(defun swkbd-answer ()
  "the answer in the player's place: the game's text, else the user name, with OK or Cancel"
  (let* ((most (swkbd-most)) (n (swkbd-initial most)) (buttons (swkbd-cfg32 4)))
    (declare (type u32 most n buttons))
    (if (> n 0)
        (say 1 "ctr: swkbd: the keyboard answers the game's own text (" (udec n) " characters), as no box asks the player")
        (progn (setq n (min most (put-literal-16 *swkbd-buf*)))
               (say 1 "ctr: swkbd: the keyboard answers the console's user name (" (udec n)
                    " characters), as no box asks the player")))
    (if (and (= (swkbd-broken n most) 1) (/= (swkbd-cancel-result buttons) #xFFFFFFFF))
        (progn (say 1 "ctr: swkbd: so the keyboard is cancelled") (swkbd-put 0 (swkbd-cancel-result buttons)))
        (swkbd-put n (swkbd-ok-result buttons))))
  nil)

(defun swkbd-start (src size o)
  "StartLibraryApplet of the keyboard: the configuration (SIZE bytes at SRC) and the text block O -> the result"
  (declare (type u32 src size o))
  (let ((buttons (if (>= size 8) (rd32 (+ src 4)) 0)) (rule (if (>= size 12) (rd32 (+ src 8)) 0)))
    (declare (type u32 buttons rule))
    (if (or (/= size #x400) (= o 0) (/= (okind o) +o-block+) (> buttons 3) (> rule 4))
        (progn (say 0 "ctr: swkbd: the keyboard started with a configuration of " (hex size 3) " bytes, buttons "
                    (udec buttons) ", input rule " (udec rule) ", a block " (udec (if (and (/= o 0) (= (okind o) +o-block+)) 1 0))
                    ": it takes 400h bytes, buttons 0 to 3, rules 0 to 4 and a memory block (1): refused")
               +r-invalid-combination+)
        (progn
          (guest-move *swkbd-config* src #x400)
          (obj-ref o)
          (setq *swkbd-text* o)
          (swkbd-answer)
          ;; a game that checks the text itself gets it first, as the console's keyboard sends it at OK
          (if (and (logbitp 5 (swkbd-cfg32 #x18)) (= (swkbd-cfg32 #x138) (swkbd-ok-result buttons)))
              (apt-send *apt-library* +apt-message+ 0 *swkbd-config* #x400)
              (swkbd-finish))
          +ok+))))

(defun swkbd-parameter (signal src size o)
  "SendParameter to the keyboard: a Message with the game's verdict on the text, or a cancel -> the result"
  (declare (type u32 signal src size o) (ignore o))
  (cond ((and (= signal +apt-message+) (= size #x400) (/= *swkbd-text* 0))
         (guest-move *swkbd-config* src #x400)
         (let ((check (swkbd-cfg32 #x14C)) (buttons (swkbd-cfg32 4)))
           (declare (type u32 check buttons))
           (cond ((= check 0) (swkbd-finish) +ok+)
                 ((or (= check 1) (= check 2))
                  ;; Continue would ask again: with no box, Cancel where the keyboard has one, else BannedInput
                  (let ((r (if (and (= check 2) (/= (swkbd-cancel-result buttons) #xFFFFFFFF))
                               (swkbd-cancel-result buttons) 30)))
                    (declare (type u32 r))
                    (say 1 "ctr: swkbd: the game's own check refuses the text: the keyboard closes with " (udec r))
                    (swkbd-put 0 r)
                    (swkbd-finish)
                    +ok+))
                 (t (say 0 "ctr: swkbd: the game's own check answers " (udec check)
                         ", not OK (0), Close (1) or Continue (2): refused")
                    +r-invalid-state+))))
        ((and (= signal +apt-wakeup-by-cancel+) (/= *swkbd-text* 0)) (swkbd-finish) +ok+)
        (t (say 0 "ctr: swkbd: the keyboard takes no signal " (udec signal) " with " (hex size 3)
                " bytes (a Message with its 400h-byte configuration, or a cancel while it runs): refused")
           +r-invalid-state+)))

;;; ---- the Mii selector ----------------------------------------------------------------------------

;; Baguette's fields, in the order of 3dbrew's Mii page (face, skin, wrinkles, makeup; hair; eyes; eyebrows; nose;
;; mouth; mustache and beard; glasses; mole; height, width; sex, favourite colour, favourite), and where each goes:
;; its first bit from the Mii's first byte and its bits [SCARLETNX src/3ds/services/mii_selector.c]
(declaim (type (simple-array u32 (47)) *mii-values* *mii-bits* *mii-widths*))
(defparameter *mii-values*
  (make-array 47 :element-type 'u32
                 :initial-contents '(0 0 0 0 112 2 0 28 2 4 3 4 2 12 1 2 4 3 6 2 10 1 4 9 22 2 4 3 13 0 0 2 4 10 0 0 4
                                     10 0 4 2 20 50 64 1 0 1)))
(defparameter *mii-bits*
  (make-array 47 :element-type 'u32
                 :initial-contents '(#x181 #x185 #x188 #x18c #x190 #x198 #x19b #x1a0 #x1a6 #x1a9 #x1ad #x1b0 #x1b5 #x1b9
                                     #x1c0 #x1c5 #x1c8 #x1cc #x1d0 #x1d5 #x1d9 #x1e0 #x1e5 #x1e9 #x1f0 #x1f6 #x1f9 #x1fd
                                     #x200 #x205 #x210 #x213 #x216 #x21a #x220 #x224 #x227 #x22b #x230 #x231 #x235 #x23a
                                     #x170 #x178 #x0c0 #x0ca #x0ce)))
(defparameter *mii-widths*
  (make-array 47 :element-type 'u32
                 :initial-contents '(4 3 4 4 8 3 1 6 3 4 3 5 4 5 5 3 4 3 5 4 5 5 4 5 6 3 4 3 5 3 3 3 4 5 4 3 4 5 1 4 5 5
                                     8 8 1 4 1)))

(defun mii-crc16 (ea n)
  "CRC-16/XMODEM of the N bytes at EA (polynomial 1021h, from 0), the Mii's checksum"
  (declare (type u32 ea n))
  (let ((crc 0))
    (declare (type u32 crc))
    (dotimes (i n)
      (setq crc (logxor crc (ash (rd8 (+ ea i)) 8)))
      (dotimes (j 8)
        (setq crc (logand (logxor (ash crc 1) (if (logbitp 15 crc) #x1021 0)) #xFFFF))))
    crc))

(defun mii-make (m)
  "the kit's Mii at M (5Ch bytes): version 3, made on a 3DS, Baguette, her author the console's user name"
  (declare (type u32 m))
  (host-mem-zero m #x5C)
  (wr8 m 3) (wr8 (+ m 3) #x30)
  ;; her system's ID, her Mii ID (big-endian), her maker's address: ScarletNX's
  (wr32 (+ m 4) #x41ABB381) (wr32 (+ m 8) #xD30CFEF9)
  (wr32 (+ m #xC) #x80F4D59F)
  (wr32 (+ m #x10) #xF1E80D26) (wr16 (+ m #x14) #xDF9D)
  ;; "Baguette"
  (wr16 (+ m #x1A) 66) (wr16 (+ m #x1C) 97) (wr16 (+ m #x1E) 103) (wr16 (+ m #x20) 117)
  (wr16 (+ m #x22) 101) (wr16 (+ m #x24) 116) (wr16 (+ m #x26) 116) (wr16 (+ m #x28) 101)
  (put-literal-16 (+ m #x48))
  (dotimes (f 47)
    (dotimes (b (aref *mii-widths* f))
      (when (logbitp b (aref *mii-values* f))
        (let ((at (+ (aref *mii-bits* f) b)))
          (declare (type u32 at))
          (wr8 (+ m (ash at -3)) (logior (rd8 (+ m (ash at -3))) (ash 1 (logand at 7))))))))
  nil)

(defun mii-selector-start (src size)
  "StartLibraryApplet of the Mii selector: its configuration (SIZE bytes at SRC) -> the result; it answers at
   once with the kit's Mii"
  (declare (type u32 src size))
  (if (/= size #x104)
      (progn (say 0 "ctr: mii selector: started with a configuration of " (hex size 3) " bytes: it takes 104h, refused")
             +r-invalid-combination+)
      (let ((r *mii-result*) (applet *apt-library*) (magic (rd32 (+ src #x100))))
        (declare (type u32 r applet magic))
        (unless (= magic #x13DE28CF)
          (say 1 "ctr: mii selector: the configuration's magic is " (hex magic 8) ", not 13DE28CF: the console's "
               "selector would list no Mii, this one answers with its own"))
        (host-mem-zero r #x84)
        (wr32 (+ r 8) #xFFFFFFFF)                      ; no Guest Mii
        (mii-make (+ r #xC))
        (let ((crc (mii-crc16 (+ r #xC) #x5E)))
          (declare (type u32 crc))
          (wr8 (+ r #x6A) (ash crc -8)) (wr8 (+ r #x6B) (logand crc #xFF)))
        (say 1 "ctr: mii selector: it answers with the kit's own Mii, Baguette, as no box asks the player")
        (apt-library-closed)
        (apt-send applet +apt-wakeup-by-exit+ 0 r #x84)
        +ok+)))
