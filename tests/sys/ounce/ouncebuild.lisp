;; The build model of an mle build of the Switch 2, for the tests of what its machine.cmake gives the build
;; (cmake/switch.cmake): loaded right after core, as <build>/gen/build.lisp is. The system counter's 31.25 MHz
;; (XSPE_A64_CNTFRQ, src/sys/ounce/machine.cmake). A test without it has the Switch's 19.2 MHz.
(in-package :core)
(defmodel build :family build :role :build :machine :ounce :mode :mle :a64-cntfrq 31250000 :features ())
