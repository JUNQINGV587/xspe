;;;; x87case.lisp - the x87 forms against this machine's own x87: one runner for each x86 mode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The cases tests/isa/i386/x87diff.c had the host CPU run (x87cases.lisp,
;;;; in the mode's package, loaded before the mode's x87diff.lisp): each
;;;; one's state made again in the guest (R7..R0 the eight values, TOP and
;;;; the tags of the N pushed, the FCW, the flags, the memory operand at
;;;; [EAX] or [RAX]), its bytes run by the mode's step (the decoder and the
;;;; form), and the FCW, the FSW (the bits the page defines), the tag word,
;;;; ST(0) to ST(7), the flags' status bits and the memory compared with the
;;;; CPU's. The host runs them in 64-bit mode, where an x87 instruction
;;;; without REX is IA-32's, so the same cases check both descriptions.
;;;; The transcendental instructions' pages give each result within an
;;;; accuracy only (src/isa/x86/x87.lisp): a finite register of theirs may be
;;;; one unit in the last place from the CPU's (an Intel and an AMD core differ
;;;; from the correctly rounded result there, at times by one).
;;;; Prints the cases per instruction and the differences (at most 30).
;;;;
;;;; DEFINE-X87DIFF runs it in an x86 mode's package (src/isa/x86/x87stack.lisp's
;;;; X87-INSTANCE: %STATE, %FLAGS and %PC the mode's names).

(in-package :isa.x86)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x87diff*
    '(
    (defvar *x87-bad* 0)
    (defvar *x87-shown* 0)
    (defvar *x87-seen* nil)

    (defparameter *x87-approximate*
      '("fsin" "fcos" "fsincos" "fptan" "fpatan" "f2xm1" "fyl2x" "fyl2xp1"))

    (defun x87-ordinal (x)
      "the finite 80-bit X's magnitude as an integer in its order (a denormal below the least normal)"
      (logior (ash (ldb (byte 15 64) x) 63) (ldb (byte 63 0) x)))

    (defun x87-near-p (a b)
      "A and B the same, or finite, of one sign and one unit in the last place apart"
      (or (= a b)
          (and (= (ldb (byte 1 79) a) (ldb (byte 1 79) b))
               (/= (ldb (byte 15 64) a) #x7FFF) (/= (ldb (byte 15 64) b) #x7FFF)
               (<= (abs (- (x87-ordinal a) (x87-ordinal b))) 1))))

    (defun x87-case (name bytes fcw eflags ecx n vals mem fcw2 fsw2 ftw2 sts eflags2 ecx2 mem2 fswmask memmask)
      (let ((cpu (make-%state)) (code #x10000) (data #x20000))
        (%state-cache-flush)
        (loop for b in bytes for a from code do (mem-write 8 a b :le))
        (loop for w in mem for k from 0 do (mem-write 64 (+ data (* 8 k)) w :le))
        (let ((top (mod (- 8 n) 8)) (ftw #xFFFF))
          (loop for v in vals for j from 0 do (setf (aref (%state-st cpu) (- 7 j)) v))
          (dotimes (j n)
            (setq ftw (dpb (x87-tag (nth j vals)) (byte 2 (* 2 (- 7 j))) ftw)))
          (setf (%state-fcw cpu) fcw (%state-fsw cpu) (ash top 11) (%state-ftw cpu) ftw
                (%state-%flags cpu) (logand eflags #xFFF)))
        (setf (aref (%state-gprs cpu) 0) data (aref (%state-gprs cpu) 7) data (aref (%state-gprs cpu) 1) ecx
              (%state-%pc cpu) code)
        (let* ((st (%state-step cpu))
               (top (ldb (byte 3 11) (%state-fsw cpu)))
               (got-sts (loop for i below 8 collect (ldb (byte 80 0) (aref (%state-st cpu) (mod (+ top i) 8)))))
               (got-mem (loop for k below 16 collect (mem-read 64 (+ data (* 8 k)) :le)))
               (memok (loop for k below 128
                            always (or (not (logbitp k memmask))
                                       (= (ldb (byte 8 (* 8 (mod k 8))) (nth (floor k 8) got-mem))
                                          (ldb (byte 8 (* 8 (mod k 8))) (nth (floor k 8) mem2))))))
               (ok (and (= st +%state-ok+)
                        (= (%state-fcw cpu) fcw2)
                        (= (logand (%state-fsw cpu) fswmask) (logand fsw2 fswmask))
                        (= (%state-ftw cpu) ftw2)
                        (if (member name *x87-approximate* :test #'string=)
                            (every #'x87-near-p got-sts sts)
                            (equal got-sts sts))
                        (= (logand (%state-%flags cpu) #x8D5) (logand eflags2 #x8D5))
                        (= (aref (%state-gprs cpu) 1) ecx2)
                        memok)))
          (let ((e (assoc name *x87-seen* :test #'string=)))
            (if e (incf (cdr e)) (push (cons name 1) *x87-seen*)))
          (unless ok
            (incf *x87-bad*)
            (when (< *x87-shown* 30)
              (incf *x87-shown*)
              (format t "~A [~:[~;stop ~]~:[~;fcw ~]~:[~;fsw ~]~:[~;ftw ~]~:[~;st ~]~:[~;eflags ~]~:[~;mem~]]~%"
                      name (/= st +%state-ok+) (/= (%state-fcw cpu) fcw2)
                      (/= (logand (%state-fsw cpu) fswmask) (logand fsw2 fswmask)) (/= (%state-ftw cpu) ftw2)
                      (not (if (member name *x87-approximate* :test #'string=)
                               (every #'x87-near-p got-sts sts)
                               (equal got-sts sts)))
                      (or (/= (logand (%state-%flags cpu) #x8D5) (logand eflags2 #x8D5)) (/= (aref (%state-gprs cpu) 1) ecx2))
                      (not memok))
              (format t "  fcw ~X n ~D vals~{ ~20,'0X~}~%  mem ~16,'0X~%" fcw n vals (first mem))
              (format t "  stop ~D fcw ~X fsw ~X ftw ~X eflags ~X mem ~16,'0X ~16,'0X~%  st~{ ~20,'0X~}~%"
                      st (%state-fcw cpu) (%state-fsw cpu) (%state-ftw cpu) (logand (%state-%flags cpu) #x8D5)
                      (first got-mem) (second got-mem) got-sts)
              (format t "  CPU     fcw ~X fsw ~X ftw ~X eflags ~X mem ~16,'0X ~16,'0X~%  st~{ ~20,'0X~}~%"
                      fcw2 fsw2 ftw2 (logand eflags2 #x8D5) (first mem2) (second mem2) sts))))))

    (dolist (c *x87-cases*) (apply #'x87-case c))

    (dolist (e (reverse *x87-seen*))
      (format t "~A ~D~%" (car e) (cdr e)))
    (format t "~D cases, ~D differ~%" (loop for e in *x87-seen* sum (cdr e)) *x87-bad*)
      )
    "the runner and its run, as DEFINE-X87DIFF defines them"))

(defmacro define-x87diff (key)
  "run the x87 cases in x86 mode KEY's package (:i386, :x86)"
  `(progn ,@(x87-instance key *x87diff*)))
