;;;; net.lisp - the network as an offline console has it: flight mode, signed out of PSN; its own loopback.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VITAHEADERS psp2/net/net.h, netctl.h, http.h, psp2/np/*.h; SCARLETNX
;;;; src/vita/hle/net.c] What works without a network works: each library's
;;;; Init and Term, its callbacks registered and checked, byte order and
;;;; address text, the account's NP ID (signed out) and NP IDs compared, and
;;;; the console's own sockets: a datagram sent to the console itself
;;;; (127.0.0.0/8, or 0.0.0.0) reaches the socket bound to its port, as a game
;;;; that hosts its own session needs; another address cannot be reached. The
;;;; state queries and the callbacks say there is no network (SceNetCtl
;;;; disconnected in flight mode, NP signed out). Every other function of the
;;;; network's libraries fails with its library's error: SceNet ENETDOWN
;;;; (#x80410132), SceNetCtl NOT_CONNECTED (#x80412108), SceHttp NETWORK
;;;; (#x80431063), SceSsl INTERNAL (#x80435026), NP INVALID_STATE
;;;; (#x80550506). A game that took 0 for success would wait for a server
;;;; that never answers; with the error it takes its offline path.
;;;;
;;;; Sockets: 32, by ID 1 to 32. A datagram socket holds 8 datagrams unread
;;;; (more are dropped, as UDP drops them), each at most 4 KiB here (a larger
;;;; one is refused: EMSGSIZE). A blocking receive waits until one comes (the
;;;; thread blocks; a send wakes it); a stream finds no one to connect to,
;;;; and an accept waits for ever. A SceNetSockaddrIn (16 bytes): the length,
;;;; the family, the port (network order), the address (network order), the
;;;; P2P virtual port (network order). sceNet's errors are #x80410100 + errno,
;;;; and the thread's errno is kept where sceNetErrnoLoc says.

(in-package :sys.vita)

(defconstant +net-ebadf+ #x80410109)
(defconstant +net-einval+ #x80410116)
(defconstant +net-emfile+ #x80410118)
(defconstant +net-ewouldblock+ #x80410123)
(defconstant +net-enotsock+ #x80410126)
(defconstant +net-emsgsize+ #x80410128)
(defconstant +net-eaddrinuse+ #x80410130)
(defconstant +net-enetdown+ #x80410132)
(defconstant +net-enetunreach+ #x80410133)
(defconstant +net-enotconn+ #x80410139)
(defconstant +net-econnrefused+ #x8041013D)
(defconstant +netctl-not-connected+ #x80412108)
(defconstant +http-err-network+ #x80431063)
(defconstant +ssl-err-internal+ #x80435026)
(defconstant +np-err-state+ #x80550506)

(defconstant +net-errno-base+ (+ +kdata-base+ #x400000))   ; each thread's sceNet errno, a word
(defconstant +net-queue-base+ (+ +kdata-base+ #x300000))   ; the datagrams: 8 of 4 KiB a socket
(defconstant +w-net+ 12)                                    ; a receive waits for its socket's datagram
(defconstant +w-epoll+ 13)                                  ; an epoll wait waits for any datagram

(defconstant +max-sockets+ 32)
(defmacro define-socket-table (&rest names)
  `(progn (declaim (type (simple-array u32 (32)) ,@names))
          ,@(mapcar (lambda (n) `(defparameter ,n (make-array 32 :element-type 'u32 :initial-element 0))) names)))
;; used, type (1 stream, 2 datagram, 6 P2P), non-blocking, bound, its port and virtual port, connected and the
;; peer's address, port and virtual port; the queue's first datagram and count
(define-socket-table *sk-used* *sk-type* *sk-nbio* *sk-bound* *sk-port* *sk-vport* *sk-conn* *sk-paddr* *sk-pport*
  *sk-pvport* *sk-head* *sk-count*)
(declaim (type (simple-array u32 (256)) *dg-size* *dg-addr* *dg-port* *dg-vport*) (type u32 *net-next-port*))
(defparameter *dg-size* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *dg-addr* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *dg-port* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *dg-vport* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *net-next-port* 0)

(defun net-fail (e)
  "the error E, kept as the thread's errno too"
  (declare (type u32 e))
  (mem-write 32 (+ +net-errno-base+ (* 4 *cur-thread*)) (logand e #xFF) :le)
  e)

(defun sock-of (id) (declare (type u32 id)) (if (and (>= id 1) (<= id 32) (= (aref *sk-used* (- id 1)) 1)) (- id 1) 32))
(defun local-addr-p (a) (declare (type u32 a)) (or (= a 0) (= (ash a -24) 127)))
(defun sa-addr (at) (declare (type u32 at)) (mem-read 32 (+ at 4) :be))
(defun sa-port (at) (declare (type u32 at)) (mem-read 16 (+ at 2) :be))
(defun sa-vport (at) (declare (type u32 at)) (mem-read 16 (+ at 8) :be))
(defun sa-write (at len-at addr port vport)
  (declare (type u32 at len-at addr port vport))
  (unless (= at 0)
    (guest-zero at 16)
    (mem-write 8 at 16)
    (mem-write 8 (+ at 1) 2)
    (mem-write 16 (+ at 2) port :be)
    (mem-write 32 (+ at 4) addr :be)
    (mem-write 16 (+ at 8) vport :be)
    (unless (= len-at 0) (mem-write 32 len-at 16 :le)))
  nil)

(defun bind-any (s)
  (declare (type u32 s))
  (when (= (aref *sk-bound* s) 0)
    (setf (aref *sk-port* s) (+ 49152 (mod *net-next-port* 16000)) (aref *sk-bound* s) 1)
    (setq *net-next-port* (+ *net-next-port* 1)))
  nil)

(defun bound-at (s port vport)
  "the datagram socket like S bound at PORT (and VPORT for P2P), or 32"
  (declare (type u32 s port vport))
  (let ((r 32) (p2p (= (aref *sk-type* s) 6)))
    (declare (type u32 r))
    (dotimes (i 32)
      (when (and (= r 32) (= (aref *sk-used* i) 1) (= (aref *sk-bound* i) 1) (/= (aref *sk-type* i) 1)
                 (eq p2p (= (aref *sk-type* i) 6)) (= (aref *sk-port* i) port)
                 (or (not p2p) (= (aref *sk-vport* i) vport)))
        (setq r i)))
    r))

(defvhle "sceNetInit" () 0)
(defvhle "sceNetTerm" () 0)
(defvhle "sceNetHtonl" (v) (logior (ash (ldb (byte 8 0) v) 24) (ash (ldb (byte 8 8) v) 16) (ash (ldb (byte 8 16) v) 8) (ldb (byte 8 24) v)))
(defvhle "sceNetNtohl" (v) (logior (ash (ldb (byte 8 0) v) 24) (ash (ldb (byte 8 8) v) 16) (ash (ldb (byte 8 16) v) 8) (ldb (byte 8 24) v)))
(defvhle "sceNetHtons" (v) (logior (ash (ldb (byte 8 0) v) 8) (ldb (byte 8 8) v)))
(defvhle "sceNetNtohs" (v) (logior (ash (ldb (byte 8 0) v) 8) (ldb (byte 8 8) v)))
(defvhle "sceNetErrnoLoc" () (+ +net-errno-base+ (* 4 *cur-thread*)))

;; sceNetInetPton(af, src, dst): an IPv4 dotted quad (AF_INET 2) -> 1, 0 when it is not one
(defvhle "sceNetInetPton" (af src dst)
  (if (or (/= af 2) (= src 0) (= dst 0))
      (net-fail +net-einval+)
      (let ((v 0) (part 0) (parts 0) (digits 0) (ok 1) (i 0))
        (declare (type u32 v part parts digits ok i))
        (loop (let ((c (mem-read 8 (+ src i))))
                (cond ((and (>= c 48) (<= c 57) (< digits 3))
                       (setq part (+ (* part 10) (- c 48)) digits (+ digits 1)))
                      ((and (or (= c 46) (= c 0)) (> digits 0) (<= part 255) (< parts 4))
                       (setq v (logior (ash v 8) part) parts (+ parts 1) part 0 digits 0))
                      (t (setq ok 0)))
                (when (or (= c 0) (= ok 0)) (return))
                (setq i (+ i 1))))
        (if (and (= ok 1) (= parts 4)) (progn (mem-write 32 dst v :be) 1) 0))))

;; sceNetInetNtop(af, src, dst, size): the dotted quad -> DST, or 0 (ENOSPC) when it does not fit
(defvhle "sceNetInetNtop" (af src dst size)
  (if (or (/= af 2) (= src 0) (= dst 0))
      (progn (net-fail +net-einval+) 0)
      (let* ((top *stage-top*) (b (stage-alloc 16)) (n 0))
        (declare (type u32 n))
        (dotimes (k 4)
          (unless (= k 0) (mem-write 8 (+ b n) 46) (setq n (+ n 1)))
          (setq n (+ n (put-udec (+ b n) (mem-read 8 (+ src k))))))
        (mem-write 8 (+ b n) 0)
        (let ((r (if (> (+ n 1) size) (progn (net-fail #x8041011C) 0) (progn (guest-move dst b (+ n 1)) dst))))
          (setq *stage-top* top)
          r))))

;;; ---- sockets -------------------------------------------------------------------------------------

(defvhle "sceNetSocket" (name domain type)
  (let ((s 32))
    (declare (type u32 s))
    (dotimes (i 32) (when (and (= s 32) (= (aref *sk-used* i) 0)) (setq s i)))
    (if (= s 32)
        (net-fail +net-emfile+)
        (progn (setf (aref *sk-used* s) 1 (aref *sk-type* s) type (aref *sk-nbio* s) 0 (aref *sk-bound* s) 0
                     (aref *sk-port* s) 0 (aref *sk-vport* s) 0 (aref *sk-conn* s) 0 (aref *sk-head* s) 0
                     (aref *sk-count* s) 0)
               (+ s 1)))))

(defvhle "sceNetSocketClose" (id)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (progn (setf (aref *sk-used* s) 0) (thread-wake +w-net+ id) 0))))
(defvhle "sceNetSocketAbort" (id)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (progn (thread-wake +w-net+ id) 0))))

(defvhle "sceNetBind" (id at len)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((or (= at 0) (< len 16)) (net-fail +net-einval+))
          ((not (local-addr-p (sa-addr at))) (net-fail +net-einval+))
          ((and (/= (sa-port at) 0) (/= (aref *sk-type* s) 1) (/= (bound-at s (sa-port at) (sa-vport at)) 32))
           (net-fail +net-eaddrinuse+))
          (t (if (= (sa-port at) 0)
                 (progn (setf (aref *sk-bound* s) 0) (bind-any s))
                 (setf (aref *sk-port* s) (sa-port at) (aref *sk-bound* s) 1))
             (setf (aref *sk-vport* s) (sa-vport at))
             0))))

(defvhle "sceNetGetsockname" (id at len-at)
  (let ((s (sock-of id)))
    (if (= s 32) (net-fail +net-ebadf+) (progn (sa-write at len-at 0 (aref *sk-port* s) (aref *sk-vport* s)) 0))))

;; SOL_SOCKET #xFFFF: SO_NBIO #x1100 kept; SO_TYPE #x1008, SO_ERROR #x1007 (none) read
(defvhle "sceNetSetsockopt" (id level option value)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          (t (when (and (= level #xFFFF) (= option #x1100) (/= value 0))
               (setf (aref *sk-nbio* s) (if (= (mem-read 32 value :le) 0) 0 1)))
             0))))
(defvhle "sceNetGetsockopt" (id level option value len)
  (let ((s (sock-of id)))
    (if (= s 32)
        (net-fail +net-ebadf+)
        (progn
          (unless (= value 0)
            (mem-write 32 value (cond ((/= level #xFFFF) 0) ((= option #x1008) (aref *sk-type* s))
                                      ((= option #x1100) (aref *sk-nbio* s)) (t 0)) :le))
          (unless (= len 0) (mem-write 32 len 4 :le))
          0))))

(defun send-to (s data size addr port vport)
  "a datagram of SIZE bytes at DATA from socket S to ADDR:PORT -> SIZE, or an error"
  (declare (type u32 s data size addr port vport))
  (cond ((= (aref *sk-type* s) 1) (net-fail +net-enotconn+))
        ((not (local-addr-p addr)) (net-fail +net-enetunreach+))
        ((> size 4096) (net-fail +net-emsgsize+))
        (t (bind-any s)
           (let ((to (bound-at s port vport)))
             (when (and (< to 32) (< (aref *sk-count* to) 8))
               (let ((k (+ (* to 8) (mod (+ (aref *sk-head* to) (aref *sk-count* to)) 8))))
                 (guest-move (+ +net-queue-base+ (* k 4096)) data size)
                 (setf (aref *dg-size* k) size (aref *dg-addr* k) #x7F000001 (aref *dg-port* k) (aref *sk-port* s)
                       (aref *dg-vport* k) (aref *sk-vport* s) (aref *sk-count* to) (+ (aref *sk-count* to) 1))
                 (thread-wake +w-net+ (+ to 1))
                 (thread-wake +w-epoll+ 0))))
           size)))

(defvhle "sceNetSendto" (id data size flags at)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((= at 0) (if (= (aref *sk-conn* s) 0) (net-fail +net-enotconn+)
                        (send-to s data size (aref *sk-paddr* s) (aref *sk-pport* s) (aref *sk-pvport* s))))
          (t (send-to s data size (sa-addr at) (sa-port at) (sa-vport at))))))
(defvhle "sceNetSend" (id data size)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((= (aref *sk-conn* s) 0) (net-fail +net-enotconn+))
          (t (send-to s data size (aref *sk-paddr* s) (aref *sk-pport* s) (aref *sk-pvport* s))))))

(defun receive (id data size flags at len-at)
  "the next datagram into DATA (SIZE bytes, the rest dropped), its sender at AT; none yet: EWOULDBLOCK for
   a non-blocking socket or call (MSG_DONTWAIT #x80), else the thread waits for one"
  (declare (type u32 id data size flags at len-at))
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((and (= (aref *sk-type* s) 1) (= (aref *sk-conn* s) 0)) (net-fail +net-enotconn+))
          ((= (aref *sk-count* s) 0)
           (if (or (= (aref *sk-nbio* s) 1) (logbitp 7 flags) (= (thread-block +w-net+ id 0) 0))
               (net-fail +net-ewouldblock+)
               0))
          (t (let* ((k (+ (* s 8) (aref *sk-head* s))) (n (min size (aref *dg-size* k))))
               (guest-move data (+ +net-queue-base+ (* k 4096)) n)
               (sa-write at len-at (aref *dg-addr* k) (aref *dg-port* k) (aref *dg-vport* k))
               (setf (aref *sk-head* s) (mod (+ (aref *sk-head* s) 1) 8) (aref *sk-count* s) (- (aref *sk-count* s) 1))
               n)))))
(defvhle "sceNetRecvfrom" (id data size flags at len-at) (receive id data size flags at len-at))
(defvhle "sceNetRecv" (id data size flags) (receive id data size flags 0 0))

(defvhle "sceNetConnect" (id at)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((= at 0) (net-fail +net-einval+))
          ((not (local-addr-p (sa-addr at))) (net-fail +net-enetunreach+))
          ((= (aref *sk-type* s) 1) (net-fail +net-econnrefused+))
          (t (bind-any s)
             (setf (aref *sk-conn* s) 1 (aref *sk-paddr* s) (sa-addr at) (aref *sk-pport* s) (sa-port at)
                   (aref *sk-pvport* s) (sa-vport at))
             0))))
(defvhle "sceNetListen" (id)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (progn (bind-any s) 0))))
;; no one connects: a non-blocking accept says so, a blocking one waits for ever (until the socket closes)
(defvhle "sceNetAccept" (id)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((or (= (aref *sk-nbio* s) 1) (= (thread-block +w-net+ id 0) 0)) (net-fail +net-ewouldblock+))
          (t 0))))

;;; ---- epoll: 8, by ID; 32 watches each (a socket's ID, its events, its two data words) -------------------

(declaim (type (simple-array u32 (8)) *ep-used*) (type (simple-array u32 (256)) *ep-sock* *ep-events* *ep-d0* *ep-d1*))
(defparameter *ep-used* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *ep-sock* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *ep-events* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *ep-d0* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *ep-d1* (make-array 256 :element-type 'u32 :initial-element 0))
(defun ep-of (id) (declare (type u32 id)) (if (and (>= id 1) (<= id 8) (= (aref *ep-used* (- id 1)) 1)) (- id 1) 8))

(defvhle "sceNetEpollCreate" ()
  (let ((e 8))
    (declare (type u32 e))
    (dotimes (i 8) (when (and (= e 8) (= (aref *ep-used* i) 0)) (setq e i)))
    (if (= e 8)
        (net-fail +net-emfile+)
        (progn (setf (aref *ep-used* e) 1) (dotimes (w 32) (setf (aref *ep-sock* (+ (* e 32) w)) 0)) (+ e 1)))))
(defvhle "sceNetEpollDestroy" (id)
  (let ((e (ep-of id))) (if (= e 8) (net-fail +net-ebadf+) (progn (setf (aref *ep-used* e) 0) 0))))
(defvhle "sceNetEpollAbort" (id) (let ((e (ep-of id))) (if (= e 8) (net-fail +net-ebadf+) (progn (thread-wake +w-epoll+ 0) 0))))
;; sceNetEpollControl(id, op (1 add, 2 modify, 3 delete), socket, SceNetEpollEvent*: events at 0, data at #x18)
(defvhle "sceNetEpollControl" (id op sock event)
  (let ((e (ep-of id)) (w 32) (free 32))
    (declare (type u32 w free))
    (cond ((= e 8) (net-fail +net-ebadf+))
          ((= (sock-of sock) 32) (net-fail +net-enotsock+))
          (t (dotimes (i 32)
               (let ((s (aref *ep-sock* (+ (* e 32) i))))
                 (when (and (= w 32) (= s sock)) (setq w i))
                 (when (and (= free 32) (= s 0)) (setq free i))))
             (cond ((= op 3) (unless (= w 32) (setf (aref *ep-sock* (+ (* e 32) w)) 0)) 0)
                   ((or (and (= op 2) (= w 32)) (and (= op 1) (= w 32) (= free 32)) (< op 1) (> op 3))
                    (net-fail +net-einval+))
                   (t (let ((k (+ (* e 32) (if (= w 32) free w))))
                        (setf (aref *ep-sock* k) sock
                              (aref *ep-events* k) (if (= event 0) 0 (mem-read 32 event :le))
                              (aref *ep-d0* k) (if (= event 0) 0 (mem-read 32 (+ event #x18) :le))
                              (aref *ep-d1* k) (if (= event 0) 0 (mem-read 32 (+ event #x1C) :le)))
                        0)))))))
;; sceNetEpollWait(id, events, count, timeout): the watched sockets with a datagram to read (IN 1) or room to
;; send (OUT 2: a datagram socket, always); none: the thread waits TIMEOUT microseconds (for ever when it is
;; negative) for a datagram, then looks again
(defvhle "sceNetEpollWait" (id events count timeout)
  (let ((e (ep-of id)) (ready 0))
    (declare (type u32 ready))
    (if (= e 8)
        (net-fail +net-ebadf+)
        (progn
          (dotimes (i 32)
            (let* ((k (+ (* e 32) i)) (s (sock-of (aref *ep-sock* k))))
              (when (and (< s 32) (< ready (min count 32)))
                (let ((got (logior (if (and (logbitp 0 (aref *ep-events* k)) (> (aref *sk-count* s) 0)) 1 0)
                                   (if (and (logbitp 1 (aref *ep-events* k)) (/= (aref *sk-type* s) 1)) 2 0))))
                  (when (/= got 0)
                    (let ((to (+ events (* ready #x20))))
                      (guest-zero to #x20)
                      (mem-write 32 to got :le)
                      (mem-write 32 (+ to #x18) (aref *ep-d0* k) :le)
                      (mem-write 32 (+ to #x1C) (aref *ep-d1* k) :le)
                      (setq ready (+ ready 1))))))))
          (cond ((or (> ready 0) (= timeout 0) (= (thread-timed-out-p) 1)) ready)
                ((= (thread-block +w-epoll+ 0 (if (logbitp 31 timeout) 0 timeout)) 1) 0)
                (t 0))))))

;; the resolver: a name never resolves (no network)
(declaim (type u32 *resolvers*))
(defparameter *resolvers* 0)
(defvhle "sceNetResolverCreate" () (setq *resolvers* (+ *resolvers* 1)) *resolvers*)
(defvhle "sceNetResolverDestroy" () 0)
(defvhle "sceNetResolverStartNtoa" () (net-fail +net-enetdown+))
(defvhle "sceNetResolverGetError" (rid out) (unless (= out 0) (mem-write 32 out +net-enetdown+ :le)) 0)

;;; ---- SceNetCtl: disconnected, in flight mode --------------------------------------------------------

(declaim (type (simple-array u32 (8)) *netctl-cb* *netctl-arg*) (type u32 *netctl-told*))
(defparameter *netctl-cb* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *netctl-arg* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *netctl-told* 0)

(defvhle "sceNetCtlInit" () 0)
(defvhle "sceNetCtlTerm" () 0)
(defvhle "sceNetCtlInetGetState" (out) (unless (= out 0) (mem-write 32 out 0 :le)) 0)    ; DISCONNECTED
(defvhle "sceNetCtlInetGetResult" (event out)
  (if (= out 0) #x80412107 (progn (mem-write 32 out #x80412112 :le) 0)))                 ; FLIGHT_MODE_ENABLED
(defvhle "sceNetCtlInetGetInfo" () +netctl-not-connected+)
(defvhle "sceNetCtlGetNatInfo" () +netctl-not-connected+)
(defvhle "sceNetCtlInetRegisterCallback" (cb arg out)
  (if (or (= cb 0) (= out 0))
      #x80412107                                                                         ; INVALID_ADDR
      (let ((k 8))
        (declare (type u32 k))
        (dotimes (i 8) (when (and (= k 8) (= (aref *netctl-cb* i) 0)) (setq k i)))
        (if (= k 8)
            #x80412103                                                                   ; CALLBACK_MAX
            (progn (setf (aref *netctl-cb* k) cb (aref *netctl-arg* k) arg) (mem-write 32 out k :le) 0)))))
(defvhle "sceNetCtlInetUnregisterCallback" (k) (when (< k 8) (setf (aref *netctl-cb* k) 0)) 0)

(defun netctl-next (ret from)
  "tell the next callback from FROM that the network is disconnected (callback(1, argument)), its
   return the continuation's; with none left, 0 for the caller. FROM 8 and above: none (NP's)"
  (declare (type u32 ret from))
  (let ((k 8))
    (declare (type u32 k))
    (loop for i from from below 8 do (when (and (= k 8) (/= (aref *netctl-cb* i) 0)) (setq k i)))
    (when (< k 8)
      (hle-tail-call (aref *netctl-cb* k) ret +cont-netctl+ (+ k 1) 0 1 (aref *netctl-arg* k) 0 0))
    0))
;; the state changed once, from none to disconnected: the first check tells the callbacks then registered
(defvhle "sceNetCtlCheckCallback" ()
  (if (= *netctl-told* 1) 0 (progn (setq *netctl-told* 1) (netctl-next (gr 14) 0))))

;;; ---- SceHttp, SceSsl: no network ---------------------------------------------------------------------

(defmacro defvhle-answer (value &rest names)
  `(progn ,@(mapcar (lambda (n) `(defvhle ,n () ,value)) names)))

(defvhle-answer 0 "sceHttpInit" "sceHttpTerm" "sceSslInit" "sceSslTerm")
(defvhle-answer +http-err-network+
  "sceHttpCreateTemplate" "sceHttpDeleteTemplate" "sceHttpCreateConnection" "sceHttpDeleteConnection"
  "sceHttpCreateRequest" "sceHttpDeleteRequest" "sceHttpAbortRequest" "sceHttpSendRequest" "sceHttpReadData"
  "sceHttpAddRequestHeader" "sceHttpGetStatusCode" "sceHttpGetAllResponseHeaders" "sceHttpParseResponseHeader"
  "sceHttpGetResponseContentLength" "sceHttpSetConnectTimeOut" "sceHttpSetSendTimeOut" "sceHttpSetRecvTimeOut"
  "sceHttpSetRedirectCallback" "sceHttpSetAuthInfoCallback" "sceHttpSetCookieEnabled" "sceHttpUriBuild"
  "sceHttpsLoadCert" "sceHttpsSetSslCallback" "sceHttpsGetSslError")

;;; ---- NP: signed out ------------------------------------------------------------------------------------

(declaim (type u32 *np-cb* *np-arg*))
(defparameter *np-cb* 0)
(defparameter *np-arg* 0)

(defvhle-answer 0 "sceNpInit" "sceNpTerm" "sceNpAuthInit" "sceNpAuthTerm" "sceNpSetPlatformType"
  "sceNpSignalingInit" "sceNpSignalingTerm" "sceNpCommerce2Init" "sceNpCommerce2Term" "sceNpWordFilterInit"
  "sceNpWordFilterTerm" "sceNpLookupInit" "sceNpLookupTerm" "sceNpBasicInit" "sceNpBasicTerm"
  "sceNpBasicCheckCallback" "sceNpMessageInit" "sceNpMessageTerm" "sceNpActivityInit" "sceNpActivityTerm")
;; SCE_NP_SERVICE_STATE_SIGNED_OUT 1
(defvhle "sceNpGetServiceState" (out) (unless (= out 0) (mem-write 32 out 1 :le)) 0)
(defvhle "sceNpRegisterServiceStateCallback" (cb arg) (setq *np-cb* cb *np-arg* arg) 0)
(defvhle "sceNpUnregisterServiceStateCallback" () (setq *np-cb* 0) 0)
;; each check tells the callback the state: callback(SIGNED_OUT, 0, argument); the check returns 0
(defvhle "sceNpCheckCallback" ()
  (unless (= *np-cb* 0) (hle-tail-call *np-cb* (gr 14) +cont-netctl+ 8 0 1 0 *np-arg* 0))
  0)
;; SceNpId (#x24 bytes): the online ID (16 characters, a NUL, 3 bytes), 4 bytes, the platform ("psp2" at
;; #x18), valid (a byte at #x1C): the account's, named as the system names the user (sys.lisp: "xspe")
(defvhle "sceNpManagerGetNpId" (out)
  (if (= out 0)
      +np-err-state+
      (progn (guest-zero out #x24) (put-literal out "xspe") (put-literal (+ out #x18) "psp2") (mem-write 8 (+ out #x1C) 1) 0)))
;; sceNpCmpNpId(a, b): 0 for the same online ID, 4 bytes after it and platform (unless neither names one);
;; else SCE_NP_UTIL_ERROR_NOT_MATCH #x80550609; a null one INVALID_ARGUMENT #x80550601
(defvhle "sceNpCmpNpId" (a b)
  (cond ((or (= a 0) (= b 0)) #x80550601)
        ((or (/= (str-cmp a b 16 0) 0) (/= (mem-read 32 (+ a #x14) :le) (mem-read 32 (+ b #x14) :le))) #x80550609)
        ((and (or (/= (mem-read 8 (+ a #x18)) 0) (/= (mem-read 8 (+ b #x18)) 0))
              (/= (mem-read 32 (+ a #x18) :le) (mem-read 32 (+ b #x18) :le)))
         #x80550609)
        (t 0)))

(defvhle-answer +np-err-state+
  "sceNpManagerGetAccountRegion" "sceNpManagerGetChatRestrictionFlag" "sceNpManagerGetContentRatingFlag"
  "sceNpAuthCreateStartRequest" "sceNpAuthGetTicket" "sceNpAuthGetTicketParam"
  "sceNpSignalingCreateCtx" "sceNpSignalingDestroyCtx" "sceNpSignalingActivateConnection"
  "sceNpSignalingDeactivateConnection" "sceNpSignalingGetConnectionInfo" "sceNpSignalingGetConnectionStatus"
  "sceNpCommerce2CreateCtx" "sceNpCommerce2DestroyCtx" "sceNpCommerce2AbortReq" "sceNpCommerce2DestroyReq"
  "sceNpCommerce2CreateSessionCreateReq" "sceNpCommerce2CreateSessionStart" "sceNpCommerce2CreateSessionGetResult"
  "sceNpCommerce2GetSessionInfo" "sceNpCommerce2GetProductInfoCreateReq" "sceNpCommerce2GetProductInfoStart"
  "sceNpCommerce2GetProductInfoGetResult" "sceNpCommerce2InitGetProductInfoResult"
  "sceNpCommerce2DestroyGetProductInfoResult" "sceNpCommerce2GetGameProductInfo"
  "sceNpCommerce2GetProductInfoListCreateReq" "sceNpCommerce2GetProductInfoListStart"
  "sceNpCommerce2GetProductInfoListGetResult" "sceNpCommerce2InitGetProductInfoListResult"
  "sceNpCommerce2DestroyGetProductInfoListResult" "sceNpCommerce2GetGameProductInfoFromGetProductInfoListResult"
  "sceNpCommerce2GetGameSkuInfoFromGameProductInfo" "sceNpCommerce2StartEmptyStoreCheck"
  "sceNpCommerce2ShowPsStoreIcon" "sceNpCommerce2HidePsStoreIcon"
  "sceNpLookupCreateTitleCtx" "sceNpLookupDeleteTitleCtx" "sceNpLookupCreateRequest" "sceNpLookupDeleteRequest"
  "sceNpLookupNpId" "sceNpLookupUserProfile" "sceNpLookupUserProfileAsync" "sceNpLookupPollAsync"
  "sceNpLookupWaitAsync" "sceNpWordFilterCreateTitleCtx" "sceNpWordFilterDeleteTitleCtx"
  "sceNpWordFilterCreateRequest" "sceNpWordFilterDeleteRequest" "sceNpWordFilterAbortRequest"
  "sceNpWordFilterSanitizeCommentAsync" "sceNpWordFilterPollAsync"
  "sceNpBasicRegisterHandler" "sceNpBasicUnregisterHandler" "sceNpBasicGetBlockListEntries"
  "sceNpBasicGetBlockListEntryCount" "sceNpBasicGetFriendOnlineStatus" "sceNpBasicGetGamePresenceOfFriend"
  "sceNpBasicSetInGamePresence" "sceNpBasicSendInGameDataMessage" "sceNpBasicRecordPlaySessionLog"
  "sceNpMessageGetMessageEntryCount" "sceNpMessageGetMessageEntries" "sceNpMessageGetAttachedData"
  "sceNpActivityPostStatus")

;; near (the console's "near" gifts, over the network): not there; its errors as NP's (unverified: SceNearUtil
;; has its own codes, which vita-headers does not list)
(defvhle-answer +np-err-state+
  "sceNearInitialize" "sceNearFinalize" "sceNearFinalizeAndLaunchNearApp" "sceNearLaunchNearAppForUpdate"
  "sceNearRefresh" "sceNearGetNeighbors" "sceNearSetGift" "sceNearDeleteGift" "sceNearGetGift"
  "sceNearGetDiscoveredGifts" "sceNearGetDiscoveredGiftInfo" "sceNearGetDiscoveredGiftSender"
  "sceNearGetDiscoveredGiftStatus" "sceNearConvertDiscoveredGiftParam" "sceNearDeleteDiscoveredGift"
  "sceNearOpenDiscoveredGiftImage" "sceNearReadDiscoveredGiftImage" "sceNearCloseDiscoveredGiftImage"
  "sceNearOpenReceivedGiftData" "sceNearReadReceivedGiftData" "sceNearCloseReceivedGiftData")
