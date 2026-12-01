;;;; hosts.lisp - the PS2 machine's host interfaces: the pad.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pad is the unix resolute's, as the PS3's lv2/hosts.lisp declares
;;;; it; the reference: pad 0 connected, nothing pressed.

(in-package :sys.ps2)

;; pad PORT: bit 32 connected, bits 0-15 the CELL_PAD digital bytes (the DualShock's bit order,
;; active high); its sticks: right x, right y, left x, left y from the top byte
(defhost host-pad-state ((port u32)) u64
  (if (= port 0) (ash 1 32) 0))
(defhost host-pad-axes ((port u32)) u32
  #x80808080)
