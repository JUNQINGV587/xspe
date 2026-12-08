;; The heap a program sets, and the line the end of a run gives it
;; (src/sys/horizon/kernel/vmem.lisp, VM-SAY-HEAP): an SDK program sets its
;; heap to nearly all that GetInfo tells it as it starts, so the line must
;; give the heap apart from the total it was told. This boot sets 64 MiB and
;; prints the line; a second boot sets no heap and prints nothing.
(in-package :sys.horizon.ipc)

(boot)
(defparameter *rc* (sys.horizon.kernel:vm-heap-set (* 64 1024 1024)))
(check "a heap of 64 MiB from the heap region's base" *rc* 0)
(sys.horizon.kernel:vm-say-heap)

(boot)
(sys.horizon.kernel:vm-say-heap)
