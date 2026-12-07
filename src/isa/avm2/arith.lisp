;;;; arith.lisp - AVM2 arithmetic, bitwise, comparison, and type conversion instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(defun avm2-concat-str (cpu a b)
  (declare (type avm2 cpu) (type (unsigned-byte 32) a b))
  (with-isa (avm2)
    (let* ((la (if (= a 0) 0 (mem 32 (+ a +avm2-str-len+))))
           (lb (if (= b 0) 0 (mem 32 (+ b +avm2-str-len+))))
           (s (avm2-alloc cpu (wrap 32 (+ +avm2-str-header+ la lb 1)))))
      (declare (type (unsigned-byte 32) la lb s))
      (when (/= s 0)
        (set-mem 32 (+ s +avm2-str-len+) (wrap 32 (+ la lb)))
        (let ((i 0))
          (declare (type (unsigned-byte 32) i))
          (loop (when (>= i la) (return))
                (set-mem 8 (+ s +avm2-str-data+ i) (mem 8 (+ a +avm2-str-data+ i)))
                (setq i (+ i 1)))
          (setq i 0)
          (loop (when (>= i lb) (return))
                (set-mem 8 (+ s +avm2-str-data+ la i) (mem 8 (+ b +avm2-str-data+ i)))
                (setq i (+ i 1))))
        (set-mem 8 (+ s +avm2-str-data+ la lb) 0))
      s)))

(defun avm2-str-lt (a b)
  (declare (type (unsigned-byte 32) a b))
  (with-isa (avm2)
    (let* ((la (if (= a 0) 0 (mem 32 (+ a +avm2-str-len+))))
           (lb (if (= b 0) 0 (mem 32 (+ b +avm2-str-len+))))
           (n (if (< la lb) la lb))
           (i 0))
      (declare (type (unsigned-byte 32) la lb n i))
      (loop (when (>= i n) (return (b2i (< la lb))))
            (let ((ca (mem 8 (+ a +avm2-str-data+ i)))
                  (cb (mem 8 (+ b +avm2-str-data+ i))))
              (when (< ca cb) (return 1))
              (when (> ca cb) (return 0)))
            (setq i (+ i 1))))))

(defun avm2-eq (ta va tb vb)
  "abstract equality [AVM2] 5.1 / ECMA-262 11.9.3"
  (declare (type (unsigned-byte 8) ta tb) (type (unsigned-byte 64) va vb))
  (cond ((and (or (= ta +t-undef+) (= ta +t-null+))
              (or (= tb +t-undef+) (= tb +t-null+)))
         1)
        ((and (= ta +t-str+) (= tb +t-str+))
         (avm2-str-eq (wrap 32 va) (wrap 32 vb)))
        ((or (= ta +t-obj+) (= ta +t-arr+) (= ta +t-cls+) (= ta +t-fn+)
             (= tb +t-obj+) (= tb +t-arr+) (= tb +t-cls+) (= tb +t-fn+))
         (b2i (and (= ta tb) (= va vb))))
        ((or (= ta +t-undef+) (= ta +t-null+) (= tb +t-undef+) (= tb +t-null+))
         0)
        (t (feq :f64 (avm2-to-f64 ta va) (avm2-to-f64 tb vb)))))

(defun avm2-strict-eq (ta va tb vb)
  (declare (type (unsigned-byte 8) ta tb) (type (unsigned-byte 64) va vb))
  (cond ((and (or (= ta +t-int+) (= ta +t-uint+) (= ta +t-num+))
              (or (= tb +t-int+) (= tb +t-uint+) (= tb +t-num+)))
         (feq :f64 (avm2-to-f64 ta va) (avm2-to-f64 tb vb)))
        ((/= ta tb) 0)
        ((or (= ta +t-undef+) (= ta +t-null+)) 1)
        ((= ta +t-str+) (avm2-str-eq (wrap 32 va) (wrap 32 vb)))
        ((= ta +t-bool+) (b2i (= (b2i (/= va 0)) (b2i (/= vb 0)))))
        (t (b2i (= va vb)))))

(defun avm2-lt (ta va tb vb)
  "1 if A < B, 0 if A >= B or undefined"
  (declare (type (unsigned-byte 8) ta tb) (type (unsigned-byte 64) va vb))
  (if (and (= ta +t-str+) (= tb +t-str+))
      (avm2-str-lt (wrap 32 va) (wrap 32 vb))
      (flt :f64 (avm2-to-f64 ta va) (avm2-to-f64 tb vb))))

(defun avm2-le (ta va tb vb)
  (declare (type (unsigned-byte 8) ta tb) (type (unsigned-byte 64) va vb))
  (if (and (= ta +t-str+) (= tb +t-str+))
      (- 1 (avm2-str-lt (wrap 32 vb) (wrap 32 va)))
      (fle :f64 (avm2-to-f64 ta va) (avm2-to-f64 tb vb))))

;;; Arithmetic
(defavm2 add
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (cond ((and (= ta +t-str+) (= tb +t-str+))
           (let ((s (avm2-concat-str cpu (wrap 32 va) (wrap 32 vb))))
             (if (= s 0) (raise :refused :address 1) (push-tv +t-str+ s))))
          ((and (= ta +t-int+) (= tb +t-int+))
           (let ((sum (+ (sext 32 va) (sext 32 vb))))
             (if (and (>= sum -2147483648) (<= sum 2147483647))
                 (push-tv +t-int+ (wrap 32 sum))
                 (push-tv +t-num+ (fadd :f64 :rne (avm2-to-f64 ta va) (avm2-to-f64 tb vb))))))
          (t (push-tv +t-num+ (fadd :f64 :rne (avm2-to-f64 ta va) (avm2-to-f64 tb vb)))))))

(defavm2 add_i
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (+ (sext 32 a) (sext 32 b))))))

(defavm2 subtract
  (let ((b (avm2-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-num+ (fsub :f64 :rne a b))))

(defavm2 subtract_i
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (- (sext 32 a) (sext 32 b))))))

(defavm2 multiply
  (let ((b (avm2-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-num+ (fmul :f64 :rne a b))))

(defavm2 multiply_i
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (* (sext 32 a) (sext 32 b))))))

(defavm2 divide
  (let ((b (avm2-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-num+ (fdiv :f64 :rne a b))))

(defavm2 modulo
  (let* ((b (avm2-to-f64 (stack-tag -1) (stack-val -1)))
         (a (avm2-to-f64 (stack-tag -2) (stack-val -2)))
         (r (frem :f64 a b)))
    (move-sp -2)
    (push-tv +t-num+ (if (or (fnan-p :f64 r) (fzero-p :f64 r) (= (fsign :f64 r) (fsign :f64 a)))
                         r
                         (fadd :f64 :rne r (fcopysign :f64 b a))))))

(defavm2 negate
  (let ((a (avm2-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-num+ (fneg :f64 a))))

(defavm2 negate_i
  (let ((a (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (- (sext 32 a))))))

(defavm2 increment
  (let ((a (avm2-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-num+ (fadd :f64 :rne a #x3FF0000000000000))))

(defavm2 decrement
  (let ((a (avm2-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-num+ (fsub :f64 :rne a #x3FF0000000000000))))

(defavm2 increment_i
  (let ((a (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (+ (sext 32 a) 1)))))

(defavm2 decrement_i
  (let ((a (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (- (sext 32 a) 1)))))

(defavm2 inclocal
  (let* ((idx (op-u30))
         (d (avm2-to-f64 (local-tag idx) (local-val idx))))
    (setf (local-tag idx) +t-num+ (local-val idx) (fadd :f64 :rne d #x3FF0000000000000))))

(defavm2 declocal
  (let* ((idx (op-u30))
         (d (avm2-to-f64 (local-tag idx) (local-val idx))))
    (setf (local-tag idx) +t-num+ (local-val idx) (fsub :f64 :rne d #x3FF0000000000000))))

(defavm2 inclocal_i
  (let* ((idx (op-u30))
         (i (avm2-to-i32 (local-tag idx) (local-val idx))))
    (setf (local-tag idx) +t-int+ (local-val idx) (wrap 32 (+ (sext 32 i) 1)))))

(defavm2 declocal_i
  (let* ((idx (op-u30))
         (i (avm2-to-i32 (local-tag idx) (local-val idx))))
    (setf (local-tag idx) +t-int+ (local-val idx) (wrap 32 (- (sext 32 i) 1)))))

;;; Bitwise
(defavm2 not
  (let ((b (avm2-to-bool (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-bool+ (- 1 b))))

(defavm2 bitnot
  (let ((a (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (lognot a)))))

(defavm2 bitand
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logand a b))))

(defavm2 bitor
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logior a b))))

(defavm2 bitxor
  (let ((b (avm2-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logxor a b))))

(defavm2 lshift
  (let ((b (logand (avm2-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (ash a b)))))

(defavm2 rshift
  (let ((b (logand (avm2-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm2-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (ash (sext 32 a) (- b))))))

(defavm2 urshift
  (let ((b (logand (avm2-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm2-to-u32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-uint+ (wrap 32 (ash a (- b))))))

;;; Comparisons
(defavm2 equals
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-eq ta va tb vb))))

(defavm2 strictequals
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-strict-eq ta va tb vb))))

(defavm2 lessthan
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-lt ta va tb vb))))

(defavm2 lessequals
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-le ta va tb vb))))

(defavm2 greaterthan
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-lt tb vb ta va))))

(defavm2 greaterequals
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (push-tv +t-bool+ (avm2-le tb vb ta va))))

;;; Coercions and conversions
(defavm2 convert_i
  (let ((i (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ i)))

(defavm2 coerce_i
  (let ((i (avm2-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ i)))

(defavm2 convert_u
  (let ((u (avm2-to-u32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-uint+ u)))

(defavm2 convert_d
  (let ((d (avm2-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-num+ d)))

(defavm2 coerce_d
  (let ((d (avm2-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-num+ d)))

(defavm2 convert_b
  (let ((b (avm2-to-bool (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-bool+ b)))

(defavm2 coerce_b
  (let ((b (avm2-to-bool (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-bool+ b)))

(defavm2 coerce_a nil)

(defavm2 coerce_s
  (let ((tg (stack-tag -1)))
    (cond ((= tg +t-str+) nil)
          ((or (= tg +t-undef+) (= tg +t-null+))
           (move-sp -1) (push-tv +t-null+ 0))
          (t (raise :native :address #x85)))))

(defavm2 convert_s
  (if (= (stack-tag -1) +t-str+)
      nil
      (raise :native :address #x70)))

(defavm2 convert_o
  (let ((tg (stack-tag -1)))
    (when (or (= tg +t-undef+) (= tg +t-null+))
      (raise :type-error :address #x77))))

(defavm2 coerce_o
  (let ((tg (stack-tag -1)))
    (when (= tg +t-undef+)
      (move-sp -1)
      (push-tv +t-null+ 0))))

(defavm2 coerce
  ;; runtime type coercion: * (0) or matching/basic types are no-ops, else runtime resolves
  (let ((mn (op-u30)))
    (declare (ignore mn))
    nil))

(defavm2 typeof
  (let ((tg (stack-tag -1))
        (s (cond ((= (stack-tag -1) +t-undef+) (avm2-make-str-lit cpu "undefined"))
                 ((= (stack-tag -1) +t-bool+) (avm2-make-str-lit cpu "boolean"))
                 ((or (= (stack-tag -1) +t-int+) (= (stack-tag -1) +t-uint+) (= (stack-tag -1) +t-num+))
                  (avm2-make-str-lit cpu "number"))
                 ((= (stack-tag -1) +t-str+) (avm2-make-str-lit cpu "string"))
                 ((= (stack-tag -1) +t-fn+) (avm2-make-str-lit cpu "function"))
                 (t (avm2-make-str-lit cpu "object")))))
    (declare (ignore tg))
    (move-sp -1)
    (if (= s 0) (raise :refused :address 1) (push-tv +t-str+ s))))

(defavm2 sxi1
  (let ((v (logand (avm2-to-i32 (stack-tag -1) (stack-val -1)) 1)))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (sext 1 v)))))

(defavm2 sxi8
  (let ((v (logand (avm2-to-i32 (stack-tag -1) (stack-val -1)) #xFF)))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (sext 8 v)))))

(defavm2 sxi16
  (let ((v (logand (avm2-to-i32 (stack-tag -1) (stack-val -1)) #xFFFF)))
    (move-sp -1)
    (push-tv +t-int+ (wrap 32 (sext 16 v)))))

(defavm2 astype (raise :refused :address #x86))
(defavm2 astypelate (raise :refused :address #x87))
(defavm2 instanceof (raise :refused :address #xB1))
(defavm2 istype (raise :refused :address #xB2))
(defavm2 istypelate (raise :refused :address #xB3))
(defavm2 in (raise :refused :address #xB4))
(defavm2 checkfilter (raise :refused :address #x78))
(defavm2 esc_xelem (raise :refused :address #x71))
(defavm2 esc_xattr (raise :refused :address #x72))
(defavm2 li8 (raise :refused :address #x35))
(defavm2 li16 (raise :refused :address #x36))
(defavm2 li32 (raise :refused :address #x37))
(defavm2 lf32 (raise :refused :address #x38))
(defavm2 lf64 (raise :refused :address #x39))
(defavm2 si8 (raise :refused :address #x3A))
(defavm2 si16 (raise :refused :address #x3B))
(defavm2 si32 (raise :refused :address #x3C))
(defavm2 sf32 (raise :refused :address #x3D))
(defavm2 sf64 (raise :refused :address #x3E))
