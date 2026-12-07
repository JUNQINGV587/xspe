;;;; a64hz.lisp - what the A64 recompiler (src/rec/a64x86.lisp) takes from Horizon's kernel, for tests/rec/a64diff.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after the A64 files and before src/rec, in place of
;;;; src/sys/horizon/kernel: its package and OS-RUN (a thread's A64 code up
;;;; to an exception, a jump to 0 or MAX instructions), as thread.lisp has
;;;; them. The recompiler redefines OS-RUN to run blocks.

(defpackage :sys.horizon.kernel
  (:use :cl :core :isa.a64))

(in-package :sys.horizon.kernel)

(defun os-run (cpu max)
  (declare (type a64 cpu) (type (unsigned-byte 32) max))
  (a64-run cpu 0 max))
