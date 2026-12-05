;;;; usse.lisp - the USSE as a host: lane bodies covered by USSE operations, their words run on the interpreter (isel_usse).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each lane body below (in the core vocabulary, as a guest's lane map or
;;;; the presenter's colour reads) is covered by the USSE host layer's tiles
;;;; (src/isel/usse.lisp: tiles from the USSE's own semantics), the cover
;;;; becomes words (the ISA's decode inverted, src/isa/usse/enc.lisp), and
;;;; the words run on the USSE's reference interpreter (src/isa/usse/exec.lisp)
;;;; with the leaves in PA. The result in O is compared, lane by lane, with
;;;; the body evaluated on the same values: special floats and random ones.

(in-package :isel)

(defvar *seed* 11)
(defun rnd (bits)
  (let ((r 0))
    (loop for i below (ceiling bits 31)
          do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 31) *seed*)))
    (ldb (byte bits 0) r)))

(defparameter *specials* (list #x00000000 #x80000000 #x3F800000 #xBF800000 #x7F800000 #x3F000000 #x40490FDB #xC2C80000))
(defun sample (k)
  (if (< k (length *specials*)) (nth k *specials*)
      (logior (ash (rnd 1) 31) (ash (+ 110 (rnd 4)) 23) (rnd 23))))
(defun nan-p (a) (and (= (ldb (byte 8 23) a) 255) (/= (ldb (byte 23 0) a) 0)))

(defparameter *bodies*
  '((mul (a b) (fmul :f32 :rne a b))
    (mad (a b c) (fadd :f32 :rne (fmul :f32 :rne a b) c))
    (min (a b) (if (= (flt :f32 b a) 1) b a))
    (sum-product (a b c) (fmul :f32 :rne (fadd :f32 :rne a b) c))
    (rcp (a) (fdiv :f32 :rne 1065353216 a))
    (move (a) a)))

(defun run-words (words leaves vals)
  "WORDS on a fresh invocation, leaf i's four lanes in PA 4i.. -> O0..3"
  (let ((cpu (isa.usse:make-usse)))
    (isa.usse:usse-reset cpu 0)
    (loop for i from 0 for v in vals
          do (dotimes (c 4) (setf (aref (isa.usse:usse-pa cpu) (+ (* 4 i) c)) (nth c v))))
    (dolist (w words) (isa.usse:usse-step cpu w))
    (values (loop for c below 4 collect (aref (isa.usse:usse-out cpu) c)) (isa.usse:usse-exc cpu))))

(let ((checked 0) (failed nil))
  (dolist (b *bodies*)
    (destructuring-bind (name params body) b
      (let ((body (canon body)))
        (multiple-value-bind (cost plan) (usse-cover body params :f32)
          (let ((words (and plan (usse-plan-words plan (loop for p in params for i from 0
                                                                collect (list p isa.usse:+b-pa+ (* 4 i)))
                                                  (list isa.usse:+b-out+ 0)))))
            (format t "~(~A~) [~D] ~{~(~A~)~^ ~}: ~D words~%" name cost (plan-ops plan) (length words))
            (dolist (w words) (format t "  ~A~%" (isa.usse:usse-disassemble w)))
            (unless words (push (list name :no-words isa.usse::*usse-encode-why*) failed))
            (when words
              (dotimes (s 12)
                (let ((vals (loop for i below (length params)
                                  collect (loop for c below 4 collect (sample (mod (+ s (* 3 i) (* 5 c)) 20))))))
                  (multiple-value-bind (got exc) (run-words words params vals)
                    (dotimes (c 4)
                      (let ((want (ldb (byte 32 0)
                                       (eval `(let ,(mapcar (lambda (p v) (list p (nth c v))) params vals)
                                                (declare (ignorable ,@params)) ,body)))))
                        (incf checked)
                        (unless (and (= exc 0) (or (= want (nth c got)) (and (nan-p want) (nan-p (nth c got)))))
                          (pushnew (list name c vals want got exc) failed :key #'first)))))))))))))
  (format t "usse host: ~D bodies, ~D lanes run, each against its body~@[; differ: ~S~]~%" (length *bodies*) checked failed))
