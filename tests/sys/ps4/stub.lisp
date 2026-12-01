;; the SYS.PS4 package without the Orbis area (no loader, no CPU): what the
;; machine's display and GPU files (src/sys/ps4/display.lisp, gpu.lisp) take
;; from it, for tests that drive them directly.

(defpackage :sys.ps4
  (:use :cl :core :lib :isa.pm4))

(in-package :sys.ps4)

(defconstant +kdata-base+ #xFFF00000)
(declaim (type u64 *cpu-insns*))
(defparameter *cpu-insns* 0)
