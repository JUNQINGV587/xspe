;;;; drm.lisp - the freebsd-drm host: the kernel's i915 driver (drm-kmod) reached through the unix resolute's open, ioctl and mmap.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU with no Mesa and no Vulkan between: these steps open the driver's render node, check its chip
;;;; against the build's model, make a context, allocate and map buffers, submit a batch buffer and wait.
;;;; They use core's device primitives (HOST-DEV-*, src/core/kmd.lisp; tools/ctil/resolute/unix) and the
;;;; structs, numbers and constants of kmd.lisp. The host is FreeBSD's: the request numbers are FreeBSD's
;;;; (sys/ioccom.h's direction bits, [FBSDIOC]), fixed when the description is lowered.
;;;;
;;;;   (i915-drm-open d)           the first render node (renderD128 to renderD191) whose driver is i915: 1, or 0
;;;;   (i915-drm-check-chip d)     I915_PARAM_CHIPSET_ID against the model's :device-id: 1, or 0 with both named
;;;;   (i915-drm-context d)        a context (GEM_CONTEXT_CREATE_EXT, no extension): 1, or 0
;;;;   (i915-drm-alloc d size)     a buffer (GEM_CREATE), mapped write-combined (GEM_MMAP_OFFSET, mmap), at a
;;;;                               GPU address of its own: its number from 0, or -1
;;;;   (i915-drm-exec d bo dwords engine)  the DWORDS of buffer BO run as a batch on ENGINE (I915_EXEC_RENDER,
;;;;                               _BLT), every buffer given to it, written: 1, or 0
;;;;   (i915-drm-wait d bo)        GEM_WAIT on BO, one second: 1, or 0
;;;;   (i915-drm-close d)
;;;;
;;;; Every buffer is pinned at the address the steps give it (EXEC_OBJECT_PINNED, "softpin": buffer i at
;;;; (i + 1) MiB... each buffer's slot 16 MiB, below 4 GiB), so a batch names its addresses itself and no
;;;; relocation is made (I915_EXEC_NO_RELOC). The batch is the first object (I915_EXEC_BATCH_FIRST).
;;;; Sources ([MESAINTEL], MIT): include/drm-uapi/i915_drm.h (the structs, the flags; the context id in
;;;; execbuffer2's rsvd1, i915_execbuffer2_set_context_id), drm.h.
;;;;
;;;; Evaluated (ctil --eval), the reference kernel at the end of this file answers: it prints each ioctl with
;;;; the struct it was given and runs a batch's MI_STORE_DATA_IMM and MI_BATCH_BUFFER_END on the maps.

(in-package :isa.i915)

(defconstant +drm-device-id+ (model-prop (i915-model) :device-id) "the model's PCI device id")
(defconstant +drm-bos+ 8)
(defconstant +drm-slot+ #x1000000 "the GPU address space of one buffer: buffer i at (i + 1) * 16 MiB")

(defmacro drm-ioctl (name) (i915-ioctl-number name :freebsd))

;; a struct at BASE (its byte offset in the argument block)
(defmacro drm-put (base struct field value)
  (destructuring-bind (off bytes) (kmd-field struct field)
    (ecase bytes
      (4 `(host-dev-arg-set32 (+ ,base ,off) ,value))
      (8 `(host-dev-arg-set64 (+ ,base ,off) ,value)))))

(defmacro drm-get (base struct field)
  (destructuring-bind (off bytes) (kmd-field struct field)
    (ecase bytes
      (4 `(host-dev-arg-get32 (+ ,base ,off)))
      (8 `(host-dev-arg-get64 (+ ,base ,off))))))

(defstruct (i915-drm (:conc-name drm-))
  (fd -1 :type (signed-byte 32))
  (ctx 0 :type (unsigned-byte 32))
  (chip 0 :type (unsigned-byte 32))
  (nbos 0 :type (unsigned-byte 8))
  (handle (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (8)))
  (gpu (make-array 8 :element-type '(unsigned-byte 64) :initial-element 0) :type (simple-array (unsigned-byte 64) (8)))
  (bytes (make-array 8 :element-type '(unsigned-byte 64) :initial-element 0) :type (simple-array (unsigned-byte 64) (8)))
  (map (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (8))))

(defun drm-say-failed (what e)
  "\"i915: WHAT: <strerror> (errno E)\""
  (declare (type (signed-byte 32) e))
  (host-write-string "i915: ")
  (host-write-string what)
  (host-write-string ": ")
  (host-dev-say-errno e)
  (host-write-string " (errno ")
  (host-write-dec e)
  (host-write-string ")")
  (host-newline))

(defun drm-driver-is-i915 (fd)
  "DRM_IOCTL_VERSION on FD: 1 when its driver is i915 (the name read into the block at 256)"
  (declare (type (signed-byte 32) fd))
  (host-dev-arg-clear)
  (drm-put 0 "drm_version" "name_len" 64)
  (drm-put 0 "drm_version" "name" (host-dev-arg-addr 256))
  (if (and (= (host-dev-ioctl fd (drm-ioctl "DRM_IOCTL_VERSION")) 0) (= (host-dev-arg-is 256 "i915") 1)) 1 0))

(defun i915-drm-open (d)
  "the first render node whose driver is i915: 1, or 0 with what was tried (the first refusal's error)"
  (declare (type i915-drm d))
  (let ((found 0) (first-error 0))
    (declare (type (signed-byte 32) first-error))
    (dotimes (i 64)
      (when (= found 0)
        (let ((fd (host-dev-open "/dev/dri/renderD" (+ 128 i))))
          (if (>= fd 0)
              (if (= (drm-driver-is-i915 fd) 1)
                  (setf (drm-fd d) fd found 1)
                  (host-dev-close fd))
              (when (and (= first-error 0) (/= fd -2)) (setq first-error (- fd)))))))
    (when (= found 0)
      (if (/= first-error 0)
          (drm-say-failed "no render node of the i915 driver among /dev/dri/renderD128 to renderD191" first-error)
          (progn (host-write-string "i915: no render node of the i915 driver among /dev/dri/renderD128 to renderD191")
                 (host-newline))))
    found))

(defun i915-drm-check-chip (d)
  "the device id the driver reports against the model's: 1 when they agree, else 0 with both named"
  (declare (type i915-drm d))
  (host-dev-arg-clear)
  (drm-put 0 "drm_i915_getparam" "param" (i915-kmd-const "I915_PARAM_CHIPSET_ID"))
  (drm-put 0 "drm_i915_getparam" "value" (host-dev-arg-addr 256))
  (let ((rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GETPARAM"))))
    (declare (type (signed-byte 32) rc))
    (setf (drm-chip d) (host-dev-arg-get32 256))
    (cond ((< rc 0) (drm-say-failed "I915_PARAM_CHIPSET_ID" (- rc)) 0)
          ((/= (drm-chip d) +drm-device-id+)
           (host-write-string "i915: the GPU is device ")
           (host-write-hex (drm-chip d) 4)
           (host-write-string ", the build's model ")
           (host-write-hex +drm-device-id+ 4)
           (host-newline)
           0)
          (t 1))))

(defun i915-drm-context (d)
  "a context of its own: 1, or 0 and why"
  (declare (type i915-drm d))
  (host-dev-arg-clear)
  (let ((rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GEM_CONTEXT_CREATE_EXT"))))
    (declare (type (signed-byte 32) rc))
    (setf (drm-ctx d) (drm-get 0 "drm_i915_gem_context_create_ext" "ctx_id"))
    (if (< rc 0) (progn (drm-say-failed "a context" (- rc)) 0) 1)))

(defun i915-drm-alloc (d size)
  "a buffer of SIZE bytes (a multiple of 4096), mapped write-combined: its number (from 0), or -1 and why"
  (declare (type i915-drm d) (type (unsigned-byte 64) size))
  (let ((i (drm-nbos d)) (rc 0) (offset 0))
    (declare (type (signed-byte 32) rc) (type (unsigned-byte 64) offset))
    (cond ((>= i +drm-bos+) (host-write-string "i915: more than 8 buffers") (host-newline) -1)
          ((> size +drm-slot+) (host-write-string "i915: a buffer over 16 MiB") (host-newline) -1)
          (t
           (host-dev-arg-clear)
           (drm-put 0 "drm_i915_gem_create" "size" size)
           (setq rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GEM_CREATE")))
           (setf (aref (drm-handle d) i) (drm-get 0 "drm_i915_gem_create" "handle"))
           (when (= rc 0)
             (host-dev-arg-clear)
             (drm-put 0 "drm_i915_gem_mmap_offset" "handle" (aref (drm-handle d) i))
             (drm-put 0 "drm_i915_gem_mmap_offset" "flags" (i915-kmd-const "I915_MMAP_OFFSET_WC"))
             (setq rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GEM_MMAP_OFFSET")))
             (setq offset (drm-get 0 "drm_i915_gem_mmap_offset" "offset")))
           (if (< rc 0)
               (progn (drm-say-failed "a buffer" (- rc)) -1)
               (let ((m (host-dev-map (drm-fd d) offset size)))
                 (if (= m 0)
                     (progn (drm-say-failed "its mapping" (host-dev-errno)) -1)
                     (progn (setf (aref (drm-bytes d) i) size (aref (drm-map d) i) m
                                  (aref (drm-gpu d) i) (* (1+ i) +drm-slot+) (drm-nbos d) (1+ i))
                            i))))))))

(defun drm-object (d i k flags)
  "object K of the block's list at 256 (56 bytes each): buffer I, pinned at its address, with FLAGS"
  (declare (type i915-drm d) (type (unsigned-byte 8) i) (type (unsigned-byte 32) k) (type (unsigned-byte 64) flags))
  (let ((at (+ 256 (* k (kmd-sizeof "drm_i915_gem_exec_object2")))))
    (drm-put at "drm_i915_gem_exec_object2" "handle" (aref (drm-handle d) i))
    (drm-put at "drm_i915_gem_exec_object2" "offset" (aref (drm-gpu d) i))
    (drm-put at "drm_i915_gem_exec_object2" "flags" (logior (i915-kmd-const "EXEC_OBJECT_PINNED") flags))))

(defun i915-drm-exec (d bo dwords engine)
  "DWORDS of buffer BO run as a batch on ENGINE, every buffer pinned and written: 1, or 0 and why. The
   objects at 256 of the block (56 bytes each), BO first; execbuffer2 at 0"
  (declare (type i915-drm d) (type (unsigned-byte 8) bo) (type (unsigned-byte 32) dwords engine))
  (host-dev-arg-clear)
  (drm-object d bo 0 0)
  (let ((k 1))
    (declare (type (unsigned-byte 32) k))
    (dotimes (i (drm-nbos d))
      (when (/= i bo)
        (drm-object d i k (i915-kmd-const "EXEC_OBJECT_WRITE"))
        (setq k (1+ k))))
    (drm-put 0 "drm_i915_gem_execbuffer2" "buffers_ptr" (host-dev-arg-addr 256))
    (drm-put 0 "drm_i915_gem_execbuffer2" "buffer_count" k)
    (drm-put 0 "drm_i915_gem_execbuffer2" "batch_len" (* 4 dwords))
    (drm-put 0 "drm_i915_gem_execbuffer2" "flags"
             (logior engine (i915-kmd-const "I915_EXEC_NO_RELOC") (i915-kmd-const "I915_EXEC_BATCH_FIRST")))
    (drm-put 0 "drm_i915_gem_execbuffer2" "rsvd1" (drm-ctx d)))
  (let ((rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GEM_EXECBUFFER2"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0) (progn (drm-say-failed "the batch" (- rc)) 0) 1)))

(defun i915-drm-wait (d bo)
  "wait for buffer BO's work, at most one second: 1, or 0 and why"
  (declare (type i915-drm d) (type (unsigned-byte 8) bo))
  (host-dev-arg-clear)
  (drm-put 0 "drm_i915_gem_wait" "bo_handle" (aref (drm-handle d) bo))
  (drm-put 0 "drm_i915_gem_wait" "timeout_ns" 1000000000)
  (let ((rc (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_I915_GEM_WAIT"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0) (progn (drm-say-failed "the wait" (- rc)) 0) 1)))

(defun i915-drm-close (d)
  "every map unmapped, every buffer closed, the node closed"
  (declare (type i915-drm d))
  (dotimes (i (drm-nbos d))
    (host-dev-unmap (aref (drm-map d) i))
    (host-dev-arg-clear)
    (drm-put 0 "drm_gem_close" "handle" (aref (drm-handle d) i))
    (host-dev-ioctl (drm-fd d) (drm-ioctl "DRM_IOCTL_GEM_CLOSE")))
  (setf (drm-nbos d) 0)
  (when (>= (drm-fd d) 0) (host-dev-close (drm-fd d)) (setf (drm-fd d) -1))
  nil)

;;; ---- the reference kernel (ctil --eval) ---------------------------------------------------------------
;;;
;;; core's DEV-REF-OPEN and DEV-REF-IOCTL defined again: renderD128 is i915's node of the model's device, the
;;; others absent; each ioctl is printed with its struct and answered with fixed handles; a buffer's mmap
;;; offset is its handle times 1 MiB; a batch runs MI_STORE_DATA_IMM (to a pinned buffer) and ends at
;;; MI_BATCH_BUFFER_END, any other command refused.

(defvar *drm-trace* t "print each reference ioctl")
(defvar *drm-ref-handles* 0)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun drm-ioctl-named (request)
    (or (find request *i915-ioctls* :key (lambda (i) (i915-ioctl-number (first i) :freebsd)))
        (error "the reference kernel has no ioctl ~8,'0X" request)))
  (defun drm-trace-struct (base struct)
    (format t "~{ ~{~A=~X~}~}" (mapcar (lambda (f) (list (first f) (dev-ref-get (+ base (second f)) (min 8 (third f)))))
                                      (fourth (kmd-struct struct)))))
  (defun drm-ref-map-of (handle)
    "the reference map of the buffer HANDLE (its mmap offset handle * 1 MiB)"
    (or (find (* handle #x100000) *dev-maps* :key #'second) (error "buffer ~D is not mapped" handle)))
  (defun drm-ref-run (batch objects)
    "run BATCH's bytes as a batch buffer; OBJECTS ((gpu . bytes) ...) the pinned buffers"
    (let ((at 0))
      (labels ((dw (n) (let ((v 0)) (dotimes (i 4 v) (setq v (logior v (ash (aref batch (+ at (* 4 n) i)) (* 8 i)))))))
               (store (addr v)
                 (let ((o (find-if (lambda (o) (and (>= addr (car o)) (< addr (+ (car o) (length (cdr o)))))) objects)))
                   (unless o (error "MI_STORE_DATA_IMM to ~X, in no buffer given" addr))
                   (dotimes (i 4) (setf (aref (cdr o) (+ (- addr (car o)) i)) (ldb (byte 8 (* 8 i)) v))))))
        (loop
          (let* ((w (dw 0)) (names (i915-cmd-of w "render")))
            (cond ((member "MI_BATCH_BUFFER_END" names :test #'string=)
                   (when *drm-trace* (format t "  MI_BATCH_BUFFER_END~%"))
                   (return))
                  ((member "MI_NOOP" names :test #'string=) (incf at 4))
                  ((member "MI_STORE_DATA_IMM" names :test #'string=)
                   ;; "Store Qword" (bit 21): the "Immediate Data" whole, a qword at an 8-aligned address
                   (let ((addr (logior (logand (dw 1) #xFFFFFFFC) (ash (logand (dw 2) #xFFFF) 32)))
                         (qword (ldb (byte 1 21) w)) (len (+ 2 (ldb (byte 10 0) w))))
                     (unless (= len (+ 4 qword))
                       (error "MI_STORE_DATA_IMM of ~D dwords with Store Qword ~D" len qword))
                     (when (and (= qword 1) (/= (logand addr 7) 0))
                       (error "MI_STORE_DATA_IMM of a qword at ~X, not 8-aligned" addr))
                     (when *drm-trace*
                       (format t "  MI_STORE_DATA_IMM ~X <- ~8,'0X~:[~;~:* ~8,'0X~]~%" addr (dw 3) (and (= qword 1) (dw 4))))
                     (store addr (dw 3))
                     (when (= qword 1) (store (+ addr 4) (dw 4)))
                     (incf at (* 4 len))))
                  (t (error "the reference runs no command ~8,'0X (~{~A~^ ~})" w names)))))))))

(defun dev-ref-open (path n)
  (cond ((and (string= path "/dev/dri/renderD") (= n 128)) (format t "open ~A~D: fd 3~%" path n) 3)
        (t (setq *dev-errno* 2) -2)))

(defun dev-ref-ioctl (fd request)
  (let* ((i (drm-ioctl-named request)) (name (first i)) (struct (fifth i)))
    (when *drm-trace*
      (format t "ioctl ~A (~8,'0X) on fd ~D:" name request fd)
      (drm-trace-struct 0 struct)
      (terpri))
    (flet ((put (field v) (dev-ref-set (first (kmd-field struct field)) (second (kmd-field struct field)) v)))
      (cond ((string= name "DRM_IOCTL_VERSION")
             (let ((at (- (dev-ref-get (first (kmd-field struct "name")) 8) +dev-arg-base+)))
               (dotimes (k 4) (setf (aref *dev-arg* (+ at k)) (char-code (char "i915" k))))
               (setf (aref *dev-arg* (+ at 4)) 0)
               (put "name_len" 4)))
            ((string= name "DRM_IOCTL_I915_GETPARAM")
             (dev-ref-set (- (dev-ref-get 8 8) +dev-arg-base+) 4 (model-prop (i915-model) :device-id)))
            ((string= name "DRM_IOCTL_I915_GEM_CONTEXT_CREATE_EXT") (put "ctx_id" 1))
            ((string= name "DRM_IOCTL_I915_GEM_CREATE") (put "handle" (incf *drm-ref-handles*)))
            ((string= name "DRM_IOCTL_I915_GEM_MMAP_OFFSET") (put "offset" (* (dev-ref-get 0 4) #x100000)))
            ((string= name "DRM_IOCTL_I915_GEM_EXECBUFFER2")
             (let* ((n (dev-ref-get 8 4)) (base (- (dev-ref-get 0 8) +dev-arg-base+))
                    (objs (loop for k below n
                                collect (let ((at (+ base (* k (kmd-sizeof "drm_i915_gem_exec_object2")))))
                                          (when *drm-trace*
                                            (format t "  object ~D:" k)
                                            (drm-trace-struct at "drm_i915_gem_exec_object2")
                                            (terpri))
                                          (cons (dev-ref-get (+ at 24) 8)
                                                (cddr (drm-ref-map-of (dev-ref-get at 4))))))))
               (drm-ref-run (cdr (first objs)) objs)))))
    0))
