;;;; alert.lisp - win32_alert: one thread wakes another (NtAlertThreadByThreadId), and a yield switches.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Wine 11's critical sections, SRW locks and RtlWaitOnAddress sleep in NtWaitForAlertByThreadId and wake the
;;;; sleeper with NtAlertThreadByThreadId from the thread that releases. The layer alerted only the caller
;;;; itself and refused another thread (STATUS_INVALID_CID), so each waiter slept out its whole time limit (the
;;;; loader lock's "wait timed out" lines of Unity's runs). NtYieldExecution never switched threads. [WINE1123]
;;;; dlls/ntdll/unix/sync.c: NtAlertThreadByThreadId, NtYieldExecution.

(in-package :os.win32)

(defvar *al-fail* 0)
(defun al-check (what got want)
  (unless (eql got want)
    (incf *al-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; two threads (ids 14h and 18h): 0 runs, 1 waits for its alert
(setq *thr-count* 2 *thr-cur* 0 *thr-current-id* #x14)
(setf (aref *thr-state* 0) +thr-run+ (aref *thr-state* 1) +thr-blocked+
      (aref *thr-wait-kind* 1) +wait-alert+ (aref *thr-wait-obj* 1) #x18)

(al-check "thread 0 alerts thread 1" (sy-alert-thread #x18) +status-success+)
(al-check "thread 1 runs again" (aref *thr-state* 1) +thr-run+)
(al-check "its alert is kept for its wait" (sy-alert-take #x18) 1)
(al-check "a thread id of no thread" (sy-alert-thread #x40) +sy-status-invalid-cid+)

;; a yield: thread 1 can run, so the switch is asked for
(setq *thr-switch-pending* 0)
(al-check "a yield with another thread runnable" (thread-yield) 1)
(al-check "the switch asked for" *thr-switch-pending* 1)
(setq *thr-switch-pending* 0)
(setf (aref *thr-state* 1) +thr-blocked+)
(al-check "a yield with no other thread runnable" (thread-yield) 0)
(al-check "no switch asked for" *thr-switch-pending* 0)

(if (= *al-fail* 0) (format t "PASS: alerts and yields~%") (format t "~D failed~%" *al-fail*))
