;;;; show.lisp - the PS2's picture through the presenter, and the GS's local memory on the GPU (--gs).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded by the binary only (XSPE_MACHINE_MAIN), after the presenter and
;;;; the pair GS -> Vulkan (src/isel/gsvk.lisp).
;;;;
;;;; --gs cpu: the picture present.lisp made in staging memory, R G B A
;;;; bytes, becomes a picture of its size (src/present/picture.lisp), blitted
;;;; to the window or, offscreen, to the image the device layer reads back
;;;; and, with --dump-frames, writes as a PPM.
;;;;
;;;; --gs gpu: the GS's local memory is kept on the device. A host to local
;;;; transfer's words go there as they come (GSVK-XFER-WORD) and a shader
;;;; unpacks them; what the reference draws, or copies local to local, marks
;;;; its pages newer here (*GS-NEWER*), and those pages go up whole before
;;;; the device next reads its memory; the picture is made on the device and
;;;; shown without a read back. The machine's copy (GSM-MEM) is still written
;;;; by every operation, so it is never older than the device's. The
;;;; picture's hash is read back only when asked (--frame-hashes, the
;;;; summary's last picture hash).
;;;;
;;;; --gs check: as gpu, and at every picture the CPU's picture is made too
;;;; and the device's memory read back: both compared, word for word and hash
;;;; for hash, any difference said with where it is (exact: the device does
;;;; what the reference does, integer for integer).

(in-package :sys.ps2)

(declaim (type u8 *gs-mode* *gs-hash-stale*) (type u32 *gs-image*)
         (type u64 *gs-checks* *gs-check-words* *gs-check-pictures*)
         (type (simple-array (unsigned-byte 8) (512)) *gs-newer*))
(defparameter *gs-mode* 0)                ; 0 cpu, 1 gpu, 2 check: the --gs in effect (main.lisp)
(defvar *gs-newer* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *gs-image* 0)               ; the device's last picture
(defparameter *gs-hash-stale* 0)          ; 1: *PIC-HASH* is not the device's last picture's yet
(defparameter *gs-checks* 0)              ; pictures checked
(defparameter *gs-check-words* 0)         ; words of local memory that differed, over every check
(defparameter *gs-check-pictures* 0)      ; pictures whose hashes differed

(defun gs-open ()
  "the local memory on the device -> 0, or what GSVK-OPEN refused with"
  (let ((r (gsvk:gsvk-open)))
    (when (= r 0)
      ;; the device's memory starts as the machine's: all of it goes up before the first read
      (dotimes (p 512) (setf (aref *gs-newer* p) 1))
      (setq *pic-cpu* (if (= *gs-mode* 2) 1 0)))
    r))

;;; ---- what the reference wrote: pages newer here ------------------------------------------------------

(defun gs-page-w (psm)
  "the width in pixels of a page of format PSM"
  (declare (type u8 psm))
  (case psm ((#x13 #x14) 128) (t 64)))

(defun gs-page-h (psm)
  "the height in pixels of a page of format PSM"
  (declare (type u8 psm))
  (case psm ((#x02 #x0A #x32 #x3A #x13) 64) (#x14 128) (t 32)))

(defun gs-written (g bp bw psm x0 y0 x1 y1)
  "the reference wrote these pixels: their pages are newer here than on the device"
  (declare (type gsm g) (type u32 bp bw x0 y0 x1 y1) (type u8 psm) (ignorable g))
  (unless (= *gs-mode* 0)
    ;; pages across a buffer: BW, or half of it for the 8- and 4-bit formats, whose pages are 128 wide
    (let ((pw (gs-page-w psm)) (ph (gs-page-h psm)) (across (if (= (gs-page-w psm) 128) (ash bw -1) bw))
          (base (ash bp -5)) (two (/= (logand bp 31) 0)))
      (loop for py from (floor y0 ph) to (floor y1 ph) do
        (loop for px from (floor x0 pw) to (floor x1 pw) do
          (let ((p (logand (+ base (* py across) px) 511)))
            (setf (aref *gs-newer* p) 1)
            ;; a buffer that starts within a page reaches into the next one
            (when two (setf (aref *gs-newer* (logand (+ p 1) 511)) 1)))))))
  nil)

(defun gs-sync ()
  "the pages newer here onto the device, runs of them together"
  (let ((p 0))
    (declare (type u32 p))
    (loop while (< p 512) do
      (if (= (aref *gs-newer* p) 0)
          (setq p (+ p 1))
          (let ((q p))
            (declare (type u32 q))
            (loop while (and (< q 512) (= (aref *gs-newer* q) 1)) do
              (setf (aref *gs-newer* q) 0)
              (setq q (+ q 1)))
            (gsvk:gsvk-upload-pages *gsm* p (- q p))
            (setq p q)))))
  nil)

;;; ---- host to local transfers -------------------------------------------------------------------------

(defun gs-transfer-begun (g)
  "a host to local transfer: its words to the device, or, when the device does not take it, its pixels marked"
  (declare (type gsm g))
  (unless (= *gs-mode* 0)
    (let ((bb (aref (gsm-reg g) #x50)) (pos (aref (gsm-reg g) #x51)) (reg (aref (gsm-reg g) #x52)))
      (unless (= (gsvk:gsvk-xfer-begin bb pos reg) 0)
        (let* ((dbp (gsf bb 32 14)) (dbw (gsf bb 48 6)) (dpsm (gsf bb 56 6)) (dx (gsf pos 32 11)) (dy (gsf pos 48 11))
               (w (gsf reg 0 12)) (h (gsf reg 32 12))
               (w0 (min w (- 2048 dx))) (h0 (min h (- 2048 dy))) (w1 (- (min w 2048) w0)) (h1 (- (min h 2048) h0)))
          (gs-written g dbp dbw dpsm dx dy (+ dx w0 -1) (+ dy h0 -1))
          (when (> w1 0) (gs-written g dbp dbw dpsm 0 dy (- w1 1) (+ dy h0 -1)))
          (when (> h1 0) (gs-written g dbp dbw dpsm dx 0 (+ dx w0 -1) (- h1 1)))
          (when (and (> w1 0) (> h1 0)) (gs-written g dbp dbw dpsm 0 0 (- w1 1) (- h1 1)))))))
  nil)

(defun gs-transfer-word (g value)
  (declare (type gsm g) (type u64 value) (ignorable g))
  (unless (= *gs-mode* 0)
    (gsvk:gsvk-xfer-word value))
  nil)

;;; ---- the picture ---------------------------------------------------------------------------------------

(defun gs-check ()
  "--gs check: the device's memory against the machine's, and its picture's hash against the CPU's"
  (setq *gs-checks* (+ *gs-checks* 1))
  (let ((hash (gsvk:gsvk-picture-hash *gs-image* *pic-w* *pic-h*)) (bad 0) (first 0))
    (declare (type u64 hash) (type u32 bad first))
    (if (/= (gsvk:gsvk-read 0 512) 0)
        (say 0 "gs check picture " (udec *pictures*) ": the device's memory was not read back")
        (let ((m (gsm-mem *gsm*)))
          (dotimes (i 1048576)
            (unless (= (gsvk:gsvk-word i) (aref m i))
              (when (= bad 0) (setq first i))
              (setq bad (+ bad 1))))
          (unless (= bad 0)
            (setq *gs-check-words* (+ *gs-check-words* bad))
            (say 0 "gs check picture " (udec *pictures*) ": " (udec bad) " words of local memory differ, the first word "
                 (hex first 5) " (page " (udec (ash first -11)) "): device " (hex (gsvk:gsvk-word first) 8)
                 " machine " (hex (aref m first) 8)))))
    (unless (= hash *pic-hash*)
      (setq *gs-check-pictures* (+ *gs-check-pictures* 1))
      (say 0 "gs check picture " (udec *pictures*) ": the device's picture hashes " (hex hash 16)
           ", the machine's " (hex *pic-hash* 16))))
  nil)

;; The console's output mode for the presenter (PRESENT-VIDEO-MODE), said again when SetGsCrt's mode or the
;; screen type changes: a TV's picture of the mode's lines, 640x480 for NTSC and 480p, 768x576 for PAL and
;; 576p, in the OSD's screen type (4:3, or 16:9 for full and 16:9); 720p 1280x720, 1080i and 1080p 1920x1080,
;; 16:9; the VESA modes their sizes, 4:3 (1280x1024: 5:4)
(declaim (type (unsigned-byte 16) *video-told*))
(defparameter *video-told* 0)             ; the mode | screen << 8 | 1 << 15 told last, 0 none

(defun ps2-video-mode ()
  (let* ((m *video-mode*) (key (logior m (ash *osd-screen* 8) #x8000)))
    (unless (= key *video-told*)
      (setq *video-told* key)
      (let* ((h (cond ((video-pal-mode-p m) 576) ((= m #x53) 576) ((= m #x52) 720) ((or (= m #x51) (= m #x54)) 1080)
                      ((and (>= m #x2A) (<= m #x2E)) 600) ((and (>= m #x3B) (<= m #x3E)) 768)
                      ((or (= m #x4A) (= m #x4B)) 1024) (t 480)))
             (vesa (and (>= m #x1A) (<= m #x4B)))
             (wide (or (= h 720) (= h 1080) (and (not vesa) (/= *osd-screen* 0))))
             (aw (cond (wide 16) ((= h 1024) 5) (t 4))) (ah (cond (wide 9) ((= h 1024) 4) (t 3))))
        (present:present-video-mode (floor (+ (* h aw) (floor ah 2)) ah) h aw ah))))
  nil)

(defun ps2-show ()
  "show the last picture: the CPU's (--gs cpu), or the device's"
  (ps2-video-mode)
  (if (= *gs-mode* 0)
      (when (= (present:present-picture *pic-w* *pic-h*) 1)
        (present:present-picture-guest *pic-buf*)
        (present:present-show))
      (progn
        (gs-sync)
        (setq *gs-image* (gsvk:gsvk-picture *gsm* *pic-w* *pic-h*) *gs-hash-stale* 1)
        (when (and (= *gs-mode* 2) (/= *gs-image* 0))
          (gs-check))
        (when (and (= *pic-log* 1) (= *gs-mode* 1) (/= *gs-image* 0))
          (setq *pic-hash* (gsvk:gsvk-picture-hash *gs-image* *pic-w* *pic-h*) *gs-hash-stale* 0)
          (pic-say))
        (present:present-frame-end present:*present* *gs-image*)))
  nil)

(defun ps2-frame-hash ()
  "the last picture's hash: the device's, read back when it was not yet"
  (when (and (= *gs-mode* 1) (= *gs-hash-stale* 1) (/= *gs-image* 0))
    (setq *pic-hash* (gsvk:gsvk-picture-hash *gs-image* *pic-w* *pic-h*) *gs-hash-stale* 0))
  *pic-hash*)
