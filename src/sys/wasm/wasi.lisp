;;;; wasi.lisp - a subset of WASI preview 1 as host functions: output, input, exit, arguments, environment, clock.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host's functions are a module like any other, made at compile time from *WASI-FUNCTIONS* (a name, its
;;;; parameters' and results' value types, as [WASIP1]'s witx gives them), each body unreachable: WASI-INSTANTIATE
;;;; instantiates it and registers it as "wasi_snapshot_preview1", so a module imports them by name and type as it
;;;; imports another module's functions (link.lisp). The runner (run.lisp) does not run their bodies: a call of a
;;;; function of its instance (*WR-HOST-INST*) comes here, WASI-CALL, its arguments on the caller's stack, its
;;;; memory the caller's (the ISA state's linear memory). An address range outside that memory answers errno fault.
;;;;
;;;;   fd_write        fd 1 (the console) and 2 (the console's error text); another fd: badf
;;;;   proc_exit       ends the run: the runner's +WR-EXIT+, its code in *WR-EXIT-CODE*
;;;;   args_sizes_get  the arguments the host set (WASI-SET-ARGS): their count and their bytes
;;;;   args_get        those bytes copied, NUL after each, and a pointer to each
;;;;   clock_time_get  the monotonic clock (1), in ns (host-dev-now-ns); the realtime and CPU clocks (0, 2, 3):
;;;;                   nosys; another: inval
;;;;   fd_read         fd 0: the bytes of the input the host set (WASI-SET-INPUT, a host file read by offset), then
;;;;                   the end (0 bytes read); with no input, the end at once; another fd: badf
;;;;   environ_sizes_get, environ_get
;;;;                   an empty environment
;;;;
;;;; Not here: the other functions of preview 1 (files beyond fds 0 to 2, random_get: the platform has no entropy
;;;; source yet, poll), and any import of a function this list does not name, which fails to link
;;;; (+WL-NO-EXPORT+).

(in-package :sys.wasm)

;;; errno ([WASIP1] errno)
(defconstant +wasi-success+ 0)
(defconstant +wasi-badf+ 8)
(defconstant +wasi-io+ 29)
(defconstant +wasi-fault+ 21)
(defconstant +wasi-inval+ 28)
(defconstant +wasi-nosys+ 52)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *wasi-functions*
    ;; in this order: WASI-CALL's function index
    '(("fd_write" (#x7F #x7F #x7F #x7F) (#x7F))
      ("proc_exit" (#x7F) ())
      ("args_sizes_get" (#x7F #x7F) (#x7F))
      ("args_get" (#x7F #x7F) (#x7F))
      ("clock_time_get" (#x7F #x7E #x7F) (#x7F))
      ("fd_read" (#x7F #x7F #x7F #x7F) (#x7F))
      ("environ_sizes_get" (#x7F #x7F) (#x7F))
      ("environ_get" (#x7F #x7F) (#x7F))))
  (defparameter *wasi-name* "wasi_snapshot_preview1")

  (defun wasi-leb (n)
    (let ((b (logand n 127)) (more (ash n -7)))
      (if (= more 0) (list b) (cons (logior b 128) (wasi-leb more)))))
  (defun wasi-vec (items) (append (wasi-leb (length items)) (apply #'append items)))
  (defun wasi-name-bytes (s) (append (wasi-leb (length s)) (map 'list #'char-code s)))
  (defun wasi-section (id bytes) (append (list id) (wasi-leb (length bytes)) bytes))

  (defun wasi-module-bytes ()
    "the host's module ([WASM3] 5.5): a type and a function for each of *WASI-FUNCTIONS*, each exported under its
     name, each body unreachable"
    (let ((fs *wasi-functions*))
      (append '(0 #x61 #x73 #x6D 1 0 0 0)
              (wasi-section 1 (wasi-vec (loop for (nil params results) in fs
                                              collect (append (list #x60) (wasi-vec (mapcar #'list params))
                                                              (wasi-vec (mapcar #'list results))))))
              (wasi-section 3 (wasi-vec (loop for k below (length fs) collect (wasi-leb k))))
              (wasi-section 7 (wasi-vec (loop for (name) in fs for k from 0
                                              collect (append (wasi-name-bytes name) (list 0) (wasi-leb k)))))
              (wasi-section 10 (wasi-vec (loop repeat (length fs) collect (list 3 0 0 #x0B))))))))

(defmacro define-wasi-module ()
  (let ((m (wasi-module-bytes)) (name (map 'list #'char-code *wasi-name*)))
    `(progn
       (defconstant +wasi-module-size+ ,(length m))
       (defconstant +wasi-name-len+ ,(length name))
       (declaim (type (simple-array (unsigned-byte 8) (,(+ (length m) (length name)))) *wasi-module*))
       (defparameter *wasi-module*
         (make-array ,(+ (length m) (length name)) :element-type '(unsigned-byte 8)
                                                    :initial-contents ',(append m name))
         "the host's module, then its name"))))

(define-wasi-module)

(declaim (type u32 *wasi-args-at* *wasi-args-len* *wasi-argc*) (type s32 *wasi-in*)
         (type u64 *wasi-in-at* *wasi-in-size*))
(defparameter *wasi-in* -1 "the input's host file handle, -1 none")
(defparameter *wasi-in-at* 0)
(defparameter *wasi-in-size* 0)
(defparameter *wasi-args-at* 0 "the arguments: their bytes in guest memory, a NUL after each")
(defparameter *wasi-args-len* 0)
(defparameter *wasi-argc* 0)

(defun wasi-instantiate (at ix room)
  "the host's module written at guest AT (its name after it), instantiated (its index at IX, ROOM bytes) and
   registered as \"wasi_snapshot_preview1\" -> its instance, or 0 (why in *WL-WHY*)"
  (declare (type u32 at ix room))
  (put-table at *wasi-module* 0 (+ +wasi-module-size+ +wasi-name-len+))
  (let ((inst (wasm-instantiate at +wasi-module-size+ ix room)))
    (declare (type u32 inst))
    (when (and (/= inst 0) (= (wasm-register (+ at +wasi-module-size+) +wasi-name-len+ inst) 0))
      (setq inst 0))
    (setq *wr-host-inst* inst)
    inst))

(defun wasi-set-args (at len)
  "the arguments args_get gives: the LEN bytes at guest AT, a NUL after each argument"
  (declare (type u32 at len))
  (let ((n 0))
    (declare (type u32 n))
    (dotimes (k len) (when (= (mem-read 8 (+ at k)) 0) (setq n (+ n 1))))
    (setq *wasi-args-at* at *wasi-args-len* len *wasi-argc* n))
  nil)

(defun wasi-set-input (h size)
  "fd 0's bytes: the SIZE bytes of host file H (-1: none, the end at once)"
  (declare (type s32 h) (type u64 size))
  (setq *wasi-in* h *wasi-in-at* 0 *wasi-in-size* (if (< h 0) 0 size))
  nil)

(defun wasi-in (cpu a n)
  "1 when the N bytes at linear address A lie in the caller's memory"
  (declare (type wasm cpu) (type u64 a n))
  (if (<= (+ a n) (* (wasm-pages cpu) +wl-page+)) 1 0))

(defun wasi-get32 (cpu a)
  "the little-endian u32 at linear address A"
  (declare (type wasm cpu) (type u64 a))
  (wrap 32 (wmod-le (wrap 32 (+ (wasm-mem-base cpu) a)) 4)))

(defun wasi-put (cpu a v bytes)
  "V's BYTES low bytes at linear address A, little-endian"
  (declare (type wasm cpu) (type u64 a v) (type u32 bytes))
  (dotimes (k bytes) (mem-write 8 (+ (wasm-mem-base cpu) a k) (ldb (byte 8 (* 8 k)) v)))
  nil)

(defun wasi-fd-write (cpu fd iovs n out)
  "fd_write: the N buffers described at IOVS (an address and a length each) to FD; their total at OUT -> errno"
  (declare (type wasm cpu) (type u32 fd iovs n out))
  (let ((errno +wasi-success+) (total 0))
    (declare (type u32 errno) (type u64 total))
    (cond ((and (/= fd 1) (/= fd 2)) (setq errno +wasi-badf+))
          ((= (wasi-in cpu iovs (* 8 n)) 0) (setq errno +wasi-fault+))
          (t (dotimes (k n)
               (let ((buf (wasi-get32 cpu (+ iovs (* 8 k)))) (len (wasi-get32 cpu (+ iovs (* 8 k) 4))))
                 (declare (type u32 buf len))
                 (cond ((/= errno +wasi-success+))
                       ((= (wasi-in cpu buf len) 0) (setq errno +wasi-fault+))
                       (t (when (= fd 2) (host-console-error 1))
                          (host-write-bytes (wrap 32 (+ (wasm-mem-base cpu) buf)) len)
                          (when (= fd 2) (host-console-error 0))
                          (setq total (+ total len))))))))
    (when (= errno +wasi-success+)
      (if (= (wasi-in cpu out 4) 0) (setq errno +wasi-fault+) (wasi-put cpu out total 4)))
    errno))

(defun wasi-fd-read (cpu fd iovs n out)
  "fd_read: fd 0's next bytes into the N buffers described at IOVS; their total at OUT -> errno"
  (declare (type wasm cpu) (type u32 fd iovs n out))
  (let ((errno +wasi-success+) (total 0))
    (declare (type u32 errno) (type u64 total))
    (cond ((/= fd 0) (setq errno +wasi-badf+))
          ((= (wasi-in cpu iovs (* 8 n)) 0) (setq errno +wasi-fault+))
          (t (dotimes (k n)
               (let* ((buf (wasi-get32 cpu (+ iovs (* 8 k)))) (len (wasi-get32 cpu (+ iovs (* 8 k) 4)))
                      (left (- *wasi-in-size* *wasi-in-at*)) (take (if (< left len) left len)))
                 (declare (type u32 buf len) (type u64 left take))
                 (cond ((/= errno +wasi-success+))
                       ((= (wasi-in cpu buf len) 0) (setq errno +wasi-fault+))
                       ((> take 0)
                        (if (= (host-file-read (wrap 32 *wasi-in*) *wasi-in-at* (wrap 32 (+ (wasm-mem-base cpu) buf))
                                               (wrap 32 take))
                               take)
                            (setq *wasi-in-at* (+ *wasi-in-at* take) total (+ total take))
                            (setq errno +wasi-io+))))))))
    (when (= errno +wasi-success+)
      (if (= (wasi-in cpu out 4) 0) (setq errno +wasi-fault+) (wasi-put cpu out total 4)))
    errno))

(defun wasi-args-get (cpu argv buf)
  "args_get: the arguments' bytes at BUF, a pointer to each at ARGV -> errno"
  (declare (type wasm cpu) (type u32 argv buf))
  (if (or (= (wasi-in cpu argv (* 4 *wasi-argc*)) 0) (= (wasi-in cpu buf *wasi-args-len*) 0))
      +wasi-fault+
      (let ((j 0) (start 1))
        (declare (type u32 j start))
        (dotimes (k *wasi-args-len*)
          (let ((b (mem-read 8 (+ *wasi-args-at* k))))
            (when (= start 1) (wasi-put cpu (+ argv (* 4 j)) (+ buf k) 4) (setq j (+ j 1)))
            (setq start (if (= b 0) 1 0))
            (wasi-put cpu (+ buf k) b 1)))
        +wasi-success+)))

(defmacro wasi-param-count (k)
  "host function K's parameters' count, from *WASI-FUNCTIONS*"
  `(case ,k ,@(loop for (nil params) in *wasi-functions* for i from 0 collect `(,i ,(length params))) (t 0)))

(defun wasi-call (cpu k)
  "host function K of *WASI-FUNCTIONS* on the caller's stack and memory: its arguments taken, its result pushed
   -> +WR-MORE+, or +WR-EXIT+ (proc_exit), or +WR-TRAP+ (too few values: *WR-TRAP* 8)"
  (declare (type wasm cpu) (type u32 k))
  (let* ((np (wasi-param-count k)) (sp (wasm-sp cpu)) (b (- sp np)) (s (wasm-stack cpu)))
    (declare (type u32 np sp b))
    (if (< sp np)
        (progn (setq *wr-trap* 8) +wr-trap+)
        (let ((a0 (wrap 32 (aref s b))) (a1 (wrap 32 (aref s (+ b 1)))) (errno +wasi-success+))
          (declare (type u32 a0 a1 errno))
          (case k
            (0 (setq errno (wasi-fd-write cpu a0 a1 (wrap 32 (aref s (+ b 2))) (wrap 32 (aref s (+ b 3))))))
            (1 (setq *wr-exit-code* a0))
            (2 (if (or (= (wasi-in cpu a0 4) 0) (= (wasi-in cpu a1 4) 0))
                   (setq errno +wasi-fault+)
                   (progn (wasi-put cpu a0 *wasi-argc* 4) (wasi-put cpu a1 *wasi-args-len* 4))))
            (3 (setq errno (wasi-args-get cpu a0 a1)))
            (5 (setq errno (wasi-fd-read cpu a0 a1 (wrap 32 (aref s (+ b 2))) (wrap 32 (aref s (+ b 3))))))
            ;; an empty environment: no variable, no byte
            (6 (if (or (= (wasi-in cpu a0 4) 0) (= (wasi-in cpu a1 4) 0))
                   (setq errno +wasi-fault+)
                   (progn (wasi-put cpu a0 0 4) (wasi-put cpu a1 0 4))))
            (7 nil)
            (t (let ((out (wrap 32 (aref s (+ b 2)))))
                 (declare (type u32 out))
                 (cond ((or (= a0 0) (= a0 2) (= a0 3)) (setq errno +wasi-nosys+))
                       ((/= a0 1) (setq errno +wasi-inval+))
                       ((= (wasi-in cpu out 8) 0) (setq errno +wasi-fault+))
                       (t (wasi-put cpu out (host-dev-now-ns) 8))))))
          (if (= k 1)
              +wr-exit+
              (progn (setf (aref s b) errno (wasm-sp cpu) (+ b 1))
                     +wr-more+))))))
