;; sx's 64-bit integers, its bulk data and its atomics on a 32-bit memory
;; (src/present/sx.lisp), on the real device: one shader, for each of 64 x 64
;; invocations, mixes 64-bit products, quotients, remainders, shifts, a
;; zero-extension and a 64-bit constant of a word of the upload chunk (UP) and
;; a word of the memory (MEM), and writes the result to the memory; then each
;; pair of invocations writes the two 16-bit halves of one word with SX-MEM-AND
;; and SX-MEM-OR; and the float forms (f32 and f64 sums, products, floors,
;; conversions, FMAX, FABS) of a word and of a float's bits from the upload
;; chunk. The memory read back against the same arithmetic in Lisp,
;; word for word. Lowered with the unix and vulkan resolutes and run on the
;; real device (gpu.cmake); prints SKIP without a device or without
;; shaderInt64.

(in-package :present)

(defun sx-test-shader ()
  "the test's shader: parameter word 40 is the first data word (UP) of the 64 x 64 inputs"
  (sx-begin)
  (let* ((x (sx-gid 0)) (y (sx-gid 1))
         (a (sx (up (+ (param 40) (+ (* y 64) x)))))
         (b (sx (mem x (+ y 64))))
         (p (sx (* (i64 a) (i64 b))))
         (q (sx (truncate p (i64 (+ (logand a 255) 1)))))
         (r (sx (rem p 977)))
         (z (sx (+ (u64 b) (i64 #x123456789))))
         (w (sx (logxor (i32 (ash q -13)) (i32 r) (i32 (ash p -32)) (i32 (shr z 7)) (truncate a 7))))
         (fa (sx (f32 (logand a #xFFFFF))))
         (fb (sx (bits-f32 (up (+ (param 40) 4096 (+ (* y 64) x))))))
         (f1 (sx (floor-i32 (f* (f+ fa fb) (f- fb (f32 1.5))))))
         (f2 (sx (i32 (floor-i64 (f* (f64 a) (f64 b))))))
         (f3 (sx (floor-i32 (fmax (fabs fb) (f/ fa (f32 1024))))))
         (odd (sx (= (logand x 1) 1)))
         (v16 (sx (logand (logxor a b) #xFFFF)))
         (merge (sx-when-begin (sx (and (< x (param :w)) (< y (param :h)))))))
    (sx-mem-write x y w)
    (sx-mem-write x (sx (+ y 192)) (sx (logxor f1 f2 f3)))
    (sx-mem-and (sx (ash x -1)) (sx (+ y 128)) (sx (if odd #x0000FFFF #xFFFF0000)))
    (sx-mem-or (sx (ash x -1)) (sx (+ y 128)) (sx (if odd (ash v16 16) v16)))
    (sx-when-end merge))
  (sx-end))

(defpackage :present-sx-test
  (:use :cl :core :present))

(in-package :present-sx-test)

(declaim (type u32 *seed*))
(defparameter *seed* #x9E3779B9)
(declaim (type (simple-array (unsigned-byte 32) (4096)) *a* *b* *fb*))
(defvar *a* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *fb* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *b* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0))

(defun rnd ()
  "a pseudo-random word (a 32-bit LCG)"
  (setq *seed* (wrap 32 (+ (* *seed* 1664525) 1013904223)))
  *seed*)

(defun expect (a b)
  "the shader's word for inputs A and B, in Lisp's integers"
  (declare (type u32 a b))
  (let* ((sa (sext 32 a)) (p (* sa (sext 32 b)))
         (q (truncate p (+ (logand a 255) 1))) (r (rem p 977)) (z (+ b #x123456789)))
    (declare (type s64 sa p q r) (type u64 z))
    (logxor (wrap 32 (ash q -13)) (wrap 32 r) (wrap 32 (ash p -32)) (wrap 32 (ash z -7)) (wrap 32 (truncate sa 7)))))

(defun expect-float (a b fbits)
  "the shader's float word for inputs A, B and the float of bits FBITS, in Lisp's floats"
  (declare (type u32 a b fbits))
  (let* ((fa (float (logand a #xFFFFF) 1.0)) (fb (bits-f32 fbits))
         (f1 (floor (* (+ fa fb) (- fb 1.5))))
         (f2 (floor (* (float (sext 32 a) 1.0d0) (float (sext 32 b) 1.0d0))))
         (f3 (floor (max (abs fb) (/ fa 1024.0)))))
    (declare (type single-float fa fb) (type s64 f1 f2 f3))
    (logxor (wrap 32 f1) (wrap 32 f2) (wrap 32 f3))))

(defun upload (x y w h)
  "a W x H rectangle of random words into the memory at (X, Y); rows 64.. keep their words in *B*"
  (declare (type u32 x y w h))
  (let ((at (present-raster-upload-begin w h)))
    (dotimes (j h)
      (dotimes (i w)
        (let ((v (rnd)))
          (when (and (>= (+ y j) 64) (< (+ y j) 128))
            (setf (aref *b* (+ (* (- (+ y j) 64) 64) i)) v))
          (host-vkp-put32 (+ at (* 4 (+ (* j w) i))) v))))
    (present-raster-upload x y w h at)))

(defun report (what n bad first got want)
  (declare (type u32 n bad first got want))
  (host-write-string what) (host-write-string ": ")
  (if (= bad 0)
      (progn (host-write-udec n) (host-write-string " words equal"))
      (progn (host-write-udec bad) (host-write-string " of ") (host-write-udec n)
             (host-write-string " words differ, the first at ") (host-write-udec first)
             (host-write-string ": ") (host-write-hex got 8) (host-write-string " where Lisp gives ")
             (host-write-hex want 8)))
  (host-newline))

(define-entry main "main" ()
  (cond
    ((/= (present-open 64 32 2) 0)
     (host-write-string "SKIP: no Vulkan device") (host-newline))
    ((= (host-vkp-shader-int64) 0)
     (host-write-string "SKIP: the device has no shaderInt64") (host-newline)
     (present-close))
    ((/= (present-raster-memory 1024 1024 32) 0)
     (host-write-string "the 32-bit raster memory was not made") (host-newline)
     (present-close))
    (t
     (present::sx-test-shader)
     (let ((pipe (present-raster-module-pipeline)))
       (if (= pipe 0)
           (progn (host-write-string "the shader gave no pipeline") (host-newline))
           (let ((at (present-raster-block-data (* 8 4096))))
             (upload 0 0 64 64) (upload 0 64 64 64) (upload 0 128 32 64)
             (dotimes (i 4096)
               (let ((v (rnd)))
                 (setf (aref *a* i) v)
                 (host-vkp-put32 (+ at 1024 (* 4 i)) v)))
             ;; floats of magnitude 1 to 128, either sign: their sums and products stay well inside an i32
             (dotimes (i 4096)
               (let ((v (logior (ash (+ 127 (mod (rnd) 7)) 23) (logand (rnd) #x7FFFFF))))
                 (setf (aref *fb* i) (logior (ash (logand (rnd) 1) 31) v))
                 (host-vkp-put32 (+ at 1024 (* 4 (+ 4096 i))) (aref *fb* i))))
             (host-vkp-put32 (+ at 160) (present-raster-data-word at))
             (present-raster-dispatch pipe at 64 64)
             (let ((bad 0) (first 0) (got 0) (want 0))
               (declare (type u32 bad first got want))
               (present-raster-read 0 0 64 64)
               (dotimes (i 4096)
                 (let ((g (host-vkp-get (* 4 i) 4)) (e (expect (aref *a* i) (aref *b* i))))
                   (unless (= g e)
                     (when (= bad 0) (setq first i got g want e))
                     (setq bad (+ bad 1)))))
               (report "products, quotients, remainders" 4096 bad first got want))
             (let ((bad 0) (first 0) (got 0) (want 0))
               (declare (type u32 bad first got want))
               (present-raster-read 0 128 32 64)
               (dotimes (i 2048)
                 (let* ((y (floor i 32)) (k (+ (* y 64) (* 2 (mod i 32))))
                        (lo (logand (logxor (aref *a* k) (aref *b* k)) #xFFFF))
                        (hi (logand (logxor (aref *a* (+ k 1)) (aref *b* (+ k 1))) #xFFFF))
                        (g (host-vkp-get (* 4 i) 4)) (e (logior lo (ash hi 16))))
                   (unless (= g e)
                     (when (= bad 0) (setq first i got g want e))
                     (setq bad (+ bad 1)))))
               (report "halves by atomics" 2048 bad first got want))
             (let ((bad 0) (first 0) (got 0) (want 0))
               (declare (type u32 bad first got want))
               (present-raster-read 0 192 64 64)
               (dotimes (i 4096)
                 (let ((g (host-vkp-get (* 4 i) 4)) (e (expect-float (aref *a* i) (aref *b* i) (aref *fb* i))))
                   (unless (= g e)
                     (when (= bad 0) (setq first i got g want e))
                     (setq bad (+ bad 1)))))
               (report "floats" 4096 bad first got want)))))
     (present-close))))
