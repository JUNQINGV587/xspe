;;;; optab.lisp - AVM2 opcode table verification and dump.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (let ((codes (mapcar #'avm2-op-opcode (avm2-optab))))
    (unless (= (length codes) (length (remove-duplicates codes)))
      (error "duplicate opcode in *avm2-optab*"))))

(defmacro print-optab ()
  `(progn
     ,@(loop for r in (avm2-optab)
             collect `(host-write-string
                        ,(format nil "~2,'0X ~(~A~) ~(~A~)~%"
                                 (avm2-op-opcode r) (avm2-op-mnemonic r) (avm2-op-ops r))))
     (host-write-string ,(format nil "~D rows~%" (length (avm2-optab))))))

(define-entry main "main" ()
  (print-optab))

#-ctil (main)
