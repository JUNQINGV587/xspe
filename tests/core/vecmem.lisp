;; vectors, floats and guest memory

(in-package :core)

(let ((a (vlanes 32 (i) (+ i 1)))
      (b (vsplat 32 #xFFFFFFFF)))
  (format t "a ~32,'0X~%" a)
  (format t "lane ~X ~X~%" (lane 32 a 0) (lane 8 a 15))
  (format t "add ~32,'0X~%" (vmap 32 (lambda (x y) (wrap 32 (+ x y))) a b))
  (format t "set ~32,'0X~%" (set-lane 16 a 7 #xBEEF)))
(format t "f32 ~X ~X ~A~%" (f32-bits 1.0) (f32-bits -2.5) (bits-f32 #x40490FDB))
(format t "f64 ~X ~A~%" (f64-bits 1d0) (bits-f64 #x3FF8000000000000))
(mem-write 32 #x10000 #xDEADBEEF)
(mem-write 128 #x10010 #x00112233445566778899AABBCCDDEEFF)
(format t "mem ~X ~X ~X ~X~%" (mem-read 32 #x10000) (mem-read 8 #x10001) (mem-read 16 #x10002)
        (mem-read 64 #x10018))
