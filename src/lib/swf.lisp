;;;; swf.lisp - SWF file container: header, zlib decompression, RECT, tag index.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A Shockwave Flash (SWF) file [SWF19] in guest memory, little-endian:
;;;;
;;;;   +0  signature: 'FWS' (uncompressed), 'CWS' (zlib), 'ZWS' (LZMA)
;;;;   +3  version (u8)
;;;;   +4  FileLength (u32 LE, total uncompressed size including 8-byte header)
;;;;   +8  SWF body (compressed if CWS): RECT, FrameRate (8.8), FrameCount, Tags
;;;;
;;;; (swf-parse ea size dst dst-room ix ix-room) reads the SIZE bytes at EA,
;;;; inflates CWS into DST (DST-ROOM bytes) if needed, and writes an index at
;;;; IX (IX-ROOM bytes). Returns FMT-OK, FMT-E-UNSUPPORTED for ZWS, or
;;;; FMT-E-FORMAT / FMT-E-SPACE / FMT-E-INFLATE. Leaves *SWF-END* at the first
;;;; free byte after the index.

(in-package :lib)

;;; the index words (u32 each)
(defconstant swf-ix-ver 0)
(defconstant swf-ix-comp 4)         ; 0 = FWS, 1 = CWS
(defconstant swf-ix-flen 8)         ; FileLength from header
(defconstant swf-ix-body 12)        ; guest address of uncompressed body (after 8-byte header)
(defconstant swf-ix-blen 16)        ; byte length of uncompressed body
(defconstant swf-ix-xmin 20)        ; stage rect (twips, signed 32 stored as u32)
(defconstant swf-ix-xmax 24)
(defconstant swf-ix-ymin 28)
(defconstant swf-ix-ymax 32)
(defconstant swf-ix-fps 36)         ; 8.8 fixed-point frame rate (u16)
(defconstant swf-ix-frames 40)      ; frame_count (u16)
(defconstant swf-ix-attrs 44)       ; FileAttributes flags (tag 69; bit 3 = AS3)
(defconstant swf-ix-bg 48)          ; SetBackgroundColor 0x00RRGGBB (tag 9)
(defconstant swf-ix-has-bg 52)      ; 1 if SetBackgroundColor was seen
(defconstant swf-ix-avm1-ea 56)     ; first DoAction (tag 12) payload addr, or 0
(defconstant swf-ix-avm1-len 60)    ; first DoAction (tag 12) payload len
(defconstant swf-ix-avm1-cnt 64)    ; count of DoAction (12) + DoInitAction (59)
(defconstant swf-ix-abc-ea 68)      ; first DoABC/DoABCDefine ABC payload addr, or 0
(defconstant swf-ix-abc-len 72)     ; first DoABC/DoABCDefine ABC payload len
(defconstant swf-ix-abc-flags 76)   ; DoABCDefine flags (0 for tag 72)
(defconstant swf-ix-abc-cnt 80)     ; count of DoABC (72) + DoABCDefine (82)
(defconstant swf-ix-sym-ea 84)      ; SymbolClass (tag 76) payload addr, or 0
(defconstant swf-ix-sym-len 88)     ; SymbolClass (tag 76) payload len
(defconstant swf-ix-shows 92)       ; ShowFrame (tag 1) count
(defconstant swf-ix-ntags 96)       ; total tags scanned
(defconstant swf-ix-tags 100)       ; tag records table addr
(defconstant swf-ix-size 104)

;;; tag record (12 bytes each)
(defconstant swf-tag-size 12)
(defconstant swf-t-type 0)
(defconstant swf-t-ea 4)
(defconstant swf-t-len 8)

;;; SWF tag IDs [SWF19]
(defconstant swf-tag-end 0)
(defconstant swf-tag-show-frame 1)
(defconstant swf-tag-set-bg 9)
(defconstant swf-tag-do-action 12)
(defconstant swf-tag-do-init-action 59)
(defconstant swf-tag-file-attrs 69)
(defconstant swf-tag-do-abc-old 72)
(defconstant swf-tag-symbol-class 76)
(defconstant swf-tag-do-abc 82)

(declaim (type u32 *swf-end*))
(defparameter *swf-end* 0)

(defun swf-tag-at (ix k)
  "guest address of tag record K in index IX"
  (declare (type u32 ix k))
  (+ (mem-read 32 (+ ix swf-ix-tags)) (* k swf-tag-size)))

(defun swf-read-sbits (buf bitpos nbits)
  "read NBITS signed MSB-first bits at BITPOS from byte address BUF -> u32"
  (declare (type u32 buf bitpos nbits))
  (if (= nbits 0)
      0
      (let ((acc 0) (i 0))
        (declare (type u32 acc i))
        (loop (when (>= i nbits) (return))
              (let* ((bp (+ bitpos i))
                     (byte (mem-read 8 (+ buf (ash bp -3))))
                     (bit (logand (ash byte (- (- 7 (logand bp 7)))) 1)))
                (setq acc (logior (ash acc 1) bit) i (+ i 1))))
        (if (and (< nbits 32) (/= (logand acc (ash 1 (- nbits 1))) 0))
            (wrap 32 (- acc (ash 1 nbits)))
            (wrap 32 acc)))))

(defun swf-parse (ea size dst dst-room ix ix-room)
  "parse the SWF of SIZE bytes at EA (decompressing CWS to DST of DST-ROOM) into IX (IX-ROOM): FMT-OK or error"
  (declare (type u32 ea size dst dst-room ix ix-room))
  (block parse
    (when (< size 8) (return-from parse fmt-e-format))
    (when (< ix-room swf-ix-size) (return-from parse fmt-e-space))
    (let ((b0 (mem-read 8 ea))
          (b1 (mem-read 8 (+ ea 1)))
          (b2 (mem-read 8 (+ ea 2)))
          (ver (mem-read 8 (+ ea 3)))
          (flen (le32 (+ ea 4)))
          (comp 0)
          (body 0)
          (blen 0))
      (declare (type u32 b0 b1 b2 ver flen comp body blen))
      (when (or (/= b1 87) (/= b2 83))                  ; 'W' 'S'
        (return-from parse fmt-e-format))
      (cond ((= b0 70)                                  ; 'FWS'
             (setq comp 0 body (+ ea 8) blen (- size 8))
             (when (and (>= flen 8) (< (- flen 8) blen))
               (setq blen (- flen 8))))
            ((= b0 67)                                  ; 'CWS'
             (setq comp 1)
             (when (< flen 8) (return-from parse fmt-e-format))
             (let ((need (- flen 8)))
               (declare (type u32 need))
               (when (> need dst-room) (return-from parse fmt-e-space))
               (let ((r (zlib-inflate (+ ea 8) (- size 8) dst need)))
                 (declare (type s64 r))
                 (when (< r 0) (return-from parse (wrap 32 r)))
                 (setq body dst blen (wrap 32 r)))))
            ((= b0 90)                                  ; 'ZWS' (LZMA)
             (return-from parse fmt-e-unsupported))
            (t (return-from parse fmt-e-format)))
      (when (< blen 5) (return-from parse fmt-e-format))
      ;; RECT (nbits + 4 * nbits) followed by FrameRate (2) + FrameCount (2)
      (let* ((nbits (ash (mem-read 8 body) -3))
             (rect-bytes (ash (+ 5 (* 4 nbits) 7) -3)))
        (declare (type u32 nbits rect-bytes))
        (when (> (+ rect-bytes 4) blen) (return-from parse fmt-e-format))
        (dotimes (w 26) (mem-write 32 (+ ix (* 4 w)) 0))
        (mem-write 32 (+ ix swf-ix-ver) ver)
        (mem-write 32 (+ ix swf-ix-comp) comp)
        (mem-write 32 (+ ix swf-ix-flen) flen)
        (mem-write 32 (+ ix swf-ix-body) body)
        (mem-write 32 (+ ix swf-ix-blen) blen)
        (mem-write 32 (+ ix swf-ix-xmin) (swf-read-sbits body 5 nbits))
        (mem-write 32 (+ ix swf-ix-xmax) (swf-read-sbits body (+ 5 nbits) nbits))
        (mem-write 32 (+ ix swf-ix-ymin) (swf-read-sbits body (+ 5 (* 2 nbits)) nbits))
        (mem-write 32 (+ ix swf-ix-ymax) (swf-read-sbits body (+ 5 (* 3 nbits)) nbits))
        (mem-write 32 (+ ix swf-ix-fps) (le16 (+ body rect-bytes)))
        (mem-write 32 (+ ix swf-ix-frames) (le16 (+ body rect-bytes 2)))
        ;; Pass 1: count and validate tags
        (let ((start (+ rect-bytes 4)) (p 0) (ntags 0))
          (declare (type u32 start p ntags))
          (setq p start)
          (loop (when (> (+ p 2) blen) (return))
                (let* ((cl (le16 (+ body p)))
                       (ttype (ash cl -6))
                       (tlen (logand cl #x3F)))
                  (declare (type u32 cl ttype tlen))
                  (setq p (+ p 2))
                  (when (= tlen #x3F)
                    (when (> (+ p 4) blen) (return-from parse fmt-e-format))
                    (setq tlen (le32 (+ body p)) p (+ p 4)))
                  (when (> (+ p tlen) blen) (return-from parse fmt-e-format))
                  (setq ntags (+ ntags 1) p (+ p tlen))
                  (when (= ttype swf-tag-end) (return))))
          (let* ((top (+ ix swf-ix-size))
                 (need (* ntags swf-tag-size)))
            (declare (type u32 top need))
            (when (> (+ top need) (+ ix ix-room)) (return-from parse fmt-e-space))
            (mem-write 32 (+ ix swf-ix-ntags) ntags)
            (mem-write 32 (+ ix swf-ix-tags) top)
            ;; Pass 2: record tags and metadata
            (setq p start)
            (dotimes (k ntags)
              (let* ((cl (le16 (+ body p)))
                     (ttype (ash cl -6))
                     (tlen (logand cl #x3F))
                     (rec (+ top (* k swf-tag-size))))
                (declare (type u32 cl ttype tlen rec))
                (setq p (+ p 2))
                (when (= tlen #x3F)
                  (setq tlen (le32 (+ body p)) p (+ p 4)))
                (let ((pay (+ body p)))
                  (declare (type u32 pay))
                  (mem-write 32 (+ rec swf-t-type) ttype)
                  (mem-write 32 (+ rec swf-t-ea) pay)
                  (mem-write 32 (+ rec swf-t-len) tlen)
                  (cond ((= ttype swf-tag-show-frame)
                         (mem-write 32 (+ ix swf-ix-shows) (+ 1 (mem-read 32 (+ ix swf-ix-shows)))))
                        ((and (= ttype swf-tag-set-bg) (>= tlen 3))
                         (mem-write 32 (+ ix swf-ix-has-bg) 1)
                         (mem-write 32 (+ ix swf-ix-bg)
                                    (logior (ash (mem-read 8 pay) 16)
                                            (ash (mem-read 8 (+ pay 1)) 8)
                                            (mem-read 8 (+ pay 2)))))
                        ((and (= ttype swf-tag-file-attrs) (>= tlen 4))
                         (mem-write 32 (+ ix swf-ix-attrs) (le32 pay)))
                        ((= ttype swf-tag-do-action)
                         (mem-write 32 (+ ix swf-ix-avm1-cnt) (+ 1 (mem-read 32 (+ ix swf-ix-avm1-cnt))))
                         (when (= (mem-read 32 (+ ix swf-ix-avm1-ea)) 0)
                           (mem-write 32 (+ ix swf-ix-avm1-ea) pay)
                           (mem-write 32 (+ ix swf-ix-avm1-len) tlen)))
                        ((= ttype swf-tag-do-init-action)
                         (mem-write 32 (+ ix swf-ix-avm1-cnt) (+ 1 (mem-read 32 (+ ix swf-ix-avm1-cnt)))))
                        ((= ttype swf-tag-do-abc-old)
                         (mem-write 32 (+ ix swf-ix-abc-cnt) (+ 1 (mem-read 32 (+ ix swf-ix-abc-cnt))))
                         (when (= (mem-read 32 (+ ix swf-ix-abc-ea)) 0)
                           (mem-write 32 (+ ix swf-ix-abc-ea) pay)
                           (mem-write 32 (+ ix swf-ix-abc-len) tlen)
                           (mem-write 32 (+ ix swf-ix-abc-flags) 0)))
                        ((and (= ttype swf-tag-do-abc) (>= tlen 5))
                         (mem-write 32 (+ ix swf-ix-abc-cnt) (+ 1 (mem-read 32 (+ ix swf-ix-abc-cnt))))
                         (let* ((flags (le32 pay))
                                (nlen (cstr-len (+ pay 4) (- tlen 4)))
                                (off (+ 4 nlen 1)))
                           (declare (type u32 flags nlen off))
                           (when (and (<= off tlen) (= (mem-read 32 (+ ix swf-ix-abc-ea)) 0))
                             (mem-write 32 (+ ix swf-ix-abc-ea) (+ pay off))
                             (mem-write 32 (+ ix swf-ix-abc-len) (- tlen off))
                             (mem-write 32 (+ ix swf-ix-abc-flags) flags))))
                        ((= ttype swf-tag-symbol-class)
                         (when (= (mem-read 32 (+ ix swf-ix-sym-ea)) 0)
                           (mem-write 32 (+ ix swf-ix-sym-ea) pay)
                           (mem-write 32 (+ ix swf-ix-sym-len) tlen))))
                  (setq p (+ p tlen)))))
            (setq *swf-end* (+ top need))
            fmt-ok))))))
