;; test helpers for the loader tests: (check label got want) prints "ok label"
;; or signals an error (so both ctil and ECL fail); hex strings to and from
;; guest memory.

(in-package :sys.ps3.loader)

(defun check (label got want)
  (if (equal got want)
      (format t "ok ~A~%" label)
      (error "FAIL ~A: got ~S, want ~S" label got want)))

(defun hex-octets (hex)
  (loop for i from 0 below (length hex) by 2
        collect (parse-integer hex :start i :end (+ i 2) :radix 16)))

(defun poke-octets (ea octets)
  (loop for b in octets for i from 0 do (mem-write 8 (+ ea i) b))
  (length octets))

(defun poke-hex (ea hex) (poke-octets ea (hex-octets hex)))

(defun peek-octets (ea n)
  (loop for i below n collect (mem-read 8 (+ ea i))))

;; a vector, for large ranges (ctil's LOOP COLLECT is quadratic)
(defun peek-vector (ea n)
  (let ((v (make-array n :element-type '(unsigned-byte 8))))
    (dotimes (i n v) (setf (aref v i) (mem-read 8 (+ ea i))))))

(defun peek-hex (ea n)
  (format nil "~(~{~2,'0X~}~)" (peek-octets ea n)))

(defun poke-string (ea s)
  (dotimes (i (length s)) (mem-write 8 (+ ea i) (char-code (char s i))))
  (length s))

(defun peek-string (ea n)
  (coerce (loop for i below n collect (code-char (mem-read 8 (+ ea i)))) 'string))
