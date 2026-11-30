;;;; run.lisp - boot one ps3autotests program in ECL and capture its output.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Run by auto.cmake after the description's compiled files are loaded.
;;;; LPS3_AUTO_ELF names the .self/.elf; its directory is /app_home (read
;;;; only: its files are copied into the reference file system, and the
;;;; program's writes stay there). LPS3_AUTO_OUT is a directory receiving
;;;; tty.log (everything written with sys_tty_write) and, under fs/, the
;;;; files the program created below /app_home and /dev_hdd0 (the sandboxed
;;;; root, as $LPS3_FS_ROOT is for the unix resolute). LPS3_STEPS bounds
;;;; the run.
(in-package :sys.ps3.loader)

;; the executable, read through real file positions (as disc.lisp does)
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

;; the TTY goes to its own file, the logs stay on stdout
(defvar *tty* (make-string-output-stream))
(defun sys.ps3.lv2::host-tty-write (ch ea len)
  (declare (ignore ch))
  (dotimes (i len) (write-char (code-char (mem-read 8 (+ ea i))) *tty*))
  len)

(defun file-octets (path)
  (with-open-file (s path :element-type '(unsigned-byte 8))
    (let ((v (make-array (file-length s) :element-type '(unsigned-byte 8))))
      (read-sequence v s)
      v)))

(defun write-octets (path v)
  (ensure-directories-exist path)
  (with-open-file (s path :element-type '(unsigned-byte 8) :direction :output :if-exists :supersede)
    (write-sequence v s)))

(defparameter *elf* (ext:getenv "LPS3_AUTO_ELF"))
(defparameter *out* (concatenate 'string (ext:getenv "LPS3_AUTO_OUT") "/"))

(setq *ref-host-args* (list *elf*))
(defparameter *cpu* (make-ppu))
(let ((r (ldr-boot-arg *cpu* 0)))
  (format t "boot -> ~D~%" r)
  (unless (= r 0) (error "the program did not boot")))

;; /app_home: the test's directory, as files of the reference file system
(defparameter *app-files* (make-hash-table :test 'equal))
(dolist (f (directory (merge-pathnames "*.*" (directory-namestring *elf*))))
  (when (pathname-name f)
    (let ((guest (format nil "/app_home/~A" (file-namestring f))))
      (setf (gethash guest *app-files*) t)
      (setf (gethash guest sys.ps3.lv2::*ref-fs-files*) (file-octets f)))))

;; LPS3_TRACE=1: every syscall with r3..r6 and its result, on stdout
(when (ext:getenv "LPS3_TRACE")
  (let ((sc (fdefinition 'sys.ps3.lv2::lv2-syscall)))
    (setf (fdefinition 'sys.ps3.lv2::lv2-syscall)
          (lambda (cpu)
            (let ((g (ppu-gpr cpu)))
              (format t "sc ~D (~X ~X ~X ~X)" (aref g 11) (aref g 3) (aref g 4) (aref g 5) (aref g 6))
              (prog1 (funcall sc cpu) (format t " -> ~X~%" (aref g 3))))))))

(let ((total 0) (max (parse-integer (or (ext:getenv "LPS3_STEPS") "200000000"))))
  (loop
    (incf total (sched-run *cpu* (- max total)))
    ;; a function without a body, or an unknown import or syscall, has been
    ;; logged: go on as the program would with the HLE's default result
    (unless (and (member *sched-stop* (list sched-stop-hle-todo sched-stop-syscall-todo sched-stop-hle-unknown
                                           sched-stop-syscall-unknown))
                 (< total max))
      (return)))
  (format t "ran ~D instructions, stop ~D~%" total *sched-stop*))

;; the outputs
(write-octets (concatenate 'string *out* "tty.log")
              (map '(vector (unsigned-byte 8)) #'char-code (get-output-stream-string *tty*)))
(maphash (lambda (path data)
           (unless (gethash path *app-files*)
             (write-octets (concatenate 'string *out* "fs" path) data)))
         sys.ps3.lv2::*ref-fs-files*)
