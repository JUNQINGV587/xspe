;;;; optab.lisp - the JVM's opcode table: every opcode once, its length and its stack effect, printed.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; At compile time: 202 standard opcodes ([JVMS21] 6.2: the opcodes 0 to
;;;; 201, wide among them) and 3 reserved ones, each once; the twelve wide
;;;; forms ([JVMS21] 6.5.wide) of opcodes that exist. Then one line per row:
;;;; the opcode (wide forms as C4xx), the mnemonic, the length in bytes (1
;;;; for the switches) and the change of the stack's depth in slots ("var"
;;;; where the constant pool or the frame decides it). The mnemonics and
;;;; opcodes were compared with [JVMS21] chapter 7 (src/isa/jvm/optab.lisp).

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (let* ((std (remove-if #'jvm-op-wide (jvm-optab)))
         (codes (mapcar #'jvm-op-opcode std)))
    (unless (= (+ 1 (length std)) 202)
      (error "~D standard opcodes and wide, not 202" (+ 1 (length std))))
    (unless (equal (sort (cons #xc4 (copy-list codes)) #'<) (loop for i from 0 to 201 collect i))
      (error "the standard opcodes are not 0 .. 201"))
    (dolist (r (jvm-reserved-opcodes))
      (when (member (first r) codes) (error "~S is reserved" r)))
    (dolist (w (jvm-wide-optab))
      (unless (find (jvm-op-opcode w) std :key #'jvm-op-opcode)
        (error "wide ~S of no opcode" (jvm-op-mnemonic w))))))

(defmacro print-optab ()
  `(progn
     ,@(loop for o in (jvm-optab)
             collect `(host-write-string
                       ,(format nil "~:[~2,'0X~;C4~2,'0X~] ~(~A~) ~D ~A~%"
                                (jvm-op-wide o) (jvm-op-opcode o) (jvm-op-name o) (jvm-op-length o)
                                (let ((e (jvm-stack-effect o))) (if e (format nil "~@D" e) "var")))))
     (host-write-string ,(format nil "~D rows, ~D reserved~%" (length (jvm-optab)) (length (jvm-reserved-opcodes))))))

(define-entry main "main" ()
  (print-optab))

#-ctil (main)
