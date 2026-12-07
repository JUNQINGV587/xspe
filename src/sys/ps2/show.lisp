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
;;;; --gs gpu: the GS's local memory is kept on the device, the truth for
;;;; what it draws. The primitives are drawn there (GSVK-DRAW, with this
;;;; build's float semantics: HLE, docs/gfx.md), and their pages marked newer
;;;; there (*GS-OLDER*: the machine's copy is behind); a primitive the device
;;;; declines (it samples pages it writes, or writes FRAME and ZBUF on a
;;;; shared page) is drawn by the reference after those pages come back. A
;;;; host to local transfer's words go to the device as they come and to the
;;;; machine's copy; what the reference writes otherwise (a declined
;;;; primitive, a copy) marks its pages newer here (*GS-NEWER*), and those go
;;;; up whole before the device next draws or shows. What the reference
;;;; reads (a CLUT load, a local to host transfer, a copy's source and
;;;; destination) comes back first when it is newer there: one wait for the
;;;; device each time. The picture is made on the device and shown without a
;;;; read back; its hash only when asked (--frame-hashes, the summary's).
;;;;
;;;; --gs check: both draw every primitive; at every picture the CPU's picture
;;;; is made too, and the device's memory read back and compared word for
;;;; word, each differing word near (a float step apart, by what the device
;;;; last drew on its page: 32- and 24-bit colours each byte within 2, 16-bit
;;;; colours each 5-bit channel within 1, depths within 1; GSVK-NEAR-P) or
;;;; far (the rest: a texel or a pixel one over, as a quotient a float step
;;;; under an integer gives), said with where it is;
;;;; then the device's
;;;; memory is set to the machine's, so each picture's differences are its
;;;; own.

(in-package :sys.ps2)

(declaim (type u8 *gs-mode* *gs-hash-stale*) (type u32 *gs-image*)
         (type u64 *gs-checks* *gs-check-words* *gs-check-pictures* *gs-check-far* *gs-pulls*)
         (type (simple-array (unsigned-byte 8) (512)) *gs-newer* *gs-older* *gs-want*))
(defparameter *gs-mode* 0)                ; 0 cpu, 1 gpu, 2 check: the --gs in effect (main.lisp)
(defvar *gs-newer* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *gs-older* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0)) ; newer on the device
(defvar *gs-want* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0))  ; pages a read needs
(declaim (type u8 *gs-any-newer*))
(defparameter *gs-any-newer* 1)           ; 0: no page is newer here (GS-SYNC has nothing to look for)
(defparameter *gs-check-far* 0)           ; of the words that differed, those beyond the float bounds
(defparameter *gs-pulls* 0)               ; reads back of pages newer on the device (a wait each)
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
      (setq *gs-any-newer* 1)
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
            (setq *gs-any-newer* 1)
            ;; a buffer that starts within a page reaches into the next one
            (when two (setf (aref *gs-newer* (logand (+ p 1) 511)) 1)))))))
  nil)

(defun gs-sync ()
  "the pages newer here onto the device, runs of them together"
  (when (= *gs-any-newer* 0)
    (return-from gs-sync nil))
  (setq *gs-any-newer* 0)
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

;;; ---- pages newer on the device: back before the reference reads them ------------------------------------

(defun gs-pull ()
  "the pages *GS-WANT* marks that are newer on the device into the machine's copy, in one read back"
  (let ((lo 512) (hi 0))
    (declare (type u32 lo hi))
    (dotimes (p 512)
      (when (and (= (aref *gs-want* p) 1) (= (aref *gs-older* p) 1))
        (setq lo (min lo p) hi (max hi p))))
    (when (<= lo hi)
      (setq *gs-pulls* (+ *gs-pulls* 1))
      (if (/= (gsvk:gsvk-read lo (+ 1 (- hi lo))) 0)
          (say 0 "gs: pages " (udec lo) " to " (udec hi) " were not read back from the device: the reference reads "
               "older words there")
          (let ((m (gsm-mem *gsm*)))
            (loop for p from lo to hi do
              (when (and (= (aref *gs-want* p) 1) (= (aref *gs-older* p) 1))
                (dotimes (i 2048)
                  (setf (aref m (+ (* p 2048) i)) (gsvk:gsvk-word (+ (* (- p lo) 2048) i))))
                (setf (aref *gs-older* p) 0)))))))
  nil)

(defun gs-want-all ()
  (dotimes (p 512) (setf (aref *gs-want* p) 1))
  nil)

(defun gs-reading (g bp bw psm x0 y0 x1 y1)
  "the reference reads these pixels: their pages come back first where the device has them newer"
  (declare (type gsm g) (type u32 bp bw x0 y0 x1 y1) (type u8 psm) (ignorable g))
  (when (= *gs-mode* 1)
    (dotimes (p 512) (setf (aref *gs-want* p) 0))
    (gsvk:gsvk-pages-of *gs-want* bp bw psm x0 y0 x1 y1 1)
    (gs-pull))
  nil)

(defun gs-drawn-elsewhere (g)
  "the primitive drawn on the device (gpu: and not by the reference; check: by both), or by the reference
   alone when the device declines it"
  (declare (type gsm g))
  (if (= *gs-mode* 0)
      0
      (progn
        (gs-sync)
        (if (= (gsvk:gsvk-draw g) 1)
            (progn
              (when (and (= *gs-mode* 1) (<= (gsvk:gsvk-drawn-x0) (gsvk:gsvk-drawn-x1)))
                (let ((x0 (gsvk:gsvk-drawn-x0)) (y0 (gsvk:gsvk-drawn-y0)) (x1 (gsvk:gsvk-drawn-x1))
                      (y1 (gsvk:gsvk-drawn-y1)))
                  (gsvk:gsvk-pages-of *gs-older* (gsvk:gsvk-drawn-fbp) (gsvk:gsvk-drawn-fbw) (gsvk:gsvk-drawn-fpsm)
                                      x0 y0 x1 y1 1)
                  (when (= (gsvk:gsvk-drawn-z) 1)
                    (gsvk:gsvk-pages-of *gs-older* (gsvk:gsvk-drawn-zbp) (gsvk:gsvk-drawn-fbw) (gsvk:gsvk-drawn-zpsm)
                                        x0 y0 x1 y1 1))))
              (if (= *gs-mode* 1) 1 2))
            ;; declined: the reference draws it, over the device's newest pages of what it reads and writes
            (progn
              (when (= *gs-mode* 1)
                (dotimes (p 512) (setf (aref *gs-want* p) 0))
                (gsvk:gsvk-pages-needed *gs-want*)
                (gs-pull))
              0)))))

;;; ---- host to local transfers -------------------------------------------------------------------------

(defun gs-transfer-begun (g)
  "a host to local transfer: its words to the device, or, when the device does not take it, its pixels marked"
  (declare (type gsm g))
  (unless (= *gs-mode* 0)
    (let ((bb (aref (gsm-reg g) #x50)) (pos (aref (gsm-reg g) #x51)) (reg (aref (gsm-reg g) #x52)))
      (unless (= (gsvk:gsvk-xfer-begin bb pos reg) 0)
        (when (= *gs-mode* 1)
          (gs-want-all)
          (gs-pull))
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
  "--gs check: the device's memory against the machine's (near and far words), its picture's hash against
   the CPU's; then the device's memory is set to the machine's"
  (setq *gs-checks* (+ *gs-checks* 1))
  (let ((hash (gsvk:gsvk-picture-hash *gs-image* *pic-w* *pic-h*)) (bad 0) (far 0) (first 0))
    (declare (type u64 hash) (type u32 bad far first))
    (if (/= (gsvk:gsvk-read 0 512) 0)
        (say 0 "gs check picture " (udec *pictures*) ": the device's memory was not read back")
        (let ((m (gsm-mem *gsm*)))
          (dotimes (i 1048576)
            (let ((d (gsvk:gsvk-word i)) (r (aref m i)))
              (unless (= d r)
                (setq bad (+ bad 1))
                (unless (gsvk:gsvk-near-p i d r)
                  (when (= far 0) (setq first i))
                  (setq far (+ far 1))))))
          (unless (= bad 0)
            (setq *gs-check-words* (+ *gs-check-words* bad) *gs-check-far* (+ *gs-check-far* far))
            (if (= far 0)
                (say 1 "gs check picture " (udec *pictures*) ": " (udec bad) " words of local memory differ, all near")
                (progn
                  (host-write-string "gs check picture ") (host-write-udec *pictures*) (host-write-string ": ")
                  (host-write-udec bad) (host-write-string " words of local memory differ, ") (host-write-udec far)
                  (host-write-string " far, the first far word ") (host-write-hex first 5)
                  (host-write-string " (page ") (host-write-udec (ash first -11))
                  (case (gsvk:gsvk-page-kind (ash first -11))
                    (1 (host-write-string ", last drawn there as 16-bit colours"))
                    (2 (host-write-string ", last drawn there as 32- or 24-bit depths"))
                    (3 (host-write-string ", last drawn there as 16-bit depths"))
                    (t (host-write-string ", last drawn there as 32- or 24-bit colours, or never")))
                  (host-write-string "): device ") (host-write-hex (gsvk:gsvk-word first) 8)
                  (host-write-string " machine ") (host-write-hex (aref m first) 8) (host-newline))))))
    (unless (= hash *pic-hash*)
      (setq *gs-check-pictures* (+ *gs-check-pictures* 1))
      (say 1 "gs check picture " (udec *pictures*) ": the device's picture hashes " (hex hash 16)
           ", the machine's " (hex *pic-hash* 16)))
    ;; each picture's differences its own: the device starts the next from the machine's memory
    (dotimes (p 512) (setf (aref *gs-newer* p) 1))
    (setq *gs-any-newer* 1))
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

(defun ps2-gs-summary ()
  "Print the GPU GS summary when running on Vulkan gsvk"
  (say 0 "run: gs on the GPU: " (udec (gsvk:gsvk-drawn)) " primitives drawn there, " (udec (gsvk:gsvk-declined))
       " left to the CPU (" (udec (gsvk:gsvk-declined-sampling)) " sample pages they write, " (udec (gsvk:gsvk-declined-targets))
       " write FRAME and ZBUF on a shared page, " (udec (gsvk:gsvk-declined-psm)) " name a PSM with no format), "
       (udec (gsvk:gsvk-dispatches))
       " dispatches, " (udec (gsvk:gsvk-xfer-pixels)) " pixels transferred there, " (udec (gsvk:gsvk-xfer-declined))
       " transfers left to the CPU's copy (their pixels may share words), " (udec (gsvk:gsvk-uploaded-pages))
       " pages uploaded from it, " (udec *gs-pulls*) " reads back")
  nil)
