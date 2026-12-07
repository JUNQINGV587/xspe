;;;; words.lisp - one word of every instruction on the model's generation, for Mesa's ir3-disasm (disasm.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A leaf's fixed bits and asserts, each field of a sub-encoding's type the word of that type's first
;;;; leaf (the same way down), each field of an enum type the enum's first value, the rest 0. One line
;;;; per instruction, the word in hex, high dword first, as ir3-disasm -x takes it; a word two leaves
;;;; match (README.md, "Errata") is left out.

(in-package :isa.adreno)

(defun canonical-word (leaf depth)
  (let ((w (logior (ir3-leaf-prop leaf :match) (ir3-assert-bits leaf))))
    (dolist (f (ir3-leaf-fields leaf) w)
      (let* ((type (fourth f)) (width (1+ (- (third f) (second f))))
             (enum (cdr (assoc type *ir3-enums* :test #'string=)))
             (v (cond ((and (< depth 4) (ir3-type-exists-p type)) (canonical-word (first (ir3-type-leaves type)) (1+ depth)))
                      (enum (first (first enum)))
                      (t 0))))
        (setq w (dpb (ldb (byte width 0) v) (byte width (second f)) w))))))

(dolist (leaf (ir3-leaves))
  (let ((w (canonical-word leaf 0)))
    (when (>= (ir3-decode (ldb (byte 32 0) w) (ldb (byte 32 32) w)) 0)
      (format t "~16,'0X~%" w))))
