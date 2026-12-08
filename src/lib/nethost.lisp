;;;; nethost.lisp - the network state's host backend: the console's sockets on the host's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; In a run with `--net lan' or `--net host' (a build with the net-host
;;;; switch, cmake/switch.cmake), each socket that the state opens is a host
;;;; socket, also for the loopback addresses: one socket never has two
;;;; backends. The HOST-NET- functions below are the resolute's
;;;; (tools/ctil/resolute/unix/net.c). They take and give Linux's numbers, as
;;;; the state does, and a negative answer is -errno. An address goes through
;;;; the staging area as a net-addr of 32 bytes (little-endian words): the
;;;; family (u16) at 0, the port (u16) at 2, the IPv6 flow at 4, the IPv4
;;;; address at 8, the IPv6 scope at 12, the IPv6 address's two u64 at 16 and
;;;; 24. A poll set follows it: 12 bytes an entry, the handle, the bits wanted
;;;; and the bits got.
;;;;
;;;; The host's interface (NET-IFACE, for what a machine's network service
;;;; reports: Horizon's nifm) comes through the staging area as a record of
;;;; 96 bytes: the IPv4 address, its mask and the default route's gateway, 4
;;;; bytes each as written, at 0, 4 and 8; 1 for Wi-Fi at 12; the count of
;;;; IPv4 DNS servers at 13 and up to 4 of them at 16; the name, ended by a
;;;; zero, at 32. The reference body has no interface: its host has loopback
;;;; alone, which is no connection.
;;;;
;;;; No host call waits but the resolver's (netdns.lisp). A call that would block answers EAGAIN, and the
;;;; machine parks it as for the loop backend. NET-TICK, from each machine's
;;;; tick, polls the host sockets with no wait and moves *NET-CHANGES* when
;;;; one's events changed: that wakes the parked calls (the answer to the
;;;; design's question 4).
;;;;
;;;; The reference bodies of the HOST-NET- forms (what the evaluator and ECL
;;;; run) are the loopback stack (loopnet.lisp), IPv4 alone: the Lisp tests
;;;; check the state's glue for the host backend with no host network
;;;; (tests/lib/netref.lisp).
;;;;
;;;; What the host backend does not do, each said once: a raw socket stays the
;;;; state's own (nothing that it sends leaves the machine), and a sub-port
;;;; (the Vita's P2P virtual port) has no host form, so a bind, connect or send
;;;; with one is EOPNOTSUPP.

(in-package :lib)

(defconstant +net-host-dead+ #xFFFFFFFF)  ; the handle of a host socket that a state load reset
(defconstant +net-host-addr-size+ 32)
(defconstant +net-iface-size+ 96)

(declaim (type u32 *net-host-ea* *net-host-calls*))
(defparameter *net-host-ea* 0)      ; the net-addr then the poll set in the staging area, 0 until the first open
(defparameter *net-host-calls* 0)   ; the host calls of the run (the run's last lines; net_quiet)
(declaim (type u32 *net-iface-ea*) (type (simple-array (unsigned-byte 8) (96)) *net-iface*))
(defparameter *net-iface-ea* 0)     ; the interface record in the staging area, 0 until the first ask
(defparameter *net-iface* (make-array 96 :element-type '(unsigned-byte 8) :initial-element 0)) ; NET-IFACE's

;;; ---- the reference: the host's sockets on loopnet ----------------------------------------------

(defun net-ref-a4 (ea)
  "the net-addr at EA as loopnet's IPv4 address, #xFFFFFFFF for one it has not"
  (declare (type u32 ea))
  (if (= (mem-read 16 ea :le) +net-inet+)
      (mem-read 32 (+ ea 8) :le)
      (let ((hi (mem-read 64 (+ ea 16) :le)) (lo (mem-read 64 (+ ea 24) :le)))
        (declare (type u64 hi lo))
        (cond ((/= hi 0) #xFFFFFFFF)
              ((= lo 0) 0)
              ((= lo 1) #x7F000001)
              ((= (ash lo -32) #xFFFF) (logand lo #xFFFFFFFF))
              (t #xFFFFFFFF)))))

(defun net-ref-far-p (a)
  "T for an IPv4 address A that loopnet has not, and that a host could have: the reference's EHOSTUNREACH,
   apart from the state's ENETUNREACH (the reach of `lan')"
  (declare (type u32 a))
  (and (/= a 0) (/= (ash a -24) 127)))

(defun net-ref-out (ea a4 port)
  "loopnet's A4 and PORT as the net-addr at EA"
  (declare (type u32 ea a4 port))
  (dotimes (i 8) (mem-write 32 (+ ea (* 4 i)) 0 :le))
  (mem-write 16 ea +net-inet+ :le)
  (mem-write 16 (+ ea 2) (logand port #xFFFF) :le)
  (mem-write 32 (+ ea 8) a4 :le)
  nil)

(defun net-ref-answer (v)
  (declare (type u32 v))
  (if (= v +loopnet-fail+) (- *loopnet-error*) v))

(defhost host-net-open ((domain u32) (type u32) (proto u32)) s32
  (if (= type +net-raw+)
      (- +e-protonosupport+)
      (net-ref-answer (loopnet-open (if (= type +net-stream+) +loopnet-stream+ +loopnet-dgram+)))))

(defhost host-net-close ((h u32)) s32
  (loopnet-close h)
  0)

(defhost host-net-reset () nil
  (loopnet-reset))

(declaim (notinline host-net-bind host-net-connect host-net-send host-net-recv host-net-iface)) ; a test gives its own host network (ldnlan.lisp, nifmhost.lisp)
(defhost host-net-bind ((h u32) (ea u32)) s32
  (let ((a (net-ref-a4 ea)))
    (if (= a #xFFFFFFFF)
        (- +e-addrnotavail+)
        (net-ref-answer (loopnet-bind h a (mem-read 16 (+ ea 2) :le))))))

(defhost host-net-connect ((h u32) (ea u32)) s32
  (let ((a (net-ref-a4 ea)))
    (if (net-ref-far-p a)
        (- +e-hostunreach+)
        (net-ref-answer (loopnet-connect h a (mem-read 16 (+ ea 2) :le))))))

(defhost host-net-listen ((h u32) (backlog u32)) s32
  (net-ref-answer (loopnet-listen h backlog)))

(defhost host-net-accept ((h u32) (ea u32)) s32
  (let ((v (net-ref-answer (loopnet-accept h))))
    (when (>= v 0) (net-ref-out ea *loopnet-addr* *loopnet-port*))
    v))

(defhost host-net-send ((h u32) (ea u32) (n u32) (flags u32) (to u32)) s32
  (if (= to 0)
      (net-ref-answer (loopnet-send h ea n 0 0 0))
      (let ((a (net-ref-a4 to)))
        (if (net-ref-far-p a)
            (- +e-hostunreach+)
            (net-ref-answer (loopnet-send h ea n 1 a (mem-read 16 (+ to 2) :le)))))))

(defhost host-net-recv ((h u32) (ea u32) (n u32) (flags u32) (from u32)) s32
  (let ((v (net-ref-answer (loopnet-recv h ea n (if (= (logand flags +net-msg-peek+) 0) 0 1)))))
    (when (>= v 0) (net-ref-out from *loopnet-addr* *loopnet-port*))
    v))

(defhost host-net-shutdown ((h u32) (how u32)) s32
  (net-ref-answer (loopnet-shutdown h how)))

(defhost host-net-name ((h u32) (peer u32) (ea u32)) s32
  (let ((v (if (= peer 0) (progn (loopnet-name h) 0) (net-ref-answer (loopnet-peer-name h)))))
    (when (>= v 0) (net-ref-out ea *loopnet-addr* *loopnet-port*))
    v))

(defhost host-net-setopt ((h u32) (level u32) (name u32) (value u32)) s32
  0)

(defhost host-net-error ((h u32)) s32
  0)

(defhost host-net-pending ((h u32)) s32
  (loopnet-pending h))

(defhost host-net-poll ((ea u32) (count u32)) s32
  (let ((n 0))
    (dotimes (i count)
      (let* ((e (+ ea (* 12 i)))
             (p (loopnet-poll (mem-read 32 e :le)))
             (got (logior (if (logbitp 0 p) +net-pollin+ 0) (if (logbitp 1 p) +net-pollout+ 0)
                          (if (logbitp 2 p) +net-pollhup+ 0))))
        (mem-write 32 (+ e 8) (logand got (logior (mem-read 32 (+ e 4) :le) +net-pollhup+)) :le)
        (unless (= got 0) (setq n (+ n 1)))))
    n))

(defhost host-net-iface ((ea u32)) s32
  (- +e-netdown+))

;;; ---- the state's side ---------------------------------------------------------------------------
;;; Each function is the state's call for one socket on the host backend. In a build without net-host, each is
;;; ENETDOWN and no host function is called: ctil lowers a DEFHOST only where it is called (docs/ctil.md).

(defmacro define-net-host (name params &body body)
  "a function of the host backend: BODY in a build with net-host, else ENETDOWN"
  `(defun ,name ,params
     (declare (type u32 ,@params) (ignorable ,@params))
     (build-case (:net-host ,@body) (t (net-fail +e-netdown+)))))

(defmacro net-host-call (form)
  "FORM, a host call, counted"
  `(progn (setq *net-host-calls* (wrap 32 (+ *net-host-calls* 1))) ,form))

(defun net-host-p (id)
  "T when socket ID is on the host backend"
  (declare (type u32 id))
  (= (aref *net-backend* id) +net-host+))

(defun net-host-answer (r)
  "the host's answer R (a count, or -errno) as the state's"
  (declare (type s32 r))
  (if (< r 0) (net-fail (- r)) r))

(defun net-host-again (id r)
  "R, the host's answer for socket ID; when it would block, the socket's events are taken as none, so that
   the next tick that sees any wakes the parked call"
  (declare (type u32 id) (type s32 r))
  (when (= r (- +e-again+)) (setf (aref *net-seen* id) 0))
  (net-host-answer r))

(defun net-host-addr-in ()
  "the call's address as the net-addr in the staging area -> its guest address"
  (let ((a *net-host-ea*))
    (declare (type u32 a))
    (dotimes (i 8) (mem-write 32 (+ a (* 4 i)) 0 :le))
    (mem-write 16 a *net-family* :le)
    (mem-write 16 (+ a 2) *net-port* :le)
    (mem-write 32 (+ a 4) *net-flow* :le)
    (mem-write 32 (+ a 8) *net-a4* :le)
    (mem-write 32 (+ a 12) *net-scope* :le)
    (mem-write 64 (+ a 16) *net-a6-hi* :le)
    (mem-write 64 (+ a 24) *net-a6-lo* :le)
    a))

(defun net-host-addr-out (domain)
  "the net-addr in the staging area as the call's address, as a socket of DOMAIN sees it"
  (declare (type u32 domain))
  (let* ((a *net-host-ea*) (f (mem-read 16 a :le)) (port (mem-read 16 (+ a 2) :le)))
    (declare (type u32 a f port))
    (cond ((= f +net-inet6+)
           (net-addr-v6 (mem-read 64 (+ a 16) :le) (mem-read 64 (+ a 24) :le) port (mem-read 32 (+ a 4) :le)
                        (mem-read 32 (+ a 12) :le)))
          ((= f +net-inet+) (net-addr-from-loop domain (mem-read 32 (+ a 8) :le) port))
          (t (net-addr-from-loop domain 0 0))))
  nil)

(defun net-host-lan-reach-p ()
  "T when the call's address is one that `lan' reaches: the any address, loopback, a private or link-local
   address, the limited broadcast, IPv4 multicast, and IPv6 multicast of the node or the link (ff01::/16,
   ff02::/16)"
  (or (net-addr-any-p) (net-addr-loopback-p) (net-addr-lan-p) (net-addr-broadcast-p)
      (and (net-v4-p) (net-addr-multicast-p))
      (and (not (net-v4-p)) (or (= (ash *net-a6-hi* -48) #xFF01) (= (ash *net-a6-hi* -48) #xFF02)))))

(defun net-host-say-out ()
  "the first address outside the machine that a socket sends to, said once in the run"
  (unless (or (net-addr-any-p) (net-addr-loopback-p))
    (when (net-say-once 2)
      (host-write-string "net: the first traffic out of the machine, to ")
      (if (net-v4-p)
          (let ((a (net-v4)))
            (declare (type u32 a))
            (dotimes (i 4)
              (host-write-dec (ldb (byte 8 (* 8 (- 3 i))) a))
              (when (< i 3) (host-write-string "."))))
          (dotimes (i 8)
            (host-write-hex (ldb (byte 16 (* 16 (- 3 (mod i 4)))) (if (< i 4) *net-a6-hi* *net-a6-lo*)) 4)
            (when (< i 7) (host-write-string ":"))))
      (host-write-string " port ")
      (host-write-dec *net-port*)
      (host-newline)))
  nil)

(defun net-host-to (id)
  "0 when socket ID may send to the call's address (said once when it is the first outside the machine);
   +NET-FAIL+ with ENETUNREACH when `lan' does not reach it, EOPNOTSUPP for a sub-port"
  (declare (type u32 id) (ignorable id))
  (cond ((/= *net-sub* 0)
         (when (net-say-once 3)
           (host-write-string "net: a sub-port (the Vita's P2P virtual port) has no host form: refused on --net lan and host")
           (host-newline))
         (net-fail +e-opnotsupp+))
        ((and (= *net-mode* +net-mode-lan+) (not (net-host-lan-reach-p))) (net-fail +e-netunreach+))
        (t (net-host-say-out) 0)))

(defun net-host-poll-one (id want)
  "the poll bits of host socket ID now, of WANT and the ones a poll always gives"
  (declare (type u32 id want))
  (let ((e (+ *net-host-ea* +net-host-addr-size+)))
    (declare (type u32 e))
    (mem-write 32 e (aref *net-handle* id) :le)
    (mem-write 32 (+ e 4) want :le)
    (mem-write 32 (+ e 8) 0 :le)
    (net-host-call (host-net-poll e 1))
    (mem-read 32 (+ e 8) :le)))

(define-net-host net-host-open (domain type proto)
  (when (= *net-host-ea* 0)
    (setq *net-host-ea* (stage-alloc (+ +net-host-addr-size+ (* 12 +net-sockets+)))))
  (if (= *net-host-ea* 0)
      (net-fail +e-nobufs+)
      (let ((id (net-new domain type proto +net-host+ 0)))
        (declare (type u32 id))
        (if (= id +net-sockets+)
            (net-fail +e-mfile+)
            (let ((h (net-host-call (host-net-open domain type proto))))
              (declare (type s32 h))
              (if (< h 0)
                  (progn (setf (aref *net-used* id) 0) (net-fail (- h)))
                  (progn (setf (aref *net-handle* id) h (aref *net-seen* id) 0 (aref *net-connecting* id) 0)
                         id)))))))

(define-net-host net-host-close (id)
  (unless (= (aref *net-handle* id) +net-host-dead+)
    (net-host-call (host-net-close (aref *net-handle* id))))
  (setf (aref *net-used* id) 0)
  (net-changed)
  0)

(defun net-host-dead-p (id)
  (declare (type u32 id))
  (= (aref *net-handle* id) +net-host-dead+))

(define-net-host net-host-bind (id)
  (cond ((net-host-dead-p id) (net-fail +e-connreset+))
        ((/= *net-sub* 0) (net-host-to id))
        (t (let ((v (net-host-answer (net-host-call (host-net-bind (aref *net-handle* id) (net-host-addr-in))))))
             (declare (type u32 v))
             (unless (= v +net-fail+) (setf (aref *net-state* id) +net-st-bound+))
             v))))

(define-net-host net-host-connect-end (id)
  (let ((got (net-host-poll-one id +net-pollout+)))
    (declare (type u32 got))
    (if (= (logand got (logior +net-pollout+ +net-pollerr+ +net-pollhup+)) 0)
        (net-fail (if (= (net-nonblock id) 1) +e-already+ +e-again+))
        (let ((e (net-host-call (host-net-error (aref *net-handle* id)))))
          (declare (type s32 e))
          (setf (aref *net-connecting* id) 0)
          (net-changed)
          (cond ((< e 0) (net-fail (- e)))
                ((> e 0) (net-fail e))
                (t (setf (aref *net-state* id) +net-st-connected+) 0))))))

(define-net-host net-host-connect (id)
  (cond ((net-host-dead-p id) (net-fail +e-connreset+))
        ((= (aref *net-connecting* id) 1) (net-host-connect-end id))
        ((= (net-host-to id) +net-fail+) +net-fail+)
        (t (let ((r (net-host-call (host-net-connect (aref *net-handle* id) (net-host-addr-in)))))
             (declare (type s32 r))
             (cond ((= r 0) (setf (aref *net-state* id) +net-st-connected+) (net-changed) 0)
                   ((= r (- +e-inprogress+))
                    (setf (aref *net-connecting* id) 1 (aref *net-seen* id) 0)
                    ;; a blocking socket's connect ends here when the host's already did (the loopback's), or
                    ;; parks as a recv does; a non-blocking one's is EINPROGRESS, as the host's
                    (if (= (net-nonblock id) 1) (net-fail +e-inprogress+) (net-host-connect-end id)))
                   (t (net-fail (- r))))))))

(define-net-host net-host-listen (id backlog)
  (if (net-host-dead-p id)
      (net-fail +e-connreset+)
      (let ((v (net-host-answer (net-host-call (host-net-listen (aref *net-handle* id) backlog)))))
        (declare (type u32 v))
        (unless (= v +net-fail+) (setf (aref *net-state* id) +net-st-listening+))
        v)))

(define-net-host net-host-accept (id)
  (if (net-host-dead-p id)
      (net-fail +e-connreset+)
      (let ((c (net-host-call (host-net-accept (aref *net-handle* id) *net-host-ea*))))
        (declare (type s32 c))
        (if (< c 0)
            (net-host-again id c)
            (let ((n (net-new (aref *net-domain* id) (aref *net-type* id) (aref *net-proto* id) +net-host+ c)))
              (declare (type u32 n))
              (if (= n +net-sockets+)
                  (progn (net-host-call (host-net-close c)) (net-fail +e-mfile+))
                  (progn (setf (aref *net-state* n) +net-st-connected+ (aref *net-seen* n) 0
                               (aref *net-connecting* n) 0)
                         (net-host-addr-out (aref *net-domain* id))
                         n)))))))

(define-net-host net-host-send (id src n flags to)
  (let ((dest (and (= to 1) (= (aref *net-type* id) +net-dgram+))))
    (declare (type boolean dest))
    (cond ((net-host-dead-p id) (net-fail +e-connreset+))
          ((and dest (= (net-host-to id) +net-fail+)) +net-fail+)
          (t (let ((r (net-host-call (host-net-send (aref *net-handle* id) src n (logand flags 3)
                                                    (if dest (net-host-addr-in) 0)))))
               (declare (type s32 r))
               (when (> r 0) (net-changed))
               (net-host-again id r))))))

(define-net-host net-host-recv (id dst n flags)
  (if (net-host-dead-p id)
      (net-fail +e-connreset+)
      (let ((r (net-host-call (host-net-recv (aref *net-handle* id) dst n (logand flags 3) *net-host-ea*))))
        (declare (type s32 r))
        (when (>= r 0)
          (net-host-addr-out (aref *net-domain* id))
          (when (> r 0) (net-changed)))
        (net-host-again id r))))

(define-net-host net-host-shutdown (id how)
  (if (net-host-dead-p id)
      (net-fail +e-connreset+)
      (let ((v (net-host-answer (net-host-call (host-net-shutdown (aref *net-handle* id) how)))))
        (declare (type u32 v))
        (unless (= v +net-fail+) (net-changed))
        v)))

(define-net-host net-host-name (id peer)
  (if (net-host-dead-p id)
      (net-fail +e-connreset+)
      (let ((v (net-host-answer (net-host-call (host-net-name (aref *net-handle* id) peer *net-host-ea*)))))
        (declare (type u32 v))
        (unless (= v +net-fail+) (net-host-addr-out (aref *net-domain* id)))
        v)))

(define-net-host net-host-pending (id)
  (if (net-host-dead-p id)
      0
      (net-host-answer (net-host-call (host-net-pending (aref *net-handle* id))))))

(define-net-host net-host-setopt (id level name value)
  ;; the state keeps the value; the host takes what it has, and an option it has not stays the state's alone
  (if (net-host-dead-p id)
      0
      (let ((r (net-host-call (host-net-setopt (aref *net-handle* id) level name value))))
        (declare (type s32 r))
        (if (or (>= r 0) (= r (- +e-noprotoopt+))) 0 (net-fail (- r))))))

(define-net-host net-host-error (id)
  ;; the host's pending error (SO_ERROR), read and cleared -> the error number, 0 for none
  (if (net-host-dead-p id)
      +e-connreset+
      (let ((e (net-host-call (host-net-error (aref *net-handle* id)))))
        (declare (type s32 e))
        (if (< e 0) (- e) e))))

(defun net-host-events (id)
  "the poll bits of host socket ID now (a connect that ended is taken as it is seen)"
  (declare (type u32 id))
  (build-case
    (:net-host
      (if (net-host-dead-p id)
          (logior +net-pollin+ +net-pollerr+ +net-pollhup+)
          (let ((got (net-host-poll-one id (logior +net-pollin+ +net-pollpri+ +net-pollout+))))
            (declare (type u32 got))
            (when (and (= (aref *net-connecting* id) 1)
                       (/= (logand got (logior +net-pollout+ +net-pollerr+ +net-pollhup+)) 0))
              (setf (aref *net-connecting* id) 0)
              (when (= (logand got +net-pollerr+) 0) (setf (aref *net-state* id) +net-st-connected+)))
            (when (= (aref *net-connecting* id) 1) (setq got (logand got (lognot +net-pollout+))))
            (logior got (if (= (aref *net-err* id) 0) 0 +net-pollerr+)))))
    (t +net-pollnval+)))

(defun net-host-drop (id)
  "host socket ID closed at a reset of the state"
  (declare (type u32 id))
  (build-case
    (:net-host (unless (net-host-dead-p id) (net-host-call (host-net-close (aref *net-handle* id)))))
    (t nil))
  nil)

(defun net-tick ()
  "the host sockets polled with no wait -> T, *NET-CHANGES* moved, when one's events changed since the last
   tick (or since a call of it would have blocked). Each machine's tick calls it, and wakes its parked calls
   when it answers T; NIL at once on `loop' and `off'"
  (build-case
    (:net-host
      (if (or (< *net-mode* +net-mode-lan+) (= *net-host-ea* 0))
          nil
          (let ((set (+ *net-host-ea* +net-host-addr-size+)) (k 0) (changed 0))
            (declare (type u32 set k changed))
            (dotimes (i +net-sockets+)
              (when (and (= (aref *net-used* i) 1) (net-host-p i) (not (net-host-dead-p i)))
                (mem-write 32 (+ set (* 12 k)) (aref *net-handle* i) :le)
                (mem-write 32 (+ set (* 12 k) 4) (logior +net-pollin+ +net-pollout+) :le)
                (setq k (+ k 1))))
            (unless (= k 0)
              (net-host-call (host-net-poll set k))
              (setq k 0)
              (dotimes (i +net-sockets+)
                (when (and (= (aref *net-used* i) 1) (net-host-p i) (not (net-host-dead-p i)))
                  (let ((got (mem-read 32 (+ set (* 12 k) 8) :le)))
                    (declare (type u32 got))
                    (unless (= got (aref *net-seen* i))
                      (setf (aref *net-seen* i) got)
                      (setq changed 1)))
                  (setq k (+ k 1))))
              (unless (= changed 0) (net-changed)))
            (= changed 1))))
    (t nil)))

(defun net-loaded ()
  "after a state load: the host's sockets of the run before it are gone. Each host socket of the state is
   reset: its next call is ECONNRESET, as on a console that lost its network (the design's question 6)"
  (build-case
    (:net-host
      (when (>= *net-mode* +net-mode-lan+)
        (net-host-call (host-net-reset)))
      (dotimes (i +net-sockets+)
        (when (and (= (aref *net-used* i) 1) (net-host-p i))
          (setf (aref *net-handle* i) +net-host-dead+ (aref *net-err* i) +e-connreset+
                (aref *net-connecting* i) 0)))
      (net-changed))
    (t nil))
  nil)

(defun net-iface ()
  "the host's interface with the default route in *NET-IFACE* (the record above) -> 0, or +NET-FAIL+ with
   ENETDOWN when the run has no connection: on `off' and `loop', in a build without net-host, on a host with
   no interface up but loopback. Asked of the host at each call, as ScarletNX's network_interface does"
  (build-case
    (:net-host
      (if (< *net-mode* +net-mode-lan+)
          (net-fail +e-netdown+)
          (progn
            (when (= *net-iface-ea* 0) (setq *net-iface-ea* (stage-alloc +net-iface-size+)))
            (if (= *net-iface-ea* 0)
                (net-fail +e-nobufs+)
                (let ((r (net-host-call (host-net-iface *net-iface-ea*))))
                  (declare (type s32 r))
                  (if (< r 0)
                      (net-fail (- r))
                      (progn (dotimes (i +net-iface-size+)
                               (setf (aref *net-iface* i) (mem-read 8 (+ *net-iface-ea* i))))
                             0)))))))
    (t (net-fail +e-netdown+))))
