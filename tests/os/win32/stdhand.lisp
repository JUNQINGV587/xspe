;;;; stdhand.lisp - win32_stdhand: the process's standard handles, the kit's console.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The process parameters' StandardInput, StandardOutput and StandardError (20h, 28h, 30h; [WINESRC]
;;;; include/winternl.h) were null, so what a program wrote there was lost (Mono's fatal message among it).
;;;; Wine gives them the terminal's descriptors; here each is a file object on the kit's console
;;;; (nt/file.lisp): a write's bytes reach the console, a read is the end of the file (no input).

(in-package :os.win32)

(defvar *sh-fail* 0)
(defun sh-check (what got want)
  (unless (eql got want)
    (incf *sh-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(obj-reset)
(file-reset)
(defconstant +sh-params+ #x200000)
(file-std-handles +sh-params+)
(dotimes (k 3)
  (sh-check "a standard handle is a file object" (obj-kind (mem-read 64 (+ +sh-params+ #x20 (* 8 k)) :le)) +obj-file+))

;; NtWriteFile on StandardOutput: the line reaches the console
(defconstant +sh-buf+ #x210000)
(let ((text "console line from the guest"))
  (dotimes (i (length text)) (mem-write 8 (+ +sh-buf+ i) (char-code (char text i))))
  (mem-write 8 (+ +sh-buf+ (length text)) 10)
  (sh-check "the write's status"
            (file-io (mem-read 64 (+ +sh-params+ #x28) :le) 0 #x220000 +sh-buf+ (+ 1 (length text)) 0 1) 0)
  (sh-check "the bytes written" (mem-read 64 #x220008 :le) (+ 1 (length text))))

;; NtReadFile on StandardInput: the end of the file
(sh-check "a read" (file-io (mem-read 64 (+ +sh-params+ #x20) :le) 0 #x220000 +sh-buf+ 16 0 0) +status-end-of-file+)
;; StandardInput is read only
(sh-check "a write to the input" (file-io (mem-read 64 (+ +sh-params+ #x20) :le) 0 #x220000 +sh-buf+ 1 0 1)
          +status-access-denied+)

(if (= *sh-fail* 0) (format t "PASS: standard handles~%") (format t "~D failed~%" *sh-fail*))
