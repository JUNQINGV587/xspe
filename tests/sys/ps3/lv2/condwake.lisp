;; a PPU program of hand-overs, after schedprg.lisp (its helpers): main, the
;; producer, starts a consumer, and the two pass the items 1 to N through a
;; one-slot buffer under a mutex and a condition variable, the producer
;; sleeping 500 microseconds after each, so that the consumer waits for most
;; of the run. Every sys_mutex_lock and sys_cond_wait has the timeout T; a
;; call that returns an error is counted, its code kept, and made again. The
;; consumer adds up what it takes; main joins it and exits.
(in-package :sys.ps3.lv2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun condw-again (label errors code)
    "the result in r3 not CELL_OK: counted at ERRORS, kept at CODE, the call made again at LABEL"
    `((stw 3 ,code 30) (lwz 5 ,errors 30) (addi 5 5 1) (stw 5 ,errors 30) (b ,label)))

  (defparameter *condw-asm*
    `(main-w
      (lis 30 4)
      (addi 3 30 #x300) (addi 4 30 #x340) ,@(syscall 100)
      (addi 3 30 #x304) (lwz 4 #x300 30) (addi 5 30 #x360) ,@(syscall 105)
      (addi 3 30 #x328) (addi 4 30 #x330) (li 5 0) (li 6 500) (lis 7 1) (li 8 1) (addi 9 30 #x90)
      ,@(hcall "sys_ppu_thread_create")
      (li 29 1)
      p-item
      (lwz 3 #x300 30) (lwz 4 #x384 30) ,@(syscall 102)
      (cmpwi 3 0) (beq p-full)
      ,@(condw-again 'p-item #x314 #x31C)
      p-full
      (lwz 5 #x308 30) (cmpwi 5 0) (beq p-put)
      (lwz 3 #x304 30) (lwz 4 #x384 30) ,@(syscall 107)
      (cmpwi 3 0) (beq p-full)
      ,@(condw-again 'p-full #x314 #x31C)
      p-put
      (stw 29 #x30C 30) (li 5 1) (stw 5 #x308 30)
      (lwz 3 #x304 30) ,@(syscall 108)
      (lwz 3 #x300 30) ,@(syscall 104)
      (li 3 500) ,@(syscall 141)
      (addi 29 29 1) (lwz 5 #x380 30) (cmplw 29 5) (ble p-item)
      (ld 3 #x328 30) (addi 4 30 #x338) ,@(syscall 44)
      (li 3 0) ,@(syscall 41)

      consumer-w
      (mflr 31) (lis 30 4)
      c-item
      (lwz 3 #x300 30) (lwz 4 #x384 30) ,@(syscall 102)
      (cmpwi 3 0) (beq c-empty)
      ,@(condw-again 'c-item #x318 #x320)
      c-empty
      (lwz 5 #x308 30) (cmpwi 5 0) (bne c-take)
      (lwz 3 #x304 30) (lwz 4 #x384 30) ,@(syscall 107)
      (cmpwi 3 0) (beq c-empty)
      ,@(condw-again 'c-empty #x318 #x320)
      c-take
      (lwz 5 #x30C 30) (lwz 6 #x310 30) (add 6 6 5) (stw 6 #x310 30)
      (lwz 6 #x388 30) (addi 6 6 1) (stw 6 #x388 30)
      (li 5 0) (stw 5 #x308 30)
      (lwz 3 #x304 30) ,@(syscall 108)
      (lwz 3 #x300 30) ,@(syscall 104)
      (lwz 6 #x388 30) (lwz 5 #x380 30) (cmplw 6 5) (bne c-item)
      (li 3 0) (mtlr 31) (blr))))

(defconstant condw-org #x2C000)

(defmacro define-condw-program (name)
  `(define-words ,name ,(ppu-assemble *condw-asm* condw-org)))

(define-condw-program *condw-prog*)

(defmacro condw-label (label) (asm-label *condw-asm* label condw-org))

(defun condw-program (cpu n timeout)
  "boot program W as the process: N items, each wait's timeout TIMEOUT microseconds"
  (declare (type ppu cpu) (type (unsigned-byte 32) n timeout))
  (sched-program cpu (condw-label main-w))
  (dotimes (i (length *condw-prog*))
    (mem-write 32 (+ condw-org (* 4 i)) (aref *condw-prog* i)))
  (mem-write 32 (+ prog-data #x340) sys_sync_priority)
  (mem-write 32 (+ prog-data #x344) sys_sync_not_recursive)
  (mem-write 32 (+ prog-data #x330) (condw-label consumer-w))
  (mem-write 32 (+ prog-data #x380) n)
  (mem-write 32 (+ prog-data #x384) timeout))

(defun show-program-w ()
  "what program W left: the items taken and their sum, each side's errors and the last error's code"
  (show-word "items taken" (mem-read 32 (+ prog-data #x388)))
  (show-word "their sum" (mem-read 32 (+ prog-data #x310)))
  (show-word "producer's errors" (mem-read 32 (+ prog-data #x314)))
  (show-word "producer's last error" (mem-read 32 (+ prog-data #x31C)))
  (show-word "consumer's errors" (mem-read 32 (+ prog-data #x318)))
  (show-word "consumer's last error" (mem-read 32 (+ prog-data #x320))))
