;;;; ppufloats.lisp - the PPU's float instructions under an hle build (the kit's: FPSCR's flags left out), and
;;;; what keeps each from x86-64 code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each instruction: what it writes (the FPR, CR1 under rc), whether the cover takes the FPR's value, and
;;;; where it does not, the frontier: the smallest parts of the value with no cover whose own parts all have one
;;;; (a condition's operands are its parts, not the condition as a value). The yardstick of the float work
;;;; (docs/isel.md, "Scalar floats"): a line here changes when a step lands.

(in-package :isel)

(defun ppuf-test-values (c)
  "the value operands of test C (through and, or, not, if; a comparison's and a predicate's operands)"
  (cond ((atom c) nil)
        ((member (car c) '(and or not if)) (mapcan #'ppuf-test-values (cdr c)))
        ((member (car c) '(fzero-p fnan-p finf-p fsnan-p fsubnormal-p)) (list (third c)))
        (t (remove-if-not #'consp (cdr c)))))

(defun ppuf-frontier (e memo)
  (let ((out nil) (seen (make-hash-table :test 'equal)))
    (labels ((covered (x) (or (atom x) (not (null (cover x :i64 nil memo)))))
             (kids (x) (if (and (eq (car x) 'if) (= (length x) 4))
                           (append (ppuf-test-values (second x)) (remove-if-not #'consp (cddr x)))
                           (remove-if-not #'consp (cdr x))))
             (walk (x)
               (when (and (consp x) (not (gethash x seen)))
                 (setf (gethash x seen) t)
                 (unless (covered x)
                   (if (every #'covered (kids x))
                       (push x out)
                       (mapc #'walk (kids x)))))))
      (walk e))
    (reverse out)))

;; the host forms a variant's plans name (the op of each node), in order
(defun ppuf-plan-ops (writes)
  (let ((out nil))
    (labels ((walk (p) (when (and (consp p) (eq (car p) :op))
                         (push (let ((op (second p))) (if (and (consp op) (eq (car op) :cc)) (second op) op)) out)
                         (mapc #'walk (cddddr p)))))
      (dolist (w writes) (walk (cdr w))))
    (mapcar (lambda (op) (if (consp op) (format nil "(~A ~A)" (first op) (second op)) (format nil "~A" op))) (nreverse out))))

;; RN's read, FPSCR[RN] (bits 0-1 of the slot), as the value the seed folds it to
(defun ppuf-fold-rn (x rn)
  (cond ((atom x) x)
        ((and (eq (car x) 'bit-field) (consp (second x)) (eq (car (second x)) :slot)
              (string= (symbol-name (second (second x))) "FPSCR") (eql (third x) 0) (eql (fourth x) 2))
         rn)
        (t (cons (car x) (mapcar (lambda (y) (ppuf-fold-rn y rn)) (cdr x))))))

;; a folded mode is its keyword, as the tiles spell it
(format t "simp of modes as codes: ~(~S ~S ~S~)~%" (simp '(fadd :f64 3 a b)) (simp '(fcvt :f32 :f64 2 a))
        (simp '(fflags fmul :f64 4 a b)))

(x86-tiles)
(let ((*print-pretty* nil) (*package* (find-package :isa.ppc)))
  (dolist (n '(fadd fadds fsub fsubs fmul fmuls fdiv fdivs fsqrt fmadd fmadds fmsub fnmadd fnmsubs frsp fctiwz
               fcfid fmr fneg fabs fsel))
    (let* ((insn (find-insn 'isa.ppc::ppu (intern (symbol-name n) :isa.ppc)))
           (assume (guest-assumptions insn))
           (*field-widths* (ppu-field-widths insn)))
      (with-ppu-x86
        (let* ((today (ppu-effects insn assume))
               ;; under the PPU's seed, FPSCR[RN] = 0 (front.lisp, *ppu-seeds*)
               (seeded (and (not (listp today))
                            (guest-seeded-effects 'isa.ppc::ppu insn assume *ppu-seeds* :host (isel-host :x86)
                                                  :slots *ppu-slots* :files *ppu-files*
                                                  :extra-readers *ppu-extra-readers* :fpr-compat t)))
               ;; the effects with FPSCR a slot, as a pair that names it would see them
               (effs (guest-effects 'isa.ppc::ppu insn assume :host (isel-host :x86)
                                    :slots (guest-slots 'isa.ppc::ppu) :files *ppu-files*
                                    :extra-readers *ppu-extra-readers* :fpr-compat t))
               (fpr (and (listp effs) (find :fpr effs :key #'caar)))
               (memo (make-hash-table :test 'equal)))
          (format t "~(~A~): ~A~%" n
                  (cond ((listp today) (format nil "the pair takes it: ~(~{~S~^ ~}~)" (mapcar #'car today)))
                        ((listp seeded) (format nil "the pair takes it under its seed: ~(~{~S~^ ~}~)" (mapcar #'car seeded)))
                        ((and (listp effs) (mentions-name-p effs "FPSCR")) "not taken: it reads FPSCR, which the pair leaves out")
                        (t "not taken")))
          (when fpr
            (let ((e (static-split (simp `(wrap 64 ,(ppuf-fold-rn (cdr fpr) 0))))))
              (format t "  with FPSCR[RN] = 0: ~A~%" (if (cover e :i64 nil memo) "covered" "these parts have no cover"))
              ;; the pair's variant under the seed, and its proof against the PPU's semantics
              (when (and (listp seeded) (cover e :i64 nil memo))
                (let ((v (first (rest (first (ppu-x86-search (list (insn-name insn))))))))
                  (format t "  its variant: ~A~%"
                          (if v
                              (format nil "~(~:[the operand itself~;~:*~{~A~^ ~}~]~), ~(~A~)"
                                      (remove-duplicates (ppuf-plan-ops (third v)) :test #'equal :from-end t)
                                      (first (prove-ppu-variant (insn-name insn) v)))
                              "none"))))
              (unless (cover e :i64 nil memo)
                (dolist (x (ppuf-frontier e memo))
                  (let ((text (format nil "~(~S~)" x)))
                    (format t "    ~A~%" (if (> (length text) 240) (concatenate 'string (subseq text 0 240) " ...") text))))))))))))

;; the VMX float instructions: their VSCR reads (NJ, bit 16) under its seed (1, denormals flushed, as lv2
;; starts every thread), and whether the pair has a plan for them
(let ((*print-pretty* nil) (*package* (find-package :isa.ppc)))
  (dolist (n '(vaddfp vsubfp vmaddfp vnmsubfp vmaxfp vminfp vcmpgtfp))
    (let* ((insn (find-insn 'isa.ppc::ppu (intern (symbol-name n) :isa.ppc)))
           (assume (first (guest-variant-assumptions insn)))
           (*field-widths* (ppu-field-widths insn)))
      (with-ppu-x86
        (let ((seeded (guest-seeded-effects 'isa.ppc::ppu insn assume *ppu-seeds* :host (isel-host :x86)
                                            :slots *ppu-slots* :files *ppu-files*
                                            :extra-readers *ppu-extra-readers* :fpr-compat t))
              (v (first (rest (first (ppu-x86-search (list (insn-name insn))))))))
          (format t "~(~A~): ~A; ~A~%" n
                  (if (listp seeded)
                      (format nil "the pair takes it under its seed: ~(~{~S~^ ~}~)" (mapcar #'car seeded))
                      "not taken")
                  (if v (format nil "a plan, ~(~A~)" (first (prove-ppu-variant (insn-name insn) v))) "no plan")))))))
