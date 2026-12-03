;;;; vi.lisp - the video interface: its registers, the line timing, the line counter, the VI interrupt.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/interfaces/vi.c ([N64BREW] "Video Interface"). At
;;;; 0440_0000h, 14 registers (CTRL ORIGIN WIDTH V_INTR V_CURRENT BURST
;;;; V_SYNC H_SYNC H_SYNC_LEAP H_VIDEO V_VIDEO V_BURST X_SCALE Y_SCALE), each
;;;; with its writable bits. The VI scans a frame buffer in RDRAM (ORIGIN,
;;;; WIDTH, the pixel type in CTRL) out to the TV encoder. Its time is in VI
;;;; clocks (48.681812 MHz NTSC, 49.656530 PAL, 48.628316 MPAL): a line is
;;;; H_SYNC's length + 1 of them (3093 NTSC, 3177 PAL before the game sets
;;;; it), a field V_SYNC half-lines (525, 625). V_CURRENT is the half-line
;;;; being scanned (bit 0 the field when interlaced, CTRL bit 6); the VI
;;;; interrupt comes when it reaches V_INTR (bit 0 ignored); a write to
;;;; V_CURRENT acknowledges it. Games keep time by it.
;;;;
;;;; One event a line (two half-lines); at the end of a field the next
;;;; starts (the field flips when interlaced), the frame count goes up and
;;;; the picture is taken (present.lisp, N64-VBLANK).
;;;;
;;;; LLE only: nothing.

(in-package :sys.n64)

(defconstant vi-ctrl 0)
(defconstant vi-origin 1)
(defconstant vi-width 2)
(defconstant vi-v-intr 3)
(defconstant vi-v-current 4)
(defconstant vi-v-sync 6)
(defconstant vi-h-sync 7)
(defconstant vi-h-video 9)
(defconstant vi-v-video 10)
(defconstant vi-x-scale 12)
(defconstant vi-y-scale 13)

(declaim (type (simple-array (unsigned-byte 32) (14)) *vi* *vi-mask*) (type u32 *vi-field*))
(defparameter *vi* (make-array 14 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *vi-mask*
  (make-array 14 :element-type '(unsigned-byte 32)
                 :initial-contents '(#x0001FFFF #x00FFFFFF #x00000FFF #x000003FF #x000003FF #x3FFFFFFF
                                     #x000003FF #x001F0FFF #x0FFF0FFF #x03FF03FF #x03FF03FF #x03FF03FF
                                     #x0FFF0FFF #x0FFF0FFF)))
(defparameter *vi-field* 0)

(defun vi-clock-hz ()
  (case *tv* (0 49656530) (2 48628316) (t 48681812)))

(defun vi-line-cycles ()
  "a line in PClocks: H_SYNC's length + 1 VI clocks (the region's standard before the game sets it)"
  (let ((h (logand (aref *vi* vi-h-sync) #xFFF)))
    (when (= h 0) (setq h (if (= *tv* +tv-pal+) 3177 3093)))
    (floor (* (+ h 1) +cpu-hz+) (vi-clock-hz))))

(defun vi-half-lines ()
  (let ((v (logand (aref *vi* vi-v-sync) #x3FF)))
    (if (= v 0) (if (= *tv* +tv-pal+) 625 525) v)))

(defun vi-reset ()
  (dotimes (i 14) (setf (aref *vi* i) 0))
  (setf (aref *vi* vi-v-intr) #x3FF)      ; never matches until set
  (setq *vi-field* 0)
  (sched-in ev-vi-line (vi-line-cycles)))

;; a field ended: present.lisp defines it again (the picture, the frame count)
(declaim (notinline n64-vblank))
(defun n64-vblank () nil)

(defun vi-line-event ()
  "a line ends"
  (let ((line (+ (aref *vi* vi-v-current) 2)))
    (declare (type u32 line))
    (when (>= line (vi-half-lines))
      ;; the next field; interlaced output alternates them, which moves V_CURRENT by one
      (setq *vi-field* (if (logbitp 6 (aref *vi* vi-ctrl)) (logxor *vi-field* 1) 0))
      (setq line *vi-field* *frames* (+ *frames* 1))
      (n64-vblank))
    (setf (aref *vi* vi-v-current) line)
    (when (= (logand line #x3FE) (logand (aref *vi* vi-v-intr) #x3FE))
      (mi-raise +mi-vi+)))
  (sched-in ev-vi-line (vi-line-cycles)))

(defun vi-read (p)
  (declare (type u32 p))
  (let ((i (ash (logand p #x3F) -2)))
    (if (< i 14) (aref *vi* i) 0)))

(defun vi-write (p v mask)
  (declare (type u32 p v mask))
  (let ((i (ash (logand p #x3F) -2)))
    (cond ((>= i 14) nil)
          ((= i vi-v-current) (mi-clear +mi-vi+))          ; acknowledges the VI interrupt
          (t (setf (aref *vi* i) (logand (logior (logand (aref *vi* i) (lognot mask)) (logand v mask))
                                         (aref *vi-mask* i))))))
  nil)
