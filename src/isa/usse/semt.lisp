;;;; semt.lisp - the USSE's tests: VTST into a predicate, VTSTMSK into a register's mask.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From ScarletNX's usse_test.sail (Vita3K's branch_cond.cpp) [SCARLETNX]
;;;; [VITA3K]: an ALU operation of the two sources, its result compared with
;;;; zero, or (a subtraction) the sources compared. The float comparisons
;;;; are ordered (false for a NaN, also "not equal") *(unverified)*.

(in-package :isa.usse)

;; the operations (decode_test_inst)
(defconstant +to-invalid+ 0) (defconstant +to-add+ 1) (defconstant +to-sub+ 2) (defconstant +to-frc+ 3)
(defconstant +to-rcp+ 4) (defconstant +to-rsq+ 5) (defconstant +to-log+ 6) (defconstant +to-exp+ 7)
(defconstant +to-dp+ 8) (defconstant +to-min+ 9) (defconstant +to-max+ 10) (defconstant +to-dsx+ 11)
(defconstant +to-dsy+ 12) (defconstant +to-mul+ 13) (defconstant +to-iadd+ 14) (defconstant +to-isub+ 15)
(defconstant +to-imul+ 16) (defconstant +to-and+ 17) (defconstant +to-or+ 18) (defconstant +to-xor+ 19)
(defconstant +to-shl+ 20) (defconstant +to-shr+ 21) (defconstant +to-rol+ 22) (defconstant +to-asr+ 23)

(defun usse-test-op (sel op)
  "the operation of ALU SEL (0 vector floats, 1 integers, 2 bytes, 3 bitwise) and its OP"
  (declare (type (unsigned-byte 2) sel) (type (unsigned-byte 4) op))
  (case sel
    (0 (case op (2 +to-add+) (3 +to-frc+) (4 +to-rcp+) (5 +to-rsq+) (6 +to-log+) (7 +to-exp+) (8 +to-dp+)
         (9 +to-min+) (10 +to-max+) (11 +to-dsx+) (12 +to-dsy+) (13 +to-mul+) (14 +to-sub+) (otherwise +to-invalid+)))
    (1 (case op ((0 1 2 3 4 5) +to-invalid+) ((6 9 12 13) +to-iadd+) ((7 10 14 15) +to-isub+) (otherwise +to-imul+)))
    (2 (case op ((0 2) +to-iadd+) ((1 3 8) +to-isub+) ((4 6) +to-imul+) (otherwise +to-invalid+)))
    (otherwise (case op (0 +to-and+) (1 +to-or+) (2 +to-xor+) (3 +to-shl+) (4 +to-shr+) (5 +to-rol+) (7 +to-asr+)
                 (otherwise +to-invalid+)))))

(defun usse-test-type (sel op prec)
  (declare (type (unsigned-byte 2) sel) (type (unsigned-byte 4) op) (type (unsigned-byte 1) prec))
  (case sel
    (0 (if (= prec 1) +t-f32+ +t-f16+))
    (1 (cond ((< op 6) +t-unk+) ((<= op 8) +t-i16+) ((<= op 11) +t-u16+) ((or (= op 12) (= op 14)) +t-i32+) (t +t-u32+)))
    (2 +t-u8+)
    (otherwise +t-u32+)))

(defun ops-test (o insn type)
  "the sources of a test: 64-bit registers for the vector ALU, src2 one component for all with vscomp"
  (declare (type usse-ops o) (type (unsigned-byte 64) insn) (type (unsigned-byte 8) type))
  (let* ((doubled (if (= (fld 18 2) 0) 1 0)) (bits (if (= doubled 1) 8 7)))
    (usse-src12 o 2 (fld 7 7) (fld 30 2) (bit1 49) doubled bits)
    (usse-src12 o 3 (fld 0 7) (fld 28 2) (bit1 48) doubled bits)
    (set-type o 2 type)
    (set-type o 3 type)
    (when (and (= (bit1 46) 1) (= doubled 1)) (set-swz o 3 0))
    (when (= (bit1 50) 1) (add-flags o 2 +f-neg+)))
  nil)

;; USSE-TEST-ALU, USSE-TEST-COMPARE and USSE-TEST-LANE are macros, so that a lane body (VTST's,
;; VTSTMSK's) holds their choices: the operation and the comparison are the word's. X and Y are variables.
(defmacro usse-test-alu (op x y)
  "the ALU operation OP of X and Y (floats' bits or integers)"
  `(case ,op
     (1 (fadd :f32 :rne ,x ,y)) (13 (fmul :f32 :rne ,x ,y)) (9 (if (= (flt :f32 ,y ,x) 1) ,y ,x))
     (10 (if (= (flt :f32 ,x ,y) 1) ,y ,x))
     (3 (fsub :f32 :rne ,x (fround-int :f32 :rdn ,y))) (4 (fdiv :f32 :rne (one) ,x))
     (5 (fdiv :f32 :rne (one) (fsqrt :f32 :rne ,x))) (6 (flog2 :f32 ,x)) (7 (fexp2 :f32 ,x))
     (14 (wrap 32 (+ ,x ,y))) (16 (wrap 32 (* ,x ,y))) (17 (logand ,x ,y)) (18 (logior ,x ,y)) (19 (logxor ,x ,y))
     (20 (wrap 32 (ash ,x (logand ,y 31)))) (21 (ash ,x (- (logand ,y 31)))) (22 (logior (wrap 32 (ash ,x (logand ,y 31))) (ash ,x (- (logand (wrap 32 (- 32 ,y)) 31)))))
     (23 (wrap 32 (ash (sext 32 ,x) (- (logand ,y 31)))))
     (otherwise ,x)))

(defmacro usse-test-compare (float signed eq sign x y)
  "X compared with Y -> 0 or 1: SIGN 0 (in)equality, 1 less than, 2 greater than; EQ adds equality (a
   float's ordered: false for a NaN, also not equal)"
  `(cond ((= ,float 1)
          (case ,sign
            (0 (if (= ,eq 1) (feq :f32 ,x ,y) (- 1 (logior (funord :f32 ,x ,y) (feq :f32 ,x ,y)))))
            (1 (if (= ,eq 1) (fle :f32 ,x ,y) (flt :f32 ,x ,y)))
            (otherwise (if (= ,eq 1) (fle :f32 ,y ,x) (flt :f32 ,y ,x)))))
         ((= ,sign 0) (if (= ,eq 1) (b2i (= ,x ,y)) (b2i (/= ,x ,y))))
         ((= ,signed 1)
          (if (= ,sign 1)
              (if (= ,eq 1) (b2i (<= (sext 32 ,x) (sext 32 ,y))) (b2i (< (sext 32 ,x) (sext 32 ,y))))
              (if (= ,eq 1) (b2i (>= (sext 32 ,x) (sext 32 ,y))) (b2i (> (sext 32 ,x) (sext 32 ,y))))))
         (t (if (= ,sign 1) (if (= ,eq 1) (b2i (<= ,x ,y)) (b2i (< ,x ,y))) (if (= ,eq 1) (b2i (>= ,x ,y)) (b2i (> ,x ,y)))))))

;; the word's test (VTST's and VTSTMSK's fields SIGN-TEST and ZERO-TEST), on its sources' type (slot 2's)
(defmacro usse-test-lane (op x y)
  "the test of ALU OP of the lanes X and Y against zero, or (a subtraction) X against Y -> 0 or 1"
  `(if (or (= ,op +to-sub+) (= ,op +to-isub+))
       (usse-test-compare (usse-float-of 2) (usse-signed-of 2) (if (= zero-test 1) 1 0) sign-test ,x ,y)
       (usse-test-compare (usse-float-of 2) (usse-signed-of 2) (if (= zero-test 1) 1 0) sign-test
                          (usse-test-alu ,op ,x ,y) 0)))

(defun usse-test (cpu insn op type mask)
  "the test of OP of src1 and src2's components of MASK (bit c: component c held) -> a 4-bit mask of the
   components where it holds: the dot product (one result, in the first held) and the derivatives; the
   other operations are lane maps (USSE-TEST-LANE)"
  (declare (type usse cpu) (type (unsigned-byte 64) insn) (type (unsigned-byte 8) op type) (type (unsigned-byte 4) mask))
  (let* ((sign (fld 42 2)) (eq (if (= (fld 40 2) 1) 1 0)) (float (if (usse-float-type-p type) 1 0))
         (signed (if (usse-signed-type-p type) 1 0))
         (a (usse-load cpu 2 mask 0)) (b (usse-load cpu 3 mask 0)) (r 0))
    (declare (type (unsigned-byte 4) r))
    (cond ((= op +to-dp+)
           ;; the products of the components held, summed in order, compared once (in the first held)
           (let ((sum 0) (first 1))
             (declare (type (unsigned-byte 32) sum) (type (unsigned-byte 1) first))
             (dotimes (c 4)
               (when (logbitp c mask)
                 (let ((p (fmul :f32 :rne (lane 32 a c) (lane 32 b c))))
                   (setq sum (if (= first 1) p (fadd :f32 :rne sum p)) first 0))))
             (usse-test-compare float signed eq sign sum 0)))
          (t
           (let ((d (usse-derivative cpu a (if (= op +to-dsx+) 0 1))))
             (dotimes (c 4 r)
               (let ((x (lane 32 d c)))
                 (when (and (logbitp c mask) (= (usse-test-compare float signed eq sign x 0) 1))
                   (setq r (logior r (ash 1 c)))))))))))

;; a test the lanes do not hold: the dot product (across the lanes) and the derivatives (a neighbour's)
(defmacro usse-test-cross-p (op) `(or (= ,op +to-dp+) (= ,op +to-dsx+) (= ,op +to-dsy+)))

(defusse vtst "01001 pred:3 skipinv:1 . onceonly:1 syncstart:1 dest-ext:1 src1-neg:1 src1-ext:1 src2-ext:1 prec:1 vscomp:1 repeat-count:2 sign-test:2 zero-test:2 crcomb-and:1 chan:3 pdst-n:2 dest-bank:2 src1-bank:2 src2-bank:2 dest-n:7 wben:1 alu-sel:2 alu-op:4 src1-n:7 src2-n:7"
  (:doc "the test of src1's and src2's component chan into predicate register pdst-n")
  (let ((op (usse-test-op alu-sel alu-op)) (type (usse-test-type alu-sel alu-op prec)))
    (if (or (= op +to-invalid+) (= type +t-unk+) (>= chan 4) (= sign-test 3))
        (usse-unsupported cpu +why-encoding+)
        (progn
          (usse-ops-begin (usse-ops cpu) (ash 1 (logand chan 3)))
          (ops-test (usse-ops cpu) insn type)
          (if (usse-test-cross-p op)
              (let ((m (usse-test cpu insn op type (ash 1 (logand chan 3)))))
                (when (= (usse-exc cpu) 0)
                  (set-reg-field pred (p pdst-n) (if (= op +to-dp+) m (ldb (byte 1 (logand chan 3)) m)))))
              (usse-pred-write pdst-n chan
                               (vmap 32 (lambda (x y) (if (= (usse-test-lane (usse-test-op alu-sel alu-op) x y) 1) 1 0))
                                     (usse-src 2) (usse-src 3))))))))

(defun usse-test-ones (type)
  "VTSTMSK's all-ones of TYPE: a float's 1.0, an integer type's largest"
  (declare (type (unsigned-byte 8) type))
  (case type ((4 5) (one)) (0 127) (1 32767) (2 2147483647) (6 255) (7 65535) (otherwise #xFFFFFFFF)))

(defusse vtstmsk "01111 pred:3 skipinv:1 . onceonly:1 syncstart:1 dest-ext:1 src1-neg:1 src1-ext:1 src2-ext:1 prec:1 vscomp:1 repeat-count:2 sign-test:2 zero-test:2 crcomb-and:1 . mask-type:2 .. dest-bank:2 src1-bank:2 src2-bank:2 dest-n:7 wben:1 alu-sel:2 alu-op:4 src1-n:7 src2-n:7"
  (:doc "the test's result as a mask into the destination: all ones where it holds, else zero (four components
         of a vector test with mask type 2, else component x's test in each)")
  (let ((op (usse-test-op alu-sel alu-op)) (type (usse-test-type alu-sel alu-op prec)))
    (if (or (= op +to-invalid+) (= type +t-unk+) (= mask-type 3) (= wben 0) (= sign-test 3))
        (usse-unsupported cpu +why-encoding+)
        (let* ((o (usse-ops cpu)) (doubled (if (= alu-sel 0) 1 0)) (four (and (= doubled 1) (= mask-type 2))))
          (usse-ops-begin o 15)
          (ops-test o insn type)
          (usse-dest o 0 dest-n dest-bank dest-ext doubled (if (= doubled 1) 8 7))
          (set-type o 0 type)
          (if (usse-test-cross-p op)
              (let* ((m (usse-test cpu insn op type (if (or (= op +to-dp+) four) 15 1)))
                     (ones (usse-test-ones type)))
                (when (= (usse-exc cpu) 0)
                  (usse-store cpu 0
                              (if (and four (/= op +to-dp+))
                                  (vlanes 32 (c) (if (logbitp c m) ones 0))
                                  (vec4-splat (if (/= m 0) ones 0)))
                              15 0 (if (usse-float-type-p type) 1 0))))
              (progn
                (unless four
                  ;; one test, of component x, in each lane: the sources' x in every lane
                  (dotimes (k 2)
                    (set-swz o (+ k 2) (* #x1111 (ldb (byte 4 0) (aref (uo-swz o) (+ k 2)))))))
                (usse-any-write (vmap 32 (lambda (x y)
                                           (if (= (usse-test-lane (usse-test-op alu-sel alu-op) x y) 1)
                                               (usse-test-ones (usse-type-of 0)) 0))
                                      (usse-src 2) (usse-src 3)))))))))
