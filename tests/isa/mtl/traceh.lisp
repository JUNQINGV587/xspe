;; C header generator for tests/isa/mtl/trace.cmake (mtltrace.h).

(in-package :isa.mtl)

(defun c-type (lisp-type)
  (cond ((null lisp-type) "void")
        ((eq lisp-type 'single-float) "float")
        ((eq lisp-type 'double-float) "double")
        ((and (consp lisp-type) (eq (car lisp-type) 'signed-byte))
         (format nil "int~D_t" (second lisp-type)))
        ((and (consp lisp-type) (eq (car lisp-type) 'unsigned-byte))
         (format nil "uint~D_t" (second lisp-type)))
        (t (error "no C type for ~S" lisp-type))))

(defun c-name (sym)
  (substitute #\_ #\- (string-downcase (subseq (symbol-name sym) 5))))

(format t "#ifndef MTLTRACE_H~%#define MTLTRACE_H~%#include <stdint.h>~%#include \"ctilrt.h\"~%~%")
(format t "uint64_t CTIL_N(host_mtl_arena_base)(uint8_t *bytes);~%")
(format t "uint32_t CTIL_N(host_mtl_on)(uint32_t key);~%")
(dolist (h *mtl-hosts*)
  (let* ((host (first h))
         (entry (assoc host *ctil-hosts*))
         (params (second entry))
         (result (third entry)))
    (format t "~A CTIL_N(host_~A)(~{~A~^, ~});~%"
            (c-type result) (c-name host)
            (loop for (p type) in params for i from 0 collect (format nil "~A a~D" (c-type type) i)))))
(format t "#endif~%")
