;; rec_bench_differ: a program that says DIFFER, as bench.lisp does when a loop recompiled ends in
;; another state than interpreted, for bench.cmake (the target rec_bench) to fail on
(in-package :core)

(define-entry main "main" ()
  (host-write-string "alu: 1 iterations, interpreted 1, recompiled 1 DIFFER")
  (host-newline))
