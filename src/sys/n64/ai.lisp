;;;; ai.lisp - the audio interface: a two-buffer DMA FIFO from RDRAM to the DAC, its rate, the audio out.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/interfaces/ai.c ([N64BREW] "Audio Interface"). At
;;;; 0450_0000h:
;;;;
;;;;   00h AI_DRAM_ADDR  (W) the next buffer's start, 8-byte aligned
;;;;   04h AI_LEN        (W) queue a buffer of this length; (R) the bytes left
;;;;   08h AI_CONTROL    (W) bit 0 enables DMA
;;;;   0Ch AI_STATUS     (R) 31 full, 30 busy, 25 DMA enabled, 0 full;
;;;;                     (W) acknowledges the AI interrupt
;;;;   10h AI_DACRATE    (W) the sample rate is the VI clock / (DACRATE + 1)
;;;;   14h AI_BITRATE    (W) the serial bit clock's divider
;;;;
;;;; Every register but AI_STATUS reads as AI_LEN. The FIFO holds two
;;;; buffers of 16-bit big-endian stereo samples; a buffer that starts to
;;;; play raises the AI interrupt (the game then queues the next), and
;;;; plays for its frames at the rate; a third buffer while two are held
;;;; is dropped. AI_LEN counts down in proportion to the time played.
;;;;
;;;; The out: when a buffer starts, its samples go to the platform
;;;; (host-audio-block, -period, src/lib/hosts.lisp), resampled from the
;;;; AI's rate to the platform's 48 kHz by linear interpolation (the phase
;;;; carried from buffer to buffer), 256 frames a block, unless audio is
;;;; off (*AUDIO-ON* 0).
;;;;
;;;; LLE only: nothing.

(in-package :sys.n64)

(declaim (type u32 *ai-dram* *ai-control* *ai-dacrate* *ai-bitrate* *ai-out-buf* *ai-out-n* *ai-last*)
         (type (simple-array (unsigned-byte 32) (4)) *ai-fifo*)
         (type u8 *ai-count* *audio-on*)
         (type u64 *ai-started* *ai-duration* *ai-pos* *ai-periods*))
(defparameter *ai-dram* 0)
(defparameter *ai-control* 0)
(defparameter *ai-dacrate* 0)
(defparameter *ai-bitrate* 0)
(defparameter *ai-fifo* (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0))  ; addr len, addr len
(defparameter *ai-count* 0)            ; buffers held: 0, 1 or 2 (the first playing)
(defparameter *ai-started* 0)          ; the cycle the playing buffer started
(defparameter *ai-duration* 0)         ; its length in PClocks
(defparameter *audio-on* 1)
(defparameter *ai-out-buf* 0)          ; staging: a block of 256 frames, f32 stereo
(defparameter *ai-out-n* 0)
(defparameter *ai-pos* 0)              ; the resampler's place in the buffer, input frames in 16.16
(defparameter *ai-last* 0)             ; the last input frame (L in the high half, R in the low)
(defparameter *ai-periods* 0)

(defun ai-reset ()
  (setq *ai-dram* 0 *ai-control* 0 *ai-dacrate* 0 *ai-bitrate* 0 *ai-count* 0 *ai-started* 0 *ai-duration* 0
        *ai-pos* 0 *ai-last* 0 *ai-out-n* 0)
  (dotimes (i 4) (setf (aref *ai-fifo* i) 0))
  nil)

(defun ai-rate ()
  "the sample rate, Hz"
  (max 1 (floor (vi-clock-hz) (+ *ai-dacrate* 1))))

(defun ai-out-frame (l r)
  "a 48 kHz stereo frame to the platform's block"
  (declare (type (signed-byte 32) l r))
  (let ((ea (+ *ai-out-buf* (* 8 *ai-out-n*))))
    (mem-write 32 ea (f32-bits (/ (float l 1.0) 32768.0)))
    (mem-write 32 (+ ea 4) (f32-bits (/ (float r 1.0) 32768.0))))
  (setq *ai-out-n* (+ *ai-out-n* 1))
  (when (>= *ai-out-n* 256)
    (host-audio-block 0 *ai-out-buf* 2 #x3F800000)
    (host-audio-period *ai-periods*)
    (setq *ai-periods* (+ *ai-periods* 1) *ai-out-n* 0))
  nil)

(defun ai-deliver (addr len)
  "the buffer's samples, resampled to 48 kHz, to the platform"
  (declare (type u32 addr len))
  (when (and (= *audio-on* 1) (> len 0) (<= (+ addr len) *rdram-size*))
    (when (= *ai-out-buf* 0) (setq *ai-out-buf* (stage-alloc 2048)))
    (let* ((frames (ash len -2)) (step (floor (* (ai-rate) 65536) 48000)))
      (declare (type u64 frames step))
      (loop while (< (ash *ai-pos* -16) frames) do
        (let* ((i (ash *ai-pos* -16)) (f (logand *ai-pos* #xFFFF))
               (prev (if (= i 0) *ai-last* (mem-read 32 (+ addr (* 4 (- i 1))))))
               (cur (mem-read 32 (+ addr (* 4 i))))
               (l0 (sext 16 (ash prev -16))) (r0 (sext 16 (logand prev #xFFFF)))
               (l1 (sext 16 (ash cur -16))) (r1 (sext 16 (logand cur #xFFFF))))
          (declare (type u64 i) (type u32 prev cur) (type (signed-byte 32) f l0 r0 l1 r1))
          ;; between the frame before I and frame I
          (ai-out-frame (+ l0 (ash (* (- l1 l0) f) -16)) (+ r0 (ash (* (- r1 r0) f) -16)))
          (setq *ai-pos* (+ *ai-pos* step))))
      (setq *ai-pos* (- *ai-pos* (ash frames 16))
            *ai-last* (mem-read 32 (+ addr (* 4 (- frames 1)))))))
  nil)

(defun ai-start ()
  "the buffer at the FIFO's head starts to play"
  (let ((len (aref *ai-fifo* 1)))
    (setq *ai-started* *now*
          *ai-duration* (max 1 (floor (* (ash len -2) +cpu-hz+) (ai-rate))))
    (sched-in ev-ai-buffer *ai-duration*)
    (ai-deliver (aref *ai-fifo* 0) len)
    (mi-raise +mi-ai+)))

(defun ai-buffer-event ()
  "the playing buffer ended: the next one, if any, starts"
  (when (> *ai-count* 0)
    (setf (aref *ai-fifo* 0) (aref *ai-fifo* 2) (aref *ai-fifo* 1) (aref *ai-fifo* 3))
    (setq *ai-count* (- *ai-count* 1))
    (when (> *ai-count* 0) (ai-start)))
  nil)

(defun ai-remaining ()
  "AI_LEN as read: the playing buffer's bytes not yet played, 8-byte aligned"
  (if (or (= *ai-count* 0) (= *ai-duration* 0) (>= (- *now* *ai-started*) *ai-duration*))
      0
      (logand (floor (* (aref *ai-fifo* 1) (- *ai-duration* (- *now* *ai-started*))) *ai-duration*)
              #xFFFFFFF8)))

(defun ai-read (p)
  (declare (type u32 p))
  (if (= (ash (logand p #x1F) -2) 3)
      (let ((full (if (>= *ai-count* 2) 1 0)))
        (logior (ash full 31) (if (> *ai-count* 0) #x40000000 0) (ash (logand *ai-control* 1) 25) full))
      (ai-remaining)))

(defun ai-write (p v)
  (declare (type u32 p v))
  (case (ash (logand p #x1F) -2)
    (0 (setq *ai-dram* (logand v #x00FFFFF8)))
    (1 (let ((len (logand v #x0003FFF8)))
         (cond ((= len 0) nil)
               ((>= *ai-count* 2) (say 2 "ai: a buffer queued while the FIFO is full, dropped"))
               (t (setf (aref *ai-fifo* (* 2 *ai-count*)) *ai-dram* (aref *ai-fifo* (+ (* 2 *ai-count*) 1)) len)
                  (setq *ai-count* (+ *ai-count* 1))
                  (when (= *ai-count* 1) (ai-start))))))
    (2 (setq *ai-control* (logand v 1)))
    (3 (mi-clear +mi-ai+))
    (4 (setq *ai-dacrate* (logand v #x3FFF)))
    (5 (setq *ai-bitrate* (logand v #xF)))
    (t nil))
  nil)
