;;;; present.lisp - the PS3's RSX events to the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RSX (src/isa/rsx/state.lisp) calls (rsx-event rsx kind) after each
;;;; clear, draw and flip; on the PS3 the presenter (src/present) is its
;;;; consumer, so this defines that function again over the presenter's
;;;; entry points, and dumps the programs draws use (--dump-programs).

(in-package :present)

(defun rsx-event (rsx kind)
  "the RSX's events while the presenter is open: clears and draws are
   recorded into the frame, a flip shows it"
  (declare (type rsx rsx) (type u8 kind))
  (when (= kind +rsx-event-draw+)
    (dump-programs rsx))
  (let ((p *present*))
    (when (= (pr-open p) 1)
      (cond ((= kind +rsx-event-clear+) (present-clear p rsx))
            ((= kind +rsx-event-draw+) (present-draw p rsx))
            ((= kind +rsx-event-flip+) (present-flip p rsx)))))
  nil)

;;; ---- dumping the RSX programs a game uses -------------------------------------------------------
;;; With the platform setting RSX_DUMP (kit --dump-programs DIR), each
;;; vertex and fragment program is written once, when a draw first uses
;;; it, through host-rsx-dump-* (unix: DIR/vp-NNNN.txt, DIR/fp-NNNN.txt):
;;; a header line, then the words in hex, four (one instruction) a line.
;;;   vertex    "vp id <identity> start <slot> uploads <n>": the transform
;;;             program memory from the start slot to the first
;;;             instruction with the end bit (word 3, bit 0), at most 544
;;;   fragment  "fp address <guest address>": the words as they are in
;;;             memory (big-endian, 16-bit halves swapped), to the slot
;;;             with the end bit (bit 0 of the first word once its halves
;;;             are swapped back) and the constant slot after an
;;;             instruction that reads one (a source of type 2), at most 512

;; KIND 0: begin vertex program ID, 1: fragment program ID (its address),
;; 2: only say whether dumping is on -> 0, or -1 when it is off
(defhost host-rsx-dump-open ((kind u32) (id u64)) s32
  -1)
(defhost host-rsx-dump-word ((w u32)) nil nil)
(defhost host-rsx-dump-close () nil nil)

(declaim (type (simple-array (unsigned-byte 64) (512)) *dump-seen*) (type u32 *dump-count*))
(defparameter *dump-seen* (make-array 512 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *dump-count* 0)

(defun dump-seen-p (key)
  "T when KEY was dumped already; else remember it"
  (declare (type u64 key))
  (dotimes (i *dump-count* nil)
    (when (= (aref *dump-seen* i) key) (return-from dump-seen-p t)))
  (when (< *dump-count* 512)
    (setf (aref *dump-seen* *dump-count*) key)
    (setq *dump-count* (+ *dump-count* 1)))
  nil)

(defun vertex-program-end (rsx start)
  "the slot after the last instruction of the vertex program from START"
  (declare (type rsx rsx) (type u32 start))
  (let ((p (rsx-program rsx)) (slot start))
    (declare (type u32 slot))
    (loop
      (when (>= slot 544) (return 544))
      (setq slot (+ slot 1))
      (when (logtest (aref p (- (* 4 slot) 1)) 1) (return slot)))))

(defun dump-vertex-program (rsx id)
  "dump the vertex program ID once per contents (a game uploads the same
   program again and again: the identity changes, the words do not)"
  (declare (type rsx rsx) (type u64 id))
  (let* ((p (rsx-program rsx)) (start (ldb (byte 16 0) id)) (end (vertex-program-end rsx start))
         (h #xCBF29CE484222325))
    (declare (type u64 h))
    (loop for i from (* 4 start) below (* 4 end) do
      (setq h (wrap 64 (* (logxor h (aref p i)) #x100000001B3))))
    (unless (or (dump-seen-p (logior h 1)) (< (host-rsx-dump-open 0 id) 0))
      (loop for i from (* 4 start) below (* 4 end) do (host-rsx-dump-word (aref p i)))
      (host-rsx-dump-close))))

(defun dump-fragment-program (address)
  (declare (type u64 address))
  (unless (or (= address 0) (dump-seen-p (logand address #xFFFFFFFE)) (< (host-rsx-dump-open 1 address) 0))
    (let ((slot 0) (a (wrap 32 address)))
      (declare (type u32 slot a))
      (loop
        (when (>= slot 512) (return))
        (let* ((at (wrap 32 (+ a (* 16 slot))))
               (w0 (mem-read 32 at)) (w1 (mem-read 32 (+ at 4)))
               (w2 (mem-read 32 (+ at 8))) (w3 (mem-read 32 (+ at 12)))
               (end (logbitp 16 w0))
               (op (logior (ldb (byte 6 8) w0) (ash (ldb (byte 1 15) w2) 6)))   ; halves swapped back
               (flow (or (= op #x3D) (= op #x3E) (and (>= op #x40) (<= op #x45))))
               (constant (and (not flow)
                              (or (= (ldb (byte 2 16) w1) 2) (= (ldb (byte 2 16) w2) 2)
                                  (= (ldb (byte 2 16) w3) 2)))))
          (host-rsx-dump-word w0) (host-rsx-dump-word w1) (host-rsx-dump-word w2) (host-rsx-dump-word w3)
          (setq slot (+ slot 1))
          (when constant
            (dotimes (k 4) (host-rsx-dump-word (mem-read 32 (+ a (* 16 slot) (* 4 k)))))
            (setq slot (+ slot 1)))
          (when end (return))))
      (host-rsx-dump-close))))

(declaim (type u8 *dump-on*))
(defparameter *dump-on* 0)            ; 0 not asked yet, 1 on, 2 off

(defun dump-programs (rsx)
  (declare (type rsx rsx))
  (when (= *dump-on* 0)
    (setq *dump-on* (if (= (host-rsx-dump-open 2 0) 0) 1 2)))
  (when (= *dump-on* 1)
   (let ((gfx (rsx-gfx rsx)))
    (dump-vertex-program rsx (gs program vertex))
    (dump-fragment-program (gs program fragment)))))
