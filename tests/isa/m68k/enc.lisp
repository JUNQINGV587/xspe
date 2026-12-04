;;;; enc.lisp - 680x0 decoding against the GNU assembler: each instruction of tests/isa/m68k/enc decoded by every model that has it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The cases (enccases.cmake): GNU as (binutils, -m68000 ... -mcpu32)
;;;; assembled each line of enc/GROUP.s, objdump disassembled it. Each
;;;; case's words are decoded by the decoder of each model of its group
;;;; (below); the instruction found must have objdump's mnemonic (the
;;;; name's part before the first dot). The names that binutils' table
;;;; gives one way and objdump prints another are listed (*aliases*).
;;;; Then the host role's encoders (enc.lisp): each case's fields, as the
;;;; decoder of its group's first model reads them, given to
;;;; m68k-enc/NAME must give GNU as's opcode words back.

(in-package :isa.m68k)

(defparameter *groups*
  '(("base" :m68000 :m68008 :m68010 :m68ec020 :m68020 :m68ec030 :m68030 :m68ec040 :m68lc040 :m68040
     :m68ec060 :m68lc060 :m68060 :cpu32 :scc68070)
    ("m68010" :m68010 :m68ec020 :m68020 :m68ec030 :m68030 :m68ec040 :m68lc040 :m68040
     :m68ec060 :m68lc060 :m68060 :cpu32)
    ("m68020" :m68ec020 :m68020 :m68ec030 :m68030 :m68ec040 :m68lc040 :m68040 :m68ec060 :m68lc060 :m68060)
    ("m68040" :m68ec040 :m68lc040 :m68040 :m68ec060 :m68lc060 :m68060)
    ("m68060" :m68ec060 :m68lc060 :m68060)
    ("cpu32" :cpu32))
  "the models that decode each group's instructions")

;; the models that do not have some instructions of their group
(defparameter *only*
  '(("callm" :m68ec020 :m68020) ("rtm" :m68ec020 :m68020)
    ;; the 68060 has no CAAR, MSP, ISP and MMUSR, but MOVEC decodes alike
    ))

;; objdump's mnemonic -> the table's (the 32-bit DIVx.L with a remainder register)
(defparameter *aliases* '(("divsll" . "divsl") ("divull" . "divul")))

(defun decoded-name (m w0 w1)
  (let* ((isa (m68k-model-isa m))
         (idx (funcall (mfn m "DECODE") (logior (ash w0 16) w1))))
    (if (< idx 0)
        "-"
        (let ((i (find idx (isa-insn-list isa) :key #'insn-index)))
          (string-downcase (symbol-name (insn-name i)))))))

(defun check-cases ()
  (let ((n 0))
    (dolist (c (reverse *cases*))
      (destructuring-bind (group mn text words) c
        (let* ((want-mn (or (cdr (assoc mn *aliases* :test #'string=)) mn))
               (models (or (cdr (assoc mn *only* :test #'string=))
                           (cdr (assoc group *groups* :test #'string=))))
               (bad nil))
          (dolist (m models)
            (let* ((name (decoded-name m (first words) (or (second words) 0)))
                   (got (subseq name 0 (or (position #\. name) (length name)))))
              (incf n)
              (unless (string= got want-mn) (push (format nil "~(~A~)=~A" m name) bad))))
          (incf *checks*)
          (format t "~6A ~40A ~{~4,'0X~^ ~}~:[~;  WRONG: ~{~A~^ ~}~]~%" group text words bad (reverse bad))
          (when bad (incf *fails*)))))
    (format t "~D decodes~%" n)))

(defun check-encoders ()
  (let ((n 0) (bad 0))
    (dolist (c (reverse *cases*))
      (destructuring-bind (group mn text words) c
        (declare (ignore mn))
        (let* ((m (second (assoc group *groups* :test #'string=)))
               (w (logior (ash (first words) 16) (or (second words) 0)))
               (idx (funcall (mfn m "DECODE") w))
               (i (find idx (isa-insn-list (m68k-model-isa m)) :key #'insn-index))
               (args (mapcar (lambda (f) (ldb (byte (third f) (second f)) w)) (insn-fields i)))
               (got (apply (m68k-encoder-name (insn-name i)) args))
               (nw (m68k-insn-words (insn-name i)))
               (want (if (= nw 2) w (logand w #xFFFF0000))))
          (incf n)
          (unless (= (if (= nw 2) got (logand got #xFFFF0000)) want)
            (incf bad)
            (format t "encoder ~(~A~) for ~A: ~8,'0X, as: ~8,'0X  WRONG~%" (insn-name i) text got want)))))
    (incf *checks*)
    (when (> bad 0) (incf *fails*))
    (format t "~D encodings re-encoded, ~D wrong~%" n bad)))

(check-cases)
(check-encoders)
(summary)
