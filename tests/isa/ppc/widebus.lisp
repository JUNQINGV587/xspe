;; A machine's memory map (the ppc-bus switch, src/isa/ppc/bus.lisp) whose 8 and 16-bit reads give
;; integers wider than the access, as a device's counter can: memory below #x0C000000, above it
;; a counter plus the address, not wrapped. The description keeps the access's bits of what a
;; read gives (the loads, and the paired singles' dequantize), so pslower.lisp lowers and prints
;; the same on it (lower_ppu_pslower_bus).
(in-package :isa.ppc)

(declaim (type u64 *widebus-ticks*))
(defparameter *widebus-ticks* 0)

(defun ppc-bus-read8 (a)
  (declare (type u32 a))
  (if (< a #x0C000000) (mem-read 8 a) (+ *widebus-ticks* a)))
(defun ppc-bus-read16 (a)
  (declare (type u32 a))
  (if (< a #x0C000000) (with-isa (ppu) (mem-read 16 a (mem-order))) (+ *widebus-ticks* a)))
