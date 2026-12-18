;;;; vmpage.lisp - win32_vmpage: each guest access checked against the region table's rights (nt/vmpage.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The x86 forms run through the bus (src/isa/x86/bus.lisp, loaded here as the machine loads it) on a region table of
;;;; five kinds of page: read-write, read-only, execute-read, a guard page, and none. A load, a store or a fetch the
;;;; rights refuse faults with #PF (15), the address and the access (0 read, 1 write, 8 execute) noted, and the
;;;; instruction writes back nothing; the flat memory ran each of them on zeros.

(in-package :os.win32)

(defvar *vp-fail* 0)
(defun vp-check (what got want)
  (unless (eql got want)
    (incf *vp-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(defconstant +vp-rw+ #x40000000)
(defconstant +vp-ro+ #x40010000)
(defconstant +vp-code+ #x40020000)
(defconstant +vp-guard+ #x40030000)

(vm-reset)
(vm-add-fixed +vp-rw+ #x2000 4)               ; PAGE_READWRITE, two pages; 40002000h is in no region
(vm-add-fixed +vp-ro+ #x1000 2)               ; PAGE_READONLY
(vm-add-fixed +vp-code+ #x1000 #x20)          ; PAGE_EXECUTE_READ
(vm-add-fixed +vp-guard+ #x1000 #x104)        ; PAGE_READWRITE | PAGE_GUARD

(defun vp-gpr (n) (aref (isa.x86:x86-gprs *cpu*) n))
(defun vp-set (n v) (setf (aref (isa.x86:x86-gprs *cpu*) n) v))
;; the bytes at PC (written by the machine, not checked), then one step at PC
(defun vp-step (pc &rest bytes)
  (let ((a pc)) (dolist (b bytes) (mem-write 8 a b) (setq a (+ a 1))))
  (isa.x86:x86-cache-flush)
  (setf (isa.x86:x86-rip *cpu*) pc)
  (isa.x86:x86-step *cpu*))

(mem-write 64 +vp-rw+ #x1122334455667788 :le)
(mem-write 64 +vp-ro+ #x0102030405060708 :le)

;; 1. MOV RAX, [RBX] (48 8B 03) from a read-write page: no fault
(vp-set 0 0) (vp-set 3 +vp-rw+)
(vp-check "a load of a read-write page runs" (vp-step +vp-code+ #x48 #x8B #x03) isa.x86:+x86-ok+)
(vp-check "its value" (vp-gpr 0) #x1122334455667788)
(vp-check "RIP goes on" (isa.x86:x86-rip *cpu*) (+ +vp-code+ 3))

;; 2. the same load at 0, in no region: #PF of a read at 0, RAX kept, RIP at the instruction
(vp-set 0 #xAAAA) (vp-set 3 0)
(vp-check "a load at 0 faults" (vp-step +vp-code+ #x48 #x8B #x03) isa.x86:+x86-fault+)
(vp-check "a load at 0: #PF" (isa.x86:x86-fault *cpu*) 15)
(vp-check "a load at 0: its address" *vm-pf-addr* 0)
(vp-check "a load at 0: a read" *vm-pf-kind* 0)
(vp-check "a load at 0: RAX kept" (vp-gpr 0) #xAAAA)
(vp-check "a load at 0: RIP kept" (isa.x86:x86-rip *cpu*) +vp-code+)

;; 3. MOV [RBX], RAX (48 89 03) to a read-only page: #PF of a write, the memory kept
(vp-set 0 #x5555) (vp-set 3 (+ +vp-ro+ 8))
(vp-check "a store to a read-only page faults" (vp-step +vp-code+ #x48 #x89 #x03) isa.x86:+x86-fault+)
(vp-check "a store to a read-only page: a write" *vm-pf-kind* 1)
(vp-check "a store to a read-only page: its address" *vm-pf-addr* (+ +vp-ro+ 8))
(vp-check "a store to a read-only page: the memory kept" (mem-read 64 (+ +vp-ro+ 8) :le) 0)

;; 4. PUSH RAX (50) onto a read-only page: the store faults, RSP is not written back
(vp-set 4 (+ +vp-ro+ #x100))
(vp-check "a push onto a read-only page faults" (vp-step +vp-code+ #x50) isa.x86:+x86-fault+)
(vp-check "a push onto a read-only page: RSP kept" (vp-gpr 4) (+ +vp-ro+ #x100))

;; 5. code in a read-write page (no execute): #PF of an execute at the instruction
(vp-check "a fetch from a read-write page faults" (vp-step (+ +vp-rw+ #x100) #x90) isa.x86:+x86-fault+)
(vp-check "a fetch from a read-write page: an execute" *vm-pf-kind* 8)
(vp-check "a fetch from a read-write page: its address" *vm-pf-addr* (+ +vp-rw+ #x100))

;; 6. an 8-byte load whose last 4 bytes are past the region: #PF at the next page
(vp-set 3 (+ +vp-rw+ #x1FFC))
(vp-check "a load across the region's end faults" (vp-step +vp-code+ #x48 #x8B #x03) isa.x86:+x86-fault+)
(vp-check "a load across the region's end: the next page" *vm-pf-addr* (+ +vp-rw+ #x2000))

;; 7. a guard page refuses every access (its first access is the guard's exception, except.lisp)
(vp-set 3 +vp-guard+)
(vp-check "a load of a guard page faults" (vp-step +vp-code+ #x48 #x8B #x03) isa.x86:+x86-fault+)

;; 8. the rights follow the table: the read-only page made read-write, the store goes in
(vm-set-range +vp-ro+ #x1000 0 4)
(vp-set 0 #x5555) (vp-set 3 (+ +vp-ro+ 8))
(vp-check "a store after the protect runs" (vp-step +vp-code+ #x48 #x89 #x03) isa.x86:+x86-ok+)
(vp-check "a store after the protect: the memory" (mem-read 64 (+ +vp-ro+ 8) :le) #x5555)

;; 9. an image's sections get their rights ([WINE1123] dlls/ntdll/unix/virtual.c, map_image_into_view): the headers read
;; only, .text (60000020h) read and execute, .data (C0000040h) read and write (a write copy)
(defconstant +vp-img+ #x40100000)
(mem-write 32 (+ +vp-img+ #x3C) #x80 :le)
(mem-write 16 (+ +vp-img+ #x86) 2 :le)                    ; NumberOfSections
(mem-write 16 (+ +vp-img+ #x94) #xF0 :le)                 ; SizeOfOptionalHeader
(mem-write 32 (+ +vp-img+ #x98 60) #x400 :le)             ; SizeOfHeaders
(defun vp-sec (k va vs ch)
  (let ((h (+ +vp-img+ #x188 (* 40 k))))
    (mem-write 32 (+ h 8) vs :le) (mem-write 32 (+ h 12) va :le) (mem-write 32 (+ h 36) ch :le)))
(vp-sec 0 #x1000 #x1000 #x60000020)
(vp-sec 1 #x2000 #x800 #xC0000040)
(vm-note-image +vp-img+ #x3000)
(vp-check "an image's headers: read only" (vm-page-rights +vp-img+) +vm-r+)
(vp-check "an image's .text: read and execute" (vm-page-rights (+ +vp-img+ #x1000)) (logior +vm-r+ +vm-x+))
(vp-check "an image's .data: read and write" (vm-page-rights (+ +vp-img+ #x2000)) (logior +vm-r+ +vm-w+))
(vp-check "code in an image's .text runs" (vp-step (+ +vp-img+ #x1000) #x90) isa.x86:+x86-ok+)

(if (= *vp-fail* 0) (format t "PASS: page rights~%") (format t "~D failed~%" *vp-fail*))
