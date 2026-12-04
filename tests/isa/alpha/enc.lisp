;;;; enc.lisp - Alpha decoding against the binutils table and against words binutils' assembler wrote.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each model: (1) each table entry (gen/opcodes.lisp, from binutils'
;;;; alpha-opc.c [BINUTILS]) is an instruction of the model's ISA with the
;;;; same encoding, and its match word, with its fields all 0 and all 1,
;;;; decodes to it; (2) the words below, which binutils' gas assembled and
;;;; its objdump printed in binutils' own testsuites, decode to the named
;;;; instruction, and alpha-assemble gives the same word for the same
;;;; operands.
;;;;
;;;; The cross-check: no llvm-mc with an Alpha target and no Alpha objdump
;;;; is on the build host (llvm dropped its Alpha target around 3.1 *(unverified)*), so the
;;;; words are those of binutils 2.44's testsuite, written by a real gas:
;;;; ld/testsuite/ld-alpha/tlsbin.dd and tlspic.dd (objdump -d of linked
;;;; programs) and gas/testsuite/gas/alpha/unop.d. The registers by their
;;;; objdump names: v0 0, t0 1, t1 2, s0 9, a0 16, ra 26, t12 27, gp 29,
;;;; sp 30.

(in-package :isa.alpha)

(defun decoded-name (m w)
  (let ((k (funcall (mfn m "DECODE") w)))
    (if (< k 0) nil (insn-name (nth k (isa-insn-list (alpha-model-isa m)))))))

(defun fields-mask (i)
  (let ((v 0))
    (loop for (nil pos width) in (insn-fields i) do (setq v (dpb -1 (byte width pos) v)))
    v))

(defparameter *binutils-words*
  ;; (word form what binutils printed)
  '((#x42000400 (addq 16 0 0) "tlsbin.dd: addq a0,v0,v0")
    (#x43c2141e (addq.i 30 #x10 30) "tlsbin.dd: addq sp,0x10,sp")
    (#x40290401 (addq 1 9 1) "tlsbin.dd: addq t0,s0,t0")
    (#x40490402 (addq 2 9 2) "tlspic.dd: addq t1,s0,t1")
    (#x43c2153e (subq.i 30 #x10 30) "tlsbin.dd: subq sp,0x10,sp")
    (#x47e00409 (or 31 0 9) "tlsbin.dd: mov v0,s0")
    (#x6b5b4000 (jsr 26 27 0) "tlsbin.dd: jsr ra,(t12)")
    (#x6bfa8001 (ret 31 26 1) "tlsbin.dd: ret")
    (#x221d8040 (lda 16 29 -32704) "tlspic.dd: lda a0,-32704(gp)")
    (#x221f0010 (lda 16 31 16) "tlsbin.dd: lda a0,16")
    (#x20290096 (lda 1 9 150) "tlsbin.dd: lda t0,150(s0)")
    (#x23bd82a8 (lda 29 29 -32088) "tlsbin.dd: lda gp,-32088(gp)")
    (#x27ba0002 (ldah 29 26 2) "tlsbin.dd: ldah gp,2(ra)")
    (#x24290000 (ldah 1 9 0) "tlsbin.dd: ldah t0,0(s0)")
    (#xa61d8008 (ldq 16 29 -32760) "tlsbin.dd: ldq a0,-32760(gp)")
    (#xa75e0000 (ldq 26 30 0) "tlsbin.dd: ldq ra,0(sp)")
    (#xb75e0000 (stq 26 30 0) "tlsbin.dd: stq ra,0(sp)")
    (#xb53e0008 (stq 9 30 8) "tlspic.dd: stq s0,8(sp)")
    (#x0000009e (call_pal #x9e) "tlsbin.dd: rduniq")
    (#x2ffe0000 (ldq_u 31 30 0) "unop.d: unop")
    (#x2fe00000 (ldq_u 31 0 0) "unop.d: ldq_u $31,0($0)")
    (#x2fff0000 (ldq_u 31 31 0) "unop.d: ldq_u $31,0($31)")))

(defun enc-model (m)
  (let* ((isa (alpha-model-isa m)) (bad 0) (n 0) (words 0))
    (flet ((fail (fmt &rest args)
             (incf bad) (format t "~(~A~): ~?~%" m fmt args)))
      ;; (1) the table
      (dolist (e (alpha-encodings m))
        (let ((i (find (first e) (isa-insn-list isa) :key #'insn-name)))
          (incf n)
          (cond ((null i) (fail "~(~A~) not in the ISA" (first e)))
                ((not (equal (insn-encoding i) (second e)))
                 (fail "~(~A~) encoding ~S, the table ~S" (first e) (insn-encoding i) (second e)))
                (t (dolist (w (list (insn-match i) (logior (insn-match i) (fields-mask i))))
                     (unless (eq (decoded-name m w) (first e))
                       (fail "~8,'0X decodes to ~(~A~), not ~(~A~)" w (decoded-name m w) (first e))))))))
      ;; (2) binutils' words
      (loop for (w form what) in *binutils-words*
            do (incf words)
               (unless (eq (decoded-name m w) (first form))
                 (fail "~A: ~8,'0X decodes to ~(~A~)" what w (decoded-name m w)))
               (let ((a (first (alpha-assemble m (list form) 0))))
                 (unless (= a w)
                   (fail "~A: alpha-assemble gives ~8,'0X, binutils ~8,'0X" what a w))))
      (format t "~(~5A~) ~D encodings, ~D binutils words, ~D wrong~%" m n words bad)
      (incf *checks* (+ n words))
      (incf *fails* bad))))

(dolist (m (alpha-models)) (enc-model m))
(summary)
