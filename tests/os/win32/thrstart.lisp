;;;; thrstart.lisp - win32_thrstart: a thread's start RSP is that of a function just called.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A new thread's start CONTEXT had Rsp = the stack's top, 16-aligned: each ran 8 bytes off the x64 alignment, and
;;;; RtlUserThreadStart's home slots were above the stack. The interpreter does not fault a misaligned movaps, so
;;;; Mono's own check found it (mini/tramp-amd64.c, stack_unaligned: Unity's "Begin MonoManager ReloadAssembly",
;;;; then E0000001). [WINE1123] dlls/ntdll/unix/signal_x86_64.c, call_init_thunk: Rsp StackBase - 28h.

(in-package :os.win32)

(defvar *ts-fail* 0)
(defun ts-check (what got want)
  (unless (eql got want)
    (incf *ts-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(ts-check "the main stack's start RSP" (thread-start-rsp +stack-end+) (- +stack-end+ #x28))
(ts-check "8 mod 16, as after a call" (logand (thread-start-rsp +stack-end+) 15) 8)
(ts-check "the home slots below the top" (if (<= (+ (thread-start-rsp #x13F00000) 8 32) #x13F00000) 1 0) 1)
(ts-check "a top not 16-aligned" (logand (thread-start-rsp #x13F00008) 15) 8)

(if (= *ts-fail* 0) (format t "PASS: thread start~%") (format t "~D failed~%" *ts-fail*))
