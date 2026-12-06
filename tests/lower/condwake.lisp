;; program W of tests/sys/ps3/lv2/condwake.lisp lowered to C on host threads
;; (tests/sched/hostmode.lisp): a producer and a consumer hand 200 items over
;; under a mutex and a condition variable, each wait with a timeout of 5 s.
;; The run goes in slices of ten instructions, as the PS3 kit's runs
;; go in slices, and the start of each wakes every host thread: the
;; consumer's wait, whose sleep that cuts short most slices, must still see
;; its own wake when it comes, not at its deadline. The hand-overs take about
;; 100 ms; one wake seen at a deadline holds the run for a timeout, so the
;; run must end before 5 s. It is cut after 10 s, the items taken by then
;; said.
(in-package :sys.ps3.lv2)

(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(defconstant condw-items 200)
(defconstant condw-timeout 5000000)

(define-entry main "main" ()
  (condw-program *cpu* condw-items condw-timeout)
  (let ((start (clock-now)))
    (declare (type (unsigned-byte 64) start))
    (loop
      (sched-run *cpu* 10)
      (when (or (/= *sched-stop* sched-stop-max-steps) (>= (- (clock-now) start) (* 2 condw-timeout)))
        (return)))
    (show-word "the run ended before one timeout" (if (< (- (clock-now) start) condw-timeout) 1 0)))
  (host-write-string "stop ")
  (host-write-dec *sched-stop*)
  (host-write-string " threads ")
  (host-write-udec *thr-created*)
  (host-newline)
  (show-program-w))
