;; The SM83 beyond one instruction (SingleStepTests cover each instruction: sstdiff.lisp): requests, HALT and
;; its bug, EI's delay, an illegal opcode, STOP, POP AF's low nybble and DAA, on the core's flat memory with
;; bus.lisp's own definitions (IE at #xFFFF, IF at #xFF0F) [PANDOCS].
(in-package :isa.sm83)

(defvar *fails* 0)
(defun want (what got expected)
  (format t "~46A ~4,'0X~:[  WRONG, want ~4,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun load-at (a bytes) (loop for b in bytes for x from a do (mem-write 8 x b)))
(defun fresh (pc bytes)
  (let ((cpu (make-sm83)))
    (mem-write 8 #xFFFF 0) (mem-write 8 #xFF0F 0)
    (load-at pc bytes)
    (setf (sm83-sp cpu) #xDFF0)
    (sm83-reset cpu pc)
    cpu))

;; EI takes effect after the next instruction; a request then is served at its vector, lowest first
(let ((cpu (fresh #xC000 '(#xFB #x00 #x00 #x00))))      ; EI NOP NOP
  (mem-write 8 #xFFFF #x1F) (mem-write 8 #xFF0F #x14)   ; timer (2) and joypad (4) requested
  (sm83-step cpu)
  (want "EI: IME not yet" (sm83-ime cpu) 0)
  (sm83-step cpu)
  (want "after the next instruction: IME" (sm83-ime cpu) 1)
  (let ((c0 (sm83-cycles cpu)))
    (sm83-step cpu)
    (want "served: the timer's vector #x50" (sm83-pc cpu) #x50)
    (want "its IF bit cleared, the joypad's kept" (mem-read 8 #xFF0F) #x10)
    (want "IME cleared" (sm83-ime cpu) 0)
    (want "20 cycles" (- (sm83-cycles cpu) c0) 20)
    (want "pc pushed (#xC002)" (logior (mem-read 8 (sm83-sp cpu)) (ash (mem-read 8 (+ 1 (sm83-sp cpu))) 8)) #xC002)))

;; EI right after EI: IME is set after the second, which the request then interrupts (mooneye-test-suite
;; acceptance/ei_sequence: 18 EIs from #x01A0, the serial request taken with #x01A2 pushed)
(let ((cpu (fresh #x01A0 (make-list 18 :initial-element #xFB))))
  (mem-write 8 #xFFFF #x08) (mem-write 8 #xFF0F #x08)
  (sm83-step cpu) (sm83-step cpu) (sm83-step cpu)
  (want "EI EI: served after the second, at #x58" (sm83-pc cpu) #x58)
  (want "EI EI: the third EI's address pushed" (logior (mem-read 8 (sm83-sp cpu)) (ash (mem-read 8 (+ 1 (sm83-sp cpu))) 8))
        #x01A2))

;; the request is chosen between the two pushes (mooneye-test-suite acceptance/interrupts/ie_push)
(defun dispatch-at (pc sp ie if)
  (let ((cpu (fresh pc '(#x00))))
    (mem-write 8 #xFFFF ie) (mem-write 8 #xFF0F if)
    (setf (sm83-sp cpu) sp (sm83-ime cpu) 1)
    (sm83-step cpu)
    cpu))
;; round 1: pc's high byte #x02 pushed to IE clears the timer's enable: cancelled, pc #x0000, IF kept
(let ((cpu (dispatch-at #x0200 #x0000 #x04 #x04)))
  (want "high byte to IE, no request left: pc #x0000" (sm83-pc cpu) #x0000)
  (want "cancelled: IF as it was" (mem-read 8 #xFF0F) #x04)
  (want "cancelled: IME cleared" (sm83-ime cpu) 0)
  (want "cancelled: IE the high byte" (mem-read 8 #xFFFF) #x02)
  (want "cancelled: the low byte pushed below" (mem-read 8 #xFFFE) #x00)
  (want "cancelled: sp two bytes down" (sm83-sp cpu) #xFFFE)
  (want "cancelled: 20 cycles all the same" (sm83-cycles cpu) 20))
;; round 3: the low byte #x35 pushed to IE clears the serial enable too late: served, its IF bit cleared
(let ((cpu (dispatch-at #x0235 #x0001 #x08 #x08)))
  (want "low byte to IE: served all the same, #x58" (sm83-pc cpu) #x58)
  (want "low byte to IE: the serial IF bit cleared" (mem-read 8 #xFF0F) #x00)
  (want "low byte to IE: IE the low byte" (mem-read 8 #xFFFF) #x35))
;; round 4: two requests; the high byte #x02 clears VBlank's enable and keeps STAT's: STAT served
(let ((cpu (dispatch-at #x0200 #x0000 #x03 #x03)))
  (want "high byte to IE clears VBlank: STAT's #x48" (sm83-pc cpu) #x48)
  (want "VBlank still requested" (mem-read 8 #xFF0F) #x01))

;; HALT waits for a request; with IME clear it wakes without serving one
(let ((cpu (fresh #xC000 '(#x76 #x3C))))                 ; HALT INC A
  (mem-write 8 #xFFFF #x01)
  (sm83-step cpu) (sm83-step cpu) (sm83-step cpu)
  (want "HALT: halted, pc past it" (sm83-pc cpu) #xC001)
  (want "halted" (sm83-halt cpu) 1)
  (mem-write 8 #xFF0F #x01)
  (sm83-step cpu)
  (want "a request wakes it, IME clear: INC A runs" (sm83-a cpu) 1))

;; the HALT bug: IME clear and a request pending: no halt, the next byte read twice
(let ((cpu (fresh #xC000 '(#x76 #x3C #x00))))            ; HALT INC A NOP
  (mem-write 8 #xFFFF #x01) (mem-write 8 #xFF0F #x01)
  (sm83-step cpu)
  (want "HALT bug: not halted" (sm83-halt cpu) 0)
  (sm83-step cpu) (sm83-step cpu)
  (want "INC A ran twice" (sm83-a cpu) 2)
  (want "then pc past it" (sm83-pc cpu) #xC002))

;; an illegal opcode locks the CPU up
(let ((cpu (fresh #xC000 '(#xD3 #x3C))))
  (sm83-run cpu 5)
  (want "illegal #xD3: locked" (sm83-locked cpu) 1)
  (want "pc stays on it" (sm83-pc cpu) #xC000)
  (want "nothing after it ran" (sm83-a cpu) 0))

;; STOP reads its second byte and calls SM83-STOP (here: halt)
(let ((cpu (fresh #xC000 '(#x10 #x00 #x3C))))
  (sm83-step cpu)
  (want "STOP: two bytes" (sm83-pc cpu) #xC002)
  (want "STOP: halted by SM83-STOP" (sm83-halt cpu) 1))

;; POP AF keeps F's low nybble 0
(let ((cpu (fresh #xC000 '(#xF1))))
  (mem-write 8 #xDFF0 #xFF) (mem-write 8 #xDFF1 #x12)
  (sm83-step cpu)
  (want "POP AF: A" (sm83-a cpu) #x12)
  (want "POP AF: F #xF0" (sm83-f cpu) #xF0))

;; DAA after BCD additions and a subtraction
(dolist (c '((#x45 #x38 #xC6 #x83) (#x99 #x01 #xC6 #x00) (#x20 #x01 #xD6 #x19)))
  (destructuring-bind (a b op want) c
    (let ((cpu (fresh #xC000 (list op b #x27))))
      (setf (sm83-a cpu) a)
      (sm83-step cpu) (sm83-step cpu)
      (want (format nil "DAA: ~2,'0X ~:[-~;+~] ~2,'0X" a (= op #xC6) b) (sm83-a cpu) want))))

(format t "~D wrong~%" *fails*)
(unless (= *fails* 0) (error "the SM83 differs from Pan Docs"))
