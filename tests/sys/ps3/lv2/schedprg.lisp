;; multi-thread PPU programs for the scheduler tests (tests/sys/ps3/lv2/sched.lisp
;; in ctil and ECL, tests/lower/sched.lisp lowered to C). Assembled at
;; compile time; SCHED-PROGRAM boots one entry as a process's main thread
;; (as the loader would) and runs it to its exit with sched-run.
;;   A  producer/consumer over a one-slot buffer with lwmutex + lwcond; the
;;      consumer returns the sum (the exit trampoline), main joins it
;;   B  an event queue and port: main sends 3 events with sleeps between,
;;      the receiver sums them and stops on a receive timeout
;;   C  mutex + cond: two workers wait for a flag; main sets it,
;;      signal_all, the workers take the mutex in priority order
;; Each main thread ends with _sys_ppu_thread_exit: the run stops when no
;; thread is left (SCHED-STOP-EXIT) without calling host-process-exit.
(in-package :sys.ps3.lv2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun hcall (name)
    "call sysPrxForUser's NAME through its HLE thunk (clobbers r0, ctr, lr)"
    (let ((a (hle-thunk-address (hfn-index (find-hle-fn "sysPrxForUser" name)))))
      `((lis 0 ,(ash a -16)) (ori 0 0 ,(logand a #xFFFF)) (mtctr 0) (bctrl))))

  (defun syscall (n) `((li 11 ,n) (sc 0)))

  (defparameter *sched-asm*
    `(main-a
      (lis 30 4)
      (addi 3 30 0) (addi 4 30 #x30) ,@(hcall "sys_lwmutex_create")
      (addi 3 30 #x20) (addi 4 30 0) (addi 5 30 #x40) ,@(hcall "sys_lwcond_create")
      (addi 3 30 #x60) (addi 4 30 #x70) (li 5 20) (li 6 500) (lis 7 1) (li 8 1) (addi 9 30 #x90)
      ,@(hcall "sys_ppu_thread_create")
      (li 29 1)
      a-loop
      (addi 3 30 0) (li 4 0) ,@(hcall "sys_lwmutex_lock")
      a-full
      (lwz 5 #x50 30) (cmpwi 5 0) (beq a-put)
      (addi 3 30 #x20) (li 4 0) ,@(hcall "sys_lwcond_wait")
      (b a-full)
      a-put
      (stw 29 #x54 30) (li 5 1) (stw 5 #x50 30)
      (addi 3 30 #x20) ,@(hcall "sys_lwcond_signal")
      (addi 3 30 0) ,@(hcall "sys_lwmutex_unlock")
      (addi 29 29 1) (cmpwi 29 21) (bne a-loop)
      (ld 3 #x60 30) (addi 4 30 #x68) ,@(syscall 44)
      (stw 3 #x80 30)
      (li 3 0) ,@(syscall 41)

      consumer
      (mflr 31) (lis 30 4) (mr 28 3) (li 27 0)
      c-loop
      (addi 3 30 0) (li 4 0) ,@(hcall "sys_lwmutex_lock")
      c-empty
      (lwz 5 #x50 30) (cmpwi 5 0) (bne c-take)
      (addi 3 30 #x20) (li 4 0) ,@(hcall "sys_lwcond_wait")
      (b c-empty)
      c-take
      (lwz 5 #x54 30) (add 27 27 5) (li 5 0) (stw 5 #x50 30)
      (addi 3 30 #x20) ,@(hcall "sys_lwcond_signal")
      (addi 3 30 0) ,@(hcall "sys_lwmutex_unlock")
      (addi 28 28 -1) (cmpwi 28 0) (bne c-loop)
      (mr 3 27) (mtlr 31) (blr)

      main-b
      (lis 30 4)
      (addi 3 30 0) (addi 4 30 8) (li 5 0) (li 6 8) ,@(syscall 128)
      (addi 3 30 4) (li 4 1) (li 5 #x1234) ,@(syscall 134)
      (lwz 3 4 30) (lwz 4 0 30) ,@(syscall 136)
      (addi 3 30 #x18) (addi 4 30 #x28) (li 5 0) (li 6 400) (lis 7 1) (li 8 1) (addi 9 30 #x90)
      ,@(hcall "sys_ppu_thread_create")
      ,@(hcall "sys_time_get_system_time") (std 3 #x30 30)
      (li 29 1)
      b-loop
      (lwz 3 4 30) (mr 4 29) (mulli 5 29 10) (li 6 0) ,@(syscall 138)
      (li 3 1000) ,@(syscall 141)
      (addi 29 29 1) (cmpwi 29 4) (bne b-loop)
      (ld 3 #x18 30) (addi 4 30 #x20) ,@(syscall 44)
      ,@(hcall "sys_time_get_system_time") (std 3 #x38 30)
      (li 3 0) ,@(syscall 41)

      receiver
      (lis 30 4) (li 27 0) (li 26 0)
      r-loop
      ;; the timeout, 196608 us: on host threads a loaded machine stretches the 1 ms between two sends
      (lwz 3 0 30) (li 4 0) (lis 5 3) ,@(syscall 130)
      (cmpwi 3 0) (bne r-done)
      (add 27 27 5) (add 27 27 6)
      (cmpwi 4 #x1234) (bne r-loop) (addi 26 26 1) (b r-loop)
      r-done
      (stw 3 #x48 30) (stw 26 #x4C 30)
      (mr 3 27) ,@(hcall "sys_ppu_thread_exit")

      main-c
      (lis 30 4)
      (addi 3 30 0) (addi 4 30 #xA0) ,@(syscall 100)
      (addi 3 30 4) (lwz 4 0 30) (addi 5 30 #xC8) ,@(syscall 105)
      (addi 3 30 #x60) (addi 4 30 #x70) (li 5 1) (li 6 800) (lis 7 1) (li 8 1) (addi 9 30 #x90)
      ,@(hcall "sys_ppu_thread_create")
      (addi 3 30 #x68) (addi 4 30 #x70) (li 5 2) (li 6 900) (lis 7 1) (li 8 1) (addi 9 30 #x90)
      ,@(hcall "sys_ppu_thread_create")
      (li 3 100) ,@(syscall 141)
      (lwz 3 0 30) (li 4 0) ,@(syscall 102)
      (li 5 1) (stw 5 #x50 30)
      (lwz 3 4 30) ,@(syscall 109)
      (lwz 3 0 30) ,@(syscall 104)
      (ld 3 #x60 30) (addi 4 30 #x78) ,@(syscall 44)
      (ld 3 #x68 30) (addi 4 30 #x80) ,@(syscall 44)
      (li 3 0) ,@(syscall 41)

      worker
      (mflr 31) (lis 30 4) (mr 28 3)
      (lwz 3 0 30) (li 4 0) ,@(syscall 102)
      w-wait
      (lwz 5 #x50 30) (cmpwi 5 0) (bne w-go)
      (lwz 3 4 30) (li 4 0) ,@(syscall 107)
      (b w-wait)
      w-go
      (lwz 5 #x54 30) (addi 5 5 1) (stw 5 #x54 30)
      (mulli 27 5 10) (add 27 27 28)
      (lwz 3 0 30) ,@(syscall 104)
      (mr 3 27) (mtlr 31) (blr)))

  (defun asm-label (program label org)
    "the address of LABEL in PROGRAM placed at ORG"
    (let ((pc org))
      (dolist (x program (error "no label ~S" label))
        (cond ((eq x label) (return pc))
              ((and x (symbolp x)))
              (t (incf pc 4)))))))

(defconstant prog-org #x10000)
(defconstant prog-data #x40000)

(defmacro define-words (name words)
  `(progn
     (declaim (type (simple-array (unsigned-byte 32) (,(length words))) ,name))
     (defparameter ,name (make-array ,(length words) :element-type '(unsigned-byte 32)
                                                     :initial-contents ',words))))

(defmacro define-program (name)
  `(define-words ,name ,(ppu-assemble *sched-asm* prog-org)))

(define-program *sched-prog*)

(defmacro prog-label (label) (asm-label *sched-asm* label prog-org))

(defun sched-program (cpu entry)
  "Load the programs, boot ENTRY as the main thread of a new process (stack,
   TLS, LR the sys_process_exit thunk) and set the data up: the OPDs of
   the thread entries and the attribute structs the programs pass."
  (declare (type ppu cpu) (type (unsigned-byte 32) entry))
  (hle-reset)
  (hle-install-thunks)
  (dotimes (i (length *sched-prog*))
    (mem-write 32 (+ prog-org (* 4 i)) (aref *sched-prog* i)))
  (guest-fill prog-data #x1000 0)
  ;; A: lwmutex attr (priority, not recursive), consumer OPD
  (mem-write 32 (+ prog-data #x30) sys_sync_priority)
  (mem-write 32 (+ prog-data #x34) sys_sync_not_recursive)
  (mem-write 32 (+ prog-data #x70) (prog-label consumer))
  (guest-write-literal (+ prog-data #x90) "worker")
  ;; B: queue attr (FIFO, PPU), receiver OPD
  (when (= entry (prog-label main-b))
    (mem-write 32 (+ prog-data #x08) sys_sync_fifo)
    (mem-write 32 (+ prog-data #x0C) sys_ppu_queue)
    (mem-write 32 (+ prog-data #x28) (prog-label receiver)))
  ;; C: mutex attr (priority, not recursive), cond attr, worker OPD
  (when (= entry (prog-label main-c))
    (mem-write 32 (+ prog-data #xA0) sys_sync_priority)
    (mem-write 32 (+ prog-data #xA4) sys_sync_not_recursive)
    (mem-write 32 (+ prog-data #x70) (prog-label worker)))
  (let ((stack (arena-alloc *stack-arena* #x10000 #x1000)))
    (hle-init-main-thread 0 stack #x10000 1000)
    (dotimes (i 32) (setf (aref (ppu-gpr cpu) i) 0))
    (setf (ppu-exc cpu) 0)
    (call-hle "sysPrxForUser" "sys_initialize_tls" cpu (ppu-thread-current-id) prog-data 0 #x20)
    (setf (aref (ppu-gpr cpu) 1) (- (+ stack #x10000) #x70)
          (ppu-lr cpu) (hle-thunk-address (hle-index "sysPrxForUser" "sys_process_exit"))
          (ppu-pc cpu) entry
          (ppu-npc cpu) entry)
    nil))

(defun show-word (label value)
  (declare (type (unsigned-byte 64) value))
  (host-write-string label)
  (host-write-string " ")
  (host-write-hex value 8)
  (host-newline))

(defun show-run ()
  (host-write-string "ran ")
  (host-write-udec *sched-ran*)
  (host-write-string " stop ")
  (host-write-dec *sched-stop*)
  (host-write-string " clock ")
  (host-write-udec (clock-now))
  (host-write-string " threads ")
  (host-write-udec *thr-created*)
  (host-newline))

(defun run-program-a (cpu)
  (declare (type ppu cpu))
  (sched-program cpu (prog-label main-a))
  (sched-run cpu 1000000)
  (show-run)
  (show-word "join" (mem-read 32 (+ prog-data #x80)))
  (show-word "sum" (mem-read 64 (+ prog-data #x68))))

(defun run-program-b (cpu)
  (declare (type ppu cpu))
  (sched-program cpu (prog-label main-b))
  (sched-run cpu 1000000)
  (show-run)
  (show-word "sum" (mem-read 64 (+ prog-data #x20)))
  (show-word "last receive" (mem-read 32 (+ prog-data #x48)))
  (show-word "sources" (mem-read 32 (+ prog-data #x4C)))
  (show-word "elapsed" (- (mem-read 64 (+ prog-data #x38)) (mem-read 64 (+ prog-data #x30)))))

(defun run-program-c (cpu)
  (declare (type ppu cpu))
  (sched-program cpu (prog-label main-c))
  (sched-run cpu 1000000)
  (show-run)
  (show-word "count" (mem-read 32 (+ prog-data #x54)))
  (show-word "worker 1" (mem-read 64 (+ prog-data #x78)))
  (show-word "worker 2" (mem-read 64 (+ prog-data #x80))))
