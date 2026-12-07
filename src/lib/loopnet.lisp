;;;; loopnet.lisp - a console's network when it has none: sockets that reach the console itself alone.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A console offline still has its loopback: a game that hosts its own
;;;; session, or a test program, talks to itself over 127.0.0.0/8. This is
;;;; that stack, the same for every machine; a machine's service (the 3DS's
;;;; soc:U, src/sys/ctr/service/soc.lisp) lays its own call, address and
;;;; error numbers over it and decides what a call that would block does.
;;;;
;;;; It is the `loop' backend of the network state (net.lisp), and takes its
;;;; constants from it: +NET-SOCKETS+ sockets (32 when the machine names no
;;;; number), numbered from 0, each a stream (1) or datagrams (2), with a
;;;; receive ring of 64 KiB in the staging area, taken at the first open of
;;;; its number after each LOOPNET-RESET: a machine resets its staging area
;;;; before its services (the PS3's boot), so rings kept from a run before
;;;; would be handed out again (ENOBUFS when the area is full). A machine
;;;; that opens few sockets takes few rings.
;;;; Addresses are IPv4 in the host's order. A port is a key of 32 bits: the
;;;; port in the low half, a sub-port in the high half (the state's
;;;; *NET-SUB*, 0 for none); a bind, a listener and a datagram's receiver
;;;; match the whole key, and a datagram carries its sender's. One the
;;;; console does not have
;;;; (anything outside 127.0.0.0/8 and 0.0.0.0) cannot be bound
;;;; (EADDRNOTAVAIL) nor reached (ENETUNREACH). A port of 0 takes the next
;;;; free one from 49152, and keeps the sub-port.
;;;;
;;;; A stream's connect finds the socket listening at its port and makes the
;;;; server's end at once, waiting in that listener's backlog until an
;;;; accept takes it, so one thread can connect then accept; nothing
;;;; listening there refuses it (ECONNREFUSED), and so does a full backlog,
;;;; where a stack that drops the handshake would make the connect wait.
;;;; Bytes sent go into the other end's ring as far as it has room. A
;;;; datagram goes whole into the ring of the socket bound at its port, with
;;;; its sender, or nowhere when the ring has no room or nothing is bound
;;;; there, as UDP drops it; at most 65507 bytes (EMSGSIZE).
;;;;
;;;; Each call answers a count or a socket (from 0), or #xFFFFFFFF with
;;;; *LOOPNET-ERROR* set to the error, numbered as Linux numbers it (EAGAIN 11
;;;; for a call that would block: the machine waits or says so). An address
;;;; a call gives back is in *LOOPNET-ADDR* and *LOOPNET-PORT*. Every change
;;;; another socket's call could be waiting for (bytes, a connection, a close)
;;;; counts in *LOOPNET-CHANGES*, and in the state's *NET-CHANGES*.

(in-package :lib)

(defconstant +loopnet-sockets+ +net-sockets+)
(defconstant +loopnet-ring+ #x10000)
(defconstant +loopnet-dgram-most+ 65507)
(defconstant +loopnet-backlog-most+ 16)
(defconstant +loopnet-stream+ 1)
(defconstant +loopnet-dgram+ 2)
(defconstant +loopnet-fail+ +net-fail+)
(defconstant +loopnet-loopback+ #x7F000001)
;; the error numbers are the network state's (net.lisp)

;; each socket's: used; type; state (0 open, 1 listening, 2 connected, 3 waiting in a backlog); bound, its
;; address and port; the other end (a stream's socket, +LOOPNET-SOCKETS+ for none) and its address and port; the ring's
;; first byte and bytes held; the listener a waiting end belongs to and when it came; the backlog's room;
;; the other end gone or done sending (EOF), reset, and this end's reading and sending shut; its ring's
;; first byte in the staging area (0 until the first open of its number)
(defmacro define-loopnet-table (&rest names)
  `(progn (declaim (type (simple-array u32 (,+loopnet-sockets+)) ,@names))
          ,@(mapcar (lambda (n) `(defparameter ,n (make-array ,+loopnet-sockets+ :element-type 'u32 :initial-element 0)))
                    names)))
(define-loopnet-table *ln-used* *ln-type* *ln-state* *ln-bound* *ln-addr* *ln-port* *ln-peer* *ln-paddr*
  *ln-pport* *ln-head* *ln-count* *ln-listener* *ln-seq* *ln-backlog* *ln-eof* *ln-reset* *ln-shut-rd*
  *ln-shut-wr* *ln-ring*)
(declaim (type u32 *ln-next-port* *ln-next-seq* *loopnet-error* *loopnet-addr* *loopnet-port*
               *loopnet-changes*))
(defparameter *ln-next-port* 0)
(defparameter *ln-next-seq* 0)
(defparameter *loopnet-error* 0)
(defparameter *loopnet-addr* 0)
(defparameter *loopnet-port* 0)
(defparameter *loopnet-changes* 0)

(defun loopnet-reset ()
  "every socket closed; the rings let go, taken again at the next socket"
  (dotimes (i +loopnet-sockets+) (setf (aref *ln-used* i) 0 (aref *ln-ring* i) 0))
  (setq *ln-next-port* 0 *ln-next-seq* 0 *loopnet-error* 0 *loopnet-changes* 0)
  nil)

(defun ln-fail (e)
  (declare (type u32 e))
  (setq *loopnet-error* e)
  +loopnet-fail+)

(defun ln-changed () (setq *loopnet-changes* (wrap 32 (+ *loopnet-changes* 1))) (net-changed) nil)

(defun loopnet-socket-p (s)
  "T when S is an open socket"
  (declare (type u32 s))
  (and (< s +loopnet-sockets+) (= (aref *ln-used* s) 1)))

(defun loopnet-type (s) (declare (type u32 s)) (aref *ln-type* s))

(defun ln-local-p (a)
  "T for an address this console has: 0.0.0.0 or 127.0.0.0/8"
  (declare (type u32 a))
  (or (= a 0) (= (ash a -24) 127)))

;;; ---- the rings -----------------------------------------------------------------------------------

(defun ln-ring (s) (declare (type u32 s)) (aref *ln-ring* s))
(defun ln-room (s) (declare (type u32 s)) (- +loopnet-ring+ (aref *ln-count* s)))

(defun ln-put (s src n)
  "N bytes from guest address SRC at the end of socket S's ring (the room checked)"
  (declare (type u32 s src n))
  (let* ((at (mod (+ (aref *ln-head* s) (aref *ln-count* s)) +loopnet-ring+)) (first (min n (- +loopnet-ring+ at))))
    (declare (type u32 at first))
    (guest-move (+ (ln-ring s) at) src first)
    (guest-move (ln-ring s) (+ src first) (- n first))
    (setf (aref *ln-count* s) (+ (aref *ln-count* s) n)))
  nil)

(defun ln-word-put (s w)
  "the word W at the end of socket S's ring (4-aligned there)"
  (declare (type u32 s w))
  (mem-write 32 (+ (ln-ring s) (mod (+ (aref *ln-head* s) (aref *ln-count* s)) +loopnet-ring+)) w)
  (setf (aref *ln-count* s) (+ (aref *ln-count* s) 4))
  nil)

(defun ln-peek (s dst skip n)
  "N bytes of socket S's ring from SKIP bytes past its first to guest address DST"
  (declare (type u32 s dst skip n))
  (let* ((at (mod (+ (aref *ln-head* s) skip) +loopnet-ring+)) (first (min n (- +loopnet-ring+ at))))
    (declare (type u32 at first))
    (guest-move dst (+ (ln-ring s) at) first)
    (guest-move (+ dst first) (ln-ring s) (- n first)))
  nil)

(defun ln-word (s skip)
  (declare (type u32 s skip))
  (mem-read 32 (+ (ln-ring s) (mod (+ (aref *ln-head* s) skip) +loopnet-ring+))))

(defun ln-drop (s n)
  "the first N bytes of socket S's ring read"
  (declare (type u32 s n))
  (setf (aref *ln-head* s) (mod (+ (aref *ln-head* s) n) +loopnet-ring+) (aref *ln-count* s) (- (aref *ln-count* s) n))
  nil)

;;; ---- sockets -------------------------------------------------------------------------------------

(defun ln-new (type)
  "a fresh socket of TYPE -> its number, +LOOPNET-SOCKETS+ when none is left"
  (declare (type u32 type))
  (let ((s +loopnet-sockets+))
    (declare (type u32 s))
    (dotimes (i +loopnet-sockets+) (when (and (= s +loopnet-sockets+) (= (aref *ln-used* i) 0)) (setq s i)))
    (unless (= s +loopnet-sockets+)
      (setf (aref *ln-used* s) 1 (aref *ln-type* s) type (aref *ln-state* s) 0 (aref *ln-bound* s) 0
            (aref *ln-addr* s) 0 (aref *ln-port* s) 0 (aref *ln-peer* s) +loopnet-sockets+ (aref *ln-paddr* s) 0
            (aref *ln-pport* s) 0 (aref *ln-head* s) 0 (aref *ln-count* s) 0 (aref *ln-listener* s) +loopnet-sockets+
            (aref *ln-seq* s) 0 (aref *ln-backlog* s) 0 (aref *ln-eof* s) 0 (aref *ln-reset* s) 0
            (aref *ln-shut-rd* s) 0 (aref *ln-shut-wr* s) 0))
    s))

(defun ln-ring-take (s)
  "T when fresh socket S has its ring, taken from the staging area at the first open of its number; NIL
   and S let go when the area has no room"
  (declare (type u32 s))
  (when (= (aref *ln-ring* s) 0) (setf (aref *ln-ring* s) (stage-alloc +loopnet-ring+)))
  (if (= (aref *ln-ring* s) 0) (progn (setf (aref *ln-used* s) 0) nil) t))

(defun loopnet-open (type)
  "a socket of TYPE (+LOOPNET-STREAM+ or +LOOPNET-DGRAM+) -> its number; EMFILE when +LOOPNET-SOCKETS+ are
   open, ENOBUFS when the staging area has no room for its ring"
  (declare (type u32 type))
  (let ((s (ln-new type)))
    (declare (type u32 s))
    (cond ((= s +loopnet-sockets+) (ln-fail +e-mfile+))
          ((not (ln-ring-take s)) (ln-fail +e-nobufs+))
          (t s))))

(defun ln-port-taken-p (type port)
  (declare (type u32 type port))
  (let ((r nil))
    (dotimes (i +loopnet-sockets+)
      (when (and (= (aref *ln-used* i) 1) (= (aref *ln-bound* i) 1) (= (aref *ln-type* i) type)
                 (/= (aref *ln-state* i) 3) (= (aref *ln-port* i) port))
        (setq r t)))
    r))

(defun ln-next-port ()
  "the next port of 49152 to 65535, in turn"
  (let ((port (+ 49152 (mod *ln-next-port* 16384))))
    (declare (type u32 port))
    (setq *ln-next-port* (wrap 32 (+ *ln-next-port* 1)))
    port))

(defun ln-bind-any (s sub)
  "socket S bound at the loopback address and the next free port, with the sub-port SUB (the key's high
   half), unless it is bound"
  (declare (type u32 s sub))
  (when (= (aref *ln-bound* s) 0)
    ;; at most +LOOPNET-SOCKETS+ ports are taken, so the search ends
    (let ((port (logior (ln-next-port) sub)))
      (declare (type u32 port))
      (loop while (ln-port-taken-p (aref *ln-type* s) port) do (setq port (logior (ln-next-port) sub)))
      (setf (aref *ln-bound* s) 1 (aref *ln-addr* s) +loopnet-loopback+ (aref *ln-port* s) port)))
  nil)

(defun loopnet-bind (s addr port)
  "socket S at ADDR:PORT (PORT a key; a port of 0: the next free one, with the key's sub-port) -> 0; EINVAL
   when it is bound, EADDRNOTAVAIL for an address the console has not, EADDRINUSE for a key a socket of its
   type holds"
  (declare (type u32 s addr port))
  (cond ((= (aref *ln-bound* s) 1) (ln-fail +e-inval+))
        ((not (ln-local-p addr)) (ln-fail +e-addrnotavail+))
        ((and (/= (logand port #xFFFF) 0) (ln-port-taken-p (aref *ln-type* s) port)) (ln-fail +e-addrinuse+))
        ((= (logand port #xFFFF) 0) (ln-bind-any s (logand port #xFFFF0000)) (setf (aref *ln-addr* s) addr) 0)
        (t (setf (aref *ln-bound* s) 1 (aref *ln-addr* s) addr (aref *ln-port* s) port) 0)))

(defun loopnet-name (s)
  "socket S's own address into *LOOPNET-ADDR* and *LOOPNET-PORT* (0 and 0 when it is not bound) -> 0"
  (declare (type u32 s))
  (setq *loopnet-addr* (aref *ln-addr* s) *loopnet-port* (aref *ln-port* s))
  0)

(defun loopnet-peer-name (s)
  "the address socket S is connected to -> 0; ENOTCONN when it is not"
  (declare (type u32 s))
  (if (/= (aref *ln-state* s) 2)
      (ln-fail +e-notconn+)
      (progn (setq *loopnet-addr* (aref *ln-paddr* s) *loopnet-port* (aref *ln-pport* s)) 0)))

(defun loopnet-listen (s backlog)
  "stream socket S takes connections, BACKLOG of them waiting (1 to 16) -> 0; EOPNOTSUPP for datagrams,
   EINVAL for a connected one"
  (declare (type u32 s backlog))
  (cond ((/= (aref *ln-type* s) +loopnet-stream+) (ln-fail +e-opnotsupp+))
        ((= (aref *ln-state* s) 2) (ln-fail +e-inval+))
        (t (ln-bind-any s 0)
           (setf (aref *ln-state* s) 1 (aref *ln-backlog* s) (max 1 (min backlog +loopnet-backlog-most+)))
           0)))

(defun ln-listener-at (port)
  "the stream socket listening at PORT, or +LOOPNET-SOCKETS+"
  (declare (type u32 port))
  (let ((r +loopnet-sockets+))
    (declare (type u32 r))
    (dotimes (i +loopnet-sockets+)
      (when (and (= r +loopnet-sockets+) (= (aref *ln-used* i) 1) (= (aref *ln-type* i) +loopnet-stream+) (= (aref *ln-state* i) 1)
                 (= (aref *ln-port* i) port))
        (setq r i)))
    r))

(defun ln-waiting (l)
  "the connections waiting in listener L's backlog"
  (declare (type u32 l))
  (let ((n 0))
    (declare (type u32 n))
    (dotimes (i +loopnet-sockets+)
      (when (and (= (aref *ln-used* i) 1) (= (aref *ln-state* i) 3) (= (aref *ln-listener* i) l)) (setq n (+ n 1))))
    n))

(defun loopnet-connect (s addr port)
  "socket S connected to ADDR:PORT -> 0. A stream: the listener's end made and left in its backlog;
   EISCONN when S is connected, EINVAL when it listens, ENETUNREACH for an address the console has not,
   ECONNREFUSED when nothing listens there or its backlog is full, ENOBUFS when no socket is left for the
   end. Datagrams: ADDR:PORT is where a send with no address goes, and whence alone S takes them"
  (declare (type u32 s addr port))
  (cond ((not (ln-local-p addr)) (ln-fail +e-netunreach+))
        ((= (aref *ln-type* s) +loopnet-dgram+)
         (ln-bind-any s 0)
         (setf (aref *ln-state* s) 2 (aref *ln-paddr* s) (if (= addr 0) +loopnet-loopback+ addr)
               (aref *ln-pport* s) port)
         0)
        ((= (aref *ln-state* s) 2) (ln-fail +e-isconn+))
        ((= (aref *ln-state* s) 1) (ln-fail +e-inval+))
        (t (let ((l (ln-listener-at port)))
             (declare (type u32 l))
             (if (or (= l +loopnet-sockets+) (>= (ln-waiting l) (aref *ln-backlog* l)))
                 (ln-fail +e-connrefused+)
                 (let ((e (ln-new +loopnet-stream+)))
                   (declare (type u32 e))
                   (if (or (= e +loopnet-sockets+) (not (ln-ring-take e)))
                       (ln-fail +e-nobufs+)
                       (progn
                         (ln-bind-any s 0)
                         (setq *ln-next-seq* (+ *ln-next-seq* 1))
                         (setf (aref *ln-state* e) 3 (aref *ln-listener* e) l (aref *ln-seq* e) *ln-next-seq*
                               (aref *ln-bound* e) 1 (aref *ln-addr* e) +loopnet-loopback+ (aref *ln-port* e) port
                               (aref *ln-peer* e) s (aref *ln-paddr* e) (aref *ln-addr* s)
                               (aref *ln-pport* e) (aref *ln-port* s)
                               (aref *ln-state* s) 2 (aref *ln-peer* s) e (aref *ln-paddr* s) +loopnet-loopback+
                               (aref *ln-pport* s) port)
                         (ln-changed)
                         0))))))))

(defun loopnet-accept (s)
  "the connection that waited longest in listener S's backlog -> its socket, the peer's address in
   *LOOPNET-ADDR* and *LOOPNET-PORT*; EINVAL when S does not listen, EAGAIN when none waits"
  (declare (type u32 s))
  (if (/= (aref *ln-state* s) 1)
      (ln-fail +e-inval+)
      (let ((e +loopnet-sockets+))
        (declare (type u32 e))
        (dotimes (i +loopnet-sockets+)
          (when (and (= (aref *ln-used* i) 1) (= (aref *ln-state* i) 3) (= (aref *ln-listener* i) s)
                     (or (= e +loopnet-sockets+) (< (aref *ln-seq* i) (aref *ln-seq* e))))
            (setq e i)))
        (if (= e +loopnet-sockets+)
            (ln-fail +e-again+)
            (progn (setf (aref *ln-state* e) 2 (aref *ln-listener* e) +loopnet-sockets+)
                   (setq *loopnet-addr* (aref *ln-paddr* e) *loopnet-port* (aref *ln-pport* e))
                   e)))))

(defun ln-dgram-at (addr port)
  "the datagram socket bound at PORT that takes ADDR's, or +LOOPNET-SOCKETS+"
  (declare (type u32 addr port))
  (let ((r +loopnet-sockets+))
    (declare (type u32 r))
    (dotimes (i +loopnet-sockets+)
      (when (and (= r +loopnet-sockets+) (= (aref *ln-used* i) 1) (= (aref *ln-type* i) +loopnet-dgram+) (= (aref *ln-bound* i) 1)
                 (= (aref *ln-port* i) port) (or (= (aref *ln-addr* i) 0) (= (aref *ln-addr* i) addr)
                                                 (= addr 0)))
        (setq r i)))
    r))

(defun loopnet-send (s src n to addr port)
  "N bytes at guest address SRC from socket S -> the bytes sent. A stream: as many as the other end's ring
   has room for; ENOTCONN when S is not connected, EPIPE when its sending is shut or the other end is
   closed, EAGAIN when the ring is full. Datagrams: to ADDR:PORT when TO is 1, else where S is connected
   (EDESTADDRREQ when it is not); ENETUNREACH for an address the console has not, EMSGSIZE past 65507"
  (declare (type u32 s src n to addr port))
  (if (= (aref *ln-type* s) +loopnet-stream+)
      (let ((p (aref *ln-peer* s)))
        (declare (type u32 p))
        (cond ((/= (aref *ln-state* s) 2) (ln-fail +e-notconn+))
              ((or (= (aref *ln-shut-wr* s) 1) (= p +loopnet-sockets+)) (ln-fail +e-pipe+))
              ((= n 0) 0)
              ((= (ln-room p) 0) (ln-fail +e-again+))
              (t (let ((m (min n (ln-room p))))
                   (declare (type u32 m))
                   (ln-put p src m)
                   (ln-changed)
                   m))))
      (let ((a (if (= to 1) addr (aref *ln-paddr* s))) (pt (if (= to 1) port (aref *ln-pport* s))))
        (declare (type u32 a pt))
        (cond ((and (= to 0) (/= (aref *ln-state* s) 2)) (ln-fail +e-destaddrreq+))
              ((not (ln-local-p a)) (ln-fail +e-netunreach+))
              ((> n +loopnet-dgram-most+) (ln-fail +e-msgsize+))
              (t (ln-bind-any s 0)
                 (let ((d (ln-dgram-at a pt)) (size (+ 12 (* 4 (ceiling n 4)))))
                   (declare (type u32 d size))
                   ;; a connected receiver takes its peer's alone
                   (when (and (< d +loopnet-sockets+) (= (aref *ln-state* d) 2)
                              (or (/= (aref *ln-pport* d) (aref *ln-port* s))
                                  (/= (aref *ln-paddr* d) +loopnet-loopback+)))
                     (setq d +loopnet-sockets+))
                   (when (and (< d +loopnet-sockets+) (<= size (ln-room d)))
                     (ln-word-put d n)
                     (ln-word-put d +loopnet-loopback+)
                     (ln-word-put d (aref *ln-port* s))
                     (ln-put d src n)
                     (setf (aref *ln-count* d) (+ (aref *ln-count* d) (- size 12 n)))
                     (ln-changed)))
                 n)))))

(defun loopnet-recv (s dst n peek)
  "at most N bytes for socket S into guest address DST, left in its ring when PEEK is 1 -> the bytes
   read. A stream: 0 once the other end is done sending or S's reading is shut; ENOTCONN when S is not
   connected, ECONNRESET when the connection was dropped, EAGAIN when nothing came yet. Datagrams: the
   first datagram, its sender in *LOOPNET-ADDR* and *LOOPNET-PORT*, what N leaves out of it lost; EAGAIN
   when none came"
  (declare (type u32 s dst n peek))
  (if (= (aref *ln-type* s) +loopnet-stream+)
      (cond ((/= (aref *ln-state* s) 2) (ln-fail +e-notconn+))
            ((= (aref *ln-shut-rd* s) 1) 0)
            ((> (aref *ln-count* s) 0)
             (let ((m (min n (aref *ln-count* s))))
               (declare (type u32 m))
               (ln-peek s dst 0 m)
               (unless (= peek 1) (ln-drop s m) (ln-changed))
               (setq *loopnet-addr* (aref *ln-paddr* s) *loopnet-port* (aref *ln-pport* s))
               m))
            ((= (aref *ln-reset* s) 1) (setf (aref *ln-reset* s) 0) (ln-fail +e-connreset+))
            ((= (aref *ln-eof* s) 1) 0)
            (t (ln-fail +e-again+)))
      (if (= (aref *ln-count* s) 0)
          (ln-fail +e-again+)
          (let* ((size (ln-word s 0)) (m (min n size)))
            (declare (type u32 size m))
            (setq *loopnet-addr* (ln-word s 4) *loopnet-port* (ln-word s 8))
            (ln-peek s dst 12 m)
            (unless (= peek 1) (ln-drop s (+ 12 (* 4 (ceiling size 4)))))
            m))))

(defun loopnet-shutdown (s how)
  "stream socket S's reading (HOW 0), sending (1) or both (2) shut -> 0; ENOTCONN when it is not
   connected, EINVAL for another HOW"
  (declare (type u32 s how))
  (cond ((> how 2) (ln-fail +e-inval+))
        ((/= (aref *ln-state* s) 2) (ln-fail +e-notconn+))
        (t (unless (= how 1) (setf (aref *ln-shut-rd* s) 1))
           (unless (= how 0)
             (setf (aref *ln-shut-wr* s) 1)
             (let ((p (aref *ln-peer* s))) (declare (type u32 p)) (when (< p +loopnet-sockets+) (setf (aref *ln-eof* p) 1))))
           (ln-changed)
           0)))

(defun loopnet-close (s)
  "socket S closed: a stream's other end reads to its end; the connections waiting in a listener's
   backlog dropped, each one's client reset -> 0"
  (declare (type u32 s))
  (let ((p (aref *ln-peer* s)))
    (declare (type u32 p))
    (when (and (= (aref *ln-type* s) +loopnet-stream+) (< p +loopnet-sockets+) (= (aref *ln-used* p) 1))
      (setf (aref *ln-eof* p) 1 (aref *ln-peer* p) +loopnet-sockets+))
    (when (= (aref *ln-state* s) 1)
      (dotimes (i +loopnet-sockets+)
        (when (and (= (aref *ln-used* i) 1) (= (aref *ln-state* i) 3) (= (aref *ln-listener* i) s))
          (let ((c (aref *ln-peer* i)))
            (declare (type u32 c))
            (when (< c +loopnet-sockets+) (setf (aref *ln-reset* c) 1 (aref *ln-eof* c) 1 (aref *ln-peer* c) +loopnet-sockets+)))
          (setf (aref *ln-used* i) 0))))
    (setf (aref *ln-used* s) 0)
    (ln-changed))
  0)

(defun loopnet-pending (s)
  "the bytes a recv of socket S would read now: a stream's held bytes, the size of the first datagram"
  (declare (type u32 s))
  (cond ((= (aref *ln-count* s) 0) 0)
        ((= (aref *ln-type* s) +loopnet-dgram+) (ln-word s 0))
        (t (aref *ln-count* s))))

(defun loopnet-poll (s)
  "what socket S could do now, as bits: 1 read (bytes, a datagram, a connection to accept, or the end),
   2 write, 4 the other end gone (hang-up)"
  (declare (type u32 s))
  (let ((p (aref *ln-peer* s)) (r 0))
    (declare (type u32 p r))
    (if (= (aref *ln-type* s) +loopnet-dgram+)
        (setq r (logior 2 (if (> (aref *ln-count* s) 0) 1 0)))
        (case (aref *ln-state* s)
          (1 (when (> (ln-waiting s) 0) (setq r 1)))
          (2 (when (or (> (aref *ln-count* s) 0) (= (aref *ln-eof* s) 1) (= (aref *ln-shut-rd* s) 1)
                       (= (aref *ln-reset* s) 1))
               (setq r (logior r 1)))
             (when (and (< p +loopnet-sockets+) (= (aref *ln-shut-wr* s) 0) (> (ln-room p) 0)) (setq r (logior r 2)))
             (when (or (= (aref *ln-eof* s) 1) (= (aref *ln-reset* s) 1)) (setq r (logior r 4))))))
    r))
