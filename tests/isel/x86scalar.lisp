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
