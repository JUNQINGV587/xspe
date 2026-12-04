;;;; enc.lisp - SuperH decoding against the binutils table: every encoding of every model, every 16-bit word, and hand-checked words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each model: (1) each table entry (gen/opcodes.lisp, from binutils'
;;;; sh-opc.h [BINUTILS]) is an instruction of the model's ISA with the
;;;; same encoding, and its match word, with its fields all 0 and all 1,
;;;; decodes to it; (2) each of the 65536 words decodes to an instruction
;;;; whose mask and match it fits, or to none (-1) when no entry of the
;;;; table fits it; (3) words worked by hand from the manuals' instruction
;;;; codes [SH1SH2PM] [SH4SM] decode to the named instruction; (4) the
;;;; host role's encoders (enc.lisp) give each entry's word. No SuperH
;;;; assembler is on the build host: the table is binutils' own, so the
;;;; check is that the decoder reads the table as binutils does.

(in-package :isa.sh)

(defun decoder-of (m) (mfn m "DECODE"))

(defun decoded-name (m w)
  (let ((k (funcall (decoder-of m) w)))
    (if (< k 0) nil (insn-name (nth k (isa-insn-list (sh-model-isa m)))))))

(defun fields-mask (i)
  (let ((v 0))
    (loop for (nil pos width) in (insn-fields i) do (setq v (dpb -1 (byte width pos) v)))
    v))

(defparameter *hand-words*
  ;; (word name): each in the manuals' instruction code tables
  '((#x321C add.m.n) (#x7F04 add.i.n) (#xE001 mov.i.n) (#x000B rts) (#x0009 nop)
    (#x002B rte) (#xA000 bra.d) (#xB7FE bsr.d) (#x8901 bt.d) (#x8BFE bf.d)
    (#x410B jsr.atn) (#x422B jmp.atn) (#x6212 mov.l.atm.n) (#x2122 mov.l.m.atn)
    (#x4F22 sts.l.pr.pdn) (#x4F26 lds.l.pin.pr) (#xC320 trapa.i) (#x1123 mov.l.m.dispn)
    (#x5123 mov.l.dispm.n) (#xD105 mov.l.disppc.n) (#xC705 mova.disppc.r0)
    (#x0018 sett) (#x0008 clrt) (#x0019 div0u) (#x3214 div1.m.n) (#x2217 div0s.m.n)
    (#x401B tas.b.atn) (#x0029 movt.n) (#x6219 swap.w.m.n) (#x221D xtrct.m.n)
    (#x4024 rotcl.n) (#x4021 shar.n) (#x400E ldc.n.sr) (#x0002 stc.sr.n)
    (#x001B sleep) (#x0028 clrmac) (#x420F mac.w.pim.pin)
    ;; SH-2 and up
    (#x4010 dt.n) (#x0123 braf.n) (#x0103 bsrf.n) (#x8D02 bt.s.d) (#x8F02 bf.s.d)
    (#x0127 mul.l.m.n) (#x312D dmuls.l.m.n) (#x3125 dmulu.l.m.n) (#x012F mac.l.pim.pin)
    ;; SH-3 and up
    (#x0048 clrs) (#x0058 sets) (#x0038 ldtlb) (#x412C shad.m.n) (#x412D shld.m.n)
    (#x0183 pref.atn) (#x41BE ldc.n.bank) (#x0182 stc.bank.n) (#x413E ldc.n.ssr)
    ;; SH-4
    (#xF210 fadd.frm.frn) (#xF218 fmov.s.atm.frn) (#xF1ED fipr.fvm.fvn)
    (#xF1FD ftrv.xmtrx.fvn) (#xF2FD fsca.fpul.drn) (#xF57D fsrra.frn)
    (#x00C3 movca.l.r0.atn) (#x0093 ocbi.atn) (#x013A stc.sgr.n) (#xFBFD frchg)
    (#xF3FD fschg)))

(defun enc-model (m)
  (let* ((isa (sh-model-isa m)) (bad 0) (n 0) (words 0) (none 0) (hand 0))
    (flet ((fail (fmt &rest args)
             (incf bad) (format t "~(~A~): ~?~%" m fmt args)))
      ;; (1) the table
      (dolist (e (sh-encodings m))
        (let ((i (find (first e) (isa-insn-list isa) :key #'insn-name)))
          (incf n)
          (cond ((null i) (fail "~(~A~) not in the ISA" (first e)))
                ((not (equal (insn-encoding i) (second e)))
                 (fail "~(~A~) encoding ~S, the table ~S" (first e) (insn-encoding i) (second e)))
                (t (dolist (w (list (insn-match i) (logior (insn-match i) (fields-mask i))))
                     (unless (eq (decoded-name m w) (first e))
                       (fail "~4,'0X decodes to ~(~A~), not ~(~A~)" w (decoded-name m w) (first e))))
                   ;; the host role's encoder (enc.lisp) with every field all ones
                   (let ((w (apply (symbol-function (sh-encoder-name (first e)))
                                   (mapcar (lambda (f) (1- (ash 1 (third f)))) (insn-fields i)))))
                     (unless (= w (logior (insn-match i) (fields-mask i)))
                       (fail "sh-enc/~(~A~) gives ~4,'0X" (first e) w)))))))
      ;; (2) every word
      (dotimes (w 65536)
        (let ((k (funcall (decoder-of m) w)))
          (if (>= k 0)
              (let ((i (nth k (isa-insn-list isa))))
                (incf words)
                (unless (= (logand w (insn-mask i)) (insn-match i))
                  (fail "~4,'0X decodes to ~(~A~), which does not fit" w (insn-name i))))
              (progn
                (incf none)
                (dolist (i (isa-insn-list isa))
                  (when (= (logand w (insn-mask i)) (insn-match i))
                    (fail "~4,'0X decodes to none, ~(~A~) fits" w (insn-name i))))))))
      ;; (3) the hand-checked words of the instructions the model has
      (loop for (w name) in *hand-words*
            when (sh-encoding-entry name m)
              do (incf hand)
                 (unless (eq (decoded-name m w) name)
                   (fail "hand ~4,'0X decodes to ~(~A~), not ~(~A~)" w (decoded-name m w) name)))
      (format t "~(~A~): ~D encodings, ~D words decode, ~D illegal, ~D hand words, ~D wrong~%"
              m n words none hand bad))))

(dolist (m (sh-models)) (enc-model m))

;; the cycle facts of the host role (cost.lisp): a few per model
(dolist (m (sh-models))
  (format t "~(~A~) cycles:~{ ~(~A~) ~@[~D~]~@[~S~]~}~%" m
          (loop for name in '(add.m.n bt.d bra.d mac.w.pim.pin rte trapa.i tas.b.atn shad.m.n)
                append (multiple-value-bind (c x) (sh-insn-cycles m name) (list name c x)))))
