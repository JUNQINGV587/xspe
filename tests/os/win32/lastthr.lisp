;;;; lastthr.lisp - win32_lastthr: ThreadAmILastThread counts the threads that live.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; NtQueryInformationThread's ThreadAmILastThread (12) was always 1, from when the kit ran one thread. Wine's
;;;; RtlExitUserThread (dlls/ntdll/thread.c) ends the process when it is: the Unity player ended with exit code 1
;;;; when Wine's device-notification thread returned 1. [WINE1123] dlls/ntdll/unix/thread.c: the server's "last".

(in-package :os.win32)

(defvar *lt-fail* 0)
(defun lt-check (what got want)
  (unless (eql got want)
    (incf *lt-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(setq *thr-count* 3 *thr-cur* 2)
(setf (aref *thr-state* 0) +thr-run+ (aref *thr-state* 1) +thr-blocked+ (aref *thr-state* 2) +thr-run+)
(lt-check "two other threads live" (thread-last-p) 0)
(setf (aref *thr-state* 0) +thr-exited+)
(lt-check "a blocked thread lives" (thread-last-p) 0)
(setf (aref *thr-state* 1) +thr-exited+)
(lt-check "every other thread exited" (thread-last-p) 1)
(setq *thr-count* 1 *thr-cur* 0)
(setf (aref *thr-state* 0) +thr-run+)
(lt-check "one thread" (thread-last-p) 1)

;; NtGetNextThread's order (THREAD-AFTER, [WINE1123] server/thread.c, get_next_thread): the live threads in the order
;; made, backwards with flags 1; one that exited is not given
(setq *thr-count* 4 *thr-cur* 0)
(setf (aref *thr-state* 0) +thr-run+ (aref *thr-state* 1) +thr-exited+ (aref *thr-state* 2) +thr-blocked+
      (aref *thr-state* 3) +thr-run+)
(lt-check "the first thread" (thread-after +max-threads+ 0) 0)
(lt-check "after 0, the exited 1 is passed" (thread-after 0 0) 2)
(lt-check "after 2" (thread-after 2 0) 3)
(lt-check "after the last, none" (thread-after 3 0) +max-threads+)
(lt-check "backwards, the last first" (thread-after +max-threads+ 1) 3)
(lt-check "backwards after 2" (thread-after 2 1) 0)
(lt-check "backwards after 0, none" (thread-after 0 1) +max-threads+)

(if (= *lt-fail* 0) (format t "PASS: last thread~%") (format t "~D failed~%" *lt-fail*))
