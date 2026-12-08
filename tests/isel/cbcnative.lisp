;; A build model whose one switch is XSPE_CBC_NATIVE (cmake/switch.cmake), loaded before the C bitcode's
;; description: its memory is then the wide space whole at base 0 (src/isa/cbc/state.lisp, define-cbc-mem),
;; the native memory mode of an ahead-of-time image, whose plans isel_cbcx86_native searches and proves.
(in-package :core)

(defmodel build :family build :role :build :features (:cbc-native))
