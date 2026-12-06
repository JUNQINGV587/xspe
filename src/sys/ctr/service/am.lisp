;;;; am.lisp - am:app, an application asking about its add-on content, on a console with none installed.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Azahar's core/hle/service/am/am.cpp for a title with no TMD [AZAHAR], as
;;;; ScarletNX's src/3ds/services/am.c ports it [SCARLETNX] (unverified on a
;;;; console). A title ID's high word says what it is: 0004008Ch an add-on
;;;; content (DLC), 0004000Dh a data title.
;;;;
;;;;   GetDLCContentInfoCount (1001h): a DLC title has one content info (the
;;;;     count Azahar gives for a missing TMD: "the number plus one"); another
;;;;     title is refused, InvalidTID (E0E0801Fh), with 0
;;;;   ListDLCContentInfos (1003h): none listed; another title is refused,
;;;;     InvalidTIDInList (E0E0803Ch)
;;;;   GetDLCTitleInfos (1005h): no title is found (D8A083FAh, NotFound) but
;;;;     for an empty list; a list with another title is refused,
;;;;     InvalidTIDInList; the two buffers handed back
;;;;   ListDataTitleTicketInfos (1007h): no ticket; a title that is neither DLC
;;;;     nor data is refused, InvalidTIDInList, the result alone
;;;;
;;;; Each body reads the request before it writes the reply over it.

(in-package :sys.ctr.hle)

(defctr-interface "xspe::ctr::am" :services ("am:app") :commands ())

(defconstant +am-dlc+ #x0004008C)
(defconstant +am-data+ #x0004000D)
(defconstant +am-invalid-tid+ #xE0E0801F)
(defconstant +am-invalid-tid-in-list+ #xE0E0803C)
(defconstant +am-not-found+ #xD8A083FA)

(defun am-reply (normal translate result)
  (declare (type u32 normal translate result))
  (out 0 (logior (ash *ipc-cmd* 16) (ash normal 6) translate))
  (out 1 result)
  nil)

;; GetDLCContentInfoCount(media, title low, title high)
(defun ipc-am-1001 ()
  (let ((dlc (= (in 3) +am-dlc+)))
    (am-reply 2 0 (if dlc +ok+ +am-invalid-tid+))
    (out 2 (if dlc 1 0)))
  nil)

;; ListDLCContentInfos(count, media, title low, title high, start; the buffer)
(defun ipc-am-1003 ()
  (let ((dlc (= (in 4) +am-dlc+)))
    (am-reply 2 0 (if dlc +ok+ +am-invalid-tid-in-list+))
    (out 2 0))
  nil)

;; GetDLCTitleInfos(media, count; the titles' buffer, the infos' buffer)
(defun ipc-am-1005 ()
  (let ((count (in 2)) (titles-desc (in 3)) (titles (in 4)) (infos-desc (in 5)) (infos (in 6)) (other nil))
    (declare (type u32 count titles-desc titles infos-desc infos))
    (dotimes (k (min count 256))
      (unless (= (rd32 (+ titles (* 8 k) 4)) +am-dlc+) (setq other t)))
    (am-reply 1 4 (cond (other +am-invalid-tid-in-list+) ((> count 0) +am-not-found+) (t +ok+)))
    (out 2 titles-desc) (out 3 titles) (out 4 infos-desc) (out 5 infos))
  nil)

;; ListDataTitleTicketInfos(count, title low, title high, start; the buffer)
(defun ipc-am-1007 ()
  (let ((high (in 3)))
    (declare (type u32 high))
    (if (or (= high +am-dlc+) (= high +am-data+))
        (progn (am-reply 2 0 +ok+) (out 2 0))
        (am-reply 1 0 +am-invalid-tid-in-list+)))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ctr-body-add "xspe::ctr::am" #x1001 'ipc-am-1001)
  (ctr-body-add "xspe::ctr::am" #x1003 'ipc-am-1003)
  (ctr-body-add "xspe::ctr::am" #x1005 'ipc-am-1005)
  (ctr-body-add "xspe::ctr::am" #x1007 'ipc-am-1007))
