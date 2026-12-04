;;;; mat.lisp - the geometry engine's matrix arithmetic: 20.12 fixed point, in the 32 bits an entry keeps.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GBATEK] "DS 3D Matrix Load/Multiply" *(unverified)*: entries are signed
;;;; 20.12; a product of two matrices takes each entry's sum of products
;;;; >> 12. The arithmetic as [SCARLETNX-NDSGPU] gpu3d.c does it (melonDS's
;;;; GPU3D.cpp): the products are 64-bit, their sum wraps at 64 bits and its
;;;; bits 12 to 43 are the entry. M = S x M: S is the command's parameters
;;;; (the exec-params, read as signed), M the current matrix.

(in-package :isa.ndsgx)

(defmacro fx-sum (&rest products)
  "bits 12 to 43 of the 64-bit wrapping sum of PRODUCTS, as a signed 32-bit entry"
  `(sext 32 (wrap 32 (ash (wrap 64 (+ ,@products)) -12))))

(defmacro s32w (v) `(sext 32 (wrap 32 ,v)))

(defmacro prm (gx i) `(sext 32 (aref (gx-exec-params ,gx) ,i)))

(declaim (type (simple-array (signed-byte 32) (16)) *mtmp*))
(defvar *mtmp* (make-array 16 :element-type '(signed-byte 32) :initial-element 0))

(defun mat-identity (m)
  (declare (type (simple-array (signed-byte 32) (16)) m))
  (dotimes (i 16) (setf (aref m i) (if (= (mod i 5) 0) #x1000 0)))
  nil)

(defun mat-copy (m s)
  "M := S"
  (declare (type (simple-array (signed-byte 32) (16)) m s))
  (dotimes (i 16) (setf (aref m i) (aref s i)))
  nil)

(defun mat-stack-get (m stk at)
  "M := the 16 entries of STK (a stack of 32 matrices) at entry AT"
  (declare (type (simple-array (signed-byte 32) (16)) m) (type (simple-array (signed-byte 32) (512)) stk) (type u32 at))
  (dotimes (i 16) (setf (aref m i) (aref stk (+ (* 16 at) i))))
  nil)

(defun mat-stack-put (stk at m)
  (declare (type (simple-array (signed-byte 32) (16)) m) (type (simple-array (signed-byte 32) (512)) stk) (type u32 at))
  (dotimes (i 16) (setf (aref stk (+ (* 16 at) i)) (aref m i)))
  nil)

(defun mat-load4x4 (gx m)
  (declare (type gx gx) (type (simple-array (signed-byte 32) (16)) m))
  (dotimes (i 16) (setf (aref m i) (prm gx i)))
  nil)

(defun mat-load4x3 (gx m)
  "the 12 parameters as a 4 x 3 matrix: the fourth column 0 0 0 1.0"
  (declare (type gx gx) (type (simple-array (signed-byte 32) (16)) m))
  (dotimes (r 4)
    (dotimes (c 3) (setf (aref m (+ (* 4 r) c)) (prm gx (+ (* 3 r) c))))
    (setf (aref m (+ (* 4 r) 3)) (if (= r 3) #x1000 0)))
  nil)

(defun mat-mult (gx m rows cols)
  "M := S x M for S the parameters as ROWS rows (3 or 4) of COLS entries (3 or 4); a 4 x 3 S has
   the row 0 0 0 1.0 implied in its fourth column, a 3 x 3 one leaves M's fourth row"
  (declare (type gx gx) (type (simple-array (signed-byte 32) (16)) m) (type u8 rows cols))
  (let ((tmp *mtmp*))
    (dotimes (i 16) (setf (aref tmp i) (aref m i)))
    (dotimes (r rows)
      (dotimes (c 4)
        (let ((s0 (prm gx (* cols r))) (s1 (prm gx (+ (* cols r) 1))) (s2 (prm gx (+ (* cols r) 2)))
              (s3 (if (= cols 4) (prm gx (+ (* cols r) 3)) (if (= r 3) #x1000 0))))
          (declare (type s64 s0 s1 s2 s3))
          (setf (aref m (+ (* 4 r) c))
                (fx-sum (* s0 (aref tmp c)) (* s1 (aref tmp (+ 4 c))) (* s2 (aref tmp (+ 8 c)))
                        (* s3 (aref tmp (+ 12 c)))))))))
  nil)

(defun mat-scale (gx m)
  "rows 0 to 2 of M times parameters 0 to 2"
  (declare (type gx gx) (type (simple-array (signed-byte 32) (16)) m))
  (dotimes (r 3)
    (dotimes (c 4)
      (setf (aref m (+ (* 4 r) c)) (s32w (ash (* (prm gx r) (aref m (+ (* 4 r) c))) -12)))))
  nil)

(defun mat-translate (gx m)
  "row 3 of M plus parameters 0 to 2 times rows 0 to 2"
  (declare (type gx gx) (type (simple-array (signed-byte 32) (16)) m))
  (dotimes (c 4)
    (setf (aref m (+ 12 c))
          (s32w (+ (aref m (+ 12 c))
                   (fx-sum (* (prm gx 0) (aref m c)) (* (prm gx 1) (aref m (+ 4 c))) (* (prm gx 2) (aref m (+ 8 c))))))))
  nil)

(defun gx-update-clip (gx)
  "the clip matrix: projection x position"
  (declare (type gx gx))
  (when (= (gx-clip-dirty gx) 1)
    (setf (gx-clip-dirty gx) 0)
    (let ((m (gx-clip gx)) (s (gx-pos gx)) (p (gx-proj gx)))
      (dotimes (r 4)
        (dotimes (c 4)
          (setf (aref m (+ (* 4 r) c))
                (fx-sum (* (aref s (* 4 r)) (aref p c)) (* (aref s (+ (* 4 r) 1)) (aref p (+ 4 c)))
                        (* (aref s (+ (* 4 r) 2)) (aref p (+ 8 c))) (* (aref s (+ (* 4 r) 3)) (aref p (+ 12 c)))))))))
  nil)

(defun mat-apply (m x y z c)
  "column C of (X Y Z 1.0) x M, >> 12, in 32 bits (a vertex through the clip matrix)"
  (declare (type (simple-array (signed-byte 32) (16)) m) (type s64 x y z) (type u8 c))
  (s32w (ash (+ (* x (aref m c)) (* y (aref m (+ 4 c))) (* z (aref m (+ 8 c))) (* #x1000 (aref m (+ 12 c)))) -12)))

(defun vec-column (gx v0 v1 v2 c)
  "a 10-bit vector times column C of the vector matrix, in the 32 bits the sum keeps (unsigned)"
  (declare (type gx gx) (type s64 v0 v1 v2) (type u8 c))
  (let ((m (gx-vec gx)))
    (wrap 32 (+ (* v0 (aref m c)) (* v1 (aref m (+ 4 c))) (* v2 (aref m (+ 8 c)))))))
