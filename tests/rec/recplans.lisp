;;;; recplans.lisp - the plans src/isel/recplans.lisp keeps, which the recompiler's call takes as they are.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;; Loaded after src/isel/recplans.lisp, where the recompiler would load: each pair of the build
;; among *REC-PLANS* holds its plans in its variable, and its function (DEFINE-REC-GUEST's :plans)
;; gives that same list, EQ: a search, or a read of the search cache, would give another.
(in-package :isel)

(loop for (var fn) in *rec-plans*
      when (fboundp fn)
        do (let ((kept (symbol-value var)))
             (unless (consp kept)
               (error "~S holds ~S after src/isel/recplans.lisp, not the pair's plans" var kept))
             (let ((given (funcall fn)))
               (unless (eq given kept)
                 (error "(~S) gives ~D plans, not the ~D that ~S keeps: the recompiler's call got them anew"
                        fn (length given) (length kept) var)))
             (format t "~A: kept, and (~A) gives them~%"
                     (string-downcase (symbol-name var)) (string-downcase (symbol-name fn)))))
