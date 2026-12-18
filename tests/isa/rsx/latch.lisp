;;;; latch.lisp - a flip done when the machine's display takes it (RSX-FLIP-LATCH, RSX-FLIP-DONE), after util.lisp
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A display that takes a flip at once: the flip is done at the flip. A display that takes it later (the window that
;;;; still holds the buffer shown before): the flip status stays waiting, label 1 stays
;;;; set and no flip handler is owed until RSX-FLIP-DONE. A flip before the last one was taken completes the last one.
(in-package :isa.rsx)

(defvar *later* nil "the display takes each flip later")

(defun rsx-event (rsx kind)
  (when (and *later* (= kind +rsx-event-flip+))
    (setf (rsx-flip-latch rsx) 1)))

(defvar *rsx* (new-rsx))

(defun state (what)
  (format t "~A: flips ~D buffer ~D, status ~D, handlers owed ~D, label 1 ~X, waits for the display ~D~%" what
          (rsx-flips *rsx*) (rsx-flip-buffer *rsx*) (rsx-flip-status *rsx*) (rsx-flip-handlers *rsx*)
          (mem-read 32 (+ +labels+ #x10)) (rsx-flip-latch *rsx*)))

(defun wait-flip ()
  "as cellGcmResetFlipStatus and cellGcmSetWaitFlip's label leave them before a flip"
  (setf (rsx-flip-status *rsx*) 1)
  (mem-write 32 (+ +labels+ #x10) 1))

(wait-flip)
(rsx-flip *rsx* 0)
(state "a display that takes it at once")
(setq *later* t)
(wait-flip)
(rsx-flip *rsx* 1)
(state "a display that takes it later")
(rsx-flip-done *rsx*)
(state "taken")
(wait-flip)
(rsx-flip *rsx* 0)
(state "flip to 0, not taken")
(rsx-flip *rsx* 1)
(state "flip to 1 before 0 was taken")
(rsx-flip-done *rsx*)
(state "1 taken")
