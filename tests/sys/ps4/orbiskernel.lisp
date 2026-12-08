;; libkernel's calls a homebrew C library makes (OpenOrbis's musl), through the HLE's own functions with
;; their arguments in the registers the guest passes them in, lowered to C: ioctl on standard output and on no descriptor; fcntl's commands. Each line: the call, RAX,
;; and errno when it is -1.
(in-package :sys.orbis)

(defconstant +t-mem+ #x00100000)

(defun t-say (label)
  "LABEL, RAX, and errno when RAX is -1 -> RAX"
  (host-write-string label) (host-write-string " ") (host-write-hex (gpr 0) 1)
  (when (= (gpr 0) #xFFFFFFFFFFFFFFFF)
    (host-write-string " errno ") (host-write-dec (mem-read 32 (errno-ea) :le)))
  (host-newline)
  (gpr 0))

(defmacro t-call (label f a0 a1 a2 a3 a4)
  "run the HLE function named F with the arguments in RDI, RSI, RDX, RCX and R8; say LABEL, RAX
   and errno after -1 -> RAX"
  `(let ((c *cpu*))
     (setf (gpr 7) ,a0 (gpr 6) ,a1 (gpr 2) ,a2 (gpr 1) ,a3 (gpr 8) ,a4 (gpr 0) #xDEAD)
     (mem-write 32 (errno-ea) 0 :le)
     (,f c)
     (t-say ,label)))

(defun t-ioctl ()
  ;; TIOCGWINSZ as musl passes it (Linux's number), which it asks of standard output
  (t-call "ioctl 1 TIOCGWINSZ" hle/_ioctl 1 #x5413 (+ +t-mem+ #x100) 0 0)
  (t-call "ioctl 40 (no descriptor)" hle/ioctl 40 #x5413 (+ +t-mem+ #x100) 0 0))

(defun t-fcntl ()
  (t-call "fcntl 1 F_GETFD" hle/_fcntl 1 1 0 0 0)
  (t-call "fcntl 1 F_SETFD FD_CLOEXEC" hle/_fcntl 1 2 1 0 0)
  (t-call "fcntl 0 F_GETFL" hle/_fcntl 0 3 0 0 0)
  (t-call "fcntl 2 F_GETFL" hle/_fcntl 2 3 0 0 0)
  (t-call "fcntl 1 F_SETFL O_NONBLOCK" hle/_fcntl 1 4 4 0 0)
  (t-call "fcntl 1 F_DUPFD (no HLE)" hle/_fcntl 1 0 0 0 0)
  (t-call "fcntl 40 F_GETFD (no descriptor)" hle/fcntl 40 1 0 0 0))

(define-entry main "main" ()
  (stage-reset)
  (t-ioctl)
  (t-fcntl)
  nil)
#-ctil (main)
