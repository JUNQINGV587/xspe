;;;; run.lisp - runs the entry of a 6502 test under ctil --eval.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The lowered program calls MAIN as its entry; ECL runs the file's own
;;;; #-ctil (main), so not here again.
(in-package :isa.m6502)
#+ctil (main)
