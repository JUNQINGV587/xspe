;;;; layout.lisp - host ABI sizes, alignments and member offsets of Vulkan types.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The emitter writes Vulkan structs into a byte buffer that the host passes
;;;; to Vulkan as is, so the Lisp must know the C layout. It is computed at
;;;; compile time from the registry by the rule of the host ABI (LP64: amd64
;;;; System V, and every other 64-bit Unix target):
;;;;
;;;; * char, int8_t, uint8_t: 1 byte; int16_t, uint16_t: 2; int, int32_t,
;;;;   uint32_t, float: 4; int64_t, uint64_t, double, size_t: 8. Alignment
;;;;   equals size.
;;;; * Every pointer, function pointer and handle (dispatchable or not: a
;;;;   non-dispatchable handle is a pointer on 64-bit targets) is 8 bytes.
;;;; * An enum is 4 bytes. A flags type is its width (VkFlags or VkFlags64);
;;;;   a 64-bit FlagBits type is a VkFlags64.
;;;; * A base type is its C type (VkBool32 is uint32_t, VkDeviceSize uint64_t).
;;;; * A struct places each member at the next multiple of its alignment; its
;;;;   alignment is its largest member's, its size a multiple of that. A union
;;;;   is as large as its largest member, rounded to its alignment.
;;;; * An array member is its element repeated; the dimensions are numbers or
;;;;   API Constants.
;;;; * Bit-fields (name:width) share a storage unit of their declared type
;;;;   while they fit, else start the next unit.
;;;;
;;;; tests/isa/vk/layout.lisp checks every struct and union against cc and the
;;;; real vulkan.h.

(in-package :lps3.vk)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defparameter *vk-c-scalars*
    '(("char" 1) ("int8_t" 1) ("uint8_t" 1) ("int16_t" 2) ("uint16_t" 2) ("int" 4)
      ("int32_t" 4) ("uint32_t" 4) ("float" 4) ("int64_t" 8) ("uint64_t" 8) ("double" 8)
      ("size_t" 8))
    "C scalar types and their size (= alignment) on the host")

  (defun vk-dim (d)
    (if (integerp d) d (vk-find-value d)))

  (defun vk-type-layout (name)
    "-> size, alignment of the C type NAME (not a pointer)"
    (let ((c (assoc name *vk-c-scalars* :test #'string=)))
      (if c
          (values (second c) (second c))
          (let ((ty (vk-find-type name)))
            (ecase (vkt-kind ty)
              ((:handle :funcpointer) (values 8 8))
              (:enum (values 4 4))
              ((:bitmask :flags) (let ((n (floor (vkt-base ty) 8))) (values n n)))
              (:basetype (vk-type-layout (vkt-base ty)))
              ((:struct :union) (let ((l (vk-layout ty))) (values (first l) (second l)))))))))

  (defun vk-member-layout (m)
    "-> size, alignment of member M (its array dimensions included)"
    (multiple-value-bind (size align)
        (if (> (vkm-ptr m) 0) (values 8 8) (vk-type-layout (vkm-type m)))
      (dolist (d (vkm-array m))
        (setq size (* size (vk-dim d))))
      (values size align)))

  (defun vk-round-up (x a) (* a (ceiling x a)))

  (defun vk-layout (ty)
    "(size align ((member-name offset size) ...)) of a struct or union; a
     bit-field's entry is (member-name offset size bit-position bit-width)"
    (let ((ty (if (vk-type-p ty) ty (vk-find-type ty))))
      (or (vkt-layout ty)
          (setf (vkt-layout ty)
                (let ((off 0) (size 0) (align 1) (entries nil)
                      (bitpos nil)) ; bits used in the current bit-field unit, or nil
                  (dolist (m (vkt-members ty))
                    (multiple-value-bind (msize malign) (vk-member-layout m)
                      (setq align (max align malign))
                      (cond
                        ((eq (vkt-kind ty) :union)
                         (push (list (vkm-name m) 0 msize) entries)
                         (setq size (max size msize)))
                        ((vkm-bits m)
                         (when (or (null bitpos) (> (+ bitpos (vkm-bits m)) (* 8 msize)))
                           (when bitpos (setq off (+ off msize)))
                           (setq off (vk-round-up off malign) bitpos 0))
                         (push (list (vkm-name m) off msize bitpos (vkm-bits m)) entries)
                         (setq bitpos (+ bitpos (vkm-bits m)) size (+ off msize)))
                        (t
                         (when bitpos (setq off size bitpos nil))
                         (setq off (vk-round-up off malign))
                         (push (list (vkm-name m) off msize) entries)
                         (setq off (+ off msize) size off)))))
                  (list (vk-round-up size align) align (nreverse entries)))))))

  (defun vk-member-offset (ty name)
    (let ((e (assoc (vkm-name (vk-find-member ty name)) (third (vk-layout ty)) :test #'string=)))
      (second e))))

(defmacro vk-sizeof (type)
  "the host size in bytes of the Vulkan type TYPE"
  (nth-value 0 (vk-type-layout (vkt-name (vk-find-type type)))))

(defmacro vk-offsetof (type member)
  "the offset in bytes of MEMBER (a name or keyword, :min-depth) in TYPE"
  (vk-member-offset type member))
