;;;; net.lisp - the network as an offline console has it: flight mode, signed out of PSN; its own loopback.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VITAHEADERS psp2/net/net.h, netctl.h, http.h, psp2/np/*.h; SCARLETNX
;;;; src/vita/hle/net.c] What works without a network works: each library's
;;;; Init and Term, its callbacks registered and checked, byte order and
;;;; address text, the account's NP ID (signed out) and NP IDs compared, and
;;;; the console's own sockets, on the network state (src/lib/net.lisp, the
;;;; run's --net, loop by default: the console's loopback alone), as a game
;;;; that hosts its own session needs; another address cannot be reached. The
;;;; state queries and the callbacks say there is no network (SceNetCtl
;;;; disconnected in flight mode, NP signed out). Every other function of the
;;;; network's libraries fails with its library's error: SceNet ENETDOWN
;;;; (#x80410132), SceNetCtl NOT_CONNECTED (#x80412108), SceHttp NETWORK
;;;; (#x80431063), SceSsl INTERNAL (#x80435026), NP INVALID_STATE
;;;; (#x80550506). A game that took 0 for success would wait for a server
;;;; that never answers; with the error it takes its offline path.
;;;;
;;;; Sockets: the state's 32, by ID 1 to 32: streams, datagrams, raw ones and
;;;; P2P ones (a P2P socket is the state's datagram or stream socket, its
;;;; virtual port the state's sub-port: the bind key is the port and the
;;;; virtual port, and a datagram carries its sender's). A call that would
;;;; block a blocking socket makes its thread wait for a change of the state,
;;;; then asks again. A SceNetSockaddrIn (16 bytes): the length, the family,
;;;; the port (network order), the address (network order), the P2P virtual
;;;; port (network order). sceNet's errors are #x80410100 + BSD's errno (the
;;;; state's Linux numbers mapped), and the thread's errno is kept where
;;;; sceNetErrnoLoc says.

(in-package :sys.vita)

(defconstant +net-ebadf+ #x80410109)
(defconstant +net-einval+ #x80410116)
(defconstant +net-emfile+ #x80410118)
(defconstant +net-ewouldblock+ #x80410123)
(defconstant +net-enotsock+ #x80410126)
(defconstant +net-enetdown+ #x80410132)
(defconstant +netctl-not-connected+ #x80412108)
(defconstant +http-err-network+ #x80431063)
(defconstant +ssl-err-internal+ #x80435026)
(defconstant +np-err-state+ #x80550506)

(defconstant +net-errno-base+ (+ +kdata-base+ #x400000))   ; each thread's sceNet errno, a word
(defconstant +w-net+ 12)                                    ; a call waits for a change of the network state
(defconstant +w-epoll+ 13)                                  ; an epoll wait waits for one too

(defconstant +max-sockets+ 32)                              ; the state's (machine.cmake): IDs 1 to 32
;; each socket's type as the game gave it (1 stream, 2 datagram, 3 raw, 6 P2P datagram, 10 P2P stream)
(declaim (type (simple-array u32 (32)) *sk-type*) (type u32 *vnet-changes* *vnet-said*))
(defparameter *sk-type* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *vnet-changes* 0)       ; the state's changes when the waiting threads were last woken
(defparameter *vnet-said* 0)          ; an error with no number of sceNet's was said

(defun vnet-reset ()
  "the network state's sockets closed, loopnet's rings let go: at each boot, after the staging area's reset"
  (net-reset)
  (loopnet-reset)
  (setq *vnet-changes* 0 *vnet-said* 0)
  nil)

(defun net-fail (e)
  "the error E, kept as the thread's errno too"
  (declare (type u32 e))
  (mem-write 32 (+ +net-errno-base+ (* 4 *cur-thread*)) (logand e #xFF) :le)
  e)

(defun vnet-error (e)
  "the state's error E (Linux's number) as sceNet's: #x80410100 + BSD's number [VITAHEADERS psp2/net/net.h]"
  (declare (type u32 e))
  (+ #x80410100
     (case e
       (9 9) (11 35) (13 13) (22 22) (24 24) (32 32) (33 33) (88 38) (89 39) (90 40) (92 42) (93 43) (94 44)
       (95 45) (97 47) (98 48) (99 49) (100 50) (101 51) (103 53) (104 54) (105 55) (106 56) (107 57) (110 60)
       (111 61) (113 65) (114 37) (115 36)
       (t (when (= *vnet-said* 0)
            (setq *vnet-said* 1)
            (say 1 "vita: sceNet: the network's error " (udec e) " has no number of sceNet's: the game hears "
                 "EINVAL (said once, for the first such error)"))
          22))))

(defun vnet-tick ()
  "the host's sockets polled (NET-TICK, on --net lan and host): when one's events changed, the waiting
   threads ask again"
  (when (net-tick) (vnet-woken))
  nil)

(defun vnet-woken ()
  "the threads that wait on a socket or an epoll ask again when the state changed"
  (unless (= *net-changes* *vnet-changes*)
    (setq *vnet-changes* *net-changes*)
    (thread-wake +w-net+ 0)
    (thread-wake +w-epoll+ 0))
  nil)

(defun vnet-answer (v)
  "a state call's answer V: itself, or sceNet's error (the thread's errno too)"
  (declare (type u32 v))
  (vnet-woken)
  (if (= v +net-fail+) (net-fail (vnet-error *net-error*)) v))

(defun vnet-wait (v s flags)
  "the answer V of socket S's call: when it would block (EAGAIN) a blocking socket, with no MSG_DONTWAIT
   (#x80) in FLAGS, the thread waits for a change of the state and makes the call again -> V, or 0 while it
   waits"
  (declare (type u32 v s flags))
  ;; on the host's network the wait ends each millisecond too, so that the call asks the host again when no
  ;; other thread runs (NET-TICK runs at the end of a slice alone)
  (if (and (= v +net-fail+) (= *net-error* 11) (= (net-nonblock s) 0) (not (logbitp 7 flags))
           (= (thread-block +w-net+ 0 (if (>= *net-mode* +net-mode-lan+) 1000 0)) 1))
      (progn (vnet-woken) 0)
      (vnet-answer v)))

(defun sock-of (id) (declare (type u32 id)) (if (and (>= id 1) (<= id 32) (net-socket-p (- id 1))) (- id 1) 32))
(defun p2p-p (s) (declare (type u32 s)) (or (= (aref *sk-type* s) 6) (= (aref *sk-type* s) 10)))

(defun sa-in (s at len)
  "the SceNetSockaddrIn at AT (LEN bytes) as the state's call's address, its virtual port the sub-port of a
   P2P socket S -> T; NIL when it is shorter than 16 bytes or not AF_INET (2)"
  (declare (type u32 s at len))
  (if (or (= at 0) (< len 16) (/= (mem-read 8 (+ at 1)) 2))
      nil
      (progn (net-addr-v4 (mem-read 32 (+ at 4) :be) (mem-read 16 (+ at 2) :be))
             (when (p2p-p s) (setq *net-sub* (mem-read 16 (+ at 8) :be)))
             t)))

(defun sa-write (at len-at)
  "the state's call's address as a SceNetSockaddrIn at AT (its virtual port the sub-port), its length 16 at
   LEN-AT"
  (declare (type u32 at len-at))
  (unless (= at 0)
    (guest-zero at 16)
    (mem-write 8 at 16)
    (mem-write 8 (+ at 1) 2)
    (mem-write 16 (+ at 2) *net-port* :be)
    (mem-write 32 (+ at 4) (net-v4) :be)
    (mem-write 16 (+ at 8) *net-sub* :be)
    (unless (= len-at 0) (mem-write 32 len-at 16 :le)))
  nil)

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

;;; ---- sockets: the network state's --------------------------------------------------------------

(defun net-fail-state (e)
  "-> the state's failure, with the state's error E"
  (declare (type u32 e))
  (setq *net-error* e)
  +net-fail+)

;; sceNetSocket(name, domain, type, protocol): AF_INET (2); a P2P socket (6, 10) is the state's datagram or
;; stream socket, with its virtual port as the sub-port
(defvhle "sceNetSocket" (name domain type protocol)
  (let ((s (if (/= domain 2)
               (net-fail-state 97)
               (net-open +net-inet+ (cond ((= type 6) 2) ((= type 10) 1) (t type)) protocol))))
    (declare (type u32 s))
    (unless (= s +net-fail+) (setf (aref *sk-type* s) type))
    (if (= s +net-fail+) (vnet-answer s) (progn (vnet-woken) (+ s 1)))))

(defvhle "sceNetSocketClose" (id)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (vnet-answer (net-close s)))))
;; the threads that wait ask again (and wait again while nothing changed)
(defvhle "sceNetSocketAbort" (id)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (progn (thread-wake +w-net+ 0) 0))))

(defvhle "sceNetBind" (id at len)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((not (sa-in s at len)) (net-fail +net-einval+))
          (t (vnet-answer (net-bind s))))))

(defvhle "sceNetGetsockname" (id at len-at)
  (let ((s (sock-of id)))
    (if (= s 32)
        (net-fail +net-ebadf+)
        (let ((v (net-name s)))
          (declare (type u32 v))
          (unless (= v +net-fail+) (sa-write at len-at))
          (vnet-answer v)))))

;; SOL_SOCKET #xFFFF: SO_NBIO #x1100 kept; SO_TYPE #x1008 the game's type, SO_ERROR #x1007 (none) read
(defvhle "sceNetSetsockopt" (id level option value)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          (t (when (and (= level #xFFFF) (= option #x1100) (/= value 0))
               (net-set-nonblock s (if (= (mem-read 32 value :le) 0) 0 1)))
             0))))
(defvhle "sceNetGetsockopt" (id level option value len)
  (let ((s (sock-of id)))
    (if (= s 32)
        (net-fail +net-ebadf+)
        (progn
          (unless (= value 0)
            (mem-write 32 value (cond ((/= level #xFFFF) 0) ((= option #x1008) (aref *sk-type* s))
                                      ((= option #x1100) (net-nonblock s)) (t 0)) :le))
          (unless (= len 0) (mem-write 32 len 4 :le))
          0))))

(defvhle "sceNetSendto" (id data size flags at len)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((= at 0) (vnet-wait (net-send s data size 0 0) s flags))
          ((not (sa-in s at len)) (net-fail +net-einval+))
          (t (vnet-wait (net-send s data size 0 1) s flags)))))
(defvhle "sceNetSend" (id data size flags)
  (let ((s (sock-of id)))
    (if (= s 32) (net-fail +net-ebadf+) (vnet-wait (net-send s data size 0 0) s flags))))

(defun receive (id data size flags at len-at)
  "into DATA (SIZE bytes), the sender at AT: what came; none yet: EWOULDBLOCK for a non-blocking socket or
   call (MSG_DONTWAIT #x80), else the thread waits for a change, and asks again"
  (declare (type u32 id data size flags at len-at))
  (let ((s (sock-of id)))
    (if (= s 32)
        (net-fail +net-ebadf+)
        (let ((v (net-recv s data size (if (logbitp 1 flags) +net-msg-peek+ 0))))
          (declare (type u32 v))
          (unless (or (= v +net-fail+) (= at 0)) (sa-write at len-at))
          (vnet-wait v s flags)))))
(defvhle "sceNetRecvfrom" (id data size flags at len-at) (receive id data size flags at len-at))
(defvhle "sceNetRecv" (id data size flags) (receive id data size flags 0 0))

(defvhle "sceNetConnect" (id at len)
  (let ((s (sock-of id)))
    (cond ((= s 32) (net-fail +net-ebadf+))
          ((not (sa-in s at len)) (net-fail +net-einval+))
          ;; a connect on the host's network that is under way waits as a recv does
          (t (vnet-wait (net-connect s) s 0)))))
(defvhle "sceNetListen" (id backlog)
  (let ((s (sock-of id))) (if (= s 32) (net-fail +net-ebadf+) (vnet-answer (net-listen s backlog)))))
;; sceNetAccept(id, address, length): the new socket, the peer at ADDRESS; a blocking accept waits for one
(defvhle "sceNetAccept" (id at len-at)
  (let ((s (sock-of id)))
    (if (= s 32)
        (net-fail +net-ebadf+)
        (let ((e (net-accept s)))
          (declare (type u32 e))
          (if (= e +net-fail+)
              (vnet-wait e s 0)
              (progn (setf (aref *sk-type* e) (aref *sk-type* s))
                     (sa-write at len-at)
                     (vnet-woken)
                     (+ e 1)))))))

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

(defun ep-got (s want)
  "the epoll bits of socket S of WANT (IN 1, OUT 2), and ERR 8 and HUP #x10 always, from the state's bits"
  (declare (type u32 s want))
  (let ((p (net-events s)))
    (declare (type u32 p))
    (logior (if (and (logbitp 0 want) (/= (logand p +net-pollin+) 0)) 1 0)
            (if (and (logbitp 1 want) (/= (logand p +net-pollout+) 0)) 2 0)
            (if (/= (logand p +net-pollerr+) 0) 8 0)
            (if (/= (logand p +net-pollhup+) 0) #x10 0))))

;; sceNetEpollWait(id, events, count, timeout): the watched sockets with something to read (IN 1) or room to
;; send (OUT 2), an error (8) or a hang-up (#x10), as the state gives them; none: the thread waits TIMEOUT
;; microseconds (for ever when it is negative) for a change, then looks again
(defvhle "sceNetEpollWait" (id events count timeout)
  (let ((e (ep-of id)) (ready 0))
    (declare (type u32 ready))
    (if (= e 8)
        (net-fail +net-ebadf+)
        (progn
          (dotimes (i 32)
            (let* ((k (+ (* e 32) i)) (s (sock-of (aref *ep-sock* k))))
              (when (and (< s 32) (< ready (min count 32)))
                (let ((got (ep-got s (aref *ep-events* k))))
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
