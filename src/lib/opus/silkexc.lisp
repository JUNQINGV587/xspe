;;;; silkexc.lisp - the excitation of a SILK frame, its pulses ([RFC6716] 4.2.7.8).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The excitation is coded in shell blocks of 16 samples (a 10 ms frame at
;;;; 12 kHz has a half block at its end, which the decoder fills as a whole
;;;; one). The frame's rate level (4.2.7.8.1) selects the table of the pulse
;;;; count of each block (4.2.7.8.2), where the symbol 17 says that the
;;;; block has least significant bits: the count is read again from the
;;;; table of the last level, ten times at most. Shell coding (4.2.7.8.3)
;;;; splits each block's count in two, recursively, down to the samples.
;;;; Then each extra bit of each sample comes, most significant first
;;;; (4.2.7.8.4), then the sign of each sample that is not 0, from the
;;;; table of the frame type, the offset type and the block's count
;;;; (4.2.7.8.5). The reconstruction of the excitation from the pulses
;;;; (4.2.7.8.6) is part of the synthesis.
;;;;
;;;; The reference is silk_decode_pulses, silk_shell_decoder and
;;;; silk_decode_signs (silk/decode_pulses.c, shell_coder.c, code_signs.c) of
;;;; Appendix A. The tables are in gen/silktab.lisp.

(in-package :lib.opus)

(defconstant shell-length 16)          ; SHELL_CODEC_FRAME_LENGTH
(defconstant max-pulses 16)

(defun ec-dec-icdf2 (ec p)
  "ec_dec_icdf of the table {P, 0}, which silk_decode_signs makes for each block: 1 when the value is below
   the share of P"
  (declare (type ec ec) (type (unsigned-byte 8) p))
  (let* ((r (ash (ec-rng ec) -8)) (s (wrap 32 (* r p))) (d (ec-val ec)))
    (if (< d s)
        (progn (setf (ec-rng ec) s) (ec-normalize ec) 1)
        (progn (setf (ec-val ec) (wrap 32 (- d s)) (ec-rng ec) (wrap 32 (- (ec-rng ec) s)))
               (ec-normalize ec) 0))))

(defun shell-split (ec pulses at child p table)
  "decode_split: the count P of a part split in two, the first half's count from TABLE (an offset in
   *SILK-U8*); the halves into PULSES at AT and AT+CHILD"
  (declare (type ec ec) (type (simple-array (signed-byte 32) (336)) pulses) (type (unsigned-byte 16) at child)
           (type (signed-byte 32) p) (type (unsigned-byte 16) table))
  (if (> p 0)
      (let ((a (ec-dec-icdf ec *silk-u8* (+ table (aref *silk-u8* (+ silk-shell-code-table-offsets p))) 8)))
        (setf (aref pulses at) a (aref pulses (+ at child)) (- p a)))
      (setf (aref pulses at) 0 (aref pulses (+ at child)) 0)))

(defun shell-decode (ec pulses at p)
  "4.2.7.8.3 silk_shell_decoder: the 16 samples at AT of a block of P pulses. The counts of the halves, the
   quarters and the eighths are kept in the samples they will become, at the first sample of each part"
  (declare (type ec ec) (type (simple-array (signed-byte 32) (336)) pulses) (type (unsigned-byte 16) at)
           (type (signed-byte 32) p))
  ;; the reference's order: depth first, the first half before the second
  (shell-split ec pulses at 8 p silk-shell-code-table3)
  (dotimes (h 2)
    (let ((a (+ at (* 8 h))))
      (shell-split ec pulses a 4 (aref pulses a) silk-shell-code-table2)
      (dotimes (q 2)
        (let ((b (+ a (* 4 q))))
          (shell-split ec pulses b 2 (aref pulses b) silk-shell-code-table1)
          (dotimes (e 2)
            (let ((c (+ b (* 2 e))))
              (shell-split ec pulses c 1 (aref pulses c) silk-shell-code-table0))))))))

(defun silk-decode-pulses (c ec)
  "silk_decode_pulses: the excitation's pulses of the channel C's frame into its PULSES"
  (declare (type silk-ch c) (type ec ec))
  (let* ((pulses (sch-pulses c))
         (signal-type (sch-signal-type c))
         (rate-level (icdf ec (+ silk-rate-levels-icdf (* 9 (ash signal-type -1)))))
         (blocks (ceiling (sch-frame-length c) shell-length))
         (sums (sch-sums c))
         (shifts (sch-shifts c)))
    (dotimes (i blocks) (setf (aref shifts i) 0))
    ;; 4.2.7.8.2: the pulse count of each block, 17 for a block with LSBs
    (dotimes (i blocks)
      (setf (aref sums i) (icdf ec (+ silk-pulses-per-block-icdf (* 18 rate-level))))
      (loop while (= (aref sums i) (+ max-pulses 1)) do
        (setf (aref shifts i) (+ (aref shifts i) 1))
        (setf (aref sums i) (icdf ec (+ silk-pulses-per-block-icdf (* 18 9) (if (= (aref shifts i) 10) 1 0))))))
    ;; 4.2.7.8.3: the pulses of each block
    (dotimes (i blocks)
      (if (> (aref sums i) 0)
          (shell-decode ec pulses (* i shell-length) (aref sums i))
          (dotimes (k shell-length) (setf (aref pulses (+ (* i shell-length) k)) 0))))
    ;; 4.2.7.8.4: the LSBs
    (dotimes (i blocks)
      (let ((n (aref shifts i)))
        (when (> n 0)
          (dotimes (k shell-length)
            (let ((q (aref pulses (+ (* i shell-length) k))))
              (dotimes (j n) (setq q (+ (* q 2) (icdf ec silk-lsb-icdf))))
              (setf (aref pulses (+ (* i shell-length) k)) q)))
          (setf (aref sums i) (logior (aref sums i) (ash n 5))))))
    ;; 4.2.7.8.5 silk_decode_signs: the sign of each sample not 0
    (let ((tab (+ silk-sign-icdf (* 7 (+ (sch-quant-offset-type c) (* 2 signal-type))))))
      (dotimes (i (ash (+ (sch-frame-length c) (floor shell-length 2)) -4))
        (let ((p (aref sums i)))
          (when (> p 0)
            (let ((share (aref *silk-u8* (+ tab (min (logand p #x1F) 6)))))
              (dotimes (j shell-length)
                (let ((q (aref pulses (+ (* i shell-length) j))))
                  (when (> q 0)
                    ;; silk_dec_map: 0 is negative, 1 positive
                    (setf (aref pulses (+ (* i shell-length) j))
                          (* q (- (* 2 (ec-dec-icdf2 ec share)) 1)))))))))))))
