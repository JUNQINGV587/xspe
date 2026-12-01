;;;; libc.lisp - the C library as HLE: the game's libc.prx replaced.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game ships its C library (sce_module/libc.prx). The HLE replaces it
;;;; (the one shipped module that is: hle-replaces-p below, boot.lisp's
;;;; hook), so its imports bind by NID to the functions here; the other
;;;; shipped modules (libSceFios2.prx, Unity's Media/Modules) stay guest
;;;; code. The functions are the C standard's [C11] and POSIX's, written on
;;;; the guest's memory; their NIDs are computed from their names (nid.lisp).

(in-package :sys.orbis)

;; (guest-str= ea len "lit"): are the LEN bytes at EA the literal's
(defmacro guest-str= (ea len lit)
  (let ((e (gensym "E")))
    `(let ((,e ,ea))
       (and (= ,len ,(length lit))
            ,@(loop for c across lit for i from 0 collect `(= (mem-read 8 (+ ,e ,i)) ,(char-code c)))))))

(defun hle-replaces-p (name len)
  (declare (type u64 name) (type u32 len))
  (guest-str= name len "libc.prx"))
