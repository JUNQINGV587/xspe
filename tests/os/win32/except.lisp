;;;; except.lisp - the exception layout's place and the floating-point exception codes (src/os/win32/nt/except.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Evaluated by ctil (no kit, no guest). The layout is Wine's exc_stack_layout: 5C0h bytes (its C_ASSERT), its
;;;; record at 4F0h and its machine frame at 590h, at a 64-byte boundary below the 16-byte aligned stack pointer
;;;; ([WINESRC] dlls/ntdll/unix/signal_x86_64.c, setup_raise_exception, with no XSAVE area). The codes are
;;;; include/ntstatus.h's, chosen from the unmasked flags as fpe_handler gets them.

(in-package :os.win32)

(defun t-exc-check (what got want)
  (unless (= got want)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)
    (error "except.lisp")))

(t-exc-check "size" +exc-layout-size+ #x5C0)
(t-exc-check "record" +exc-rec+ #x4F0)
(t-exc-check "machine frame" +exc-mframe+ #x590)
;; RSP 10000F08h: aligned to 16, 10000F00h; less 5C0h, 10000940h; to 64, 10000940h
(t-exc-check "layout at 10000F08" (exc-layout #x10000F08) #x10000940)
(t-exc-check "layout at 10001000" (exc-layout #x10001000) #x10000A40)
;; MXCSR 1F80h (all masked) with ZE unmasked (bit 9 clear) and ZE raised (bit 2)
(t-exc-check "divide by zero" (exc-flt-code #x1D84 (ash #x1D84 -7)) +exc-flt-divide-by-zero+)
;; IE and PE raised, PE masked: invalid
(t-exc-check "invalid" (exc-flt-code #x1E21 (ash #x1E21 -7)) +exc-flt-invalid+)
;; x87: IE with the stack fault flag (SF, bit 6) is a stack check
(t-exc-check "stack check" (exc-flt-code #x41 #x7E) +exc-flt-stack-check+)
;; a masked overflow alone (OE raised, masked) and an unmasked underflow: underflow
(t-exc-check "underflow" (exc-flt-code #x18 #x2F) +exc-flt-underflow+)
(format t "PASS: exceptions~%")
