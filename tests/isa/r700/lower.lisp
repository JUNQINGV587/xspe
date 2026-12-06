;;;; lower.lisp - the R700 decoders lowered to C: r700-cf-op, r700-alu-op, r700-fetch-op, r700-say-op.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Second doublewords of CF and ALU instructions and first doublewords of fetches, each with its opcode
;;;; field set as [R700ISA] 10 places it, the other fields some value; evaluated and lowered, the same names.

(in-package :isa.r700)

(defparameter *cf* (coerce (list (logior (ash 1 23) #x8000001F)      ; CF_INST_TEX, barrier, pop count 7
                                 (logior (ash 8 26) #x00FC0000)      ; CF_INST_ALU, count 63
                                 (logior (ash 13 26) #x80000000)     ; CF_INST_ALU_CONTINUE, barrier
                                 (logior (ash 40 23) #x00200000)     ; CF_INST_EXPORT_DONE, end of program
                                 (logior (ash 20 23) 0))             ; CF_INST_RETURN
                           '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (5)) *cf*))
(defparameter *alu* (coerce (list (logior (ash 0 7) #x10)            ; OP2_INST_ADD, write mask
                                  (logior (ash 16 13) #x00200000)    ; OP3_INST_MULADD, dst gpr 1
                                  (logior (ash 126 7) 0))            ; the last OP2 opcode
                            '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (3)) *alu*))

(define-entry main "main" ()
  (dotimes (i (length *cf*))
    (r700-say-op (r700-cf-op (aref *cf* i)))
    (host-newline))
  (dotimes (i (length *alu*))
    (r700-say-op (r700-alu-op (aref *alu* i)))
    (host-newline))
  (r700-say-op (r700-fetch-op 16 0))                    ; TEX_INST 16, a texture clause
  (host-newline)
  (r700-say-op (r700-fetch-op (logior 2 (ash 5 8)) 1))  ; VTX_INST_MEM, MEM_OP 5
  (host-newline)
  0)
