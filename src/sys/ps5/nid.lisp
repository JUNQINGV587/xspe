;;;; nid.lisp - the PS5's own HLE functions by NID: a declaration only, so far.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PS5's system libraries are not the PS4's (libSceAgc instead of
;;;; libSceGnmDriver, among many: [ANYPS5] core/libs/prx declares them), so
;;;; the machine has a NID table of its own beside the kernel's that
;;;; src/sys/orbis shares. A NID is the symbol's name hashed: the first 8
;;;; bytes of SHA-1(name || a fixed 16-byte salt), read little-endian, as
;;;; eleven characters of a base-64 alphabet ([SHADPS4]
;;;; src/core/module.cpp, StringToNid; checked here for sceAgcInit, whose
;;;; NID [ANYPS5] docs/dev/debt/libSceAgc.md gives). DEFPS5HLE checks the
;;;; NID it is given against the one src/sys/orbis/nid.lisp computes.
;;;;
;;;;   (defps5hle "sceAgcInit" "kW3GLb7QfPg" "libSceAgc")
;;;;
;;;; declares one: its name, NID and library, recorded at compile time in
;;;; *PS5-HLE* (name nid library function), and a function HLE/<NAME> that
;;;; says it is not implemented and returns ORBIS_KERNEL_ERROR_ENOSYS
;;;; (#x8002004E, [SHADPS4] src/core/libraries/kernel/orbis_error.h). How
;;;; an import is bound to it (src/sys/orbis/link.lisp's HLE-RESOLVE, a stub
;;;; until the shared HLE's dispatch lands) and how it reads its arguments
;;;; are the shared area's: it takes none until then, and an import of it
;;;; is linked as unknown.

(in-package :sys.ps5)

(defconstant +orbis-enosys+ #x8002004E)

(declaim (type u64 *ps5-hle-todo*))
(defparameter *ps5-hle-todo* 0)         ; calls of HLE functions without a body

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *ps5-hle* nil "((name nid library function) ...), the last declared first"))

(defmacro defps5hle (name nid library)
  (let ((fn (intern (concatenate 'string "HLE/" (string-upcase name)))))
    ;; the NID written must be the name's (src/sys/orbis/nid.lisp computes it)
    (unless (string= (nid-string (compute-orbis-nid name)) nid)
      (error "defps5hle: ~A's NID is ~A, not ~A" name (nid-string (compute-orbis-nid name)) nid))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setq *ps5-hle* (cons (list ,name ,nid ,library ',fn)
                               (remove ,name *ps5-hle* :key #'first :test #'string=))))
       (defun ,fn ()
         (setq *ps5-hle-todo* (wrap 64 (+ *ps5-hle-todo* 1)))
         (say 1 "hle: " ,library " " ,name " (" ,nid ") is not implemented")
         +orbis-enosys+))))

;; libSceAgc: the PS5's graphics library (its command buffers and state)
(defps5hle "sceAgcInit" "kW3GLb7QfPg" "libSceAgc")
