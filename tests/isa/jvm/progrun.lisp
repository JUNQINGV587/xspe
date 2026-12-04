;;;; progrun.lisp - run prog.lisp's main under ctil --eval (the lowered program has its own entry).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; prog.lisp runs #-ctil (main), so not here again.
(in-package :sys.jvm)
#+ctil (main)
