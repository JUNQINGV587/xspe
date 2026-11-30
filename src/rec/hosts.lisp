;;;; hosts.lisp - the code cache, as host interfaces.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Recompiled code lives in an executable region the platform provides
;;;; (unix resolute: mmapped, written while read-write and then made
;;;; read-execute, so no page is writable and executable at once).
;;;;
;;;;   (host-code-reset)            forget every block
;;;;   (host-code-commit buf len)   copy LEN bytes of BUF into the region ->
;;;;                                their offset (16-byte aligned), or
;;;;                                +code-full+ when the region is full
;;;;   (host-code-run entry cpu)    call the code at offset ENTRY as
;;;;                                uint32_t (*)(ppu *cpu, uint8_t *mem)
;;;;                                -> the number of guest instructions run
;;;;
;;;; The references below run no machine code: a Lisp cannot. The reference
;;;; of HOST-CODE-RUN interprets the guest instructions the block was made
;;;; from, with the block's exit rules (run.lisp), which is exactly what the
;;;; code must do. So ECL and ctil --eval agree with the compiled program,
;;;; whose blocks are real x86-64.

(in-package :lps3.rec)

(defconstant +code-size+ (* 64 1024 1024))
(defconstant +code-full+ #xFFFFFFFF)
(defconstant +code-block-max+ 16384)

(defvar *ref-code-used* 0 "reference only: bytes of the region in use")

(defhost host-code-reset () nil
  (setq *ref-code-used* 0)
  nil)

(defhost host-code-commit ((buf (simple-array (unsigned-byte 8) (16384))) (len u32)) u32
  (declare (ignore buf))
  (let ((at *ref-code-used*))
    (if (> (+ at len) +code-size+)
        +code-full+
        (progn (setq *ref-code-used* (* 16 (ceiling (+ at len) 16)))
               at))))

(defhost host-code-run ((entry u32) (cpu ppu)) u32
  (rec-reference-run entry cpu))
