;;;; vmpage.lisp - the page rights of each guest access: the region table's protections, a #PF when they refuse.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A Windows process's memory is its regions (vm.lisp): an address no committed region holds, or one whose protection
;;;; refuses the access, faults, and the program gets EXCEPTION_ACCESS_VIOLATION with the access (0 read, 1 write, 8
;;;; execute) and the address ([WINESRC] dlls/ntdll/unix/signal_x86_64.c, segv_handler, TRAP_x86_PAGEFLT: the error
;;;; code's (err >> 1) & 9, and si_addr; facts only). The machine sets XSPE_X86_BUS (src/sys/win32/machine.cmake), so
;;;; every load, store and fetch of the guest's forms comes here (src/isa/x86/bus.lisp): the same check for every page.
;;;;
;;;; A page's rights are its region's state and protection ([WINESRC] include/winnt.h, PAGE_*; dlls/ntdll/unix/
;;;; virtual.c, get_unix_prot: read for every PAGE_ but NOACCESS, write for READWRITE, WRITECOPY and their EXECUTE_
;;;; forms, execute for the EXECUTE_ ones; a 64-bit process has no execute without it). A guard page (PAGE_GUARD) has
;;;; none: its first access is STATUS_GUARD_PAGE_VIOLATION and the guard is taken off (except.lisp, virtual_handle_fault).
;;;;
;;;; The rights of the pages last asked are kept in *VM-PR-TAG* and *VM-PR-RIGHTS* (64 pages, by the page number's low
;;;; bits, vm.lisp): what the region table says, asked once a page; every change of the table empties them (VM-PR-FLUSH).
;;;;
;;;; A fault: the first access of an instruction that faults sets X86-FAULT to #PF (15) and *VM-PF-ADDR* and
;;;; *VM-PF-KIND*; a store is not made then, nor any store after it, and the form writes back nothing (defx86.lisp,
;;;; X86-SEMANTICS under the bus). A store made before the faulting access of the same instruction stays (XSAVE's area,
;;;; ENTER's frame: a gap, the SDM's #PF writes none).

(in-package :os.win32)

(defconstant +vm-r+ 1 "a page's right to be read")
(defconstant +vm-w+ 2 "to be written")
(defconstant +vm-x+ 4 "to be run")
(defconstant +pf-read+ 0 "EXCEPTION_READ_FAULT")
(defconstant +pf-write+ 1 "EXCEPTION_WRITE_FAULT")
(defconstant +pf-exec+ 8 "EXCEPTION_EXECUTE_FAULT")

(declaim (type u64 *vm-pf-addr*) (type u32 *vm-pf-kind*))
(defparameter *vm-pf-addr* 0)                    ; the address of the last #PF
(defparameter *vm-pf-kind* 0)                    ; its access: +pf-read+, +pf-write+, +pf-exec+

;; [WINESRC] include/winnt.h, PAGE_NOACCESS 01h, READONLY 02h, READWRITE 04h, WRITECOPY 08h, EXECUTE 10h,
;; EXECUTE_READ 20h, EXECUTE_READWRITE 40h, EXECUTE_WRITECOPY 80h, GUARD 100h; dlls/ntdll/unix/virtual.c, get_unix_prot
(defun vm-prot-rights (state prot)
  "the rights of a page of STATE (MEM_COMMIT or not) and Protect PROT"
  (declare (type u32 state prot))
  (let ((p (logand prot #xFF)))
    (declare (type u32 p))
    (cond ((/= state +vm-committed+) 0)
          ((/= (logand prot #x100) 0) 0)
          (t (logior (if (/= (logand p #xFE) 0) +vm-r+ 0)
                     (if (/= (logand p #xCC) 0) +vm-w+ 0)
                     (if (/= (logand p #xF0) 0) +vm-x+ 0))))))

(defun vm-page-rights (a)
  "the rights of the page of address A"
  (declare (type u64 a))
  (let* ((pg (ash a -12)) (k (logand pg (- +vm-pr-n+ 1))))
    (declare (type u64 pg) (type u32 k))
    (if (= (aref *vm-pr-tag* k) (+ pg 1))
        (aref *vm-pr-rights* k)
        (let* ((i (vm-find a))
               (r (if (< i 0) 0 (vm-prot-rights (aref *vm-state* i) (aref *vm-prot* i)))))
          (declare (type (signed-byte 32) i) (type u32 r))
          (setf (aref *vm-pr-tag* k) (+ pg 1) (aref *vm-pr-rights* k) r)
          r))))

(defun vm-pf (a kind)
  "the instruction's first #PF: at A, of the access KIND -> 0"
  (declare (type u64 a) (type u32 kind))
  (when (= (isa.x86:x86-fault *cpu*) 0)
    (setf (isa.x86:x86-fault *cpu*) 15)
    (setq *vm-pf-addr* a *vm-pf-kind* kind))
  0)

(defun vm-access-ok (a n right kind)
  "1 when the N bytes at A (their first and last pages) have RIGHT, else the #PF of KIND at the first byte refused, 0"
  (declare (type u64 a n) (type u32 right kind))
  (let ((z (wrap 64 (+ a n -1))))
    (declare (type u64 z))
    (cond ((= (logand (vm-page-rights a) right) 0) (vm-pf a kind))
          ((and (/= (ash z -12) (ash a -12)) (= (logand (vm-page-rights z) right) 0))
           (vm-pf (logand z (lognot #xFFF)) kind))
          (t 1))))

(defun vm-load-ok (a n) (declare (type u64 a n)) (vm-access-ok a n +vm-r+ +pf-read+))
;; a store: none once the instruction has faulted
(defun vm-store-ok (a n)
  (declare (type u64 a n))
  (if (/= (isa.x86:x86-fault *cpu*) 0) 0 (vm-access-ok a n +vm-w+ +pf-write+)))

;;; The x86 bus's functions (src/isa/x86/bus.lisp) again: the access checked, then the flat memory's
(in-package :isa.x86)

(defun x86-bus-read8 (a) (declare (type u64 a)) (if (= (os.win32::vm-load-ok a 1) 1) (mem-read 8 a :le) 0))
(defun x86-bus-read16 (a) (declare (type u64 a)) (if (= (os.win32::vm-load-ok a 2) 1) (mem-read 16 a :le) 0))
(defun x86-bus-read32 (a) (declare (type u64 a)) (if (= (os.win32::vm-load-ok a 4) 1) (mem-read 32 a :le) 0))
(defun x86-bus-read64 (a) (declare (type u64 a)) (if (= (os.win32::vm-load-ok a 8) 1) (mem-read 64 a :le) 0))
(defun x86-bus-write8 (a v)
  (declare (type u64 a) (type u8 v))
  (when (= (os.win32::vm-store-ok a 1) 1) (mem-write 8 a v :le))
  nil)
(defun x86-bus-write16 (a v)
  (declare (type u64 a) (type u16 v))
  (when (= (os.win32::vm-store-ok a 2) 1) (mem-write 16 a v :le))
  nil)
(defun x86-bus-write32 (a v)
  (declare (type u64 a) (type u32 v))
  (when (= (os.win32::vm-store-ok a 4) 1) (mem-write 32 a v :le))
  nil)
(defun x86-bus-write64 (a v)
  (declare (type u64 a) (type u64 v))
  (when (= (os.win32::vm-store-ok a 8) 1) (mem-write 64 a v :le))
  nil)
;; the instruction's N bytes at A may run: execute on their pages, else the #PF of an execute
(defun x86-bus-fetch-ok (a n)
  (declare (type u64 a n))
  (let ((ok (os.win32::vm-access-ok a n os.win32::+vm-x+ os.win32::+pf-exec+)))
    (declare (type u32 ok))
    ;; what the decoder read there is not kept: the page may hold code once it is mapped
    (when (= ok 0) (x86-cache-flush))
    ok))

(in-package :os.win32)
