;;;; hostmap.lisp - an x86-64 guest's memory through the build's host map (src/core/mem.lisp, HOST-EA).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after a map-<map>.lisp (the build model with that :host-map, before the ISA's files, so that
;;;; the forms' memory accesses expand with it). An x86-64 form's semantics (mov.r/m64.r64: the guest's
;;;; own store) write through the map; the flat memory is then read at the offset the map gives. The
;;;; map {4:28} is the user's decision (docs/design.md, "Guest addresses on a 32-bit host"). With
;;;; map-alias.lisp (the switch mem-alias-check) the last access aliases and stops the program.

(in-package :isa.x86)

(defvar *cpu* (make-x86))
(defvar *checks* 0)
(defvar *failed* 0)

(defun check (what got want)
  (setq *checks* (+ *checks* 1))
  (unless (equal got want)
    (setq *failed* (+ *failed* 1))
    (format t "FAIL ~A: got ~X, want ~X~%" what got want)))

;; the guest's store and load: mov qword ptr [a], rcx (0x48 0x89 0x08 with rax = a); mov rdx, qword ptr [a]
(defun guest-store (a v)
  (setf (aref (x86-gprs *cpu*) 1) v)
  (x86m/mov.r/m64.r64 *cpu* a 1))
(defun guest-load (a)
  (x86m/mov.r64.r/m64 *cpu* 2 a)
  (aref (x86-gprs *cpu*) 2))

(format t "host map ~(~S~)~%" (host-map-kind))
(let ((map (host-map-kind)))
  (cond ((eq map :flat)
         (guest-store #x00000001DEAD0010 #x1111)
         (check "flat: the low 32 bits" (mem-read 64 #xDEAD0010 :le) #x1111)
         (check "flat: a load at the same low bits" (guest-load #x00000002DEAD0010) #x1111))
        ((getf (find-mem 'x86) :host-map)
         (format t "the machine's map ~(~S~)~%" (getf (find-mem 'x86) :host-map))
         (guest-store #x7000000000001230 #x7777)
         (check "hook: #x7000000000001230 at #x80001230" (mem-read 64 #x80001230 :le) #x7777)
         (check "hook: a load through the same map" (guest-load #x0000000000001230) #x7777))
        ((eq map :r4o28)
         (guest-store #x7000000000001230 #x2222)
         (check "r4o28: region 7, offset #x1230" (mem-read 64 #x70001230 :le) #x2222)
         (guest-store #x00000000045670F8 #x3333)
         (check "r4o28: region 0" (mem-read 64 #x045670F8 :le) #x3333)
         (guest-store #xF00000000FFFFFF0 #x4444)
         (check "r4o28: region 15, the last 16 bytes" (mem-read 64 #xFFFFFFF0 :le) #x4444)
         (check "r4o28: the map itself" (host-ea-r4o28 #xABCDEF0123456789) #xA3456789)
         (format t "an address whose bits 59:28 are not zero:~%")
         ;; without the check, the documented alias: the same word; with it, the program stops here
         (check "r4o28: bits 59:28 alias" (guest-load #x7123456780001230) #x2222))
        (t
         (guest-store #x0000000000001000 #x5555)
         (check "xor: #x1000 at #x40001000" (mem-read 64 #x40001000 :le) #x5555)
         (check "xor: a load through the same map" (guest-load #x1000) #x5555)
         (guest-store #x0000000040002000 #x6666)
         (check "xor: #x40002000 at #x2000" (mem-read 64 #x2000 :le) #x6666))))

(format t "~D checks, ~D failed~%" *checks* *failed*)
(unless (= *failed* 0) (error "~D host map checks failed" *failed*))
