;;;; encrefusel.lisp - x86-emit lowered to C, given a register its form cannot encode: the C says it as the Lisp
;;;; does (encrefuse.lisp) and the run stops (encrefuse.cmake checks both).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.x86)

(defvar *code* (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (32)) *code*))
(declaim (type u8 *reg*))
(defvar *reg* 17)

(define-entry main "main" ()
  (host-write-string "vpaddd xmm25, xmm18, xmm19 (EVEX): ")
  (host-write-udec (x86-emit *code* 0 (x86-form-index vpaddd.xmm.xmm.xmm/m128~2) 25 19 18 0))
  (host-write-string " bytes")
  (host-newline)
  (x86-emit *code* 0 (x86-form-index vpcmpeqd.xmm.xmm.xmm/m128) *reg* 1 2 0)
  (host-write-string "NOT STOPPED")
  (host-newline))

#-ctil (main)
