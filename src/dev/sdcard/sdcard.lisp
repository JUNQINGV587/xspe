;;;; sdcard.lisp - an SD memory card (SDHC/SDXC, UHS-I): its commands, registers, states and blocks, from a host image file.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SD Physical Layer spec (*unverified*: from memory of it, checked
;;;; against what [HEKATE] bdk/storage/sd.c and sd_def.h send and expect): a card answers the commands a host
;;;; controller sends on its CMD line and moves data on its DAT lines. This
;;;; is the card alone; the controller (src/dev/sdhci) sends the commands,
;;;; collects the responses and moves the data to memory.
;;;;
;;;; The card's states (the SD Physical Layer spec 4.3): idle, ready, ident, stby, tran, data,
;;;; rcv, prg, dis; CMD0 returns to idle from any. Initialisation: CMD8
;;;; (voltage and check pattern, R7), CMD55 + ACMD41 until the OCR's busy
;;;; bit (31) is set (R3; CCS, bit 30, set: a block-addressed card; S18A,
;;;; bit 24, set when the host asked for 1.8 V with S18R), CMD11 to switch
;;;; to 1.8 V signalling, CMD2 (CID, R2), CMD3 (a new RCA, R6), then CMD9
;;;; (CSD), CMD7 (select: tran), ACMD6 (bus width), ACMD51 (SCR), CMD6
;;;; (switch function, 64 bytes), ACMD13 (SD status, 64 bytes), CMD19 (the
;;;; tuning block), CMD16, CMD17 and CMD18 (blocks of 512 bytes), CMD12,
;;;; CMD13, CMD23. A command the card does not have, or not in its state,
;;;; gets no response (the host's command timeout) and ILLEGAL_COMMAND
;;;; (bit 22) in the next status.
;;;;
;;;; R1's card status: OUT_OF_RANGE (31), WP_VIOLATION (26),
;;;; ILLEGAL_COMMAND (22), CURRENT_STATE (12:9), READY_FOR_DATA (8),
;;;; APP_CMD (5).
;;;;
;;;; The card's contents are a host file (an image of the card, sector 0
;;;; first), read on demand; past its end the card reads zeros up to the
;;;; capacity its CSD gives (whole 512 KiB units). Writes are refused: the
;;;; host interface has no file write yet (WP_VIOLATION in the status, said
;;;; once). The card's registers (CID, CSD, SCR, the SD status and the
;;;; switch status) hold the model's own values, set out below: a 3.0
;;;; card, UHS-I up to SDR104, speed class 10, UHS grade 1.
;;;;
;;;; Data the card sends is pulled by the controller block by block
;;;; (SD-DATA-READ: the next block to the controller's buffer in the flat
;;;; space): the card's data source is a register buffer of 8 or 64 bytes
;;;; or its blocks.

(in-package :dev.sdcard)

(defconstant +sd-idle+ 0)
(defconstant +sd-ready+ 1)
(defconstant +sd-ident+ 2)
(defconstant +sd-stby+ 3)
(defconstant +sd-tran+ 4)
(defconstant +sd-data+ 5)
(defconstant +sd-rcv+ 6)
(defconstant +sd-prg+ 7)
(defconstant +sd-dis+ 8)

;; what a command answers: the response the controller is to collect
(defconstant +sd-rsp-none+ 0)      ; no response: the controller times out
(defconstant +sd-rsp-48+ 1)        ; R1, R3, R6, R7: 32 bits in RESP word 0
(defconstant +sd-rsp-136+ 2)       ; R2: 128 bits (CID or CSD) in RESP words 0-3, word 0 the low

;; the data source of a data command
(defconstant +sd-src-none+ 0)
(defconstant +sd-src-buf+ 1)
(defconstant +sd-src-blocks+ 2)

(defconstant +r1-out-of-range+ #x80000000)
(defconstant +r1-wp-violation+ #x04000000)
(defconstant +r1-illegal+ #x00400000)
(defconstant +r1-ready+ #x100)
(defconstant +r1-app-cmd+ #x20)

(defconstant +sd-ocr-window+ #x00FF8000)   ; 2.7-3.6 V
(defconstant +sd-ocr-busy+ #x80000000)
(defconstant +sd-ocr-ccs+ #x40000000)
(defconstant +sd-ocr-s18+ #x01000000)

(defstruct (sdcard (:conc-name sd-))
  (file -1 :type (signed-byte 32))        ; the image's host handle, -1 none: no card
  (bytes 0 :type (unsigned-byte 64))      ; the image's size
  (blocks 0 :type (unsigned-byte 64))     ; the capacity in 512-byte blocks (CSD)
  (state 0 :type (unsigned-byte 32))
  (rca 0 :type (unsigned-byte 32))
  (ocr 0 :type (unsigned-byte 32))
  (app 0 :type (unsigned-byte 32))        ; 1: the next command is an ACMD
  (errors 0 :type (unsigned-byte 32))     ; status error bits for the next R1
  (width 1 :type (unsigned-byte 32))      ; 1 or 4 data lines
  (v18 0 :type (unsigned-byte 32))        ; 1.8 V signalling
  (access 0 :type (unsigned-byte 32))     ; CMD6 group 1: 0 SDR12 ... 4 DDR50
  (count 0 :type (unsigned-byte 32))      ; CMD23's block count, 0 none
  (resp (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (src 0 :type (unsigned-byte 32))
  (buf (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (64)))
  (buflen 0 :type (unsigned-byte 32))
  (addr 0 :type (unsigned-byte 64))       ; the next block
  (left 0 :type (unsigned-byte 32))       ; blocks still to send, #xFFFFFFFF until CMD12
  (said 0 :type (unsigned-byte 32)))      ; the refusals said, a bit each

(defun sd-insert (c path len)
  "the card's image: the host file named by the LEN bytes at flat PATH -> 1, 0 when it cannot be opened"
  (declare (type sdcard c) (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0)
        0
        (let ((n (host-file-size h)))
          (setf (sd-file c) h (sd-bytes c) n
                ;; whole 512 KiB units of the CSD's C_SIZE, at least one
                (sd-blocks c) (* 1024 (max 1 (floor (+ n (- (* 1024 512) 1)) (* 1024 512)))))
          (sd-power-up c)
          1))))

(defun sd-present-p (c)
  (declare (type sdcard c))
  (>= (sd-file c) 0))

(defun sd-power-up (c)
  "power applied: idle, no RCA, 3.3 V signalling, one data line"
  (declare (type sdcard c))
  (setf (sd-state c) +sd-idle+ (sd-rca c) 0 (sd-ocr c) 0 (sd-app c) 0 (sd-errors c) 0
        (sd-width c) 1 (sd-v18 c) 0 (sd-access c) 0 (sd-count c) 0 (sd-src c) +sd-src-none+)
  nil)

(defun sd-status (c)
  "the card status of an R1, its error bits then cleared"
  (declare (type sdcard c))
  (let ((s (logior (sd-errors c) (ash (sd-state c) 9) +r1-ready+ (if (= (sd-app c) 1) +r1-app-cmd+ 0))))
    (setf (sd-errors c) 0)
    s))

;;; ---- the registers ----------------------------------------------------------------------------

(defun sd-cid (c)
  "the CID (the SD Physical Layer spec 5.2) as RESP words 0-3, bits 127:8 of it shifted down by 8 (the CRC dropped):
   MID 0, OID \"XS\", PNM \"XSPE0\", PRV 1.0, PSN 1, MDT 2026-12"
  (declare (type sdcard c))
  ;; bits 127:0 as four words, w3 the high: MID OID(2) PNM(5) PRV PSN(4) rsv MDT(12) CRC(7) 1
  (let ((w3 (logior (ash #x00 24) (ash #x58 16) (ash #x53 8) #x58))   ; MID 00, OID "XS", PNM[0] "X"
        (w2 (logior (ash #x53 24) (ash #x50 16) (ash #x45 8) #x30))   ; PNM "SPE0"
        (w1 (ash #x10 24))                                             ; PRV 1.0, PSN 31:8 = 0
        (w0 (logior (ash #x01 24) (ash (logior (ash 26 4) 12) 8) #x01))) ; PSN 7:0 = 1, MDT, CRC 0, 1
    (sd-set-r2 c w3 w2 w1 w0)))

(defun sd-csd (c)
  "the CSD, version 2.0 (the SD Physical Layer spec 5.3.3): READ_BL_LEN 9, C_SIZE the capacity in 512 KiB units less one"
  (declare (type sdcard c))
  (let* ((csize (- (floor (sd-blocks c) 1024) 1))
         ;; 127:126 CSD_STRUCTURE 1; 119:112 TAAC 0Eh; 111:104 NSAC 0; 103:96 TRAN_SPEED 32h (25 MHz)
         (w3 (logior (ash 1 30) (ash #x0E 16) (ash #x00 8) #x32))
         ;; 95:84 CCC 5B5h; 83:80 READ_BL_LEN 9; 69:64 C_SIZE 21:16
         (w2 (logior (ash #x5B5 20) (ash 9 16) (ldb (byte 6 16) csize)))
         ;; 63:48 C_SIZE 15:0; 46 ERASE_BLK_EN 1; 45:39 SECTOR_SIZE 7Fh; 38:32 WP_GRP_SIZE 0
         (w1 (logior (ash (ldb (byte 16 0) csize) 16) (ash 1 14) (ash #x7F 7)))
         ;; 28:26 R2W_FACTOR 2; 25:22 WRITE_BL_LEN 9; 7:1 CRC 0, 0:0 1
         (w0 (logior (ash 2 26) (ash 9 22) 1)))
    (sd-set-r2 c w3 w2 w1 w0)))

(defun sd-set-r2 (c w3 w2 w1 w0)
  "RESP words 0-3 from register bits 127:0 (words W3 high ... W0 low): bits 127:8, shifted down by 8"
  (declare (type sdcard c) (type u32 w3 w2 w1 w0))
  (setf (aref (sd-resp c) 0) (wrap 32 (logior (ash w0 -8) (ash w1 24)))
        (aref (sd-resp c) 1) (wrap 32 (logior (ash w1 -8) (ash w2 24)))
        (aref (sd-resp c) 2) (wrap 32 (logior (ash w2 -8) (ash w3 24)))
        (aref (sd-resp c) 3) (ash w3 -8))
  nil)

(defun sd-buf-clear (c n)
  (declare (type sdcard c) (type u32 n))
  (dotimes (i 64) (setf (aref (sd-buf c) i) 0))
  (setf (sd-buflen c) n (sd-src c) +sd-src-buf+)
  nil)

(defun sd-scr (c)
  "the SCR (the SD Physical Layer spec 5.6), 8 bytes most significant first: SCR_STRUCTURE 0, SD_SPEC 2, SD_SECURITY 3
   (SDHC), SD_BUS_WIDTHS 1 and 4 lines, SD_SPEC3 1, no CMD20/23/48 support bits but CMD23's"
  (declare (type sdcard c))
  (sd-buf-clear c 8)
  (setf (aref (sd-buf c) 0) #x02 (aref (sd-buf c) 1) #x35 (aref (sd-buf c) 2) #x80 (aref (sd-buf c) 3) #x02)
  nil)

(defun sd-put-bits (c pos width v)
  "V into bits POS+WIDTH-1:POS of the 512-bit block in BUF (byte 0 holds bits 511:504)"
  (declare (type sdcard c) (type u32 pos width v))
  (dotimes (k width)
    (let* ((bit (+ pos k)) (byte (- 63 (floor bit 8))) (sh (mod bit 8)))
      (when (logbitp k v)
        (setf (aref (sd-buf c) byte) (logior (aref (sd-buf c) byte) (ash 1 sh))))))
  nil)

(defun sd-ssr (c)
  "the SD status (the SD Physical Layer spec 4.10.2), 64 bytes: DAT_BUS_WIDTH, SPEED_CLASS 4 (class 10), AU_SIZE 9
   (4 MiB), UHS_SPEED_GRADE 1"
  (declare (type sdcard c))
  (sd-buf-clear c 64)
  (sd-put-bits c 510 2 (if (= (sd-width c) 4) 2 0))
  (sd-put-bits c 440 8 4)
  (sd-put-bits c 428 4 9)
  (sd-put-bits c 396 4 1)
  nil)

(defun sd-switch (c arg)
  "CMD6 (the SD Physical Layer spec 4.3.10): the 64-byte switch status for the functions ARG asks of each group;
   mode 1 (ARG bit 31) also switches. Group 1 (access mode) has SDR12, SDR25, SDR50, SDR104 and
   DDR50 (0-4), the last three only at 1.8 V; the other groups function 0 only"
  (declare (type sdcard c) (type u32 arg))
  (sd-buf-clear c 64)
  (sd-put-bits c 496 16 200)                              ; maximum current: 200 mA
  (sd-put-bits c 400 16 (if (= (sd-v18 c) 1) #x1F #x03))  ; group 1's functions
  (dotimes (g 5) (sd-put-bits c (+ 416 (* 16 g)) 16 1))   ; groups 2-6: function 0
  (let ((want (ldb (byte 4 0) arg)) (supported (if (= (sd-v18 c) 1) #x1F #x03)))
    (let ((got (cond ((= want #xF) (sd-access c))
                     ((and (< want 5) (logbitp want supported)) want)
                     (t #xF))))
      (sd-put-bits c 376 4 got)
      (when (and (logbitp 31 arg) (/= got #xF)) (setf (sd-access c) got))))
  (dotimes (g 5)                                          ; groups 2-6: what they have, function 0
    (let ((want (ldb (byte 4 (* 4 (+ g 1))) arg)))
      (sd-put-bits c (+ 380 (* 4 g)) 4 (if (or (= want 0) (= want #xF)) 0 #xF))))
  (sd-put-bits c 368 8 1)                                 ; data structure version 1
  nil)

;;; ---- commands ----------------------------------------------------------------------------------

(defun sd-r1 (c)
  (declare (type sdcard c))
  (setf (aref (sd-resp c) 0) (sd-status c))
  +sd-rsp-48+)

(defun sd-illegal (c)
  "a command the card does not take now: no response, ILLEGAL_COMMAND in the next status"
  (declare (type sdcard c))
  (setf (sd-errors c) (logior (sd-errors c) +r1-illegal+))
  +sd-rsp-none+)

(defun sd-read-start (c arg n)
  "the blocks from ARG (a block address: the card is SDHC), N of them (#xFFFFFFFF until CMD12)"
  (declare (type sdcard c) (type u32 arg n))
  (if (>= arg (sd-blocks c))
      (progn (setf (sd-errors c) (logior (sd-errors c) +r1-out-of-range+)) (sd-r1 c))
      (let ((r (sd-r1 c)))
        (setf (sd-addr c) arg (sd-left c) n (sd-src c) +sd-src-blocks+ (sd-state c) +sd-data+)
        r)))

(defun sd-command (c cmd arg)
  "the card takes command CMD (an ACMD after CMD55) with argument ARG -> +SD-RSP-...+; the response
   in SD-RESP, a data source set up for a data command"
  (declare (type sdcard c) (type u32 cmd arg))
  (if (not (sd-present-p c))
      +sd-rsp-none+
      (let ((st (sd-state c)))
        (if (= (sd-app c) 1)
            ;; an ACMD: APP_CMD stays set in its own R1, then clears
            (let ((r (sd-acmd c cmd arg st)))
              (setf (sd-app c) 0)
              r)
            (sd-cmd c cmd arg st)))))

(defun sd-acmd (c cmd arg st)
  (declare (type sdcard c) (type u32 cmd arg st))
  (cond ((= cmd 6) (if (= st +sd-tran+)
                       (progn (setf (sd-width c) (if (= (logand arg 3) 2) 4 1)) (sd-r1 c))
                       (sd-illegal c)))
        ((= cmd 13) (if (= st +sd-tran+) (let ((r (sd-r1 c))) (sd-ssr c) r) (sd-illegal c)))
        ((= cmd 41)
         (if (/= st +sd-idle+)
             (sd-illegal c)
             (progn
               ;; the first ACMD41 with a voltage window and HCS (bit 30: the host takes a
               ;; block-addressed card) finishes the power-up at once; without HCS the card
               ;; stays busy
               (when (and (/= (logand arg +sd-ocr-window+) 0) (logbitp 30 arg))
                 (setf (sd-ocr c) (logior +sd-ocr-busy+ +sd-ocr-window+ +sd-ocr-ccs+
                                          (if (logbitp 24 arg) +sd-ocr-s18+ 0))
                       (sd-state c) +sd-ready+))
               (setf (aref (sd-resp c) 0) (if (= (sd-ocr c) 0) +sd-ocr-window+ (sd-ocr c)))
               +sd-rsp-48+)))
        ((= cmd 42) (if (= st +sd-tran+) (sd-r1 c) (sd-illegal c)))
        ((= cmd 51) (if (= st +sd-tran+) (let ((r (sd-r1 c))) (sd-scr c) r) (sd-illegal c)))
        ;; any other ACMD is the command of its number
        (t (sd-cmd c cmd arg st))))

(defun sd-cmd (c cmd arg st)
  (declare (type sdcard c) (type u32 cmd arg st))
  (cond ((= cmd 0) (sd-power-up c) +sd-rsp-none+)
        ((= cmd 2) (if (= st +sd-ready+)
                       (progn (setf (sd-state c) +sd-ident+) (sd-cid c) +sd-rsp-136+)
                       (sd-illegal c)))
        ((= cmd 3) (if (or (= st +sd-ident+) (= st +sd-stby+))
                       (progn
                         (setf (sd-rca c) (if (= (sd-rca c) 0) #xAAAA (wrap 16 (+ (sd-rca c) 1)))
                               (sd-state c) +sd-stby+)
                         ;; R6: RCA, then status bits 23, 22, 19, 12:0
                         (let ((s (sd-status c)))
                           (setf (aref (sd-resp c) 0)
                                 (logior (ash (sd-rca c) 16) (ash (ldb (byte 2 22) s) 14)
                                         (ash (ldb (byte 1 19) s) 13) (ldb (byte 13 0) s))))
                         +sd-rsp-48+)
                       (sd-illegal c)))
        ((= cmd 6) (if (= st +sd-tran+) (let ((r (sd-r1 c))) (sd-switch c arg) r) (sd-illegal c)))
        ((= cmd 7) (cond ((= (ldb (byte 16 16) arg) (sd-rca c))
                          (if (or (= st +sd-stby+) (= st +sd-tran+))
                              (let ((r (sd-r1 c))) (setf (sd-state c) +sd-tran+) r)
                              (sd-illegal c)))
                         ;; another card selected: this one leaves tran, without a response
                         (t (when (= st +sd-tran+) (setf (sd-state c) +sd-stby+)) +sd-rsp-none+)))
        ((= cmd 8) (if (= st +sd-idle+)
                       (progn (setf (aref (sd-resp c) 0) (logand arg #xFFF)) +sd-rsp-48+)
                       (sd-illegal c)))
        ((= cmd 9) (if (and (= st +sd-stby+) (= (ldb (byte 16 16) arg) (sd-rca c)))
                       (progn (sd-csd c) +sd-rsp-136+)
                       (sd-illegal c)))
        ((= cmd 10) (if (and (= st +sd-stby+) (= (ldb (byte 16 16) arg) (sd-rca c)))
                        (progn (sd-cid c) +sd-rsp-136+)
                        (sd-illegal c)))
        ((= cmd 11) (if (and (= st +sd-ready+) (/= (logand (sd-ocr c) +sd-ocr-s18+) 0))
                        (progn (setf (sd-v18 c) 1) (sd-r1 c))
                        (sd-illegal c)))
        ((= cmd 12) (if (or (= st +sd-data+) (= st +sd-rcv+))
                        (progn (setf (sd-state c) +sd-tran+ (sd-src c) +sd-src-none+ (sd-left c) 0)
                               (sd-r1 c))
                        (sd-illegal c)))
        ((= cmd 13) (if (= (ldb (byte 16 16) arg) (sd-rca c)) (sd-r1 c) +sd-rsp-none+))
        ((= cmd 16) (if (= st +sd-tran+) (sd-r1 c) (sd-illegal c)))   ; SDHC: always 512
        ((= cmd 17) (if (= st +sd-tran+) (sd-read-start c arg 1) (sd-illegal c)))
        ((= cmd 18) (if (= st +sd-tran+)
                        (let ((n (if (= (sd-count c) 0) #xFFFFFFFF (sd-count c))))
                          (setf (sd-count c) 0)
                          (sd-read-start c arg n))
                        (sd-illegal c)))
        ((= cmd 19) (if (= st +sd-tran+)
                        (let ((r (sd-r1 c))) (sd-buf-clear c 64) r)
                        (sd-illegal c)))
        ((= cmd 23) (if (= st +sd-tran+) (progn (setf (sd-count c) arg) (sd-r1 c)) (sd-illegal c)))
        ((or (= cmd 24) (= cmd 25))
         (if (= st +sd-tran+)
             (progn
               (unless (logbitp 0 (sd-said c))
                 (setf (sd-said c) (logior (sd-said c) 1))
                 (say 0 "sdcard: writes refused: the host interface has no file write yet"))
               (setf (sd-errors c) (logior (sd-errors c) +r1-wp-violation+))
               (sd-r1 c))
             (sd-illegal c)))
        ((= cmd 55) (if (or (= (sd-state c) +sd-idle+) (= (ldb (byte 16 16) arg) (sd-rca c)))
                        (progn (setf (sd-app c) 1) (sd-r1 c))
                        +sd-rsp-none+))
        (t (sd-illegal c))))

;;; ---- data ----------------------------------------------------------------------------------------

(defun sd-data-size (c)
  "the bytes of the next block the card sends: 512, a register's length, or 0 when it sends nothing"
  (declare (type sdcard c))
  (cond ((= (sd-src c) +sd-src-buf+) (sd-buflen c))
        ((and (= (sd-src c) +sd-src-blocks+) (/= (sd-left c) 0)) 512)
        (t 0)))

(defun sd-data-read (c ea)
  "the card's next block to the flat space at EA -> the bytes moved (0: it had none)"
  (declare (type sdcard c) (type u32 ea))
  (cond ((= (sd-src c) +sd-src-buf+)
         (let ((n (sd-buflen c)))
           (dotimes (i n) (mem-write 8 (+ ea i) (aref (sd-buf c) i)))
           (setf (sd-src c) +sd-src-none+)
           n))
        ((and (= (sd-src c) +sd-src-blocks+) (/= (sd-left c) 0))
         (let ((off (* (sd-addr c) 512)))
           (dotimes (i 512) (mem-write 8 (+ ea i) 0))
           (when (< off (sd-bytes c))
             (host-file-read (sd-file c) off ea (min 512 (- (sd-bytes c) off))))
           (setf (sd-addr c) (+ (sd-addr c) 1))
           (when (/= (sd-left c) #xFFFFFFFF) (setf (sd-left c) (- (sd-left c) 1)))
           (when (= (sd-left c) 0) (setf (sd-src c) +sd-src-none+ (sd-state c) +sd-tran+))
           (when (and (/= (sd-left c) 0) (>= (sd-addr c) (sd-blocks c)))
             (setf (sd-errors c) (logior (sd-errors c) +r1-out-of-range+)
                   (sd-src c) +sd-src-none+ (sd-state c) +sd-tran+))
           512))
        (t 0)))
