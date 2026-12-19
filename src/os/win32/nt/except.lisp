;;;; except.lisp - exceptions: a CPU fault or NtRaiseException given to ntdll's KiUserExceptionDispatcher.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As Wine's Unix side does it ([WINESRC] dlls/ntdll/unix/signal_x86_64.c, setup_raise_exception and
;;;; call_user_exception_dispatcher): the thread's stack gets the layout exc_stack_layout (5C0h bytes, 64-byte
;;;; aligned below the stack pointer): the CONTEXT at 0, its CONTEXT_EX at 4D0h, the EXCEPTION_RECORD at 4F0h,
;;;; the machine frame (Rip, Cs, EFlags, Rsp, Ss) at 590h; RSP points at it and RIP at KiUserExceptionDispatcher,
;;;; which looks for a handler and ends with NtContinue (or NtRaiseException, not first chance).
;;;;
;;;; No XSAVE area is given: the CONTEXT_EX is context_init_xstate's of no buffer (XState 0, 25; All and Legacy
;;;; the CONTEXT, All 18h bytes longer), and the CONTEXT's flags hold no CONTEXT_XSTATE (the AVX state above
;;;; XMM is not handed to a handler: a gap).
;;;;
;;;; EXCEPTION_RECORD (98h bytes): ExceptionCode 0, ExceptionFlags 4, ExceptionRecord 8, ExceptionAddress 10h,
;;;; NumberParameters 18h, ExceptionInformation[15] 20h ([WINESRC] include/winnt.h, facts).
;;;;
;;;; A CPU fault (src/sys/x64/cpu.lisp's hook CPU-FAULT) is a signal to Wine: the record its handlers make of the
;;;; trap (segv_handler, trap_handler, fpe_handler). The x86 description leaves RIP at the faulting instruction,
;;;; INT3 too: that is the address Wine reports after it backs up over the int3. No memory fault is made by the
;;;; flat guest memory (#PF is not raised): a page fault's record is described for when it is.

(in-package :os.win32)

(defconstant +exc-layout-size+ #x5C0)
(defconstant +exc-ctx-ex+ #x4D0)
(defconstant +exc-rec+ #x4F0)
(defconstant +exc-mframe+ #x590)
(defconstant +exc-rec-size+ #x98)

;; [WINESRC] include/ntstatus.h
(defconstant +exc-access-violation+ #xC0000005)
(defconstant +exc-guard-page+ #x80000001)          ; STATUS_GUARD_PAGE_VIOLATION ([WINESRC] include/ntstatus.h)
(defconstant +exc-illegal-instruction+ #xC000001D)
(defconstant +exc-int-divide-by-zero+ #xC0000094)
(defconstant +exc-int-overflow+ #xC0000095)
(defconstant +exc-array-bounds+ #xC000008C)
(defconstant +exc-stack-overflow+ #xC00000FD)
(defconstant +exc-misalignment+ #x80000002)
(defconstant +exc-breakpoint+ #x80000003)
(defconstant +exc-single-step+ #x80000004)
(defconstant +exc-flt-denormal+ #xC000008D)
(defconstant +exc-flt-divide-by-zero+ #xC000008E)
(defconstant +exc-flt-inexact+ #xC000008F)
(defconstant +exc-flt-invalid+ #xC0000090)
(defconstant +exc-flt-overflow+ #xC0000091)
(defconstant +exc-flt-stack-check+ #xC0000092)
(defconstant +exc-flt-underflow+ #xC0000093)

(defun exc-flt-code (status mask)
  "the EXCEPTION_FLT_ code of the unmasked exceptions of STATUS (MXCSR's or the x87 status word's flags 0-5)
   and MASK (their mask bits, 0-5), in the order Linux gives FPE_ codes *(unverified: Linux's
   fpu__exception_code, from memory)*, mapped as fpe_handler maps them"
  (declare (type u32 status mask))
  (let ((e (logand status (lognot mask) #x3F)))
    (cond ((logbitp 0 e) (if (logbitp 6 status) +exc-flt-stack-check+ +exc-flt-invalid+))
          ((logbitp 2 e) +exc-flt-divide-by-zero+)
          ((logbitp 3 e) +exc-flt-overflow+)
          ((/= (logand e #x12) 0) +exc-flt-underflow+)
          ((logbitp 5 e) +exc-flt-inexact+)
          (t +exc-flt-invalid+))))

(defun exc-layout (rsp)
  "the exc_stack_layout's address below RSP (no XSAVE area)"
  (declare (type u64 rsp))
  (logand (- (logand rsp (lognot 15)) +exc-layout-size+) (lognot 63)))

(defun exc-finish (stack)
  "the CONTEXT_EX and the machine frame of the layout at STACK, whose CONTEXT and record are written; the
   thread goes on at KiUserExceptionDispatcher with RSP STACK"
  (declare (type u64 stack))
  (let ((x (+ stack +exc-ctx-ex+)) (m (+ stack +exc-mframe+)) (c *cpu*))
    ;; [WINESRC] dlls/ntdll/unix/signal_x86_64.c, context_init_xstate (no buffer)
    (mem-write 32 x (wrap 32 (- +context-size+)) :le)
    (mem-write 32 (+ x 4) (+ +context-size+ 24) :le)
    (mem-write 32 (+ x 8) (wrap 32 (- +context-size+)) :le)
    (mem-write 32 (+ x 12) +context-size+ :le)
    (mem-write 32 (+ x 16) 0 :le)
    (mem-write 32 (+ x 20) 25 :le)
    (mem-write 64 m (mem-read 64 (+ stack #xF8) :le) :le)
    (mem-write 64 (+ m 8) (win-sel 1) :le)
    (mem-write 64 (+ m 16) (mem-read 32 (+ stack #x44) :le) :le)
    (mem-write 64 (+ m 24) (mem-read 64 (+ stack #x98) :le) :le)
    (mem-write 64 (+ m 32) (win-sel 2) :le)
    (setf (gpr 4) stack)
    ;; setup_raise_exception: the single-step, direction and alignment-check flags cleared
    (setf (isa.x86:x86-rflags c) (logand (isa.x86:x86-rflags c) (lognot #x40500)))
    (setf (isa.x86:x86-rip c) (wine-export "KiUserExceptionDispatcher")))
  nil)

(defun exc-raise-cpu (code nparams p0 p1)
  "the CPU's state at its faulting instruction given to KiUserExceptionDispatcher as exception CODE with
   NPARAMS parameters P0 and P1 (setup_raise_exception)"
  (declare (type u32 code nparams) (type u64 p0 p1))
  (let* ((rip (isa.x86:x86-rip *cpu*)) (stack (exc-layout (gpr 4))) (r (+ stack +exc-rec+)))
    (declare (type u64 rip stack r))
    (guest-zero stack +exc-layout-size+)
    (context-save stack +context-all+)
    (mem-write 32 r code :le)
    (mem-write 64 (+ r #x10) rip :le)
    (mem-write 32 (+ r #x18) nparams :le)
    (mem-write 64 (+ r #x20) p0 :le)
    (mem-write 64 (+ r #x28) p1 :le)
    (say 2 "win32: exception " (hex code 8) " at " (hex rip 8))
    (exc-finish stack))
  nil)

;; the machine's CPU fault (src/sys/x64/cpu.lisp's hook): the record Wine's signal handlers make of the trap
;; ([WINESRC] dlls/ntdll/unix/signal_x86_64.c, segv_handler, trap_handler, fpe_handler); the x86
;; description's kinds (src/isa/x86/state.lisp, defexceptions) are the vector + 1

(defun exc-say-regs ()
  "the general registers of the faulting instruction, at log level 2 (RAX to R15 in encoding order, then RIP)"
  (say 2 "win32: rax " (hex (gpr 0) 16) " rcx " (hex (gpr 1) 16) " rdx " (hex (gpr 2) 16) " rbx " (hex (gpr 3) 16))
  (say 2 "win32: rsp " (hex (gpr 4) 16) " rbp " (hex (gpr 5) 16) " rsi " (hex (gpr 6) 16) " rdi " (hex (gpr 7) 16))
  (say 2 "win32: r8  " (hex (gpr 8) 16) " r9  " (hex (gpr 9) 16) " r10 " (hex (gpr 10) 16) " r11 " (hex (gpr 11) 16))
  (say 2 "win32: r12 " (hex (gpr 12) 16) " r13 " (hex (gpr 13) 16) " r14 " (hex (gpr 14) 16) " r15 " (hex (gpr 15) 16))
  (say 2 "win32: rip " (hex (isa.x86:x86-rip *cpu*) 16) " thread " (hex (thread-current) 1))
  (when (>= *fmt-verbose* 2) (say-trail))
  ;; the qwords at RSP (a return address, after a call to a bad target), when the stack's page is committed
  (let ((i (vm-find (gpr 4))))
    (declare (type (signed-byte 32) i))
    (when (and (>= i 0) (= (aref *vm-state* i) +vm-committed+) (< (logand (gpr 4) #xFFF) #xFE0))
      (say 2 "win32: [rsp] " (hex (mem-read 64 (gpr 4) :le) 16) " " (hex (mem-read 64 (+ (gpr 4) 8) :le) 16) " "
           (hex (mem-read 64 (+ (gpr 4) 16) :le) 16) " " (hex (mem-read 64 (+ (gpr 4) 24) :le) 16))))
  nil)

(defun cpu-fault ()
  (when (not (wine-ntdll-p)) (return-from cpu-fault 0))
  (let ((c *cpu*))
    (case (isa.x86:x86-fault c)
      (1 (exc-raise-cpu +exc-int-divide-by-zero+ 0 0 0))
      (2 (exc-raise-cpu +exc-single-step+ 0 0 0))
      (4 (exc-raise-cpu +exc-breakpoint+ 1 0 0))
      (5 (exc-raise-cpu +exc-int-overflow+ 0 0 0))
      (6 (exc-raise-cpu +exc-array-bounds+ 0 0 0))
      (13 (exc-raise-cpu +exc-stack-overflow+ 0 0 0))
      ;; #GP: no error code is kept, so the address is unknown (ExceptionInformation[1] all ones, as for an
      ;; error code of no LDT selector); is_privileged_instr's check of a privileged instruction is not made (gap)
      ((12 14) (exc-raise-cpu +exc-access-violation+ 2 0 #xFFFFFFFFFFFFFFFF))
      ;; #PF (vmpage.lisp): the access (0 read, 1 write, 8 execute) and the address; a guard page's first access
      ;; is STATUS_GUARD_PAGE_VIOLATION, the guard taken off its page ([WINESRC] dlls/ntdll/unix/virtual.c,
      ;; virtual_handle_fault; the thread stack's growth is not made: the stacks are committed whole)
      (15 (let ((i (vm-find *vm-pf-addr*)))
            (declare (type (signed-byte 32) i))
            (if (and (>= i 0) (= (aref *vm-state* i) +vm-committed+) (/= (logand (aref *vm-prot* i) #x100) 0))
                (progn (vm-set-range (logand *vm-pf-addr* (lognot #xFFF)) #x1000 0
                                     (logand (aref *vm-prot* i) (lognot #x100)))
                       (exc-raise-cpu +exc-guard-page+ 2 *vm-pf-kind* *vm-pf-addr*))
                (progn (say 2 "win32: access violation (" (udec *vm-pf-kind*) ") at " (hex *vm-pf-addr* 8))
                       (exc-say-regs)
                       (let ((i (vm-find *vm-pf-addr*)))
                         (declare (type (signed-byte 32) i))
                         (if (< i 0)
                             (say 2 "win32: no region holds it")
                             (say 2 "win32: its region " (hex (aref *vm-base* i) 8) ", " (hex (aref *vm-size* i) 1)
                                  " pages, state " (hex (aref *vm-state* i) 1) ", protect " (hex (aref *vm-prot* i) 1))))
                       (exc-raise-cpu +exc-access-violation+ 2 *vm-pf-kind* *vm-pf-addr*)))))
      (18 (exc-raise-cpu +exc-misalignment+ 0 0 0))
      ;; #MF: the x87's unmasked exception (its control word masks)
      (17 (exc-raise-cpu (exc-flt-code (isa.x86:x86-fsw c) (isa.x86:x86-fcw c)) 0 0 0))
      ;; #XM: MXCSR's (masks at bits 7-12); fpe_handler's TRAP_x86_CACHEFLT parameters: 0 and MXCSR
      (20 (exc-raise-cpu (exc-flt-code (isa.x86:x86-mxcsr c) (ash (isa.x86:x86-mxcsr c) -7)) 2 0
                         (isa.x86:x86-mxcsr c)))
      ;; #UD, and the traps Wine reports as an illegal instruction (NMI, #NM, #DF, #TS, #MC and the others)
      (t (exc-raise-cpu +exc-illegal-instruction+ 0 0 0))))
  1)

(defun exc-raise-nt (rec context first-chance)
  "NtRaiseException: first chance, the thread goes on at KiUserExceptionDispatcher with REC and CONTEXT
   (call_user_exception_dispatcher); else the process ends with the exception's code"
  (declare (type u64 rec context) (type s32 first-chance))
  (let ((code (mem-read 32 rec :le)))
    (if (= first-chance 0)
        (progn (say 0 "win32: unhandled exception " (hex code 8) " flags " (hex (mem-read 32 (+ rec 4) :le) 1)
                    " at " (hex (mem-read 64 (+ rec #x10) :le) 8))
               (w32-exit code)
               +status-success+)
        (let ((stack (exc-layout (mem-read 64 (+ context #x98) :le))))
          (declare (type u64 stack))
          ;; NtSetContextThread of the CONTEXT, then the layout below its Rsp
          (context-load context)
          (guest-zero stack +exc-layout-size+)
          (guest-move stack context +context-size+)
          (mem-write 32 (+ stack #x30) (logand (mem-read 32 (+ stack #x30) :le) (lognot #x40)) :le)
          (guest-move (+ stack +exc-rec+) rec +exc-rec-size+)
          ;; EXCEPTION_BREAKPOINT: the CONTEXT's Rip backs up over the int3
          (when (= code +exc-breakpoint+)
            (mem-write 64 (+ stack #xF8) (wrap 64 (- (mem-read 64 (+ stack #xF8) :le) 1)) :le))
          (say 2 "win32: NtRaiseException " (hex code 8) " at " (hex (mem-read 64 (+ rec #x10) :le) 8))
          (exc-finish stack)
          (setq *cpu-rip-set* 1)
          +status-success+))))
