;;;; kmd.lisp - Linux's amdgpu DRM kernel interface: ioctl layouts, numbers and steps, with no Mesa, libdrm, ROCm or HSA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Everything a direct submission to Linux's amdgpu driver needs is described
;;;; here: the C layouts (LP64) of the ioctl structs, the ioctl numbers, and
;;;; the steps (open /dev/dri/renderD*, query AMDGPU_INFO, allocate a context,
;;;; create/mmap/VA-map GEM buffer objects, submit PM4 indirect buffers with
;;;; inline BO handles and optional syncobj, wait on WAIT_CS or syncobj, clean
;;;; up). The resolute (tools/ctil/resolute/amdgpu) gives only the OS system
;;;; calls over an 8 KiB argument block:
;;;;
;;;;   (host-amdgpu-open path n)          open PATH (and N when N >= 0): fd or -errno
;;;;   (host-amdgpu-open-env)             open KIT_AMDGPU_DEVICE, or -ENOENT
;;;;   (host-amdgpu-close fd)
;;;;   (host-amdgpu-ioctl fd request)     ioctl(FD, REQUEST, block): 0 or -errno
;;;;   (host-amdgpu-arg-clear) (host-amdgpu-arg-set32/64 off v)
;;;;   (host-amdgpu-arg-get32/64 off) (host-amdgpu-arg-addr off)
;;;;   (host-amdgpu-arg-is off text) (host-amdgpu-say-arg off n)
;;;;   (host-amdgpu-map fd offset size) (host-amdgpu-unmap map)
;;;;   (host-amdgpu-map-write32/64 map off v) (host-amdgpu-map-read32/64 map off)
;;;;   (host-amdgpu-errno) (host-amdgpu-say-errno e) (host-amdgpu-now-ns)
;;;;
;;;; Sources: Linux kernel UAPI include/uapi/drm/drm.h and
;;;; include/uapi/drm/amdgpu_drm.h [LNXAMDGPU-UAPI] (MIT). tests/isa/rdna/kmdlayout.lisp
;;;; checks every struct size, field offset, ioctl number and constant against
;;;; the system DRM headers; tests/isa/rdna/kmd.lisp runs the steps against the
;;;; Lisp reference kernel below.

(in-package :isa.rdna)

;;; ---- argument structs (LP64 Linux C layout) -----------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *amdgpu-structs* nil "((name size align ((field offset bytes) ...)) ...), newest first")

  (defun amdgpu-type-size (type)
    "a C type of the DRM UAPI, LP64 Linux: its size (= alignment), or a struct's"
    (case type
      ((:u32 :s32 :uint :int) 4)
      ((:u64 :s64 :ulong :size :ptr) 8)
      (t (let ((s (find type *amdgpu-structs* :key #'first :test #'string-equal)))
           (if s
               (second s)
               (error "amdgpu kmd: no C type ~S" type))))))

  (defun amdgpu-type-align (type)
    (let ((s (find type *amdgpu-structs* :key #'first :test #'string-equal)))
      (if s (third s) (amdgpu-type-size type))))

  (defun amdgpu-layout (fields)
    "(size align ((field offset bytes) ...)): C struct layout"
    (let ((at 0) (align 1) (out nil))
      (dolist (f fields)
        (destructuring-bind (name type &optional (count 1)) f
          (let ((a (amdgpu-type-align type)) (b (* count (amdgpu-type-size type))))
            (setq at (* a (ceiling at a)) align (max align a))
            (push (list (string-downcase (symbol-name name)) at b) out)
            (incf at b))))
      (list (* align (ceiling at align)) align (nreverse out))))

  (defun amdgpu-struct (name)
    (or (find name *amdgpu-structs* :key #'first :test #'string-equal)
        (error "amdgpu kmd: no struct ~A" name)))

  (defun amdgpu-field (struct field)
    "(offset bytes) of FIELD of STRUCT"
    (let ((f (find field (fourth (amdgpu-struct struct)) :key #'first :test #'string-equal)))
      (unless f
        (error "amdgpu kmd: struct ~A has no field ~A (fields: ~{~A~^ ~})" struct field
               (mapcar #'first (fourth (amdgpu-struct struct)))))
      (rest f))))

(defmacro defamdgpu-struct (name &rest fields)
  "a DRM UAPI struct, fields in header order: (field type [count])"
  (let ((l (amdgpu-layout fields)))
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *amdgpu-structs* (cons '(,(string-downcase (symbol-name name)) ,@l)
                                    (remove ,(string-downcase (symbol-name name)) *amdgpu-structs*
                                            :key #'first :test #'string=)))
       ',name)))

;; drm.h
(defamdgpu-struct drm_version
  (version_major :int) (version_minor :int) (version_patchlevel :int)
  (name_len :size) (name :ptr)
  (date_len :size) (date :ptr)
  (desc_len :size) (desc :ptr))
(defamdgpu-struct drm_gem_close (handle :u32) (pad :u32))
(defamdgpu-struct drm_syncobj_create (handle :u32) (flags :u32))
(defamdgpu-struct drm_syncobj_destroy (handle :u32) (pad :u32))
(defamdgpu-struct drm_syncobj_wait
  (handles :u64) (timeout_nsec :s64) (count_handles :u32) (flags :u32)
  (first_signaled :u32) (pad :u32) (deadline_nsec :u64))

;; amdgpu_drm.h
(defamdgpu-struct drm_amdgpu_gem_create_in
  (bo_size :u64) (alignment :u64) (domains :u64) (domain_flags :u64))
(defamdgpu-struct drm_amdgpu_gem_create_out (handle :u32) (_pad :u32))
(defamdgpu-struct drm_amdgpu_gem_mmap_in (handle :u32) (_pad :u32))
(defamdgpu-struct drm_amdgpu_gem_mmap_out (addr_ptr :u64))
(defamdgpu-struct drm_amdgpu_ctx_in (op :u32) (flags :u32) (ctx_id :u32) (priority :s32))
(defamdgpu-struct drm_amdgpu_ctx_out_alloc (ctx_id :u32) (_pad :u32))
(defamdgpu-struct drm_amdgpu_bo_list_in
  (operation :u32) (list_handle :u32) (bo_number :u32) (bo_info_size :u32) (bo_info_ptr :u64))
(defamdgpu-struct drm_amdgpu_bo_list_entry (bo_handle :u32) (bo_priority :u32))
(defamdgpu-struct drm_amdgpu_bo_list_out (list_handle :u32) (_pad :u32))
(defamdgpu-struct drm_amdgpu_cs_in
  (ctx_id :u32) (bo_list_handle :u32) (num_chunks :u32) (flags :u32) (chunks :u64))
(defamdgpu-struct drm_amdgpu_cs_out (handle :u64))
(defamdgpu-struct drm_amdgpu_cs_chunk (chunk_id :u32) (length_dw :u32) (chunk_data :u64))
(defamdgpu-struct drm_amdgpu_cs_chunk_ib
  (_pad :u32) (flags :u32) (va_start :u64) (ib_bytes :u32) (ip_type :u32) (ip_instance :u32) (ring :u32))
(defamdgpu-struct drm_amdgpu_cs_chunk_sem (handle :u32))
(defamdgpu-struct drm_amdgpu_info
  (return_pointer :u64) (return_size :u32) (query :u32)
  (arg0 :u32) (arg1 :u32) (arg2 :u32) (arg3 :u32))
(defamdgpu-struct drm_amdgpu_gem_va
  (handle :u32) (_pad :u32) (operation :u32) (flags :u32)
  (va_address :u64) (offset_in_bo :u64) (map_size :u64)
  (vm_timeline_point :u64) (vm_timeline_syncobj_out :u32) (num_syncobj_handles :u32)
  (input_fence_syncobj_handles :u64))
(defamdgpu-struct drm_amdgpu_wait_cs_in
  (handle :u64) (timeout :u64) (ip_type :u32) (ip_instance :u32) (ring :u32) (ctx_id :u32))
(defamdgpu-struct drm_amdgpu_wait_cs_out (status :u64))
(defamdgpu-struct drm_amdgpu_info_hw_ip
  (hw_ip_version_major :u32) (hw_ip_version_minor :u32) (capabilities_flags :u64)
  (ib_start_alignment :u32) (ib_size_alignment :u32) (available_rings :u32)
  (ip_discovery_version :u32) (userq_num_slots :u32))
(defamdgpu-struct drm_amdgpu_info_device
  (device_id :u32) (chip_rev :u32) (external_rev :u32) (pci_rev :u32)
  (family :u32) (num_shader_engines :u32) (num_shader_arrays_per_engine :u32) (gpu_counter_freq :u32)
  (max_engine_clock :u64) (max_memory_clock :u64)
  (cu_active_number :u32) (cu_ao_mask :u32) (cu_bitmap :u32 16)
  (enabled_rb_pipes_mask :u32) (num_rb_pipes :u32) (num_hw_gfx_contexts :u32) (pcie_gen :u32)
  (ids_flags :u64) (virtual_address_offset :u64) (virtual_address_max :u64)
  (virtual_address_alignment :u32) (pte_fragment_size :u32) (gart_page_size :u32) (ce_ram_size :u32)
  (vram_type :u32) (vram_bit_width :u32) (vce_harvest_config :u32) (gc_double_offchip_lds_buf :u32)
  (prim_buf_gpu_addr :u64) (pos_buf_gpu_addr :u64) (cntl_sb_buf_gpu_addr :u64) (param_buf_gpu_addr :u64)
  (prim_buf_size :u32) (pos_buf_size :u32) (cntl_sb_buf_size :u32) (param_buf_size :u32)
  (wave_front_size :u32) (num_shader_visible_vgprs :u32) (num_cu_per_sh :u32) (num_tcc_blocks :u32)
  (gs_vgt_table_depth :u32) (gs_prim_buffer_depth :u32) (max_gs_waves_per_vgt :u32) (pcie_num_lanes :u32)
  (cu_ao_bitmap :u32 16)
  (high_va_offset :u64) (high_va_max :u64)
  (pa_sc_tile_steering_override :u32)
  (tcc_disabled_mask :u64) (min_engine_clock :u64) (min_memory_clock :u64)
  (tcp_cache_size :u32) (num_sqc_per_wgp :u32) (sqc_data_cache_size :u32) (sqc_inst_cache_size :u32)
  (gl1c_cache_size :u32) (gl2c_cache_size :u32) (mall_size :u64)
  (enabled_rb_pipes_mask_hi :u32) (shadow_size :u32) (shadow_alignment :u32)
  (csa_size :u32) (csa_alignment :u32) (userq_ip_mask :u32) (pad :u32))

;;; ---- ioctl numbers and constants ----------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun amdgpu-ioc (dir type nr size)
    "Linux _IOC (asm-generic/ioctl.h): DIR (:w 1, :r 2, :rw 3) << 30 | SIZE << 16 | TYPE << 8 | NR"
    (logior (ash (ecase dir (:w 1) (:r 2) (:rw 3)) 30) (ash size 16) (ash type 8) nr))

  (defparameter *amdgpu-ioctls*
    ;; (name dir type nr struct): DRM_IOCTL_BASE = 'd' (#x64), DRM_COMMAND_BASE = #x40.
    ;; Union ioctls use the largest member struct (which matches sizeof(union ...)).
    '(("DRM_IOCTL_VERSION"           :rw #x64 #x00 "drm_version")
      ("DRM_IOCTL_GEM_CLOSE"         :w  #x64 #x09 "drm_gem_close")
      ("DRM_IOCTL_SYNCOBJ_CREATE"    :rw #x64 #xBF "drm_syncobj_create")
      ("DRM_IOCTL_SYNCOBJ_DESTROY"   :rw #x64 #xC0 "drm_syncobj_destroy")
      ("DRM_IOCTL_SYNCOBJ_WAIT"      :rw #x64 #xC3 "drm_syncobj_wait")
      ("DRM_IOCTL_AMDGPU_GEM_CREATE" :rw #x64 #x40 "drm_amdgpu_gem_create_in")
      ("DRM_IOCTL_AMDGPU_GEM_MMAP"   :rw #x64 #x41 "drm_amdgpu_gem_mmap_in")
      ("DRM_IOCTL_AMDGPU_CTX"        :rw #x64 #x42 "drm_amdgpu_ctx_in")
      ("DRM_IOCTL_AMDGPU_BO_LIST"    :rw #x64 #x43 "drm_amdgpu_bo_list_in")
      ("DRM_IOCTL_AMDGPU_CS"         :rw #x64 #x44 "drm_amdgpu_cs_in")
      ("DRM_IOCTL_AMDGPU_INFO"       :w  #x64 #x45 "drm_amdgpu_info")
      ("DRM_IOCTL_AMDGPU_GEM_VA"     :w  #x64 #x48 "drm_amdgpu_gem_va")
      ("DRM_IOCTL_AMDGPU_WAIT_CS"    :rw #x64 #x49 "drm_amdgpu_wait_cs_in"))
    "the DRM and amdgpu ioctls")

  (defun amdgpu-ioctl-number (name)
    (let ((i (or (assoc name *amdgpu-ioctls* :test #'string=)
                 (error "amdgpu kmd: no ioctl ~A" name))))
      (amdgpu-ioc (second i) (third i) (fourth i) (second (amdgpu-struct (fifth i))))))

  (defparameter *amdgpu-constants*
    '(;; memory domains
      ("AMDGPU_GEM_DOMAIN_CPU" #x1)
      ("AMDGPU_GEM_DOMAIN_GTT" #x2)
      ("AMDGPU_GEM_DOMAIN_VRAM" #x4)
      ;; GEM create flags
      ("AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED" #x1)
      ("AMDGPU_GEM_CREATE_NO_CPU_ACCESS" #x2)
      ("AMDGPU_GEM_CREATE_CPU_GTT_USWC" #x4)
      ("AMDGPU_GEM_CREATE_VRAM_CLEARED" #x8)
      ("AMDGPU_GEM_CREATE_COHERENT" #x2000)
      ("AMDGPU_GEM_CREATE_UNCACHED" #x4000)
      ;; ctx ops
      ("AMDGPU_CTX_OP_ALLOC_CTX" 1)
      ("AMDGPU_CTX_OP_FREE_CTX" 2)
      ("AMDGPU_CTX_PRIORITY_NORMAL" 0)
      ;; BO list ops
      ("AMDGPU_BO_LIST_OP_CREATE" 0)
      ("AMDGPU_BO_LIST_OP_DESTROY" 1)
      ;; VA ops & flags
      ("AMDGPU_VA_OP_MAP" 1)
      ("AMDGPU_VA_OP_UNMAP" 2)
      ("AMDGPU_VM_PAGE_READABLE" #x2)
      ("AMDGPU_VM_PAGE_WRITEABLE" #x4)
      ("AMDGPU_VM_PAGE_EXECUTABLE" #x8)
      ("AMDGPU_VM_MTYPE_NC" #x20)
      ("AMDGPU_VM_MTYPE_UC" #x80)
      ;; HW IP types
      ("AMDGPU_HW_IP_GFX" 0)
      ("AMDGPU_HW_IP_COMPUTE" 1)
      ("AMDGPU_HW_IP_DMA" 2)
      ;; CS chunk IDs
      ("AMDGPU_CHUNK_ID_IB" #x01)
      ("AMDGPU_CHUNK_ID_SYNCOBJ_IN" #x04)
      ("AMDGPU_CHUNK_ID_SYNCOBJ_OUT" #x05)
      ("AMDGPU_CHUNK_ID_BO_HANDLES" #x06)
      ;; IB flags
      ("AMDGPU_IB_FLAG_EMIT_MEM_SYNC" #x40)
      ;; INFO queries
      ("AMDGPU_INFO_HW_IP_INFO" #x02)
      ("AMDGPU_INFO_TIMESTAMP" #x05)
      ("AMDGPU_INFO_DEV_INFO" #x16)
      ;; syncobj wait flags
      ("DRM_SYNCOBJ_WAIT_FLAGS_WAIT_ALL" #x1)
      ;; families
      ("AMDGPU_FAMILY_NV" 143)
      ("AMDGPU_FAMILY_VGH" 144))
    "the DRM and amdgpu constants")

  (defun amdgpu-constant (name)
    (or (second (assoc name *amdgpu-constants* :test #'string=))
        (error "amdgpu kmd: no constant ~A" name))))

(defmacro amdgpu-ioctl (name) (amdgpu-ioctl-number name))
(defmacro amdgpu-const (name) (amdgpu-constant name))
(defmacro amdgpu-sizeof (struct) (second (amdgpu-struct struct)))
(defmacro amdgpu-off (struct field) (first (amdgpu-field struct field)))

(defmacro amdgpu-put (base struct field value)
  (destructuring-bind (off bytes) (amdgpu-field struct field)
    (ecase bytes
      (4 `(host-amdgpu-arg-set32 (+ ,base ,off) ,value))
      (8 `(host-amdgpu-arg-set64 (+ ,base ,off) ,value)))))

(defmacro amdgpu-get (base struct field)
  (destructuring-bind (off bytes) (amdgpu-field struct field)
    (ecase bytes
      (4 `(host-amdgpu-arg-get32 (+ ,base ,off)))
      (8 `(host-amdgpu-arg-get64 (+ ,base ,off))))))

;;; ---- the resolute's primitives and the Lisp reference kernel ------------------------------------

(defvar *amdgpu-ref-mode* :none "the reference kernel mode: :none or :amdgpu")
(defvar *amdgpu-ref-arg* (make-array 8192 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *amdgpu-ref-errno* 0)
(defvar *amdgpu-ref-maps* nil "((map-id . byte-array) ...)")
(defvar *amdgpu-ref-next-bo* 0)
(defvar *amdgpu-ref-seq* 0)
(defvar *amdgpu-ref-trace* t "print each reference ioctl")
(defparameter +amdgpu-ref-arg-base+ #x7f0000000000)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun amdgpu-ref-get (off bytes)
    (let ((v 0))
      (dotimes (i bytes v) (setq v (logior v (ash (aref *amdgpu-ref-arg* (+ off i)) (* 8 i)))))))
  (defun amdgpu-ref-set (off bytes v)
    (dotimes (i bytes) (setf (aref *amdgpu-ref-arg* (+ off i)) (ldb (byte 8 (* 8 i)) v))))
  (defun amdgpu-ioctl-named (request)
    (or (find request *amdgpu-ioctls* :key (lambda (i) (amdgpu-ioctl-number (first i))))
        (error "amdgpu reference kernel: unknown ioctl ~8,'0X" request)))
  (defun amdgpu-trace-struct (base struct)
    (format t "~{ ~{~A=~X~}~}"
            (mapcar (lambda (f) (list (first f) (amdgpu-ref-get (+ base (second f)) (min 8 (third f)))))
                    (fourth (amdgpu-struct struct))))))

(defun amdgpu-ref-ioctl (fd request)
  "the Lisp reference kernel for ctil --eval tests"
  (let* ((i (amdgpu-ioctl-named request)) (name (first i)) (struct (fifth i)))
    (when *amdgpu-ref-trace*
      (format t "ioctl ~A (~8,'0X) on fd ~D:" name request fd)
      (amdgpu-trace-struct 0 struct)
      (terpri))
    (flet ((put (s base field v)
             (let ((f (amdgpu-field s field)))
               (amdgpu-ref-set (+ base (first f)) (second f) v))))
      (cond
        ((string= name "DRM_IOCTL_VERSION")
         (let ((at (- (amdgpu-ref-get (first (amdgpu-field struct "name")) 8) +amdgpu-ref-arg-base+))
               (driver (if (eq *amdgpu-ref-mode* :amdgpu) "amdgpu" "i915")))
           (dotimes (k (length driver)) (setf (aref *amdgpu-ref-arg* (+ at k)) (char-code (char driver k))))
           (setf (aref *amdgpu-ref-arg* (+ at (length driver))) 0)
           (put struct 0 "name_len" (length driver))))
        ((string= name "DRM_IOCTL_AMDGPU_INFO")
         (let ((ptr (- (amdgpu-ref-get (first (amdgpu-field struct "return_pointer")) 8) +amdgpu-ref-arg-base+))
               (q (amdgpu-ref-get (first (amdgpu-field struct "query")) 4)))
           (cond ((= q (amdgpu-const "AMDGPU_INFO_DEV_INFO"))
                  ;; Van Gogh / Sephiroth (Steam Deck OLED, gfx1033) reference identity
                  (put "drm_amdgpu_info_device" ptr "device_id" #x1435)
                  (put "drm_amdgpu_info_device" ptr "chip_rev" 0)
                  (put "drm_amdgpu_info_device" ptr "external_rev" #x28)
                  (put "drm_amdgpu_info_device" ptr "family" 144)
                  (put "drm_amdgpu_info_device" ptr "gpu_counter_freq" 100000)
                  (put "drm_amdgpu_info_device" ptr "cu_active_number" 8)
                  (put "drm_amdgpu_info_device" ptr "virtual_address_offset" #x00200000)
                  (put "drm_amdgpu_info_device" ptr "virtual_address_max" #x1000000000)
                  (put "drm_amdgpu_info_device" ptr "virtual_address_alignment" 4096)
                  (put "drm_amdgpu_info_device" ptr "wave_front_size" 32))
                 ((= q (amdgpu-const "AMDGPU_INFO_HW_IP_INFO"))
                  (put "drm_amdgpu_info_hw_ip" ptr "hw_ip_version_major" 10)
                  (put "drm_amdgpu_info_hw_ip" ptr "hw_ip_version_minor" 3)
                  (put "drm_amdgpu_info_hw_ip" ptr "ib_start_alignment" 32)
                  (put "drm_amdgpu_info_hw_ip" ptr "ib_size_alignment" 32)
                  (put "drm_amdgpu_info_hw_ip" ptr "available_rings" #x0F)
                  (put "drm_amdgpu_info_hw_ip" ptr "ip_discovery_version" #x0A0301))
                 ((= q (amdgpu-const "AMDGPU_INFO_TIMESTAMP"))
                  (amdgpu-ref-set ptr 8 1000000)))))
        ((string= name "DRM_IOCTL_AMDGPU_CTX")
         (when (= (amdgpu-ref-get 0 4) (amdgpu-const "AMDGPU_CTX_OP_ALLOC_CTX"))
           (put "drm_amdgpu_ctx_out_alloc" 0 "ctx_id" 1)))
        ((string= name "DRM_IOCTL_AMDGPU_GEM_CREATE")
         (incf *amdgpu-ref-next-bo*)
         (put "drm_amdgpu_gem_create_out" 0 "handle" *amdgpu-ref-next-bo*))
        ((string= name "DRM_IOCTL_AMDGPU_GEM_MMAP")
         (let ((h (amdgpu-ref-get 0 4)))
           (put "drm_amdgpu_gem_mmap_out" 0 "addr_ptr" (* #x10000 h))))
        ((string= name "DRM_IOCTL_AMDGPU_CS")
         (incf *amdgpu-ref-seq*)
         (put "drm_amdgpu_cs_out" 0 "handle" *amdgpu-ref-seq*))
        ((string= name "DRM_IOCTL_AMDGPU_WAIT_CS")
         (put "drm_amdgpu_wait_cs_out" 0 "status" 0))
        ((string= name "DRM_IOCTL_SYNCOBJ_CREATE")
         (put "drm_syncobj_create" 0 "handle" 1))))
    0))

(defhost host-amdgpu-open ((path string) (n s32)) s32
  (declare (ignore path n))
  (if (eq *amdgpu-ref-mode* :amdgpu) 4 -2))
(defhost host-amdgpu-open-env () s32 -2)
(defhost host-amdgpu-close ((fd s32)) nil (declare (ignore fd)) nil)
(defhost host-amdgpu-ioctl ((fd s32) (request u64)) s32 (amdgpu-ref-ioctl fd request))
(defhost host-amdgpu-arg-clear () nil (fill *amdgpu-ref-arg* 0) nil)
(defhost host-amdgpu-arg-set32 ((off u32) (v u32)) nil (amdgpu-ref-set off 4 v) nil)
(defhost host-amdgpu-arg-set64 ((off u32) (v u64)) nil (amdgpu-ref-set off 8 v) nil)
(defhost host-amdgpu-arg-get32 ((off u32)) u32 (amdgpu-ref-get off 4))
(defhost host-amdgpu-arg-get64 ((off u32)) u64 (amdgpu-ref-get off 8))
(defhost host-amdgpu-arg-addr ((off u32)) u64 (+ +amdgpu-ref-arg-base+ off))
(defhost host-amdgpu-arg-is ((off u32) (text string)) u32
  (if (and (every (lambda (c k) (= (char-code c) (aref *amdgpu-ref-arg* (+ off k)))) text
                  (loop for k below (length text) collect k))
           (= (aref *amdgpu-ref-arg* (+ off (length text))) 0))
      1 0))
(defhost host-amdgpu-map ((fd s32) (offset u64) (size u64)) u32
  (declare (ignore fd))
  (when *amdgpu-ref-trace* (format t "mmap at ~X, ~D bytes~%" offset size))
  (push (cons (1+ (length *amdgpu-ref-maps*))
              (make-array size :element-type '(unsigned-byte 8) :initial-element 0))
        *amdgpu-ref-maps*)
  (length *amdgpu-ref-maps*))
(defhost host-amdgpu-unmap ((map u32)) nil (declare (ignore map)) nil)
(defhost host-amdgpu-map-write32 ((map u32) (off u64) (v u32)) nil
  (let ((m (cdr (assoc map *amdgpu-ref-maps*))))
    (dotimes (i 4) (setf (aref m (+ off i)) (ldb (byte 8 (* 8 i)) v))))
  nil)
(defhost host-amdgpu-map-write64 ((map u32) (off u64) (v u64)) nil
  (let ((m (cdr (assoc map *amdgpu-ref-maps*))))
    (dotimes (i 8) (setf (aref m (+ off i)) (ldb (byte 8 (* 8 i)) v))))
  nil)
(defhost host-amdgpu-map-read32 ((map u32) (off u64)) u32
  (let ((m (cdr (assoc map *amdgpu-ref-maps*))) (v 0))
    (dotimes (i 4 v) (setq v (logior v (ash (aref m (+ off i)) (* 8 i)))))))
(defhost host-amdgpu-map-read64 ((map u32) (off u64)) u64
  (let ((m (cdr (assoc map *amdgpu-ref-maps*))) (v 0))
    (dotimes (i 8 v) (setq v (logior v (ash (aref m (+ off i)) (* 8 i)))))))
(defhost host-amdgpu-errno () s32 *amdgpu-ref-errno*)
(defhost host-amdgpu-say-errno ((e s32)) nil
  (host-write-string (if (= e 2) "No such file or directory" "an error")) nil)
(defhost host-amdgpu-say-arg ((off u32) (n u32)) nil
  (dotimes (k n) (host-write-string (string (code-char (aref *amdgpu-ref-arg* (+ off k)))))) nil)
(defhost host-amdgpu-now-ns () u64 1000000000)

;;; ---- device state and operations ----------------------------------------------------------------

(defconstant +amdgpu-max-bos+ 16)

(defstruct (amdgpu (:conc-name amdgpu-))
  (fd -1 :type (signed-byte 32))
  (ctx 0 :type u32)
  (syncobj 0 :type u32)
  (device-id 0 :type u32)
  (family 0 :type u32)
  (chip-rev 0 :type u32)
  (external-rev 0 :type u32)
  (cu-count 0 :type u32)
  (wave-size 32 :type u32)
  (gpu-counter-freq 0 :type u32)
  (gc-major 0 :type u32)
  (gc-minor 0 :type u32)
  (ip-disc-ver 0 :type u32)
  (ib-start-align 32 :type u32)
  (ib-size-align 32 :type u32)
  (compute-rings 0 :type u32)
  (va-align 4096 :type u64)
  (va-next #x10000000 :type u64)
  (va-max #x1000000000 :type u64)
  (seq 0 :type u64)
  (nbos 0 :type u8)
  (bo-alive (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (16)))
  (bo-handle (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16)))
  (bo-va (make-array 16 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (16)))
  (bo-bytes (make-array 16 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (16)))
  (bo-map (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16))))

(defun amdgpu-say-failed (what e)
  (declare (type (signed-byte 32) e))
  (host-write-string "amdgpu: ")
  (host-write-string what)
  (host-write-string ": ")
  (host-amdgpu-say-errno e)
  (host-write-string " (errno ")
  (host-write-dec e)
  (host-write-string ")")
  (host-newline))

(defun amdgpu-driver-is-amdgpu (fd)
  "DRM_IOCTL_VERSION on FD: 1 when the DRM driver name is \"amdgpu\""
  (declare (type (signed-byte 32) fd))
  (host-amdgpu-arg-clear)
  (amdgpu-put 0 "drm_version" "name_len" 64)
  (amdgpu-put 0 "drm_version" "name" (host-amdgpu-arg-addr 256))
  (if (and (= (host-amdgpu-ioctl fd (amdgpu-ioctl "DRM_IOCTL_VERSION")) 0)
           (= (host-amdgpu-arg-is 256 "amdgpu") 1))
      1 0))

(defun amdgpu-open (g)
  "open KIT_AMDGPU_DEVICE if set, else the first /dev/dri/renderD128..191 owned by amdgpu -> 1 or 0"
  (declare (type amdgpu g))
  (let ((fd (host-amdgpu-open-env)) (found 0))
    (declare (type (signed-byte 32) fd) (type u8 found))
    (when (>= fd 0)
      (if (= (amdgpu-driver-is-amdgpu fd) 1)
          (setf (amdgpu-fd g) fd found 1)
          (host-amdgpu-close fd)))
    (dotimes (i 64)
      (when (= found 0)
        (setq fd (host-amdgpu-open "/dev/dri/renderD" (+ 128 i)))
        (when (>= fd 0)
          (if (= (amdgpu-driver-is-amdgpu fd) 1)
              (setf (amdgpu-fd g) fd found 1)
              (host-amdgpu-close fd)))))
    (when (= found 0)
      (host-write-string "amdgpu: no render node of the amdgpu driver among /dev/dri/renderD128 to renderD191")
      (host-newline))
    found))

(defun amdgpu-query-info (g)
  "query AMDGPU_INFO_DEV_INFO and AMDGPU_INFO_HW_IP_INFO (compute) -> 1 or 0"
  (declare (type amdgpu g))
  (host-amdgpu-arg-clear)
  (amdgpu-put 0 "drm_amdgpu_info" "return_pointer" (host-amdgpu-arg-addr 256))
  (amdgpu-put 0 "drm_amdgpu_info" "return_size" (amdgpu-sizeof "drm_amdgpu_info_device"))
  (amdgpu-put 0 "drm_amdgpu_info" "query" (amdgpu-const "AMDGPU_INFO_DEV_INFO"))
  (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_INFO"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0)
        (progn (amdgpu-say-failed "AMDGPU_INFO_DEV_INFO" (- rc)) 0)
        (progn
          (setf (amdgpu-device-id g) (amdgpu-get 256 "drm_amdgpu_info_device" "device_id")
                (amdgpu-chip-rev g) (amdgpu-get 256 "drm_amdgpu_info_device" "chip_rev")
                (amdgpu-external-rev g) (amdgpu-get 256 "drm_amdgpu_info_device" "external_rev")
                (amdgpu-family g) (amdgpu-get 256 "drm_amdgpu_info_device" "family")
                (amdgpu-cu-count g) (amdgpu-get 256 "drm_amdgpu_info_device" "cu_active_number")
                (amdgpu-gpu-counter-freq g) (amdgpu-get 256 "drm_amdgpu_info_device" "gpu_counter_freq")
                (amdgpu-wave-size g) (amdgpu-get 256 "drm_amdgpu_info_device" "wave_front_size")
                (amdgpu-va-max g) (amdgpu-get 256 "drm_amdgpu_info_device" "virtual_address_max"))
          (let ((va-off (amdgpu-get 256 "drm_amdgpu_info_device" "virtual_address_offset"))
                (va-al (amdgpu-get 256 "drm_amdgpu_info_device" "virtual_address_alignment")))
            (declare (type u64 va-off) (type u32 va-al))
            (setf (amdgpu-va-align g) (if (> va-al 65536) va-al 65536))
            ;; start allocating VAs at max(virtual_address_offset, 256 MiB) to stay clear of reserved low VA
            (setf (amdgpu-va-next g) (if (> va-off #x10000000) va-off #x10000000)))
          ;; query compute HW IP info
          (host-amdgpu-arg-clear)
          (amdgpu-put 0 "drm_amdgpu_info" "return_pointer" (host-amdgpu-arg-addr 256))
          (amdgpu-put 0 "drm_amdgpu_info" "return_size" (amdgpu-sizeof "drm_amdgpu_info_hw_ip"))
          (amdgpu-put 0 "drm_amdgpu_info" "query" (amdgpu-const "AMDGPU_INFO_HW_IP_INFO"))
          (amdgpu-put 0 "drm_amdgpu_info" "arg0" (amdgpu-const "AMDGPU_HW_IP_COMPUTE"))
          (amdgpu-put 0 "drm_amdgpu_info" "arg1" 0)
          (setq rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_INFO")))
          (if (< rc 0)
              (progn (amdgpu-say-failed "AMDGPU_INFO_HW_IP_INFO" (- rc)) 0)
              (progn
                (setf (amdgpu-gc-major g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "hw_ip_version_major")
                      (amdgpu-gc-minor g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "hw_ip_version_minor")
                      (amdgpu-ib-start-align g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "ib_start_alignment")
                      (amdgpu-ib-size-align g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "ib_size_alignment")
                      (amdgpu-compute-rings g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "available_rings")
                      (amdgpu-ip-disc-ver g) (amdgpu-get 256 "drm_amdgpu_info_hw_ip" "ip_discovery_version"))
                1))))))

(defun amdgpu-ctx-create (g)
  "allocate an amdgpu DRM context (DRM_IOCTL_AMDGPU_CTX) -> 1 or 0"
  (declare (type amdgpu g))
  (host-amdgpu-arg-clear)
  (amdgpu-put 0 "drm_amdgpu_ctx_in" "op" (amdgpu-const "AMDGPU_CTX_OP_ALLOC_CTX"))
  (amdgpu-put 0 "drm_amdgpu_ctx_in" "priority" (amdgpu-const "AMDGPU_CTX_PRIORITY_NORMAL"))
  (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_CTX"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0)
        (progn (amdgpu-say-failed "CTX_ALLOC" (- rc)) 0)
        (progn (setf (amdgpu-ctx g) (amdgpu-get 0 "drm_amdgpu_ctx_out_alloc" "ctx_id")) 1))))

(defun amdgpu-ctx-destroy (g)
  (declare (type amdgpu g))
  (when (/= (amdgpu-ctx g) 0)
    (host-amdgpu-arg-clear)
    (amdgpu-put 0 "drm_amdgpu_ctx_in" "op" (amdgpu-const "AMDGPU_CTX_OP_FREE_CTX"))
    (amdgpu-put 0 "drm_amdgpu_ctx_in" "ctx_id" (amdgpu-ctx g))
    (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_CTX"))
    (setf (amdgpu-ctx g) 0))
  nil)

(defun amdgpu-syncobj-create (g)
  "create a DRM syncobj for fence waits -> 1 or 0"
  (declare (type amdgpu g))
  (host-amdgpu-arg-clear)
  (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_SYNCOBJ_CREATE"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0)
        (progn (amdgpu-say-failed "SYNCOBJ_CREATE" (- rc)) 0)
        (progn (setf (amdgpu-syncobj g) (amdgpu-get 0 "drm_syncobj_create" "handle")) 1))))

(defun amdgpu-syncobj-destroy (g)
  (declare (type amdgpu g))
  (when (/= (amdgpu-syncobj g) 0)
    (host-amdgpu-arg-clear)
    (amdgpu-put 0 "drm_syncobj_destroy" "handle" (amdgpu-syncobj g))
    (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_SYNCOBJ_DESTROY"))
    (setf (amdgpu-syncobj g) 0))
  nil)

(defun amdgpu-align-up (v align)
  (declare (type u64 v align))
  (let ((rem (mod v align)))
    (if (= rem 0) v (+ v (- align rem)))))

(defun amdgpu-bo-alloc (g size domains create-flags vm-flags)
  "allocate a GEM BO, mmap it, and map it into the GPU VM at a page-aligned 64-bit VA -> BO slot (0..15), or -1"
  (declare (type amdgpu g) (type u64 size domains create-flags) (type u32 vm-flags))
  (let ((slot -1) (asize (amdgpu-align-up size 4096)) (rc 0) (handle 0) (mmap-off 0) (va 0) (m 0))
    (declare (type (signed-byte 32) slot rc) (type u64 asize mmap-off va) (type u32 handle m))
    (dotimes (i +amdgpu-max-bos+)
      (when (and (< slot 0) (= (aref (amdgpu-bo-alive g) i) 0))
        (setq slot i)))
    (if (< slot 0)
        (progn (host-write-string "amdgpu: more than 16 active BOs") (host-newline) -1)
        (progn
          ;; 1. GEM_CREATE
          (host-amdgpu-arg-clear)
          (amdgpu-put 0 "drm_amdgpu_gem_create_in" "bo_size" asize)
          (amdgpu-put 0 "drm_amdgpu_gem_create_in" "alignment" 4096)
          (amdgpu-put 0 "drm_amdgpu_gem_create_in" "domains" domains)
          (amdgpu-put 0 "drm_amdgpu_gem_create_in" "domain_flags" create-flags)
          (setq rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_GEM_CREATE")))
          (if (< rc 0)
              (progn (amdgpu-say-failed "GEM_CREATE" (- rc)) -1)
              (progn
                (setq handle (amdgpu-get 0 "drm_amdgpu_gem_create_out" "handle"))
                ;; 2. GEM_MMAP -> mmap offset
                (host-amdgpu-arg-clear)
                (amdgpu-put 0 "drm_amdgpu_gem_mmap_in" "handle" handle)
                (setq rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_GEM_MMAP")))
                (if (< rc 0)
                    (progn (amdgpu-say-failed "GEM_MMAP" (- rc)) -1)
                    (progn
                      (setq mmap-off (amdgpu-get 0 "drm_amdgpu_gem_mmap_out" "addr_ptr"))
                      (setq m (host-amdgpu-map (amdgpu-fd g) mmap-off asize))
                      (if (= m 0)
                          (progn (amdgpu-say-failed "mmap" (host-amdgpu-errno)) -1)
                          (progn
                            ;; 3. GEM_VA map into GPU virtual address space
                            (setq va (amdgpu-align-up (amdgpu-va-next g) (amdgpu-va-align g)))
                            (setf (amdgpu-va-next g) (amdgpu-align-up (+ va asize) (amdgpu-va-align g)))
                            (host-amdgpu-arg-clear)
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "handle" handle)
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "operation" (amdgpu-const "AMDGPU_VA_OP_MAP"))
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "flags" vm-flags)
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "va_address" va)
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "offset_in_bo" 0)
                            (amdgpu-put 0 "drm_amdgpu_gem_va" "map_size" asize)
                            (setq rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_GEM_VA")))
                            (if (< rc 0)
                                (progn (host-amdgpu-unmap m) (amdgpu-say-failed "GEM_VA(MAP)" (- rc)) -1)
                                (progn
                                  (setf (aref (amdgpu-bo-alive g) slot) 1
                                        (aref (amdgpu-bo-handle g) slot) handle
                                        (aref (amdgpu-bo-va g) slot) va
                                        (aref (amdgpu-bo-bytes g) slot) asize
                                        (aref (amdgpu-bo-map g) slot) m)
                                  (when (>= slot (amdgpu-nbos g))
                                    (setf (amdgpu-nbos g) (+ slot 1)))
                                  slot))))))))))))

(defun amdgpu-bo-free (g slot)
  "unmap CPU mapping, unmap GPU VA, and GEM_CLOSE BO SLOT"
  (declare (type amdgpu g) (type (signed-byte 32) slot))
  (when (and (>= slot 0) (< slot +amdgpu-max-bos+) (= (aref (amdgpu-bo-alive g) slot) 1))
    (let ((handle (aref (amdgpu-bo-handle g) slot))
          (va (aref (amdgpu-bo-va g) slot))
          (sz (aref (amdgpu-bo-bytes g) slot))
          (m (aref (amdgpu-bo-map g) slot)))
      (declare (type u32 handle m) (type u64 va sz))
      (host-amdgpu-unmap m)
      (host-amdgpu-arg-clear)
      (amdgpu-put 0 "drm_amdgpu_gem_va" "handle" handle)
      (amdgpu-put 0 "drm_amdgpu_gem_va" "operation" (amdgpu-const "AMDGPU_VA_OP_UNMAP"))
      (amdgpu-put 0 "drm_amdgpu_gem_va" "va_address" va)
      (amdgpu-put 0 "drm_amdgpu_gem_va" "offset_in_bo" 0)
      (amdgpu-put 0 "drm_amdgpu_gem_va" "map_size" sz)
      (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_GEM_VA"))
      (host-amdgpu-arg-clear)
      (amdgpu-put 0 "drm_gem_close" "handle" handle)
      (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_GEM_CLOSE"))
      (setf (aref (amdgpu-bo-alive g) slot) 0
            (aref (amdgpu-bo-handle g) slot) 0
            (aref (amdgpu-bo-va g) slot) 0
            (aref (amdgpu-bo-bytes g) slot) 0
            (aref (amdgpu-bo-map g) slot) 0)))
  nil)

(defun amdgpu-submit (g ip-type ring ib-slot ib-dwords ib-flags)
  "submit IB-DWORDS dwords of BO IB-SLOT to IP-TYPE/RING with inline BO_HANDLES (every alive BO) and
   optional SYNCOBJ_OUT -> 1 (AMDGPU-SEQ holds the fence sequence), or 0"
  (declare (type amdgpu g) (type u32 ip-type ring ib-dwords ib-flags) (type (signed-byte 32) ib-slot))
  ;; Argument block layout (8 KiB):
  ;;   0    drm_amdgpu_cs_in (24)
  ;;   64   u64 chunk_ptrs[3] (24)
  ;;   128  drm_amdgpu_cs_chunk[0] (IB, 16)
  ;;   144  drm_amdgpu_cs_chunk[1] (BO_HANDLES, 16)
  ;;   160  drm_amdgpu_cs_chunk[2] (SYNCOBJ_OUT, 16)
  ;;   256  drm_amdgpu_cs_chunk_ib (32)
  ;;   320  drm_amdgpu_bo_list_in (24)
  ;;   384  drm_amdgpu_cs_chunk_sem (4)
  ;;   512  drm_amdgpu_bo_list_entry[16] (128)
  (host-amdgpu-arg-clear)
  (let ((nbo 0) (nchunks 2))
    (declare (type u32 nbo nchunks))
    (dotimes (i +amdgpu-max-bos+)
      (when (= (aref (amdgpu-bo-alive g) i) 1)
        (let ((off (+ 512 (* nbo 8))))
          (declare (type u32 off))
          (amdgpu-put off "drm_amdgpu_bo_list_entry" "bo_handle" (aref (amdgpu-bo-handle g) i))
          (amdgpu-put off "drm_amdgpu_bo_list_entry" "bo_priority" 0))
        (setq nbo (+ nbo 1))))
    ;; chunk 0: IB
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "flags" ib-flags)
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "va_start" (aref (amdgpu-bo-va g) ib-slot))
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "ib_bytes" (* 4 ib-dwords))
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "ip_type" ip-type)
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "ip_instance" 0)
    (amdgpu-put 256 "drm_amdgpu_cs_chunk_ib" "ring" ring)
    (amdgpu-put 128 "drm_amdgpu_cs_chunk" "chunk_id" (amdgpu-const "AMDGPU_CHUNK_ID_IB"))
    (amdgpu-put 128 "drm_amdgpu_cs_chunk" "length_dw" (floor (amdgpu-sizeof "drm_amdgpu_cs_chunk_ib") 4))
    (amdgpu-put 128 "drm_amdgpu_cs_chunk" "chunk_data" (host-amdgpu-arg-addr 256))
    ;; chunk 1: BO_HANDLES
    (amdgpu-put 320 "drm_amdgpu_bo_list_in" "operation" 0)
    (amdgpu-put 320 "drm_amdgpu_bo_list_in" "list_handle" 0)
    (amdgpu-put 320 "drm_amdgpu_bo_list_in" "bo_number" nbo)
    (amdgpu-put 320 "drm_amdgpu_bo_list_in" "bo_info_size" (amdgpu-sizeof "drm_amdgpu_bo_list_entry"))
    (amdgpu-put 320 "drm_amdgpu_bo_list_in" "bo_info_ptr" (host-amdgpu-arg-addr 512))
    (amdgpu-put 144 "drm_amdgpu_cs_chunk" "chunk_id" (amdgpu-const "AMDGPU_CHUNK_ID_BO_HANDLES"))
    (amdgpu-put 144 "drm_amdgpu_cs_chunk" "length_dw" (floor (amdgpu-sizeof "drm_amdgpu_bo_list_in") 4))
    (amdgpu-put 144 "drm_amdgpu_cs_chunk" "chunk_data" (host-amdgpu-arg-addr 320))
    ;; chunk pointer array
    (host-amdgpu-arg-set64 64 (host-amdgpu-arg-addr 128))
    (host-amdgpu-arg-set64 72 (host-amdgpu-arg-addr 144))
    ;; optional chunk 2: SYNCOBJ_OUT
    (when (/= (amdgpu-syncobj g) 0)
      (amdgpu-put 384 "drm_amdgpu_cs_chunk_sem" "handle" (amdgpu-syncobj g))
      (amdgpu-put 160 "drm_amdgpu_cs_chunk" "chunk_id" (amdgpu-const "AMDGPU_CHUNK_ID_SYNCOBJ_OUT"))
      (amdgpu-put 160 "drm_amdgpu_cs_chunk" "length_dw" 1)
      (amdgpu-put 160 "drm_amdgpu_cs_chunk" "chunk_data" (host-amdgpu-arg-addr 384))
      (host-amdgpu-arg-set64 80 (host-amdgpu-arg-addr 160))
      (setq nchunks 3))
    ;; cs_in
    (amdgpu-put 0 "drm_amdgpu_cs_in" "ctx_id" (amdgpu-ctx g))
    (amdgpu-put 0 "drm_amdgpu_cs_in" "bo_list_handle" 0)
    (amdgpu-put 0 "drm_amdgpu_cs_in" "num_chunks" nchunks)
    (amdgpu-put 0 "drm_amdgpu_cs_in" "flags" 0)
    (amdgpu-put 0 "drm_amdgpu_cs_in" "chunks" (host-amdgpu-arg-addr 64))
    (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_CS"))))
      (declare (type (signed-byte 32) rc))
      (if (< rc 0)
          (progn (amdgpu-say-failed "CS" (- rc)) 0)
          (progn (setf (amdgpu-seq g) (amdgpu-get 0 "drm_amdgpu_cs_out" "handle")) 1)))))

(defun amdgpu-wait-cs (g ip-type ring timeout-ms)
  "wait for the last submission via DRM_IOCTL_AMDGPU_WAIT_CS (TIMEOUT-MS ms) -> 1 done, 0 failed/busy"
  (declare (type amdgpu g) (type u32 ip-type ring) (type u64 timeout-ms))
  (host-amdgpu-arg-clear)
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "handle" (amdgpu-seq g))
  ;; amdgpu_gem_timeout() takes an absolute CLOCK_MONOTONIC timestamp in nanoseconds
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "timeout" (+ (host-amdgpu-now-ns) (* timeout-ms 1000000)))
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "ip_type" ip-type)
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "ip_instance" 0)
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "ring" ring)
  (amdgpu-put 0 "drm_amdgpu_wait_cs_in" "ctx_id" (amdgpu-ctx g))
  (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_AMDGPU_WAIT_CS"))))
    (declare (type (signed-byte 32) rc))
    (cond ((< rc 0) (amdgpu-say-failed "WAIT_CS" (- rc)) 0)
          ((/= (amdgpu-get 0 "drm_amdgpu_wait_cs_out" "status") 0)
           (host-write-string "amdgpu: WAIT_CS timed out (still busy)") (host-newline) 0)
          (t 1))))

(defun amdgpu-wait-syncobj (g timeout-ms)
  "wait for G's syncobj via DRM_IOCTL_SYNCOBJ_WAIT (TIMEOUT-MS ms) -> 1 signaled, 0 failed"
  (declare (type amdgpu g) (type u64 timeout-ms))
  (host-amdgpu-arg-clear)
  (host-amdgpu-arg-set32 256 (amdgpu-syncobj g))
  (amdgpu-put 0 "drm_syncobj_wait" "handles" (host-amdgpu-arg-addr 256))
  (amdgpu-put 0 "drm_syncobj_wait" "timeout_nsec" (+ (host-amdgpu-now-ns) (* timeout-ms 1000000)))
  (amdgpu-put 0 "drm_syncobj_wait" "count_handles" 1)
  (amdgpu-put 0 "drm_syncobj_wait" "flags" (amdgpu-const "DRM_SYNCOBJ_WAIT_FLAGS_WAIT_ALL"))
  (let ((rc (host-amdgpu-ioctl (amdgpu-fd g) (amdgpu-ioctl "DRM_IOCTL_SYNCOBJ_WAIT"))))
    (declare (type (signed-byte 32) rc))
    (if (< rc 0)
        (progn (amdgpu-say-failed "SYNCOBJ_WAIT" (- rc)) 0)
        1)))

(defun amdgpu-close (g)
  "free every BO, destroy syncobj and context, close fd"
  (declare (type amdgpu g))
  (dotimes (i +amdgpu-max-bos+)
    (amdgpu-bo-free g i))
  (amdgpu-syncobj-destroy g)
  (amdgpu-ctx-destroy g)
  (when (>= (amdgpu-fd g) 0)
    (host-amdgpu-close (amdgpu-fd g))
    (setf (amdgpu-fd g) -1))
  nil)
