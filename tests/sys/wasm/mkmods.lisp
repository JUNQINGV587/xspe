;;;; mkmods.lisp - the WebAssembly machine's test modules (tests/sys/wasm/tests.cmake), written as .wasm files.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Lowered and run (the unix resolute writes the files): DIR/hello.wasm and DIR/badimp.wasm, DIR its first
;;;; argument with its slash. Made from section forms (tests/isa/wasm/wmods.lisp) and the ISA's assembler at
;;;; compile time: no module is in git.
;;;;
;;;;   hello   _start: "hello, wasm" through fd_write, then the arguments after the module's path, from args_get
;;;;           (one argument expected), then proc_exit 7 (not the front end's 3 of a fault). answer: 42. div0: a
;;;;           division by zero
;;;;   badimp  imports fd_read, which WASI preview 1 here does not give

(in-package :sys.wasm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mk (&rest forms) (loop for f in forms append (coerce (apply #'wasm-assemble f) 'list)))
  (defun mk-func (&rest forms) (wm-body (append (list 0) (apply #'mk forms) (list #x0B))))
  (defun mk-type (params results)
    (append (list #x60) (wm-vec (mapcar #'list params)) (wm-vec (mapcar #'list results))))
  (defun mk-export (name kind index) (append (wm-name name) (list kind) (wm-leb index)))
  (defparameter *mk-modules*
    (list
     (cons "hello.wasm"
           (wm-module
            (wm-section 1 (wm-vec (list (mk-type '(#x7F #x7F #x7F #x7F) '(#x7F)) (mk-type '(#x7F #x7F) '(#x7F))
                                        (mk-type '(#x7F) '()) (mk-type '() '()) (mk-type '() '(#x7F)))))
            (wm-section 2 (wm-vec (list (wm-import-func "wasi_snapshot_preview1" "fd_write" 0)
                                        (wm-import-func "wasi_snapshot_preview1" "args_sizes_get" 1)
                                        (wm-import-func "wasi_snapshot_preview1" "args_get" 1)
                                        (wm-import-func "wasi_snapshot_preview1" "proc_exit" 2))))
            ;; 4 _start, 5 answer, 6 div0
            (wm-section 3 (wm-vec (mapcar #'wm-leb '(3 4 4))))
            (wm-section 5 (wm-vec (list (list 0 1))))
            (wm-section 7 (wm-vec (list (mk-export "memory" 2 0) (mk-export "_start" 0 4) (mk-export "answer" 0 5)
                                        (mk-export "div0" 0 6))))
            (wm-section 10
             (wm-vec
              (list
               (mk-func '("i32.const" 1) '("i32.const" 0) '("i32.const" 1) '("i32.const" 8) '("call" 0) '("drop")
                        '("i32.const" 64) '("i32.const" 68) '("call" 1) '("drop")
                        '("i32.const" 128) '("i32.const" 256) '("call" 2) '("drop")
                        ;; the buffer at 300: from argv[1] to the end of the arguments' bytes, less the last NUL
                        '("i32.const" 300) '("i32.const" 132) '("i32.load" (2 0)) '("i32.store" (2 0))
                        '("i32.const" 304) '("i32.const" 256) '("i32.const" 68) '("i32.load" (2 0)) '("i32.add")
                        '("i32.const" 132) '("i32.load" (2 0)) '("i32.sub") '("i32.const" 1) '("i32.sub")
                        '("i32.store" (2 0))
                        '("i32.const" 1) '("i32.const" 300) '("i32.const" 1) '("i32.const" 8) '("call" 0) '("drop")
                        '("i32.const" 7) '("call" 3))
               (mk-func '("i32.const" 42))
               (mk-func '("i32.const" 1) '("i32.const" 0) '("i32.div_s")))))
            (wm-section 11 (wm-vec (list (append (list 0 #x41 0 #x0B) (wm-vec (mapcar #'list '(16 0 0 0 12 0 0 0))))
                                         (append (list 0 #x41 16 #x0B) (wm-name (format nil "hello, wasm~%"))))))))
     (cons "badimp.wasm"
           (wm-module
            (wm-section 1 (wm-vec (list (mk-type '(#x7F #x7F #x7F #x7F) '(#x7F)))))
            (wm-section 2 (wm-vec (list (wm-import-func "wasi_snapshot_preview1" "fd_read" 0)))))))))

(defmacro define-mk-tables ()
  `(progn
     ,@(loop for (name . bytes) in *mk-modules* for k from 0
             collect `(defparameter ,(intern (format nil "*MK-~D*" k))
                        (make-array ,(length bytes) :element-type '(unsigned-byte 8) :initial-contents ',bytes)))))
(define-mk-tables)

(defconstant +mk-path+ #x1000)
(defconstant +mk-bytes+ #x100000)

(defmacro mk-write (k name)
  "module K of *MK-MODULES* (NAME) written as DIR/NAME"
  (let ((bytes (cdr (nth k *mk-modules*))))
    `(let ((n (host-arg 0 +mk-path+ #xE000)))
       (when (> n 0)
         ,@(loop for c across name for i from 0 collect `(mem-write 8 (+ +mk-path+ n ,i) ,(char-code c)))
         (put-table +mk-bytes+ ,(intern (format nil "*MK-~D*" k)) 0 ,(length bytes))
         (let ((h (host-file-create +mk-path+ (wrap 32 (+ n ,(length name))))))
           (if (< h 0)
               (host-write-string ,(format nil "~A: does not create~%" name))
               (progn
                 (if (= (host-file-write (wrap 32 h) 0 +mk-bytes+ ,(length bytes)) ,(length bytes))
                     (host-write-string ,(format nil "~A written~%" name))
                     (host-write-string ,(format nil "~A: does not write whole~%" name)))
                 (host-file-close (wrap 32 h)))))))))

(define-entry main "main" ()
  (mk-write 0 "hello.wasm")
  (mk-write 1 "badimp.wasm")
  0)
