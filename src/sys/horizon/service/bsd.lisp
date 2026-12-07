;;;; bsd.lisp - bsd:u, bsd:a and bsd:s: Horizon's BSD sockets, on a machine with no network.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/network/bsd.c, its tables in
;;;; abi/ and the checks of src/common/network/net.c ([SCARLETNX]), which are
;;;; ported from Eden (src/core/hle/service/sockets/bsd.cpp,
;;;; src/core/internal_network/network.cpp, branch lizzie/refactor-networking-12):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project, GPL-3.0-or-later
;;;; SPDX-FileCopyrightText: Copyright 2018 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interface is bsd.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp). A socket command answers with
;;;; success, and its result (a count or -1) and errno (Linux's numbering,
;;;; which Horizon's bsd reports) in the reply. A command that the interface
;;;; does not declare answers -1 and EOPNOTSUPP (bsd_unknown).
;;;;
;;;; ScarletNX puts its sockets on the host's network stack. The kit has no
;;;; network: each session keeps a table of its descriptors (0 to 127, the
;;;; lowest free one first), with what the program set, and nothing goes out
;;;; or comes in. ScarletNX's answers with the network option off are the
;;;; model: only loopback is reachable.
;;;;
;;;;   * RegisterClient, RegisterClientShared, RegisterClientOunce: errno 0.
;;;;     The transfer memory is the console's buffer space: none is needed.
;;;;   * Socket and SocketExempt: IPv4 (2) and IPv6 (28), else EAFNOSUPPORT.
;;;;     bsd:u refuses raw and seqpacket sockets with EINVAL, except raw
;;;;     ICMP (Eden). SOCK_NONBLOCK and SOCK_CLOEXEC come off the type.
;;;;   * Bind: a sockaddr of 8 bytes at least (family 0 is AF_INET, as
;;;;     FreeBSD's bind reads old code), the socket's own family, the any or
;;;;     loopback address (another: EADDRNOTAVAIL), port 0 a port of the kit's
;;;;     own from 49152. A second bind: EINVAL.
;;;;   * GetSockName and GetPeerName: the address, cut to the buffer, and the
;;;;     length written (a BSD stack's answer). An unbound socket's name is
;;;;     its family with zeros. No peer: ENOTCONN.
;;;;   * SetSockOpt: Horizon's levels and options (abi/bsd_sockopt.inc); an
;;;;     option Horizon does not have is accepted and not set. SO_RCVTIMEO
;;;;     and SO_SNDTIMEO: a value shorter than a timeval is EINVAL, a tv_sec
;;;;     before zero or a tv_usec out of 0 to 999999 is EDOM (FreeBSD's
;;;;     sosetopt), else kept. Another option shorter than an int: EINVAL.
;;;;   * GetSockOpt: the timeouts kept, SO_TYPE, SO_PROTOCOL, SO_ACCEPTCONN,
;;;;     SO_ERROR (0); another of Horizon's options reads as an int 0; one it
;;;;     does not have is ENOPROTOOPT.
;;;;   * Listen: a stream socket (bound to a port of the kit's when it is
;;;;     not), else EOPNOTSUPP. Accept: EINVAL when it does not listen, else
;;;;     EAGAIN: no client comes.
;;;;   * Connect: a datagram socket keeps its peer; a stream socket's
;;;;     loopback peer refuses (ECONNREFUSED); another address is
;;;;     ENETUNREACH. Send, SendTo and Write: a datagram's bytes to loopback
;;;;     are sent (and lost); ENETUNREACH elsewhere, EDESTADDRREQ with no
;;;;     peer, ENOTCONN on a stream that is not connected. Recv, RecvFrom
;;;;     and Read: EAGAIN, nothing comes (ENOTCONN on such a stream).
;;;;   * Fcntl: F_GETFL and F_SETFL (O_NONBLOCK, as the SDK sends it, 0x800,
;;;;     or FreeBSD's 0x4), F_GETFD and F_SETFD; another EINVAL.
;;;;   * Shutdown: ENOTCONN with no peer. Close: EBADF for a descriptor not
;;;;     open. DuplicateSocket: bsd:s only (Eden), else EINVAL.
;;;;
;;;; Not ported: Select, Poll, Sysctl, Ioctl and EventFd (answered with
;;;; success and zeros, counted and said once, *IPC-TODO*); Open (no
;;;; devices: ENOENT); the host's network and Eden's rooms.

(in-package :sys.horizon.service)

;; errno, Linux's numbering (ScarletNX's src/common/network/abi/errno.inc)
(defconstant bsd-enoent 2)
(defconstant bsd-ebadf 9)
(defconstant bsd-eagain 11)
(defconstant bsd-einval 22)
(defconstant bsd-emfile 24)
(defconstant bsd-edom 33)
(defconstant bsd-edestaddrreq 89)
(defconstant bsd-eprotonosupport 93)
(defconstant bsd-esocktnosupport 94)
(defconstant bsd-eopnotsupp 95)
(defconstant bsd-eafnosupport 97)
(defconstant bsd-eaddrnotavail 99)
(defconstant bsd-enetunreach 101)
(defconstant bsd-enotconn 107)
(defconstant bsd-econnrefused 111)
(defconstant bsd-enoprotoopt 92)

(defconstant bsd-af-inet 2)
(defconstant bsd-af-inet6 28)
(defconstant bsd-sock-stream 1)
(defconstant bsd-sock-dgram 2)
(defconstant bsd-sock-raw 3)
(defconstant bsd-sock-seqpacket 5)
(defconstant bsd-sock-flags #x30000000)            ; SOCK_NONBLOCK | SOCK_CLOEXEC
(defconstant bsd-sock-nonblock #x20000000)
(defconstant bsd-o-nonblock-nx #x800)              ; what the SDK and libnx send (Eden's NONBLOCK_NX)
(defconstant bsd-o-nonblock #x4)                   ; FreeBSD's
(defconstant bsd-sol-socket #xFFFF)
(defconstant bsd-name-bsd-s #x733A647362)          ; "bsd:s", as sm reads it
(defconstant bsd-max-fd 128)                       ; a session's descriptors (ScarletNX's BSD_MAX_FD)
(defconstant bsd-slots 256)                        ; the descriptors of all sessions
(defconstant bsd-first-port 49152)

;; a descriptor's slot: its session's object + 1 (0: free), its number, its socket
(declaim (type (simple-array (unsigned-byte 32) (256)) *bsd-owner* *bsd-fd* *bsd-type* *bsd-proto* *bsd-port*
               *bsd-peer-port* *bsd-addr4* *bsd-peer-addr4*)
         (type (simple-array (unsigned-byte 8) (256)) *bsd-domain* *bsd-nonblock* *bsd-bound* *bsd-listen*
               *bsd-peer*)
         (type (simple-array (unsigned-byte 64) (256)) *bsd-addr6-lo* *bsd-addr6-hi* *bsd-peer6-lo*
               *bsd-peer6-hi*)
         (type (simple-array (unsigned-byte 64) (1024)) *bsd-timeo*)
         (type (unsigned-byte 32) *bsd-next-port*))
(defparameter *bsd-owner* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-fd* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-type* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-proto* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-domain* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *bsd-nonblock* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *bsd-bound* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *bsd-listen* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *bsd-peer* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
;; the ports as their two bytes come in the sockaddr (network order), the IPv4 addresses as their 4 bytes,
;; little-endian, the IPv6 ones as 16 bytes in two words
(defparameter *bsd-port* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-peer-port* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-addr4* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-peer-addr4* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *bsd-addr6-lo* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *bsd-addr6-hi* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *bsd-peer6-lo* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *bsd-peer6-hi* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0))
;; each slot's SO_RCVTIMEO (sec, usec) then SO_SNDTIMEO (sec, usec)
(defparameter *bsd-timeo* (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *bsd-next-port* bsd-first-port)

;; the address that the last BSD-ADDR-IN read: its family, port, IPv4 address, IPv6 halves
(declaim (type (unsigned-byte 32) *bsd-in-family* *bsd-in-port* *bsd-in-addr4*)
         (type (unsigned-byte 64) *bsd-in-lo* *bsd-in-hi*))
(defparameter *bsd-in-family* 0)
(defparameter *bsd-in-port* 0)
(defparameter *bsd-in-addr4* 0)
(defparameter *bsd-in-lo* 0)
(defparameter *bsd-in-hi* 0)

;; bsd's part of SERVICES-RESET (hooks.lisp)
(defun bsd-reset ()
  (dotimes (i bsd-slots) (setf (aref *bsd-owner* i) 0))
  (setq *bsd-next-port* bsd-first-port)
  nil)

;; bsd's part of OBJ-FREED (hooks.lisp): a session's descriptors close with it
(defun bsd-obj-freed (o)
  (declare (type (unsigned-byte 32) o))
  (dotimes (i bsd-slots)
    (when (= (aref *bsd-owner* i) (+ o 1)) (setf (aref *bsd-owner* i) 0)))
  nil)

;;; ---- the descriptors ------------------------------------------------------------------------------

(defun bsd-slot (self fd)
  "the slot of the descriptor FD of session SELF -> its index, or BSD-SLOTS"
  (declare (type (unsigned-byte 32) self) (type (signed-byte 32) fd))
  (if (or (< fd 0) (>= fd bsd-max-fd))
      bsd-slots
      (dotimes (i bsd-slots bsd-slots)
        (when (and (= (aref *bsd-owner* i) (+ self 1)) (= (aref *bsd-fd* i) fd)) (return i)))))

(defun bsd-free-fd (self)
  "the lowest descriptor that session SELF does not use -> it, or BSD-MAX-FD"
  (declare (type (unsigned-byte 32) self))
  (dotimes (fd bsd-max-fd bsd-max-fd)
    (when (= (bsd-slot self fd) bsd-slots) (return fd))))

(defun bsd-new (self domain type proto nonblock)
  "a socket in a new slot of session SELF -> its descriptor, or -EMFILE"
  (declare (type (unsigned-byte 32) self domain type proto nonblock))
  (let ((fd (bsd-free-fd self)) (s bsd-slots))
    (declare (type (unsigned-byte 32) fd s))
    (dotimes (i bsd-slots)
      (when (and (= s bsd-slots) (= (aref *bsd-owner* i) 0)) (setq s i)))
    (if (or (= fd bsd-max-fd) (= s bsd-slots))
        (progn (ipc-say 1 "bsd: no free descriptor") (- bsd-emfile))
        (progn (setf (aref *bsd-owner* s) (+ self 1) (aref *bsd-fd* s) fd (aref *bsd-domain* s) domain
                     (aref *bsd-type* s) type (aref *bsd-proto* s) proto (aref *bsd-nonblock* s) nonblock
                     (aref *bsd-bound* s) 0 (aref *bsd-listen* s) 0 (aref *bsd-peer* s) 0
                     (aref *bsd-port* s) 0 (aref *bsd-addr4* s) 0 (aref *bsd-addr6-lo* s) 0
                     (aref *bsd-addr6-hi* s) 0)
               (dotimes (k 4) (setf (aref *bsd-timeo* (+ (* 4 s) k)) 0))
               fd))))

;; a socket command's answer: R (a count, or -errno) into RET and BSD-ERRNO -> success
(defmacro bsd-reply (r ret err)
  (let ((v (gensym "R")))
    `(let ((,v ,r))
       (declare (type (signed-byte 32) ,v))
       (setq ,ret (if (< ,v 0) -1 ,v) ,err (if (< ,v 0) (- ,v) 0))
       rc-ok)))

;; the same with a length: LEN into OUT-LEN with success, 0 with an error
(defmacro bsd-reply-len (r len ret err out-len)
  (let ((v (gensym "R")))
    `(let ((,v ,r))
       (declare (type (signed-byte 32) ,v))
       (setq ,out-len (if (< ,v 0) 0 ,len))
       (bsd-reply ,v ,ret ,err))))

;;; ---- addresses ------------------------------------------------------------------------------------

(defun bsd-addr-in (a n)
  "the guest's sockaddr at A of N bytes into *BSD-IN-...* -> 0, or -errno"
  (declare (type (unsigned-byte 64) a n))
  (setq *bsd-in-family* 0 *bsd-in-port* 0 *bsd-in-addr4* 0 *bsd-in-lo* 0 *bsd-in-hi* 0)
  (if (or (= a 0) (< n 8))
      (- bsd-einval)
      (let ((fam (wr8 (+ a 1))))
        (declare (type (unsigned-byte 32) fam))
        (when (= fam 0) (setq fam bsd-af-inet))
        (setq *bsd-in-port* (logior (wr8 (+ a 2)) (ash (wr8 (+ a 3)) 8)))
        (cond ((= fam bsd-af-inet)
               (setq *bsd-in-family* bsd-af-inet *bsd-in-addr4* (wr32 (+ a 4)))
               0)
              ((and (= fam bsd-af-inet6) (>= n 24))
               (setq *bsd-in-family* bsd-af-inet6 *bsd-in-lo* (wr64 (+ a 8)) *bsd-in-hi* (wr64 (+ a 16)))
               0)
              (t (- bsd-eafnosupport))))))

(defun bsd-in-loopback-p ()
  "the address read is loopback: 127.x.x.x or ::1"
  (if (= *bsd-in-family* bsd-af-inet)
      (= (logand *bsd-in-addr4* #xFF) 127)
      (and (= *bsd-in-lo* 0) (= *bsd-in-hi* #x0100000000000000))))

(defun bsd-in-any-p ()
  (if (= *bsd-in-family* bsd-af-inet)
      (= *bsd-in-addr4* 0)
      (and (= *bsd-in-lo* 0) (= *bsd-in-hi* 0))))

(defun bsd-addr-out (s peer dst cap)
  "slot S's address (its peer's when PEER is 1) as the guest's sockaddr, what fits of it into DST of CAP
   bytes -> the length written"
  (declare (type (unsigned-byte 32) s peer) (type (unsigned-byte 64) dst cap))
  (let* ((v6 (= (aref *bsd-domain* s) bsd-af-inet6))
         (n (if v6 28 16))
         (port (if (= peer 1) (aref *bsd-peer-port* s) (aref *bsd-port* s)))
         (a4 (if (= peer 1) (aref *bsd-peer-addr4* s) (aref *bsd-addr4* s)))
         (lo (if (= peer 1) (aref *bsd-peer6-lo* s) (aref *bsd-addr6-lo* s)))
         (hi (if (= peer 1) (aref *bsd-peer6-hi* s) (aref *bsd-addr6-hi* s))))
    (declare (type (unsigned-byte 32) n port a4) (type (unsigned-byte 64) lo hi))
    (when (< cap n) (setq n cap))
    (when (= dst 0) (setq n 0))
    (dotimes (i n)
      (ww8 (+ dst i)
           (cond ((= i 0) (if v6 28 16))
                 ((= i 1) (aref *bsd-domain* s))
                 ((< i 4) (ldb (byte 8 (* 8 (- i 2))) port))
                 (v6 (cond ((< i 8) 0)                                    ; the flow info
                           ((< i 16) (ldb (byte 8 (* 8 (- i 8))) lo))
                           ((< i 24) (ldb (byte 8 (* 8 (- i 16))) hi))
                           (t 0)))                                        ; the scope
                 ((< i 8) (ldb (byte 8 (* 8 (- i 4))) a4))
                 (t 0))))
    n))

(defun bsd-port-word (p)
  "the port P as its two bytes come in a sockaddr, read little-endian"
  (declare (type (unsigned-byte 32) p))
  (logior (ldb (byte 8 8) p) (ash (ldb (byte 8 0) p) 8)))

(defun bsd-own-port ()
  "a port of the kit's own, from 49152 -> its word"
  (let ((p *bsd-next-port*))
    (declare (type (unsigned-byte 32) p))
    (setq *bsd-next-port* (if (>= p 65535) bsd-first-port (+ p 1)))
    (bsd-port-word p)))

;;; ---- the options ----------------------------------------------------------------------------------

;; V is one of the constants KS
(defmacro bsd-one-of (v &rest ks)
  `(or ,@(mapcar (lambda (k) `(= ,v ,k)) ks)))

(defun bsd-option (level name)
  "Horizon's option NAME of LEVEL (abi/bsd_sockopt.inc): 1 one the stack sets, 2 one it accepts and
   ignores, 0 one Horizon does not have"
  (declare (type (unsigned-byte 32) level name))
  (cond ((= level bsd-sol-socket)
         (cond ((bsd-one-of name #x1 #x2 #x4 #x8 #x10 #x20 #x80 #x100 #x200 #x800 #x1001 #x1002 #x1003
                            #x1004 #x1005 #x1006 #x1007 #x1008 #x1016)
                1)
               ((bsd-one-of name #x40 #x400 #x1000 #x4000 #x8000 #x10000 #x10001) 2)
               (t 0)))
        ((= level 0) (if (bsd-one-of name 2 3 4 9 10 11 12 13) 1 0))                  ; IP
        ((= level 6) (cond ((bsd-one-of name #x1 #x2 #x100 #x200 #x400) 1)            ; TCP
                           ((bsd-one-of name #x4 #x8) 2)
                           (t 0)))
        ((= level 41) (if (bsd-one-of name 4 9 10 11 12 13 27) 1 0))                   ; IPV6
        (t 0)))

(defun bsd-set-timeout (s at a n)
  "SO_RCVTIMEO (AT 0) or SO_SNDTIMEO (AT 2) of slot S from the guest's timeval at A of N bytes -> 0, or
   -errno"
  (declare (type (unsigned-byte 32) s at) (type (unsigned-byte 64) a n))
  (let ((sec (if (and (/= a 0) (>= n 8)) (wr64 a) 0))
        (usec (if (and (/= a 0) (>= n 16)) (wr64 (+ a 8)) 0)))
    (declare (type (unsigned-byte 64) sec usec))
    (cond ((and (>= n 16) (logbitp 63 sec)) (- bsd-edom))   ; bsd.c: FreeBSD's sosetopt, a time before zero
          ((< n 16) (- bsd-einval))                         ; net.c: shorter than a timeval
          ((>= usec 1000000) (- bsd-edom))                  ; net.c: a tv_usec out of range (negative too)
          (t (setf (aref *bsd-timeo* (+ (* 4 s) at)) sec (aref *bsd-timeo* (+ (* 4 s) at 1)) usec)
             0))))

;;; ---- the commands ---------------------------------------------------------------------------------

(defun bsd-socket (self domain type proto)
  "Socket and SocketExempt -> the descriptor, or -errno"
  (declare (type (unsigned-byte 32) self) (type (signed-byte 32) domain type proto))
  (let ((ty (logand (wrap 32 type) (logxor #xFFFFFFFF bsd-sock-flags)))
        (system (= (aref *obj-name* self) bsd-name-bsd-s)))
    (declare (type (unsigned-byte 32) ty))
    (cond ((and (/= domain bsd-af-inet) (/= domain bsd-af-inet6)) (- bsd-eafnosupport))
          ;; bsd:u: no raw or seqpacket sockets, except raw ICMP (Eden)
          ((and (not system) (or (= ty bsd-sock-seqpacket) (= ty bsd-sock-raw))
                (not (and (= ty bsd-sock-raw) (= domain bsd-af-inet) (= proto 1))))
           (ipc-say 2 "bsd: Socket type " (udec ty) " refused for bsd:u")
           (- bsd-einval))
          ((or (= ty 4) (= ty bsd-sock-seqpacket)) (- bsd-esocktnosupport))
          ((or (< ty bsd-sock-stream) (> ty bsd-sock-raw)) (- bsd-einval))
          ((and (= ty bsd-sock-stream) (/= proto 0) (/= proto 6)) (- bsd-eprotonosupport))
          ((and (= ty bsd-sock-dgram) (/= proto 0) (/= proto 17)) (- bsd-eprotonosupport))
          (t (bsd-new self (wrap 32 domain) ty (wrap 32 proto)
                      (if (logbitp 29 (wrap 32 type)) 1 0))))))

(defun bsd-bind (s a n)
  "Bind of slot S to the sockaddr at A of N bytes -> 0, or -errno"
  (declare (type (unsigned-byte 32) s) (type (unsigned-byte 64) a n))
  (let ((r (bsd-addr-in a n)))
    (declare (type (signed-byte 32) r))
    (cond ((< r 0) r)
          ((/= *bsd-in-family* (aref *bsd-domain* s)) (- bsd-eafnosupport))
          ((= (aref *bsd-bound* s) 1) (- bsd-einval))
          ((not (or (bsd-in-any-p) (bsd-in-loopback-p))) (- bsd-eaddrnotavail))
          (t (setf (aref *bsd-bound* s) 1
                   (aref *bsd-port* s) (if (= *bsd-in-port* 0) (bsd-own-port) *bsd-in-port*)
                   (aref *bsd-addr4* s) *bsd-in-addr4* (aref *bsd-addr6-lo* s) *bsd-in-lo*
                   (aref *bsd-addr6-hi* s) *bsd-in-hi*)
             0))))

(defun bsd-connect (s a n)
  "Connect of slot S to the sockaddr at A of N bytes -> 0, or -errno"
  (declare (type (unsigned-byte 32) s) (type (unsigned-byte 64) a n))
  (let ((r (bsd-addr-in a n)))
    (declare (type (signed-byte 32) r))
    (cond ((< r 0) r)
          ((/= *bsd-in-family* (aref *bsd-domain* s)) (- bsd-eafnosupport))
          ((not (bsd-in-loopback-p)) (- bsd-enetunreach))     ; offline: only loopback is reachable
          ((/= (aref *bsd-type* s) bsd-sock-dgram) (- bsd-econnrefused))
          (t (when (= (aref *bsd-bound* s) 0)
               (setf (aref *bsd-bound* s) 1 (aref *bsd-port* s) (bsd-own-port)))
             (setf (aref *bsd-peer* s) 1 (aref *bsd-peer-port* s) *bsd-in-port*
                   (aref *bsd-peer-addr4* s) *bsd-in-addr4* (aref *bsd-peer6-lo* s) *bsd-in-lo*
                   (aref *bsd-peer6-hi* s) *bsd-in-hi*)
             0))))

(defun bsd-send (s size a n)
  "Send (A 0), SendTo or Write of SIZE bytes on slot S -> the count, or -errno"
  (declare (type (unsigned-byte 32) s) (type (unsigned-byte 64) size a n))
  (cond ((/= (aref *bsd-type* s) bsd-sock-dgram)
         (if (= (aref *bsd-peer* s) 0) (- bsd-enotconn) (- bsd-econnrefused)))
        ((/= a 0)
         (let ((r (bsd-addr-in a n)))
           (declare (type (signed-byte 32) r))
           (cond ((< r 0) r)
                 ((bsd-in-loopback-p) (min size #x7FFFFFFF))
                 (t (- bsd-enetunreach)))))
        ((= (aref *bsd-peer* s) 0) (- bsd-edestaddrreq))
        (t (min size #x7FFFFFFF))))

(defun bsd-recv (s)
  "Recv, RecvFrom or Read on slot S: nothing comes -> -errno"
  (declare (type (unsigned-byte 32) s))
  (if (and (= (aref *bsd-type* s) bsd-sock-stream) (= (aref *bsd-peer* s) 0))
      (- bsd-enotconn)
      (- bsd-eagain)))

(defun bsd-set-option (s level name a n)
  "SetSockOpt of slot S -> 0, or -errno"
  (declare (type (unsigned-byte 32) s level name) (type (unsigned-byte 64) a n))
  (let ((k (bsd-option level name)))
    (declare (type (unsigned-byte 32) k))
    (cond ((= k 0)
           (when (ipc-say-once (logior #xB5D00000 (logand name #xFFFF)))
             (ipc-say 1 "bsd: SetSockOpt of an option Horizon does not have, level 0x" (hex level 8) " name 0x"
                      (hex name 8) ": not set, and the program is told it is"))
           0)
          ((= k 2) 0)
          ((and (= level bsd-sol-socket) (= name #x1006)) (bsd-set-timeout s 0 a n))
          ((and (= level bsd-sol-socket) (= name #x1005)) (bsd-set-timeout s 2 a n))
          ((< n 4) (- bsd-einval))
          (t 0))))

(defun bsd-get-option (s level name dst cap)
  "GetSockOpt of slot S into DST of CAP bytes -> the length, or -errno"
  (declare (type (unsigned-byte 32) s level name) (type (unsigned-byte 64) dst cap))
  (let ((k (bsd-option level name)) (len 4) (v 0))
    (declare (type (unsigned-byte 32) k len) (type (unsigned-byte 64) v))
    (if (= k 0)
        (- bsd-enoprotoopt)
        (progn
          (when (= level bsd-sol-socket)
            (cond ((or (= name #x1006) (= name #x1005)) (setq len 16))
                  ((= name #x1008) (setq v (aref *bsd-type* s)))
                  ((= name #x1016) (setq v (aref *bsd-proto* s)))
                  ((= name #x2) (setq v (aref *bsd-listen* s)))))
          (when (/= dst 0)
            (dotimes (i (min len cap))
              (ww8 (+ dst i)
                   (if (= len 16)
                       (ldb (byte 8 (* 8 (mod i 8)))
                            (aref *bsd-timeo* (+ (* 4 s) (if (= name #x1006) 0 2) (floor i 8))))
                       (ldb (byte 8 (* 8 i)) v)))))
          len))))

(defun bsd-fcntl (s cmd arg)
  "Fcntl of slot S -> its value, or -errno"
  (declare (type (unsigned-byte 32) s) (type (signed-byte 32) cmd arg))
  (cond ((= cmd 3) (if (= (aref *bsd-nonblock* s) 1) bsd-o-nonblock-nx 0))                     ; F_GETFL
        ((= cmd 4) (setf (aref *bsd-nonblock* s)                                                ; F_SETFL
                         (if (/= (logand (wrap 32 arg) (logior bsd-o-nonblock-nx bsd-o-nonblock)) 0) 1 0))
         0)
        ((or (= cmd 1) (= cmd 2)) 0)                                                           ; F_GETFD, F_SETFD
        (t (- bsd-einval))))

;; the slot of descriptor FD into S, else -EBADF in the reply
(defmacro bsd-with ((s fd) ret err &body body)
  `(let ((,s (bsd-slot self ,fd)))
     (declare (type (unsigned-byte 32) ,s))
     (if (= ,s bsd-slots) (bsd-reply (- bsd-ebadf) ,ret ,err) (progn ,@body))))

(defmacro bsd-with-len ((s fd) ret err out-len &body body)
  `(let ((,s (bsd-slot self ,fd)))
     (declare (type (unsigned-byte 32) ,s))
     (if (= ,s bsd-slots) (bsd-reply-len (- bsd-ebadf) 0 ,ret ,err ,out-len) (progn ,@body))))

(defservice bsdu "nn::socket::sf::IClient"
  (register-client (setq bsd-errno 0) rc-ok)
  (register-client-shared (setq bsd-errno 0) rc-ok)
  (register-client-ounce (setq bsd-errno 0) rc-ok)
  (socket (bsd-reply (bsd-socket self domain type protocol) ret bsd-errno))
  (socket-exempt (bsd-reply (bsd-socket self domain type protocol) ret bsd-errno))
  (open (bsd-reply (- bsd-enoent) ret bsd-errno))                          ; no devices
  (recv (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-recv s) ret bsd-errno)))
  (recv-from (bsd-with-len (s fd) ret bsd-errno addrlen (bsd-reply-len (bsd-recv s) 0 ret bsd-errno addrlen)))
  (send (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-send s message-size 0 0) ret bsd-errno)))
  (send-to (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-send s message-size addr addr-size) ret bsd-errno)))
  (accept (bsd-with-len (s fd) ret bsd-errno addrlen
            (bsd-reply-len (if (= (aref *bsd-listen* s) 0) (- bsd-einval) (- bsd-eagain)) 0 ret bsd-errno addrlen)))
  (bind (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-bind s addr addr-size) ret bsd-errno)))
  (connect (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-connect s addr addr-size) ret bsd-errno)))
  (get-peer-name
   (bsd-with-len (s fd) ret bsd-errno addrlen
     (if (= (aref *bsd-peer* s) 0)
         (bsd-reply-len (- bsd-enotconn) 0 ret bsd-errno addrlen)
         (bsd-reply-len 0 (bsd-addr-out s 1 addr addr-size) ret bsd-errno addrlen))))
  (get-sock-name
   (bsd-with-len (s fd) ret bsd-errno addrlen (bsd-reply-len 0 (bsd-addr-out s 0 addr addr-size) ret bsd-errno addrlen)))
  (get-sock-opt
   (bsd-with-len (s fd) ret bsd-errno option-len
     (let ((r (bsd-get-option s (wrap 32 level) (wrap 32 option-name) option-value option-value-size)))
       (declare (type (signed-byte 32) r))
       (bsd-reply-len (if (< r 0) r 0) (if (< r 0) 0 r) ret bsd-errno option-len))))
  (listen
   (bsd-with (s fd) ret bsd-errno
     (if (/= (aref *bsd-type* s) bsd-sock-stream)
         (bsd-reply (- bsd-eopnotsupp) ret bsd-errno)
         (progn (when (= (aref *bsd-bound* s) 0)
                  (setf (aref *bsd-bound* s) 1 (aref *bsd-port* s) (bsd-own-port)))
                (setf (aref *bsd-listen* s) 1)
                (bsd-reply 0 ret bsd-errno)))))
  (fcntl (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-fcntl s cmd arg) ret bsd-errno)))
  (set-sock-opt
   (bsd-with (s fd) ret bsd-errno
     (bsd-reply (bsd-set-option s (wrap 32 level) (wrap 32 option-name) option-value option-value-size)
                ret bsd-errno)))
  (shutdown
   (bsd-with (s fd) ret bsd-errno (bsd-reply (if (= (aref *bsd-peer* s) 0) (- bsd-enotconn) 0) ret bsd-errno)))
  (shutdown-all-sockets (bsd-reply 0 ret bsd-errno))
  (write (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-send s message-size 0 0) ret bsd-errno)))
  (read (bsd-with (s fd) ret bsd-errno (bsd-reply (bsd-recv s) ret bsd-errno)))
  (close (bsd-with (s fd) ret bsd-errno (setf (aref *bsd-owner* s) 0) (bsd-reply 0 ret bsd-errno)))
  ;; bsd:s only (Eden)
  (duplicate-socket
   (if (/= (aref *obj-name* self) bsd-name-bsd-s)
       (bsd-reply (- bsd-einval) ret bsd-errno)
       (bsd-with (s fd) ret bsd-errno
         (let ((d (bsd-new self (aref *bsd-domain* s) (aref *bsd-type* s) (aref *bsd-proto* s)
                           (aref *bsd-nonblock* s))))
           (declare (type (signed-byte 32) d))
           (bsd-reply d ret bsd-errno))))))

(defun bsd-unknown (o)
  "a command bsd does not have: -1 and EOPNOTSUPP, in the result a socket command starts with"
  (declare (type (unsigned-byte 32) o))
  (when (ipc-say-once (logior (ash (+ (aref *obj-iface* o) 1) 16) (logand *rq-cmd* #xFFFF)))
    (ipc-say 1 "bsd: [not implemented] cmd " (udec *rq-cmd*) " -> EOPNOTSUPP"))
  (out-put 0 4 #xFFFFFFFF)
  (out-put 4 4 bsd-eopnotsupp)
  (setq *rp-size* 8)
  rc-ok)

(defipc-fallback "bsd_unknown" bsd-unknown)
