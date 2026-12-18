;;;; wasi.lisp - running modules (src/sys/wasm/run.lisp): calls, blocks, instances, WASI, traps.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host's WASI module is instantiated first, then a and b (wmods.lisp: b's f calls a's inc, across the two
;;;; instances), c and d (d's viac adds c's global, read by c's own code, to d's own), then w below, which
;;;; imports five WASI functions. w's _start writes "hello, wasm" through fd_write,
;;;; reads the arguments and the monotonic clock twice into its memory, then calls proc_exit 3; the store after
;;;; it never runs. Its other exports: a recursive factorial (if/else, call), a loop's sum (block, loop, br_if,
;;;; br), a br_table's three ways out (return from a block), call_indirect through its table (a function of the
;;;; right type, one of another type, one past the table), memory.grow to its maximum and past it, a division by
;;;; zero, an endless loop (the fuel), a mutable global, a sum by tail calls 1000 deep (one frame), the factorial
;;;; 300 deep (past the frames), and a call with the wrong argument count.

(in-package :sys.wasm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun wt (&rest forms)
    "FORMS, each (mnemonic immediate...), assembled ([WASM3] 5.4: the ISA's grammar)"
    (loop for f in forms append (coerce (apply #'wasm-assemble f) 'list)))
  (defun wt-func (locals &rest forms)
    "a body: LOCALS, each (count type), then FORMS and its end"
    (wm-body (append (wm-vec locals) (apply #'wt forms) (list #x0B))))
  (defun wt-type (params results)
    (append (list #x60) (wm-vec (mapcar #'list params)) (wm-vec (mapcar #'list results))))
  (defun wt-export (name kind index) (append (wm-name name) (list kind) (wm-leb index)))
  (defparameter *wt-w*
    (wm-module
     (wm-section 1 (wm-vec (list (wt-type '(#x7F #x7F #x7F #x7F) '(#x7F))      ; 0 fd_write
                                 (wt-type '(#x7F #x7F) '(#x7F))                ; 1 args_sizes_get, args_get
                                 (wt-type '(#x7F #x7E #x7F) '(#x7F))           ; 2 clock_time_get
                                 (wt-type '(#x7F) '())                          ; 3 proc_exit
                                 (wt-type '() '())                              ; 4
                                 (wt-type '(#x7F) '(#x7F))                      ; 5
                                 (wt-type '() '(#x7F))                          ; 6
                                 (wt-type '(#x7F #x7F) '(#x7F)))))              ; 7
     (wm-section 2 (wm-vec (list (wm-import-func "wasi_snapshot_preview1" "fd_write" 0)
                                 (wm-import-func "wasi_snapshot_preview1" "args_sizes_get" 1)
                                 (wm-import-func "wasi_snapshot_preview1" "args_get" 1)
                                 (wm-import-func "wasi_snapshot_preview1" "clock_time_get" 2)
                                 (wm-import-func "wasi_snapshot_preview1" "proc_exit" 3))))
     ;; 5 _start, 6 fact, 7 sum, 8 ind, 9 double, 10 spin, 11 div0, 12 grow, 13 pick, 14 tick, 15 loopsum
     (wm-section 3 (wm-vec (mapcar #'wm-leb '(4 5 5 7 5 4 6 5 5 6 7))))
     (wm-section 4 (wm-vec (list (list #x70 1 2 2))))
     (wm-section 5 (wm-vec (list (list 1 1 2))))
     (wm-section 6 (wm-vec (list (list #x7F 1 #x41 0 #x0B))))
     (wm-section 7 (wm-vec (list (wt-export "memory" 2 0) (wt-export "_start" 0 5) (wt-export "fact" 0 6)
                                 (wt-export "sum" 0 7) (wt-export "ind" 0 8) (wt-export "spin" 0 10)
                                 (wt-export "div0" 0 11) (wt-export "grow" 0 12) (wt-export "pick" 0 13)
                                 (wt-export "tick" 0 14) (wt-export "loopsum" 0 15) (wt-export "count" 3 0))))
     (wm-section 9 (wm-vec (list (list 0 #x41 0 #x0B 2 9 10))))
     (wm-section 10
      (wm-vec
       (list
        ;; _start
        (wt-func '()
                 '("i32.const" 1) '("i32.const" 0) '("i32.const" 1) '("i32.const" 8) '("call" 0) '("drop")
                 '("i32.const" 64) '("i32.const" 68) '("call" 1) '("drop")
                 '("i32.const" 128) '("i32.const" 256) '("call" 2) '("drop")
                 '("i32.const" 1) '("i64.const" 0) '("i32.const" 72) '("call" 3) '("drop")
                 '("i32.const" 1) '("i64.const" 0) '("i32.const" 80) '("call" 3) '("drop")
                 '("i32.const" 3) '("call" 4)
                 '("i32.const" 0) '("i32.const" 99) '("i32.store" (2 0)))
        ;; fact (n): fact (n - 1) times n, n read after the call (the caller's locals back)
        (wt-func '() '("local.get" 0) '("i32.eqz") '("if" -1) '("i32.const" 1) '("else")
                 '("local.get" 0) '("i32.const" 1) '("i32.sub") '("call" 6) '("local.get" 0) '("i32.mul") '("end"))
        ;; sum (n): acc in local 1
        (wt-func '((1 #x7F)) '("block" -64) '("loop" -64) '("local.get" 0) '("i32.eqz") '("br_if" 1)
                 '("local.get" 1) '("local.get" 0) '("i32.add") '("local.set" 1)
                 '("local.get" 0) '("i32.const" 1) '("i32.sub") '("local.set" 0) '("br" 0) '("end") '("end")
                 '("local.get" 1))
        ;; ind (i, x): table element i called with x, as type 5
        (wt-func '() '("local.get" 1) '("local.get" 0) '("call_indirect" 5 0))
        ;; double (x)
        (wt-func '() '("local.get" 0) '("i32.const" 2) '("i32.mul"))
        ;; spin
        (wt-func '() '("loop" -64) '("br" 0) '("end"))
        ;; div0
        (wt-func '() '("i32.const" 1) '("i32.const" 0) '("i32.div_s"))
        ;; grow (n)
        (wt-func '() '("local.get" 0) '("memory.grow" 0))
        ;; pick (i): 10, 20 or 30
        (wt-func '() '("block" -64) '("block" -64) '("block" -64) '("local.get" 0) '("br_table" (0 1) 2) '("end")
                 '("i32.const" 10) '("return") '("end") '("i32.const" 20) '("return") '("end") '("i32.const" 30))
        ;; tick: the global plus 1
        (wt-func '() '("global.get" 0) '("i32.const" 1) '("i32.add") '("global.set" 0) '("global.get" 0))
        ;; loopsum (n, acc): by tail calls
        (wt-func '() '("local.get" 0) '("i32.eqz") '("if" -1) '("local.get" 1) '("else")
                 '("local.get" 0) '("i32.const" 1) '("i32.sub") '("local.get" 1) '("local.get" 0) '("i32.add")
                 '("return_call" 15) '("end")))))
     ;; the buffer's address and length for fd_write at 0, its bytes at 16
     (wm-section 11 (wm-vec (list (append (list 0 #x41 0 #x0B) (wm-vec (mapcar #'list '(16 0 0 0 12 0 0 0))))
                                  (append (list 0 #x41 16 #x0B) (wm-name (format nil "hello, wasm~%")))))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; c: get answers its own global (7); d: viac adds c's get to its own global (100), across the two instances
  (defparameter *wt-c*
    (wm-module (wm-section 1 (wm-vec (list (wt-type '() '(#x7F)))))
               (wm-section 3 (wm-vec (list (wm-leb 0))))
               (wm-section 6 (wm-vec (list (list #x7F 0 #x41 7 #x0B))))
               (wm-section 7 (wm-vec (list (wt-export "get" 0 0))))
               (wm-section 10 (wm-vec (list (wt-func '() '("global.get" 0)))))))
  (defparameter *wt-d*
    (wm-module (wm-section 1 (wm-vec (list (wt-type '() '(#x7F)))))
               (wm-section 2 (wm-vec (list (wm-import-func "c" "get" 0))))
               (wm-section 3 (wm-vec (list (wm-leb 0))))
               (wm-section 6 (wm-vec (list (list #x7F 0 #x41 #xE4 0 #x0B))))
               (wm-section 7 (wm-vec (list (wt-export "viac" 0 1))))
               (wm-section 10 (wm-vec (list (wt-func '() '("call" 0) '("global.get" 0) '("i32.add"))))))))

(defmacro define-wt (var size bytes)
  (let ((l (symbol-value bytes)))
    `(progn (defconstant ,size ,(length l))
            (defparameter ,var (make-array ,(length l) :element-type '(unsigned-byte 8) :initial-contents ',l)))))
(define-wt *wt-module* +wt-size+ *wt-w*)
(define-wt *wt-cmod* +wt-c-size+ *wt-c*)
(define-wt *wt-dmod* +wt-d-size+ *wt-d*)

(defconstant +wt-names+ #x0F0000)
(defconstant +wt-args+ #x0F8000)

(defmacro wt-name (s)
  "the constant string S's bytes at +WT-NAMES+ -> their count"
  `(progn ,@(loop for c across s for k from 0 collect `(mem-write 8 (+ +wt-names+ ,k) ,(char-code c)))
          ,(length s)))

(defun wt-say (s)
  "a call's outcome S and its result, or its trap, exit code or expected argument count"
  (declare (type u32 s))
  (host-write-dec s) (host-write-string " ")
  (host-write-dec (case s (0 (if (> *wr-nresults* 0) (aref *wr-results* 0) 0)) (1 *wr-trap*) (2 *wr-exit-code*)
                    (4 *wr-arg*) (t 0)))
  (host-newline))

(defmacro wt-call (inst name nargs a0 a1)
  "INST's export NAME (a constant string) called with A0 and A1 (the first NARGS), said (WT-SAY)"
  `(progn (setf (aref *wr-args* 0) ,a0 (aref *wr-args* 1) ,a1)
          (let ((s (wasm-call-export ,inst +wt-names+ (wt-name ,name) ,nargs)))
            (host-write-string ,(format nil "~A: " name))
            (wt-say s))))

(defun wt-le (a n)
  "the N little-endian bytes at guest A"
  (declare (type u32 a n))
  (wmod-le a n))

(defmacro wt-put-args (bytes)
  `(progn ,@(loop for b in bytes for k from 0 collect `(mem-write 8 (+ +wt-args+ ,k) ,b))))

(defun wt-load (table size m ix)
  (put-table m table 0 size)
  (wasm-instantiate m size ix #x4000))

(define-entry main "main" ()
  (wasm-store-reset)
  (setq *wr-fuel* 20000)
  (let* ((wasi (wasi-instantiate #x100000 #x108000 #x4000))
         (a (wt-load *wm-a* +wm-a-size+ #x110000 #x118000))
         (ra (wasm-register +wt-names+ (wt-name "a") a))
         (b (wt-load *wm-b* +wm-b-size+ #x120000 #x128000))
         (w (wt-load *wt-module* +wt-size+ #x130000 #x138000)))
    (host-write-string "instances: wasi ") (host-write-dec wasi) (host-write-string " a ") (host-write-dec a)
    (host-write-string " b ") (host-write-dec (* ra b)) (host-write-string " w ") (host-write-dec w)
    (host-write-string " why ") (host-write-dec *wl-why*)
    (host-newline)
    (wt-call a "inc" 1 41 0)
    (wt-call b "f" 1 41 0)
    (let* ((c (wt-load *wt-cmod* +wt-c-size+ #x140000 #x148000)) (rc (wasm-register +wt-names+ (wt-name "c") c))
           (d (wt-load *wt-dmod* +wt-d-size+ #x150000 #x158000)))
      (host-write-string "c d: ") (host-write-dec (* rc c)) (host-write-string " ") (host-write-dec d)
      (host-newline)
      (wt-call d "viac" 0 0 0))
    ;; "prog" and "x=1", a NUL after each
    (wt-put-args (112 114 111 103 0 120 61 49 0))
    (wasi-set-args +wt-args+ 9)
    (wt-call w "_start" 0 0 0)
    (let* ((mem (wasm-mem-addr w 0)) (base (wrap 32 (aref *wl-m-base* mem))))
      (declare (type u32 mem base))
      (host-write-string "after the exit: the store at 0 not run ")
      (host-write-dec (if (= (wt-le base 4) 16) 1 0))
      (host-write-string "; fd_write wrote ") (host-write-dec (wt-le (+ base 8) 4)) (host-newline)
      (host-write-string "args: count ") (host-write-dec (wt-le (+ base 64) 4)) (host-write-string " bytes ")
      (host-write-dec (wt-le (+ base 68) 4)) (host-write-string " ")
      (host-write-bytes (wrap 32 (+ base (wt-le (+ base 128) 4))) 4) (host-write-string " ")
      (host-write-bytes (wrap 32 (+ base (wt-le (+ base 132) 4))) 3) (host-newline)
      (host-write-string "clock: monotonic, not earlier the second time ")
      (host-write-dec (if (and (> (wt-le (+ base 72) 8) 0) (>= (wt-le (+ base 80) 8) (wt-le (+ base 72) 8))) 1 0))
      (host-newline))
    (wt-call w "fact" 1 10 0)
    (wt-call w "sum" 1 100 0)
    (wt-call w "pick" 1 0 0) (wt-call w "pick" 1 1 0) (wt-call w "pick" 1 5 0)
    (wt-call w "ind" 2 0 7) (wt-call w "ind" 2 1 7) (wt-call w "ind" 2 2 7)
    (wt-call w "grow" 1 1 0) (wt-call w "grow" 1 1 0)
    (wt-call w "div0" 0 0 0)
    (wt-call w "spin" 0 0 0)
    (wt-call w "tick" 0 0 0) (wt-call w "tick" 0 0 0)
    (host-write-string "count in the store ")
    (host-write-dec (aref *wl-g-val* (wasm-global-addr w (wasm-export-index w +wt-names+ (wt-name "count") 3))))
    (host-newline)
    (wt-call w "loopsum" 2 1000 0)
    (wt-call w "fact" 1 300 0)
    (wt-call w "fact" 2 1 2)
    (wt-call w "nothing" 0 0 0))
  0)
