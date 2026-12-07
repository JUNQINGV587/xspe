;;;; arith.lisp - AVM1 arithmetic, logic, bitwise, comparisons and conversions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm1)

(defun avm1-push-f64 (cpu bits)
  (declare (type avm1 cpu) (type (unsigned-byte 64) bits))
  (push-tv +t-num+ bits))

(defun avm1-push-bool (cpu b)
  (declare (type avm1 cpu) (type (unsigned-byte 1) b))
  (push-tv +t-bool+ b))

(defun avm1-concat-str (cpu a b)
  "allocate string A || B -> string record addr, or 0 on OOM"
  (declare (type avm1 cpu) (type (unsigned-byte 32) a b))
  (with-isa (avm1)
    (let* ((la (if (= a 0) 0 (mem 32 (+ a +str-len+))))
           (lb (if (= b 0) 0 (mem 32 (+ b +str-len+))))
           (s (avm1-alloc cpu (wrap 32 (+ +str-header+ la lb 1)))))
      (declare (type (unsigned-byte 32) la lb s))
      (when (/= s 0)
        (set-mem 32 (+ s +str-len+) (wrap 32 (+ la lb)))
        (let ((i 0))
          (declare (type (unsigned-byte 32) i))
          (loop (when (>= i la) (return))
                (set-mem 8 (+ s +str-data+ i) (mem 8 (+ a +str-data+ i)))
                (setq i (+ i 1)))
          (setq i 0)
          (loop (when (>= i lb) (return))
                (set-mem 8 (+ s +str-data+ la i) (mem 8 (+ b +str-data+ i)))
                (setq i (+ i 1))))
        (set-mem 8 (+ s +str-data+ la lb) 0))
      s)))

(defun avm1-str-lt (a b)
  (declare (type (unsigned-byte 32) a b))
  (with-isa (avm1)
    (let* ((la (if (= a 0) 0 (mem 32 (+ a +str-len+))))
           (lb (if (= b 0) 0 (mem 32 (+ b +str-len+))))
           (n (if (< la lb) la lb))
           (i 0))
      (declare (type (unsigned-byte 32) la lb n i))
      (loop (when (>= i n) (return (b2i (< la lb))))
            (let ((ca (mem 8 (+ a +str-data+ i)))
                  (cb (mem 8 (+ b +str-data+ i))))
              (when (< ca cb) (return 1))
              (when (> ca cb) (return 0)))
            (setq i (+ i 1))))))

(defun avm1-str-lit (cpu s)
  (declare (type avm1 cpu))
  (declare (ignore cpu s))
  0)

;;; SWF 4 numeric arithmetic
(defavm1 action-add
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-f64 cpu (fadd :f64 :rne a b))))

(defavm1 action-subtract
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-f64 cpu (fsub :f64 :rne a b))))

(defavm1 action-multiply
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-f64 cpu (fmul :f64 :rne a b))))

(defavm1 action-divide
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-f64 cpu (fdiv :f64 :rne a b))))

(defavm1 action-modulo
  (let* ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
         (a (avm1-to-f64 (stack-tag -2) (stack-val -2)))
         (r (frem :f64 a b)))
    (move-sp -2)
    (avm1-push-f64 cpu (if (or (fnan-p :f64 r) (fzero-p :f64 r) (= (fsign :f64 r) (fsign :f64 a)))
                           r
                           (fadd :f64 :rne r (fcopysign :f64 b a))))))

(defavm1 action-equals
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-bool cpu (feq :f64 a b))))

(defavm1 action-less
  (let ((b (avm1-to-f64 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-f64 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-bool cpu (flt :f64 a b))))

(defavm1 action-and
  (let ((b (avm1-to-bool (stack-tag -1) (stack-val -1)))
        (a (avm1-to-bool (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-bool cpu (logand a b))))

(defavm1 action-or
  (let ((b (avm1-to-bool (stack-tag -1) (stack-val -1)))
        (a (avm1-to-bool (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (avm1-push-bool cpu (logior a b))))

(defavm1 action-not
  (let ((a (avm1-to-bool (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (avm1-push-bool cpu (- 1 a))))

(defavm1 action-to-integer
  (let ((i (avm1-to-i32 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (push-tv +t-int+ i)))

;;; SWF 5+ typed arithmetic and comparisons
(defavm1 action-add2
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (cond ((and (= ta +t-str+) (= tb +t-str+))
           (let ((s (avm1-concat-str cpu (wrap 32 va) (wrap 32 vb))))
             (if (= s 0) (raise :refused :address 1) (push-tv +t-str+ s))))
          ((and (= ta +t-int+) (= tb +t-int+))
           (let ((sum (+ (sext 32 va) (sext 32 vb))))
             (if (and (>= sum -2147483648) (<= sum 2147483647))
                 (push-tv +t-int+ (wrap 32 sum))
                 (avm1-push-f64 cpu (fadd :f64 :rne (avm1-to-f64 ta va) (avm1-to-f64 tb vb))))))
          (t (avm1-push-f64 cpu (fadd :f64 :rne (avm1-to-f64 ta va) (avm1-to-f64 tb vb)))))))

(defavm1 action-less2
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (if (and (= ta +t-str+) (= tb +t-str+))
        (avm1-push-bool cpu (avm1-str-lt (wrap 32 va) (wrap 32 vb)))
        (avm1-push-bool cpu (flt :f64 (avm1-to-f64 ta va) (avm1-to-f64 tb vb))))))

(defavm1 action-greater
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (if (and (= ta +t-str+) (= tb +t-str+))
        (avm1-push-bool cpu (avm1-str-lt (wrap 32 vb) (wrap 32 va)))
        (avm1-push-bool cpu (flt :f64 (avm1-to-f64 tb vb) (avm1-to-f64 ta va))))))

(defun avm1-eq2 (ta va tb vb)
  (declare (type (unsigned-byte 8) ta tb) (type (unsigned-byte 64) va vb))
  (cond ((and (or (= ta +t-undef+) (= ta +t-null+))
              (or (= tb +t-undef+) (= tb +t-null+)))
         1)
        ((and (= ta +t-str+) (= tb +t-str+))
         (avm1-str-eq (wrap 32 va) (wrap 32 vb)))
        ((or (= ta +t-obj+) (= ta +t-arr+) (= ta +t-fn+)
             (= tb +t-obj+) (= tb +t-arr+) (= tb +t-fn+))
         (b2i (and (= ta tb) (= va vb))))
        ((or (= ta +t-undef+) (= ta +t-null+) (= tb +t-undef+) (= tb +t-null+))
         0)
        (t (feq :f64 (avm1-to-f64 ta va) (avm1-to-f64 tb vb)))))

(defavm1 action-equals2
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (avm1-push-bool cpu (avm1-eq2 ta va tb vb))))

(defavm1 action-strict-equals
  (let ((tb (stack-tag -1)) (vb (stack-val -1))
        (ta (stack-tag -2)) (va (stack-val -2)))
    (move-sp -2)
    (cond ((and (or (= ta +t-int+) (= ta +t-num+)) (or (= tb +t-int+) (= tb +t-num+)))
           (avm1-push-bool cpu (feq :f64 (avm1-to-f64 ta va) (avm1-to-f64 tb vb))))
          ((/= ta tb) (avm1-push-bool cpu 0))
          ((or (= ta +t-undef+) (= ta +t-null+)) (avm1-push-bool cpu 1))
          ((= ta +t-str+) (avm1-push-bool cpu (avm1-str-eq (wrap 32 va) (wrap 32 vb))))
          (t (avm1-push-bool cpu (b2i (= va vb)))))))

(defavm1 action-to-number
  (let ((d (avm1-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (avm1-push-f64 cpu d)))

(defavm1 action-to-string
  (let ((tag (stack-tag -1))
        (val (stack-val -1)))
    (if (= tag +t-str+)
        nil
        (raise :native :address #x4C))))

(defavm1 action-increment
  (let ((d (avm1-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (avm1-push-f64 cpu (fadd :f64 :rne d #x3FF0000000000000))))

(defavm1 action-decrement
  (let ((d (avm1-to-f64 (stack-tag -1) (stack-val -1))))
    (move-sp -1)
    (avm1-push-f64 cpu (fsub :f64 :rne d #x3FF0000000000000))))

;;; Bitwise operations (ToInt32 / ToUInt32)
(defavm1 action-bit-and
  (let ((b (avm1-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logand a b))))

(defavm1 action-bit-or
  (let ((b (avm1-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logior a b))))

(defavm1 action-bit-xor
  (let ((b (avm1-to-i32 (stack-tag -1) (stack-val -1)))
        (a (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (logxor a b))))

(defavm1 action-bit-lshift
  (let ((b (logand (avm1-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (ash a b)))))

(defavm1 action-bit-rshift
  (let ((b (logand (avm1-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (push-tv +t-int+ (wrap 32 (ash (sext 32 a) (- b))))))

(defavm1 action-bit-urshift
  (let ((b (logand (avm1-to-u32 (stack-tag -1) (stack-val -1)) 31))
        (a (avm1-to-u32 (stack-tag -2) (stack-val -2))))
    (move-sp -2)
    (let ((r (wrap 32 (ash a (- b)))))
      (if (< r #x80000000)
          (push-tv +t-int+ r)
          (avm1-push-f64 cpu (int-to-f :f64 :rne r))))))

;;; String actions
(defavm1 action-string-add
  (let ((b (wrap 32 (stack-val -1)))
        (a (wrap 32 (stack-val -2))))
    (if (and (= (stack-tag -1) +t-str+) (= (stack-tag -2) +t-str+))
        (let ((s (avm1-concat-str cpu a b)))
          (move-sp -2)
          (if (= s 0) (raise :refused :address 1) (push-tv +t-str+ s)))
        (raise :refused :address #x21))))

(defavm1 action-string-equals
  (let ((b (wrap 32 (stack-val -1)))
        (a (wrap 32 (stack-val -2))))
    (if (and (= (stack-tag -1) +t-str+) (= (stack-tag -2) +t-str+))
        (progn (move-sp -2) (avm1-push-bool cpu (avm1-str-eq a b)))
        (raise :refused :address #x13))))

(defavm1 action-string-less
  (let ((b (wrap 32 (stack-val -1)))
        (a (wrap 32 (stack-val -2))))
    (if (and (= (stack-tag -1) +t-str+) (= (stack-tag -2) +t-str+))
        (progn (move-sp -2) (avm1-push-bool cpu (avm1-str-lt a b)))
        (raise :refused :address #x29))))

(defavm1 action-string-greater
  (let ((b (wrap 32 (stack-val -1)))
        (a (wrap 32 (stack-val -2))))
    (if (and (= (stack-tag -1) +t-str+) (= (stack-tag -2) +t-str+))
        (progn (move-sp -2) (avm1-push-bool cpu (avm1-str-lt b a)))
        (raise :refused :address #x68))))

(defavm1 action-string-length
  (if (= (stack-tag -1) +t-str+)
      (let ((len (mem 32 (+ (wrap 32 (stack-val -1)) +str-len+))))
        (move-sp -1)
        (push-tv +t-int+ len))
      (raise :refused :address #x14)))

(defavm1 action-string-extract
  (let ((cnt (avm1-to-i32 (stack-tag -1) (stack-val -1)))
        (idx (avm1-to-i32 (stack-tag -2) (stack-val -2))))
    (if (= (stack-tag -3) +t-str+)
        (let* ((s (wrap 32 (stack-val -3)))
               (slen (mem 32 (+ s +str-len+)))
               (i0 (if (<= (sext 32 idx) 1) 0 (- (sext 32 idx) 1)))
               (take (if (<= (sext 32 cnt) 0) 0 (sext 32 cnt)))
               (start (if (> i0 slen) slen i0))
               (avail (- slen start))
               (n (if (> take avail) avail take))
               (ns (avm1-make-str cpu (wrap 32 (+ s +str-data+ start)) (wrap 32 n))))
          (move-sp -3)
          (if (= ns 0) (raise :refused :address 1) (push-tv +t-str+ ns)))
        (raise :refused :address #x15))))

(defavm1 action-char-to-ascii
  (if (= (stack-tag -1) +t-str+)
      (let* ((s (wrap 32 (stack-val -1)))
             (c (if (> (mem 32 (+ s +str-len+)) 0) (mem 8 (+ s +str-data+)) 0)))
        (move-sp -1)
        (push-tv +t-int+ c))
      (raise :refused :address #x32)))

(defavm1 action-ascii-to-char
  (let ((c (logand (avm1-to-u32 (stack-tag -1) (stack-val -1)) #xFF))
        (s (avm1-alloc cpu (wrap 32 (+ +str-header+ 2)))))
    (move-sp -1)
    (if (= s 0)
        (raise :refused :address 1)
        (progn (set-mem 32 (+ s +str-len+) 1)
               (set-mem 8 (+ s +str-data+) c)
               (set-mem 8 (+ s +str-data+ 1) 0)
               (push-tv +t-str+ s)))))

(defavm1 action-mb-string-length (raise :refused :address #x31))
(defavm1 action-mb-string-extract (raise :refused :address #x35))
(defavm1 action-mb-char-to-ascii (raise :refused :address #x36))
(defavm1 action-mb-ascii-to-char (raise :refused :address #x37))

(defavm1 action-type-of
  (raise :native :address #x45))
