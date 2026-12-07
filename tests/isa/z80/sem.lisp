;;;; sem.lisp - Z80 instruction set tests: ALU, DAA, CB, DD/FD IX/IY, ED block ops, EX/EXX, interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.z80)

(defparameter *fails* 0)

(defun check (what got expected)
  (if (eql got expected)
      (format t "~A: ok~%" what)
      (progn (setq *fails* (+ *fails* 1))
             (format t "~A: BAD, got ~X expected ~X~%" what got expected))))

(defun load-bytes (addr bytes)
  (let ((a addr))
    (dolist (b bytes)
      (mem-write 8 a b)
      (setq a (+ a 1)))))

(let ((cpu (make-z80)))
  ;; 1. Basic loads, 8-bit ALU, flags, DJNZ loop (sum 1..5 = 15)
  (z80-reset cpu)
  (load-bytes 0 '(#x3E #x00          ; LD A, 0
                  #x06 #x05          ; LD B, 5
                  #x80               ; ADD A, B
                  #x10 #xFD          ; DJNZ -3
                  #x76))             ; HALT
  (z80-run cpu 30)
  (check "DJNZ sum 1..5" (z80-a cpu) 15)
  (check "DJNZ B=0" (z80-b cpu) 0)
  (check "HALT reached" (z80-halt cpu) 1)

  ;; 2. DAA (BCD addition: 0x19 + 0x28 = 0x47)
  (z80-reset cpu)
  (load-bytes 0 '(#x3E #x19 #xC6 #x28 #x27))
  (z80-run cpu 3)
  (check "DAA 19+28=47" (z80-a cpu) #x47)

  ;; 3. EX AF,AF' and EXX
  (z80-reset cpu)
  (load-bytes 0 '(#x3E #x12 #x08 #x3E #x34 #x08   ; LD A,12; EX AF; LD A,34; EX AF
                  #x01 #xAA #xBB #xD9 #x01 #xCC #xDD #xD9)) ; LD BC,BBAA; EXX; LD BC,DDCC; EXX
  (z80-run cpu 8)
  (check "EX AF restores A" (z80-a cpu) #x12)
  (check "EX AF saved A'" (z80-a2 cpu) #x34)
  (check "EXX restores BC" (logior (ash (z80-b cpu) 8) (z80-c cpu)) #xBBAA)
  (check "EXX saved B'C'" (logior (ash (z80-b2 cpu) 8) (z80-c2 cpu)) #xDDCC)

  ;; 4. IX indexed load/store + DD CB bit/set/shift
  (z80-reset cpu)
  (load-bytes 0 '(#xDD #x21 #x00 #x10       ; LD IX, 1000h
                  #xDD #x36 #x02 #x05       ; LD (IX+2), 05h
                  #xDD #xCB #x02 #xE6       ; SET 4, (IX+2) -> 15h
                  #xDD #xCB #x02 #x20       ; SLA (IX+2), B -> 2Ah in mem and B
                  #xDD #x7E #x02))          ; LD A, (IX+2)
  (z80-run cpu 5)
  (check "DD CB SET+SLA mem" (mem-read 8 #x1002) #x2A)
  (check "DD CB SLA copy to B" (z80-b cpu) #x2A)
  (check "LD A,(IX+2)" (z80-a cpu) #x2A)

  ;; 5. ED LDIR block copy + SBC HL, DE
  (z80-reset cpu)
  (load-bytes #x2000 '(#x11 #x22 #x33 #x44))
  (load-bytes 0 '(#x21 #x00 #x20            ; LD HL, 2000h
                  #x11 #x10 #x20            ; LD DE, 2010h
                  #x01 #x04 #x00            ; LD BC, 4
                  #xED #xB0                 ; LDIR (4 iterations)
                  #xB7                      ; OR A (clear carry)
                  #xED #x52))               ; SBC HL, DE (2004 - 2014 = FFF0, C=1)
  (z80-run cpu 9)
  (check "LDIR byte 0" (mem-read 8 #x2010) #x11)
  (check "LDIR byte 3" (mem-read 8 #x2013) #x44)
  (check "LDIR BC=0" (logior (ash (z80-b cpu) 8) (z80-c cpu)) 0)
  (check "SBC HL,DE result" (logior (ash (z80-h cpu) 8) (z80-l cpu)) #xFFF0)
  (check "SBC HL,DE carry" (logand (z80-f cpu) 1) 1)

  ;; 6. EI delay and IM 1 interrupt
  (z80-reset cpu)
  (setf (z80-sp cpu) #x2000 (z80-irq cpu) 1)
  (load-bytes 0 '(#xED #x56                 ; IM 1
                  #xFB                      ; EI
                  #x3E #x77                 ; LD A, 77h (must run before IRQ!)
                  #x00))                    ; NOP
  (load-bytes #x38 '(#x3C #xC9))            ; INC A; RET
  (z80-run cpu 3)                           ; IM 1, EI, LD A,77h -> IRQ now enabled
  (check "EI delay ran LD A,77 before IRQ" (z80-a cpu) #x77)
  (z80-step cpu)                            ; serves IRQ -> PC = 0038h
  (check "IM 1 jumped to 0038h" (z80-pc cpu) #x38)
  (setf (z80-irq cpu) 0)
  (z80-run cpu 2)                           ; INC A; RET
  (check "IM 1 handler incremented A" (z80-a cpu) #x78)
  (check "IM 1 RET restored PC" (z80-pc cpu) 5)

  ;; 7. NMI rising edge
  (z80-reset cpu)
  (setf (z80-sp cpu) #x2000)
  (load-bytes 0 '(#x00))
  (load-bytes #x66 '(#x3E #x99 #xED #x45))   ; LD A, 99h; RETN
  (setf (z80-nmi cpu) 1)
  (z80-step cpu)
  (check "NMI jumped to 0066h" (z80-pc cpu) #x66)
  (z80-run cpu 2)
  (check "NMI handler ran" (z80-a cpu) #x99)
  (check "NMI RETN restored PC" (z80-pc cpu) 0))

(format t "z80_sem: ~D failures~%" *fails*)
(when (/= *fails* 0) (error "z80_sem: ~D failures" *fails*))
