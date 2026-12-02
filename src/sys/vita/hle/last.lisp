;;;; last.lisp - the HLE's dispatch, made once every function is defined.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; hle-resolve (a NID -> its function's index, for link.lisp), hle-call
;;;; (an index -> the function run, for cpu.lisp), hle-name, the call counts
;;;; (hle.lisp's define-vita-dispatch).

(in-package :sys.vita)

(define-vita-dispatch)
