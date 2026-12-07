;;;; packet.lisp - an Opus packet's TOC byte and its frames ([RFC6716] 3, Appendix B).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A packet starts with its TOC byte (3.1): the configuration (the mode,
;;;; the bandwidth and the frame size, Table 2) in bits 3 to 7, the stereo
;;;; flag in bit 2, and the code of its framing in bits 0 and 1 (3.2): one
;;;; frame (code 0), two of equal size (1), two of sizes given (2), or a
;;;; frame count byte and 1 to 48 frames, of equal or given sizes, with
;;;; padding (3). A frame's size is one byte below 252, else two:
;;;; 4*second + first (3.2.1). Padding is a run of bytes, 255 standing for
;;;; 254 and another byte (3.2.5); RFC 8251 section 4 has the parse take it
;;;; from what is left of the packet as it goes, so a huge count of padding
;;;; makes what is left negative and the packet invalid, never a wrap.
;;;;
;;;; 3.4 lists what makes a packet malformed ([R1] to [R7]); the decoder
;;;; refuses such a packet with OPUS-E-INVALID-PACKET. Self-delimited framing
;;;; (Appendix B, for each stream of a multistream packet but the last)
;;;; gives the size of the last frame (of every frame, for equal sizes)
;;;; explicitly.
;;;;
;;;; The reference is opus_packet_parse_impl, parse_size,
;;;; opus_packet_get_samples_per_frame, opus_packet_get_bandwidth and
;;;; opus_decoder_get_nb_samples in src/opus_decoder.c of Appendix A, with
;;;; RFC 8251's change of the padding.

(in-package :lib.opus)

;;; ---- results: libopus's numbers (include/opus_defines.h), which hwopus maps to its own ----------

(defconstant opus-ok 0)
(defconstant opus-e-bad-arg -1)
(defconstant opus-e-buffer-too-small -2)
(defconstant opus-e-invalid-packet -4)

;;; ---- the TOC byte (3.1, Table 2) -----------------------------------------------------------------

(defconstant mode-silk 0)
(defconstant mode-hybrid 1)
(defconstant mode-celt 2)

;; the bandwidths, as the reference numbers them less 1101 (OPUS_BANDWIDTH_NARROWBAND): NB, MB, WB, SWB, FB
(defconstant bw-nb 0)
(defconstant bw-mb 1)
(defconstant bw-wb 2)
(defconstant bw-swb 3)
(defconstant bw-fb 4)

(defun toc-mode (toc)
  "the mode of configurations 0-11 (SILK-only), 12-15 (hybrid), 16-31 (CELT-only)"
  (declare (type u8 toc))
  (cond ((logbitp 7 toc) mode-celt) ((= (logand toc #x60) #x60) mode-hybrid) (t mode-silk)))

(defun toc-bandwidth (toc)
  "opus_packet_get_bandwidth: the audio bandwidth of Table 2 (CELT has no MB: its 1 is NB)"
  (declare (type u8 toc))
  (cond ((logbitp 7 toc) (let ((b (+ bw-mb (logand (ash toc -5) 3)))) (if (= b bw-mb) bw-nb b)))
        ((= (logand toc #x60) #x60) (if (logbitp 4 toc) bw-fb bw-swb))
        (t (+ bw-nb (logand (ash toc -5) 3)))))

(defun toc-frame-samples (toc fs)
  "opus_packet_get_samples_per_frame: a frame's samples at the rate FS"
  (declare (type u8 toc) (type (unsigned-byte 32) fs))
  (cond ((logbitp 7 toc) (floor (ash fs (logand (ash toc -3) 3)) 400))
        ((= (logand toc #x60) #x60) (if (logbitp 3 toc) (floor fs 50) (floor fs 100)))
        (t (let ((a (logand (ash toc -3) 3)))
             (if (= a 3) (floor (* fs 60) 1000) (floor (ash fs a) 100))))))

(defun toc-stereo (toc)
  "1 for a stereo packet"
  (declare (type u8 toc))
  (ldb (byte 1 2) toc))

;;; ---- the frames (3.2) ---------------------------------------------------------------------------

;; a packet as OPUS-PARSE leaves it
(defstruct (opkt (:conc-name opkt-))
  (toc 0 :type (unsigned-byte 8))
  (count 0 :type (unsigned-byte 8))
  (off (make-array 48 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (48)))   ; each frame's first byte, from the packet's
  (size (make-array 48 :element-type '(unsigned-byte 16) :initial-element 0)
   :type (simple-array (unsigned-byte 16) (48)))
  (end 0 :type (unsigned-byte 32)))                ; past the last frame: the next stream's packet

(defun parse-size (ea len)
  "3.2.1 parse_size: the size coded at EA, with LEN bytes left -> 4*size + its bytes (1 or 2), or -1"
  (declare (type (unsigned-byte 64) ea) (type (signed-byte 32) len))
  (cond ((< len 1) -1)
        ((< (wmem-read 8 ea) 252) (+ (* 4 (wmem-read 8 ea)) 1))
        ((< len 2) -1)
        (t (+ (* 4 (+ (* 4 (wmem-read 8 (+ ea 1))) (wmem-read 8 ea))) 2))))

;; (with-size (size bytes) (ea len) body): BODY with the size at EA and its bytes, or the packet refused when
;; there is none or it is larger than LEN less its bytes
(defmacro with-size ((size bytes) (ea len) &body body)
  (let ((p (gensym "P")))
    `(let ((,p (parse-size ,ea ,len)))
       (when (< ,p 0) (return-from parse opus-e-invalid-packet))
       (let ((,size (ash ,p -2)) (,bytes (logand ,p 3)))
         ,@body))))

(defun opus-parse (pk ea len self-delimited)
  "opus_packet_parse_impl: the TOC and frames of the LEN bytes at EA (LEN >= 1) into PK -> the frame count, or
   OPUS-E-INVALID-PACKET"
  (declare (type opkt pk) (type (unsigned-byte 64) ea) (type (integer 1 #x7FFFFFFF) len)
           (type (unsigned-byte 1) self-delimited))
  (let* ((framesize (toc-frame-samples (wmem-read 8 ea) 48000))
         (toc (wmem-read 8 ea))
         (at 1)                         ; the next byte, from EA
         (len (- len 1))
         (last-size len)
         (count 1)
         (cbr 0)
         (sizes (opkt-size pk)))
    (declare (type (signed-byte 32) len last-size at) (type (unsigned-byte 8) count) (type (unsigned-byte 1) cbr))
    (block parse
      (case (logand toc 3)
        (0)
        (1 (setq count 2 cbr 1)
           (when (= self-delimited 0)
             (when (logbitp 0 len) (return-from parse opus-e-invalid-packet))
             (setq last-size (floor len 2))))
        (2 (setq count 2)
           (with-size (size bytes) ((+ ea at) len)
             (setq len (- len bytes))
             (when (> size len) (return-from parse opus-e-invalid-packet))
             (setf (aref sizes 0) size)
             (setq at (+ at bytes) last-size (- len size))))
        (t (when (< len 1) (return-from parse opus-e-invalid-packet))
           (let ((ch (wmem-read 8 (+ ea at))))
             (setq at (+ at 1) count (logand ch #x3F))
             (when (or (= count 0) (> (* framesize count) 5760)) (return-from parse opus-e-invalid-packet))
             (setq len (- len 1))
             ;; padding (3.2.5), taken from LEN as it is read (RFC 8251 section 4)
             (when (logbitp 6 ch)
               (loop
                 (when (<= len 0) (return-from parse opus-e-invalid-packet))
                 (let ((p (wmem-read 8 (+ ea at))))
                   (setq at (+ at 1) len (- len 1))
                   (setq len (- len (if (= p 255) 254 p)))
                   (unless (= p 255) (return)))))
             (when (< len 0) (return-from parse opus-e-invalid-packet))
             (setq cbr (if (logbitp 7 ch) 0 1))
             (cond ((= cbr 0)
                    (setq last-size len)
                    (dotimes (i (- count 1))
                      (with-size (size bytes) ((+ ea at) len)
                        (setq len (- len bytes))
                        (when (> size len) (return-from parse opus-e-invalid-packet))
                        (setf (aref sizes i) size)
                        (setq at (+ at bytes) last-size (- last-size bytes size))))
                    (when (< last-size 0) (return-from parse opus-e-invalid-packet)))
                   ((= self-delimited 0)
                    (setq last-size (floor len count))
                    (unless (= (* last-size count) len) (return-from parse opus-e-invalid-packet)))))))
      (if (= self-delimited 1)
          ;; Appendix B: the last frame's size is coded too, and for equal sizes it is every frame's
          (with-size (size bytes) ((+ ea at) len)
            (setq len (- len bytes))
            (when (> size len) (return-from parse opus-e-invalid-packet))
            (setf (aref sizes (- count 1)) size)
            (setq at (+ at bytes))
            (if (= cbr 1)
                (progn (when (> (* size count) len) (return-from parse opus-e-invalid-packet))
                       (dotimes (i (- count 1)) (setf (aref sizes i) size)))
                (when (> size last-size) (return-from parse opus-e-invalid-packet))))
          ;; [R2]: a size not coded (the last frame's, or each of equal sizes) is at most 1275
          (progn (when (> last-size 1275) (return-from parse opus-e-invalid-packet))
                 (if (= cbr 1)
                     (dotimes (i count) (setf (aref sizes i) last-size))
                     (setf (aref sizes (- count 1)) last-size))))
      (dotimes (i count)
        (setf (aref (opkt-off pk) i) at)
        (setq at (+ at (aref sizes i))))
      (setf (opkt-toc pk) toc (opkt-count pk) count (opkt-end pk) at)
      count)))

(defun opus-samples (ea len rate)
  "opus_decoder_get_nb_samples: the samples a channel that the LEN bytes at EA give at RATE, from the TOC and the
   frame count alone -> 0 for no packet, a code 3 packet with no count byte, a count of 0, or above 120 ms"
  (declare (type (unsigned-byte 64) ea) (type (unsigned-byte 32) len rate))
  (if (= len 0)
      0
      (let* ((toc (wmem-read 8 ea))
             (count (case (logand toc 3)
                      (0 1)
                      ((1 2) 2)
                      (t (if (< len 2) 0 (logand (wmem-read 8 (+ ea 1)) #x3F)))))
             (samples (* count (toc-frame-samples toc rate))))
        (if (> (* samples 25) (* rate 3)) 0 samples))))
