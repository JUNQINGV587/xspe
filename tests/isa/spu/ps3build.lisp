;; the PS3's hle build with the default switch instruction selection reads (cmake/switch.cmake: isel-superopt
;; ON), as configure writes <build>/gen/build.lisp: what a PS3 build covers natively
(in-package :core)
(defmodel build :family build :role :build :machine :ps3 :mode :hle :features (:hle :isel-superopt))
