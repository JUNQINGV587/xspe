;; a kit that loads an engine's file (src/isel/egcore.lisp, as every kit that loads isel does) lowers its own
;; entries alone: none of the engine's (lower_engine_apart)

(in-package :core)

(define-entry main "main" ()
  (host-write-string "a kit")
  (host-newline)
  0)
