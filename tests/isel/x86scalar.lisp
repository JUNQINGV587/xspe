;;;; x86scalar.lisp - the scalar float tiles (src/isel/x86vec.lisp), and which build CPU has the EVEX ones.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every scalar float tile under the tests' build CPU (every feature, src/isa/x86/hostall.lisp), one line each:
;;;; the form, its kind, its operands' kinds, its body. Then the same build under a CPU without AVX-512F (Zen 3's
;;;; features): its tiles have no EVEX form, so the recompiler's code for such a CPU never holds one, and every
;;;; other tile is as before.

(in-package :isel)

(defun evex-tile-p (tl)
  (= (isa.x86::x86e isa.x86::evex (aref isa.x86::*x86-enc* (isa.x86::x86f-index (isa.x86:find-x86-form (getf tl :op))))) 1))

(defun scalar-tiles-summary (label)
  (let ((tiles (x86-scalar-float-tiles)))
    (format t "~A: ~D scalar float tiles, ~D of them EVEX~%" label (length tiles) (count-if #'evex-tile-p tiles))
    tiles))

(defvar *all-tiles* (scalar-tiles-summary "every feature"))
(dolist (tl *all-tiles*)
  ;; the operands' names without their package
  (let ((*package* (find-package :isa.x86)))
    (format t "  ~(~A~) ~(~S ~S~)~:[~; finite~] ~(~S~)~%" (getf tl :op) (getf tl :rkind) (getf tl :okinds)
            (getf tl :finite) (getf tl :body))))

;; on general registers (x86-scalar-gpr-tiles): an :i64 tile per scalar one, priced with its moves; one in the
;; tiles a guest of 64-bit leaves covers with (x86-scalar-tiles)
(let* ((gpr (x86-scalar-gpr-tiles))
       (sd (find '(:xmm isa.x86::vaddsd.xmm.xmm.xmm.rz-sae) gpr :key (lambda (tl) (getf tl :op)) :test #'equal))
       (si (find '(:xmm isa.x86::vcvtsi2ss.xmm.xmm.r32.rn-sae) gpr :key (lambda (tl) (getf tl :op)) :test #'equal))
       (*package* (find-package :isa.x86)))
  (format t "on general registers: ~D tiles, ~D in the scalar tiles~%" (length gpr)
          (count-if (lambda (tl) (consp (getf tl :op))) (intersection gpr (x86-scalar-tiles))))
  (dolist (tl (list sd si))
    (format t "  ~(~S ~S~) widths ~(~S~) result ~D~:[~; finite~], ~D units (~D the form alone)~%"
            (getf tl :op) (getf tl :body) (getf tl :widths) (getf tl :rwidth) (getf tl :finite)
            (x86-cost (getf tl :op) :i64) (x86-cost (second (getf tl :op)) nil))))

;; bound as a lane tile is (x86-finite-bind): a binary64 operand only where it is known finite, a binary32 none
(let ((bind (x86-finite-bind nil))
      (add (find 'isa.x86::vaddsd.xmm.xmm.xmm.rz-sae *all-tiles* :key (lambda (tl) (getf tl :op))))
      (adds (find 'isa.x86::vaddss.xmm.xmm.xmm.rz-sae *all-tiles* :key (lambda (tl) (getf tl :op)))))
  (format t "vaddsd {rz-sae} on a guest register: ~(~S~); on 1.0: ~S; vaddss {rz-sae} on 1.0f: ~(~S~)~%"
          (funcall bind add 'isa.x86::src1 :f64 '(reg fpr 1))
          (funcall bind add 'isa.x86::src1 :f64 #x3FF0000000000000)
          (funcall bind adds 'isa.x86::src1 :f32 #x3F800000)))

(defmodel host :family x86 :isa x86 :role :host :vendor "AuthenticAMD" :cpu-family 25 :cpu-model 33 :march "znver3"
  :source "tests/isel/x86scalar.lisp"
  :features (:sse :sse2 :sse3 :ssse3 :sse4-1 :sse4-2 :popcnt :pclmulqdq :aes :avx :avx2 :fma :f16c :bmi1 :bmi2 :lzcnt
             :movbe :adx :rdrand :rdseed :sha :vaes :xsave))

(let* ((tiles (scalar-tiles-summary "without AVX-512F (Zen 3's features)"))
       (kept (remove-if #'evex-tile-p *all-tiles*)))
  (format t "the forms of the EVEX tiles the build CPU runs: ~D~%"
          (count-if (lambda (tl) (isa.x86:x86-form-host-p (getf tl :op))) (remove-if-not #'evex-tile-p *all-tiles*)))
  (format t "the other tiles, the same: ~A~%" (if (equal tiles kept) "yes" "NO")))
