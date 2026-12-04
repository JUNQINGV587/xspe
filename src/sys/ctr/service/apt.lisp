;;;; apt.lisp - APT, the applet manager, as the one application with no Home Menu sees it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After ScarletNX's src/3ds/services/apt.c ([SCARLETNX], which follows
;;;; Azahar's apt.cpp) (unverified): the lock is a mutex the application's
;;;; library takes around each command; Initialize gives the notification
;;;; and parameter events and queues the startup's Wakeup, which the first
;;;; ReceiveParameter (or GlanceParameter) gives: sender 0, signal 1, no
;;;; payload. Then no parameter comes: no Home Menu, no applet. The library
;;;; applets (the keyboard, the error display) are not described: starting
;;;; one is refused by name. AppletUtility answers zeros, but for
;;;; TryLockTransition (6), which says 1. The shared font is the open
;;;; stand-in (font.lisp).

(in-package :sys.ctr.hle)

(ctr-alias "APT:U" "snx::ctr::apt_wire")
(ctr-alias "APT:A" "snx::ctr::apt_wire")

(defconstant +apt-no-data+ #xC8A0CFEF)
(defconstant +apt-not-found+ #xC880CFFA)

(declaim (type u32 *apt-lock* *apt-notification* *apt-parameter* *apt-phase* *apt-percent*))
(defparameter *apt-lock* 0)
(defparameter *apt-notification* 0)
(defparameter *apt-parameter* 0)
(defparameter *apt-phase* 0)              ; 0, 1 initialized (the Wakeup waits), 3 the Wakeup received
(defparameter *apt-percent* 0)            ; the system core's CPU time limit

(defun apt-reset () (setq *apt-lock* 0 *apt-notification* 0 *apt-parameter* 0 *apt-phase* 0 *apt-percent* 0) nil)

(defctr-service "snx::ctr::apt_wire" get-lock-handle
  (when (= *apt-lock* 0)
    (setq *apt-lock* (obj-new +o-mutex+))
    (unless (= *apt-lock* 0) (obj-ref *apt-lock*)))
  (setq corrected attributes state 0 lock (copy-handle *apt-lock*))
  (if (= lock 0) +r-out-of-handles+ +ok+))

(defctr-service "snx::ctr::apt_wire" initialize
  (when (= *apt-notification* 0)
    (setq *apt-notification* (event-new 0) *apt-parameter* (event-new 0)))
  (setq notification (copy-handle *apt-notification*) parameter (copy-handle *apt-parameter*))
  (say 1 "ctr: APT: application " (hex app-id 3) " initialized")
  ;; the startup's Wakeup waits for the application
  (setq *apt-phase* 1)
  (setf (oa *apt-parameter*) 1)
  +ok+)

(defctr-service "snx::ctr::apt_wire" enable +ok+)

(defctr-service "snx::ctr::apt_wire" is-registered
  (setq registered (if (= app-id #x300) 1 0))
  +ok+)

(defctr-service "snx::ctr::apt_wire" cancel-parameter +ok+)

(defctr-service "snx::ctr::apt_wire" prepare-to-start-library-applet
  (say 0 "ctr: APT: library applet " (hex app-id 3) " asked for: the applets are not described yet, refused")
  +apt-not-found+)

(defctr-service "snx::ctr::apt_wire" notify-to-wait +ok+)

(defctr-service "snx::ctr::apt_wire" get-shared-font
  ;; the block (font.lisp), made at the first call; Azahar answers -1 when it has none
  (when (= *font-block* 0) (setq *font-block* (font-load)))
  (if (= *font-block* 0)
      #xFFFFFFFF
      (progn (setq address (oa *font-block*) font (copy-handle *font-block*)) +ok+)))

(defctr-service "snx::ctr::apt_wire" get-target-platform (setq platform 0) +ok+)
(defctr-service "snx::ctr::apt_wire" is-new3-ds (setq is-new 0) +ok+)

;; InquireNotification(app ID) -> the signal: none
(defctr-command "snx::ctr::apt_wire" #xB (2 0) (out 2 0) +ok+)

(defun apt-parameter (id glance)
  "ReceiveParameter (#xD) or GlanceParameter (#xE): (app ID, size) -> sender, signal, actual size, a moved
   handle, the payload in receive buffer 0"
  (declare (type u32 id glance))
  (let ((size (in 2)) (address (receive-buffer 0)))
    (cond ((/= *apt-phase* 1) (ipc-error +apt-no-data+))
          ((and (> size 0) (or (= address 0) (< (receive-size 0) size))) (ipc-error +r-invalid-combination+))
          (t (when (> size 0) (host-mem-zero address size))
             (out 0 (logior (ash id 16) #x104))
             (out 1 0)
             (out 2 0) (out 3 1) (out 4 0) (out 5 #x10) (out 6 0)
             (out 7 (logior (ash size 14) 2)) (out 8 address)
             (when (= glance 0) (setq *apt-phase* 3)))))
  nil)

(defun ipc-apt-receive-parameter () (apt-parameter #xD 0))
(defun ipc-apt-glance-parameter () (apt-parameter #xE 1))
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ctr-body-add "snx::ctr::apt_wire" #xD 'ipc-apt-receive-parameter)
  (ctr-body-add "snx::ctr::apt_wire" #xE 'ipc-apt-glance-parameter))

;; AppletUtility(utility, input size, output size, the input as static buffer 1) -> the utility's result,
;; the output in receive buffer 0
(defun ipc-apt-applet-utility ()
  (let ((utility (in 1)) (size (in 3)) (address (receive-buffer 0)))
    (if (and (> size 0) (= address 0))
        (ipc-error +r-invalid-combination+)
        (progn
          (when (> size 0)
            (host-mem-zero address (min size #x1000))
            (when (= utility 6) (wr8 address 1)))
          (out 0 #x004B0082) (out 1 0) (out 2 0)
          (out 3 (logior (ash size 14) 2)) (out 4 address))))
  nil)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ctr-body-add "snx::ctr::apt_wire" #x4B 'ipc-apt-applet-utility))

;; SetApplicationCpuTimeLimit(1, percent), GetApplicationCpuTimeLimit(1) -> the percent
(defctr-command "snx::ctr::apt_wire" #x4F (1 0) (setq *apt-percent* (in 2)) +ok+)
(defctr-command "snx::ctr::apt_wire" #x50 (2 0) (out 2 *apt-percent*) +ok+)
;; ReplySleepQuery(app ID, reply), ReplySleepNotificationComplete(app ID)
(defctr-command "snx::ctr::apt_wire" #x3E (1 0) +ok+)
(defctr-command "snx::ctr::apt_wire" #x3F (1 0) +ok+)
