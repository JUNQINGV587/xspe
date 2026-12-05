;;;; wait.lisp - the waits (src/core/wait.lisp): where a wait starts, and how it spends its time
;; SPDX-License-Identifier: GPL-3.0-or-later
;; The clock is a test host function (lower/wait.c) that says each time it is
;; read; the work moves it 1000 us on. A weak WAIT-FOR of 500 us after that
;; work starts before it (ctil reads the clock at the head of the body), so
;; its deadline has passed when it is reached and nothing is waited; a strong
;; one, or a weak one after a form that reads the clock or calls a host
;; function no LOCK-FREE-HOSTS lists, starts where it is written (and waits
;; 500 us of real time). Then WAIT-PLAN's choices, priced by hand: the turns
;; of Zen 4's rows at 5240 MHz (pause loop 23 ns, mwaitx loop 220 ns, 46
;; thousandths of it busy) and a sleep 8 us late.
(in-package :core)

(defhost host-wt-clock () (unsigned-byte 64) 0)
(defhost host-wt-work () nil nil)
(defhost host-wt-other () nil nil)
(lock-free-hosts host-wt-work)

(defwait wt-weak :clock host-wt-clock :strength :weak)
(defwait wt-strong :clock host-wt-clock :strength :strong)

(defun wt-pure (n)
  "work the walk goes into: a host call LOCK-FREE-HOSTS lists"
  (declare (type (unsigned-byte 32) n))
  (when (> n 0) (host-wt-work))
  nil)

(defun wt-weak-after-work ()
  (wt-pure 1)
  (wait-for (wt-weak) 500)
  nil)

(defun wt-strong-after-work ()
  (wt-pure 1)
  (wait-for (wt-strong) 500)
  nil)

(defun wt-weak-after-clock ()
  (host-wt-clock)
  (host-wt-work)
  (wait-for (wt-weak) 500)
  nil)

(defun wt-weak-after-other ()
  (host-wt-other)
  (host-wt-work)
  (wait-for (wt-weak) 500)
  nil)

(defun wt-say-way (ns weight way)
  (declare (type (unsigned-byte 64) ns weight way))
  (host-write-string "wait ") (host-write-udec ns) (host-write-string " ns, late weight ") (host-write-udec weight)
  (host-write-string ": way ") (host-write-udec way) (host-newline))

(define-entry main "main" ()
  (host-write-string "a weak wait after work:") (host-newline)
  (wt-weak-after-work)
  (host-write-string "a strong wait after work:") (host-newline)
  (wt-strong-after-work)
  (host-write-string "a weak wait after a read of its clock:") (host-newline)
  (wt-weak-after-clock)
  (host-write-string "a weak wait after a host call that is not lock free:") (host-newline)
  (wt-weak-after-other)
  (host-write-string "the generic model's clock: ") (host-write-udec (wait-price (wt-weak) :mhz))
  (host-write-string " MHz, its pause turn ") (host-write-udec (wait-price (wt-weak) :pause-ns))
  (host-write-string " ns (no spin priced)") (host-newline)
  ;; a sleep 8000 ns late, turns of 23 and 220 ns, a mwaitx turn 46/1000 busy
  (wt-say-way 2000 1 (wait-plan 2000 1 8000 23 220 46))
  (wt-say-way 1000000 1 (wait-plan 1000000 1 8000 23 220 46))
  (wt-say-way 2000 1000000 (wait-plan 2000 1000000 8000 23 220 46))
  (wt-say-way 1000000 1000000 (wait-plan 1000000 1000000 8000 23 220 46))
  (host-write-string "no spin priced: ")
  (wt-say-way 2000 1000000 (wait-plan 2000 1000000 8000 0 0 1000))
  0)
