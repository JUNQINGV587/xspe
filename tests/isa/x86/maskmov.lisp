;;;; maskmov.lisp - VMASKMOVPS, VMASKMOVPD, VPMASKMOVD and VPMASKMOVQ (tools/sdmgen/sdm/VMASKMOV.sdm, VPMASKMOV.sdm)
;;;; on a memory with a page that is not mapped (map-pages.lisp: an access to the page at #x30000 stops).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A vector at #x2FFF8 has its first 8 bytes on the mapped page and the rest on the page that is not: with
;;;; the mask bits of the elements on that page 0, the loads read the others and give 0 there, the stores
;;;; write the others and leave the rest, and nothing stops ([SDM] VMASKMOV: "Faults will not occur due to
;;;; referencing any memory location if the corresponding mask bit for that memory location is 0"). The
;;;; last load has such an element's mask bit 1: it reaches the page and the program stops there.

(in-package :isa.x86)

(defvar *cpu* (make-x86))
(defvar *checks* 0)
(defvar *failed* 0)

(defun check (what got want)
  (setq *checks* (+ *checks* 1))
  (unless (equal got want)
    (setq *failed* (+ *failed* 1))
    (format t "FAIL ~A: got ~X, want ~X~%" what got want)))

(defun lanes (w &rest values)
  "the vector whose W-bit lanes, from lane 0, are VALUES"
  (let ((v 0) (i 0))
    (dolist (x values) (setq v (logior v (ash (ldb (byte w 0) x) (* w i)))) (incf i))
    v))

(defun set-vreg (n v)
  (setf (aref (x86-xmm *cpu*) n) (ldb (byte 128 0) v) (aref (x86-ymmh *cpu*) n) (ldb (byte 128 128) v)))
(defun vreg (n) (logior (aref (x86-xmm *cpu*) n) (ash (aref (x86-ymmh *cpu*) n) 128)))

(defconstant +edge+ #x2FFF8)                          ; 8 bytes before the page that is not mapped
(defconstant +on+ #x80000000)                         ; a dword's mask bit
(defconstant +on64+ #x8000000000000000)               ; a qword's

(mem-write 64 +edge+ #x2222222211111111 :le)
(mem-write 64 (- +edge+ 8) #x4444444433333333 :le)

;; loads: the elements on the mapped page read, the others 0, the register's high half zeroed (VEX.128)
(set-vreg 0 (lanes 32 -1 -1 -1 -1 -1 -1 -1 -1))
(set-vreg 1 (lanes 32 +on+ +on+ 0 0))
(x86m/vmaskmovps.xmm.xmm.m128 *cpu* 0 1 +edge+)
(check "vmaskmovps xmm load, two elements off the page" (vreg 0) (lanes 32 #x11111111 #x22222222 0 0))
(set-vreg 1 (lanes 64 +on64+ 0))
(x86m/vmaskmovpd.xmm.xmm.m128 *cpu* 0 1 +edge+)
(check "vmaskmovpd xmm load" (vreg 0) (lanes 64 #x2222222211111111 0))
(set-vreg 1 (lanes 32 +on+ 0 0 0 0 0 0 0))
(x86m/vpmaskmovd.ymm.ymm.m256 *cpu* 0 1 +edge+)
(check "vpmaskmovd ymm load, seven elements off" (vreg 0) (lanes 32 #x11111111 0 0 0 0 0 0 0))
(set-vreg 1 (lanes 64 +on64+ +on64+ 0 0))
(x86m/vpmaskmovq.ymm.ymm.m256 *cpu* 0 1 (- +edge+ 8))
(check "vpmaskmovq ymm load from 8 bytes before" (vreg 0) (lanes 64 #x4444444433333333 #x2222222211111111 0 0))
(set-vreg 1 0)
(x86m/vmaskmovps.ymm.ymm.m256 *cpu* 0 1 #x30000)
(check "vmaskmovps ymm load, all the mask 0, on the page itself" (vreg 0) 0)

;; stores: the elements on the mapped page written, the others not even read
(set-vreg 2 (lanes 32 #xAAAA0001 #xAAAA0002 #xAAAA0003 #xAAAA0004))
(set-vreg 1 (lanes 32 0 +on+ 0 0))
(x86m/vmaskmovps.m128.xmm.xmm *cpu* +edge+ 1 2)
(check "vmaskmovps xmm store, the second element alone" (mem-read 64 +edge+ :le) #xAAAA000211111111)
(set-vreg 2 (lanes 64 #xBBBB000000000001 #xBBBB000000000002))
(set-vreg 1 (lanes 64 +on64+ 0))
(x86m/vpmaskmovq.m128.xmm.xmm *cpu* +edge+ 1 2)
(check "vpmaskmovq xmm store, the first qword alone" (mem-read 64 +edge+ :le) #xBBBB000000000001)
(set-vreg 2 (lanes 64 1 2 3 4))
(set-vreg 1 (lanes 64 0 +on64+ 0 0))
(x86m/vmaskmovpd.m256.ymm.ymm *cpu* (- +edge+ 8) 1 2)
(check "vmaskmovpd ymm store, the second qword alone" (list (mem-read 64 (- +edge+ 8) :le) (mem-read 64 +edge+ :le))
       '(#x4444444433333333 2))
(set-vreg 1 0)
(x86m/vpmaskmovd.m256.ymm.ymm *cpu* #x30000 1 2)
(check "vpmaskmovd ymm store, all the mask 0, on the page itself" (mem-read 64 +edge+ :le) 2)

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D masked move checks failed" *failed*))

;; an element on the page with its mask bit 1: the load reaches it, and the program stops
(format t "a load whose third element, on the page that is not mapped, has its mask bit 1:~%")
(set-vreg 1 (lanes 32 +on+ +on+ +on+ 0))
(x86m/vmaskmovps.xmm.xmm.m128 *cpu* 0 1 +edge+)
(format t "not reached~%")
