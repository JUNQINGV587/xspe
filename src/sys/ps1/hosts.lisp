;;;; hosts.lisp - the host interfaces the PS1 uses: pads, audio.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The platform already provides these to the PS3 machine (the unix
;;;; resolute's pads and audio sink, src/sys/ps3/lv2/hosts.lisp and
;;;; audio.lisp); a host function's C name has no package (docs/ctil.md,
;;;; "Resolutes"), so the PS1 declares the ones it calls again here, with the
;;;; same signatures, without loading the PS3's areas. The reference bodies
;;;; are those areas' references, reduced to what the PS1 needs.

(in-package :sys.ps1)

;;; ---- pads (unix: a pad script, the control mode, else SDL 3) -------------------------------

;; pad PORT: bit 32 set when connected, bits 0-15 the digital buttons in
;; the order of the PS1 pad's switch halfword, active high: 0 select, 1 L3,
;; 2 R3, 3 start, 4 up, 5 right, 6 down, 7 left, 8 L2, 9 R2, 10 L1, 11 R1,
;; 12 triangle, 13 circle, 14 cross, 15 square ([PSXSPX] "Controllers -
;; Standard Digital/Analog Controllers"). Reference: pad 0, nothing pressed.
(defhost host-pad-state ((port u32)) u64
  (if (= port 0) (ash 1 32) 0))

;;; ---- audio (unix: KIT_AUDIO_OUT raw 48 kHz stereo s16le, else SDL 3) ------------------------

(defvar *ref-audio-blocks* 0 "Reference only: blocks the host received")

;; 256 frames of CHANNELS interleaved big-endian f32 samples at guest EA,
;; scaled by LEVEL (the bits of an f32), mixed into the current period
(defhost host-audio-block ((port u32) (ea u32) (channels u32) (level u32)) nil
  (setq *ref-audio-blocks* (+ *ref-audio-blocks* 1))
  nil)

;; the period COUNTER ends: its mix is played
(defhost host-audio-period ((counter u64)) nil
  nil)
