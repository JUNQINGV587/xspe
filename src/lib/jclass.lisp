;;;; jclass.lisp - Java class files: the version, the constant pool, fields, methods, the Code attribute.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A class file ([JVMS21] chapter 4) in guest memory, big-endian as the
;;;; format is (4: "multibyte data items are always stored in big-endian
;;;; order"). (jclass-parse cf size ix room) reads the SIZE bytes at CF
;;;; and writes an index of them at IX (ROOM bytes there), every reference
;;;; a byte offset into the file:
;;;;
;;;;   index    +0 minor_version +4 major_version +8 constant_pool_count +12
;;;;            access_flags +16 this_class +20 super_class +24
;;;;            interfaces_count +28 the interfaces' offset +32 fields_count
;;;;            +36 the field table's address +40 methods_count +44 the
;;;;            method table's address +48 the constant pool table's address
;;;;   cp table one word per index: the entry's offset (its tag's byte); 0
;;;;            for index 0 and for the second index of a Long or a Double
;;;;            (4.4.5: "the next usable item in the pool is located at
;;;;            index n+2")
;;;;   field    16 bytes: access_flags name_index descriptor_index and the
;;;;            ConstantValue attribute's constantvalue_index (0: none, 4.7.2)
;;;;   method   48 bytes: access_flags name_index descriptor_index, 1 when it
;;;;            has a Code attribute (4.7.3), max_stack max_locals
;;;;            code_length, code[0]'s offset, exception_table_length, the
;;;;            exception table's offset (entries of 8 bytes: start_pc
;;;;            end_pc handler_pc catch_type, u2 each), the StackMapTable's
;;;;            offset and length (4.7.4; 0: none)
;;;;
;;;; and leaves the first free byte after the tables in *JCLASS-END*. Every
;;;; item read is checked to lie inside the file; a short file, an unknown
;;;; constant pool tag, an index outside the pool or bytes left after the
;;;; attributes are FMT-E-FORMAT; a magic other than CAFEBABE FMT-E-FORMAT;
;;;; a major version outside 45 .. 65 (JDK 1.0.2 .. Java SE 21, [JVMS21]
;;;; table 4.1-A) FMT-E-UNSUPPORTED; tables that do not fit ROOM
;;;; FMT-E-SPACE. The StackMapTable is located, not read or trusted: there
;;;; is no verifier (src/isa/jvm/README.md). Neither are the format checks
;;;; of 4.8 beyond these (the names' forms, the flags' combinations).

(in-package :lib)

(defconstant jclass-magic #xCAFEBABE)

;;; the index's words
(defconstant jclass-ix-minor 0)
(defconstant jclass-ix-major 4)
(defconstant jclass-ix-cpcount 8)
(defconstant jclass-ix-access 12)
(defconstant jclass-ix-this 16)
(defconstant jclass-ix-super 20)
(defconstant jclass-ix-ninterfaces 24)
(defconstant jclass-ix-interfaces 28)
(defconstant jclass-ix-nfields 32)
(defconstant jclass-ix-fields 36)
(defconstant jclass-ix-nmethods 40)
(defconstant jclass-ix-methods 44)
(defconstant jclass-ix-cp 48)
(defconstant jclass-ix-size 52)
;;; a field's and a method's words
(defconstant jclass-field-size 16)
(defconstant jclass-f-access 0)
(defconstant jclass-f-name 4)
(defconstant jclass-f-desc 8)
(defconstant jclass-f-const 12)
(defconstant jclass-method-size 48)
(defconstant jclass-m-access 0)
(defconstant jclass-m-name 4)
(defconstant jclass-m-desc 8)
(defconstant jclass-m-hascode 12)
(defconstant jclass-m-maxstack 16)
(defconstant jclass-m-maxlocals 20)
(defconstant jclass-m-codelen 24)
(defconstant jclass-m-code 28)
(defconstant jclass-m-nxtab 32)
(defconstant jclass-m-xtab 36)
(defconstant jclass-m-smt 40)
(defconstant jclass-m-smtlen 44)

(declaim (type u32 *jclass-end*))
(defparameter *jclass-end* 0)

;;; the class file's items
(defun ju8 (cf p) (declare (type u32 cf p)) (mem-read 8 (+ cf p)))
(defun ju16 (cf p) (declare (type u32 cf p)) (logior (ash (mem-read 8 (+ cf p)) 8) (mem-read 8 (+ cf p 1))))
(defun ju32 (cf p) (declare (type u32 cf p)) (logior (ash (ju16 cf p) 16) (ju16 cf (+ p 2))))

(defun jclass-cp-offset (ix i)
  "the file offset of constant pool entry I, or 0 (outside the pool, unusable)"
  (declare (type u32 ix i))
  (if (>= i (mem-read 32 (+ ix jclass-ix-cpcount))) 0 (mem-read 32 (+ (mem-read 32 (+ ix jclass-ix-cp)) (* 4 i)))))

;; T when constant pool entry I of the class at CF (index IX) is the
;; CONSTANT_Utf8 of the string literal S (its bytes, ASCII)
(defmacro jclass-utf8= (cf ix i s)
  (let ((o (gensym "O")))
    `(let ((,o (jclass-cp-offset ,ix ,i)))
       (and (/= ,o 0) (= (ju8 ,cf ,o) 1) (= (ju16 ,cf (+ ,o 1)) ,(length s)) (bytes= (+ ,cf ,o 3) ,s)))))

(defun jclass-parse (cf size ix room)
  "read the class file of SIZE bytes at CF into the index at IX (ROOM bytes): FMT-OK or a failure"
  (declare (type u32 cf size ix room))
  (block parse
    (let ((p 0) (n 0) (top (+ ix jclass-ix-size)))
      (declare (type u64 p n top))
      (macrolet ((need (k) `(when (> (+ p ,k) size) (return-from parse fmt-e-format)))
                 (take (k) `(let ((at p)) (need ,k) (setq p (+ p ,k)) at))
                 (table (bytes) `(let ((at top))
                                   (setq top (+ top ,bytes))
                                   (when (> top (+ ix room)) (return-from parse fmt-e-space))
                                   at))
                 (put (a v) `(mem-write 32 ,a ,v))
                 (skip-attributes ()
                   `(let ((na (ju16 cf (take 2))))
                      (dotimes (k na) (need 6) (setq p (+ p 6 (ju32 cf (+ p 2)))) (need 0)))))
        (need 10)
        (unless (= (ju32 cf 0) jclass-magic) (return-from parse fmt-e-format))
        (when (> (+ ix jclass-ix-size) (+ ix room)) (return-from parse fmt-e-space))
        (put (+ ix jclass-ix-minor) (ju16 cf 4))
        (put (+ ix jclass-ix-major) (ju16 cf 6))
        (when (or (< (ju16 cf 6) 45) (> (ju16 cf 6) 65)) (return-from parse fmt-e-unsupported))
        (setq n (ju16 cf 8) p 10)
        (put (+ ix jclass-ix-cpcount) n)
        ;; the constant pool [JVMS21] 4.4, table 4.4-B
        (let ((cp (table (* 4 n))) (i 1))
          (declare (type u64 i))
          (put (+ ix jclass-ix-cp) cp)
          (put cp 0)
          (loop (when (>= i n) (return))
                (let ((tag (ju8 cf (take 1))))
                  (put (+ cp (* 4 i)) (- p 1))
                  (case tag
                    (1 (need 2) (setq p (+ p 2 (ju16 cf p))) (need 0))                ; Utf8
                    ((3 4) (take 4))                                                     ; Integer Float
                    ((5 6) (take 8)                                                      ; Long Double: two indices
                     (setq i (+ i 1))
                     (when (< i n) (put (+ cp (* 4 i)) 0)))
                    ((7 8 16 19 20) (take 2))                                            ; Class String MethodType Module Package
                    ((9 10 11 12 17 18) (take 4))                                        ; refs, NameAndType, Dynamic, InvokeDynamic
                    (15 (take 3))                                                        ; MethodHandle
                    (t (return-from parse fmt-e-format))))
                (setq i (+ i 1))))
        (need 8)
        (put (+ ix jclass-ix-access) (ju16 cf p))
        (put (+ ix jclass-ix-this) (ju16 cf (+ p 2)))
        (put (+ ix jclass-ix-super) (ju16 cf (+ p 4)))
        (when (or (= (ju16 cf (+ p 2)) 0) (>= (ju16 cf (+ p 2)) n) (>= (ju16 cf (+ p 4)) n))
          (return-from parse fmt-e-format))
        (setq p (+ p 6))
        ;; interfaces
        (let ((ni (ju16 cf (take 2))))
          (put (+ ix jclass-ix-ninterfaces) ni)
          (put (+ ix jclass-ix-interfaces) p)
          (take (* 2 ni)))
        ;; fields [JVMS21] 4.5
        (let* ((nf (ju16 cf (take 2))) (ft (table (* jclass-field-size nf))))
          (put (+ ix jclass-ix-nfields) nf)
          (put (+ ix jclass-ix-fields) ft)
          (dotimes (k nf)
            (let ((f (+ ft (* jclass-field-size k))) (at (take 6)))
              (put (+ f jclass-f-access) (ju16 cf at))
              (put (+ f jclass-f-name) (ju16 cf (+ at 2)))
              (put (+ f jclass-f-desc) (ju16 cf (+ at 4)))
              (put (+ f jclass-f-const) 0)
              (let ((na (ju16 cf (take 2))))
                (dotimes (j na)
                  (need 6)
                  (let ((name (ju16 cf p)) (len (ju32 cf (+ p 2))))
                    (when (and (= len 2) (jclass-utf8= cf ix name "ConstantValue"))
                      (need 8)
                      (put (+ f jclass-f-const) (ju16 cf (+ p 6))))
                    (setq p (+ p 6 len))
                    (need 0)))))))
        ;; methods [JVMS21] 4.6, their Code 4.7.3
        (let* ((nm (ju16 cf (take 2))) (mt (table (* jclass-method-size nm))))
          (put (+ ix jclass-ix-nmethods) nm)
          (put (+ ix jclass-ix-methods) mt)
          (dotimes (k nm)
            (let ((m (+ mt (* jclass-method-size k))) (at (take 6)))
              (dotimes (w 12) (put (+ m (* 4 w)) 0))
              (put (+ m jclass-m-access) (ju16 cf at))
              (put (+ m jclass-m-name) (ju16 cf (+ at 2)))
              (put (+ m jclass-m-desc) (ju16 cf (+ at 4)))
              (let ((na (ju16 cf (take 2))))
                (dotimes (j na)
                  (need 6)
                  (let ((name (ju16 cf p)) (len (ju32 cf (+ p 2))) (end (+ p 6 (ju32 cf (+ p 2)))))
                    (when (> end size) (return-from parse fmt-e-format))
                    (when (jclass-utf8= cf ix name "Code")
                      (setq p (+ p 6))
                      (need 8)
                      (put (+ m jclass-m-hascode) 1)
                      (put (+ m jclass-m-maxstack) (ju16 cf p))
                      (put (+ m jclass-m-maxlocals) (ju16 cf (+ p 2)))
                      (put (+ m jclass-m-codelen) (ju32 cf (+ p 4)))
                      (setq p (+ p 8))
                      (put (+ m jclass-m-code) p)
                      (take (ju32 cf (- p 4)))
                      (let ((nx (ju16 cf (take 2))))
                        (put (+ m jclass-m-nxtab) nx)
                        (put (+ m jclass-m-xtab) p)
                        (take (* 8 nx)))
                      (let ((nc (ju16 cf (take 2))))
                        (dotimes (c nc)
                          (need 6)
                          (when (jclass-utf8= cf ix (ju16 cf p) "StackMapTable")
                            (put (+ m jclass-m-smt) (+ p 6))
                            (put (+ m jclass-m-smtlen) (ju32 cf (+ p 2))))
                          (setq p (+ p 6 (ju32 cf (+ p 2))))
                          (need 0)))
                      (unless (= p end) (return-from parse fmt-e-format)))
                    (setq p end)
                    (need 0)))))))
        ;; the class's attributes [JVMS21] 4.7
        (skip-attributes)
        (unless (= p size) (return-from parse fmt-e-format))
        (setq *jclass-end* top)
        fmt-ok))))
