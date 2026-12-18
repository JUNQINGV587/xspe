;;;; thrctx.lisp - win32_thrctx: NtGetContextThread and NtSetContextThread of a thread not running.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Mono's collector suspends each thread and reads its registers (GetThreadContext) before it scans them; the
;;;; layer refused another thread's context, and Mono tried a million times, then aborted. A thread not running
;;;; has its registers in its record (nt/thread.lisp, THREAD-SAVE); THREAD-CONTEXT-OTHER reads them into a
;;;; CONTEXT, or writes them from one, and leaves the running thread's registers as they were ([WINESRC]
;;;; dlls/ntdll/unix/thread.c, NtGetContextThread and NtSetContextThread; the CONTEXT layout of context.lisp:
;;;; ContextFlags 30h, Rax 78h, Rsp 98h, Rip F8h).

(in-package :os.win32)

(defvar *tc-fail* 0)
(defun tc-check (what got want)
  (unless (eql got want)
    (incf *tc-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

;; two threads: 0 runs (RAX 1111h, RIP 401000h), 1 stopped (RAX 2222h, RSP 7FF00h, RIP 402000h)
(setq *thr-count* 2 *thr-cur* 0)
(setf (aref *thr-state* 0) 1 (aref *thr-state* 1) 1)
(setf (gpr 0) #x1111 (gpr 4) #x7FE00 (isa.x86:x86-rip *cpu*) #x401000)
(setf (aref *thr-gpr* 16) #x2222 (aref *thr-gpr* 20) #x7FF00 (aref *thr-rip* 1) #x402000 (aref *thr-rflags* 1) #x202)
(setq *cpu-rip-set* 0)

;; GetThreadContext of thread 1, CONTEXT_ALL
(defconstant +tc-ctx+ #x200000)
(mem-write 32 (+ +tc-ctx+ #x30) +context-all+ :le)
(thread-context-other 1 +tc-ctx+ +context-all+ 0)
(tc-check "its Rax" (mem-read 64 (+ +tc-ctx+ #x78) :le) #x2222)
(tc-check "its Rsp" (mem-read 64 (+ +tc-ctx+ #x98) :le) #x7FF00)
(tc-check "its Rip" (mem-read 64 (+ +tc-ctx+ #xF8) :le) #x402000)
(tc-check "the running thread's RAX kept" (gpr 0) #x1111)
(tc-check "the running thread's RSP kept" (gpr 4) #x7FE00)
(tc-check "the running thread's RIP kept" (isa.x86:x86-rip *cpu*) #x401000)

;; SetThreadContext of thread 1: RAX 3333h, RIP 403000h
(mem-write 64 (+ +tc-ctx+ #x78) #x3333 :le)
(mem-write 64 (+ +tc-ctx+ #xF8) #x403000 :le)
(thread-context-other 1 +tc-ctx+ 0 1)
(tc-check "its record's RAX" (aref *thr-gpr* 16) #x3333)
(tc-check "its record's RIP" (aref *thr-rip* 1) #x403000)
(tc-check "the running thread's RAX still kept" (gpr 0) #x1111)
(tc-check "the running thread's RIP still kept" (isa.x86:x86-rip *cpu*) #x401000)
(tc-check "the call's RIP-set flag kept" *cpu-rip-set* 0)

(if (= *tc-fail* 0) (format t "PASS: thread contexts~%") (format t "~D failed~%" *tc-fail*))
