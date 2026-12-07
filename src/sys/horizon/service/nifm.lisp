;;;; nifm.lisp - nifm:u, nifm:a and nifm:s: whether the console is connected, from the network state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/network/nifm.c ([SCARLETNX]),
;;;; whose online half is a port of Eden's src/core/hle/service/nifm/nifm.cpp:
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project, GPL-3.0-or-later
;;;; SPDX-FileCopyrightText: Copyright 2018 yuzu Emulator Project, GPL-2.0-or-later
;;;;
;;;; The interfaces are nifm.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * Online or not: the network state's (src/lib/nethost.lisp, NET-IFACE).
;;;;     On `--net off' and `loop' the console is offline. On `lan' and
;;;;     `host' it is online when the host has an interface up that is not
;;;;     loopback, and nifm reports the one with the default route.
;;;;   * Offline: no request is accepted (its state is Invalid, 1, and its
;;;;     result NoInternetConnection), the state event of a new request is
;;;;     signaled already, and the queries of the connection (the address,
;;;;     the profile, the status) fail with NoInternetConnection.
;;;;   * Online: a request is accepted (3) at its Submit, and its state event
;;;;     is signaled. The address, its mask and gateway, and two DNS servers
;;;;     (the host's that are not on 127.0.0.0/8, else 1.1.1.1 and 1.0.0.1)
;;;;     are the host interface's. The profile has an MTU of 1500, an id of
;;;;     two FNV-1a hashes of the interface's name, the name, and Wi-Fi or
;;;;     Ethernet (the name stands for the SSID). The status is the interface's
;;;;     type, 3 bars and Connected (4).
;;;;   * GetAppletInfo: the network connection applet (0x0F) in the
;;;;     foreground, with an empty list of storages (a u32 of FFFFFFFF), as
;;;;     ScarletNX's: that applet closes at once.
;;;;
;;;; Not ported: the airplane_mode setting (it comes with the console's
;;;; settings), the Tracy zones.
;;;;
;;;; Results: Switchbrew "Error codes", module 110 (rc-nifm-no-internet,
;;;; misc.lisp).

(in-package :sys.horizon.service)

(defconstant nifm-req-invalid 1)                   ; nn::nifm::RequestState: Invalid (also NotSubmitted)
(defconstant nifm-req-accepted 3)
(defconstant nifm-max 16)                          ; the requests at once
(defconstant nifm-applet-net-connect #x0F)         ; nn::applet::AppletId
(defconstant nifm-profile-size #x17C)              ; nn::nifm::detail::sf::NetworkProfileData

(declaim (type (simple-array (unsigned-byte 8) (16)) *nifm-used* *nifm-state*)
         (type (simple-array (unsigned-byte 32) (32)) *nifm-ev*)
         (type (simple-array (unsigned-byte 8) (380)) *nifm-buf*))
(defparameter *nifm-used* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *nifm-state* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 1))
(defparameter *nifm-ev* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)) ; 2 a request
(defparameter *nifm-buf* (make-array 380 :element-type '(unsigned-byte 8) :initial-element 0)) ; the profile

;; nifm's part of SERVICES-RESET (hooks.lisp)
(defun nifm-reset ()
  (dotimes (s nifm-max) (setf (aref *nifm-used* s) 0 (aref *nifm-state* s) nifm-req-invalid))
  nil)

;; the last reference to object O went: a request's slot and its two events
(defun nifm-obj-freed (o)
  (declare (type (unsigned-byte 32) o))
  (when (= (aref *obj-iface* o) (iface-of "nn::nifm::detail::IRequest"))
    (let ((s (aref *obj-data* o)))
      (declare (type (unsigned-byte 32) s))
      (when (< s nifm-max)
        (event-unref (aref *nifm-ev* (* 2 s)))
        (event-unref (aref *nifm-ev* (+ (* 2 s) 1)))
        (setf (aref *nifm-used* s) 0))))
  nil)

(defun nifm-online-p ()
  "T when the run is online: the network state has the host's interface, in *NET-IFACE*"
  (= (net-iface) 0))

(defun nifm-ip-config (p)
  "nn::nifm::IpAddressSetting (0xD bytes) then DnsSetting (9) of the host's interface, at P of *NIFM-BUF*"
  (declare (type (unsigned-byte 32) p))
  (dotimes (i #x16) (setf (aref *nifm-buf* (+ p i)) 0))
  (setf (aref *nifm-buf* p) 1)                     ; is_automatic
  (dotimes (i 12) (setf (aref *nifm-buf* (+ p 1 i)) (aref *net-iface* i))) ; the address, mask, gateway
  (setf (aref *nifm-buf* (+ p #xD)) 1)
  ;; a resolver on the host itself (systemd-resolved) means nothing on the console's side: Eden's public ones
  (let ((k 0))
    (declare (type (unsigned-byte 32) k))
    (dotimes (j (min 4 (aref *net-iface* 13)))
      (when (and (< k 2) (/= (aref *net-iface* (+ 16 (* 4 j))) 127))
        (dotimes (i 4) (setf (aref *nifm-buf* (+ p #xE (* 4 k) i)) (aref *net-iface* (+ 16 (* 4 j) i))))
        (setq k (+ k 1))))
    (when (< k 1)
      (dotimes (i 4) (setf (aref *nifm-buf* (+ p #xE i)) 1)))                ; 1.1.1.1
    (when (< k 2)
      (setf (aref *nifm-buf* (+ p #x12)) 1 (aref *nifm-buf* (+ p #x13)) 0
            (aref *nifm-buf* (+ p #x14)) 0 (aref *nifm-buf* (+ p #x15)) 1))) ; 1.0.0.1
  nil)

(defun nifm-name-length ()
  "the bytes of the interface's name, at 32 of *NET-IFACE*"
  (dotimes (i 63 63) (when (= (aref *net-iface* (+ 32 i)) 0) (return i))))

(defun nifm-profile ()
  "nn::nifm::detail::sf::NetworkProfileData of the host's interface, in *NIFM-BUF*"
  (dotimes (i nifm-profile-size) (setf (aref *nifm-buf* i) 0))
  (nifm-ip-config 0)
  (setf (aref *nifm-buf* #xC0) (ldb (byte 8 0) 1500) (aref *nifm-buf* #xC1) (ldb (byte 8 8) 1500)) ; the MTU
  ;; the profile's id: two FNV-1a hashes of the name, as Eden makes it from the SSID
  (let ((n (nifm-name-length)) (h0 #xCBF29CE484222325)
        (h1 (logxor #xCBF29CE484222325 #x9E3779B97F4A7C15)))
    (declare (type (unsigned-byte 32) n) (type (unsigned-byte 64) h0 h1))
    (dotimes (i n)
      (let ((c (aref *net-iface* (+ 32 i))))
        (declare (type (unsigned-byte 8) c))
        (setq h0 (wrap 64 (* (logxor h0 c) #x100000001B3))
              h1 (wrap 64 (* (logxor h1 (logxor c #x5A)) #x100000001B3)))))
    (dotimes (i 8)
      (setf (aref *nifm-buf* (+ #xC2 i)) (ldb (byte 8 (* 8 i)) h0)
            (aref *nifm-buf* (+ #xCA i)) (ldb (byte 8 (* 8 i)) h1)))
    (dotimes (i n) (setf (aref *nifm-buf* (+ #xD2 i)) (aref *net-iface* (+ 32 i))))
    (setf (aref *nifm-buf* #x112) 0                                          ; profile type: user
          (aref *nifm-buf* #x113) (if (= (aref *net-iface* 12) 1) 1 2)      ; Wi-Fi or Ethernet
          (aref *nifm-buf* #x114) 1)                                         ; is_auto_connect
    (when (= (aref *net-iface* 12) 1)                                        ; the name stands for the SSID
      (let ((m (min n #x20)))
        (setf (aref *nifm-buf* #x116) m)
        (dotimes (i m) (setf (aref *nifm-buf* (+ #x117 i)) (aref *net-iface* (+ 32 i))))
        (setf (aref *nifm-buf* #x139) 1))))                                  ; is_secured
  nil)

(defun nifm-request-new (name)
  "a request object with its two events (the state event signaled already when offline) -> its index + 1,
   or 0"
  (declare (type (unsigned-byte 64) name))
  (let ((s (dotimes (i nifm-max nifm-max) (when (= (aref *nifm-used* i) 0) (return i)))))
    (declare (type (unsigned-byte 32) s))
    (if (= s nifm-max)
        (progn (ipc-say 1 "nifm: all " (udec nifm-max) " requests are in use") 0)
        (let ((e0 (event-new (if (nifm-online-p) 0 1))))
          (declare (type (unsigned-byte 32) e0))
          (if (= e0 event-max)
              0
              (let ((e1 (event-new 0)))
                (declare (type (unsigned-byte 32) e1))
                (if (= e1 event-max)
                    (progn (event-unref e0) 0)
                    (let ((o (obj-new (iface-of "nn::nifm::detail::IRequest") name)))
                      (declare (type (unsigned-byte 32) o))
                      (if (= o obj-max)
                          (progn (event-unref e0) (event-unref e1) 0)
                          (progn (setf (aref *obj-data* o) s (aref *nifm-used* s) 1
                                       (aref *nifm-state* s) nifm-req-invalid
                                       (aref *nifm-ev* (* 2 s)) e0 (aref *nifm-ev* (+ (* 2 s) 1)) e1)
                                 (+ o 1)))))))))))

(defmacro nifm-give (var iface)
  "an object of IFACE out into VAR -> the result"
  (let ((o (gensym "OBJ")))
    `(let ((,o (obj-new (iface-of ,iface) (aref *obj-name* self))))
       (declare (type (unsigned-byte 32) ,o))
       (if (= ,o obj-max) rc-out-of-handles (progn (setq ,var (+ ,o 1)) rc-ok)))))

(defservice nifmstatic "nn::nifm::detail::IStaticService"
  (create-general-service-old (nifm-give service "nn::nifm::detail::IGeneralService"))
  (create-general-service (nifm-give service "nn::nifm::detail::IGeneralService")))

(defservice nifmgen "nn::nifm::detail::IGeneralService"
  (get-client-id
   (when (and (/= client-id 0) (>= client-id-size 4)) (ww32 client-id 1))
   rc-ok)
  (create-scan-request (nifm-give request "nn::nifm::detail::IScanRequest"))
  (create-request
   (progn (setq request (nifm-request-new (aref *obj-name* self)))
          (if (= request 0) rc-out-of-handles rc-ok)))
  (get-current-network-profile
   (if (not (nifm-online-p))
       rc-nifm-no-internet
       (progn (nifm-profile)
              (when (/= profile 0)
                (dotimes (i (min profile-size nifm-profile-size)) (ww8 (+ profile i) (aref *nifm-buf* i))))
              rc-ok)))
  (get-current-ip-address
   (if (not (nifm-online-p))
       rc-nifm-no-internet
       (progn (dotimes (i 4) (out-put (+ address i) 1 (aref *net-iface* i))) rc-ok)))
  (get-current-ip-config-info
   (if (not (nifm-online-p))
       rc-nifm-no-internet
       (progn (nifm-ip-config 0)
              (dotimes (i #xD) (out-put (+ ip-setting i) 1 (aref *nifm-buf* i)))
              (dotimes (i 9) (out-put (+ dns-setting i) 1 (aref *nifm-buf* (+ #xD i))))
              rc-ok)))
  (is-wireless-communication-enabled (setq enabled (if (nifm-online-p) 1 0)) rc-ok)
  ;; the interface's type, the signal bars and the state
  (get-internet-connection-status
   (if (not (nifm-online-p))
       rc-nifm-no-internet
       (progn (setq interface-type (if (= (aref *net-iface* 12) 1) 1 2) wifi-strength 3 status 4) rc-ok)))
  (is-ethernet-communication-enabled (setq enabled (if (nifm-online-p) 1 0)) rc-ok)
  (is-any-internet-request-accepted (setq accepted (if (nifm-online-p) 1 0)) rc-ok)
  (is-any-foreground-request-accepted (setq accepted (if (nifm-online-p) 1 0)) rc-ok))

;; a scan that is over at once and found nothing
(defservice nifmscan "nn::nifm::detail::IScanRequest"
  (get-system-event-readable-handle
   (progn (setq event (event-give 1)) (if (= event 0) rc-out-of-handles rc-ok))))

(defservice nifmreq "nn::nifm::detail::IRequest"
  (get-request-state
   (setq state (if (nifm-online-p) (aref *nifm-state* (aref *obj-data* self)) nifm-req-invalid))
   rc-ok)
  (get-result
   (if (and (nifm-online-p) (/= (aref *nifm-state* (aref *obj-data* self)) nifm-req-invalid))
       rc-ok
       rc-nifm-no-internet))
  (get-system-event-readable-handles
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (setq state-event (event-new-handle (aref *nifm-ev* (* 2 s)))
           other-event (event-new-handle (aref *nifm-ev* (+ (* 2 s) 1))))
     (if (or (= state-event 0) (= other-event 0)) rc-out-of-handles rc-ok)))
  (cancel (setf (aref *nifm-state* (aref *obj-data* self)) nifm-req-invalid) rc-ok)
  ;; the host is connected already, so it is accepted at once; offline it is refused at once. The state event
  ;; says so either way
  (submit
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (setf (aref *nifm-state* s) (if (nifm-online-p) nifm-req-accepted nifm-req-invalid))
     (event-signal (aref *nifm-ev* (* 2 s)))
     rc-ok))
  ;; the applet that tells the player why a request was refused: the network connection applet in the
  ;; foreground, with an empty list of storages, a u32 of FFFFFFFF (a list of none when the buffer cannot hold
  ;; it, said once)
  (get-applet-info
   (progn (setq applet-id nifm-applet-net-connect library-applet-mode 0 size 0)
          (if (or (= data 0) (< data-size 4))
              (when (ipc-say-once #x6E1F0000)
                (ipc-say 1 "nifm: GetAppletInfo's buffer holds " (udec data-size)
                         " bytes, under the 4 of an empty list: the list is 0 bytes"))
              (progn (ww32 data #xFFFFFFFF) (setq size 4)))
          rc-ok)))
