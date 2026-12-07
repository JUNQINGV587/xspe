;;;; optab.lisp - AVM1 opcode table verification and dump.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm1)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (let ((codes (mapcar #'avm1-op-opcode (avm1-optab))))
    (unless (= (length codes) (length (remove-duplicates codes)))
      (error "duplicate opcode in *avm1-optab*"))))

(defmacro print-optab ()
  `(progn
     ,@(loop for r in (avm1-optab)
             collect `(host-write-string
                        ,(format nil "~2,'0X ~(~A~) v~D~%"
                                 (avm1-op-opcode r) (avm1-op-mnemonic r) (avm1-op-version r))))
     (host-write-string ,(format nil "~D rows~%" (length (avm1-optab))))))

(define-entry main "main" ()
  (print-optab))

#-ctil (main)
