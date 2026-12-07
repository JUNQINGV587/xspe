;;;; kmd.lisp - a kernel driver's interface as the description reaches it: ioctl argument structs (their C layout) and ioctl numbers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A GPU host with no Vulkan driver between (src/isa/adreno, src/isa/i915) talks to the kernel's own
;;;; driver through ioctls: each takes a struct of the driver's header, laid out as C lays it out, and a
;;;; request number made from the struct's size. This file has the mechanism, once for every such host;
;;;; each host's kmd.lisp declares its own structs and numbers with it.
;;;;
;;;;   (defkmd-struct drm_gem_close (handle :u32) (pad :u32))   a struct, its fields in the header's order:
;;;;                                                             (field type [count]); a type is :u32 :s32
;;;;                                                             :uint :int :u64 :s64 :ulong :size :ptr :u16
;;;;                                                             :u8, or a struct declared before
;;;;   (kmd-struct "drm_gem_close")       (name size align ((field offset bytes) ...))
;;;;   (kmd-field "drm_gem_close" "pad")  (offset bytes)
;;;;   (kmd-ioc :rw #x64 #x09 "drm_gem_close" [os])  the request number
;;;;   (kmd-sizeof S) (kmd-off S F)       the same as constants, for run time
;;;;
;;;; The layout is LP64's (Linux and FreeBSD on 64-bit hosts): each field at its alignment (its size; a
;;;; struct's, the largest of its fields'), the size a multiple of the alignment.
;;;;
;;;; The request number differs between the kernels ([LINUXIOC], [FBSDIOC]): both put the struct's size at
;;;; bit 16, the type (the driver's letter) at bit 8 and the number at bit 0, but the direction bits are
;;;; another pair. Linux (asm-generic/ioctl.h, as arm64 and x86 take it): write 1 << 30, read 2 << 30, the
;;;; size 14 bits. FreeBSD (sys/ioccom.h): IOC_IN (the caller writes) 80000000h, IOC_OUT (the caller
;;;; reads) 40000000h, the size 13 bits. A read-write request is C0000000h on both; a write-only or a
;;;; read-only one is not. drm-kmod's drivers on FreeBSD take FreeBSD's numbers (libdrm's drm.h includes
;;;; sys/ioccom.h off Linux).

(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *kmd-structs* nil "((name size align ((field offset bytes) ...)) ...), the last defined first")

  (defun kmd-type-size (type)
    "a C type of the interfaces, LP64: its size (= its alignment), or a struct's"
    (case type
      ((:u8) 1)
      ((:u16) 2)
      ((:u32 :s32 :uint :int) 4)
      ((:u64 :s64 :ulong :size :ptr) 8)
      (t (let ((s (find type *kmd-structs* :key #'first :test #'string-equal)))
           (if s
               (second s)
               (error "no C type ~S among the interfaces' (u8 u16 u32 s32 uint int u64 s64 ulong size ptr, a struct)"
                      type))))))

  (defun kmd-type-align (type)
    (let ((s (find type *kmd-structs* :key #'first :test #'string-equal)))
      (if s (third s) (kmd-type-size type))))

  (defun kmd-layout (fields)
    "(size align ((field offset bytes) ...)): C's layout, each field at its alignment, the size a multiple of
     the largest; a field (name type) or (name type count)"
    (let ((at 0) (align 1) (out nil))
      (dolist (f fields)
        (destructuring-bind (name type &optional (count 1)) f
          (let ((a (kmd-type-align type)) (b (* count (kmd-type-size type))))
            (setq at (* a (ceiling at a)) align (max align a))
            (push (list (string-downcase (symbol-name name)) at b) out)
            (incf at b))))
      (list (* align (ceiling at align)) align (nreverse out))))

  (defun kmd-struct (name)
    (or (find name *kmd-structs* :key #'first :test #'string-equal)
        (error "no argument struct ~A (defkmd-struct)" name)))

  (defun kmd-field (struct field)
    "(offset bytes) of FIELD of STRUCT"
    (let ((f (find field (fourth (kmd-struct struct)) :key #'first :test #'string-equal)))
      (unless f
        (error "the struct ~A has no field ~A (its fields: ~{~A~^ ~})" struct field
               (mapcar #'first (fourth (kmd-struct struct)))))
      (rest f)))

  (defun kmd-ioc (dir type nr struct &optional (os :linux))
    "the request number of an ioctl of TYPE and NR whose argument is STRUCT (nil: none), DIR :w (the caller
     writes the struct), :r (it reads it), :rw or :none, as OS (:linux or :freebsd) makes it"
    (let ((size (if struct (second (kmd-struct struct)) 0)))
      (ecase os
        (:linux
         (unless (< size (ash 1 14)) (error "~A: ~D bytes, more than Linux's 14 bits of size" struct size))
         (logior (ash (ecase dir (:none 0) (:w 1) (:r 2) (:rw 3)) 30) (ash size 16) (ash type 8) nr))
        (:freebsd
         (unless (< size (ash 1 13)) (error "~A: ~D bytes, more than FreeBSD's 13 bits of size" struct size))
         (logior (ecase dir (:none #x20000000) (:w #x80000000) (:r #x40000000) (:rw #xC0000000))
                 (ash size 16) (ash type 8) nr))))))

(defmacro defkmd-struct (name &rest fields)
  "an ioctl's argument struct, its fields in the header's order: (field type [count])"
  (let ((l (kmd-layout fields)))
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *kmd-structs* (cons '(,(string-downcase (symbol-name name)) ,@l)
                                 (remove ,(string-downcase (symbol-name name)) *kmd-structs* :key #'first
                                         :test #'string=)))
       ',name)))

(defmacro kmd-sizeof (struct) (second (kmd-struct struct)))
(defmacro kmd-off (struct field) (first (kmd-field struct field)))
