;;;; list.lisp - a command list written (src/isa/pica/list.lisp) and run by the command processor (cmd.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The writer's list, copied to memory and run by PICA-CMD-RUN, sets the
;;;; registers it names: a single write, consecutive writes, repeated writes
;;;; to one register, an odd count padded; its finish raises P3D and pads the
;;;; list to 16 bytes.

(in-package :isa.pica)

(defconstant +at+ #x100000)
(defvar *g* (make-pica-gpu))
(pica-gpu-init *g*)
(setf (pg-reg *g* +r-irq-compare+) #x12345678)

(pica-list-begin)
(pica-list-put +r-fb-color-write+ 15)
;; the TEV stage 0's five registers, consecutive (four extra)
(pica-list-head +r-tev0+ #x00030E03 4 1)
(dolist (v '(#x10 #x00010001 #x80402010 #x00010002)) (pica-list-more v))
(pica-list-align)
;; three values to one register (two extra, padded): the last stays
(pica-list-head +r-fog-color+ 1 2 0)
(pica-list-more 2)
(pica-list-more #x00ABCDEF)
(pica-list-align)
(let ((bytes (pica-list-finish #x12345678)))
  (check "16-byte size" (mod bytes 16) 0)
  (check "fits" (> bytes 0) t)
  (dotimes (i (floor bytes 4)) (mem-write 32 (+ +at+ (* 4 i)) (aref *pica-list* i) :le))
  (check "run" (pica-cmd-run *g* +at+ bytes) +pica-ok+)
  (check "single" (pg-reg *g* +r-fb-color-write+) 15)
  (check "consecutive" (loop for k below 5 collect (pg-reg *g* (+ +r-tev0+ k)))
         '(#x00030E03 #x10 #x00010001 #x80402010 #x00010002))
  (check "repeated" (pg-reg *g* +r-fog-color+) #x00ABCDEF)
  (check "P3D" (logand (pg-irq *g*) (ash 1 5)) (ash 1 5))
  (format t "pica_list: ~D checks passed; ~D bytes~%" *checks* bytes))
