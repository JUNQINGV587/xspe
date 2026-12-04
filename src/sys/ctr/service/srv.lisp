;;;; srv.lisp - srv:, the service manager: the handles of the other services.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As ScarletNX's src/3ds/services/srv.c ([SCARLETNX]; its layout in
;;;; srv.swipc, generated in ../ipc/gen/ifaces.lisp): RegisterClient,
;;;; EnableNotification (a semaphore no notification is ever posted to),
;;;; GetServiceHandle (a session of the service's interface, or of the
;;;; stand-in for a name the kit does not have, ipc.lisp). Subscribe,
;;;; Unsubscribe, ReceiveNotification and PublishToSubscriber are written
;;;; here: no notification comes.

(in-package :sys.ctr.hle)

(declaim (type u32 *srv-sem* *srv-standins*))
(defparameter *srv-sem* 0)
(defparameter *srv-standins* 0)

(defun srv-reset () (setq *srv-sem* 0 *srv-standins* 0) nil)

(defctr-service "snx::ctr::srv" register-client
  +ok+)

(defctr-service "snx::ctr::srv" enable-notification
  (when (= *srv-sem* 0)
    (setq *srv-sem* (obj-new +o-semaphore+))
    (unless (= *srv-sem* 0) (setf (ob *srv-sem*) 64) (obj-ref *srv-sem*)))
  (setq semaphore (copy-handle *srv-sem*))
  (if (= semaphore 0) +r-out-of-handles+ +ok+))

(defctr-service "snx::ctr::srv" get-service-handle
  (let* ((len (min length 8)) (iface (ctr-service-iface name len)) (o (session-new iface)))
    (declare (type u32 len iface o))
    (when (= iface 0)
      (setq *srv-standins* (+ *srv-standins* 1))
      (unless (= o 0)
        (setf (oa o) (iface-of "xspe::ctr::standin") (oc o) (rd32 name) (od o) (rd32 (+ name 4)))))
    (if (= iface 0)
        (say 0 "ctr: srv: " (text name (cstr-len name len)) ": not described, a stand-in session answers it")
        (when (first-time-p (+ #x50000000 iface)) (say 1 "ctr: srv: " (text name (cstr-len name len)))))
    (if (= o 0)
        +r-out-of-memory+
        (progn (setq session (obj-handle o)) (if (= session 0) +r-out-of-handles+ +ok+)))))

;; Subscribe(notification), Unsubscribe(notification)
(defctr-command "snx::ctr::srv" #x9 (1 0) +ok+)
(defctr-command "snx::ctr::srv" #xA (1 0) +ok+)
;; ReceiveNotification -> the notification: none
(defctr-command "snx::ctr::srv" #xB (2 0) (out 2 0) +ok+)
;; PublishToSubscriber(notification, flags)
(defctr-command "snx::ctr::srv" #xC (1 0) +ok+)
