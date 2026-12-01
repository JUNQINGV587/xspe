;; the build as a model (cmake/switch.cmake, src/core/model.lisp): build-case,
;; build-has and build-value, first without a build model, then with one

(in-package :core)

(defun show-switches ()
  (format t "hle ~A interp ~A mips-bus ~A~%" (build-has :hle) (build-has :interp) (build-has :mips-bus))
  (format t "case ~A~%" (build-case (:interp "interp") ((:hle :lle) "hle") (t "neither")))
  (format t "mode ~A machine ~A~%" (build-value :mode :none) (build-value :machine :none)))

;; no build model: every switch off, the defaults
(show-switches)

;; what cmake/switch.cmake writes for a PS1 in hle mode
(defmodel build :family build :role :build :machine :ps1 :mode :hle
  :features (:hle :interp :mips-bus))
(defun show-switches-2 ()
  (format t "hle ~A interp ~A mips-bus ~A~%" (build-has :hle) (build-has :interp) (build-has :mips-bus))
  (format t "case ~A~%" (build-case (:interp "interp") ((:hle :lle) "hle") (t "neither")))
  (format t "mode ~A machine ~A~%" (build-value :mode :none) (build-value :machine :none)))
(show-switches-2)

;; from another package, as a machine's files use them (CORE exports them)
(defpackage :core-build-test (:use :common-lisp :core))
(in-package :core-build-test)
(defun show-switches-3 ()
  (format t "exported ~A ~A ~A~%" (build-has :hle) (build-case (:interp "interp") (t "neither"))
          (build-value :machine :none)))
(show-switches-3)
(in-package :core)

;; the build model is not a CPU model: no ISA takes it
(format t "isa model ~A~%" (isa-model 'build nil))
