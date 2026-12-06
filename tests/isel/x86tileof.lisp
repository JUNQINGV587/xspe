;;;; x86tileof.lisp - X86-TILE-OF by a table per tile list, against the search of the lists it replaces.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; X86-TILE-OF finds an operation's tile in X86-SCALAR-TILES, then in X86-TILES, through a table per
;;;; list (each operation's first tile), made when it meets a list it has no table of: the tile a search
;;;; of those lists finds, for every operation, as a copy (EQUAL, not the same object) too; NIL for an
;;;; operation no tile has; the same table while the list is the same, a new one for a list made again;
;;;; the first of two tiles with one operation.
(in-package :isel)
(defun search-tile (op)
  (or (find op (x86-scalar-tiles) :key (lambda (x) (getf x :op)) :test #'equal)
      (find op (x86-tiles) :key (lambda (x) (getf x :op)) :test #'equal)))
(let* ((*x86-plan-tiles* nil)
       (ops (remove-duplicates (mapcar (lambda (tl) (getf tl :op)) (append (x86-scalar-tiles) (x86-tiles)))
                               :test #'equal)))
  (format t "~D operations; the tile the search finds, found for a copy of each: ~D~%"
          (length ops) (count-if (lambda (op) (eq (x86-tile-of (copy-tree op)) (search-tile op))) ops))
  (format t "an operation no tile has: ~S~%" (x86-tile-of '(:out no-such-form)))
  (let ((a (cdr *x86-tiles-by-op*)))
    (x86-tile-of '(:out no-such-form))
    (format t "the same list again, the same table: ~:[no~;yes~]~%" (eq a (cdr *x86-tiles-by-op*))))
  ;; an operation of the vector tiles alone (the scalar list's table answers before X86-TILES's)
  (let* ((scalar (let ((h (make-hash-table :test 'equal)))
                   (dolist (tl (x86-scalar-tiles) h) (setf (gethash (getf tl :op) h) t))))
         (vop (getf (find-if (lambda (tl) (not (gethash (getf tl :op) scalar))) (x86-tiles)) :op))
         (old (cdr *x86-tiles-by-op*))
         (*x86-tiles* (append (x86-tiles) (list (list :op vop :body 'second-of-its-operation)))))
    (format t "a list made again with a second tile of one operation: a new table: ~:[no~;yes~], the first tile found: ~:[no~;yes~]~%"
            (progn (x86-tile-of vop) (not (eq old (cdr *x86-tiles-by-op*))))
            (eq (x86-tile-of vop) (search-tile vop)))))
