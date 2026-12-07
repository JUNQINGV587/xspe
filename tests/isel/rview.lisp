;; isel reading register views (DEFREGS :alias, :join; docs/norm.md, topic 1) on the test ISA of
;; tests/core/rview.lisp: a view is the bits of its files, one place with them. Each instruction as CANON
;; gives it and what it writes; then chains of a write through one name and a read through another
;; (an MMX register and its x87 register, a 128-bit register and its middle), symbolically executed and
;; proved by SAT against the value the chain must have, with a false claim of each refuted

(in-package :isel)

(defun rvw-tidy (x)
  "X with uninterned symbols named G1 G2 ... in order"
  (let ((seen nil))
    (labels ((walk (y)
               (cond ((and (symbolp y) y (null (symbol-package y)))
                      (or (cdr (assoc y seen))
                          (let ((g (make-symbol (format nil "G~D" (1+ (length seen))))))
                            (push (cons y g) seen) g)))
                     ((consp y) (cons (walk (car y)) (walk (cdr y))))
                     (t y))))
      (walk x))))

(let ((*print-pretty* nil))
  (dolist (name '(mmw mmr str stw vmr vmw ahw ahr ahx))
    (let* ((insn (find-insn 'core::rvw (intern (symbol-name name) :core)))
           (body (insn-canon insn))
           (*assume* (loop for f in (insn-fields insn)
                           for v = (cdr (assoc (symbol-name (first f)) '(("RD" . 1) ("RA" . 2) ("RB" . 3))
                                               :test #'string=))
                           when v collect (cons (first f) v))))
      (format t "~(~A~): ~S~%" name (rvw-tidy body))
      (format t "  writes ~S~%" (rvw-tidy (reverse (symexec body)))))))

(defun rvw-run (forms)
  "the writes of FORMS (the test ISA's vocabulary, its ISA in scope) as isel reads them, latest first"
  (symexec (let ((*isa-context* 'core::rvw)) (mapcar #'canon forms))))

(defun rvw-value (writes place)
  "the latest write of PLACE ((:reg n), or a file's (:rf F n), which symexec records as (:place (:rf F n)))"
  (or (cdr (assoc (if (eq (car place) :rf) (list :place place) place) writes :test #'equal))
      (error "no write of ~S in ~S" place writes)))

(let ((*prove-isa* 'core::rvw) (*print-pretty* nil))
  (flet ((show (what r) (format t "~A: ~(~A~)~%" what (car r))))
    ;; MM1 written, then its x87 register's exponent: one write of R1, the MMX value in its low bits
    (let* ((w (rvw-run '((core::set-reg core::mm 1 (logior (ash (core::reg core::gpr 5) 32) (core::reg core::gpr 6)))
                         (core::set-reg core::se 1 #xFFFF)
                         (core::set-reg core::gpr 0 (wrap 32 (core::reg core::st 1)))
                         (core::set-reg core::gpr 7 (bit-field (core::reg core::mm 1) 32 32)))))
           (st1 (rvw-value w '(:rf core::st 1))))
      (format t "mm then se: places ~S~%" (mapcar #'car (reverse w)))
      (show "R1 is r5:r6 below #xFFFF"
            (prove-same st1 '(logior (ash #xFFFF 64) (ash (:reg 5) 32) (:reg 6)) :reg-width 32))
      (show "R1 keeps its old exponent (false)"
            (prove-same st1 '(dpb (logior (ash (:reg 5) 32) (:reg 6)) (byte 64 0) (:rf core::st 1)) :reg-width 32))
      (show "r0, R1's low word read through the storage, is r6"
            (prove-same (rvw-value w '(:reg 0)) '(:reg 6) :reg-width 32))
      (show "r7, MM1's high word, is r5"
            (prove-same (rvw-value w '(:reg 7)) '(:reg 5) :reg-width 32))
      (show "r7 is r6 (false)"
            (prove-same (rvw-value w '(:reg 7)) '(:reg 6) :reg-width 32)))
    ;; an x87 write of R2, then MM2 read: the low 64 bits of what was written; MM2 written keeps R2's
    ;; bits 79-64 (no exponent written here)
    (let* ((w (rvw-run '((core::set-reg core::st 2 (logior (ash (core::reg core::gpr 1) 48) (core::reg core::gpr 2)))
                         (core::set-reg core::gpr 3 (bit-field (core::reg core::mm 2) 48 16))
                         (core::set-reg core::mm 2 0)
                         (core::set-reg core::gpr 4 (core::reg core::se 2)))))
           (st2 (rvw-value w '(:rf core::st 2))))
      (show "r3, MM2's bits 63-48 after R2 is written, is r1's low half"
            (prove-same (rvw-value w '(:reg 3)) '(wrap 16 (:reg 1)) :reg-width 32))
      (show "r4, R2's bits 79-64 after MM2 is cleared, are r1's bits 31-16"
            (prove-same (rvw-value w '(:reg 4)) '(bit-field (:reg 1) 16 16) :reg-width 32))
      (show "R2 after MM2 is cleared is r1's high half above 64 zeros"
            (prove-same st2 '(ash (bit-field (:reg 1) 16 16) 64) :reg-width 32)))
    ;; a 128-bit register of two halves written whole, then its middle: one place each half
    (let* ((w (rvw-run '((core::set-reg core::v 1 (logior (ash (core::reg core::gpr 3) 96) (ash (core::reg core::gpr 2) 64)
                                                          (ash (core::reg core::gpr 1) 32) (core::reg core::gpr 0)))
                         (core::set-reg core::gpr 4 (wrap 32 (core::reg core::vmid 1)))
                         (core::set-reg core::gpr 5 (bit-field (core::reg core::vmid 1) 32 32))
                         (core::set-reg core::vmid 0 (logior (ash (core::reg core::gpr 6) 32) (core::reg core::gpr 7)))))))
      (format t "v then vmid: places ~S~%" (mapcar #'car (reverse w)))
      (show "r4, V1's bits 63-32, is r1" (prove-same (rvw-value w '(:reg 4)) '(:reg 1) :reg-width 32))
      (show "r5, V1's bits 95-64, is r2" (prove-same (rvw-value w '(:reg 5)) '(:reg 2) :reg-width 32))
      (show "r5 is r1 (false)" (prove-same (rvw-value w '(:reg 5)) '(:reg 1) :reg-width 32))
      (show "VL0 is r7 above VL0's low word"
            (prove-same (rvw-value w '(:rf core::vl 0))
                        '(logior (ash (:reg 7) 32) (wrap 32 (:rf core::vl 0))) :reg-width 32))
      (show "VH0 is VH0's high word above r6"
            (prove-same (rvw-value w '(:rf core::vh 0))
                        '(logior (ash (bit-field (:rf core::vh 0) 32 32) 32) (:reg 6)) :reg-width 32)))
    ;; a view named as a place of its own is no input of the prover: its bits are its files'
    (show "a view named as a place" (prove-same '(:rf core::mm 1) '(wrap 64 (:rf core::st 1)) :reg-width 32))))
