;; an mle build of the PS3, as configure writes <build>/gen/build.lisp (docs/design.md, "Build switches"):
;; the loader tests run again on it, the process entering through the flash's liblv2.sprx
(in-package :core)
(defmodel build :family build :role :build :machine :ps3 :mode :mle :features (:services))
