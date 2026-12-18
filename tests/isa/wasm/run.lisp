;;;; run.lisp - runs the entry of a wasm module test under ctil --eval.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The lowered program calls MAIN as its entry; ECL runs the file's own #-ctil (main), so not here again.
(in-package :sys.wasm)
#+ctil (main)
