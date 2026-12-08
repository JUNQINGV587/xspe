;;;; gfx10.lisp - the packets of gfx10's command processor (the PS5's) that Liverpool's has not.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SET_UCONFIG_REG_INDEX (#x7A) and WAIT_REG_MEM_64 (#x93) as Mesa's src/amd/common/sid.h names them
;;;; (PKT3_SET_UCONFIG_REG_INDEX, PKT3_WAIT_REG_MEM64) [MESADEV]; their bodies and the three
;;;; indirect register sets as KytyPS5's src/libs/agc.cpp writes them for the PS5 [KYTYPS5]:
;;;;
;;;;   SET_UCONFIG_REG_INDEX  (index [31:28], offset [15:0]), values: SET_UCONFIG_REG's
;;;;   WAIT_REG_MEM_64        control (function [2:0], memory [4]), address lo, hi, reference lo,
;;;;                          hi, mask lo, hi, interval: WAIT_REG_MEM on 64 bits
;;;;   SET_SH_REG_INDIRECT #x63, SET_UCONFIG_REG_INDIRECT #x64, SET_CONTEXT_REG_INDIRECT #x9F
;;;;                          address lo (bits [1:0] flags), hi, #x80000000, count [13:0]: COUNT
;;;;                          registers {u32 offset, u32 value} at the address, offsets in the
;;;;                          packet's space
;;;;
;;;; The three indirect sets' opcodes and layouts rest on KytyPS5 alone: *unverified*. Liverpool
;;;; (the PS4) has none of these opcodes, so they run there too, unasked.

(in-package :isa.pm4)

(defpm4 set-uconfig-reg-index #x7A
  (set-regs lvp +reg-uconfig+ a n)
  ;; VGT_INDEX_TYPE: the draw's index size (packet.lisp's INDEX_TYPE)
  (when (= (+ +reg-uconfig+ (logand (arg 0) #xFFFF)) +vgt-index-type+)
    (setf (lvp-index-type lvp) (logand (arg 1) 3))))

(defpm4 wait-reg-mem-64 #x93
  (let* ((c (arg 0)) (f (ldb (byte 3 0) c))
         (v (logand (if (= (ldb (byte 1 4) c) 1)
                        (mem-read 64 (addr64 (arg 1) (arg 2)) :le)
                        (aref (lvp-regs lvp) (logand (arg 1) #xFFFF)))
                    (logior (arg 5) (ash (arg 6) 32))))
         (ref (logior (arg 3) (ash (arg 4) 32)))
         (ok (case f (0 t) (1 (< v ref)) (2 (<= v ref)) (3 (= v ref)) (4 (/= v ref))
               (5 (>= v ref)) (6 (> v ref)) (otherwise t))))
    (unless ok (setf (lvp-waits-failed lvp) (+ (lvp-waits-failed lvp) 1)))))

(defun set-regs-indirect (lvp base a)
  "COUNT {offset, value} pairs from the address in the body at A, each into BASE + offset"
  (declare (type lvp lvp) (type u32 base a))
  (let ((at (addr64 (mem-read 32 a :le) (mem-read 32 (+ a 4) :le))) (count (logand (mem-read 32 (+ a 12) :le) #x3FFF)))
    (dotimes (i count)
      (let ((r (+ base (logand (mem-read 32 (wrap 32 (+ at (* 8 i))) :le) #xFFFF))))
        (when (< r 65536)
          (setf (aref (lvp-regs lvp) r) (mem-read 32 (wrap 32 (+ at (* 8 i) 4)) :le))
          (when (= r +reg-userdata-2+) (pm4-event lvp +pm4-event-userdata+))))))
  nil)

(defpm4 set-sh-reg-indirect #x63 (set-regs-indirect lvp +reg-sh+ a))
(defpm4 set-uconfig-reg-indirect #x64 (set-regs-indirect lvp +reg-uconfig+ a))
(defpm4 set-context-reg-indirect #x9F (set-regs-indirect lvp +reg-context+ a))
