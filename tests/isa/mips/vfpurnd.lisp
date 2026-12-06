;;;; vfpurnd.lisp - the VFPU's random generator against a console's: pspautotests' cpu/vfpu/vrnd.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; *vfpu-rnd-cases* (pspauto.c writes it from the pinned vrnd.expected, [PSPAUTOTESTS], kept outside the
;;;; tree) holds, per seed, what a PSP printed: the generator's eight registers after VRNDS, then for each
;;;; VRNDI its value and the registers, then the next 40 values. The instructions run here as vfpu.lisp
;;;; describes them; no console has run this file.

(in-package :isa.mips)

(let ((cpu (make-mips)) (wrong 0) (n 0))
  (mips-reset cpu #x08800000)
  (flet ((run (name &rest fields)
           (setf (mips-exc cpu) 0 (mips-pc cpu) #x08800000 (mips-npc cpu) #x08800004)
           (allegrex-execute cpu (apply #'isa-encode 'allegrex name fields)))
         (rcx () (loop for k from 8 below 16 collect (aref (mips-vfc cpu) k)))
         (check (what got want)
           (incf n)
           (unless (equal got want)
             (incf wrong)
             (format t "~A: ~S  WRONG, want ~S~%" what got want))))
    (dolist (c *vfpu-rnd-cases*)
      (destructuring-bind (seed after steps next) c
        (setf (aref (mips-vfr cpu) 1) seed)
        (run 'vrnds.s :vs 1)
        (check (format nil "seed ~8,'0X: vrnds" seed) (rcx) after)
        (dolist (st steps)
          (run 'vrndi.s :vd 0)
          (check (format nil "seed ~8,'0X: vrndi" seed) (aref (mips-vfr cpu) 0) (first st))
          (check (format nil "seed ~8,'0X: registers" seed) (rcx) (rest st)))
        (dolist (v next)
          (run 'vrndi.s :vd 0)
          (check (format nil "seed ~8,'0X: next" seed) (aref (mips-vfr cpu) 0) v)))))
  (format t "~D seeds, ~D values and register sets compared~%" (length *vfpu-rnd-cases*) n)
  (format t "~:[FAIL~;PASS~] (~D wrong)~%" (= wrong 0) wrong))
