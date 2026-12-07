;;;; math_strict.lisp - Emit strict IEEE 754 f32 & f16 AIR compute kernels for hardware testing.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.air)

(defvar *air-math-out-dir* nil)

(defun write-mlib (path lib len)
  (with-open-file (f path :direction :output :if-exists :supersede
                     :element-type '(unsigned-byte 8))
    (let ((buf (air-mtlb-bytes lib)))
      (dotimes (i len)
        (write-byte (aref buf i) f)))))

(defun build-strict-f32-kernel (sh)
  ;; k_f32(in0[0], in1[1], in2[2], out[3], cmp_out[4], uint tid)
  ;; out[tid * 8 + 0] = in0 + in1
  ;; out[tid * 8 + 1] = in0 - in1
  ;; out[tid * 8 + 2] = in0 * in1
  ;; out[tid * 8 + 3] = in0 / in1
  ;; out[tid * 8 + 4] = -in0
  ;; out[tid * 8 + 5] = (in0 * in1) + in2   (must NOT contract to FMA!)
  ;; cmp_out[tid]     = olt | (oeq << 1) | (uno << 2) | (ueq << 3)
  (ais-begin-compute sh)
  (ais-set-lit-name sh "k_f32")
  (let* ((p0 (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-f32-dev+ 0 0))
         (p1 (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-f32-dev+ 1 0))
         (p2 (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-f32-dev+ 2 0))
         (pout (ais-add-param sh +ap-buf-dev-rw+ +aty-ptr-f32-dev+ 3 0))
         (pcmp (ais-add-param sh +ap-buf-dev-rw+ +aty-ptr-i32-dev+ 4 0))
         (tid (ais-add-param sh +ap-tid+ +aty-i32+ 0 0))
         (a (ais-buffer-load sh p0 +aty-f32+ +aty-ptr-f32-dev+ tid 4))
         (b (ais-buffer-load sh p1 +aty-f32+ +aty-ptr-f32-dev+ tid 4))
         (c (ais-buffer-load sh p2 +aty-f32+ +aty-ptr-f32-dev+ tid 4))
         (r-add (ais-fop sh +aty-f32+ +binop-add+ a b))
         (r-sub (ais-fop sh +aty-f32+ +binop-sub+ a b))
         (r-mul (ais-fop sh +aty-f32+ +binop-mul+ a b))
         (r-div (ais-fop sh +aty-f32+ +binop-sdiv+ a b))
         (r-neg (ais-unop sh +aty-f32+ +unop-fneg+ a))
         (r-nc  (ais-fop sh +aty-f32+ +binop-add+ r-mul c))
         (c8 (ais-const-i32 sh 8))
         (c1 (ais-const-i32 sh 1))
         (c2 (ais-const-i32 sh 2))
         (c3 (ais-const-i32 sh 3))
         (c4 (ais-const-i32 sh 4))
         (c5 (ais-const-i32 sh 5))
         (base (ais-binop sh +aty-i32+ +binop-mul+ tid c8))
         (i1 (ais-binop sh +aty-i32+ +binop-add+ base c1))
         (i2 (ais-binop sh +aty-i32+ +binop-add+ base c2))
         (i3 (ais-binop sh +aty-i32+ +binop-add+ base c3))
         (i4 (ais-binop sh +aty-i32+ +binop-add+ base c4))
         (i5 (ais-binop sh +aty-i32+ +binop-add+ base c5))
         ;; fcmp flags
         (b-olt (ais-cast sh +aty-i32+ +cast-zext+ (ais-fcmp sh +aty-i1+ +fcmp-olt+ a b)))
         (b-oeq (ais-cast sh +aty-i32+ +cast-zext+ (ais-fcmp sh +aty-i1+ +fcmp-oeq+ a b)))
         (b-uno (ais-cast sh +aty-i32+ +cast-zext+ (ais-fcmp sh +aty-i1+ +fcmp-uno+ a b)))
         (b-ueq (ais-cast sh +aty-i32+ +cast-zext+ (ais-fcmp sh +aty-i1+ +fcmp-ueq+ a b)))
         (m1 (ais-binop sh +aty-i32+ +binop-shl+ b-oeq c1))
         (m2 (ais-binop sh +aty-i32+ +binop-shl+ b-uno c2))
         (m3 (ais-binop sh +aty-i32+ +binop-shl+ b-ueq c3))
         (flags (ais-binop sh +aty-i32+ +binop-or+
                           (ais-binop sh +aty-i32+ +binop-or+ b-olt m1)
                           (ais-binop sh +aty-i32+ +binop-or+ m2 m3))))
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ base r-add 4)
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ i1 r-sub 4)
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ i2 r-mul 4)
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ i3 r-div 4)
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ i4 r-neg 4)
    (ais-buffer-store sh pout +aty-f32+ +aty-ptr-f32-dev+ i5 r-nc 4)
    (ais-buffer-store sh pcmp +aty-i32+ +aty-ptr-i32-dev+ tid flags 4)
    (ais-ret sh 0))
  (ais-finish sh))

(defun build-strict-f16-kernel (sh)
  ;; k_f16(a[0], b[1], out[2], uint tid): out[tid] = a[tid] + b[tid] in half
  (ais-begin-compute sh)
  (ais-set-lit-name sh "k_f16")
  (let* ((pa (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-f16-dev+ 0 0))
         (pb (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-f16-dev+ 1 0))
         (po (ais-add-param sh +ap-buf-dev-rw+ +aty-ptr-f16-dev+ 2 0))
         (tid (ais-add-param sh +ap-tid+ +aty-i32+ 0 0))
         (va (ais-buffer-load sh pa +aty-f16+ +aty-ptr-f16-dev+ tid 2))
         (vb (ais-buffer-load sh pb +aty-f16+ +aty-ptr-f16-dev+ tid 2))
         (sum (ais-fop sh +aty-f16+ +binop-add+ va vb)))
    (ais-buffer-store sh po +aty-f16+ +aty-ptr-f16-dev+ tid sum 2)
    (ais-ret sh 0))
  (ais-finish sh))

(let ((sh (make-air-shader)))
  (let ((len32 (build-strict-f32-kernel sh)))
    (when *air-math-out-dir*
      (write-mlib (format nil "~A/strict_f32.metallib" *air-math-out-dir*) (ash-mtlb sh) len32)))
  (let ((len16 (build-strict-f16-kernel sh)))
    (when *air-math-out-dir*
      (write-mlib (format nil "~A/strict_f16.metallib" *air-math-out-dir*) (ash-mtlb sh) len16))))
