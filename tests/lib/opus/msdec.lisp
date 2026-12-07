;;;; msdec.lisp - multistream packets made from the test vectors, decoded by OPUS-MS-DECODE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; No test vector is a multistream stream, so this test makes one at
;;;; run time ([RFC7845] 5.1.1, [RFC6716] Appendix B). Stream s reads the
;;;; packets of a .bit file (bitfile.lisp), and multistream packet k is
;;;; made of packet k of each stream, when they all have the same length
;;;; (else there is no packet k). Each stream but the last is put in the
;;;; self-delimited framing: the size of its last frame goes after its
;;;; header (Appendix B), and its padding is left out. The repository
;;;; keeps no packet, only the names of the vectors.
;;;;
;;;; The command line: the mode, the output rate, the channels, the
;;;; streams, the coupled streams, the mapping ("id" for channel c from
;;;; source c, else the sources in decimal with a separator), the count of
;;;; multistream packets (0: until a stream ends), then .bit files: stream
;;;; s reads the file (s mod the count of files), each from its start.
;;;;
;;;; - check: one line of counts. Each packet is also decoded stream by
;;;;   stream by single decoders (OPUS-DECODE), and each output channel
;;;;   must be its source channel, or zero for 255. The final range of
;;;;   the multistream decoder must be the XOR of the encoders' ranges.
;;;; - pcm: the samples to stdout, 16-bit little-endian and interleaved.
;;;; - bits: the multistream packets to stdout as a .bit file, for a
;;;;   check by hand against opus_multistream_decode of the reference.
;;;; - errors: the result of each init and decode that must be refused,
;;;;   or that is at a limit, one line each (no file).

(in-package :lib.opus)

(defconstant ms-pkt-base #x10000000)
(defconstant ms-out-base #x20000000)
(defconstant ms-one-base #x30000000)          ; each stream's own packet, #x10000 apart
(defconstant ms-one-out #x40000000)           ; each single decoder's output, #x10000 apart

(declaim (type opus-ms *ms*) (type (simple-array opus-dec (255)) *pool* *one*)
         (type (simple-array u32 (255)) *ms-at* *ms-end* *ms-len* *ms-rng*)
         (type (simple-array u32 (64)) *ms-fat* *ms-fend*))
(defparameter *ms* (make-opus-ms))
;; the decoders of the multistream state (stream s has decoder s), and the single decoders, one for each stream
(defparameter *pool* (let ((v (make-array 255))) (dotimes (i 255 v) (setf (aref v i) (make-opus-dec)))))
(defparameter *one* (let ((v (make-array 255))) (dotimes (i 255 v) (setf (aref v i) (make-opus-dec)))))
;; each stream's next packet header and its file's end; then the packet taken: its length and encoder's range
(defparameter *ms-at* (make-array 255 :element-type 'u32 :initial-element 0))
(defparameter *ms-end* (make-array 255 :element-type 'u32 :initial-element 0))
(defparameter *ms-len* (make-array 255 :element-type 'u32 :initial-element 0))
(defparameter *ms-rng* (make-array 255 :element-type 'u32 :initial-element 0))
;; each file's bytes in the staging area
(defparameter *ms-fat* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *ms-fend* (make-array 64 :element-type 'u32 :initial-element 0))

(defun ms-arg-number (i)
  "command-line argument I as a decimal number, or 0"
  (declare (type u32 i))
  (let* ((ea (stage-alloc 64)) (len (host-arg i ea 32)) (n 0))
    (declare (type s32 len) (type u32 n))
    (dotimes (k (max len 0))
      (let ((d (mem-read 8 (+ ea k))))
        (when (and (>= d 48) (<= d 57)) (setq n (+ (* n 10) (- d 48))))))
    n))

(defun ms-map-arg (i map-ea channels)
  "the mapping of argument I into CHANNELS bytes at MAP-EA (wide space): \"id\", or decimal numbers"
  (declare (type u32 i channels) (type u64 map-ea))
  (let* ((ea (stage-alloc 1024)) (len (host-arg i ea 1000)) (c 0) (n 0) (digits 0))
    (declare (type s32 len) (type u32 c n digits))
    (if (and (> len 0) (= (mem-read 8 ea) 105))   ; "id"
        (dotimes (k channels) (wmem-write 8 (+ map-ea k) k))
        (dotimes (k (+ (max len 0) 1))
          (let ((d (if (< k len) (mem-read 8 (+ ea k)) 32)))
            (if (and (>= d 48) (<= d 57))
                (setq n (+ (* n 10) (- d 48)) digits 1)
                (when (= digits 1)
                  (when (< c channels) (wmem-write 8 (+ map-ea c) (logand n 255)))
                  (setq c (+ c 1) n 0 digits 0))))))))

(defun ms-next (s)
  "stream S's next packet into *MS-LEN* and *MS-RNG*, its bytes at its place from MS-ONE-BASE -> its samples at
   48 kHz, or 0 at the end of its file"
  (declare (type u32 s))
  (setq *bit-at* (aref *ms-at* s) *bit-end* (aref *ms-end* s))
  (if (= (bit-next) 0)
      0
      (let ((src (+ ms-one-base (* s #x10000))))
        (dotimes (j *bit-len*) (wmem-write 8 (+ src j) (mem-read 8 (+ *bit-pkt* j))))
        (setf (aref *ms-at* s) *bit-at* (aref *ms-len* s) *bit-len* (aref *ms-rng* s) *bit-rng*)
        (max 1 (opus-samples src *bit-len* 48000)))))

(defun ms-put-size (ea size)
  "the size SIZE coded as [RFC6716] 3.2.1 at EA -> its bytes"
  (declare (type u64 ea) (type u32 size))
  (if (< size 252)
      (progn (wmem-write 8 ea size) 1)
      (let ((first (+ 252 (logand size 3))))
        (wmem-write 8 ea first) (wmem-write 8 (+ ea 1) (ash (- size first) -2)) 2)))

(defun ms-build (streams)
  "the multistream packet of the streams' packets at MS-PKT-BASE -> its length, or 0 when a packet does not parse"
  (declare (type u32 streams))
  (let ((at 0) (pk (od-pk (aref *pool* 0))))
    (declare (type u32 at))
    (dotimes (s streams)
      (let ((src (+ ms-one-base (* s #x10000))) (len (aref *ms-len* s)))
        (if (= s (- streams 1))
            (dotimes (j len) (wmem-write 8 (+ ms-pkt-base at j) (wmem-read 8 (+ src j))))
            ;; Appendix B: the last frame's size after the header (the TOC, the count and the sizes). The padding
            ;; of a code 3 packet is left out: the reference's packet offset does not count it
            (let ((count (opus-parse pk src (max len 1) 0)) (head 0) (from 1) (frames 0))
              (declare (type u32 head from frames))
              (when (< count 0) (return-from ms-build 0))
              (setq head (aref (opkt-off pk) 0))
              (dotimes (i count) (setq frames (+ frames (aref (opkt-size pk) i))))
              (wmem-write 8 (+ ms-pkt-base at) (wmem-read 8 src))
              (setq at (+ at 1))
              (when (= (logand (wmem-read 8 src) 3) 3)
                (let ((cb (wmem-read 8 (+ src 1))))
                  (wmem-write 8 (+ ms-pkt-base at) (logand cb #xBF))
                  (setq at (+ at 1) from 2)
                  (when (logbitp 6 cb)
                    (loop (let ((p (wmem-read 8 (+ src from))))
                            (setq from (+ from 1))
                            (unless (= p 255) (return)))))))
              (dotimes (j (- head from)) (wmem-write 8 (+ ms-pkt-base at j) (wmem-read 8 (+ src from j))))
              (setq at (+ at (- head from)))
              (setq at (+ at (ms-put-size (+ ms-pkt-base at) (aref (opkt-size pk) (- count 1)))))
              (dotimes (j frames) (wmem-write 8 (+ ms-pkt-base at j) (wmem-read 8 (+ src head j))))
              (setq len frames)))
        (setq at (+ at len))))
    at))

(defun ms-same (n channels streams coupled)
  "1 when each output channel of the N samples at MS-OUT-BASE is its source channel from the single decoders"
  (declare (type u32 n channels streams coupled))
  (let ((map (oms-mapping *ms*)))
    (dotimes (c channels)
      (let* ((m (aref map c))
             (s (cond ((= m 255) 0) ((< m (* 2 coupled)) (ash m -1)) (t (- m coupled))))
             (k (if (and (/= m 255) (< m (* 2 coupled))) (logand m 1) 0))
             (ch (if (< s coupled) 2 1)))
        (declare (type u32 s k ch))
        (when (< s streams)
          (dotimes (i n)
            (let ((got (wmem-read 16 (+ ms-out-base (* 2 (+ (* i channels) c)))))
                  (want (if (= m 255) 0 (wmem-read 16 (+ ms-one-out (* s #x10000) (* 2 (+ (* i ch) k)))))))
              (unless (= got want) (return-from ms-same 0))))))))
  1)

(defun ms-packet (mode channels streams coupled buf)
  "the multistream packet of the streams' packets, written as a .bit packet (MODE \"bits\"), or decoded: its PCM
   to stdout (\"pcm\") or checked -> 0 when refused, else 1, plus 1 when the final range is the XOR of the
   encoders', plus 1 when each channel is its source from the single decoders"
  (declare (type u32 mode channels streams coupled buf))
  (let ((len (ms-build streams)) (rng 0))
    (declare (type u32 len rng))
    (dotimes (s streams) (setq rng (logxor rng (aref *ms-rng* s))))
    (when (= mode 98)                           ; "bits": the big-endian length and range, then the packet
      (mem-write 32 buf len) (mem-write 32 (+ buf 4) rng)
      (dotimes (j len) (mem-write 8 (+ buf 8 j) (wmem-read 8 (+ ms-pkt-base j))))
      (host-write-bytes buf (+ len 8))
      (return-from ms-packet 1))
    (let ((n (opus-ms-decode *ms* *pool* ms-pkt-base len ms-out-base 5760)) (r 1))
      (declare (type u32 r))
      (when (< n 0) (return-from ms-packet 0))
      (when (= (opus-ms-final-range *ms* *pool*) rng) (setq r 2))
      (if (= mode 112)                          ; "pcm"
          (progn
            (dotimes (j (* n channels 2)) (mem-write 8 (+ buf j) (wmem-read 8 (+ ms-out-base j))))
            (host-write-bytes buf (* n channels 2)))
          (let ((ok 1))
            (declare (type bit ok))
            (dotimes (s streams)
              (unless (= (opus-decode (aref *one* s) (+ ms-one-base (* s #x10000)) (aref *ms-len* s)
                                      (+ ms-one-out (* s #x10000)) 5760)
                         n)
                (setq ok 0)))
            (when (and (= ok 1) (= (ms-same n channels streams coupled) 1)) (setq r (+ r 1)))))
      r)))

(defun ms-run ()
  (let* ((mode-ea (stage-alloc 64)) (mode-len (host-arg 0 mode-ea 8)) (mode (if (> mode-len 0) (mem-read 8 mode-ea) 0))
         (rate (ms-arg-number 1)) (channels (ms-arg-number 2)) (streams (ms-arg-number 3))
         (coupled (ms-arg-number 4)) (limit (ms-arg-number 6)) (map-ea ms-out-base)
         (packets 0) (exact 0) (same 0) (refused 0) (files 0) (buf 0))
    (declare (type u32 mode rate channels streams coupled limit packets exact same refused files buf))
    (ms-map-arg 5 map-ea channels)
    (dotimes (s 255) (setf (aref (oms-dec *ms*) s) s))
    (let ((r (opus-ms-init *ms* *pool* rate channels streams coupled map-ea)))
      (unless (= r opus-ok)
        (host-write-string "opus-ms-init refused the layout: ") (host-write-dec r) (host-newline)
        (return-from ms-run nil)))
    (dotimes (s streams) (opus-init (aref *one* s) rate (if (< s coupled) 2 1)))
    ;; each file once, then each stream from its file's start
    (loop while (and (< files 64) (>= (host-arg (+ 7 files) (stage-alloc 64) 0) 0)) do
      (when (< (bit-load (+ 7 files)) 0) (return-from ms-run nil))
      (setf (aref *ms-fat* files) *bit-at* (aref *ms-fend* files) *bit-end*)
      (setq files (+ files 1)))
    (when (= files 0) (host-write-string "no .bit file") (host-newline) (return-from ms-run nil))
    (dotimes (s streams)
      (setf (aref *ms-at* s) (aref *ms-fat* (mod s files)) (aref *ms-end* s) (aref *ms-fend* (mod s files))))
    (setq buf (stage-alloc (* 5760 255 2)))
    (block packets
      (loop while (or (= limit 0) (< packets limit)) do
        (let ((samples (ms-next 0)) (skip 0))
          (declare (type u32 samples) (type bit skip))
          (when (= samples 0) (return-from packets))
          ;; packet k of each stream; when their lengths differ, no multistream packet
          (dotimes (s (- streams 1))
            (let ((r (ms-next (+ s 1))))
              (cond ((= r 0) (return-from packets)) ((/= r samples) (setq skip 1)))))
          (when (= skip 0)
            (setq packets (+ packets 1))
            (let ((r (ms-packet mode channels streams coupled buf)))
              (cond ((= r 0) (setq refused (+ refused 1)))
                    ((= r 3) (setq exact (+ exact 1) same (+ same 1)))
                    ((= r 2) (setq exact (+ exact 1)))))))))
    (when (= mode 99)                           ; "check"
      (host-write-udec packets) (host-write-string " packets, ") (host-write-udec exact)
      (host-write-string " with the XOR of the encoders' final ranges, ") (host-write-udec same)
      (host-write-string " equal to the single decoders, ") (host-write-udec refused) (host-write-string " refused")
      (host-newline))))

;;; ---- errors: the refusals of the reference, and the limits ----------------------------------------

(defun ms-say (what r)
  (declare (type s32 r))
  (host-write-string what) (host-write-string ": ") (host-write-dec r) (host-newline))

(defun ms-errors ()
  (let ((map ms-out-base) (pkt ms-pkt-base) (out (+ ms-out-base #x1000)))
    (dotimes (c 255) (wmem-write 8 (+ map c) c) (setf (aref (oms-dec *ms*) c) c))
    (ms-say "init, 0 channels" (opus-ms-init *ms* *pool* 48000 0 1 0 map))
    (ms-say "init, 256 channels" (opus-ms-init *ms* *pool* 48000 256 1 0 map))
    (ms-say "init, 0 streams" (opus-ms-init *ms* *pool* 48000 1 0 0 map))
    (ms-say "init, 2 coupled of 1 stream" (opus-ms-init *ms* *pool* 48000 2 1 2 map))
    (ms-say "init, 255 streams with 1 coupled (256 sources)" (opus-ms-init *ms* *pool* 48000 255 255 1 map))
    (ms-say "init, 256 streams" (opus-ms-init *ms* *pool* 48000 255 256 0 map))
    (ms-say "init, 128 streams with 128 coupled" (opus-ms-init *ms* *pool* 48000 255 128 128 map))
    (ms-say "init, a source past the streams (3 of 2 mono)" (opus-ms-init *ms* *pool* 48000 4 2 0 map))
    (ms-say "init, a rate of 44100" (opus-ms-init *ms* *pool* 44100 1 1 0 map))
    (ms-say "init, 255 mono streams" (opus-ms-init *ms* *pool* 48000 255 255 0 map))
    (ms-say "init, 128 streams with 127 coupled" (opus-ms-init *ms* *pool* 48000 255 128 127 map))
    ;; two mono streams of CELT-only silence frames of 20 ms: TOC #xF8 and the range coder's silence flag (#xFF #xFF)
    (ms-say "init, 2 mono streams" (opus-ms-init *ms* *pool* 48000 2 2 0 map))
    (wmem-write 8 pkt #xF8) (wmem-write 8 (+ pkt 1) 2) (wmem-write 8 (+ pkt 2) #xFF) (wmem-write 8 (+ pkt 3) #xFF)
    (wmem-write 8 (+ pkt 4) #xF8) (wmem-write 8 (+ pkt 5) #xFF) (wmem-write 8 (+ pkt 6) #xFF)
    (ms-say "decode, two silence frames" (opus-ms-decode *ms* *pool* pkt 7 out 960))
    (ms-say "decode, length 0" (opus-ms-decode *ms* *pool* pkt 0 out 960))
    (ms-say "decode, 2 bytes for 2 streams" (opus-ms-decode *ms* *pool* pkt 2 out 960))
    (ms-say "decode, the second stream missing" (opus-ms-decode *ms* *pool* pkt 4 out 960))
    (ms-say "decode, room for 959 samples" (opus-ms-decode *ms* *pool* pkt 7 out 959))
    (wmem-write 8 (+ pkt 1) 3)
    (ms-say "decode, the first stream's size past the packet" (opus-ms-decode *ms* *pool* pkt 4 out 960))
    (wmem-write 8 (+ pkt 1) 2)
    (wmem-write 8 (+ pkt 4) #xF0)                               ; 10 ms after 20 ms
    (ms-say "decode, the second stream of 10 ms" (opus-ms-decode *ms* *pool* pkt 7 out 960))
    (wmem-write 8 (+ pkt 4) #xF8) (wmem-write 8 pkt #xF0)       ; 20 ms after 10 ms: room for 10 ms only
    (ms-say "decode, the second stream of 20 ms after 10 ms" (opus-ms-decode *ms* *pool* pkt 7 out 960))))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (let ((mode-ea (stage-alloc 64)))
    (if (and (> (host-arg 0 mode-ea 8) 0) (= (mem-read 8 mode-ea) 101))   ; "errors"
        (ms-errors)
        (ms-run))))

#-ctil (main)
