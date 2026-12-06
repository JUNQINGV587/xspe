;;;; guest-ppc.lisp - the PowerPC as a guest: what its pairs (ppcx86*.lisp, ppci386.lisp) share.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(ppu-writes))

  (defparameter *ppu-extra-readers*
    (mapcar (lambda (n) (find-symbol n :isa.ppc))
            '("PPU-RESERVE-ADDR" "PPU-RESERVE-VALID" "PPU-RESERVE-DATA"))
    "reservation struct slots outside DEFREGS that PPU bodies read")

  (defun ppu-readers ()
    (guest-readers 'isa.ppc::ppu :extra *ppu-extra-readers*))

  (defun ppu-writes (insn &optional (assume (guest-assumptions insn)))
    "what INSN writes (GUEST-WRITES) under ASSUME, the PPU's state readers pure"
    (let ((*pure-fns* (ppu-readers)))
      (guest-writes insn assume))))
