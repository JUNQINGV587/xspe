;;;; data.lisp - the kernel's part of RAM: its exports that are data, the threads' KPCR and ETHREAD, the objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The kernel's part of RAM (params.lisp, +KERNEL-BASE+, 1 MiB), from its
;;;; start:
;;;;
;;;;   00000h  the exports that are data, 512 bytes each, by ordinal (KDATA)
;;;;   40000h  a KPCR for each thread, 400h each: a thread's FS base
;;;;   50000h  an ETHREAD for each thread, 400h each (its KTHREAD first)
;;;;   60000h  the bodies of the objects made by handle (NtCreateEvent ...), 40h each
;;;;   A0000h  the kernel's strings: the drive letters' targets, a path's scratch
;;;;   FF000h  the traps (cpu.lisp)
;;;;
;;;; The KPCR as the program reads it through FS *(unverified: the layout of
;;;; Windows 2000's KPCR; Mafia's code reads FS:0 (the exception list),
;;;; FS:4, FS:20h (the KPRCB) and FS:28h (the thread))*: NT_TIB at 0 (the
;;;; exception list 0, StackBase 4, StackLimit 8, Self 18h), SelfPcr 1Ch,
;;;; Prcb 20h, Irql 24h, the KPRCB at 28h with CurrentThread first. One KPCR
;;;; for each thread: FS:0 and FS:4 are the thread's own.
;;;;
;;;; Thread-local storage: the program reads its TLS block's address at
;;;; [FS:4 + 4 * [the XBE's TLS index]] (Mafia's XAPI code, read with its
;;;; disassembly). The kernel sets the index to 0 and NT_TIB.StackBase to a
;;;; word that holds the block's address (thread.lisp).
;;;;
;;;; (defkdata "Name" (a) body...) gives the datum export of that name its
;;;; contents at A at boot. A datum without one is said at the bind, by
;;;; name, and reads 0.

(in-package :sys.xbox.kernel)

(defconstant +kdata+ +kernel-base+)
(defconstant +kdata-size+ 512)
(defconstant +kpcr-base+ (+ +kernel-base+ #x40000))
(defconstant +ethread-base+ (+ +kernel-base+ #x50000))
(defconstant +obj-base+ (+ +kernel-base+ #x60000))
(defconstant +obj-size+ #x40)
(defconstant +objs+ 4096)
(defconstant +kstr-base+ (+ +kernel-base+ #xA0000))
(defconstant +drive-str+ +kstr-base+)                  ; 26 drive letters' targets, 256 bytes each
(defconstant +path-buf+ (+ +kstr-base+ #x2000))        ; a path being resolved, 1 KiB
(defconstant +path-buf2+ (+ +kstr-base+ #x2400))       ; a second one
(defconstant +image-name+ (+ +kstr-base+ #x2800))      ; XeImageFileName's bytes

(defmacro kdata-addr (ord) `(+ +kdata+ (* +kdata-size+ ,ord)))
(defmacro kpcr-of (i) `(+ +kpcr-base+ (* #x400 ,i)))
(defmacro ethread-of (i) `(+ +ethread-base+ (* #x400 ,i)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *kdata-inits* nil "the bodies of DEFKDATA, in order"))

(defmacro defkdata (name (a) &body body)
  (destructuring-bind (ord nm kind bytes) (kernel-export name)
    (declare (ignore nm bytes))
    (unless (eq kind :data) (error "DEFKDATA ~A: a function, not a datum" name))
    (setf (gethash ord *kernel-data*) t)
    (setq *kdata-inits* (append *kdata-inits* (list `(let ((,a (kdata-addr ,ord))) (declare (type u32 ,a)) ,@body))))
    `',(intern (format nil "KDATA-~A" (string-upcase name)))))

(defmacro define-kdata-init ()
  `(defun kdata-init ()
     "the data exports' contents"
     (mem-zero +kdata+ (* 512 +kdata-size+))
     ,@*kdata-inits*
     nil))

;; (kdata-kind n) -> 0 a function, 1 a datum with contents, 2 a datum without
(defmacro define-kdata-kind ()
  `(defun kdata-kind (n)
     (declare (type u32 n))
     (case n
       ,@(loop for e in *kernel-exports*
               when (eq (third e) :data)
                 collect `(,(first e) ,(if (gethash (first e) *kernel-data*) 1 2)))
       (otherwise 0))))

;;; ---- the data the program reads ---------------------------------------------------------------------

;; the system's time and tick count: kept by thread.lisp's clock
(defkdata "KeTickCount" (a) (wr32 a 0))
(defkdata "KeSystemTime" (a) (wr64 a 0))
(defkdata "KeInterruptTime" (a) (wr64 a 0))
;; KeTimeIncrement: 100 ns units a clock tick adds, the 1 ms clock *(unverified)*
(defkdata "KeTimeIncrement" (a) (wr32 a 10000))
;; XBOX_HARDWARE_INFO [NXDK]: flags 0 (a retail console without the internal USB hub flag), the GPU's and the
;; MCPX's revisions *(unverified: A2 and D3 are the values commonly reported)*
(defkdata "XboxHardwareInfo" (a) (wr32 a 0) (wr8 (+ a 4) #xA2) (wr8 (+ a 5) #xD3))
;; XBOX_KRNL_VERSION [NXDK]: major, minor, build, QFE; 1.0.5838.1 *(unverified: a retail kernel's version)*
(defkdata "XboxKrnlVersion" (a) (wr16 a 1) (wr16 (+ a 2) 0) (wr16 (+ a 4) 5838) (wr16 (+ a 6) 1))
;; LaunchDataPage: a pointer to the LAUNCH_DATA_PAGE of the title that launched this one; 0: none, a cold boot
(defkdata "LaunchDataPage" (a) (wr32 a 0))
;; the hard disk's partitions for the cache (the XAPI's Z:): HalDiskCachePartitionCount, three *(unverified)*
(defkdata "HalDiskCachePartitionCount" (a) (wr32 a 3))
;; the keys: all zero here (no console's keys are in xspe); the signatures the program makes with them are
;; its own, read back by itself
(defkdata "XboxHDKey" (a) (mem-zero a 16))
(defkdata "XboxSignatureKey" (a) (mem-zero a 16))
(defkdata "XboxAlternateSignatureKeys" (a) (mem-zero a 256))
;; HalBootSMCVideoMode: the video mode the SMC gave at boot *(unverified: 0 here)*
(defkdata "HalBootSMCVideoMode" (a) (wr32 a 0))
;; XeImageFileName: an ANSI_STRING [NXDK] naming the image that runs
(defkdata "XeImageFileName" (a)
  (let ((n (put-literal +image-name+ "\\Device\\CdRom0\\default.xbe")))
    (wr16 a n) (wr16 (+ a 2) (+ n 1)) (wr32 (+ a 4) +image-name+)
    (wr8 (+ +image-name+ n) 0)))
;; the object types: OBJECT_TYPE records the program passes back to the kernel by address
;; (ObReferenceObjectByHandle); their contents are the kernel's own, here a tag (ASCII) at 0
(defkdata "ExEventObjectType" (a) (put-literal a "Even"))
(defkdata "ExMutantObjectType" (a) (put-literal a "Muta"))
(defkdata "ExSemaphoreObjectType" (a) (put-literal a "Sema"))
(defkdata "ExTimerObjectType" (a) (put-literal a "Time"))
(defkdata "IoFileObjectType" (a) (put-literal a "File"))
(defkdata "IoDeviceObjectType" (a) (put-literal a "Devi"))
(defkdata "IoCompletionObjectType" (a) (put-literal a "Comp"))
(defkdata "PsThreadObjectType" (a) (put-literal a "Thre"))
(defkdata "ObDirectoryObjectType" (a) (put-literal a "Dire"))
(defkdata "ObSymbolicLinkObjectType" (a) (put-literal a "Symb"))
;; IdexChannelObject: the IDE channel's object; the program passes its address to the kernel *(unverified)*
(defkdata "IdexChannelObject" (a) (mem-zero a 64))

;;; ---- the bind --------------------------------------------------------------------------------------

(declaim (type (simple-array u8 (512)) *kdata-said*))
(defparameter *kdata-said* (make-array 512 :element-type 'u8 :initial-element 0))

(defun xbox-export (ordinal)
  "a thunk slot of ORDINAL: a function's trap, or a datum's address in the kernel's part"
  (declare (type u32 ordinal))
  (let* ((n (logand ordinal #x1FF)) (k (kdata-kind n)))
    (declare (type u32 n k))
    (when (and (= k 2) (= (aref *kdata-said* n) 0))
      (setf (aref *kdata-said* n) 1)
      (host-write-string "kernel: the datum ") (say-export n)
      (say 0 " (ordinal " (udec n) ") has no contents yet: it reads 0"))
    (if (= k 0) (+ +trap-base+ (* 4 n)) (kdata-addr n))))
