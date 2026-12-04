;;;; sem.lisp - the JVM's instructions on values from [JVMS21] and [JLS21], each model, the stack printed.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each case is a piece of code assembled at compile time (asm.lisp) for
;;;; each loaded model, run in the frame of the method main of
;;;; fixture.lisp (8 locals, its code at #x10000) for the steps given, and
;;;; printed: the exception code and its argument, a halt, the frames
;;;; below, the operand stack's first 16 slots from the bottom (a long or a double low word
;;;; first, state.lisp) and the locals 0 to 3. The expected values are the
;;;; specification's, worked by hand in the comments.

(in-package :isa.jvm)

(defconstant +code+ #x10000)
(defvar *cpu* (make-jvm))
(declaim (type jvm *cpu*))

(defun show-hex (what v digits)
  (declare (type (unsigned-byte 32) v digits))
  (host-write-string what) (host-write-hex v digits) nil)

;; a frame of 8 locals at slot 0, its link at 8, its stack from 15
(defun frame-reset (cpu)
  (declare (type jvm cpu))
  (dotimes (i 64) (setf (aref (jvm-slots cpu) i) 0))
  (dotimes (i 256) (mem-write 8 (+ +code+ i) 0))
  (fixture cpu)
  (setf (jvm-lp cpu) 0 (jvm-fl cpu) 8 (jvm-sp cpu) (+ 8 +link-slots+) (jvm-depth cpu) 0
        (jvm-pc cpu) +code+ (jvm-npc cpu) +code+ (jvm-cb cpu) +code+ (jvm-cp cpu) +rcp+ (jvm-mth cpu) +main+
        (jvm-heap cpu) #x100000 (jvm-hend cpu) #x200000
        (jvm-exc cpu) 0 (jvm-xarg cpu) 0 (jvm-halt cpu) 0)
  nil)

(defun frame-show (cpu)
  (declare (type jvm cpu))
  (show-hex " exc=" (jvm-exc cpu) 2)
  (when (/= (jvm-exc cpu) 0) (show-hex " xarg=" (jvm-xarg cpu) 8))
  (when (/= (jvm-halt cpu) 0) (show-hex " halt=" (jvm-halt cpu) 1) (show-hex " xarg=" (jvm-xarg cpu) 8))
  (when (/= (jvm-depth cpu) 0) (show-hex " depth=" (jvm-depth cpu) 4))
  (show-hex " pc=+" (wrap 32 (- (jvm-pc cpu) +code+)) 2)
  (host-write-string " stack:")
  (let ((i (+ 8 +link-slots+)))
    (declare (type (unsigned-byte 32) i))
    (loop (when (or (>= i (jvm-sp cpu)) (>= i (+ 8 +link-slots+ 16))) (return))
          (show-hex " " (aref (jvm-slots cpu) i) 8)
          (setq i (+ i 1))))
  (host-write-string " locals:")
  (dotimes (i 4) (show-hex " " (aref (jvm-slots cpu) i) 8))
  (host-newline)
  nil)

;; (cases (name steps code) ...): each model runs each case
(defmacro cases (&rest cs)
  `(progn
     ,@(loop for m in (jvm-models)
             append (loop for (name steps code) in cs
                          for b = (jvm-assemble m code)
                          collect `(let ((cpu *cpu*))
                                     (frame-reset cpu)
                                     ,@(loop for x in b for i from 0 collect `(mem-write 8 ,(+ +code+ i) ,x))
                                     (,(jvm-sym (jvm-model-isa m) "RUN") cpu ,steps)
                                     (host-write-string ,(format nil "~(~A~) ~A:" m name))
                                     (frame-show cpu))))))

(defmacro all-cases () `(cases ,@*cases*))

(define-entry main "main" ()
  (all-cases))

#-ctil (main)
