;;;; x87diff.lisp - the x87 forms (src/isa/i386/x87f.lisp) against this machine's own x87.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The cases x87diff.c had the host CPU run (x87cases.lisp, loaded before
;;;; this file): each one's state made again in the guest (R7..R0 the eight
;;;; values, TOP and the tags of the N pushed, the FCW, EFLAGS, the memory
;;;; operand at EAX), its bytes run by I386-STEP (the decoder and the form),
;;;; and the FCW, the FSW (the bits the page defines), the tag word, ST(0) to
;;;; ST(7), EFLAGS' status flags and the memory compared with the CPU's.
;;;; The transcendental instructions' pages give each result within an
;;;; accuracy only (src/isa/x86/x87.lisp): a finite register of theirs may be
;;;; one unit in the last place from the CPU's (an Intel and an AMD core differ
;;;; from the correctly rounded result there, at times by one).
;;;; Prints the cases per instruction and the differences (at most 30).

(in-package :isa.i386)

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
  (let ((cpu (make-i386)) (code #x10000) (data #x20000))
    (i386-cache-flush)
    (loop for b in bytes for a from code do (mem-write 8 a b :le))
    (loop for w in mem for k from 0 do (mem-write 64 (+ data (* 8 k)) w :le))
    (let ((top (mod (- 8 n) 8)) (ftw #xFFFF))
      (loop for v in vals for j from 0 do (setf (aref (i386-st cpu) (- 7 j)) v))
      (dotimes (j n)
        (setq ftw (dpb (x87-tag (nth j vals)) (byte 2 (* 2 (- 7 j))) ftw)))
      (setf (i386-fcw cpu) fcw (i386-fsw cpu) (ash top 11) (i386-ftw cpu) ftw
            (i386-eflags cpu) (logand eflags #xFFF)))
    (setf (aref (i386-gprs cpu) 0) data (aref (i386-gprs cpu) 7) data (aref (i386-gprs cpu) 1) ecx
          (i386-eip cpu) code)
    (let* ((st (i386-step cpu))
           (top (ldb (byte 3 11) (i386-fsw cpu)))
           (got-sts (loop for i below 8 collect (ldb (byte 80 0) (aref (i386-st cpu) (mod (+ top i) 8)))))
           (got-mem (loop for k below 16 collect (mem-read 64 (+ data (* 8 k)) :le)))
           (memok (loop for k below 128
                        always (or (not (logbitp k memmask))
                                   (= (ldb (byte 8 (* 8 (mod k 8))) (nth (floor k 8) got-mem))
                                      (ldb (byte 8 (* 8 (mod k 8))) (nth (floor k 8) mem2))))))
           (ok (and (= st +i386-ok+)
                    (= (i386-fcw cpu) fcw2)
                    (= (logand (i386-fsw cpu) fswmask) (logand fsw2 fswmask))
                    (= (i386-ftw cpu) ftw2)
                    (if (member name *x87-approximate* :test #'string=)
                        (every #'x87-near-p got-sts sts)
                        (equal got-sts sts))
                    (= (logand (i386-eflags cpu) #x8D5) (logand eflags2 #x8D5))
                    (= (aref (i386-gprs cpu) 1) ecx2)
                    memok)))
      (let ((e (assoc name *x87-seen* :test #'string=)))
        (if e (incf (cdr e)) (push (cons name 1) *x87-seen*)))
      (unless ok
        (incf *x87-bad*)
        (when (< *x87-shown* 30)
          (incf *x87-shown*)
          (format t "~A [~:[~;stop ~]~:[~;fcw ~]~:[~;fsw ~]~:[~;ftw ~]~:[~;st ~]~:[~;eflags ~]~:[~;mem~]]~%"
                  name (/= st +i386-ok+) (/= (i386-fcw cpu) fcw2)
                  (/= (logand (i386-fsw cpu) fswmask) (logand fsw2 fswmask)) (/= (i386-ftw cpu) ftw2)
                  (not (if (member name *x87-approximate* :test #'string=)
                           (every #'x87-near-p got-sts sts)
                           (equal got-sts sts)))
                  (or (/= (logand (i386-eflags cpu) #x8D5) (logand eflags2 #x8D5)) (/= (aref (i386-gprs cpu) 1) ecx2))
                  (not memok))
          (format t "  fcw ~X n ~D vals~{ ~20,'0X~}~%  mem ~16,'0X~%" fcw n vals (first mem))
          (format t "  stop ~D fcw ~X fsw ~X ftw ~X eflags ~X mem ~16,'0X ~16,'0X~%  st~{ ~20,'0X~}~%"
                  st (i386-fcw cpu) (i386-fsw cpu) (i386-ftw cpu) (logand (i386-eflags cpu) #x8D5)
                  (first got-mem) (second got-mem) got-sts)
          (format t "  CPU     fcw ~X fsw ~X ftw ~X eflags ~X mem ~16,'0X ~16,'0X~%  st~{ ~20,'0X~}~%"
                  fcw2 fsw2 ftw2 (logand eflags2 #x8D5) (first mem2) (second mem2) sts))))))

(dolist (c *x87-cases*) (apply #'x87-case c))

(dolist (e (reverse *x87-seen*))
  (format t "~A ~D~%" (car e) (cdr e)))
(format t "~D cases, ~D differ~%" (loop for e in *x87-seen* sum (cdr e)) *x87-bad*)
