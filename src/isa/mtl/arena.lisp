;;;; arena.lisp - Metal structs and flat descriptors in a byte buffer, by LP64 layout.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The emitter builds the Metal C structs (MTLViewport, MTLScissorRect,
;;;; ...) and flat bridge descriptors (layout.lisp) in an MTL-ARENA, a
;;;; fixed byte buffer, and passes their host addresses. Every pointer here
;;;; is BASE (from host-mtl-arena-base) plus an offset; 0 is NULL, and the
;;;; first 16 bytes are reserved so no struct sits at offset 0. In the
;;;; reference (ECL, ctil --eval) BASE is 0 and an address is an offset.
;;;;
;;;;   (let ((vp (mtl-alloc a MTLViewport 2)))
;;;;     (mtl-set a MTLViewport (mtl-elt MTLViewport vp 1) :width 1280.0d0 :zfar 1.0d0)
;;;;     (mtl-read a MTLViewport vp :zfar))
;;;;
;;;; Supports 32-bit floats (:float) and 64-bit IEEE doubles (:double) for
;;;; MTLViewport, MTLClearColor, and MtlRenderPassDepthDesc.clearDepth.

(in-package :isa.mtl)

(defmacro mtl-arena-capacity () 524288)

(defstruct (mtl-arena (:conc-name mtla-))
  (bytes (make-array (mtl-arena-capacity) :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (524288)))
  (top 16 :type (unsigned-byte 32))
  (base 0 :type (unsigned-byte 64))
  (overflow 0 :type (unsigned-byte 1)))

(defhost host-mtl-arena-base ((bytes (simple-array (unsigned-byte 8) (524288)))) (unsigned-byte 64)
  "the host address of BYTES; the reference model uses offsets as addresses"
  0)

(defun mtla-init (a)
  "Make A empty and learn its host address"
  (declare (type mtl-arena a))
  (setf (mtla-base a) (host-mtl-arena-base (mtla-bytes a)))
  (setf (mtla-top a) 16 (mtla-overflow a) 0)
  nil)

(defun mtla-reset (a)
  "Free everything in A"
  (declare (type mtl-arena a))
  (setf (mtla-top a) 16 (mtla-overflow a) 0)
  nil)

(defun mtla-off (a addr)
  "the offset in A of the host address ADDR"
  (declare (type mtl-arena a) (type (unsigned-byte 64) addr))
  (- addr (mtla-base a)))

(defun mtla-alloc (a size align)
  "SIZE zeroed bytes aligned to ALIGN -> their address, or 0 (and OVERFLOW set) if A is full"
  (declare (type mtl-arena a) (type (unsigned-byte 32) size align))
  (let ((off (* align (floor (+ (mtla-top a) (- align 1)) align))))
    (if (> (+ off size) (mtl-arena-capacity))
        (progn (setf (mtla-overflow a) 1) 0)
        (let ((b (mtla-bytes a)))
          (dotimes (i size) (setf (aref b (+ off i)) 0))
          (setf (mtla-top a) (+ off size))
          (+ (mtla-base a) off)))))

(defmacro define-mtl-arena-access (&rest widths)
  `(progn
     ,@(mapcan
        (lambda (w)
          (let ((get (intern (format nil "MTLA-GET~D" w) :isa.mtl))
                (put (intern (format nil "MTLA-PUT~D" w) :isa.mtl)))
            `((defun ,get (a off)
                (declare (type mtl-arena a) (type (unsigned-byte 32) off))
                (let ((b (mtla-bytes a)))
                  (logior ,@(loop for k below (floor w 8)
                                  collect `(ash (aref b (+ off ,k)) ,(* 8 k))))))
              (defun ,put (a off value)
                (declare (type mtl-arena a) (type (unsigned-byte 32) off) (type (unsigned-byte ,w) value))
                (let ((b (mtla-bytes a)))
                  ,@(loop for k below (floor w 8)
                          collect `(setf (aref b (+ off ,k)) (ldb (byte 8 ,(* 8 k)) value))))
                nil))))
        widths)))

(define-mtl-arena-access 8 16 32 64)

;;; ---- typed access by LP64 layout -------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun mtl-dim (d)
    (if (integerp d) d (mtl-find-value d)))

  (defun mtl-scalar-class (type ptr)
    "-> :ptr, :float, :double, (:int bytes signed) or :struct for a Metal/C type at pointer depth PTR"
    (cond ((> ptr 0) :ptr)
          ((or (string= type "id") (and (>= (length type) 3) (string= (subseq type 0 3) "id<"))) :ptr)
          ((string= type "float") :float)
          ((string= type "double") :double)
          ((assoc type *mtl-c-scalars* :test #'string=)
           (list :int (second (assoc type *mtl-c-scalars* :test #'string=))
                 (and (member type '("char" "int8_t" "int16_t" "int" "int32_t" "int64_t") :test #'string=) t)))
          (t (let ((ty (mtl-find-type type)))
               (case (mtlt-kind ty)
                 ((:struct :desc) :struct)
                 (:handle :ptr)
                 (:basetype (mtl-scalar-class (mtlt-base ty) 0))
                 (t (list :int (mtl-type-layout (mtlt-name ty)) nil)))))))

  (defun mtl-split-path (key)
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

  (defun mtl-resolve (a type addr path)
    "-> the offset form of member PATH of TYPE at ADDR, its C type, pointer depth and array dims"
    (let ((off `(mtla-off ,a ,addr)) (ctype (mtlt-name (mtl-find-type type))) (ptr 0) (dims nil))
      (dolist (seg (if path (mtl-split-path path) nil))
        (destructuring-bind (sep name) seg
          (when (eq sep :arrow)
            (unless (and (= ptr 1) (null dims))
              (error "~A: -> through ~A, which is not a pointer" path ctype))
            (setq off `(mtla-off ,a (mtla-get64 ,a ,off)) ptr 0))
          (if (digit-char-p (char name 0))
              (progn
                (unless dims (error "~A: ~A is not an array" path ctype))
                (let ((elt (* (mtl-member-layout (make-mtl-member :type ctype :ptr ptr))
                              (reduce #'* (mapcar #'mtl-dim (cdr dims)) :initial-value 1))))
                  (setq off `(+ ,off ,(* (parse-integer name) elt)) dims (cdr dims))))
              (let ((m (mtl-find-member ctype name)))
                (when (or dims (> ptr 0)) (error "~A: ~A has no members here" path ctype))
                (setq off `(+ ,off ,(mtl-member-offset ctype name))
                      ctype (mtlm-type m) ptr (mtlm-ptr m) dims (mtlm-array m))))))
      (values off ctype ptr dims)))

  (defun mtlt-name* (type)
    "a C scalar's name, or the registry name of TYPE"
    (let ((s (if (symbolp type) (string-downcase (symbol-name type)) type)))
      (if (assoc s *mtl-c-scalars* :test #'string=) s (mtlt-name (mtl-find-type type))))))

(defmacro mtl-elt (type addr i)
  "the address of element I of the array of TYPE at ADDR"
  (let ((size (mtl-member-layout (make-mtl-member :type (mtlt-name* type) :ptr 0))))
    (if (eql i 0) addr `(+ ,addr (* ,i ,size)))))

(defmacro mtl-alloc (a type &optional (count 1))
  "COUNT zeroed TYPEs in arena A -> the address of the first"
  (let* ((name (mtlt-name* type))
         (size (mtl-member-layout (make-mtl-member :type name :ptr 0)))
         (align (nth-value 1 (mtl-member-layout (make-mtl-member :type name :ptr 0)))))
    `(mtla-alloc ,a (* ,count ,size) ,align)))

(defmacro mtl-read (a type addr &optional path)
  "the member PATH (a keyword) of TYPE at ADDR in arena A, or TYPE itself"
  (let ((aa (if (symbolp a) a (error "MTL-READ wants the arena as a variable"))))
    (multiple-value-bind (off ctype ptr dims)
        (if path (mtl-resolve aa type addr path) (values `(mtla-off ,aa ,addr) (mtlt-name* type) 0 nil))
      (let ((class (mtl-scalar-class ctype ptr)))
        (cond (dims `(+ (mtla-base ,aa) ,off))
              ((eq class :ptr) `(mtla-get64 ,aa ,off))
              ((eq class :struct) `(+ (mtla-base ,aa) ,off))
              ((eq class :float) `(bits-f32 (mtla-get32 ,aa ,off)))
              ((eq class :double) `(bits-f64 (mtla-get64 ,aa ,off)))
              (t (destructuring-bind (bytes signed) (cdr class)
                   (let ((get `(,(intern (format nil "MTLA-GET~D" (* 8 bytes)) :isa.mtl) ,aa ,off)))
                     (if signed `(sext ,(* 8 bytes) ,get) get)))))))))

(defmacro mtl-set (a type addr &rest keys-and-values)
  "store member values into TYPE at ADDR: (mtl-set a MTLViewport p :width 640.0d0)"
  (let ((aa (gensym "A")) (p (gensym "P")))
    (flet ((store (off ctype ptr dims v)
             (let ((class (mtl-scalar-class ctype ptr)))
               (when (or dims (eq class :struct))
                 (error "MTL-SET: ~A is an aggregate; set its members" ctype))
               (cond ((eq class :ptr) `(mtla-put64 ,aa ,off ,v))
                     ((eq class :float) `(mtla-put32 ,aa ,off (f32-bits ,v)))
                     ((eq class :double) `(mtla-put64 ,aa ,off (f64-bits ,v)))
                     (t (let ((w (* 8 (second class))))
                          `(,(intern (format nil "MTLA-PUT~D" w) :isa.mtl) ,aa ,off (ldb (byte ,w 0) ,v))))))))
      `(let ((,aa ,a) (,p ,addr))
         ,@(if (and keys-and-values (null (cdr keys-and-values)))
               (list (store `(mtla-off ,aa ,p) (mtlt-name* type) 0 nil (car keys-and-values)))
               (do ((kv keys-and-values (cddr kv)) (forms nil))
                   ((null kv) (nreverse forms))
                 (multiple-value-bind (off ctype ptr dims) (mtl-resolve aa type p (first kv))
                   (push (store off ctype ptr dims (second kv)) forms))))
         nil))))
