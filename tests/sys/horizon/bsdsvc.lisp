;; bsd:u and bsd:s (src/sys/horizon/service/bsd.lisp) through sm, on a
;; machine with no network: the registration, the sockets and their
;; refusals, bind and the names, the timeouts, the options, fcntl, and the
;; commands that send and receive. Each "ok" line checks a value against the
;; one ScarletNX's tests/bsd_service.c (at 6954af42) takes from its bsd, or
;; against what ScarletNX answers with its network option off.
(in-package :sys.horizon.ipc)

(defun bsd (h what cmd raw &rest keys)
  "a socket command -> (ret errno), the ret signed"
  (apply #'request 4 cmd raw keys)
  (ask h what 3)
  (list (sext 32 (reply32 0)) (reply32 1)))
;; a buffer in (0x21, AutoSelect) comes as an A descriptor and an empty X one, as the SDK sends a large one
(defun fill (a n b) (dotimes (i n) (ww8 (+ a i) b)))
(defun sockaddr (a family port-be b0 b1 b2 b3)
  "the guest's sockaddr_in at A: FreeBSD's layout"
  (fill a 16 0)
  (ww8 a 16) (ww8 (+ a 1) family) (ww8 (+ a 2) (ldb (byte 8 8) port-be)) (ww8 (+ a 3) (ldb (byte 8 0) port-be))
  (ww8 (+ a 4) b0) (ww8 (+ a 5) b1) (ww8 (+ a 6) b2) (ww8 (+ a 7) b3))
(defun timeval (a sec usec) (ww64 a (ldb (byte 64 0) sec)) (ww64 (+ a 8) (ldb (byte 64 0) usec)))
(defconstant +in+ (+ +buf+ #x1000))
(defconstant +out+ (+ +buf+ #x2000))

(boot)
(defparameter *bsd* (open-service "bsd:u"))

(format t "~%---- the registration~%")
(request 4 0 '(0 0 0 0 0 0 0 0 0 0 #x10000 0) :pid t :copy (list #x77))
(ask *bsd* "RegisterClient" 1)
(check "errno 0" (reply32 0) 0)
(request 4 36 '(0 0 #x1000c 0) :pid t)
(ask *bsd* "RegisterClientOunce" 1)
(check "errno 0" (reply32 0) 0)

(format t "~%---- the sockets~%")
(defparameter *l* (first (bsd *bsd* "Socket(AF_INET, SOCK_STREAM)" 2 '(2 1 0))))
(check "descriptor 0, the lowest free" *l* 0)
(check "bsd:u has no raw TCP sockets: EINVAL" (bsd *bsd* "Socket(AF_INET, SOCK_RAW, TCP)" 2 '(2 3 6)) '(-1 22))
(check "nor raw sockets of protocol 0 (Amberlith's bsd-local): EINVAL" (bsd *bsd* "Socket(AF_INET, SOCK_RAW, 0)" 2 '(2 3 0))
       '(-1 22))
(check "nor seqpacket sockets: EINVAL" (bsd *bsd* "Socket(AF_INET, SOCK_SEQPACKET)" 2 '(2 5 0)) '(-1 22))
(check "raw ICMP is allowed (Eden)" (bsd *bsd* "Socket(AF_INET, SOCK_RAW, ICMP)" 2 '(2 3 1)) '(1 0))
(check "an unknown family: EAFNOSUPPORT" (bsd *bsd* "Socket(AF_UNIX, SOCK_STREAM)" 2 '(1 1 0)) '(-1 97))
(check "UDP on a stream: EPROTONOSUPPORT" (bsd *bsd* "Socket(AF_INET, SOCK_STREAM, UDP)" 2 '(2 1 17)) '(-1 93))
(defparameter *c* (first (bsd *bsd* "Socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK)" 2 (list 2 (logior 1 #x20000000) 0))))
(check "after the others" (> *c* *l*) t)
(check "Fcntl F_GETFL: O_NONBLOCK as the SDK reads it" (logand (first (bsd *bsd* "Fcntl F_GETFL" 20 (list *c* 3 0))) #x800) #x800)
(check "Fcntl F_SETFL 0, then F_GETFL" (progn (bsd *bsd* "Fcntl F_SETFL" 20 (list *c* 4 0))
                                              (bsd *bsd* "Fcntl F_GETFL" 20 (list *c* 3 0)))
       '(0 0))
(check "Fcntl of another command: EINVAL" (bsd *bsd* "Fcntl 99" 20 (list *c* 99 0)) '(-1 22))

(format t "~%---- bind and the names~%")
(sockaddr +in+ 2 0 127 0 0 1)
(check "Bind to 127.0.0.1, port 0" (bsd *bsd* "Bind" 13 (list *l*) :a (list (list +in+ 16)) :x (list (list 0 0 0))) '(0 0))
(check "a second Bind: EINVAL" (bsd *bsd* "Bind again" 13 (list *l*) :a (list (list +in+ 16)) :x (list (list 0 0 0))) '(-1 22))
(fill +out+ 32 #xEE)
(check "GetSockName: 16 bytes" (bsd *bsd* "GetSockName" 16 (list *l*) :b (list (list +out+ 16))) '(0 0))
(check "the length 16" (reply32 2) 16)
(check "16, AF_INET, a port of the kit's (49152), 127.0.0.1"
       (loop for i below 8 collect (wr8 (+ +out+ i))) '(16 2 #xC0 0 127 0 0 1))
(fill +out+ 32 #xEE)
(check "GetSockName into 8 bytes" (bsd *bsd* "GetSockName, 8 bytes" 16 (list *l*) :b (list (list +out+ 8))) '(0 0))
(check "the address cut, and the length cut: 8, the byte after it as it was"
       (list (reply32 2) (wr8 (+ +out+ 4)) (wr8 (+ +out+ 8))) '(8 127 #xEE))
(check "GetPeerName with no peer: ENOTCONN" (bsd *bsd* "GetPeerName" 15 (list *l*) :b (list (list +out+ 16))) '(-1 107))
(sockaddr +in+ 2 0 8 8 8 8)
(check "Bind to an address the console does not have: EADDRNOTAVAIL"
       (bsd *bsd* "Bind 8.8.8.8" 13 (list *c*) :a (list (list +in+ 16)) :x (list (list 0 0 0))) '(-1 99))
(check "Bind with 4 bytes: EINVAL" (bsd *bsd* "Bind, 4 bytes" 13 (list *c*) :a (list (list +in+ 4)) :x (list (list 0 0 0))) '(-1 22))
(check "Listen" (bsd *bsd* "Listen" 18 (list *l* 4)) '(0 0))
(check "SO_ACCEPTCONN reads 1"
       (progn (bsd *bsd* "GetSockOpt SO_ACCEPTCONN" 17 (list *l* #xFFFF 2) :b (list (list +out+ 4))) (wr32 +out+)) 1)
(check "Accept: no client comes, EAGAIN" (bsd *bsd* "Accept" 12 (list *l*) :b (list (list +out+ 16))) '(-1 11))

(format t "~%---- the timeouts and the options~%")
(defparameter *u* (first (bsd *bsd* "Socket(AF_INET, SOCK_DGRAM)" 2 '(2 2 0))))
(timeval +in+ 0 250000)
(check "SO_RCVTIMEO {0, 250000}" (bsd *bsd* "SetSockOpt SO_RCVTIMEO" 21 (list *u* #xFFFF #x1006) :a (list (list +in+ 16)) :x (list (list 0 0 0)))
       '(0 0))
(fill +out+ 32 #xEE)
(bsd *bsd* "GetSockOpt SO_RCVTIMEO" 17 (list *u* #xFFFF #x1006) :b (list (list +out+ 16)))
(check "read back, a timeval of 16 bytes" (list (reply32 2) (wr64 +out+) (wr64 (+ +out+ 8))) '(16 0 250000))
(timeval +in+ 0 1000000)
(check "a tv_usec of a second: EDOM, as a BSD stack answers"
       (bsd *bsd* "SetSockOpt SO_RCVTIMEO {0, 1000000}" 21 (list *u* #xFFFF #x1006) :a (list (list +in+ 16)) :x (list (list 0 0 0))) '(-1 33))
(timeval +in+ -1 0)
(check "a tv_sec before zero: EDOM"
       (bsd *bsd* "SetSockOpt SO_SNDTIMEO {-1, 0}" 21 (list *u* #xFFFF #x1005) :a (list (list +in+ 16)) :x (list (list 0 0 0))) '(-1 33))
(ww32 +in+ 1)
(check "a timeout shorter than a timeval: EINVAL"
       (bsd *bsd* "SetSockOpt SO_RCVTIMEO, 4 bytes" 21 (list *u* #xFFFF #x1006) :a (list (list +in+ 4)) :x (list (list 0 0 0))) '(-1 22))
(check "SO_REUSEADDR" (bsd *bsd* "SetSockOpt SO_REUSEADDR" 21 (list *u* #xFFFF 4) :a (list (list +in+ 4)) :x (list (list 0 0 0))) '(0 0))
(check "Horizon's SO_NN_SHUTDOWN_EXEMPT: accepted"
       (bsd *bsd* "SetSockOpt SO_NN_SHUTDOWN_EXEMPT" 21 (list *u* #xFFFF #x10000) :a (list (list +in+ 4)) :x (list (list 0 0 0))) '(0 0))
(check "an int option of 2 bytes: EINVAL"
       (bsd *bsd* "SetSockOpt SO_BROADCAST, 2 bytes" 21 (list *u* #xFFFF #x20) :a (list (list +in+ 2)) :x (list (list 0 0 0))) '(-1 22))
(check "SO_TYPE: SOCK_DGRAM"
       (progn (bsd *bsd* "GetSockOpt SO_TYPE" 17 (list *u* #xFFFF #x1008) :b (list (list +out+ 4))) (wr32 +out+)) 2)
(check "SO_ERROR: 0"
       (progn (bsd *bsd* "GetSockOpt SO_ERROR" 17 (list *u* #xFFFF #x1007) :b (list (list +out+ 4))) (wr32 +out+)) 0)
(check "an option Horizon does not have: ENOPROTOOPT"
       (bsd *bsd* "GetSockOpt 0x7777" 17 (list *u* #xFFFF #x7777) :b (list (list +out+ 4))) '(-1 92))

(format t "~%---- what goes out and comes in~%")
(ww8 +in+ 7)
(check "Send with no peer: EDESTADDRREQ" (bsd *bsd* "Send" 10 (list *u* 0) :a (list (list +in+ 1)) :x (list (list 0 0 0))) '(-1 89))
(sockaddr (+ +in+ #x100) 2 1234 8 8 8 8)
(check "SendTo off the console: ENETUNREACH"
       (bsd *bsd* "SendTo 8.8.8.8" 11 (list *u* 0) :a (list (list +in+ 1) (list (+ +in+ #x100) 16)) :x (list (list 0 0 0) (list 0 0 1))) '(-1 101))
(sockaddr (+ +in+ #x100) 2 1234 127 0 0 1)
(check "SendTo loopback: sent" (bsd *bsd* "SendTo 127.0.0.1" 11 (list *u* 0) :a (list (list +in+ 1) (list (+ +in+ #x100) 16)) :x (list (list 0 0 0) (list 0 0 1)))
       '(1 0))
(check "Recv: nothing comes, EAGAIN" (bsd *bsd* "Recv" 8 (list *u* 0) :b (list (list +out+ 16))) '(-1 11))
(check "Connect a stream off the console: ENETUNREACH"
       (progn (sockaddr +in+ 2 1234 8 8 8 8) (bsd *bsd* "Connect 8.8.8.8" 14 (list *c*) :a (list (list +in+ 16)) :x (list (list 0 0 0)))) '(-1 101))
(check "Recv on a stream not connected: ENOTCONN" (bsd *bsd* "Recv, stream" 8 (list *c* 0) :b (list (list +out+ 16)))
       '(-1 107))
(check "Close" (bsd *bsd* "Close" 26 (list *c*)) '(0 0))
(check "Close again: EBADF" (bsd *bsd* "Close again" 26 (list *c*)) '(-1 9))
(check "DuplicateSocket on bsd:u: EINVAL" (bsd *bsd* "DuplicateSocket" 27 (list *u* 0 0 0)) '(-1 22))
(check "a command bsd does not have: -1, EOPNOTSUPP" (bsd *bsd* "command 99" 99 '()) '(-1 95))

(format t "~%---- bsd:s~%")
(defparameter *bsds* (open-service "bsd:s"))
(check "a raw socket of protocol 0" (bsd *bsds* "Socket(AF_INET, SOCK_RAW, 0)" 2 '(2 3 0)) '(0 0))
(check "its descriptors are its own: 0 again, and DuplicateSocket gives 1"
       (bsd *bsds* "DuplicateSocket" 27 '(0 0 0 0)) '(1 0))
