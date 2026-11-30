;; boot a real PS3 disc image in ECL (run by disc.cmake, ECL only: real host
;; files through file positions, which the in-memory references do not
;; have) and run its threads with the scheduler. LPS3_DISC names the
;; image; LPS3_STEPS bounds the run; with
;; LPS3_CONTINUE=1 the run goes on past HLE functions without a body, =2
;; also past unknown imports and syscalls.
(in-package :sys.ps3.loader)

(defvar *streams* (make-array 16 :initial-element nil))
(defun host-file-open (path len)
  (let ((s (open (ref-host-string path len) :element-type '(unsigned-byte 8) :if-does-not-exist nil))
        (h (position nil *streams*)))
    (cond ((null s) host-file-enoent) (t (setf (aref *streams* h) s) h))))
(defun host-file-size (h) (file-length (aref *streams* h)))
(defun host-file-close (h) (close (aref *streams* h)) (setf (aref *streams* h) nil) 0)
(defun host-file-read (h off ea n)
  (let ((s (aref *streams* h)) (buf (make-array n :element-type '(unsigned-byte 8))))
    (file-position s off)
    (let ((k (read-sequence buf s)))
      (dotimes (i k) (mem-write 8 (+ ea i) (aref buf i)))
      k)))

(defun seconds-since (t0)
  (/ (- (get-internal-real-time) t0) (float internal-time-units-per-second)))

(setq *ref-host-args* (list (ext:getenv "LPS3_DISC")))
(defparameter *cpu* (make-ppu))
(let ((t0 (get-internal-real-time)) (r (ldr-boot-arg *cpu* 0)))
  (format t "boot -> ~D in ~,1F s~%" r (seconds-since t0))
  (unless (= r 0) (error "the disc did not boot")))
(setq *sched-log* 1)
(let ((t0 (get-internal-real-time)) (total 0)
      (max (parse-integer (or (ext:getenv "LPS3_STEPS") "10000000")))
      (go-on (cond ((equal (ext:getenv "LPS3_CONTINUE") "1") (list sched-stop-hle-todo sched-stop-syscall-todo))
                   ((equal (ext:getenv "LPS3_CONTINUE") "2")
                    (list sched-stop-hle-todo sched-stop-syscall-todo sched-stop-hle-unknown
                          sched-stop-syscall-unknown)))))
  ;; the scheduler runs every thread of the process (src/sys/ps3/lv2/sched.lisp)
  (loop
    (incf total (sched-run *cpu* (- max total)))
    (unless (and (member *sched-stop* go-on) (< total max)) (return)))
  (format t "ran ~D instructions in ~,1F s, stop ~D, ~D threads~%" total (seconds-since t0) *sched-stop*
          *thr-created*)
  (when (and (= *sched-stop* sched-stop-exception) (< total 1000))
    (error "the executable faulted at once: wrong decryption?")))

;; LPS3_DUMP=1: the most called HLE functions and syscalls; each live
;; thread's registers and the code around its pc
(when (ext:getenv "LPS3_DUMP")
  (let ((fs (sort (loop for f in sys.ps3.lv2::*hle-fns*
                        for n = (aref sys.ps3.lv2::*hle-calls* (sys.ps3.lv2::hfn-index f))
                        when (> n 0) collect (cons n f))
                  #'> :key #'car)))
    (loop for (n . f) in fs repeat 25
          do (format t "calls ~10D ~A::~A~%" n (sys.ps3.lv2::hfn-module f) (sys.ps3.lv2::hfn-name f))))
  (let ((ss (sort (loop for i below 1024 for n = (aref sys.ps3.lv2::*lv2-calls* i) when (> n 0) collect (cons n i))
                  #'> :key #'car)))
    (loop for (n . i) in ss repeat 15 do (format t "syscalls ~10D sc ~D~%" n i))))
;; (feed the words to llvm-mc --disassemble -triple=powerpc64)
(when (ext:getenv "LPS3_DUMP")
  (dotimes (i 64)
    (unless (= (aref sys.ps3.lv2::*thr-state* i) 0)
      (let ((c (aref sys.ps3.lv2::*thr-cpu* i)))
        (format t "thread ~X pc ~8,'0X lr ~8,'0X ctr ~8,'0X cr ~8,'0X~%" (+ #x01000000 i)
                (ppu-pc c) (ppu-lr c) (ppu-ctr c) (ppu-cr c))
        (dotimes (r 32) (format t " r~D=~X" r (aref (ppu-gpr c) r)))
        (terpri)
        ;; r31 and r3 as strings, when they point at text
        (dolist (r '(3 31))
          (let ((a (ldb (byte 32 0) (aref (ppu-gpr c) r))))
            (format t "str r~D: ~S~%" r
                    (coerce (loop for k below 96 for b = (mem-read 8 (+ a k))
                                  while (<= 32 b 126) collect (code-char b))
                            'string))))
        ;; at an HLE thunk (a call being retried): the function and the
        ;; first words of the object r3 points at
        (let ((k (sys.ps3.lv2::hle-trap-index (mem-read 32 (ppu-pc c)))))
          (when (>= k 0)
            (let ((f (find k sys.ps3.lv2::*hle-fns* :key #'sys.ps3.lv2::hfn-index))
                  (a (ldb (byte 32 0) (aref (ppu-gpr c) 3))))
              (format t "in ~A::~A, r3 ~8,'0X:~{ ~8,'0X~}~%" (sys.ps3.lv2::hfn-module f) (sys.ps3.lv2::hfn-name f) a
                      (loop for i below 4 collect (mem-read 32 (+ a (* 4 i))))))))
        (loop for a from (- (ppu-pc c) #x80) below (+ (ppu-pc c) #x40) by 4
              do (format t "code ~8,'0X ~8,'0X~%" a (mem-read 32 a)))))))
