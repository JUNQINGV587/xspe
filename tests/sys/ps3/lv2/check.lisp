;; test helpers for the HLE tests: (check label got want) prints "ok label"
;; or signals an error (so both ctil and ECL fail).

(in-package :sys.ps3.lv2)

(defun check (label got want)
  (if (equal got want)
      (format t "ok ~A~%" label)
      (error "FAIL ~A: got ~S, want ~S" label got want)))

(defun hexs (x) (format nil "~8,'0X" x))

(defun make-cpu (&key (lr #x10000) (sp #xD0010000))
  (let ((cpu (make-ppu)))
    (setf (ppu-lr cpu) lr
          (aref (ppu-gpr cpu) 1) sp)
    cpu))

;; set r3, r4, ... and run hle-call / lv2-syscall
(defun call (cpu module nid &rest args)
  (loop for a in args for r from 3 do (setf (aref (ppu-gpr cpu) r) (ldb (byte 64 0) a)))
  (hle-call cpu module nid))

(defun sc (cpu number &rest args)
  (loop for a in args for r from 3 do (setf (aref (ppu-gpr cpu) r) (ldb (byte 64 0) a)))
  (setf (aref (ppu-gpr cpu) 11) number)
  (lv2-syscall cpu))

;; r3 as an s32 (error codes come back sign-extended)
(defun r3 (cpu) (ldb (byte 32 0) (aref (ppu-gpr cpu) 3)))

(defun poke-string (ea s)
  (dotimes (i (length s)) (mem-write 8 (+ ea i) (char-code (char s i))))
  (mem-write 8 (+ ea (length s)) 0)
  ea)

(defun peek-string (ea n)
  (coerce (loop for i below n collect (code-char (mem-read 8 (+ ea i)))) 'string))
