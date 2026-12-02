;;;; decode.lisp - the GCN decoder, from the formats' encodings and the opcodes (load after gen/).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.gcn)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun gcn-formats-by-encoding ()
    "the formats, the widest ENCODING first (SOPK's 4 bits before SOP2's 2: a word matches the most
     specific)"
    (stable-sort (copy-list (gcn-format-list)) #'> :key (lambda (f) (second (gcnf-encoding f))))))

(defmacro define-gcn-decoder ()
  (let ((fmts (gcn-formats-by-encoding)))
    `(progn
       (defun gcn-format-of (lo)
         "the index of the format of the instruction whose first dword is LO, or -1"
         (declare (type u32 lo))
         (cond ,@(mapcar (lambda (f)
                           (destructuring-bind (pos w v) (gcnf-encoding f)
                             `((= (ldb (byte ,w ,pos) lo) ,v) ,(gcnf-index f))))
                         fmts)
               (t -1)))
       (defun gcn-insn-size (lo)
         (declare (type u32 lo))
         (case (gcn-format-of lo)
           ,@(mapcar (lambda (f) `(,(gcnf-index f) ,(floor (gcnf-width f) 32))) fmts)
           (otherwise 1)))
       (defun gcn-decode (lo hi)
         (declare (type u32 lo hi) (ignorable hi))
         (let ((w (logior lo (ash hi 32))))
           (declare (type u64 w))
           (case (gcn-format-of lo)
             ,@(mapcar
                (lambda (f)
                  (let ((op (assoc "OP" (gcnf-fields f) :key #'symbol-name :test #'string=))
                        ;; the formats of the same ENCODING (VOP3a and VOP3b) share one opcode space
                        (ops (remove-if-not (lambda (o)
                                              (equal (gcnf-encoding (find-gcn-format (gcno-format o))) (gcnf-encoding f)))
                                            (gcn-op-list))))
                    `(,(gcnf-index f)
                      (case ,(if op `(ldb (byte ,(third op) ,(second op)) w) 0)
                        ,@(mapcar (lambda (o) `(,(gcno-opcode o) ,(gcno-index o)))
                                  (remove-duplicates ops :key #'gcno-opcode :from-end t))
                        (otherwise -1)))))
                fmts)
             (otherwise -1))))
       ;; the format's name and the opcode's index (gcno-index: the n-th defgcnop of enc.lisp): a name
       ;; per opcode, 1182 strings, is more than ctil's lowering of the PS4 machine takes (README.md)
       (defun gcn-say-op (index)
         (declare (type (signed-byte 32) index))
         (cond
           ,@(mapcar (lambda (f)
                       (let ((ops (remove-if-not (lambda (o) (string= (symbol-name (gcno-format o)) (symbol-name (gcnf-name f))))
                                                 (gcn-op-list))))
                         `((and (>= index ,(if ops (reduce #'min ops :key #'gcno-index) 0))
                                (<= index ,(if ops (reduce #'max ops :key #'gcno-index) -1)))
                           (host-write-string ,(string-downcase (symbol-name (gcnf-name f))))
                           (host-write-string ":")
                           (host-write-udec index))))
                     (gcn-format-list))
           (t (host-write-string "?")))
         nil))))

(declaim (notinline gcn-say-op))
(define-gcn-decoder)
