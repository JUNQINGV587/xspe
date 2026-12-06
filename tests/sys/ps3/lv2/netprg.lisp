;; A PPU program of two threads over libnet's loopback (src/sys/ps3/lv2/net.lisp), schedprg.lisp's helpers:
;; main makes a stream pair (listen, connect, accept) and starts a sender that sleeps 1 ms and sends
;; "probe"; main's recv on its end, which has nothing yet, waits and gets the 5 bytes once they come. Then
;; with SO_RCVTIMEO of 2 ms a recv on the empty end ends with -1 and EWOULDBLOCK after the 2 ms.
(in-package :sys.ps3.lv2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ncall (name)
    "call sys_net's NAME through its HLE thunk (clobbers r0, ctr, lr)"
    (let ((a (hle-thunk-address (hfn-index (find-hle-fn "sys_net" name)))))
      `((lis 0 ,(ash a -16)) (ori 0 0 ,(logand a #xFFFF)) (mtctr 0) (bctrl))))

  ;; r30 is the data (prog-data): #x300 the listener's sockaddr and #x310 its length, #x320 the bytes
  ;; received, #x330 "probe", #x340 the recv's answer, #x344 the timed recv's, #x348 its errno, #x34C the
  ;; sender's send, #x360/#x364/#x368 the listener, the client and the server's end, #x370 the sender's
  ;; OPD, #x378 its thread id, #x380 the join's status, #x388 its name, #x3A0 the timeval (0 s, 2000 us),
  ;; #x3C0/#x3C8/#x3D0 the clock before and after the recv and after the timed one
  (defparameter *net-asm*
    `(main-net
      (lis 30 4)
      (li 3 2) (li 4 1) (li 5 0) ,@(ncall "socket") (stw 3 #x360 30)
      (lwz 3 #x360 30) (addi 4 30 #x300) (li 5 16) ,@(ncall "bind")
      (li 5 16) (stw 5 #x310 30)
      (lwz 3 #x360 30) (addi 4 30 #x300) (addi 5 30 #x310) ,@(ncall "getsockname")
      (lwz 3 #x360 30) (li 4 1) ,@(ncall "listen")
      (li 3 2) (li 4 1) (li 5 0) ,@(ncall "socket") (stw 3 #x364 30)
      (lwz 3 #x364 30) (addi 4 30 #x300) (li 5 16) ,@(ncall "connect")
      (lwz 3 #x360 30) (li 4 0) (li 5 0) ,@(ncall "accept") (stw 3 #x368 30)
      (addi 3 30 #x378) (addi 4 30 #x370) (li 5 0) (li 6 500) (lis 7 1) (li 8 1) (addi 9 30 #x388)
      ,@(hcall "sys_ppu_thread_create")
      ,@(hcall "sys_time_get_system_time") (std 3 #x3C0 30)
      (lwz 3 #x368 30) (addi 4 30 #x320) (li 5 8) (li 6 0) ,@(ncall "recv") (stw 3 #x340 30)
      ,@(hcall "sys_time_get_system_time") (std 3 #x3C8 30)
      (lwz 3 #x368 30) (li 4 -1) (rldicl 4 4 0 48) (li 5 #x1006) (addi 6 30 #x3A0) (li 7 16)
      ,@(ncall "setsockopt")
      (lwz 3 #x368 30) (addi 4 30 #x320) (li 5 8) (li 6 0) ,@(ncall "recv") (stw 3 #x344 30)
      ,@(ncall "_sys_net_errno_loc") (lwz 3 0 3) (stw 3 #x348 30)
      ,@(hcall "sys_time_get_system_time") (std 3 #x3D0 30)
      (ld 3 #x378 30) (addi 4 30 #x380) ,@(syscall 44)
      (li 3 0) ,@(syscall 41)

      net-sender
      (mflr 31) (lis 30 4)
      (li 3 1000) ,@(syscall 141)
      (lwz 3 #x364 30) (addi 4 30 #x330) (li 5 5) (li 6 0) ,@(ncall "send") (stw 3 #x34C 30)
      (li 3 0) (mtlr 31) (blr))))

(defconstant net-org #x20000)

(defmacro define-net-program (name)
  `(define-words ,name ,(ppu-assemble *net-asm* net-org)))

(define-net-program *net-prog*)

(defmacro net-label (label) (asm-label *net-asm* label net-org))

(defun net-program (cpu)
  "Load the program, boot main-net as a process's main thread (as sched-program does) and set its data up"
  (declare (type ppu cpu))
  (hle-reset)
  (hle-install-thunks)
  (dotimes (i (length *net-prog*))
    (mem-write 32 (+ net-org (* 4 i)) (aref *net-prog* i)))
  (guest-fill prog-data #x1000 0)
  (mem-write 8 (+ prog-data #x300) 16)
  (mem-write 8 (+ prog-data #x301) 2)
  (mem-write 32 (+ prog-data #x304) #x7F000001)
  (guest-write-literal (+ prog-data #x330) "probe")
  (mem-write 32 (+ prog-data #x370) (net-label net-sender))
  (guest-write-literal (+ prog-data #x388) "sender")
  (mem-write 64 (+ prog-data #x3A0) 0)
  (mem-write 64 (+ prog-data #x3A8) 2000)
  (let ((stack (arena-alloc *stack-arena* #x10000 #x1000)))
    (hle-init-main-thread 0 stack #x10000 1000)
    (dotimes (i 32) (setf (aref (ppu-gpr cpu) i) 0))
    (setf (ppu-exc cpu) 0)
    (call-hle "sysPrxForUser" "sys_initialize_tls" cpu (ppu-thread-current-id) prog-data 0 #x20)
    (setf (aref (ppu-gpr cpu) 1) (- (+ stack #x10000) #x70)
          (ppu-lr cpu) (hle-thunk-address (hle-index "sysPrxForUser" "sys_process_exit"))
          (ppu-pc cpu) (net-label main-net)
          (ppu-npc cpu) (net-label main-net))
    nil))

(defparameter *cpu* (make-ppu))
(net-program *cpu*)
(sched-run *cpu* 1000000)
(check "the program exits" *sched-stop* sched-stop-exit)
(check "the sender sent 5" (mem-read 32 (+ prog-data #x34C)) 5)
(check "the recv waited for them and got probe"
       (list (mem-read 32 (+ prog-data #x340)) (peek-string (+ prog-data #x320) 5)) (list 5 "probe"))
(check "it waited the sender's 1 ms at least"
       (>= (- (mem-read 64 (+ prog-data #x3C8)) (mem-read 64 (+ prog-data #x3C0))) 1000) t)
(check "a recv with SO_RCVTIMEO of 2 ms on nothing: -1, EWOULDBLOCK (35)"
       (list (mem-read 32 (+ prog-data #x344)) (mem-read 32 (+ prog-data #x348))) (list #xFFFFFFFF 35))
(check "after the 2 ms at least" (>= (- (mem-read 64 (+ prog-data #x3D0)) (mem-read 64 (+ prog-data #x3C8))) 2000) t)
