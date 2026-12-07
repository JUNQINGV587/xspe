;;;; net.lisp - nifm and sfdnsres: the connection and the resolver of a console with no network.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/network/nifm.c and dns.c, and
;;;; the texts of src/common/network/abi/gai.inc ([SCARLETNX]), which are
;;;; ported from Eden (src/core/hle/service/nifm/nifm.cpp,
;;;; src/core/hle/service/sockets/sfdnsres.cpp, sockets_translate.cpp,
;;;; branch lizzie/refactor-networking-12):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project, GPL-3.0-or-later
;;;; SPDX-FileCopyrightText: Copyright 2018 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interfaces are nifm.swipc's and dns.swipc's (copies of ScarletNX's,
;;;; here; src/sys/horizon/ipc/gen/ifaces.lisp). The kit has no network:
;;;; ScarletNX's answers with its network option off are the model, as in
;;;; bsd.lisp. A game sees a console with no connection, and nothing waits.
;;;;
;;;;   * nifm:u, nifm:a, nifm:s: CreateGeneralService(Old) gives an
;;;;     IGeneralService. CreateRequest gives an IRequest that is never
;;;;     accepted: its state is Invalid (1) before and after Submit, its
;;;;     result NoInternetConnection, and its state event starts signaled,
;;;;     so the SDK reads the refusal at once. GetAppletInfo names the
;;;;     network connection applet (0x0F) in the foreground, with an empty
;;;;     list (a u32 of ~0) when its buffer holds 4 bytes. The queries of the
;;;;     connection (the profile, the IP address and configuration, the
;;;;     status) are NoInternetConnection. Wireless and Ethernet are off, and
;;;;     no request is accepted. GetClientId writes 1. A scan request's
;;;;     event is signaled: the scan is over, and it found nothing.
;;;;   * sfdnsres: a name needs a server, which a console offline cannot
;;;;     reach: EAI_AGAIN, its netdb error TRY_AGAIN. Only a dotted IPv4
;;;;     number (as inet_pton reads it) and "localhost" resolve, as the
;;;;     host's resolver gives them: the hostent (the name, no aliases,
;;;;     AF_INET, 4, one address) and the addrinfo list, in libnx's layout
;;;;     (big-endian fields; the port and the address passed through htonl
;;;;     once more). The list has an entry for each socket type the hints
;;;;     allow, as glibc gives them, TCP first and UDP last (ScarletNX's
;;;;     order): stream and TCP, raw (when no service is named), datagram
;;;;     and UDP. No host and no service: EAI_NONAME. A numeric service is
;;;;     the port. A named one needs the host's services database, which
;;;;     the kit does not read: EAI_SERVICE (netdb success, errno EINVAL,
;;;;     as ScarletNX maps it). The canonical name, with AI_CANONNAME, is
;;;;     the text asked for. GetHostByAddr: 127.0.0.1 is "localhost", any
;;;;     other HOST_NOT_FOUND. The error texts: the netdb ones of dns.c and
;;;;     the gai ones of gai.inc (bionic's). A cancel handle is 1: a request
;;;;     ends before a cancel could come.
;;;;
;;;; Not here: ssl and nsd (a game's TLS needs a connected socket first, and
;;;; bsd gives none), and the online half of each.

(in-package :sys.horizon.service)

(defconstant nifm-request-invalid 1)              ; nn::nifm::RequestState: refused, or not submitted
(defconstant nifm-applet-net-connect #x0F)        ; nn::applet::AppletId
(defconstant net-eai-again 2)
(defconstant net-eai-noname 8)
(defconstant net-eai-service 9)
(defconstant net-eai-socktype 10)
(defconstant net-netdb-success 0)
(defconstant net-netdb-host-not-found 1)
(defconstant net-netdb-try-again 2)
(defconstant net-ai-passive 1)                    ; FreeBSD's AI_ flags, Horizon's too
(defconstant net-ai-canonname 2)
(defconstant net-ai-numerichost 4)
(defconstant net-ai-numericserv 8)
(defconstant net-addrinfo-magic #xBEEFCAFE)
(defconstant net-name-max 256)

;; texts, each NUL-terminated, in one byte table, and where each starts
(defmacro def-net-texts (bytes starts &rest texts)
  (let ((all (loop for s in texts append (append (map 'list #'char-code s) (list 0))))
        (at (let ((p 0)) (loop for s in texts collect p do (incf p (+ (length s) 1))))))
    `(progn
       (declaim (type (simple-array (unsigned-byte 8) (,(length all))) ,bytes)
                (type (simple-array (unsigned-byte 32) (,(length at))) ,starts))
       (defparameter ,bytes (make-array ,(length all) :element-type '(unsigned-byte 8) :initial-contents ',all))
       (defparameter ,starts (make-array ,(length at) :element-type '(unsigned-byte 32) :initial-contents ',at)))))

;; netdb errors 0 to 4, then the text of any other
(def-net-texts *net-netdb-text* *net-netdb-at*
  "Resolver Error 0 (no error)" "Unknown host" "Host name lookup failure" "Unknown server error"
  "No address associated with name" "Unknown resolver error")

;; EAI_ errors 0 to 14, then the text of any other
(def-net-texts *net-gai-text* *net-gai-at*
  "Success" "Address family for hostname not supported" "Temporary failure in name resolution"
  "Invalid value for ai_flags" "Non-recoverable failure in name resolution" "ai_family not supported"
  "Memory allocation failure" "No address associated with hostname"
  "hostname nor servname provided, or not known" "servname not supported for ai_socktype"
  "ai_socktype not supported" "System error returned in errno" "Invalid value for hints"
  "Resolved protocol is unknown" "Argument buffer overflow" "Unknown error")

(def-net-texts *net-localhost* *net-localhost-at* "localhost")

;;; ---- nifm: no connection ------------------------------------------------------------------------

;; an object of IFACE out into VAR -> the result
(defmacro net-give (var iface)
  (let ((o (gensym "OBJ")))
    `(let ((,o (obj-new (iface-of ,iface) (aref *obj-name* self))))
       (declare (type (unsigned-byte 32) ,o))
       (if (= ,o obj-max)
           rc-out-of-handles
           (progn (setf (aref *obj-data* ,o) 0) (setq ,var (+ ,o 1)) rc-ok)))))

;; an event for one handle into VAR, signaled when SIGNALED is 1 -> the result
(defmacro net-event (var signaled)
  `(progn (setq ,var (event-give ,signaled)) (if (= ,var 0) rc-out-of-handles rc-ok)))

(defservice nifmsvc "nn::nifm::detail::IStaticService"
  (create-general-service-old (net-give service "nn::nifm::detail::IGeneralService"))
  (create-general-service (net-give service "nn::nifm::detail::IGeneralService")))

(defservice nifmgen "nn::nifm::detail::IGeneralService"
  (get-client-id (when (and (/= client-id 0) (>= client-id-size 4)) (ww32 client-id 1)) rc-ok)
  (create-scan-request (net-give request "nn::nifm::detail::IScanRequest"))
  (create-request (net-give request "nn::nifm::detail::IRequest"))
  (get-current-network-profile rc-nifm-no-internet)
  (get-current-ip-address rc-nifm-no-internet)
  (get-current-ip-config-info rc-nifm-no-internet)
  (is-wireless-communication-enabled (setq enabled 0) rc-ok)
  (get-internet-connection-status rc-nifm-no-internet)
  (is-ethernet-communication-enabled (setq enabled 0) rc-ok)
  (is-any-internet-request-accepted (setq accepted 0) rc-ok)
  (is-any-foreground-request-accepted (setq accepted 0) rc-ok))

(defservice nifmscan "nn::nifm::detail::IScanRequest"
  (get-system-event-readable-handle (net-event event 1)))

(defservice nifmreq "nn::nifm::detail::IRequest"
  (get-request-state (setq state nifm-request-invalid) rc-ok)
  (get-result rc-nifm-no-internet)
  (get-system-event-readable-handles
   (let ((r (net-event state-event 1)))
     (declare (type (unsigned-byte 32) r))
     (if (/= r rc-ok) r (net-event other-event 0))))
  (cancel rc-ok)
  (submit rc-ok)
  (get-applet-info
   (setq applet-id nifm-applet-net-connect library-applet-mode 0 size 0)
   (when (and (/= data 0) (>= data-size 4))
     (ww32 data #xFFFFFFFF)
     (setq size 4))
   rc-ok))

;;; ---- sfdnsres: numbers and localhost only ----------------------------------------------------------

;; the text that a request names, NUL-terminated (at most 255 bytes), and its length
(declaim (type (simple-array (unsigned-byte 8) (256)) *net-name* *net-serv*)
         (type (unsigned-byte 32) *net-name-n* *net-serv-n* *net-addr* *net-port*)
         (type (unsigned-byte 64) *net-out* *net-cap* *net-n*))
(defparameter *net-name* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *net-serv* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *net-name-n* 0)
(defparameter *net-serv-n* 0)
(defparameter *net-addr* 0)  ; the address found, its bytes in network order from the low byte up
(defparameter *net-port* 0)
(defparameter *net-out* 0)   ; the buffer written, its size, and the bytes asked of it so far
(defparameter *net-cap* 0)
(defparameter *net-n* 0)

(defun net-read-text (a n into)
  "the guest's text at A of N bytes into INTO, cut at its NUL or 255 bytes -> its length"
  (declare (type (unsigned-byte 64) a n) (type (simple-array (unsigned-byte 8) (256)) into))
  (let ((len 0))
    (declare (type (unsigned-byte 32) len))
    (when (/= a 0)
      (loop while (and (< len n) (< len 255) (/= (wr8 (+ a len)) 0))
            do (setf (aref into len) (wr8 (+ a len))) (setq len (+ len 1))))
    (setf (aref into len) 0)
    len))

(defun net-localhost-p ()
  "the name is localhost, in any case"
  (let ((same (if (= *net-name-n* 9) 1 0)))
    (declare (type (unsigned-byte 8) same))
    (dotimes (i 9)
      (when (and (= same 1) (/= (logior (aref *net-name* i) 32) (aref *net-localhost* i))) (setq same 0)))
    (= same 1)))

(defun net-parse-ipv4 ()
  "the name is a dotted IPv4 number, four parts of 0 to 255 with no leading zero (inet_pton) -> 1, and
   *NET-ADDR* holds it, or 0"
  (let ((parts 0) (v 0) (digits 0) (addr 0) (ok 1))
    (declare (type (unsigned-byte 32) parts v digits addr ok))
    (dotimes (i *net-name-n*)
      (let ((c (aref *net-name* i)))
        (declare (type (unsigned-byte 8) c))
        (cond ((and (>= c 48) (<= c 57))
               (when (and (= digits 1) (= v 0)) (setq ok 0))
               (setq v (+ (* v 10) (- c 48)) digits (+ digits 1))
               (when (> v 255) (setq ok 0 v 0)))
              ((and (= c 46) (> digits 0) (< parts 3))
               (setq addr (logior addr (ash v (* 8 parts))) parts (+ parts 1) v 0 digits 0))
              (t (setq ok 0)))))
    (if (and (= ok 1) (= parts 3) (> digits 0))
        (progn (setq *net-addr* (logior addr (ash v 24))) 1)
        0)))

(defun net-host (flags)
  "the address of the name read, as the resolver of a console offline finds it -> 0 or an EAI_ error"
  (declare (type (unsigned-byte 32) flags))
  (cond ((= *net-name-n* 0)
         (setq *net-addr* (if (/= (logand flags net-ai-passive) 0) 0 #x0100007F))
         0)
        ((= (net-parse-ipv4) 1) 0)
        ((/= (logand flags net-ai-numerichost) 0) net-eai-noname)
        ((net-localhost-p) (setq *net-addr* #x0100007F) 0)
        (t net-eai-again)))

(defun net-service (flags)
  "the port of the service read into *NET-PORT* -> 0 or an EAI_ error"
  (declare (type (unsigned-byte 32) flags))
  (setq *net-port* 0)
  (let ((num 1) (v 0))
    (declare (type (unsigned-byte 32) num v))
    (dotimes (i *net-serv-n*)
      (let ((c (aref *net-serv* i)))
        (declare (type (unsigned-byte 8) c))
        (if (and (>= c 48) (<= c 57) (< v 65536)) (setq v (+ (* v 10) (- c 48))) (setq num 0))))
    (cond ((= *net-serv-n* 0) 0)
          ((and (= num 1) (< v 65536)) (setq *net-port* v) 0)
          ((/= (logand flags net-ai-numericserv) 0) net-eai-noname)
          (t net-eai-service))))

(defun net-be32 (a)
  "the big-endian word at A"
  (declare (type (unsigned-byte 64) a))
  (logior (ash (wr8 a) 24) (ash (wr8 (+ a 1)) 16) (ash (wr8 (+ a 2)) 8) (wr8 (+ a 3))))

(defun net-netdb (gai)
  "the netdb error of an EAI_ error (Eden's mapping)"
  (declare (type (unsigned-byte 32) gai))
  (cond ((or (= gai 0) (= gai net-eai-service)) net-netdb-success)
        ((= gai net-eai-again) net-netdb-try-again)
        (t net-netdb-host-not-found)))

(defun net-errno (gai)
  (declare (type (unsigned-byte 32) gai))
  (if (= gai net-eai-service) bsd-einval 0))

;; the output: a field is written only when all of it fits, and the size counts it either way (dns.c's PUT)
(defun net-out-start (a n)
  (declare (type (unsigned-byte 64) a n))
  (setq *net-out* a *net-cap* (if (= a 0) 0 n) *net-n* 0))

(defun net-put-be (v n)
  "the N bytes of V, big-endian"
  (declare (type (unsigned-byte 64) v n))
  (when (<= (+ *net-n* n) *net-cap*)
    (dotimes (i n) (ww8 (+ *net-out* *net-n* i) (ldb (byte 8 (* 8 (- n 1 i))) v))))
  (setq *net-n* (+ *net-n* n)))

(defun net-put-le (v n)
  "the N bytes of V, little-endian: a field in network order passed through htonl once more"
  (declare (type (unsigned-byte 64) v n))
  (when (<= (+ *net-n* n) *net-cap*)
    (dotimes (i n) (ww8 (+ *net-out* *net-n* i) (ldb (byte 8 (* 8 i)) v))))
  (setq *net-n* (+ *net-n* n)))

(defun net-put-name ()
  "the name read, with its NUL"
  (when (<= (+ *net-n* *net-name-n* 1) *net-cap*)
    (dotimes (i (+ *net-name-n* 1)) (ww8 (+ *net-out* *net-n* i) (aref *net-name* i))))
  (setq *net-n* (+ *net-n* *net-name-n* 1)))

(defun net-out-size ()
  (min *net-n* *net-cap*))

(defun net-hostent ()
  "the hostent of the name read and *NET-ADDR*"
  (net-put-name)
  (net-put-be 0 4)                                 ; no aliases
  (net-put-be bsd-af-inet 2)
  (net-put-be 4 2)
  (net-put-be 1 4)                                 ; one address
  (net-put-be *net-addr* 4))                       ; network order reversed: the low byte last

(defun net-by-name (name name-size hostent hostent-size)
  "GetHostByName: the hostent into its buffer -> the EAI_ error"
  (declare (type (unsigned-byte 64) name name-size hostent hostent-size))
  (setq *net-name-n* (net-read-text name name-size *net-name*))
  (net-out-start hostent hostent-size)
  (let ((gai (if (= *net-name-n* 0) net-eai-noname (net-host 0))))
    (declare (type (unsigned-byte 32) gai))
    (when (= gai 0) (net-hostent))
    gai))

(defun net-by-addr (addr addr-size hostent hostent-size)
  "GetHostByAddr: 127.0.0.1 is localhost -> the netdb error"
  (declare (type (unsigned-byte 64) addr addr-size hostent hostent-size))
  (net-out-start hostent hostent-size)
  (if (and (/= addr 0) (>= addr-size 4) (= (wr32 addr) #x0100007F))
      (progn (setq *net-addr* #x0100007F *net-name-n* 9)
             (dotimes (i 10) (setf (aref *net-name* i) (aref *net-localhost* i)))
             (net-hostent)
             net-netdb-success)
      net-netdb-host-not-found))

(defun net-entry (socktype proto canon)
  "one addrinfo of *NET-ADDR* and *NET-PORT*, with the canonical name when CANON is 1"
  (declare (type (unsigned-byte 32) socktype proto canon))
  (net-put-be net-addrinfo-magic 4)
  (net-put-be 0 4)
  (net-put-be bsd-af-inet 4)
  (net-put-be socktype 4)
  (net-put-be proto 4)
  (net-put-be 16 4)                                ; ai_addrlen
  (net-put-be bsd-af-inet 2)
  (net-put-le *net-port* 2)
  (net-put-be *net-addr* 4)                        ; network order reversed: the low byte last
  (net-put-be 0 8)
  (if (= canon 1) (net-put-name) (net-put-be 0 1)))

(defun net-addr-info (host host-size service service-size hints hints-size response response-size)
  "GetAddrInfo: the list into the response -> the EAI_ error"
  (declare (type (unsigned-byte 64) host host-size service service-size hints hints-size response response-size))
  (setq *net-name-n* (net-read-text host host-size *net-name*)
        *net-serv-n* (net-read-text service service-size *net-serv*))
  (net-out-start response response-size)
  (let ((flags 0) (socktype 0) (proto 0))
    (declare (type (unsigned-byte 32) flags socktype proto))
    (when (and (/= hints 0) (>= hints-size 24) (= (net-be32 hints) net-addrinfo-magic))
      (setq flags (net-be32 (+ hints 4)) socktype (net-be32 (+ hints 12)) proto (net-be32 (+ hints 16))))
    (let ((gai (cond ((and (= *net-name-n* 0) (= *net-serv-n* 0)) net-eai-noname)
                     ((> socktype 3) net-eai-socktype)
                     ((and (= socktype bsd-sock-raw) (> *net-serv-n* 0)) net-eai-service)
                     (t (let ((g (net-host flags)))
                          (declare (type (unsigned-byte 32) g))
                          (if (/= g 0) g (net-service flags))))))
          (canon (if (/= (logand flags net-ai-canonname) 0) 1 0)))
      (declare (type (unsigned-byte 32) gai canon))
      (when (= gai 0)
        (let ((n 0))
          (declare (type (unsigned-byte 32) n))
          (when (and (or (= socktype 0) (= socktype bsd-sock-stream)) (or (= proto 0) (= proto 6)))
            (net-entry bsd-sock-stream 6 canon) (setq n (+ n 1)))
          (when (and (or (= socktype 0) (= socktype bsd-sock-raw)) (= proto 0) (= *net-serv-n* 0))
            (net-entry bsd-sock-raw 0 (if (= n 0) canon 0)) (setq n (+ n 1)))
          (when (and (or (= socktype 0) (= socktype bsd-sock-dgram)) (or (= proto 0) (= proto 17)))
            (net-entry bsd-sock-dgram 17 (if (= n 0) canon 0)) (setq n (+ n 1)))
          (if (= n 0)
              (setq gai net-eai-socktype)
              (net-put-be 0 4))))                  ; the list's end
      gai)))

(defmacro net-text (bytes starts k at n)
  "text K of BYTES into the buffer AT of N bytes, cut to it with a NUL last -> success"
  (let ((s (gensym "S")) (i (gensym "I")) (a (gensym "A")) (m (gensym "N")))
    `(let ((,a ,at) (,m ,n))
       (declare (type (unsigned-byte 64) ,a ,m))
       (when (and (/= ,a 0) (> ,m 0))
         (let ((,s (aref ,starts ,k)) (,i 0))
           (declare (type (unsigned-byte 64) ,s ,i))
           (loop while (and (< ,i (- ,m 1)) (/= (aref ,bytes (+ ,s ,i)) 0))
                 do (ww8 (+ ,a ,i) (aref ,bytes (+ ,s ,i))) (setq ,i (+ ,i 1)))
           (ww8 (+ ,a ,i) 0)))
       rc-ok)))

(defservice dns "nn::socket::resolver::IResolver"
  (get-host-by-name-request
   (let ((gai (net-by-name name name-size hostent hostent-size)))
     (declare (type (unsigned-byte 32) gai))
     (setq netdb-error (net-netdb gai) bsd-errno (net-errno gai) size (if (= gai 0) (net-out-size) 0))
     rc-ok))
  (get-host-by-name-request-with-options
   (let ((gai (net-by-name name name-size hostent hostent-size)))
     (declare (type (unsigned-byte 32) gai))
     (setq netdb-error (net-netdb gai) bsd-errno (net-errno gai) size (if (= gai 0) (net-out-size) 0))
     rc-ok))
  (get-host-by-addr-request
   (setq netdb-error (net-by-addr addr addr-size hostent hostent-size)
         size (if (= netdb-error 0) (net-out-size) 0))
   rc-ok)
  (get-host-by-addr-request-with-options
   (setq netdb-error (net-by-addr addr addr-size hostent hostent-size)
         size (if (= netdb-error 0) (net-out-size) 0))
   rc-ok)
  (get-host-string-error-request
   (net-text *net-netdb-text* *net-netdb-at* (if (and (>= error 0) (<= error 4)) error 5) text text-size))
  (get-gai-string-error-request
   (net-text *net-gai-text* *net-gai-at* (if (and (>= error 0) (<= error 14)) error 15) text text-size))
  (get-addr-info-request
   (let ((gai (net-addr-info host host-size service service-size hints hints-size response response-size)))
     (declare (type (unsigned-byte 32) gai))
     (setq gai-error gai bsd-errno (net-errno gai) size (if (= gai 0) (net-out-size) 0))
     rc-ok))
  (get-addr-info-request-with-options
   (let ((gai (net-addr-info host host-size service service-size hints hints-size response response-size)))
     (declare (type (unsigned-byte 32) gai))
     (setq gai-error gai netdb-error (net-netdb gai) bsd-errno (net-errno gai)
           size (if (= gai 0) (net-out-size) 0))
     rc-ok))
  (get-cancel-handle-request (setq cancel-handle 1) rc-ok))
