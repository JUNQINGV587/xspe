;;;; arena.lisp - Vulkan structs in a byte buffer, by their host layout.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The emitter builds the structs and arrays a Vulkan command takes in a
;;;; VK-ARENA, a fixed byte buffer, and passes their host addresses. Every
;;;; pointer here is such an address: BASE (the buffer's address, from the
;;;; platform) plus an offset; 0 is NULL, and the first 16 bytes are never
;;;; allocated so that no struct sits at offset 0. In the reference (ECL,
;;;; ctil --eval) BASE is 0 and an address is an offset. Multi-byte values are
;;;; little-endian, as on every host the emulator targets.
;;;;
;;;;   (let ((vp (vk-alloc a VkViewport 2)))           ; 2 zeroed VkViewports -> address
;;;;     (vk-set a VkViewport (vk-elt VkViewport vp 1) :width 1280.0 :max-depth 1.0)
;;;;     (vk-read a VkViewport vp :max-depth))          ; -> 0.0
;;;;   (vk-read a VkGraphicsPipelineCreateInfo info :p-rasterization-state->cull-mode)
;;;;   (vk-read a VkPipelineColorBlendStateCreateInfo cb :blend-constants.2)
;;;;
;;;; A path is the member names, as keywords, joined by . (a member of a
;;;; member, or an array element: .2) and -> (through a pointer member, to its
;;;; first element). A read gives an integer, a single-float, or the address
;;;; of a struct or array member. VK-SET stores integers (truncated to the
;;;; member), single-floats and addresses (pointer members) the same way.
;;;; Everything that runs is static Lisp; layouts and offsets are folded at
;;;; expansion time.

(in-package :isa.vk)

(defmacro vk-arena-capacity () 524288)     ; a GCN program's SPIR-V module fits (src/isel/pm4vk.lisp)

(defstruct (vk-arena (:conc-name vka-))
  (bytes (make-array (vk-arena-capacity) :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (524288)))
  (top 16 :type (unsigned-byte 32))
  (base 0 :type (unsigned-byte 64))
  ;; set when an allocation did not fit: what was built since is incomplete
  (overflow 0 :type (unsigned-byte 1)))

(defhost host-vk-arena-base ((bytes (simple-array (unsigned-byte 8) (524288)))) (unsigned-byte 64)
  "the host address of BYTES; the reference model uses offsets as addresses"
  0)

(defun vka-init (a)
  "Make A empty and learn its host address"
  (declare (type vk-arena a))
  (setf (vka-base a) (host-vk-arena-base (vka-bytes a)))
  (setf (vka-top a) 16 (vka-overflow a) 0)
  nil)

(defun vka-reset (a)
  "Free everything in A (once the commands that read it have been recorded)"
  (declare (type vk-arena a))
  (setf (vka-top a) 16 (vka-overflow a) 0)
  nil)

(defun vka-off (a addr)
  "the offset in A of the host address ADDR"
  (declare (type vk-arena a) (type (unsigned-byte 64) addr))
  (- addr (vka-base a)))

(defun vka-alloc (a size align)
  "SIZE zeroed bytes aligned to ALIGN -> their address, or 0 (and OVERFLOW set) if A is full"
  (declare (type vk-arena a) (type (unsigned-byte 32) size align))
  (let ((off (* align (floor (+ (vka-top a) (- align 1)) align))))
    (if (> (+ off size) (vk-arena-capacity))
        (progn (setf (vka-overflow a) 1) 0)
        (let ((b (vka-bytes a)))
          (dotimes (i size) (setf (aref b (+ off i)) 0))
          (setf (vka-top a) (+ off size))
          (+ (vka-base a) off)))))

;; (vka-get32 a off) / (vka-put32 a off value) and the 8, 16, 64-bit ones
(defmacro define-arena-access (&rest widths)
  `(progn
     ,@(mapcan
        (lambda (w)
          (let ((get (intern (format nil "VKA-GET~D" w) :isa.vk)) (put (intern (format nil "VKA-PUT~D" w) :isa.vk)))
            `((defun ,get (a off)
                (declare (type vk-arena a) (type (unsigned-byte 32) off))
                (let ((b (vka-bytes a)))
                  (logior ,@(loop for k below (floor w 8)
                                  collect `(ash (aref b (+ off ,k)) ,(* 8 k))))))
              (defun ,put (a off value)
                (declare (type vk-arena a) (type (unsigned-byte 32) off) (type (unsigned-byte ,w) value))
                (let ((b (vka-bytes a)))
                  ,@(loop for k below (floor w 8)
                          collect `(setf (aref b (+ off ,k)) (ldb (byte 8 ,(* 8 k)) value))))
                nil))))
        widths)))

(define-arena-access 8 16 32 64)

;;; ---- typed access by layout -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun vk-scalar-class (type ptr)
    "-> :ptr, :float, (:int bytes signed) or :struct for a C type at pointer depth PTR"
    (cond ((> ptr 0) :ptr)
          ((member type '("float") :test #'string=) :float)
          ((assoc type *vk-c-scalars* :test #'string=)
           (list :int (second (assoc type *vk-c-scalars* :test #'string=))
                 (and (member type '("char" "int8_t" "int16_t" "int" "int32_t" "int64_t") :test #'string=) t)))
          (t (let ((ty (vk-find-type type)))
               (case (vkt-kind ty)
                 ((:struct :union) :struct)
                 (:basetype (vk-scalar-class (vkt-base ty) 0))
                 (t (list :int (vk-type-layout (vkt-name ty)) nil)))))))

  (defun vk-split-path (key)
    "(:p-x->y.z.2) -> ((nil \"PX\") (:arrow \"Y\") (:dot \"Z\") (:dot \"2\"))"
    (let ((s (symbol-name key)) (out nil) (sep nil) (start 0) (i 0))
      (loop
        (let ((dot (position #\. s :start i)) (arrow (search "->" s :start2 i)))
          (let ((at (cond ((and dot arrow) (min dot arrow)) (t (or dot arrow)))))
            (push (list sep (remove #\- (subseq s start (or at (length s))))) out)
            (unless at (return))
            (if (eql at arrow)
                (setq sep :arrow start (+ at 2))
                (setq sep :dot start (+ at 1)))
            (setq i start))))
      (nreverse out)))

  (defun vk-resolve (a type addr path)
    "-> the offset form of the member PATH of the TYPE at ADDR, its C type,
     pointer depth and remaining array dimensions"
    (let ((off `(vka-off ,a ,addr)) (ctype (vkt-name (vk-find-type type))) (ptr 0) (dims nil))
      (dolist (seg (if path (vk-split-path path) nil))
        (destructuring-bind (sep name) seg
          (when (eq sep :arrow)
            (unless (and (= ptr 1) (null dims))
              (error "~A: -> through ~A, which is not a pointer" path ctype))
            (setq off `(vka-off ,a (vka-get64 ,a ,off)) ptr 0))
          (if (digit-char-p (char name 0))
              (progn
                (unless dims (error "~A: ~A is not an array" path ctype))
                (let ((elt (* (vk-member-layout (make-vk-member :type ctype :ptr ptr))
                              (reduce #'* (mapcar #'vk-dim (cdr dims)) :initial-value 1))))
                  (setq off `(+ ,off ,(* (parse-integer name) elt)) dims (cdr dims))))
              (let ((m (vk-find-member ctype name)))
                (when (or dims (> ptr 0)) (error "~A: ~A has no members here" path ctype))
                (setq off `(+ ,off ,(vk-member-offset ctype name))
                      ctype (vkm-type m) ptr (vkm-ptr m) dims (vkm-array m))))))
      (values off ctype ptr dims))))

(defmacro vk-elt (type addr i)
  "the address of element I of the array of TYPE at ADDR"
  (let ((size (vk-member-layout (make-vk-member :type (vkt-name* type) :ptr 0))))
    (if (eql i 0) addr `(+ ,addr (* ,i ,size)))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vkt-name* (type)
    "a C scalar's name, or the registry name of TYPE"
    (let ((s (if (symbolp type) (string-downcase (symbol-name type)) type)))
      (if (assoc s *vk-c-scalars* :test #'string=) s (vkt-name (vk-find-type type))))))

(defmacro vk-alloc (a type &optional (count 1))
  "COUNT zeroed TYPEs in arena A, each with its sType set -> the address of the first"
  (let* ((name (vkt-name* type))
         (size (vk-member-layout (make-vk-member :type name :ptr 0)))
         (align (nth-value 1 (vk-member-layout (make-vk-member :type name :ptr 0))))
         (ty (and (not (assoc name *vk-c-scalars* :test #'string=)) (vk-find-type name)))
         (stype (and ty (eq (vkt-kind ty) :struct) (vkt-stype ty)))
         (aa (gensym "A")) (p (gensym "P")) (i (gensym "I")))
    `(let* ((,aa ,a) (,p (vka-alloc ,aa (* ,count ,size) ,align)))
       ,@(when stype
           `((unless (= ,p 0)
               (dotimes (,i ,count)
                 (vka-put32 ,aa (+ (vka-off ,aa ,p) (* ,i ,size)) ,(vk-find-value stype))))))
       ,p)))

(defmacro vk-read (a type addr &optional path)
  "the member PATH (a keyword) of the TYPE at ADDR in arena A, or the TYPE itself"
  (let ((aa (if (symbolp a) a (error "VK-READ wants the arena as a variable"))))
    (multiple-value-bind (off ctype ptr dims)
        (if path (vk-resolve aa type addr path) (values `(vka-off ,aa ,addr) (vkt-name* type) 0 nil))
      (let ((class (vk-scalar-class ctype ptr)))
        (cond (dims `(+ (vka-base ,aa) ,off))                       ; an array: its address
              ((eq class :ptr) `(vka-get64 ,aa ,off))
              ((eq class :struct) `(+ (vka-base ,aa) ,off))
              ((eq class :float) `(bits-f32 (vka-get32 ,aa ,off)))
              (t (destructuring-bind (bytes signed) (cdr class)
                   (let ((get `(,(intern (format nil "VKA-GET~D" (* 8 bytes)) :isa.vk) ,aa ,off)))
                     (if signed `(sext ,(* 8 bytes) ,get) get)))))))))

(defmacro vk-set (a type addr &rest keys-and-values)
  "store member values into the TYPE at ADDR: (vk-set a VkViewport p :x 0.0 :width 640.0);
   with a single value and no key, store the TYPE itself (a float, a handle, ...)"
  (let ((aa (gensym "A")) (p (gensym "P")))
    (flet ((store (off ctype ptr dims v)
             (let ((class (vk-scalar-class ctype ptr)))
               (when (or dims (eq class :struct))
                 (error "VK-SET: ~A is an aggregate; set its members" ctype))
               (cond ((eq class :ptr) `(vka-put64 ,aa ,off ,v))
                     ((eq class :float) `(vka-put32 ,aa ,off (f32-bits ,v)))
                     (t (let ((w (* 8 (second class))))
                          `(,(intern (format nil "VKA-PUT~D" w) :isa.vk) ,aa ,off (ldb (byte ,w 0) ,v))))))))
      `(let ((,aa ,a) (,p ,addr))
         ,@(if (and keys-and-values (null (cdr keys-and-values)))
               (list (store `(vka-off ,aa ,p) (vkt-name* type) 0 nil (car keys-and-values)))
               (do ((kv keys-and-values (cddr kv)) (forms nil))
                   ((null kv) (nreverse forms))
                 (multiple-value-bind (off ctype ptr dims) (vk-resolve aa type p (first kv))
                   (push (store off ctype ptr dims (second kv)) forms))))
         nil))))
