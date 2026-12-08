;;;; net.lisp - libkernel's BSD sockets, on the network state: the run's --net, the console's loopback by default.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; libkernel exports FreeBSD's socket calls (a C library built for the
;;;; system calls them: OpenOrbis's musl makes socket() of __sys_socketex,
;;;; whose first argument is a name for the socket). A socket is a
;;;; descriptor of kernel.lisp's table, of the kind +FD-SOCK+, the network
;;;; state's id + 1 kept as its handle (src/lib/net.lisp: the state's sockets
;;;; on loopnet, the run's --net, `loop' by default: the console's own
;;;; loopback; another address cannot be reached). Numbers are FreeBSD's
;;;; (sys/socket.h, netinet/in.h, sys/errno.h, sys/poll.h): AF_INET 2,
;;;; SOCK_STREAM 1, SOCK_DGRAM 2, SOCK_RAW 3; MSG_PEEK 2, MSG_DONTWAIT #x80;
;;;; a struct sockaddr_in of 16 bytes: its length, its family, the port and
;;;; the address in network order. The state's errors (Linux's numbers) are
;;;; given as FreeBSD's errno, the call answering -1 (posix.lisp's
;;;; convention); one FreeBSD has no number for is EINVAL, said once.
;;;;
;;;; A call that would block a blocking socket (EAGAIN with no MSG_DONTWAIT)
;;;; makes its thread wait for a change of the state, then asks again
;;;; (thread.lisp's blocking calls); each call's end wakes the threads that
;;;; wait when the state changed. poll waits the same way, at most its
;;;; timeout.

(in-package :sys.orbis)

(defconstant +wait-net+ 9)              ; a call waits for a change of the network state
(declaim (type u32 *onet-changes* *onet-said*))
(defparameter *onet-changes* 0)         ; the state's changes when the waiting threads were last woken
(defparameter *onet-said* 0)            ; an error with no number of FreeBSD's was said

(defun onet-reset ()
  "the network state's sockets closed, loopnet's rings let go: at each boot, after the staging area's reset"
  (net-reset)
  (loopnet-reset)
  (setq *onet-changes* 0 *onet-said* 0)
  nil)

(defun onet-errno (e)
  "the state's error E (Linux's number) as FreeBSD's errno (sys/errno.h)"
  (declare (type u32 e))
  (case e
    (9 9) (11 35) (13 13) (22 22) (24 24) (32 32) (33 33) (88 38) (89 39) (90 40) (92 42) (93 43) (94 44)
    (95 45) (97 47) (98 48) (99 49) (100 50) (101 51) (103 53) (104 54) (105 55) (106 56) (107 57) (110 60)
    (111 61) (113 65) (114 37) (115 36)
    (t (when (= *onet-said* 0)
         (setq *onet-said* 1)
         (say 1 "kernel: the network's error " (udec e) " has no number of FreeBSD's: the program hears "
              "EINVAL (said once, for the first such error)"))
       22)))

(defun onet-woken ()
  "the threads that wait on a socket ask again when the state changed"
  (unless (= *net-changes* *onet-changes*)
    (setq *onet-changes* *net-changes*)
    (thread-wake +wait-net+ 0))
  nil)

(defun onet-answer (v)
  "a state call's answer V: itself, or the kernel's error of the state's error"
  (declare (type u32 v))
  (onet-woken)
  (if (= v +net-fail+) (kerr (- (onet-errno *net-error*))) v))

(defun onet-wait (v s flags)
  "the answer V of socket S's call: when it would block (EAGAIN) a blocking socket, with no MSG_DONTWAIT
   (#x80) in FLAGS, the thread waits for a change of the state and makes the call again -> V, or 0 while
   it waits"
  (declare (type u32 v s flags))
  (if (and (= v +net-fail+) (= *net-error* 11) (= (net-nonblock s) 0) (not (logbitp 7 flags))
           (= (thread-block +wait-net+ 0 (if (>= *net-mode* +net-mode-lan+) 1000 0)) 1))
      (progn (onet-woken) 0)
      (onet-answer v)))

(defun sock-of (fd)
  "descriptor FD's state id, or +NET-SOCKETS+ when it is no socket"
  (declare (type u64 fd))
  (if (and (fd-ok fd) (= (aref *fd-kind* fd) +fd-sock+)) (fd-h fd) +net-sockets+))

(defun sock-bad (fd)
  "EBADF for no descriptor, ENOTSOCK for one that is not a socket"
  (declare (type u64 fd))
  (if (or (< fd 3) (fd-ok fd)) (kerr -38) (kerr -9)))

(defun sa-in (at len)
  "the sockaddr_in at AT (LEN bytes) as the state's call's address -> T; NIL when it is shorter than 16
   bytes or not AF_INET (2)"
  (declare (type u64 at len))
  (if (or (= at 0) (< len 16) (/= (mem-read 8 (+ at 1)) 2))
      nil
      (progn (net-addr-v4 (mem-read 32 (+ at 4) :be) (mem-read 16 (+ at 2) :be)) t)))

(defun sa-write (at len-at)
  "the state's call's address as a sockaddr_in at AT, its length 16 at LEN-AT, when AT is given"
  (declare (type u64 at len-at))
  (unless (= at 0)
    (guest-zero (wrap 32 at) 16)
    (mem-write 8 at 16)
    (mem-write 8 (+ at 1) 2)
    (mem-write 16 (+ at 2) *net-port* :be)
    (mem-write 32 (+ at 4) (net-v4) :be)
    (unless (= len-at 0) (mem-write 32 len-at 16 :le)))
  nil)

(defun sock-new (id)
  "a descriptor for the state's socket ID -> it, or EMFILE (the socket closed)"
  (declare (type u32 id))
  (let ((fd (fd-free)))
    (declare (type (signed-byte 32) fd))
    (if (< fd 0)
        (progn (net-close id) (kerr -24))
        (progn (setf (aref *fd-host* fd) (+ id 1) (aref *fd-pos* fd) 0 (aref *fd-size* fd) 0
                     (aref *fd-kind* fd) +fd-sock+)
               fd))))

(defun sock-read (fd buf n)
  "read(2) of a socket descriptor: recv with no flags, waiting as a blocking recv does"
  (declare (type u64 fd buf n))
  (let ((s (sock-of fd))) (onet-wait (net-recv s (wrap 32 buf) (wrap 32 n) 0) s 0)))

(defun sock-write (fd buf n)
  "write(2) of a socket descriptor: send with no flags, waiting as a blocking send does"
  (declare (type u64 fd buf n))
  (let ((s (sock-of fd))) (onet-wait (net-send s (wrap 32 buf) (wrap 32 n) 0 0) s 0)))

;; the boot's hook (boot.lisp): the state reset after the staging area's, before the program's first socket
(defun hle-boot () (onet-reset))

;; __sys_socketex(name, domain, type, protocol): AF_INET (2) alone
(defposix ("__sys_socketex") (name domain type protocol)
  (let ((s (if (/= domain 2) (progn (setq *net-error* 97) +net-fail+) (net-open +net-inet+ type protocol))))
    (declare (type u32 s))
    (if (= s +net-fail+) (onet-answer s) (progn (onet-woken) (sock-new s)))))

(defposix ("bind" "_bind") (fd at len)
  (let ((s (sock-of fd)))
    (cond ((= s +net-sockets+) (sock-bad fd))
          ((not (sa-in at len)) (kerr -22))
          (t (onet-answer (net-bind s))))))

(defposix ("listen" "_listen") (fd backlog)
  (let ((s (sock-of fd))) (if (= s +net-sockets+) (sock-bad fd) (onet-answer (net-listen s (wrap 32 backlog))))))

;; accept(fd, address, *length): the new socket's descriptor, the peer at ADDRESS; a blocking accept waits
(defposix ("accept" "_accept") (fd at len-at)
  (let ((s (sock-of fd)))
    (if (= s +net-sockets+)
        (sock-bad fd)
        (let ((e (net-accept s)))
          (declare (type u32 e))
          (if (= e +net-fail+)
              (onet-wait e s 0)
              (progn (sa-write at len-at) (onet-woken) (sock-new e)))))))

(defposix ("connect" "_connect") (fd at len)
  (let ((s (sock-of fd)))
    (cond ((= s +net-sockets+) (sock-bad fd))
          ((not (sa-in at len)) (kerr -22))
          (t (onet-wait (net-connect s) s 0)))))

(defposix ("getsockname" "_getsockname") (fd at len-at)
  (let ((s (sock-of fd)))
    (if (= s +net-sockets+)
        (sock-bad fd)
        (let ((v (net-name s)))
          (declare (type u32 v))
          (unless (= v +net-fail+) (sa-write at len-at))
          (onet-answer v)))))

(defposix ("sendto" "_sendto") (fd data size flags at len)
  (let ((s (sock-of fd)))
    (cond ((= s +net-sockets+) (sock-bad fd))
          ((= at 0) (onet-wait (net-send s (wrap 32 data) (wrap 32 size) 0 0) s (wrap 32 flags)))
          ((not (sa-in at len)) (kerr -22))
          (t (onet-wait (net-send s (wrap 32 data) (wrap 32 size) 0 1) s (wrap 32 flags))))))

;; recvfrom(fd, data, size, flags, address, *length): what came, the sender at ADDRESS
(defposix ("recvfrom" "_recvfrom") (fd data size flags at len-at)
  (let ((s (sock-of fd)))
    (if (= s +net-sockets+)
        (sock-bad fd)
        (let ((v (net-recv s (wrap 32 data) (wrap 32 size) (if (logbitp 1 flags) +net-msg-peek+ 0))))
          (declare (type u32 v))
          (unless (or (= v +net-fail+) (= at 0)) (sa-write at len-at))
          (onet-wait v s (wrap 32 flags))))))

;; poll(fds, count, timeout): struct pollfd {int fd; short events; short revents}. A socket's events as the
;; state gives them; a file of the game's, a writable mount's or the console is ready to read and to write; a
;; descriptor that is not open is POLLNVAL (#x20), a negative one is left out. None ready: the thread waits
;; TIMEOUT milliseconds (for ever when it is negative) for a change, then looks again
(defposix ("poll" "_poll") (fds count timeout)
  (let ((ready 0))
    (declare (type u64 ready))
    (dotimes (i count)
      (let* ((p (+ fds (* 8 i))) (fd (mem-read 32 p :le)) (want (mem-read 16 (+ p 4) :le))
             (got (cond ((logbitp 31 fd) 0)
                        ((< (sock-of fd) +net-sockets+) (logand (net-events (sock-of fd)) (logior want #x38)))
                        ((or (< fd 3) (fd-ok fd)) (logand want 5))
                        (t #x20))))
        (declare (type u64 got))
        (mem-write 16 (+ p 6) got :le)
        (unless (= got 0) (setq ready (+ ready 1)))))
    (cond ((or (> ready 0) (= (wrap 32 timeout) 0) (= (thread-timed-out-p) 1)) (onet-woken) ready)
          ((= (thread-block +wait-net+ 0 (if (logbitp 31 timeout) 0 (* 1000 (wrap 32 timeout)))) 1) 0)
          (t ready))))
