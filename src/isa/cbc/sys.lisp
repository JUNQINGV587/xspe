;;;; sys.lisp - the C bitcode's carveout to the system: SYS K.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The one instruction that leaves the machine (the maintainer's choice on
;;;; #214): system call K, the bitcode's own number below, the same on every
;;;; host, its arguments in r0 to r5 and its result in r0: a value, or minus
;;;; an error number of tools/xcc's <errno.h> (ENOENT 2, EBADF 9, ENOMEM 12,
;;;; EACCES 13, EFAULT 14, EEXIST 17, EINVAL 22, ENOSYS 38...). Each host's resolute
;;;; answers it (HOST-CBC-SYS: tools/ctil/resolute/<host>), turning the
;;;; numbers into its own; a host that needs more (DOS) does so in its
;;;; resolute, never in the bitcode or a pair. Pointers are guest addresses.
;;;;
;;;;   0 exit (status)              the program ends: r0 the status, :breakpoint
;;;;   1 read (fd buf n)            -> bytes read
;;;;   2 write (fd buf n)           -> bytes written
;;;;   3 open (path flags mode)     -> fd; flags O_RDONLY 0, O_WRONLY 1, O_RDWR 2,
;;;;                                   O_CREAT #x40, O_TRUNC #x200, O_APPEND #x400
;;;;   4 close (fd)                 -> 0
;;;;   5 seek (fd offset whence)    -> the new offset; whence 0 set, 1 current, 2 end
;;;;   6 unlink (path)              -> 0
;;;;   7 rename (from to)           -> 0
;;;;   8 clock (id ts)              -> 0; id 0 the real time, 1 monotonic; ts two
;;;;                                   64-bit words, seconds then nanoseconds
;;;;   9 getpid ()                  -> the process's id
;;;;  10 map (n)                    -> n bytes of zeros aligned to 64 KiB, or -ENOMEM
;;;;  11 unmap (addr n)             -> 0; map never gives those pages again
;;;;  12 arg (i buf max)            -> the length of the program's argument I
;;;;                                   (0 its name), its bytes and a zero at buf
;;;;                                   when they fit max; -ENOENT past the last.
;;;;                                   Where they are on the kit's command line
;;;;                                   is the machine's: *CBC-ARG-NAME* and
;;;;                                   *CBC-ARG-REST* (below)
;;;;  13 env (name buf max)         -> the length of the environment's NAME, its
;;;;                                   bytes and a zero at buf when they fit max;
;;;;                                   -ENOENT where it has none
;;;;
;;;; A path is a string ending in a zero byte.

(in-package :isa.cbc)

(defconstant +sys-exit+ 0)
(defconstant +sys-read+ 1)
(defconstant +sys-write+ 2)
(defconstant +sys-open+ 3)
(defconstant +sys-close+ 4)
(defconstant +sys-seek+ 5)
(defconstant +sys-unlink+ 6)
(defconstant +sys-rename+ 7)
(defconstant +sys-clock+ 8)
(defconstant +sys-getpid+ 9)
(defconstant +sys-map+ 10)
(defconstant +sys-unmap+ 11)
(defconstant +sys-arg+ 12)
(defconstant +sys-env+ 13)
(defconstant +sys-enoent+ 2)
(defconstant +sys-ebadf+ 9)
(defconstant +sys-enosys+ 38)

;; where the program's arguments are on the kit's command line, as host-arg's indices (the arguments
;; after the kit's name): its argument 0 at *CBC-ARG-NAME*, 1 and on from *CBC-ARG-REST* (#xFFFFFFFF:
;; it has none). A machine sets them (src/sys/cbc/main.lisp: IMAGE, and what follows --); the bare
;; command line's order without one. *CBC-ARG-NAME* +CBC-ARG-SELF+ is the binary's own name, an
;; ahead-of-time program's argument 0 (tools/cbcaot), which the unix resolute answers
(defconstant +cbc-arg-self+ #xFFFFFFFE)
(declaim (type u32 *cbc-arg-name* *cbc-arg-rest*))
(defparameter *cbc-arg-name* 0)
(defparameter *cbc-arg-rest* 1)

(defun cbc-arg-index (i)
  "the host-arg index of the program's argument I, #xFFFFFFFF past the last"
  (declare (type u64 i))
  (cond ((= i 0) *cbc-arg-name*)
        ((or (= *cbc-arg-rest* #xFFFFFFFF) (> i #xFFFF)) #xFFFFFFFF)
        (t (wrap 32 (+ *cbc-arg-rest* (- i 1))))))

;; the reference (what the evaluator and ECL run): write to fds 1 and 2, getpid, map from a bump
;; pointer at 1 GiB, and no argument and no environment; every other call -ENOSYS, said each time
(defvar *cbc-map-next* #x40000000)

(defhost host-cbc-sys ((k (unsigned-byte 32)) (a0 (unsigned-byte 64)) (a1 (unsigned-byte 64))
                       (a2 (unsigned-byte 64)) (a3 (unsigned-byte 64)) (a4 (unsigned-byte 64))
                       (a5 (unsigned-byte 64)))
    (signed-byte 64)
  (cond ((= k +sys-write+)
         (if (or (= a0 1) (= a0 2))
             (let ((s (make-string a2)))
               (dotimes (i a2) (setf (char s i) (code-char (cbc-load 8 (+ a1 i)))))
               (host-write-string s)
               a2)
             (- +sys-ebadf+)))
        ((= k +sys-getpid+) 1)
        ((= k +sys-map+)
         (let ((at *cbc-map-next*))
           (setq *cbc-map-next* (+ at (* (ceiling a0 65536) 65536)))
           at))
        ((= k +sys-unmap+) 0)
        ((or (= k +sys-arg+) (= k +sys-env+)) (- +sys-enoent+))
        (t
         (host-write-string (format nil "cbc sys ~D: the reference answers only write, getpid, map, unmap, arg and env: -ENOSYS~%" k))
         (- +sys-enosys+))))

;; every effect of a call, declared: the call may read and write any of the bitcode's memory and reads its
;; registers r0 to r5; its result is r0; it ends the block
(defcall cbc-sys (cpu cbc) ((k u32)) u64
  (:memory (:read (:mem) :write (:mem))
   :channels nil
   :blocking nil
   :registers (:read (gpr) :write (gpr))
   :flags nil
   :end-block t
   :doc "System call K of the bitcode (src/isa/cbc/sys.lisp), answered by the host's resolute")
  (wrap 64 (host-cbc-sys k (if (= k +sys-arg+) (cbc-arg-index (aref (cbc-r cpu) 0)) (aref (cbc-r cpu) 0))
                         (aref (cbc-r cpu) 1) (aref (cbc-r cpu) 2)
                         (aref (cbc-r cpu) 3) (aref (cbc-r cpu) 4) (aref (cbc-r cpu) 5))))

(defcbc sys #x36 :i (:asm "sys" (simm imm)) (:doc "System call K: r0 to r5 its arguments, r0 its result")
  (if (= (sext 32 imm) +sys-exit+)
      (raise :breakpoint)
      (set-reg gpr 0 (cbc-sys cpu (wrap 32 imm)))))

;;; ---- hcall K: a host function of the image's host table -----------------------------------------
;;; The maintainer's C2 (a) on #214: K indexes the image's host table (each entry a name and a
;;; signature, tools/xcc/README.md), r0 to r7 its arguments, r0 its result. An ahead-of-time object
;;; calls the function itself, by the SysV convention; the interpreter and the JIT have no host
;;; function, and the resolute says so and answers -ENOSYS (src/sys/cbc refuses an image with a
;;; host table before it runs).

(defhost host-cbc-hcall ((k (unsigned-byte 32))) (signed-byte 64)
  (format t "cbc hcall ~D: this machine calls no host function (an ahead-of-time object does): -ENOSYS~%" k)
  (- +sys-enosys+))

(defcall cbc-hcall (cpu cbc) ((k u32)) u64
  (:memory (:read (:mem) :write (:mem))
   :channels nil
   :blocking nil
   :registers (:read (gpr) :write (gpr))
   :flags nil
   :end-block t
   :doc "Host function K of the image's host table: an ahead-of-time object calls it")
  (wrap 64 (+ (host-cbc-hcall k) (* 0 (aref (cbc-r cpu) 0)))))

(defcbc hcall #x37 :i (:asm "hcall" (simm imm)) (:doc "Host function K of the image's host table: r0 to r7 its arguments, r0 its result")
  (set-reg gpr 0 (cbc-hcall cpu (wrap 32 imm))))
