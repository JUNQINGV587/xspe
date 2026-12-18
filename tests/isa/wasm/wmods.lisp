;;;; wmods.lisp - our own WebAssembly modules, as section forms made into bytes at compile time: what the module tests read.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   a      exports "inc" (a function (i32) -> i32), "mem" (a memory of 1 page) and "g" (an immutable i32 global
;;;;          of 42)
;;;;   b      imports those three from "a", defines a function calling "inc" and a global of global.get 0, exports
;;;;          the function as "f"
;;;;   nope   imports "a" "nope": no such export
;;;;   i64    imports "a" "inc" as a function (i64) -> i64: another type
;;;;   zz     imports "zz" "inc": no module of that name
;;;;   kind   imports "a" "g" as a function: a global's name
;;;;   big    imports "a" "mem" as a memory of at least 2 pages: a's has 1
;;;;   seg    a table of 2 to 4 functions (elements 0 and 1 its function) and a memory of 1 to 2 pages ("hi!" at
;;;;          16), exported as "tab" and "mem"; a passive element and a passive data segment
;;;;   part   imports seg's memory and table: writes its function at the table's 0, "ok" at the memory's 0, then
;;;;          "zz" past the memory's end
;;;;   capm   a memory of at least 5 pages; nocap one of 1; neither with a maximum
;;;;   badg   a memory of 1 page, then a global initialized from a global it does not have
;;;; (written by hand from [WASM3] 5.5; no assembler)

(in-package :sys.wasm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun wm-leb (n)
    "N, a natural number, as an unsigned LEB128"
    (let ((b (logand n 127)) (more (ash n -7)))
      (if (= more 0) (list b) (cons (logior b 128) (wm-leb more)))))
  (defun wm-sleb (n)
    "N, an integer, as a signed LEB128"
    (let ((b (logand n 127)) (more (ash n -7)))
      (if (or (and (= more 0) (not (logbitp 6 b))) (and (= more -1) (logbitp 6 b)))
          (list b)
          (cons (logior b 128) (wm-sleb more)))))
  (defun wm-name (s) (append (wm-leb (length s)) (map 'list #'char-code s)))
  (defun wm-vec (items) (append (wm-leb (length items)) (apply #'append items)))
  (defun wm-section (id bytes) (append (list id) (wm-leb (length bytes)) bytes))
  (defun wm-module (&rest sections) (append '(0 #x61 #x73 #x6D 1 0 0 0) (apply #'append sections)))
  (defun wm-body (bytes) (append (wm-leb (length bytes)) bytes))
  ;; (func (param i32) (result i32)), (func (param i64) (result i64))
  (defparameter *wm-i32-i32* (list #x60 1 #x7F 1 #x7F))
  (defparameter *wm-i64-i64* (list #x60 1 #x7E 1 #x7E))
  (defun wm-import-func (module name type) (append (wm-name module) (wm-name name) (list 0) (wm-leb type)))
  (defparameter *wm-modules*
    (list
     (cons "a" (wm-module
                (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                (wm-section 3 (wm-vec (list (wm-leb 0))))
                (wm-section 5 (wm-vec (list (list 0 1))))                         ; min 1, no max
                (wm-section 6 (wm-vec (list (list #x7F 0 #x41 42 #x0B))))           ; i32 const = 42
                (wm-section 7 (wm-vec (list (append (wm-name "inc") (list 0 0))
                                            (append (wm-name "mem") (list 2 0))
                                            (append (wm-name "g") (list 3 0)))))
                ;; local.get 0, i32.const 1, i32.add
                (wm-section 10 (wm-vec (list (wm-body (list 0 #x20 0 #x41 1 #x6A #x0B)))))))
     (cons "b" (wm-module
                (wm-section 0 (append (wm-name "note") (list 1 2 3)))                ; a custom section, skipped
                (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                (wm-section 2 (wm-vec (list (wm-import-func "a" "inc" 0)
                                            (append (wm-name "a") (wm-name "mem") (list 2 0 1))
                                            (append (wm-name "a") (wm-name "g") (list 3 #x7F 0)))))
                (wm-section 3 (wm-vec (list (wm-leb 0))))
                (wm-section 6 (wm-vec (list (list #x7F 0 #x23 0 #x0B))))           ; i32 const = global.get 0
                (wm-section 7 (wm-vec (list (append (wm-name "f") (list 0 1)))))
                ;; local.get 0, call 0
                (wm-section 10 (wm-vec (list (wm-body (list 0 #x20 0 #x10 0 #x0B)))))))
     (cons "nope" (wm-module (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                             (wm-section 2 (wm-vec (list (wm-import-func "a" "nope" 0))))))
     (cons "i64" (wm-module (wm-section 1 (wm-vec (list *wm-i64-i64*)))
                            (wm-section 2 (wm-vec (list (wm-import-func "a" "inc" 0))))))
     (cons "zz" (wm-module (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                           (wm-section 2 (wm-vec (list (wm-import-func "zz" "inc" 0))))))
     (cons "kind" (wm-module (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                             (wm-section 2 (wm-vec (list (wm-import-func "a" "g" 0))))))
     (cons "big" (wm-module (wm-section 2 (wm-vec (list (append (wm-name "a") (wm-name "mem") (list 2 0 2)))))))
     ;; a table of 2 to 4 functions: its function at elements 1 (flags 0) and 0 (flags 6, a ref.func), a passive
     ;; segment between; a memory of 1 to 2 pages: a passive "xx", then "hi!" at 16 (flags 2, memory 0)
     (cons "seg" (wm-module
                  (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                  (wm-section 3 (wm-vec (list (wm-leb 0))))
                  (wm-section 4 (wm-vec (list (list #x70 1 2 4))))
                  (wm-section 5 (wm-vec (list (list 1 1 2))))
                  (wm-section 7 (wm-vec (list (append (wm-name "mem") (list 2 0))
                                              (append (wm-name "tab") (list 1 0))
                                              (append (wm-name "fn") (list 0 0)))))
                  (wm-section 9 (wm-vec (list (list 0 #x41 1 #x0B 1 0) (list 1 0 1 0)
                                              (list 6 0 #x41 0 #x0B #x70 1 #xD2 0 #x0B))))
                  (wm-section 10 (wm-vec (list (wm-body (list 0 #x20 0 #x0B)))))
                  (wm-section 11 (wm-vec (list (append (list 1) (wm-name "xx"))
                                               (append (list 2 0 #x41 16 #x0B) (wm-name "hi!")))))))
     ;; imports seg's memory and table; writes its function at the table's 0, "ok" at the memory's 0, then
     ;; "zz" at 200000: past the memory's 2 pages, so the instantiation traps there
     (cons "part" (wm-module
                   (wm-section 1 (wm-vec (list *wm-i32-i32*)))
                   (wm-section 2 (wm-vec (list (append (wm-name "s") (wm-name "mem") (list 2 0 1))
                                               (append (wm-name "s") (wm-name "tab") (list 1 #x70 0 2)))))
                   (wm-section 3 (wm-vec (list (wm-leb 0))))
                   (wm-section 9 (wm-vec (list (list 0 #x41 0 #x0B 1 0))))
                   (wm-section 10 (wm-vec (list (wm-body (list 0 #x20 0 #x0B)))))
                   (wm-section 11 (wm-vec (list (append (list 0 #x41 0 #x0B) (wm-name "ok"))
                                                (append (list 0 #x41) (wm-sleb 200000) (list #x0B) (wm-name "zz")))))))
     ;; a memory of at least 5 pages, no maximum; and one of 1, no maximum
     (cons "capm" (wm-module (wm-section 5 (wm-vec (list (list 0 5))))))
     (cons "nocap" (wm-module (wm-section 5 (wm-vec (list (list 0 1))))))
     ;; a memory of 1 page, then a global read from global 9, which it does not have
     (cons "badg" (wm-module (wm-section 5 (wm-vec (list (list 0 1))))
                             (wm-section 6 (wm-vec (list (list #x7F 0 #x23 9 #x0B))))))))
  (defun wm-bytes (name) (cdr (assoc name *wm-modules* :test #'string=))))

(defmacro define-wm (var size name)
  (let ((l (wm-bytes name)))
    `(progn (defconstant ,size ,(length l))
            (declaim (type (simple-array (unsigned-byte 8) (,(length l))) ,var))
            (defparameter ,var (make-array ,(length l) :element-type '(unsigned-byte 8) :initial-contents ',l)))))

(define-wm *wm-a* +wm-a-size+ "a")
(define-wm *wm-b* +wm-b-size+ "b")
(define-wm *wm-nope* +wm-nope-size+ "nope")
(define-wm *wm-i64* +wm-i64-size+ "i64")
(define-wm *wm-zz* +wm-zz-size+ "zz")
(define-wm *wm-kind* +wm-kind-size+ "kind")
(define-wm *wm-big* +wm-big-size+ "big")
(define-wm *wm-seg* +wm-seg-size+ "seg")
(define-wm *wm-part* +wm-part-size+ "part")
(define-wm *wm-capm* +wm-capm-size+ "capm")
(define-wm *wm-nocap* +wm-nocap-size+ "nocap")
(define-wm *wm-badg* +wm-badg-size+ "badg")
