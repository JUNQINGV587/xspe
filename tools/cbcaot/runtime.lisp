;;;; runtime.lisp - what runs a C bitcode program ahead of time: its image at its base, its blocks one after another.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Lowered with the native memory mode (XSPE_CBC_NATIVE: the bitcode's memory
;;;; is the host's own, CTIL_WMEM_NATIVE in the resolute) and linked with the
;;;; object cbcaot wrote (src/rec/aot.lisp) and runtime.c. host-aot-load maps
;;;; the image's words at their base and the zeroed bytes after them; the
;;;; stack, the TLS block (r252) and a halt for the entry's return (r254) come
;;;; from the sys call map. Each turn of the loop runs the block at pc, which
;;;; cbc_aot_table names, or interprets one instruction where no block starts
;;;; (a place the object's scan of the code did not take for one), until an
;;;; exception: exit and halt end the program, r0's low 8 bits its status, as
;;;; src/sys/cbc's kit ends; any other is said with the pc. The blocks call
;;;; rec_step, the interpreter's step at pc, for the instructions they have
;;;; no plan for. The program's argument 0 is the binary's name, the rest its
;;;; command line's.

(defpackage :cbcaot
  (:use :cl :core :lib :isa.cbc))

(in-package :cbcaot)

;;; runtime.c's (the reference has no object: it maps nothing and finds no block)
(defhost host-aot-load () s32 -1)
(defhost host-aot-desc ((i u32)) u64 (declare (ignore i)) 0)
(defhost host-aot-block ((pc u64)) u32 (declare (ignore pc)) 0)
(defhost host-aot-run ((off u32) (cpu cbc)) u32 (declare (ignore off cpu)) 0)

(defconstant +stack-size+ (* 256 1024 1024) "the stack's bytes: pages the host gives when touched")
(defconstant +halt-room+ #x10000 "the page of the halt the entry returns to, below the stack")

(defvar *cpu* (make-cbc))
(declaim (type cbc *cpu*) (type u64 *aot-stepped*))
(defparameter *aot-stepped* 0 "the instructions interpreted where no block starts")

;; the step the blocks call (src/rec/aot.lisp names it): one instruction at pc; true when the block must be
;; left (an exception, or it went elsewhere than the next word)
(define-entry rec-step "rec_step" (cpu insn)
  (declare (type cbc cpu) (type u64 insn) (ignore insn))
  (cbc-step-leaves cpu))

(defun aot-start ()
  "the image mapped and the state at its entry -> 1, or 0 after saying why"
  (when (/= (host-aot-load) 0)
    (return-from aot-start 0))
  (let* ((tls-size (host-aot-desc 5)) (tls-init (host-aot-desc 6)) (tls-init-size (host-aot-desc 7))
         (room (+ +halt-room+ +stack-size+ (* 64 (ceiling tls-size 64))))
         (at (isa.cbc::host-cbc-sys isa.cbc::+sys-map+ room 0 0 0 0 0)))
    (declare (type u64 tls-size tls-init tls-init-size room) (type (signed-byte 64) at))
    (when (<= at 0)
      (host-write-string "cbcaot: the stack and the TLS block, ") (host-write-udec room)
      (host-write-string " bytes, do not map: the sys call map answered ") (host-write-hex (wrap 64 at) 16)
      (host-newline)
      (return-from aot-start 0))
    (let* ((halt (wrap 64 at)) (tls (+ halt +halt-room+ +stack-size+)) (cpu *cpu*))
      (declare (type u64 halt tls))
      (cbc-store 64 halt (ash #x3F 56))
      (dotimes (i tls-init-size)
        (cbc-store 8 (+ tls i) (cbc-load 8 (+ tls-init i))))
      (setf (aref (cbc-r cpu) +reg-lr+) halt
            (aref (cbc-r cpu) +reg-sp+) tls
            (aref (cbc-r cpu) +reg-tp+) tls
            (cbc-exc cpu) +exc-none+
            (cbc-pc cpu) (host-aot-desc 1))
      1)))

(defun aot-loop ()
  "the blocks from pc, until an exception"
  (let ((cpu *cpu*))
    (loop
      (when (/= (cbc-exc cpu) +exc-none+) (return))
      (let ((off (host-aot-block (cbc-pc cpu))))
        (declare (type u32 off))
        (if (= off 0)
            (progn (cbc-step cpu) (setq *aot-stepped* (+ *aot-stepped* 1)))
            (host-aot-run (- off 1) cpu)))))
  nil)

(defun aot-status ()
  "the process's status once the loop ended: the program's own, or 3 after saying the exception"
  (let ((cpu *cpu*))
    (if (= (cbc-exc cpu) +exc-halt+)
        (logand (aref (cbc-r cpu) 0) #xFF)
        (progn
          (host-write-string "cbcaot: exception ") (host-write-udec (cbc-exc cpu))
          (if (= (cbc-exc cpu) +exc-illegal+)
              (host-write-string " (an illegal word) at pc ")
              (host-write-string " (a division by zero) at pc "))
          (host-write-hex (cbc-pc cpu) 8) (host-newline)
          3))))

(define-entry main "main" ()
  ;; what the runtime says goes to stderr: the program writes its own stdout
  (run:host-console-error 1)
  (setq *cbc-arg-name* +cbc-arg-self+ *cbc-arg-rest* 0)
  (run:host-exit-status
   (if (= (aot-start) 0)
       2
       (progn (aot-loop) (aot-status)))))
