;;;; msgdlg.lisp - cellMsgDialog (exported by cellSysutil): system message dialogs, without a screen.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game opens a dialog over its own frames (a message, buttons, up to two
;;;; progress bars) and learns how it ended through a callback,
;;;; callback(button, userdata), which the system calls from inside
;;;; cellSysutilCheckCallback (sysutil.lisp delivers it after the pending
;;;; events). There is no overlay here: the message and the progress bars'
;;;; texts go to the log, and the user answers at once:
;;;;
;;;;   no buttons   the dialog stays open until cellMsgDialogClose (or
;;;;                Abort); Close ends it with CELL_MSGDIALOG_BUTTON_NONE
;;;;   OK           answered OK
;;;;   YES/NO       answered with the default cursor's button (YES unless
;;;;                the type asks for NO)
;;;;
;;;; At most one dialog is open; one more is CELL_SYSUTIL_ERROR_BUSY. Calls
;;;; that need an open dialog say CELL_MSGDIALOG_ERROR_DIALOG_NOT_OPENED.

(in-package :sys.ps3.lv2)

(defconstant cell_msgdialog_error_param #x8002B301)
(defconstant cell_msgdialog_error_dialog_not_opened #x8002B302)

(defconstant cell_msgdialog_type_button_type_mask #x70)
(defconstant cell_msgdialog_type_button_type_none #x00)
(defconstant cell_msgdialog_type_button_type_yesno #x10)
(defconstant cell_msgdialog_type_button_type_ok #x20)
(defconstant cell_msgdialog_type_default_cursor_no #x100)
(defconstant cell_msgdialog_type_progressbar_mask #x3000)   ; 1 or 2 bars, in bits 12-13

(defconstant cell_msgdialog_button_none #xFFFFFFFF)         ; -1
(defconstant cell_msgdialog_button_ok 1)
(defconstant cell_msgdialog_button_yes 1)
(defconstant cell_msgdialog_button_no 2)

(declaim (type (unsigned-byte 8) *msgdlg-open* *msgdlg-due*)
         (type (unsigned-byte 32) *msgdlg-type* *msgdlg-func* *msgdlg-data* *msgdlg-button*)
         (type (simple-array (unsigned-byte 32) (2)) *msgdlg-progress*))
(defparameter *msgdlg-open* 0)
(defparameter *msgdlg-due* 0)          ; 1: the callback is owed (CheckCallback delivers it)
(defparameter *msgdlg-type* 0)
(defparameter *msgdlg-func* 0)         ; the callback's OPD, 0 for none
(defparameter *msgdlg-data* 0)
(defparameter *msgdlg-button* 0)       ; what the callback is told
(defparameter *msgdlg-progress* (make-array 2 :element-type '(unsigned-byte 32) :initial-element 0))

(defun msgdlg-reset ()
  (setq *msgdlg-open* 0 *msgdlg-due* 0 *msgdlg-type* 0 *msgdlg-func* 0 *msgdlg-data* 0 *msgdlg-button* 0)
  (dotimes (i 2) (setf (aref *msgdlg-progress* i) 0)))

(defun msgdlg-say (what text)
  "log a text of the dialog: WHAT is 0 the message, 1 or 2 a progress bar"
  (declare (type (unsigned-byte 32) what text))
  (host-write-string (case what (0 "msgdialog: ") (1 "msgdialog bar 1: ") (t "msgdialog bar 2: ")))
  (unless (= text 0)
    (lib:host-write-bytes text (lib:cstr-len text 512)))
  (host-newline))

(defun msgdlg-end (button)
  "the open dialog ends with BUTTON: its callback is owed"
  (declare (type (unsigned-byte 32) button))
  (setq *msgdlg-open* 0 *msgdlg-button* button *msgdlg-due* (if (= *msgdlg-func* 0) 0 1))
  nil)

(defun msgdlg-bars ()
  "the number of progress bars of the open dialog"
  (ldb (byte 2 12) *msgdlg-type*))

(defun msgdlg-open (type func data)
  "open a dialog of TYPE whose callback is FUNC(button, DATA); the user answers at once"
  (declare (type (unsigned-byte 32) type func data))
  (setq *msgdlg-open* 1 *msgdlg-due* 0 *msgdlg-type* type *msgdlg-func* func *msgdlg-data* data)
  (dotimes (i 2) (setf (aref *msgdlg-progress* i) 0))
  (let ((buttons (logand type cell_msgdialog_type_button_type_mask)))
    (cond ((= buttons cell_msgdialog_type_button_type_ok) (msgdlg-end cell_msgdialog_button_ok))
          ((= buttons cell_msgdialog_type_button_type_yesno)
           (msgdlg-end (if (logtest type cell_msgdialog_type_default_cursor_no)
                           cell_msgdialog_button_no
                           cell_msgdialog_button_yes)))))
  cell_ok)

(defhle "cellSysutil" "cellMsgDialogOpen2" ((type u32) (msg u32) (func u32) (data u32) (ext u32))
  (cond ((= msg 0) cell_msgdialog_error_param)
        ((or (= *msgdlg-open* 1) (= *msgdlg-due* 1)) cell_sysutil_error_busy)
        (t (msgdlg-say 0 msg) (msgdlg-open type func data))))

(defhle "cellSysutil" "cellMsgDialogOpen" ((type u32) (msg u32) (func u32) (data u32) (ext u32))
  (cond ((= msg 0) cell_msgdialog_error_param)
        ((or (= *msgdlg-open* 1) (= *msgdlg-due* 1)) cell_sysutil_error_busy)
        (t (msgdlg-say 0 msg) (msgdlg-open type func data))))

;; an error dialog: the message is the code's (shown as its hex), one OK button
(defhle "cellSysutil" "cellMsgDialogOpenErrorCode" ((code u32) (func u32) (data u32) (ext u32))
  (cond ((or (= *msgdlg-open* 1) (= *msgdlg-due* 1)) cell_sysutil_error_busy)
        (t (host-write-string "msgdialog: error ")
           (host-write-hex code 8)
           (host-newline)
           (msgdlg-open cell_msgdialog_type_button_type_ok func data))))

;; DELAY (milliseconds before the dialog fades) is not waited for
(defhle "cellSysutil" "cellMsgDialogClose" ((delay u32))
  (if (= *msgdlg-open* 0)
      cell_msgdialog_error_dialog_not_opened
      (progn (msgdlg-end cell_msgdialog_button_none) cell_ok)))

;; ended at once, without the callback
(defhle "cellSysutil" "cellMsgDialogAbort" ()
  (if (= *msgdlg-open* 0)
      cell_msgdialog_error_dialog_not_opened
      (progn (setq *msgdlg-open* 0 *msgdlg-due* 0) cell_ok)))

(defun msgdlg-bar-error (bar)
  (declare (type (unsigned-byte 32) bar))
  (cond ((= *msgdlg-open* 0) cell_msgdialog_error_dialog_not_opened)
        ((>= bar (msgdlg-bars)) cell_msgdialog_error_param)
        (t cell_ok)))

(defhle "cellSysutil" "cellMsgDialogProgressBarSetMsg" ((bar u32) (msg u32))
  (let ((e (msgdlg-bar-error bar)))
    (cond ((/= e cell_ok) e)
          ((= msg 0) cell_msgdialog_error_param)
          (t (msgdlg-say (+ bar 1) msg) cell_ok))))

;; the bar's position, a percentage
(defhle "cellSysutil" "cellMsgDialogProgressBarInc" ((bar u32) (delta u32))
  (let ((e (msgdlg-bar-error bar)))
    (if (/= e cell_ok)
        e
        (progn (setf (aref *msgdlg-progress* bar) (min 100 (+ (aref *msgdlg-progress* bar) delta)))
               cell_ok))))

(defhle "cellSysutil" "cellMsgDialogProgressBarReset" ((bar u32))
  (let ((e (msgdlg-bar-error bar)))
    (if (/= e cell_ok)
        e
        (progn (setf (aref *msgdlg-progress* bar) 0) cell_ok))))

(defun msgdlg-deliver (cpu)
  "from cellSysutilCheckCallback: call the callback of a dialog that ended,
   returning into CheckCallback again -> T when it was called"
  (declare (type ppu cpu))
  (if (= *msgdlg-due* 0)
      nil
      (progn
        (setq *msgdlg-due* 0)
        (hle-tail-call cpu *msgdlg-func* (hle-thunk-address (hle-index "cellSysutil" "cellSysutilCheckCallback"))
                       (sext 32 *msgdlg-button*) *msgdlg-data*)
        t)))
