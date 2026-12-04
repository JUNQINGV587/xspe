;;;; lat.lisp - the Alpha chips' latencies and issue rates as facts: the cycle counter's count and the host role's prices.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each instruction has a class, and each class a latency and a repeat
;;;; rate (the reciprocal throughput: the cycles before its unit takes the
;;;; next one) per chip generation, IMPLVER 0 (the 21064, 21064A), 1 (the
;;;; 21164, 21164A, 21164PC) and 2 (the 21264s), from the hardware
;;;; reference manuals' tables [EV4HRM] [EV5HRM] [EV6HRM] *(unverified:
;;;; from memory, every number below; a divide's time depends on its
;;;; operands on the 21064 and 21164, and the shortest is given)*. A latency
;;;; is from issue to a dependent instruction's issue with a cache hit.
;;;;
;;;; Two users, both resolved when the description is transpiled:
;;;;
;;;;   the cycle counter  each instruction adds its repeat rate to the low
;;;;                      32 bits of pcc (defalpha, decision F: the
;;;;                      maintainer chose cycles from the cost model over
;;;;                      a count of instructions): an in-order machine
;;;;                      that issues one instruction at a time and never
;;;;                      waits for an operand. Gaps: dual and quad issue,
;;;;                      operand stalls, cache misses, branch mispredicts.
;;;;   the prices         cost.lisp (decision J)
;;;;
;;;; A class without a figure for a generation that has an instruction of
;;;; it is an error when defalpha expands: never a guessed count.

(in-package :isa.alpha)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; class -> ((lat rtp) for IMPLVER 0, 1, 2); nil: no such instruction
  (defparameter *alpha-latency*
    '((:ialu    (1 1)   (1 1)   (1 1))      ; add, logic, compare, LDA
      (:shift   (2 1)   (1 1)   (1 1))      ; shifts, EXT/INS/MSK/ZAP, SEXTx
      (:cmov    (2 1)   (2 1)   (2 1))      ; the 21264 splits a CMOV in two
      (:mull    (21 21) (8 4)   (7 1))
      (:mulq    (23 23) (12 8)  (7 1))
      (:umulh   (23 23) (14 8)  (7 1))
      (:load    (3 1)   (2 1)   (3 1))
      (:store   (1 1)   (1 1)   (1 1))
      (:branch  (1 1)   (1 1)   (1 1))
      (:jump    (1 1)   (1 1)   (1 1))
      (:fpop    (6 1)   (4 1)   (4 1))      ; FP add, multiply, compare, convert, CPYS, FCMOV
      (:divs    (34 34) (15 15) (12 12))
      (:divt    (63 63) (22 22) (15 15))
      (:sqrts   nil     nil     (18 18))
      (:sqrtt   nil     nil     (33 33))
      (:ftoi    nil     nil     (3 1))
      (:itof    nil     nil     (4 1))
      (:cix     nil     nil     (3 1))
      (:mvi     nil     (2 1)   (3 1))
      (:pal     (1 1)   (1 1)   (1 1))      ; CALL_PAL: the PALcode's own cycles are the machine's
      (:barrier (1 1)   (1 1)   (1 1))))    ; MB, TRAPB ...: their wait is the memory system's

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
          ((or (is "SLL" "SRL" "SRA" "ZAP" "ZAPNOT" "SEXTB" "SEXTW") (pre "EXT" "INS" "MSK")) :shift)
          ((is "LDA" "LDAH") :ialu)
          ((pre "LD") :load)
          ((pre "ST") :store)
          ((is "JMP" "JSR" "RET" "JCR") :jump)
          ((is "CALL_PAL") :pal)
          ((or (is "BR" "BSR") (pre "B" "FB")) :branch)
          ((is "MB" "WMB" "TRAPB" "EXCB" "FETCH" "FETCH_M" "ECB" "WH64" "WH64EN") :barrier)
          ((or (pre "ADD" "SUB" "MUL" "CMPT" "CMPG" "CVT" "CPYS" "FCMOV") (is "MT_FPCR" "MF_FPCR"))
           ;; an FP family; the integer ADDx/SUBx are :ialu
           (if (pre "ADDQ" "ADDL" "SUBQ" "SUBL") :ialu :fpop))
          (t :ialu)))))

  (defun alpha-insn-timing (m name)
    "-> the latency and the repeat rate of NAME on model M (a keyword), and
     its class; nil when M has no NAME"
    (when (alpha-encoding-entry name m)
      (let* ((class (alpha-insn-class name))
             (row (rest (assoc class *alpha-latency*)))
             (fig (nth (model-prop (alpha-model-isa m) :implver) row)))
        (unless fig
          (error "alpha: no timing for ~S (class ~S) on ~S (lat.lisp)" name class m))
        (values (first fig) (second fig) class))))

  (defun alpha-insn-cycles (m name)
    "-> the latency in cycles of NAME on model M and its class; nil when M has no NAME"
    (multiple-value-bind (lat rtp class) (alpha-insn-timing m name)
      (declare (ignore rtp))
      (and lat (values lat class)))))

;; the cycle counter's count of instruction NAME on model M (header)
(defmacro count-cycles (m name)
  (let ((n (nth-value 1 (alpha-insn-timing m name))))
    `(set-reg pcc (dpb (wrap 32 (+ (reg pcc) ,n)) (byte 32 0) (reg pcc)))))
