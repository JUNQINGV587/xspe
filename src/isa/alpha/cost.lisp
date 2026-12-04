;;;; cost.lisp - what each Alpha instruction costs: the chips' latencies as facts, and core's generic CPU model by what the semantics do.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Two views (docs/cost.md):
;;;;
;;;;   alpha-insn-cycles      the latency in cycles of an instruction on a
;;;;                          model, by its class and the model's generation
;;;;                          (IMPLVER: 0 the 21064s, 1 the 21164s, 2 the
;;;;                          21264s), from the hardware reference manuals'
;;;;                          latency tables [EV4HRM] [EV5HRM] [EV6HRM]
;;;;                          *(unverified: from memory, every number below)*
;;;;   alpha-insn-cost-units  the price the matcher sums: core's GENERIC-CPU
;;;;                          (src/core/cost/generic.lisp) through the
;;;;                          operations each DEFALPHA body performs
;;;;                          (COST-SEM-ENTRY), as the 680x0's cost.lisp
;;;;
;;;; A latency is the cycles from issue to a dependent instruction's issue
;;;; with a cache hit; a divide or square root is not pipelined (its
;;;; latency is also its repeat rate). Gaps: the issue rules (the 21164's
;;;; four pipes, the 21264's clusters and its extra cycle between them),
;;;; the branch mispredict penalty, and the 21064A's faster divider are not
;;;; described.
;;;;
;;;; Gap of the generic price: COST-SEM-KINDS walks a body unexpanded, and
;;;; this description's own macros hide the operations they perform (ld and
;;;; st of state.lisp, ieee-binop of ieee.lisp, vax-binop of vax.lisp): a
;;;; load, a store or an FP operation is priced as :alu. The fix is core's
;;;; (a walk that expands an ISA's macros) and changes every ISA's prices:
;;;; a design question, not decided here (tests/isa/alpha/host.lisp prints
;;;; the prices as they are).

(in-package :isa.alpha)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; class -> (21064 21164 21264) latencies *(unverified)*
  (defparameter *alpha-latency*
    '((:ialu    1  1  1)            ; add, logic, compare, LDA
      (:shift   2  1  1)            ; shifts, EXT/INS/MSK/ZAP
      (:cmov    2  2  2)            ; the 21264 splits a CMOV into two
      (:mull   21  8  7)
      (:mulq   23 12  7)
      (:umulh  23 14  7)
      (:load    3  2  3)
      (:store   1  1  1)
      (:branch  1  1  1)
      (:jump    1  1  1)
      (:fpop    6  4  4)            ; FP add, multiply, compare, convert, CPYS
      (:divs   34 15 12)
      (:divt   63 22 15)
      (:sqrts  nil nil 18)
      (:sqrtt  nil nil 33)
      (:ftoi   nil nil 3)
      (:itof   nil nil 4)
      (:cix    nil nil 3)
      (:mvi    nil  2  3)
      (:barrier 1  1  1)))          ; MB, TRAPB ...: their wait is the memory system's

  (defun alpha-base-name (name)
    "NAME without its .i literal suffix and its /qualifiers, as a string"
    (let* ((s (symbol-name name)) (slash (position #\/ s)) (s (if slash (subseq s 0 slash) s)))
      (if (and (> (length s) 2) (string= ".I" s :start2 (- (length s) 2))) (subseq s 0 (- (length s) 2)) s)))

  (defun alpha-insn-class (name)
    "the latency class of instruction NAME (*alpha-latency*)"
    (let ((b (alpha-base-name name)))
      (flet ((is (&rest names) (member b names :test #'string=))
             (pre (&rest ps) (some (lambda (p) (and (>= (length b) (length p)) (string= p b :end2 (length p)))) ps)))
        (cond
          ((is "MULL") :mull) ((is "MULQ") :mulq) ((is "UMULH") :umulh)
          ((is "DIVS" "DIVF") :divs) ((is "DIVT" "DIVG") :divt)
          ((is "SQRTS" "SQRTF") :sqrts) ((is "SQRTT" "SQRTG") :sqrtt)
          ((is "FTOIS" "FTOIT") :ftoi) ((is "ITOFS" "ITOFF" "ITOFT") :itof)
          ((is "CTPOP" "CTLZ" "CTTZ") :cix)
          ((or (is "PERR" "PKWB" "PKLB" "UNPKBW" "UNPKBL") (pre "MINU" "MINS" "MAXU" "MAXS")) :mvi)
          ((pre "CMOV") :cmov)
          ((or (is "SLL" "SRL" "SRA" "ZAP" "ZAPNOT" "SEXTB" "SEXTW")
               (pre "EXT" "INS" "MSK"))
           :shift)
          ((is "LDA" "LDAH") :ialu)
          ((pre "LD") :load)
          ((pre "ST") :store)
          ((or (is "BR" "BSR") (pre "B" "FB")) :branch)
          ((is "JMP" "JSR" "RET" "JCR") :jump)
          ((is "MB" "WMB" "TRAPB" "EXCB" "FETCH" "FETCH_M" "ECB" "WH64" "WH64EN") :barrier)
          ((or (pre "ADD" "SUB" "MUL" "CMPT" "CMPG" "CVT" "CPYS" "FCMOV") (is "MT_FPCR" "MF_FPCR"))
           ;; FP when it is an FP family; the integer ADDx/SUBx are 1
           (if (pre "ADDQ" "ADDL" "SUBQ" "SUBL") :ialu :fpop))
          (t :ialu)))))

  (defun alpha-insn-cycles (m name)
    "-> the latency in cycles of instruction NAME on model M (a keyword) and
     its class; nil when M has no NAME or the class has no figure for M's
     generation"
    (when (alpha-encoding-entry name m)
      (let* ((class (alpha-insn-class name))
             (row (rest (assoc class *alpha-latency*)))
             (gen (model-prop (alpha-model-isa m) :implver)))
        (values (nth gen row) class)))))

(defun alpha-insn-cost (m insn &optional (model 'generic-cpu))
  "-> the cost entry of instruction INSN (an insn-info or its name) of model
   M (a keyword) under MODEL, a model of kinds, and the kind it is priced
   as; nil when INSN has no semantics in M"
  (let ((i (if (symbolp insn)
               (find insn (isa-insn-list (alpha-model-isa m)) :key #'insn-name)
               insn)))
    (when (and i (insn-body i))
      (cost-sem-entry (insn-body i) model))))

(defun alpha-insn-cost-units (m insn &optional (model 'generic-cpu))
  "INSN's price in model M as the matcher sums it (COST-UNITS); nil without semantics"
  (let ((e (alpha-insn-cost m insn model)))
    (and e (cost-units e))))
