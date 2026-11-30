;; boot a real PS3 disc image in ECL (run by disc.cmake, ECL only: real host
;; files through file positions, which the in-memory references do not
;; have). LPS3_DISC names the image; LPS3_STEPS bounds the run; with
;; LPS3_CONTINUE=1 the run goes on past HLE functions without a body, =2
;; also past unknown imports and syscalls.
(in-package :lps3.loader)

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

;; src/hle passes has_name = 0x80000001 to _sys_lwmutex_create's s32
;; parameter; compiled ECL checks the declaration. Until src/hle fixes it:
(let ((old (fdefinition 'lps3.hle::|LV2/_SYS_LWMUTEX_CREATE/BODY|)))
  (setf (fdefinition 'lps3.hle::|LV2/_SYS_LWMUTEX_CREATE/BODY|)
        (lambda (cpu id protocol control has-name name)
          (funcall old cpu id protocol control (sext 32 has-name) name))))

(defun seconds-since (t0)
  (/ (- (get-internal-real-time) t0) (float internal-time-units-per-second)))

(setq *ref-host-args* (list (ext:getenv "LPS3_DISC")))
(defparameter *cpu* (make-ppu))
(let ((t0 (get-internal-real-time)) (r (ldr-boot-arg *cpu* 0)))
  (format t "boot -> ~D in ~,1F s~%" r (seconds-since t0))
  (unless (= r 0) (error "the disc did not boot")))
(let ((t0 (get-internal-real-time)) (total 0)
      (max (parse-integer (or (ext:getenv "LPS3_STEPS") "10000000")))
      (go-on (cond ((equal (ext:getenv "LPS3_CONTINUE") "1") (list run-hle-todo run-syscall-todo))
                   ((equal (ext:getenv "LPS3_CONTINUE") "2")
                    (list run-hle-todo run-syscall-todo run-hle-unknown run-syscall-unknown)))))
  (loop
    (incf total (ldr-run *cpu* (- max total)))
    (unless (and (member *run-stop* go-on) (< total max)) (return)))
  (format t "ran ~D instructions in ~,1F s, stop ~D~%" total (seconds-since t0) *run-stop*)
  (when (and (= *run-stop* run-exception) (< total 1000))
    (error "the executable faulted at once: wrong decryption?")))
