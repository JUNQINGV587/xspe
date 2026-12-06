;; The SM83 as a guest: a program on the flat memory, run by SM83-RUN: a loop (ADD, DEC, JR NZ), a call
;; with a push and pop, a CB SWAP, a store with (HL+), HALT. Evaluated (sm83_prog, run.lisp calls main) and
;; lowered to C (lower_sm83): both print the same.
(in-package :isa.sm83)

(defparameter *prog*
  (coerce '(#x31 #xF0 #xDF  #x06 #x0A  #xAF  #x80 #x05 #x20 #xFC   ; LD SP,DFF0; LD B,10; XOR A; loop: ADD A,B; DEC B; JR NZ
            #xCD #x20 #x01  #xCB #x37  #x21 #x00 #xC0  #x22  #x76)  ; CALL 0120; SWAP A; LD HL,C000; LD (HL+),A; HALT
          '(simple-array (unsigned-byte 8) (*))))
(declaim (type (simple-array (unsigned-byte 8) (20)) *prog*))
(defparameter *sub* (coerce '(#xC5 #x3C #xC1 #xC9) '(simple-array (unsigned-byte 8) (*))))  ; PUSH BC; INC A; POP BC; RET
(declaim (type (simple-array (unsigned-byte 8) (4)) *sub*))
(defvar *cpu* (make-sm83))
(declaim (type sm83 *cpu*))

(defun show (name v digits)
  (declare (type (unsigned-byte 64) v) (type (unsigned-byte 8) digits))
  (host-write-string name)
  (host-write-string " ")
  (host-write-hex v digits)
  (host-newline))

(define-entry main "main" ()
  (let ((cpu *cpu*))
    (mem-write 8 #xFFFF 0)
    (dotimes (i (length *prog*)) (mem-write 8 (+ #x100 i) (aref *prog* i)))
    (dotimes (i (length *sub*)) (mem-write 8 (+ #x120 i) (aref *sub* i)))
    (sm83-reset cpu #x100)
    (host-write-string "steps ")
    (host-write-dec (sm83-run cpu 100))
    (host-newline)
    (show "a" (sm83-a cpu) 2)
    (show "f" (sm83-f cpu) 2)
    (show "hl" (logior (ash (sm83-h cpu) 8) (sm83-l cpu)) 4)
    (show "mem c000" (mem-read 8 #xC000) 2)
    (show "sp" (sm83-sp cpu) 4)
    (show "pc" (sm83-pc cpu) 4)
    (show "halt" (sm83-halt cpu) 1)
    (show "cycles" (sm83-cycles cpu) 4)
    0))
