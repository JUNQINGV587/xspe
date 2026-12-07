;;;; info.lisp - svcGetInfo: the process's regions and memory, from the machine's parameters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; GetInfo (Switchbrew "SVC", InfoType) answers what a program asks of its
;;;; process. The answers here are the machine's constants (params.lisp,
;;;; XSPE_HORIZON_PARAMS), with the checks and their order of [SCARLETNX]
;;;; src/nx/hle/svc/svc_mem.c (svc_get_info, after Eden's svc_info.cpp): a
;;;; subtype other than 0 is InvalidEnumValue, then a handle other than the
;;;; current process's pseudo-handle is InvalidHandle (no other process
;;;; handle exists here).
;;;;
;;;;   2, 3    the alias region's address and size
;;;;   4, 5    the heap region's address and size
;;;;   6       the total memory: the application pool, at most the heap
;;;;           region's size (svc_mem.c, reach)
;;;;   7       the memory the process uses: its modules, its main stack,
;;;;           its heap and its system resource (vmem.lisp's account,
;;;;           svc_mem.c's used_memory)
;;;;   12, 13  the ASLR region's address and size: what the program may map in
;;;;   14, 15  the stack region's address and size
;;;;   16      the system resource size of the NPDM
;;;;   18      the program id of the NPDM's ACI
;;;;   21      6 less the system resource size
;;;;   22      7 less the system resource size
;;;;   23      IsApplication: 1
;;;;   28      the alias region's extra size: 0
;;;;
;;;; And one id that asks of the system, not of the process: 11, the
;;;; random entropy (below).
;;;;
;;;; The kernel does not keep the core and priority masks of the NPDM's
;;;; capabilities: any other id (0 and 1, the masks, among them) stops the
;;;; run as an SVC with no body does, with the id said (*K-TODO*), so that
;;;; no program reads a wrong answer.

(in-package :sys.horizon.kernel)

(defconstant +pseudo-process+ #xFFFF8001)       ; the calling process

(defun info-known-p (id)
  "1 when the kernel answers the process's GetInfo ID, else 0"
  (declare (type (unsigned-byte 32) id))
  (case id ((2 3 4 5 6 7 12 13 14 15 16 18 21 22 23 28) 1) (t 0)))

(defun info-of-process (id)
  "the answer to the process's GetInfo ID, one INFO-KNOWN-P answers"
  (declare (type (unsigned-byte 32) id))
  (let ((total (vm-total)))
    (declare (type (unsigned-byte 64) total))
    (case id
      (2 +alias-region-base+)
      (3 +alias-region-size+)
      (4 +heap-region-base+)
      (5 +heap-region-size+)
      (6 total)
      (7 (vm-used))
      (12 +aslr-region-base+)
      (13 (- +aslr-region-end+ +aslr-region-base+))
      (14 +stack-region-base+)
      (15 +stack-region-size+)
      (16 *npdm-sysres*)
      (18 *npdm-title*)
      (21 (- total (min total *npdm-sysres*)))
      (22 (- (vm-used) *npdm-sysres*))
      (23 1)
      (t 0))))

;;; RandomEntropy (11): four words of the system's entropy, the subtype
;;; their index (0 to 3, else InvalidCombination), for no handle (0, else
;;; InvalidHandle), as [SCARLETNX] svc_mem.c (svc_get_info, entropy) answers
;;; it. There is no console's generator here: the words are a SplitMix64
;;; sequence [SPLITMIX], each with its low bit set as ScarletNX's, its seed
;;; the virtual clock at the first call, so that a run on the deterministic
;;; scheduler gets the same words each time. Said once.

(defconstant +info-entropy+ 11)
(declaim (type (simple-array (unsigned-byte 64) (4)) *info-entropy*)
         (type (unsigned-byte 8) *info-entropy-made*))
(defparameter *info-entropy* (make-array 4 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *info-entropy-made* 0)

(defun info-reset () (setq *info-entropy-made* 0) nil)

(defun info-entropy (i)
  "the entropy's word I, 0 to 3"
  (declare (type (unsigned-byte 64) i))
  (when (= *info-entropy-made* 0)
    (let ((s (clock-now)))
      (declare (type (unsigned-byte 64) s))
      (say 0 "nx: GetInfo 11 answers a SplitMix64 sequence seeded with the virtual clock, " (udec s)
           " us (no console's generator to read)")
      (dotimes (k 4)
        (setq s (wrap 64 (+ s #x9E3779B97F4A7C15)))
        (let* ((z s)
               (z (wrap 64 (* (logxor z (ash z -30)) #xBF58476D1CE4E5B9)))
               (z (wrap 64 (* (logxor z (ash z -27)) #x94D049BB133111EB))))
          (declare (type (unsigned-byte 64) z))
          (setf (aref *info-entropy* k) (logior (logxor z (ash z -31)) 1)))))
    (setq *info-entropy-made* 1))
  (aref *info-entropy* i))

;; svcGetInfo
(defsvc get-info
  (cond ((= info-type +info-entropy+)
         (cond ((/= handle 0) rc-invalid-handle)
               ((>= info-subtype 4) rc-invalid-combination)
               (t (setq out (info-entropy info-subtype)) rc-ok)))
        ((= (info-known-p info-type) 0)
         (say 0 "nx: GetInfo " (udec info-type) " (subtype " (hex info-subtype 16) ") has no answer here")
         (setq *k-todo* 1)
         rc-invalid-enum-value)
        ((/= info-subtype 0) rc-invalid-enum-value)
        ((/= handle +pseudo-process+) rc-invalid-handle)
        (t (setq out (info-of-process info-type)) rc-ok)))

;; svcGetProcessId (ScarletNX's get_process_id): the process's id, 0x51, for a handle to the process (the
;; pseudo-handle 0xFFFF8001) or to one of its threads (the pseudo-handle 0xFFFF8000 too); another handle is
;; InvalidHandle
(defsvc get-process-id
  (if (or (= process-handle +pseudo-process+) (/= (thread-handle process-handle) thread-max))
      (progn (setq out-process-id #x51) rc-ok)
      rc-invalid-handle))
