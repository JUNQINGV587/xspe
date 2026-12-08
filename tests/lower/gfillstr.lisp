;;;; gfillstr.lisp - a large global given as a string, filled with one byte, lowered
;; A global of bytes may be given as a string. ctil stores a large one as gfill.lisp's vectors: a loop over each
;; run of 64 or more equal nonzero bytes, single stores for a shorter run, nothing for zeros. The evaluator
;; reads its elements as characters and the lowered program as bytes, so it has no evaluator twin:
;; tests/CMakeLists.txt: lower_gfillstr (the bytes) and lower_gfillstr_c (the C).
(in-package :core)

;; "AAAAAB", then A up to 999, NULs at 1000-1999, A up to 69998, and a last C
(defvar *gf-text*
  (let ((s (make-string 70000 :initial-element #\A)))
    (setf (char s 5) #\B (char s 69999) #\C)
    (loop for i from 1000 below 2000 do (setf (char s i) (code-char 0)))
    s))
(declaim (type (simple-array (unsigned-byte 8) (70000)) *gf-text*))

(defun show (what v)
  (declare (type (unsigned-byte 64) v))
  (host-write-string what)
  (host-write-string " ")
  (host-write-hex v 16)
  (host-newline))

;; each index given, and its byte
(defmacro gf-show-text (&rest idx)
  `(progn ,@(mapcar (lambda (i) `(progn (host-write-dec ,i) (host-write-string " ") (show "text" (aref *gf-text* ,i))))
                    idx)))

(define-entry main "main" ()
  (let ((s 0))
    (declare (type (unsigned-byte 64) s))
    (dotimes (i 70000) (setf s (wrap 64 (+ s (aref *gf-text* i)))))
    (show "text sum" s))
  (gf-show-text 0 4 5 6 999 1000 1999 2000 69998 69999))
