;;;; ym.lisp - the Mega Drive's YM2612: status register, timers A and B, 6-channel 4-op FM synthesis, DAC and 48 kHz mixer.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "Sound", [SPRITESMIND] YM2612 notes: the YM2612 is at
;;;; A04000h-A04003h (Z80 4000h-4003h): address and data ports for Part I
;;;; (channels 0-2, global regs 22h-2Bh) and Part II (channels 3-5).
;;;;
;;;; Timers A and B: one YM2612 sample is 144 of its clocks (1008 master
;;;; clocks); Timer A overflows every (1024 - N) x 1008 master clocks,
;;;; Timer B every (256 - N) x 16 x 1008 master clocks.
;;;;
;;;; FM synthesis: 6 channels x 4 operators (24 operators), 20-bit phase
;;;; accumulators, 10-bit ADSR envelope generators (0 loudest, 1023 silent),
;;;; 8 FM algorithms (0-7) with operator 0 self-feedback, L/R stereo panning,
;;;; and Channel 6 DAC mode (2Ah sample, 2Bh bit 7 enable).
;;;;
;;;; Mixer (AUDIO-CATCH-UP): advances the YM2612 (every 1008 master clocks)
;;;; and the SN76489 PSG (every 240 master clocks) and resamples to 48 kHz
;;;; stereo via AUDIO-PUT when *AUDIO-ON* is 1.

(in-package :sys.md)

(defconstant +ym-sample-clocks+ 1008)   ; master clocks per YM2612 sample (144 * 7)

;; Compile-time sine (1024 entries, signed 14-bit) and exp attenuation tables (1024 entries, 0..4096)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun make-ym-sin-list ()
    (loop for i below 1024
          collect (round (* 4095.0d0 (sin (/ (* 6.283185307179586d0 i) 1024.0d0))))))
  (defun make-ym-exp-list ()
    (loop for i below 1024
          collect (if (>= i 1000) 0 (round (* 4096.0d0 (expt 2.0d0 (/ (- i) 128.0d0))))))))

(defmacro define-ym-tables ()
  `(progn
     (declaim (type (simple-array (signed-byte 16) (1024)) *ym-sin*)
              (type (simple-array (unsigned-byte 16) (1024)) *ym-exp*))
     (defparameter *ym-sin*
       (make-array 1024 :element-type '(signed-byte 16) :initial-contents ',(make-ym-sin-list)))
     (defparameter *ym-exp*
       (make-array 1024 :element-type '(unsigned-byte 16) :initial-contents ',(make-ym-exp-list)))))

(define-ym-tables)

;; Rate-step table for EG (rate 0..63 -> attenuation increment per 3 YM samples)
(declaim (type (simple-array (unsigned-byte 8) (64)) *ym-eg-step*))
(defparameter *ym-eg-step*
  (make-array 64 :element-type '(unsigned-byte 8)
              :initial-contents
              '(0 0 0 0 1 1 1 1 1 1 1 1 1 1 1 1
                1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
                1 1 1 1 1 1 1 1 1 1 1 1 1 2 2 2
                2 3 4 5 6 8 10 12 16 20 24 32 48 64 96 128)))

(declaim (type (simple-array (unsigned-byte 8) (512)) *ym-reg*)
         (type u16 *ym-addr*) (type u8 *ym-status* *ym-ctl* *ym-dac* *ym-dac-on* *audio-on*)
         (type u64 *ym-a-next* *ym-b-next* *aud-master* *aud-acc* *ym-clk-acc* *psg-clk-acc*)
         (type u32 *ym-eg-cnt*)
         ;; Per-channel (6 channels)
         (type (simple-array (unsigned-byte 16) (6)) *ym-fnum*)
         (type (simple-array (unsigned-byte 8) (6)) *ym-blk* *ym-fnum-hi* *ym-alg* *ym-fb* *ym-pan*)
         (type (simple-array (signed-byte 16) (6)) *ym-fb0* *ym-fb1*)
         ;; Per-operator (24 operators: ch*4 + op, op 0..3 = S1, S2, S3, S4)
         (type (simple-array (unsigned-byte 32) (24)) *ym-phase*)
         (type (simple-array (unsigned-byte 16) (24)) *ym-eg*)
         (type (simple-array (unsigned-byte 8) (24)) *ym-eg-state* *ym-mul* *ym-tl* *ym-ar* *ym-d1r* *ym-d2r* *ym-d1l* *ym-rr*)
         (type s32 *ym-out-l* *ym-out-r*))

(defparameter *ym-reg* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-addr* 0)
(defparameter *ym-status* 0)
(defparameter *ym-ctl* 0)
(defparameter *ym-a-next* 0)
(defparameter *ym-b-next* 0)
(defparameter *ym-dac* #x80)
(defparameter *ym-dac-on* 0)
(defparameter *audio-on* 1)
(defparameter *aud-master* 0)
(defparameter *aud-acc* 0)
(defparameter *ym-clk-acc* 0)
(defparameter *psg-clk-acc* 0)
(defparameter *ym-eg-cnt* 0)
(defparameter *ym-out-l* 0)
(defparameter *ym-out-r* 0)

(defparameter *ym-fnum* (make-array 6 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *ym-blk* (make-array 6 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-fnum-hi* (make-array 6 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-alg* (make-array 6 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-fb* (make-array 6 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-pan* (make-array 6 :element-type '(unsigned-byte 8) :initial-element 3))
(defparameter *ym-fb0* (make-array 6 :element-type '(signed-byte 16) :initial-element 0))
(defparameter *ym-fb1* (make-array 6 :element-type '(signed-byte 16) :initial-element 0))

(defparameter *ym-phase* (make-array 24 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *ym-eg* (make-array 24 :element-type '(unsigned-byte 16) :initial-element 1023))
(defparameter *ym-eg-state* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 3))
(defparameter *ym-mul* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-tl* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 127))
(defparameter *ym-ar* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-d1r* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-d2r* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-d1l* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-rr* (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0))

;;; ---- timers A and B -------------------------------------------------------------------------------

(defun ym-a-period ()
  (* (- 1024 (logior (ash (aref *ym-reg* #x24) 2) (logand (aref *ym-reg* #x25) 3))) +ym-sample-clocks+))

(defun ym-b-period ()
  (* (- 256 (aref *ym-reg* #x26)) 16 +ym-sample-clocks+))

(defun ym-catch-up ()
  "the running timers' overflows up to now: their flags (when enabled) and their next overflow"
  (when (and (logbitp 0 *ym-ctl*) (>= *now* *ym-a-next*))
    (let ((p (ym-a-period)))
      (declare (type u64 p))
      (setq *ym-a-next* (+ *ym-a-next* (* p (+ (floor (- *now* *ym-a-next*) p) 1))))
      (when (logbitp 2 *ym-ctl*) (setq *ym-status* (logior *ym-status* 1)))))
  (when (and (logbitp 1 *ym-ctl*) (>= *now* *ym-b-next*))
    (let ((p (ym-b-period)))
      (declare (type u64 p))
      (setq *ym-b-next* (+ *ym-b-next* (* p (+ (floor (- *now* *ym-b-next*) p) 1))))
      (when (logbitp 3 *ym-ctl*) (setq *ym-status* (logior *ym-status* 2)))))
  nil)

(defun ym-ctl-write (v)
  "register 27h: a timer loaded from 0 to 1 starts, the reset bits clear the flags"
  (declare (type u8 v))
  (ym-catch-up)
  (when (and (logbitp 0 v) (not (logbitp 0 *ym-ctl*))) (setq *ym-a-next* (+ *now* (ym-a-period))))
  (when (and (logbitp 1 v) (not (logbitp 1 *ym-ctl*))) (setq *ym-b-next* (+ *now* (ym-b-period))))
  (when (logbitp 4 v) (setq *ym-status* (logand *ym-status* 2)))
  (when (logbitp 5 v) (setq *ym-status* (logand *ym-status* 1)))
  (setq *ym-ctl* (logand v #xCF))
  nil)

;;; ---- FM synthesis & key on/off --------------------------------------------------------------------

(defun ym-key-on (v)
  "register 28h: key on/off for channel V&7, operator mask bits 7..4 (S4..S1)"
  (declare (type u8 v))
  (let ((c (logand v 3)))
    (declare (type u8 c))
    (when (< c 3)
      (let ((ch (+ c (if (logbitp 2 v) 3 0))))
        (declare (type u8 ch))
        (dotimes (op 4)
          (let ((idx (+ (* ch 4) op))
                (on (logbitp (+ 4 op) v)))
            (declare (type u8 idx))
            (if on
                (when (= (aref *ym-eg-state* idx) 3)
                  (setf (aref *ym-phase* idx) 0
                        (aref *ym-eg-state* idx) 0)
                  (when (>= (aref *ym-ar* idx) 31)
                    (setf (aref *ym-eg* idx) 0 (aref *ym-eg-state* idx) 1)))
                (setf (aref *ym-eg-state* idx) 3)))))))
  nil)

(defun ym-op-write (part reg v)
  "operator register 30h..9Fh in PART (0 or 1)"
  (declare (type u8 part reg v))
  (let ((c (logand reg 3)))
    (declare (type u8 c))
    (when (< c 3)
      ;; YM2612 slot order in register offsets: +0=S1(0), +4=S3(2), +8=S2(1), +12=S4(3)
      (let* ((slot (case (logand (ash reg -2) 3) (0 0) (1 2) (2 1) (t 3)))
             (idx (+ (* (+ c (* part 3)) 4) slot)))
        (declare (type u8 slot idx))
        (case (logand reg #xF0)
          (#x30 (setf (aref *ym-mul* idx) (logand v #x0F)))
          (#x40 (setf (aref *ym-tl* idx) (logand v #x7F)))
          (#x50 (setf (aref *ym-ar* idx) (logand v #x1F)))
          (#x60 (setf (aref *ym-d1r* idx) (logand v #x1F)))
          (#x70 (setf (aref *ym-d2r* idx) (logand v #x1F)))
          (#x80 (let ((sl (ash v -4)))
                  (declare (type u8 sl))
                  (setf (aref *ym-d1l* idx) (if (= sl 15) 31 sl)
                        (aref *ym-rr* idx) (logand v #x0F))))
          (t nil)))))
  nil)

(defun ym-ch-write (part reg v)
  "channel register A0h..B7h in PART (0 or 1)"
  (declare (type u8 part reg v))
  (let ((c (logand reg 3)))
    (declare (type u8 c))
    (when (< c 3)
      (let ((ch (+ c (* part 3))))
        (declare (type u8 ch))
        (case (logand reg #xFC)
          (#xA4 (setf (aref *ym-fnum-hi* ch) v))
          (#xA0 (let ((hi (aref *ym-fnum-hi* ch)))
                  (declare (type u8 hi))
                  (setf (aref *ym-fnum* ch) (logior v (ash (logand hi 7) 8))
                        (aref *ym-blk* ch) (logand (ash hi -3) 7))))
          (#xB0 (setf (aref *ym-alg* ch) (logand v 7)
                      (aref *ym-fb* ch) (logand (ash v -3) 7)))
          (#xB4 (setf (aref *ym-pan* ch) (ash v -6)))
          (t nil)))))
  nil)

(defun ym-step-eg (idx)
  "advance operator IDX's envelope generator"
  (declare (type u8 idx))
  (let ((st (aref *ym-eg-state* idx)) (eg (aref *ym-eg* idx)))
    (declare (type u8 st) (type u16 eg))
    (case st
      (0 (let ((r (* (aref *ym-ar* idx) 2)))
           (declare (type u8 r))
           (when (> r 0)
             (let* ((inc (aref *ym-eg-step* (min r 63)))
                    (delta (max 1 (ash (* eg inc) -4))))
               (declare (type u8 inc) (type u32 delta))
               (if (<= eg delta)
                   (setf (aref *ym-eg* idx) 0 (aref *ym-eg-state* idx) 1)
                   (setf (aref *ym-eg* idx) (- eg delta)))))))
      (1 (let ((r (* (aref *ym-d1r* idx) 2)) (sl (ash (aref *ym-d1l* idx) 5)))
           (declare (type u8 r) (type u16 sl))
           (when (> r 0)
             (let ((next (min 1023 (+ eg (aref *ym-eg-step* (min r 63))))))
               (declare (type u16 next))
               (setf (aref *ym-eg* idx) next)
               (when (>= next sl) (setf (aref *ym-eg-state* idx) 2))))))
      (2 (let ((r (* (aref *ym-d2r* idx) 2)))
           (declare (type u8 r))
           (when (> r 0)
             (setf (aref *ym-eg* idx) (min 1023 (+ eg (aref *ym-eg-step* (min r 63))))))))
      (t (let ((r (+ (* (aref *ym-rr* idx) 4) 2)))
           (declare (type u8 r))
           (setf (aref *ym-eg* idx) (min 1023 (+ eg (aref *ym-eg-step* (min r 63)))))))))
  nil)

(defun ym-op-eval (idx mod-in)
  "evaluate operator IDX with phase modulation MOD-IN -> signed 14-bit sample"
  (declare (type u8 idx) (type s32 mod-in))
  (let ((att (min 1023 (+ (aref *ym-eg* idx) (ash (aref *ym-tl* idx) 3)))))
    (declare (type u16 att))
    (if (>= att 1000)
        0
        (let* ((ph (logand (+ (ash (aref *ym-phase* idx) -10) mod-in) #x3FF))
               (s (aref *ym-sin* ph))
               (e (aref *ym-exp* att)))
          (declare (type u16 ph e) (type s16 s))
          (ash (* s e) -12)))))

(defun ym-step-sample ()
  "advance YM2612 by one FM sample (1008 master clocks) and update *YM-OUT-L*, *YM-OUT-R*"
  (setq *ym-eg-cnt* (+ *ym-eg-cnt* 1))
  (let ((do-eg (= (mod *ym-eg-cnt* 3) 0))
        (out-l 0) (out-r 0))
    (declare (type s32 out-l out-r))
    (dotimes (ch 6)
      (let* ((fnum (aref *ym-fnum* ch)) (blk (aref *ym-blk* ch))
             (base-inc (ash fnum blk))
             (base (* ch 4)))
        (declare (type u16 fnum) (type u8 blk base) (type u32 base-inc))
        (dotimes (op 4)
          (let* ((idx (+ base op))
                 (mul (aref *ym-mul* idx))
                 (inc (if (= mul 0) (ash base-inc -1) (* base-inc mul))))
            (declare (type u8 idx mul) (type u32 inc))
            (setf (aref *ym-phase* idx) (logand (+ (aref *ym-phase* idx) inc) #xFFFFF))
            (when do-eg (ym-step-eg idx))))
        (let ((sample 0))
          (declare (type s32 sample))
          (if (and (= ch 5) (= *ym-dac-on* 1))
              (setq sample (ash (- *ym-dac* 128) 5))
              (let* ((fb (aref *ym-fb* ch))
                     (fbin (if (= fb 0) 0 (ash (+ (aref *ym-fb0* ch) (aref *ym-fb1* ch)) (- fb 10))))
                     (o0 (ym-op-eval base fbin)))
                (declare (type u8 fb) (type s32 fbin o0))
                (setf (aref *ym-fb1* ch) (aref *ym-fb0* ch) (aref *ym-fb0* ch) o0)
                (let ((alg (aref *ym-alg* ch)))
                  (declare (type u8 alg))
                  (case alg
                    (0 (let* ((o1 (ym-op-eval (+ base 1) (ash o0 -2)))
                              (o2 (ym-op-eval (+ base 2) (ash o1 -2)))
                              (o3 (ym-op-eval (+ base 3) (ash o2 -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample o3)))
                    (1 (let* ((o1 (ym-op-eval (+ base 1) 0))
                              (o2 (ym-op-eval (+ base 2) (ash (+ o0 o1) -2)))
                              (o3 (ym-op-eval (+ base 3) (ash o2 -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample o3)))
                    (2 (let* ((o1 (ym-op-eval (+ base 1) 0))
                              (o2 (ym-op-eval (+ base 2) (ash o1 -2)))
                              (o3 (ym-op-eval (+ base 3) (ash (+ o0 o2) -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample o3)))
                    (3 (let* ((o1 (ym-op-eval (+ base 1) (ash o0 -2)))
                              (o2 (ym-op-eval (+ base 2) 0))
                              (o3 (ym-op-eval (+ base 3) (ash (+ o1 o2) -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample o3)))
                    (4 (let* ((o1 (ym-op-eval (+ base 1) (ash o0 -2)))
                              (o2 (ym-op-eval (+ base 2) 0))
                              (o3 (ym-op-eval (+ base 3) (ash o2 -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample (+ o1 o3))))
                    (5 (let* ((o1 (ym-op-eval (+ base 1) (ash o0 -2)))
                              (o2 (ym-op-eval (+ base 2) (ash o0 -2)))
                              (o3 (ym-op-eval (+ base 3) (ash o0 -2))))
                         (declare (type s32 o1 o2 o3))
                         (setq sample (+ o1 o2 o3))))
                    (6 (let* ((o1 (ym-op-eval (+ base 1) (ash o0 -2)))
                              (o2 (ym-op-eval (+ base 2) 0))
                              (o3 (ym-op-eval (+ base 3) 0)))
                         (declare (type s32 o1 o2 o3))
                         (setq sample (+ o1 o2 o3))))
                    (t (let* ((o1 (ym-op-eval (+ base 1) 0))
                              (o2 (ym-op-eval (+ base 2) 0))
                              (o3 (ym-op-eval (+ base 3) 0)))
                         (declare (type s32 o1 o2 o3))
                         (setq sample (+ o0 o1 o2 o3))))))))
          (let ((pan (aref *ym-pan* ch)))
            (declare (type u8 pan))
            (when (logbitp 1 pan) (setq out-l (+ out-l sample)))
            (when (logbitp 0 pan) (setq out-r (+ out-r sample)))))))
    (setq *ym-out-l* out-l *ym-out-r* out-r))
  nil)

(defun audio-catch-up ()
  "advance YM2612 and PSG to *NOW* and emit 48 kHz stereo samples when *AUDIO-ON* is 1"
  (when (> *now* *aud-master*)
    (let ((delta (- *now* *aud-master*)))
      (declare (type u64 delta))
      (setq *aud-master* *now*)
      (when (= *audio-on* 1)
        (let ((hz (if (= *pal* 1) 53203424 53693175)))
          (declare (type u64 hz))
          (setq *ym-clk-acc* (+ *ym-clk-acc* delta)
                *psg-clk-acc* (+ *psg-clk-acc* delta)
                *aud-acc* (+ *aud-acc* (* delta 48000)))
          (loop while (>= *ym-clk-acc* +ym-sample-clocks+) do
            (setq *ym-clk-acc* (- *ym-clk-acc* +ym-sample-clocks+))
            (ym-step-sample))
          (loop while (>= *psg-clk-acc* +psg-clocks+) do
            (setq *psg-clk-acc* (- *psg-clk-acc* +psg-clocks+))
            (psg-step-one))
          (loop while (>= *aud-acc* hz) do
            (setq *aud-acc* (- *aud-acc* hz))
            (let* ((psg (psg-sample))
                   (l (/ (float (max -32767 (min 32767 (+ *ym-out-l* psg))) 1.0) 32768.0))
                   (r (/ (float (max -32767 (min 32767 (+ *ym-out-r* psg))) 1.0) 32768.0)))
              (declare (type s32 psg))
              (audio-put l r)))))))
  nil)

;;; ---- YM2612 ports ---------------------------------------------------------------------------------

(defun ym-read (a)
  "a read of port A (0-3): the status"
  (declare (type u32 a) (ignore a))
  (ym-catch-up)
  *ym-status*)

(defun ym-write (a v)
  "port A (0-3) written with V: 0 and 2 an address of part I and II, 1 and 3 a data write"
  (declare (type u32 a) (type u8 v))
  (audio-catch-up)
  (case (logand a 3)
    (0 (setq *ym-addr* v))
    (2 (setq *ym-addr* (+ #x100 v)))
    (t (let* ((part (if (= (logand a 3) 3) 1 0))
              (reg (logand *ym-addr* #xFF))
              (r (logior reg (if (= part 1) #x100 0))))
         (declare (type u8 part reg) (type u16 r))
         (setf (aref *ym-reg* r) v)
         (cond ((and (= part 0) (= reg #x27)) (ym-ctl-write v))
               ((and (= part 0) (= reg #x28)) (ym-key-on v))
               ((and (= part 0) (= reg #x2A)) (setq *ym-dac* v))
               ((and (= part 0) (= reg #x2B)) (setq *ym-dac-on* (if (logbitp 7 v) 1 0)))
               ((and (>= reg #x30) (< reg #xA0)) (ym-op-write part reg v))
               ((and (>= reg #xA0) (< reg #xB8)) (ym-ch-write part reg v))
               (t nil)))))
  nil)

(defun ym-power-on ()
  (dotimes (k 512) (setf (aref *ym-reg* k) 0))
  (dotimes (ch 6)
    (setf (aref *ym-fnum* ch) 0 (aref *ym-blk* ch) 0 (aref *ym-fnum-hi* ch) 0
          (aref *ym-alg* ch) 0 (aref *ym-fb* ch) 0 (aref *ym-pan* ch) 3
          (aref *ym-fb0* ch) 0 (aref *ym-fb1* ch) 0))
  (dotimes (op 24)
    (setf (aref *ym-phase* op) 0 (aref *ym-eg* op) 1023 (aref *ym-eg-state* op) 3
          (aref *ym-mul* op) 0 (aref *ym-tl* op) 127 (aref *ym-ar* op) 0
          (aref *ym-d1r* op) 0 (aref *ym-d2r* op) 0 (aref *ym-d1l* op) 0 (aref *ym-rr* op) 0))
  (setq *ym-addr* 0 *ym-status* 0 *ym-ctl* 0 *ym-a-next* 0 *ym-b-next* 0
        *ym-dac* #x80 *ym-dac-on* 0 *aud-master* 0 *aud-acc* 0 *ym-clk-acc* 0 *psg-clk-acc* 0
        *ym-eg-cnt* 0 *ym-out-l* 0 *ym-out-r* 0)
  nil)
