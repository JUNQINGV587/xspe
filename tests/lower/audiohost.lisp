;;;; audiohost.lisp - cellAudio's periods on host threads after the run loop was held up.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; On host threads the audio server's clock is the host's, and the run
;;;; loop's tick runs its periods (src/sys/ps3/lv2/audio.lisp, audio-update).
;;;; A tick that comes late finds several periods due. The game's mixer was
;;;; held up with the loop, and its port holds only the blocks it had written
;;;; ahead. So the periods due run at once while their block is written; a
;;;; period whose block is empty runs half a period after the last one; and
;;;; 32 periods are owed at most, the ones before them forgotten.
;;;;
;;;; A thread opens and starts a port and exits. The main thread then stands
;;;; for the run loop and for the game's mixer: it writes blocks ahead (a
;;;; sample that is not zero in each), spins on the host's clock for the time
;;;; the loop is held up, and updates. A loaded host only makes the hold-ups
;;;; longer: the lines below are the same.
(in-package :sys.ps3.lv2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun acall (name)
    "call cellAudio's NAME through its HLE thunk (clobbers r0, ctr, lr)"
    (let ((a (hle-thunk-address (hfn-index (find-hle-fn "cellAudio" name)))))
      `((lis 0 ,(ash a -16)) (ori 0 0 ,(logand a #xFFFF)) (mtctr 0) (bctrl))))

  (defparameter *ah-asm*
    `(main-t
      (lis 30 4)
      ,@(acall "cellAudioInit")
      (addi 3 30 #x200) (addi 4 30 #x240) ,@(acall "cellAudioPortOpen")
      (lwz 3 #x240 30) ,@(acall "cellAudioPortStart")
      (li 3 0) ,@(syscall 41))))

(defconstant ah-org #x30000)

(defmacro define-ah-program (name)
  `(define-words ,name ,(ppu-assemble *ah-asm* ah-org)))

(define-ah-program *ah-prog*)

(defmacro ah-label (label) (asm-label *ah-asm* label ah-org))

(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(defun ah-held-up (usec)
  "the host's clock USEC microseconds on with no update, as the run loop held up"
  (declare (type (unsigned-byte 64) usec))
  (let ((until (+ (clock-now) usec)))
    (declare (type (unsigned-byte 64) until))
    (loop (when (>= (clock-now) until) (return)))))

(defun ah-update ()
  "one update, as the run loop's tick makes -> the periods it ran"
  (let ((before *audio-counter*))
    (declare (type (unsigned-byte 64) before))
    (audio-update)
    (- *audio-counter* before)))

(defun ah-write (blocks)
  "the game writes BLOCKS blocks from the one the port is at"
  (declare (type (unsigned-byte 32) blocks))
  (dotimes (i blocks)
    (mem-write 32 (+ (audio-port-addr 0) (* (mod (+ (aref *audio-port-pos* 0) i) 8) (audio-block-bytes 0)))
               (f32-bits 0.5))))

(defun ah-say (text value)
  (declare (type string text) (type (unsigned-byte 64) value))
  (host-write-string text) (host-write-udec value) (host-newline))

(define-entry main "main" ()
  (sched-program *cpu* (ah-label main-t))
  (dotimes (i (length *ah-prog*))
    (mem-write 32 (+ ah-org (* 4 i)) (aref *ah-prog* i)))
  ;; the port: 2 channels, 8 blocks
  (mem-write 64 (+ prog-data #x200) 2)
  (mem-write 64 (+ prog-data #x208) 8)
  (sched-run *cpu* 100000000)
  (dotimes (i 40) (ah-update) (ah-held-up 3000))    ; whatever the thread's run left due
  ;; three blocks written, then 9 periods come due: the three run at once, the fourth waits
  (ah-write 3)
  (ah-held-up 48000)
  (ah-say "periods the update ran after 48 ms held up, three blocks written ahead: " (ah-update))
  (ah-say "periods still owed at that moment, 6 or more: "
          (if (>= (audio-periods-due (aref *audio-port-stamp* 0)) 6) 1 0))
  ;; updates one after the other with no wait, as cellAudio calls in a loop would make them: the periods
  ;; owed, their blocks empty, come half a period apart
  (let ((more 0) (last (aref *audio-port-stamp* 0)) (closest 1000000) (until (+ (clock-now) 200000)))
    (declare (type (unsigned-byte 64) more last closest until))
    (loop
      (when (or (>= more 6) (>= (clock-now) until)) (return))
      (when (= (ah-update) 1)
        (setq more (+ more 1)
              closest (min closest (- (aref *audio-port-stamp* 0) last))
              last (aref *audio-port-stamp* 0))))
    (ah-say "periods the next updates ran, one after the other with no wait: " more)
    (ah-say "the closest two of those periods, half a period (2667 us) apart or more: " (if (>= closest 2667) 1 0)))
  ;; two blocks written, three periods or more due: the two run at once
  (ah-write 2)
  (ah-held-up 16000)
  (ah-say "periods the update ran after 16 ms held up, two blocks written ahead: " (ah-update))
  ;; far behind: 32 periods are owed, the ones before them forgotten
  (ah-held-up 200000)
  (let* ((forgotten *audio-forgotten*) (ran (ah-update)))
    (declare (type (unsigned-byte 64) forgotten ran))
    (ah-say "periods the update ran after 200 ms held up, no block written: " ran)
    (ah-say "periods still owed at that moment: " (audio-periods-due (aref *audio-port-stamp* 0)))
    (ah-say "the ones before those forgotten, 5 or more: " (if (>= (- *audio-forgotten* forgotten) 5) 1 0)))
  ;; the run's summary line, the counts set so that it reads the same every run
  (setq *audio-counter* 9 *audio-forgotten* 3)
  (audio-say-forgotten))

#-ctil (main)
