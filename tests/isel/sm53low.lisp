;;;; sm53low.lisp - SM53's generated translator lowered to C (lower_sm53spv): its modules' sizes and hashes, and what it refuses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The programs of sm53xl.lisp translated in the test harness and as a
;;;; stage with no harness, then programs the translator refuses, one for
;;;; each reason it can give here: a branch (flow, step 9d), an EXIT under a
;;;; predicate (an end decided at run time), no EXIT before the last word, a
;;;; word that no encoding matches, a constant word past the uniform range,
;;;; an instruction with no plan for its fields. Prints each module's word
;;;; count, why it failed (0: it did not) and at which word, and an FNV-1a
;;;; hash of its words; evaluated, (MAIN) prints the same.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun low-xl-programs ()
    "(name harness . items): the tests' programs, then the refused ones"
    (append (mapcar (lambda (p) (list* (car p) 1 (cdr p))) (xl-programs))
            (mapcar (lambda (p) (list* (concatenate 'string (car p) "-stage") 0 (cdr p))) (xl-programs))
            (list (list* "flow" 1 '((mov32i :rd 1 :imm32 1) (bra :target 8) (exit)))
                  (list* "end" 1 '((mov32i :rd 1 :imm32 1) (exit :pred 0)))
                  (list* "open" 1 '((mov32i :rd 1 :imm32 1) (iadd-r :rd 2 :ra 1 :rb 1)))
                  (list* "range" 1 '((mov-c :rd 1 :cbuf-bank 0 :cbuf-offset 5000 :mask 15) (exit)))
                  (list* "plan" 1 '((iadd-r :rd 1 :ra 2 :rb 3 :x 1) (exit))))))
  (defun low-xl-words ()
    "each program's words, then a program whose second word no encoding matches, one list"
    (append (loop for p in (low-xl-programs) append (xl-program (cddr p)))
            (list 0 #xFFFFFFFFFFFFFFFF (xl-asm 'exit)))))

(defparameter *low-xl-words* (xl-array (low-xl-words)))
(defmacro low-xl-declaim ()
  `(declaim (type (simple-array (unsigned-byte 64) (,(length (low-xl-words)))) *low-xl-words*)))
(low-xl-declaim)
(defvar *low-xl* (make-sm53xl-xl))
(declaim (type sm53xl-xl *low-xl*))

(defun low-xl-report (name n)
  (declare (type u32 n))
  (let ((h #xCBF29CE484222325) (x *low-xl*))
    (declare (type (unsigned-byte 64) h))
    (dotimes (i n) (setq h (wrap 64 (* (logxor h (aref (sm53xl-words x) i)) #x100000001B3))))
    (host-write-string name)
    (host-write-string " words ")
    (host-write-dec n)
    (host-write-string " why ")
    (host-write-dec (sm53xl-why x))
    (host-write-string " at ")
    (host-write-dec (sm53xl-fail-pc x))
    (host-write-string " hash ")
    (host-write-hex h 16)
    (host-newline)))

(defun low-xl-run (name at n harness)
  "the program of N words from word AT of *LOW-XL-WORDS*, translated"
  (declare (type u32 at n) (type u1 harness))
  (dotimes (i n) (setf (aref (sm53xl-code *low-xl*) i) (aref *low-xl-words* (+ at i))))
  (low-xl-report name (sm53xl-translate *low-xl* n 0 harness)))

(defmacro low-xl-calls ()
  "a LOW-XL-RUN for each program, at its words"
  (let ((at 0) (calls nil))
    (dolist (p (low-xl-programs))
      (let ((n (length (xl-program (cddr p)))))
        (push `(low-xl-run ,(car p) ,at ,n ,(cadr p)) calls)
        (incf at n)))
    (push `(low-xl-run "encoding" ,at 3 1) calls)
    `(progn ,@(reverse calls))))

(define-entry main "main" ()
  (low-xl-calls))
