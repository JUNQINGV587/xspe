;;;; picabl.lisp - the PS1's four blend modes matched onto the PICA's blend unit, by search and proof.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; docs/gfx.md, "Combining": the guest's stored channel ((A - B) * C >> 7) + D clamped to 0..31, the
;;;; source the primitive's 8-bit channel's top 5 bits. PICA-BLEND-MATCH (src/isel/pica.lisp) searches the
;;;; PICA's equations, factors and constants and proves its find; a mode with none is said "none".
;;;; Expected (hand-checked, as the report says): B+F and B-F exact with a flat source (an add or reverse
;;;; subtract, factors one and one), none with a smooth one (the source's low 3 bits carry into the sum);
;;;; B/2+F/2 and B+F/4 none (no product over 255 halves or quarters every 5-bit value).

(in-package :isel)

(defun ps1-guest (a b c d)
  (flet ((term (x) (case x (:s '(ash s8 -3)) (:d 'd5) (t 0))))
    `(min (max (+ (ash (* (- ,(term a) ,(term b)) ,c) -7) ,(term d)) 0) 31)))

(dolist (m '(("B/2+F/2" :s :d 64 :d) ("B+F" :s 0 128 :d) ("B-F" 0 :s 128 :d) ("B+F/4" :s 0 32 :d)))
  (dolist (flat '(t nil))
    (let ((r (pica-blend-match (apply #'ps1-guest (rest m)) :flat flat)))
      (format t "~A ~A: ~(~S~)~%" (first m) (if flat "flat" "smooth") (butlast r 2)))))

;; the mask bit as the buffer's 1-bit alpha: a tested bit keeps the stored pixel (DM 1), a forced one is the
;; source's alpha; the alpha channel's configuration matched the same way
(dolist (m '(("tested" nil) ("tested, B+F" ("B+F" :s 0 128 :d))))
  (dolist (flat '(t nil))
    (let* ((base (if (second m) (apply #'ps1-guest (rest (second m))) '(ash s8 -3)))
           (r (pica-blend-match `(if (= dm 1) d5 ,base) :flat flat)))
      (format t "~A ~A: ~(~S~)~%" (first m) (if flat "flat" "smooth") (butlast r 2)))))
(dolist (force '(0 1))
  (dolist (test '(0 1))
    (format t "alpha, forced ~D, tested ~D: ~(~S~)~%" force test
            (pica-blend-alpha-match (if (= test 1) `(if (= dm 1) 1 ,force) force) :sa (* 255 force)))))
