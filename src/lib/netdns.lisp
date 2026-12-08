;;;; netdns.lisp - the network state's names: the addresses of a host name, and the name of an address.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; The blocked domains are ScarletNX's src/nx/hle/services/network/abi/blocked_hosts.inc ([SCARLETNX]), from
;;;; Eden's blockedDomains (src/core/hle/service/sockets/sfdnsres.cpp):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project, GPL-3.0-or-later
;;;;
;;;; What a machine's resolver (Horizon's sfdnsres) asks. The name is in
;;;; *NET-NAME* (*NET-NAME-LEN* bytes), and NET-RESOLVE gives its IPv4
;;;; addresses in *NET-ADDRS* (each as a u32, 127.0.0.1 is #x7F000001), or a
;;;; getaddrinfo error in FreeBSD's numbers (EAI_AGAIN is 2), as the console's
;;;; resolver reports them:
;;;;
;;;;   * a blocked domain or a name under it (the console's own servers, and
;;;;     servers that ban or break an emulated console) is EAI_AGAIN, as on a
;;;;     console that cannot reach them, said once;
;;;;   * a dotted IPv4 address (inet_pton's form) is itself, and `localhost'
;;;;     is 127.0.0.1, on each mode;
;;;;   * another name asks the host's resolver on `--net host' (a build with
;;;;     net-host), and is EAI_AGAIN on `loop', `off' and `lan', as on a
;;;;     console with no connection. `lan' sends no query out of the LAN.
;;;;
;;;; The host's resolver (getaddrinfo) waits for its answer: it is the one
;;;; host call of the state that can wait. The console resolves IPv4 alone.
;;;; NET-RNAME gives the name of an address: `localhost' for 127.0.0.0/8, the
;;;; host's reverse lookup on `host', none on the others.

(in-package :lib)

;; getaddrinfo's errors, FreeBSD's (ScarletNX's abi/gai.inc)
(defconstant +eai-again+ 2)
(defconstant +eai-fail+ 4)
(defconstant +eai-nodata+ 7)
(defconstant +eai-noname+ 8)
(defconstant +eai-service+ 9)
;; getaddrinfo's flags, FreeBSD's
(defconstant +ai-passive+ 1)
(defconstant +ai-canonname+ 2)
(defconstant +ai-numerichost+ 4)

(defconstant +net-names+ 16)          ; the most addresses of one name
(defconstant +net-name-max+ 256)      ; the bytes of a name, with its end

(defmacro define-net-bytes (name &rest strings)
  "NAME, a byte array of STRINGS, each ended by a zero, then one zero more"
  (let ((bytes nil))
    (dolist (s strings)
      (dotimes (i (length s)) (push (char-code (char s i)) bytes))
      (push 0 bytes))
    (push 0 bytes)
    (setq bytes (nreverse bytes))
    `(progn (declaim (type (simple-array (unsigned-byte 8) (,(length bytes))) ,name))
            (defparameter ,name (make-array ,(length bytes) :element-type '(unsigned-byte 8)
                                                            :initial-contents ',bytes)))))

;; the names sfdnsres does not resolve, each domain and the names under it
(define-net-bytes *net-blocked*
  "nintendo.net" "nintendo.es" "nintendowifi.net" "nintendo-europe.com" "nintendo.com.hk" "nintendo.com.au"
  "nintendo.co.kr" "nintendo.co.uk" "nintendo.co.jp" "nintendo.co.nz" "nintendo.co.za" "nintendo.com"
  "nintendo.jp" "nintendo.tw" "nintendo.at" "nintendo.be" "nintendo.dk" "nintendo.de" "nintendo.fi"
  "nintendo.fr" "nintendo.gr" "nintendo.hu" "nintendo.it" "nintendo.nl" "nintendo.no" "nintendo.pt"
  "nintendo.ru" "nintendo.ch" "nintendo.se" "nintendoswitch.com.cn" "nintendoswitch.com"
  "phoenix-api.wbagora.com" "battle.net" "microsoft.com" "mojang.com" "xboxlive.com" "api.epicgames.dev"
  "minecraftservices.com" "508223012e5a5ff19f30a391b2bdadc0.my.2k.com")
(define-net-bytes *net-localhost* "localhost")

(declaim (type (simple-array (unsigned-byte 8) (256)) *net-name*)
         (type (simple-array (unsigned-byte 32) (16)) *net-addrs*)
         (type u32 *net-name-len* *net-naddr* *net-dns-ea*))
(defparameter *net-name* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *net-name-len* 0)
(defparameter *net-addrs* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *net-naddr* 0)
(defparameter *net-dns-ea* 0)        ; the name, then the host's addresses, in the staging area

;;; ---- the reference: a host whose resolver has no server ------------------------------------------

(declaim (notinline host-net-resolve host-net-rname)) ; a test gives its own resolver (dnshost.lisp)
(defhost host-net-resolve ((ea u32) (n u32) (out u32) (max u32)) s32
  (- +eai-again+))

(defhost host-net-rname ((a4 u32) (out u32) (max u32)) s32
  (- +eai-noname+))

;;; ---- the names ----------------------------------------------------------------------------------

(defun net-lower (c)
  (declare (type u32 c))
  (if (and (>= c 65) (<= c 90)) (+ c 32) c))

(defun net-name-under-p (start k n)
  "T when the first N bytes of the name are the K bytes of a table at START, or a name under it"
  (declare (type u32 start k n))
  (and (>= n k)
       (or (= n k) (= (aref *net-name* (- n k 1)) 46))
       (let ((same t))
         (dotimes (i k same)
           (unless (= (net-lower (aref *net-name* (+ (- n k) i))) (aref *net-blocked* (+ start i)))
             (setq same nil))))))

(defun net-name-blocked-p ()
  "T when the name is a blocked domain or a name under it (the dots at its end left out, as a resolver does)"
  (let ((n *net-name-len*) (start 0) (found nil))
    (declare (type u32 n start))
    (loop (if (and (> n 0) (= (aref *net-name* (- n 1)) 46)) (setq n (- n 1)) (return)))
    (loop (when (= (aref *net-blocked* start) 0) (return))
          (let ((k 0))
            (declare (type u32 k))
            (loop (if (= (aref *net-blocked* (+ start k)) 0) (return) (setq k (+ k 1))))
            (when (net-name-under-p start k n) (setq found t))
            (setq start (+ start k 1))))
    found))

(defun net-name-localhost-p ()
  (and (= *net-name-len* 9)
       (let ((same t))
         (dotimes (i 9 same)
           (unless (= (net-lower (aref *net-name* i)) (aref *net-localhost* i)) (setq same nil))))))

(defun net-name-ipv4 ()
  "the name as a dotted IPv4 address (four decimal parts of 0 to 255, no zero before a digit, as inet_pton
   takes it) -> the address, or #x100000000 when it is not one"
  (let ((a 0) (part 0) (digits 0) (parts 0) (bad nil))
    (declare (type (unsigned-byte 64) a) (type u32 part digits parts))
    (dotimes (i *net-name-len*)
      (let ((c (aref *net-name* i)))
        (declare (type u32 c))
        (cond ((and (>= c 48) (<= c 57))
               (when (and (= digits 1) (= part 0)) (setq bad t))
               (setq part (+ (* part 10) (- c 48)) digits (+ digits 1))
               (when (> part 255) (setq bad t part 0)))
              ((and (= c 46) (> digits 0) (< parts 3))
               (setq a (logior (ash a 8) part) parts (+ parts 1) part 0 digits 0))
              (t (setq bad t)))))
    (if (or bad (/= parts 3) (= digits 0))
        #x100000000
        (logior (ash a 8) part))))

(defun net-dns-stage ()
  "the staging area of the host's resolver -> its guest address, 0 when there is no room"
  (when (= *net-dns-ea* 0) (setq *net-dns-ea* (stage-alloc (+ +net-name-max+ (* 4 +net-names+)))))
  *net-dns-ea*)

(defun net-resolve-host ()
  "the name, asked of the host's resolver -> 0, or a getaddrinfo error"
  (build-case
    (:net-host
      (let ((ea (net-dns-stage)))
        (declare (type u32 ea))
        (if (= ea 0)
            +eai-fail+
            (progn
              (dotimes (i *net-name-len*) (mem-write 8 (+ ea i) (aref *net-name* i)))
              (let ((r (net-host-call (host-net-resolve ea *net-name-len* (+ ea +net-name-max+) +net-names+))))
                (declare (type s32 r))
                (if (< r 0)
                    (- r)
                    (if (= r 0)
                        +eai-nodata+
                        (progn
                          (setq *net-naddr* (min r +net-names+))
                          (dotimes (k *net-naddr*)
                            (let ((a 0) (b (+ ea +net-name-max+ (* 4 k))))
                              (declare (type u32 a b))
                              (dotimes (i 4) (setq a (logior (ash a 8) (mem-read 8 (+ b i)))))
                              (setf (aref *net-addrs* k) a)))
                          0))))))))
    (t +eai-again+)))

(defun net-resolve (flags service)
  "the IPv4 addresses of the name, for getaddrinfo's FLAGS (FreeBSD's AI_ bits) with a service (SERVICE 1) or
   none (0), into *NET-ADDRS* -> 0, or a getaddrinfo error"
  (declare (type u32 flags service))
  (setq *net-naddr* 0)
  (let ((v4 (net-name-ipv4)))
    (declare (type (unsigned-byte 64) v4))
    (cond ((= *net-name-len* 0)
           (if (= service 0)
               +eai-noname+
               (progn (setf (aref *net-addrs* 0) (if (logbitp 0 flags) 0 #x7F000001) *net-naddr* 1) 0)))
          ((net-name-blocked-p)
           (when (net-say-once 5)
             (host-write-string "net: a blocked name (the console's servers and others that refuse an emulated console): EAI_AGAIN")
             (host-newline))
           +eai-again+)
          ((< v4 #x100000000) (setf (aref *net-addrs* 0) v4 *net-naddr* 1) 0)
          ((logbitp 2 flags) +eai-noname+)
          ((net-name-localhost-p) (setf (aref *net-addrs* 0) #x7F000001 *net-naddr* 1) 0)
          ((= *net-mode* +net-mode-host+) (net-resolve-host))
          (t +eai-again+))))

(defun net-rname (a4)
  "the name of address A4 into *NET-NAME* -> 0, or a getaddrinfo error"
  (declare (type u32 a4))
  (cond ((= (ash a4 -24) 127)
         (dotimes (i 9) (setf (aref *net-name* i) (aref *net-localhost* i)))
         (setq *net-name-len* 9)
         0)
        ((= *net-mode* +net-mode-host+)
         (build-case
           (:net-host
             (let ((ea (net-dns-stage)))
               (declare (type u32 ea))
               (if (= ea 0)
                   +eai-fail+
                   (let ((r (net-host-call (host-net-rname a4 ea (- +net-name-max+ 1)))))
                     (declare (type s32 r))
                     (if (< r 0)
                         (- r)
                         (progn (setq *net-name-len* (min r (- +net-name-max+ 1)))
                                (dotimes (i *net-name-len*) (setf (aref *net-name* i) (mem-read 8 (+ ea i))))
                                0))))))
           (t +eai-noname+)))
        (t +eai-noname+)))
