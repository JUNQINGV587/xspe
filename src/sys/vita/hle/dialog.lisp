;;;; dialog.lisp - SceCommonDialog: the system's dialogs over the game, answered as a player would; SceIme.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One dialog is open at a time [VITAHEADERS psp2/common_dialog.h; SCARLETNX
;;;; src/vita/hle/dialog.c]: its Init opens it (SCE_COMMON_DIALOG_ERROR_BUSY
;;;; #x80020401 while another is open), its GetStatus says RUNNING (1) until
;;;; it is done, then FINISHED (2), its GetResult gives what came of it, its
;;;; Term closes it (NOT_FINISHED #x80020410 before; NOT_IN_USE #x80020411 for
;;;; a dialog that is not open). Nothing draws them: each finishes as it opens,
;;;; with the answer that needs no player:
;;;;
;;;;   the trophy setup: OK (the trophies are ready: trophy.lisp)
;;;;   the network check: the player backs out (USER_CANCELED): there is no
;;;;     network (net.lisp)
;;;;   the save data dialog: each screen answered YES / OK at once; the game
;;;;     drives it (GetSubStatus, Continue, Finish) [SCARLETNX dialog.c]
;;;;   the message dialog (SceMsgDialogParam: the mode at #x50, then the user
;;;;     message's, the system message's, the error code's and the progress
;;;;     bar's parameters): OK, button 1 (OK or YES); a dialog with no button
;;;;     (button type NONE, a system "wait" message, a progress bar) stays
;;;;     RUNNING until the game closes it (sceMsgDialogClose) or aborts it;
;;;;     its text is said (--log 1)
;;;;   the IME dialog (SceImeDialogParam: the most characters at #x2C, the
;;;;     initial text at #x30, the game's buffer at #x34): ENTER with the
;;;;     initial text unchanged
;;;;   the NP dialogs (profile, friends, messages) and the store's checkout:
;;;;     USER_CANCELED, as on a console signed out of PSN
;;;;
;;;; SceIme (the keyboard a game draws itself): it opens, and no key comes
;;;; [VITAHEADERS psp2/libime.h].

(in-package :sys.vita)

(defconstant +cd-err-busy+ #x80020401)
(defconstant +cd-err-null+ #x80020402)
(defconstant +cd-err-not-running+ #x80020404)
(defconstant +cd-err-not-finished+ #x80020410)
(defconstant +cd-err-not-in-use+ #x80020411)

;; the dialogs
(defconstant +dlg-trophy+ 1)
(defconstant +dlg-netcheck+ 2)
(defconstant +dlg-savedata+ 3)
(defconstant +dlg-msg+ 4)
(defconstant +dlg-ime+ 5)
(defconstant +dlg-np-profile+ 6)
(defconstant +dlg-np-friends+ 7)
(defconstant +dlg-np-message+ 8)
(defconstant +dlg-store+ 9)
(defconstant +dlg-np-friends2+ 10)
(defconstant +dlg-facebook+ 11)

(declaim (type u32 *dlg-kind* *dlg-status* *dlg-result* *dlg-sub* *dlg-mode* *dlg-slot* *dlg-user* *dlg-button*))
(defparameter *dlg-kind* 0)
(defparameter *dlg-status* 0)       ; 0 none, 1 running, 2 finished
(defparameter *dlg-result* 0)       ; 0 OK, 1 USER_CANCELED, 2 ABORTED
(defparameter *dlg-sub* 0)          ; the save data dialog's screen's status
(defparameter *dlg-mode* 0)
(defparameter *dlg-slot* 0)
(defparameter *dlg-user* 0)
(defparameter *dlg-button* 0)

(defun dlg-open (param kind status result button)
  (declare (type u32 param kind status result button))
  (cond ((= param 0) +cd-err-null+)
        ((/= *dlg-kind* 0) +cd-err-busy+)
        (t (setq *dlg-kind* kind *dlg-status* status *dlg-result* result *dlg-button* button)
           (say 2 "dialog: " (udec kind) " opens, status " (udec status) " result " (udec result))
           0)))
(defun dlg-status (kind) (declare (type u32 kind)) (if (= *dlg-kind* kind) *dlg-status* 0))
(defun dlg-check (kind)
  "0 when dialog KIND is open and finished, else its error"
  (declare (type u32 kind))
  (cond ((/= *dlg-kind* kind) +cd-err-not-in-use+) ((/= *dlg-status* 2) +cd-err-not-finished+) (t 0)))
(defun dlg-result (out kind size)
  "the result struct (SIZE bytes) at OUT: its result first"
  (declare (type u32 out kind size))
  (let ((e (dlg-check kind)))
    (cond ((/= e 0) e)
          ((= out 0) +cd-err-null+)
          (t (guest-zero out size) (mem-write 32 out *dlg-result* :le) 0))))
(defun dlg-abort (kind)
  (declare (type u32 kind))
  (cond ((/= *dlg-kind* kind) +cd-err-not-in-use+)
        ((/= *dlg-status* 1) +cd-err-not-running+)
        (t (setq *dlg-status* 2 *dlg-result* 2) 0)))
(defun dlg-term (kind)
  (declare (type u32 kind))
  (let ((e (dlg-check kind))) (if (/= e 0) e (progn (setq *dlg-kind* 0 *dlg-status* 0) 0))))

(defmacro define-dialog (prefix kind result &key (result-size #x84))
  "the five calls of a dialog that finishes as it opens with RESULT"
  `(progn
     (defvhle ,(format nil "~ADialogInit" prefix) (param) (dlg-open param ,kind 2 ,result 0))
     (defvhle ,(format nil "~ADialogGetStatus" prefix) () (dlg-status ,kind))
     (defvhle ,(format nil "~ADialogGetResult" prefix) (out) (dlg-result out ,kind ,result-size))
     (defvhle ,(format nil "~ADialogAbort" prefix) () (dlg-abort ,kind))
     (defvhle ,(format nil "~ADialogTerm" prefix) () (dlg-term ,kind))))

(define-dialog "sceNpTrophySetup" +dlg-trophy+ 0)
(define-dialog "sceNetCheck" +dlg-netcheck+ 1)
(define-dialog "sceNpProfile" +dlg-np-profile+ 1)
(define-dialog "sceNpFriendList" +dlg-np-friends+ 1)
(define-dialog "sceNpFriendList2" +dlg-np-friends2+ 1)
(define-dialog "sceNpMessage" +dlg-np-message+ 1)
(define-dialog "sceStoreCheckout" +dlg-store+ 1)
(define-dialog "sceNpSnsFacebook" +dlg-facebook+ 1)

(defvhle "sceCommonDialogUpdate" () 0)
(defvhle "sceCommonDialogSetConfigParam" (param) (if (= param 0) +cd-err-null+ 0))
(defvhle "sceCommonDialogIsRunning" () (if (= *dlg-status* 1) 1 0))
(defvhle "sceCommonDialogGetWorkerThreadId" () 0)

;;; ---- the message dialog ---------------------------------------------------------------------------

(defvhle "sceMsgDialogInit" (param)
  (if (= param 0)
      +cd-err-null+
      (let* ((mode (mem-read 32 (+ param #x50) :le)) (user (mem-read 32 (+ param #x54) :le))
             (sys (mem-read 32 (+ param #x58) :le))
             (buttons (if (and (= mode 1) (/= user 0)) (mem-read 32 user :le) 0))
             (sysmsg (if (and (= mode 2) (/= sys 0)) (mem-read 32 sys :le) 0))
             (waits (or (= mode 4) (and (= mode 1) (= buttons 2))
                        (and (= mode 2) (or (= sysmsg 1) (= sysmsg 5) (= sysmsg 6)))))
             (cancel (and (= mode 1) (= buttons 4))))
        (if (or (< mode 1) (> mode 4))
            #x80100A01                                      ; SCE_MSG_DIALOG_ERROR_PARAM
            (progn
              (let ((e (dlg-open param +dlg-msg+ (if waits 1 2) (if cancel 1 0) (if cancel 0 1))))
                (when (= e 0)
                  (setq *dlg-mode* mode)
                  (when (and (= mode 1) (/= user 0) (/= (mem-read 32 (+ user 4) :le) 0))
                    (let ((m (mem-read 32 (+ user 4) :le))) (say 1 "dialog: " (text m (cstr-len m 512))))))
                e))))))
(defvhle "sceMsgDialogGetStatus" () (dlg-status +dlg-msg+))
;; SceMsgDialogResult (#x2C bytes): the mode, the result, the button
(defvhle "sceMsgDialogGetResult" (out)
  (let ((e (dlg-check +dlg-msg+)))
    (cond ((/= e 0) e)
          ((= out 0) +cd-err-null+)
          (t (guest-zero out #x2C) (mem-write 32 out *dlg-mode* :le) (mem-write 32 (+ out 4) *dlg-result* :le)
             (mem-write 32 (+ out 8) *dlg-button* :le) 0))))
(defvhle "sceMsgDialogClose" ()
  (cond ((/= *dlg-kind* +dlg-msg+) +cd-err-not-in-use+)
        ((/= *dlg-status* 1) +cd-err-not-running+)
        (t (setq *dlg-status* 2) 0)))
(defvhle "sceMsgDialogAbort" () (dlg-abort +dlg-msg+))
(defvhle "sceMsgDialogTerm" () (dlg-term +dlg-msg+))
(defvhle "sceMsgDialogProgressBarInc" () (if (= *dlg-kind* +dlg-msg+) 0 +cd-err-not-in-use+))
(defvhle "sceMsgDialogProgressBarSetValue" () (if (= *dlg-kind* +dlg-msg+) 0 +cd-err-not-in-use+))
(defvhle "sceMsgDialogProgressBarSetMsg" () (if (= *dlg-kind* +dlg-msg+) 0 +cd-err-not-in-use+))

;;; ---- the IME dialog -----------------------------------------------------------------------------------

(defvhle "sceImeDialogInit" (param)
  (let ((e (dlg-open param +dlg-ime+ 2 0 2)))
    (when (= e 0)
      ;; the text: the initial text (UTF-16, at most the most characters) into the game's buffer
      (let ((max (mem-read 32 (+ param #x2C) :le)) (init (mem-read 32 (+ param #x30) :le))
            (buf (mem-read 32 (+ param #x34) :le)) (n 0))
        (declare (type u32 n))
        (unless (= buf 0)
          (unless (= init 0)
            (loop while (and (< n max) (< n 2048) (/= (mem-read 16 (+ init (* 2 n)) :le) 0))
                  do (mem-write 16 (+ buf (* 2 n)) (mem-read 16 (+ init (* 2 n)) :le) :le) (setq n (+ n 1))))
          (mem-write 16 (+ buf (* 2 n)) 0 :le))))
    e))
(defvhle "sceImeDialogGetStatus" () (dlg-status +dlg-ime+))
;; SceImeDialogResult (#x24 bytes): the result, the button (2 ENTER)
(defvhle "sceImeDialogGetResult" (out)
  (let ((e (dlg-check +dlg-ime+)))
    (cond ((/= e 0) e)
          ((= out 0) +cd-err-null+)
          (t (guest-zero out #x24) (mem-write 32 out *dlg-result* :le) (mem-write 32 (+ out 4) *dlg-button* :le) 0))))
(defvhle "sceImeDialogAbort" () (dlg-abort +dlg-ime+))
(defvhle "sceImeDialogTerm" () (dlg-term +dlg-ime+))

;;; ---- the save data dialog ---------------------------------------------------------------------------
;;; SceSaveDataDialogParam: the mode at #x50, the fixed parameter's pointer at #x58 (its first word the slot),
;;; the game's user data at #x78 (#x98 bytes). SceSaveDataDialogResult: mode, result, button (1 YES), slot,
;;; a SceSaveDataDialogSlotInfo pointer (isExist, the slot's parameters), the user data

(defun save-dialog-slot (param)
  (declare (type u32 param))
  (let ((fixed (mem-read 32 (+ param #x58) :le))) (if (= fixed 0) 0 (mem-read 32 fixed :le))))

(defvhle "sceSaveDataDialogInit" (param)
  (let ((e (dlg-open param +dlg-savedata+ 1 0 1)))
    (when (= e 0)
      (setq *dlg-sub* 2 *dlg-mode* (mem-read 32 (+ param #x50) :le) *dlg-slot* (save-dialog-slot param)
            *dlg-user* (mem-read 32 (+ param #x78) :le)))
    e))
(defvhle "sceSaveDataDialogGetStatus" () (dlg-status +dlg-savedata+))
(defvhle "sceSaveDataDialogGetSubStatus" ()
  (if (and (= *dlg-kind* +dlg-savedata+) (= *dlg-status* 1)) *dlg-sub* 0))
(defvhle "sceSaveDataDialogContinue" (param)
  (cond ((= param 0) +cd-err-null+)
        ((or (/= *dlg-kind* +dlg-savedata+) (/= *dlg-status* 1)) +cd-err-not-running+)
        (t (setq *dlg-mode* (mem-read 32 (+ param #x50) :le) *dlg-sub* 2)
           (unless (= (save-dialog-slot param) 0) (setq *dlg-slot* (save-dialog-slot param)))
           0)))
(defvhle "sceSaveDataDialogFinish" (param)
  (cond ((= param 0) +cd-err-null+)
        ((or (/= *dlg-kind* +dlg-savedata+) (/= *dlg-status* 1)) +cd-err-not-running+)
        ((/= *dlg-sub* 2) +cd-err-not-finished+)
        (t (setq *dlg-status* 2 *dlg-sub* 1) 0)))
(defvhle "sceSaveDataDialogGetResult" (out)
  (cond ((/= *dlg-kind* +dlg-savedata+) +cd-err-not-finished+)
        ((= out 0) +cd-err-null+)
        ((and (/= *dlg-status* 2) (/= *dlg-sub* 2)) +cd-err-not-finished+)
        (t (mem-write 32 out *dlg-mode* :le)
           (mem-write 32 (+ out 4) *dlg-result* :le)
           (mem-write 32 (+ out 8) (if (= *dlg-result* 0) 1 0) :le)
           (mem-write 32 (+ out 12) *dlg-slot* :le)
           (let ((info (mem-read 32 (+ out 16) :le)))
             (unless (= info 0)
               (mem-write 32 info (slot-exists-p *dlg-slot*) :le)
               (mem-write 32 (+ info 4) 0 :le)))
           (mem-write 32 (+ out 20) *dlg-user* :le)
           0)))
(defvhle "sceSaveDataDialogAbort" () (dlg-abort +dlg-savedata+))
(defvhle "sceSaveDataDialogTerm" () (dlg-term +dlg-savedata+))
(defvhle "sceSaveDataDialogProgressBarInc" () (if (= *dlg-kind* +dlg-savedata+) 0 +cd-err-not-in-use+))
(defvhle "sceSaveDataDialogProgressBarSetValue" () (if (= *dlg-kind* +dlg-savedata+) 0 +cd-err-not-in-use+))
(defvhle "sceSaveDataDialogSubClose" () (if (= *dlg-kind* +dlg-savedata+) 0 +cd-err-not-in-use+))

;;; ---- SceIme: a keyboard that opens and gives no key ----------------------------------------------------

(declaim (type u32 *ime-open*))
(defparameter *ime-open* 0)
(defvhle "sceImeOpen" (param)
  (cond ((= param 0) #x80100702)                              ; SCE_IME_ERROR_INVALID_POINTER
        ((= *ime-open* 1) #x80100700)                         ; SCE_IME_ERROR_ALREADY_OPENED
        (t (setq *ime-open* 1) (say 1 "ime: the keyboard opens, and no key comes") 0)))
(defvhle "sceImeUpdate" () (if (= *ime-open* 1) 0 #x80100701))
(defvhle "sceImeClose" () (if (= *ime-open* 1) (progn (setq *ime-open* 0) 0) #x80100701))
(defvhle "sceImeSetText" () (if (= *ime-open* 1) 0 #x80100701))
(defvhle "sceImeSetCaret" () (if (= *ime-open* 1) 0 #x80100701))
(defvhle "sceImeSetPreeditGeometry" () (if (= *ime-open* 1) 0 #x80100701))
