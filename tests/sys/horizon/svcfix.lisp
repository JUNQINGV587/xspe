;; svcfix.lisp - the conditions of InvalidCurrentMemory (D401, Switchbrew "Error codes", module 1, 106) that
;; differed from ScarletNX's, each answer against the value of [SCARLETNX], worked out by hand:
;;  - src/nx/hle/kernel/sync.c, check_word: an address past the space (above 2^39 - 4) is
;;    InvalidCurrentMemory before a misaligned one is InvalidAddress (CC01). ArbitrateLock, ArbitrateUnlock,
;;    WaitProcessWideKeyAtomic, WaitForAddress and SignalToAddress check so;
;;  - sync.c, svc_wait_addr: type 3 (a doubleword) is InvalidCurrentMemory above 2^39 - 8, then InvalidAddress
;;    off 8 bytes;
;;  - src/nx/nn/alloc.c, extent_alloc: malloc's pages are mapped Normal (5) RW (3) (mem_map), so QueryMemory
;;    names them and CreateTransferMemory takes a page-aligned block of them (Success, then the block is
;;    Locked: attribute 1). Before, the map said they were free, and the program got InvalidCurrentMemory.
;; Each line: the call, its answer, and WRONG with the wanted answer when they differ.
(in-package :sys.horizon.kernel)

(defvar *fails* 0)
(defconstant +end+ (ash 1 +aspace-bits+))
(defconstant +info+ #x10000000)
(defun cpu0 () (aref *k-cpu* 0))
(defun call (fn &rest args)
  (loop for a in args for i from 0 do (setf (aref (a64-x (cpu0)) i) a))
  (funcall fn (cpu0))
  (aref (a64-x (cpu0)) 0))
(defun hexes (v) (if (listp v) (format nil "~{~X~^ ~}" v) (format nil "~X" v)))
(defun check (what got want)
  (format t "~A: ~A~:[  WRONG, want ~A~;~]~%" what (hexes got) (equal got want) (hexes want))
  (unless (equal got want) (incf *fails*)))
(defun query (a)
  "QueryMemory of A -> (result state attr perm)"
  (let ((r (call #'svc-query-memory +info+ 0 a)))
    (list r (wr32 (+ +info+ 16)) (wr32 (+ +info+ 20)) (wr32 (+ +info+ 24)))))

(kernel-reset)
(setq *thr-current* 0)
(vm-reset)
(vm-change +info+ #x1000 7 ms-normal perm-rw ma-all 0)

;;; ---- check_word: the space first ---------------------------------------------------------------

(check "ArbitrateLock, 2 bytes before the end of the space" (call #'svc-arbitrate-lock 0 (- +end+ 2) 0) #xD401)
(check "ArbitrateLock, off 4 bytes in the space" (call #'svc-arbitrate-lock 0 #x10000002 0) #xCC01)
(check "ArbitrateUnlock, 2 bytes before the end" (call #'svc-arbitrate-unlock (- +end+ 2)) #xD401)
(check "SignalToAddress, 2 bytes before the end" (call #'svc-signal-to-address (- +end+ 2) 0 0 1) #xD401)
(check "WaitForAddress type 0, 2 bytes before the end" (call #'svc-wait-for-address (- +end+ 2) 0 0 0) #xD401)

;;; ---- WaitForAddress of a doubleword ------------------------------------------------------------

(check "WaitForAddress type 3, 4 bytes before the end" (call #'svc-wait-for-address (- +end+ 4) 3 0 0) #xD401)
(check "WaitForAddress type 3, at the end" (call #'svc-wait-for-address +end+ 3 0 0) #xD401)
(check "WaitForAddress type 3, off 8 bytes in the space" (call #'svc-wait-for-address #x10000004 3 0 0) #xCC01)
(check "WaitForAddress type 3, a doubleword that differs: InvalidState"
       (progn (ww64 #x10000008 5) (call #'svc-wait-for-address #x10000008 3 0 0)) #xFA01)

;;; ---- the pages of malloc's window --------------------------------------------------------------

(sys.horizon.nn::alloc-reset)
(let ((p (sys.horizon.nn::alloc-take #x2000 #x1000 0)))
  (check "malloc of 0x2000 at a page: in the window, on a page"
         (list (if (and (>= p +alloc-lo+) (< p +alloc-hi+)) 1 0) (logand p #xFFF)) '(1 0))
  (check "QueryMemory of it: Normal, no attribute, RW" (query p) '(0 5 0 3))
  (check "CreateTransferMemory of it, R" (call #'svc-create-transfer-memory 0 p #x2000 1) 0)
  (check "QueryMemory of it: Locked, R" (query p) '(0 5 1 1)))
(check "QueryMemory past the window's pages: free" (query (- +alloc-hi+ #x1000)) '(0 0 0 0))

(format t "~:[~D WRONG~;all as ScarletNX~]~%" (= *fails* 0) *fails*)
