;; A machine in a package of its own (as src/sys/gc is) defines the bus's accesses again
;; (src/isa/ppc/bus.lisp): the names are isa.ppc's, exported, so its definitions are the ones the
;; instructions and the fetch call. Its map: an address with bit 31 set is the memory at the
;; address without it. A program loaded at 10000h runs from 80010000h and stores 77 at 80020000h
;; and loads it back: r5 = 77 (4Dh), the word at 20000h 4Dh, the run ending at 80010010h. With
;; the flat definitions instead, the fetch at 80010000h reads 0: an illegal instruction.
(defpackage :test.ppcbus (:use :cl :core :isa.ppc))
(in-package :test.ppcbus)

(defun ppc-bus-read32 (a)
  (declare (type u32 a))
  (with-isa (ppu) (mem-read 32 (logand a #x7FFFFFFF) (mem-order))))
(defun ppc-bus-write32 (a v)
  (declare (type u32 a) (type u32 v))
  (with-isa (ppu) (mem-write 32 (logand a #x7FFFFFFF) v (mem-order)))
  nil)

(let ((cpu (make-ppu)))
  (ppu-load-program '((lis 3 #x8002) (li 4 77) (stw 4 0 3) (lwz 5 0 3)) #x10000)
  (setf (ppu-pc cpu) #x80010000)
  (let ((n (ppu-run cpu #x80010010 10)))
    (format t "mirrored: ~D steps, pc ~X, exc ~D, r5 ~X, the word at 20000h ~X~%" n (ppu-pc cpu) (ppu-exc cpu)
            (aref (ppu-gpr cpu) 5) (with-isa (ppu) (mem-read 32 #x20000 (mem-order))))))
