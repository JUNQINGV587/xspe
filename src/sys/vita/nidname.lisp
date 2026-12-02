;;;; nidname.lisp - the NID table at run time: a function's name by its NID.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Made at transpile time from *VNID-DECLS* (nidtab.lisp, <build>/gen/vitanid.lisp): a CASE on
;;;; the NID, no table at run time.

(in-package :sys.vita)

(defmacro define-vnid-functions ()
  (let ((decls (sort (copy-list *vnid-decls*) #'< :key #'first)))
    `(progn
       (defun vnid-say-name (nid)
         "write the name of the function NID, or its number in hex when the table has none"
         (declare (type u32 nid))
         (case nid
           ,@(mapcar (lambda (d) `(,(first d) (host-write-string ,(second d)))) decls)
           (t (host-write-string "NID ") (host-write-hex nid 8)))
         nil)
       (defun vnid-known-p (nid)
         "1 when the table names NID"
         (declare (type u32 nid))
         (case nid (,(or (mapcar #'first decls) '(-1)) 1) (t 0))))))

(define-vnid-functions)
