;;;; cpu.lisp - the CPU: the x86-64 interpreter's state, HLE thunks, calls into guest code, the main thread.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One x86 state (*CPU*) runs the guest, interpreted (src/isa/x86/guest.lisp);
;;;; guest code is never run natively. (cpu-run n) runs at most N
;;;; instructions -> a stop code: +CPU-GO+ (N done), +CPU-RETURNED+ (a guest
;;;; call returned, below), +CPU-STOP+ (the program exited, or a fault: said).
;;;;
;;;; A call of an import bound to the HLE lands on its thunk (link.lisp): an
;;;; address in +THUNK-BASE+'s range, where no code is fetched. The run
;;;; loop sees RIP there, runs the HLE function (hle.lisp) or reports an
;;;; unknown import (RAX 0), then returns as RET would: RIP from the stack.
;;;;
;;;; (guest-call addr a0 a1 a2) calls the guest function at ADDR with three
;;;; integer arguments and runs until it returns -> RAX: the return address
;;;; pushed is the return thunk, the last of the thunk range. Module
;;;; starts and HLE callbacks use it.
;;;;
;;;; The main thread's stack is at the top of +STACK-BASE+'s first slot; its
;;;; thread control block at +TCB-BASE+, FS pointing at it, its first word
;;;; pointing at itself, the static TLS block of the start-up modules below
;;;; it, each module's image copied in and the rest zeroed: TLS variant II of
;;;; Drepper's "ELF Handling For Thread-Local Storage" [DREPPER-TLS], which
;;;; x86-64 uses.

(in-package :sys.orbis)

;; the HLE's hooks (hle/hle.lisp defines them again in hle mode): a call of an HLE thunk, a
;; function's name, the run loop's tick (hle/thread.lisp: a thread's time slice); the counts of
;; TODO and unknown calls. *CPU-RIP-SET* is 1 when an HLE call has set RIP itself (it switched
;; threads, or returns elsewhere): the thunk's return is then not done.
(declaim (type u32 *hle-todo-calls* *hle-unknown-calls*) (type u8 *cpu-rip-set*))
(defparameter *hle-todo-calls* 0)
(defparameter *hle-unknown-calls* 0)
(defparameter *cpu-rip-set* 0)
(declaim (notinline hle-call hle-name hle-tick thread-say-all sched-timer-next sched-timer-due))
(defun hle-call (cpu index)
  (declare (type isa.x86:x86 cpu) (type u32 index) (ignorable cpu index))
  nil)
(defun hle-name (index)
  (declare (type u32 index) (ignorable index))
  nil)
(defun hle-tick ()
  "called by the machine's run loop between runs of the CPU"
  nil)
(defun thread-say-all ()
  "at a run's end: the threads (the HLE's thread.lisp)"
  nil)
;; the scheduler's timer hooks (thread.lisp calls them; a machine's area that keeps time of its own, a
;; display's vblank, defines them again): the guest time (*cpu-insns*) of its next deadline, 0 when
;; none; and its deadline has come (*cpu-insns* reached it): do what is due (wake the threads waiting
;; for it). When every thread waits, the idle clock jumps to the earliest of the threads' deadlines and
;; this one
(defun sched-timer-next ()
  "the next guest time the machine's timer needs, 0 when none"
  0)
(defun sched-timer-due ()
  "the machine's timer deadline has come"
  nil)

(defconstant +cpu-go+ 0)
(defconstant +cpu-returned+ 1)
(defconstant +cpu-stop+ 2)

(defconstant +return-thunk+ (+ +thunk-base+ +thunk-size+ -16))
(defconstant +main-stack-size+ #x800000)

(declaim (type isa.x86:x86 *cpu*) (type u64 *cpu-insns* *exit-code*) (type u8 *cpu-stopped*))
(defparameter *cpu* (isa.x86:make-x86))
(defparameter *cpu-insns* 0)
(defparameter *cpu-stopped* 0)       ; 1 once the program exited or faulted
(defparameter *exit-code* 0)
(declaim (type u32 *cpu-nested*))
(defparameter *cpu-nested* 0)        ; guest-calls running (no thread switches in them)

(defmacro gpr (n) `(aref (isa.x86:x86-gprs *cpu*) ,n))

(defun cpu-push (v)
  (declare (type u64 v))
  (setf (gpr 4) (wrap 64 (- (gpr 4) 8)))
  (mem-write 64 (gpr 4) v :le))

(defun cpu-pop ()
  (let ((v (mem-read 64 (gpr 4) :le)))
    (setf (gpr 4) (wrap 64 (+ (gpr 4) 8)))
    v))

(defun tls-setup (tcb)
  "the thread control block at TCB: its self pointer, the static TLS images below it"
  (declare (type u64 tcb))
  (mem-write 64 tcb tcb :le)
  (dotimes (m *mod-count*)
    (when (/= (aref *mod-tls-memsz* m) 0)
      (let ((blk (- tcb (aref *mod-tls-offset* m))))
        (guest-zero (wrap 32 blk) (aref *mod-tls-memsz* m))
        (guest-move (wrap 32 blk) (wrap 32 (aref *mod-tls-image* m)) (aref *mod-tls-filesz* m))))))

(defun cpu-reset ()
  (let ((c *cpu*))
    (dotimes (i 16) (setf (aref (isa.x86:x86-gprs c) i) 0))
    (dotimes (i 16) (setf (aref (isa.x86:x86-xmm c) i) 0 (aref (isa.x86:x86-ymmh c) i) 0))
    (setf (isa.x86:x86-rflags c) 2 (isa.x86:x86-mxcsr c) #x1F80 (isa.x86:x86-fault c) 0)
    (setq *cpu-insns* 0 *cpu-stopped* 0)
    (isa.x86:x86-cache-flush)
    ;; the main thread: its stack, its TCB and static TLS (an 8 MiB stack; the TCB a page above the
    ;; static TLS block's size)
    (setf (gpr 4) (+ +stack-base+ +main-stack-size+ -64))
    (let ((tcb (+ +tcb-base+ (page-up (+ *tls-static-size* 64) #x1000))))
      (tls-setup tcb)
      (setf (isa.x86:x86-fsbase c) tcb))))

(declaim (type (simple-array u64 (16)) *cpu-trail*))
(defparameter *cpu-trail* (make-array 16 :element-type 'u64 :initial-element 0))  ; the last addresses run

(defun say-stop (code)
  (declare (type u32 code))
  (let ((c *cpu*))
    (say 0 "cpu: stop " (udec code) " at " (hex (isa.x86:x86-rip c) 8) " form " (dec isa.x86:*x86-last-form*)
         " fault " (udec (isa.x86:x86-fault c)) " after " (udec *cpu-insns*) " instructions")
    (host-write-string "cpu: form ") (isa.x86:x86-say-form isa.x86:*x86-last-form*) (host-newline)
    (say 0 "cpu: bytes " (hex (mem-read 64 (isa.x86:x86-rip c) :be) 16)
         " rax " (hex (gpr 0) 16) " rcx " (hex (gpr 1) 16) " rdx " (hex (gpr 2) 16) " rbx " (hex (gpr 3) 16))
    (say 0 "cpu: rsp " (hex (gpr 4) 16) " rbp " (hex (gpr 5) 16) " rsi " (hex (gpr 6) 16) " rdi " (hex (gpr 7) 16))
    (say-trail)))

(defun say-trail ()
  "the last 16 addresses run, oldest first"
  (host-write-string "cpu: trail")
  (dotimes (i 16)
    (host-write-string " ") (host-write-hex (aref *cpu-trail* (wrap 4 (+ *cpu-insns* i))) 1))
  (host-newline))

(defun thunk-call (pc)
  "the guest called the thunk at PC: the HLE function or the unknown import, then a return"
  (declare (type u64 pc))
  (let ((k (floor (- pc +thunk-base+) 16)) (c *cpu*))
    (cond ((< k (floor +unk-thunks+ 16)) (hle-call c (wrap 32 k)))
          (t (let ((j (- k (floor +unk-thunks+ 16))))
               (when (< j +unk-max+)
                 (setq *hle-unknown-calls* (+ *hle-unknown-calls* 1))
                 (setf (aref *unk-calls* j) (wrap 64 (+ (aref *unk-calls* j) 1)))
                 ;; its first call (every call at --log 3), with the first four integer arguments
                 (when (or (= (aref *unk-calls* j) 1) (>= *fmt-verbose* 3))
                   (say 1 "hle: unknown " (text (wrap 32 (aref *unk-name* j)) 11) " ("
                        (text (wrap 32 (aref *mod-name* (aref *unk-module* j))) (aref *mod-namelen* (aref *unk-module* j)))
                        ") from " (hex (mem-read 64 (gpr 4) :le) 8)
                        " (" (hex (gpr 7) 1) ", " (hex (gpr 6) 1) ", " (hex (gpr 2) 1) ", " (hex (gpr 1) 1) ")"))
                 (setf (gpr 0) 0)))))
    (cond ((= *cpu-rip-set* 1) (setq *cpu-rip-set* 0))
          ((= *cpu-stopped* 1) nil)
          (t (setf (isa.x86:x86-rip *cpu*) (cpu-pop))))))

(defun cpu-run (n)
  "run at most N instructions -> +CPU-GO+, +CPU-RETURNED+ or +CPU-STOP+"
  (declare (type u64 n))
  (let ((c *cpu*) (k 0) (r +cpu-go+))
    (declare (type u64 k) (type u32 r))
    (loop while (and (< k n) (= r +cpu-go+))
          do (let ((pc (isa.x86:x86-rip c)))
               (if (and (>= pc +thunk-base+) (< pc (+ +thunk-base+ +thunk-size+)))
                   (if (= pc +return-thunk+)
                       (setq r +cpu-returned+)
                       (progn (thunk-call pc)
                              (when (= *cpu-stopped* 1) (setq r +cpu-stop+))))
                   (let ((s (isa.x86:x86-step c)))
                     (setf (aref *cpu-trail* (wrap 4 (+ *cpu-insns* k))) pc)
                     (setq k (+ k 1))
                     (unless (= s isa.x86:+x86-ok+)
                       (say-stop s)
                       (setq *cpu-stopped* 1 r +cpu-stop+))))))
    (setq *cpu-insns* (+ *cpu-insns* k))
    r))

(defun guest-call (addr a0 a1 a2)
  "call the guest function at ADDR (a0..a2 in RDI, RSI, RDX) and run until it returns -> RAX"
  (declare (type u64 addr a0 a1 a2))
  (let* ((c *cpu*) (saved-rip (isa.x86:x86-rip c)) (saved-rsp (gpr 4)) (r +cpu-go+))
    (declare (type u32 r))
    (setq *cpu-nested* (+ *cpu-nested* 1))
    (setf (gpr 7) a0 (gpr 6) a1 (gpr 2) a2)
    ;; the stack aligned as at a call (RSP + 8 a multiple of 16 at the entry)
    (setf (gpr 4) (wrap 64 (logand (gpr 4) (lognot 15))))
    (cpu-push +return-thunk+)
    (setf (isa.x86:x86-rip c) addr)
    (loop while (= r +cpu-go+) do (setq r (cpu-run 1000000)))
    (when (= r +cpu-returned+)
      (setf (isa.x86:x86-rip c) saved-rip (gpr 4) saved-rsp))
    (setq *cpu-nested* (- *cpu-nested* 1))
    (gpr 0)))
