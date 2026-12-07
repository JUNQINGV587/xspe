;;;; ldn.lisp - ldn:u, local wireless, for one console alone: the networks it creates, a scan that finds none.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/network/ldn.c and
;;;; src/common/network/net_ldn.c ([SCARLETNX]). Their state machine follows
;;;; Eden (src/core/hle/service/ldn/lan_discovery.cpp,
;;;; user_local_communication_service.cpp) and Ryujinx
;;;; (Services/Ldn/UserServiceCreator, MIT) for the results the console gives:
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2022, 2024 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interfaces are ldn.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * The states (nn::ldn::State): None, Initialized, AccessPointOpened,
;;;;     AccessPointCreated, StationOpened, StationConnected. Each step out of
;;;;     its state is InvalidState; a step that changes the state signals the
;;;;     object's state change event (AttachStateChangeEvent), Initialize and
;;;;     Finalize do not.
;;;;   * The console's address: ScarletNX takes the host's interface, or
;;;;     127.0.0.N with the first free ldn port. The kit has no LAN: an
;;;;     object at Initialize takes the first 127.0.0.N that no other
;;;;     initialized object has, mask 255.0.0.0; its MAC and the network's
;;;;     BSSID are 02:00 and the address's octets.
;;;;   * CreateNetwork: the network of the config, this console as node 0
;;;;     (connected, its name and version), a random session id and an SSID
;;;;     of 32 hex digits (the services' sequence, rand.lisp), channel 6 when
;;;;     the config leaves it to the service, link level 3, type Ldn (2),
;;;;     the advertise data set before. GetNetworkInfo, the latest update
;;;;     (node 0 connected, read once), the security parameter and the config
;;;;     read it back while it is there.
;;;;   * Scan finds no network and Connect joins none: the kit has no other
;;;;     console. A network with no node is InvalidNodeCount, as ScarletNX;
;;;;     another is ConnectFailure (said once), where ScarletNX waits for the
;;;;     host on the LAN.
;;;;
;;;; Not ported: the transport (net_ldn.c: ldn_mitm's protocol on the LAN, an
;;;; Eden room), the ldn and airplane_mode settings (Initialize is never
;;;; refused here), the address of the game's sockets (bsd).
;;;;
;;;; Results: Switchbrew "Error codes", module 203.

(in-package :sys.horizon.service)

(defconstant rc-ldn-advertise-too-large #x14CB)    ; 203-10 AdvertiseDataTooLarge
(defconstant rc-ldn-invalid-node-count #x3CCB)     ; 203-30 InvalidNodeCount
(defconstant rc-ldn-invalid-state #x40CB)          ; 203-32 InvalidState
(defconstant rc-ldn-no-ip-address #x42CB)          ; 203-33 NoIpAddress
(defconstant rc-ldn-invalid-buffer-count #x64CB)   ; 203-50 InvalidBufferCount
(defconstant rc-ldn-connect-failure #x80CB)        ; 203-64 ConnectFailure
(defconstant rc-ldn-invalid-argument #xC0CB)       ; 203-96 InvalidArgument

(defconstant ldn-none 0)
(defconstant ldn-initialized 1)
(defconstant ldn-ap-opened 2)
(defconstant ldn-ap-created 3)
(defconstant ldn-station-opened 4)
(defconstant ldn-station-connected 5)

(defconstant ldn-max 4)                            ; the objects at once
(defconstant ldn-info 1152)                        ; nn::ldn::NetworkInfo's bytes
(defconstant ldn-nodes 8)
(defconstant ldn-advertise-max 384)
(defconstant ldn-user-name 33)
;; NetworkInfo's fields (net_ldn.h's SnxLdnNetworkInfo)
(defconstant ldn-i-session #x10)
(defconstant ldn-i-bssid #x20)
(defconstant ldn-i-ssid-length #x26)
(defconstant ldn-i-ssid #x27)
(defconstant ldn-i-channel #x48)
(defconstant ldn-i-link-level #x4A)
(defconstant ldn-i-network-type #x4B)
(defconstant ldn-i-security #x50)
(defconstant ldn-i-security-mode #x60)
(defconstant ldn-i-node-count-max #x66)
(defconstant ldn-i-node-count #x67)
(defconstant ldn-i-nodes #x68)                     ; 8 nodes of 0x40: ipv4, mac, id, connected, name, version
(defconstant ldn-i-advertise-size #x26A)
(defconstant ldn-i-advertise #x26C)
;; the configs the program sends (Eden's ldn_types.h)
(defconstant ldn-c-user #x44)                      ; CreateNetworkConfig: SecurityConfig, UserConfig, the network
(defconstant ldn-c-network #x78)
(defconstant ldn-p-user #x64)                      ; CreateNetworkConfigPrivate
(defconstant ldn-p-network #x98)

(declaim (type (simple-array (unsigned-byte 8) (4)) *ldn-used* *ldn-state* *ldn-host* *ldn-ip*)
         (type (simple-array (unsigned-byte 32) (4)) *ldn-ev* *ldn-adv-size*)
         (type (simple-array (unsigned-byte 16) (4)) *ldn-reason*)
         (type (simple-array (unsigned-byte 8) (4608)) *ldn-net*)
         (type (simple-array (unsigned-byte 8) (1536)) *ldn-adv*)
         (type (simple-array (unsigned-byte 8) (32)) *ldn-upd*)
         (type (unsigned-byte 8) *ldn-said-connect*))
(defparameter *ldn-used* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ldn-state* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ldn-host* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0)) ; 1: its network is up
(defparameter *ldn-ip* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 1))  ; N of 127.0.0.N
(defparameter *ldn-ev* (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *ldn-adv-size* (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *ldn-reason* (make-array 4 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *ldn-net* (make-array 4608 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ldn-adv* (make-array 1536 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ldn-upd* (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ldn-said-connect* 0)

;; ldn's part of SERVICES-RESET (hooks.lisp)
(defun ldn-reset ()
  (dotimes (s ldn-max)
    (setf (aref *ldn-used* s) 0 (aref *ldn-state* s) ldn-none (aref *ldn-host* s) 0))
  (setq *ldn-said-connect* 0)
  nil)

;; the last reference to object O went: an ldn:u object's slot and its event
(defun ldn-obj-freed (o)
  (declare (type (unsigned-byte 32) o))
  (when (= (aref *obj-iface* o) (iface-of "nn::ldn::detail::IUserLocalCommunicationService"))
    (let ((s (aref *obj-data* o)))
      (declare (type (unsigned-byte 32) s))
      (when (< s ldn-max)
        (event-unref (aref *ldn-ev* s))
        (setf (aref *ldn-used* s) 0 (aref *ldn-state* s) ldn-none (aref *ldn-host* s) 0))))
  nil)

(defun ldn-set-state (s state)
  (declare (type (unsigned-byte 32) s state))
  (setf (aref *ldn-state* s) state)
  (event-signal (aref *ldn-ev* s))
  nil)

(defun ldn-net-put (s off n v)
  "N bytes of V, little-endian, at OFF of slot S's network"
  (declare (type (unsigned-byte 32) s off n) (type (unsigned-byte 64) v))
  (dotimes (i n) (setf (aref *ldn-net* (+ (* s ldn-info) off i)) (ldb (byte 8 (* 8 i)) v)))
  nil)

(defun ldn-net-get (s off)
  (declare (type (unsigned-byte 32) s off))
  (aref *ldn-net* (+ (* s ldn-info) off)))

(defun ldn-ip-octet (s i)
  "octet I (0 first, as written) of slot S's address, 127.0.0.N"
  (declare (type (unsigned-byte 32) s i))
  (case i (0 127) (3 (aref *ldn-ip* s)) (t 0)))

(defun ldn-init (s)
  "Initialize of slot S: from None, the first 127.0.0.N that no other initialized object has, as ScarletNX
   takes the first free ldn port"
  (declare (type (unsigned-byte 32) s))
  (when (= (aref *ldn-state* s) ldn-none)
    (let ((n 1))
      (declare (type (unsigned-byte 32) n))
      (loop (let ((taken nil))
              (dotimes (k ldn-max)
                (when (and (/= k s) (= (aref *ldn-used* k) 1) (/= (aref *ldn-state* k) ldn-none)
                           (= (aref *ldn-ip* k) n))
                  (setq taken t)))
              (if taken (setq n (+ n 1)) (return))))
      (setf (aref *ldn-ip* s) n (aref *ldn-state* s) ldn-initialized (aref *ldn-reason* s) 0)))
  rc-ok)

(defun ldn-current-p (s)
  "1 when slot S has a network to read: AccessPointCreated with its network up"
  (declare (type (unsigned-byte 32) s))
  (and (or (= (aref *ldn-state* s) ldn-ap-created) (= (aref *ldn-state* s) ldn-station-connected))
       (= (aref *ldn-host* s) 1)))

(defun ldn-create (s config user network)
  "slot S's network from the config at the request's address CONFIG (its user name at USER, its network at
   NETWORK past it), this console as node 0 (net_ldn.c's snx_ldn_node_init and snx_ldn_create_network)"
  (declare (type (unsigned-byte 32) s user network) (type (unsigned-byte 64) config))
  (let ((base (* s ldn-info)) (n (+ config network)))
    (declare (type (unsigned-byte 32) base) (type (unsigned-byte 64) n))
    (dotimes (i ldn-info) (setf (aref *ldn-net* (+ base i)) 0))
    (dotimes (i 16) (setf (aref *ldn-net* (+ base i)) (wr8 (+ n i))))   ; the IntentId as the config gives it
    (ldn-net-put s ldn-i-session 8 (rand64))
    (ldn-net-put s (+ ldn-i-session 8) 8 (rand64))
    (let ((a (rand64)) (b (rand64)))
      (declare (type (unsigned-byte 64) a b))
      (dotimes (i 32)
        (let ((d (if (< i 16) (ldb (byte 4 (* 4 i)) a) (ldb (byte 4 (* 4 (- i 16))) b))))
          (setf (aref *ldn-net* (+ base ldn-i-ssid i)) (if (< d 10) (+ 48 d) (+ 87 d)))))) ; 32 hex digits
    (setf (aref *ldn-net* (+ base ldn-i-ssid-length)) 32)
    (setf (aref *ldn-net* (+ base ldn-i-bssid)) 2 (aref *ldn-net* (+ base ldn-i-bssid 1)) 0)
    (dotimes (i 4) (setf (aref *ldn-net* (+ base ldn-i-bssid 2 i)) (ldn-ip-octet s i)))
    (let ((channel (logior (wr8 (+ n #x10)) (ash (wr8 (+ n #x11)) 8))))
      (ldn-net-put s ldn-i-channel 2 (if (= channel 0) 6 channel)))
    (ldn-net-put s ldn-i-link-level 1 3)                ; Excellent
    (ldn-net-put s ldn-i-network-type 1 2)              ; Ldn
    (ldn-net-put s ldn-i-security-mode 1 (wr8 config))
    (ldn-net-put s (+ ldn-i-security-mode 1) 1 (wr8 (+ config 1)))
    (ldn-net-put s ldn-i-node-count-max 1 (wr8 (+ n #x12)))
    (ldn-net-put s ldn-i-node-count 1 1)
    (dotimes (i ldn-nodes) (ldn-net-put s (+ ldn-i-nodes (* i #x40) #xA) 1 i))
    ;; node 0: the address in host order (the last octet first), the MAC, connected, the name, the version
    (dotimes (i 4) (ldn-net-put s (+ ldn-i-nodes i) 1 (ldn-ip-octet s (- 3 i))))
    (dotimes (i 6) (ldn-net-put s (+ ldn-i-nodes 4 i) 1 (aref *ldn-net* (+ base ldn-i-bssid i))))
    (ldn-net-put s (+ ldn-i-nodes #xB) 1 1)
    (dotimes (i (- ldn-user-name 1)) (ldn-net-put s (+ ldn-i-nodes #xC i) 1 (wr8 (+ config user i))))
    (ldn-net-put s (+ ldn-i-nodes #x2E) 1 (wr8 (+ n #x14)))
    (ldn-net-put s (+ ldn-i-nodes #x2F) 1 (wr8 (+ n #x15)))
    ;; the advertise data set before, and node 0's connection to read
    (dotimes (i ldn-advertise-max)
      (setf (aref *ldn-net* (+ base ldn-i-advertise i)) (aref *ldn-adv* (+ (* s ldn-advertise-max) i))))
    (ldn-net-put s ldn-i-advertise-size 2 (aref *ldn-adv-size* s))
    (dotimes (i ldn-nodes) (setf (aref *ldn-upd* (+ (* s ldn-nodes) i)) 0))
    (setf (aref *ldn-upd* (* s ldn-nodes)) 1)
    (setf (aref *ldn-host* s) 1))
  rc-ok)

(defun ldn-create-step (s config user network)
  (declare (type (unsigned-byte 32) s user network) (type (unsigned-byte 64) config))
  (if (/= (aref *ldn-state* s) ldn-ap-opened)
      rc-ldn-invalid-state
      (progn (ldn-create s config user network) (ldn-set-state s ldn-ap-created) rc-ok)))

(defun ldn-scan (s networks-size)
  (declare (type (unsigned-byte 32) s) (type (unsigned-byte 64) networks-size))
  (cond ((< networks-size ldn-info) rc-ldn-invalid-argument)
        ((= (aref *ldn-state* s) ldn-none) rc-ldn-invalid-state)
        (t rc-ok)))                                ; no other console: nothing found

(defservice ldncreator "nn::ldn::detail::IUserServiceCreator"
  (create-user-local-communication-service
   (let ((s (dotimes (i ldn-max ldn-max) (when (= (aref *ldn-used* i) 0) (return i)))))
     (declare (type (unsigned-byte 32) s))
     (if (= s ldn-max)
         (progn (ipc-say 1 "ldn: all " (udec ldn-max) " ldn:u objects are in use") rc-out-of-handles)
         (let ((e (event-new 0)))
           (declare (type (unsigned-byte 32) e))
           (if (= e event-max)
               rc-out-of-handles
               (let ((o (obj-new (iface-of "nn::ldn::detail::IUserLocalCommunicationService") (aref *obj-name* self))))
                 (declare (type (unsigned-byte 32) o))
                 (if (= o obj-max)
                     (progn (event-unref e) rc-out-of-handles)
                     (progn (setf (aref *obj-data* o) s (aref *ldn-used* s) 1 (aref *ldn-state* s) ldn-none
                                  (aref *ldn-host* s) 0 (aref *ldn-ev* s) e (aref *ldn-reason* s) 0
                                  (aref *ldn-adv-size* s) 0)
                            (dotimes (i ldn-advertise-max) (setf (aref *ldn-adv* (+ (* s ldn-advertise-max) i)) 0))
                            (setq service (+ o 1))
                            rc-ok))))))))
  (create-client-process-monitor
   (let ((o (obj-new (iface-of "nn::ldn::detail::IClientProcessMonitor") (aref *obj-name* self))))
     (declare (type (unsigned-byte 32) o))
     (if (= o obj-max) rc-out-of-handles (progn (setq monitor (+ o 1)) rc-ok)))))

(defservice ldnsvc "nn::ldn::detail::IUserLocalCommunicationService"
  (get-state (setq state (aref *ldn-state* (aref *obj-data* self))) rc-ok)
  (get-network-info
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (cond ((not (ldn-current-p s)) rc-ldn-invalid-state)
           ((or (= info 0) (< info-size ldn-info)) rc-ldn-invalid-argument)
           (t (dotimes (i ldn-info) (ww8 (+ info i) (ldn-net-get s i))) rc-ok))))
  (get-ipv4-address
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (= (aref *ldn-state* s) ldn-none)
         rc-ldn-no-ip-address
         (progn (setq address (logior #x7F000000 (aref *ldn-ip* s)) subnet-mask #xFF000000) rc-ok))))
  (get-disconnect-reason (setq reason (sext 16 (aref *ldn-reason* (aref *obj-data* self)))) rc-ok)
  ;; the network's security parameter (its 16 bytes, zeros here) and its session id
  (get-security-parameter
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (not (ldn-current-p s))
         rc-ldn-invalid-state
         (progn (dotimes (i 16)
                  (out-put (+ parameter i) 1 (ldn-net-get s (+ ldn-i-security i)))
                  (out-put (+ parameter 16 i) 1 (ldn-net-get s (+ ldn-i-session i))))
                rc-ok))))
  ;; the IntentId as the network carries it, its channel, its room and node 0's version
  (get-network-config
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (not (ldn-current-p s))
         rc-ldn-invalid-state
         (progn (dotimes (i 16) (out-put (+ config i) 1 (ldn-net-get s i)))
                (out-put (+ config #x10) 1 (ldn-net-get s ldn-i-channel))
                (out-put (+ config #x11) 1 (ldn-net-get s (+ ldn-i-channel 1)))
                (out-put (+ config #x12) 1 (ldn-net-get s ldn-i-node-count-max))
                (out-put (+ config #x14) 1 (ldn-net-get s (+ ldn-i-nodes #x2E)))
                (out-put (+ config #x15) 1 (ldn-net-get s (+ ldn-i-nodes #x2F)))
                rc-ok))))
  (attach-state-change-event
   (progn (setq event (event-new-handle (aref *ldn-ev* (aref *obj-data* self))))
          (if (= event 0) rc-out-of-handles rc-ok)))
  ;; the network and each node's changes since the last read (1 connected), which the read clears
  (get-network-info-latest-update
   (let ((s (aref *obj-data* self)) (count (ash updates-size -3)))
     (declare (type (unsigned-byte 32) s) (type (unsigned-byte 64) count))
     (cond ((or (= updates 0) (= count 0)) rc-ldn-invalid-argument)
           ((> count ldn-nodes) rc-ldn-invalid-buffer-count)
           ((or (= info 0) (< info-size ldn-info)) rc-ldn-invalid-argument)
           ((not (ldn-current-p s)) rc-ldn-invalid-state)
           (t (dotimes (i ldn-info) (ww8 (+ info i) (ldn-net-get s i)))
              (dotimes (i count)
                (ww64 (+ updates (* 8 i)) (aref *ldn-upd* (+ (* s ldn-nodes) i))))
              (dotimes (i ldn-nodes) (setf (aref *ldn-upd* (+ (* s ldn-nodes) i)) 0))
              rc-ok))))
  (scan (setq count 0) (ldn-scan (aref *obj-data* self) networks-size))
  (scan-private (setq count 0) (ldn-scan (aref *obj-data* self) networks-size))
  (open-access-point
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (/= (aref *ldn-state* s) ldn-initialized)
         rc-ldn-invalid-state
         (progn (setf (aref *ldn-reason* s) 0) (ldn-set-state s ldn-ap-opened) rc-ok))))
  (close-access-point
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (and (/= (aref *ldn-state* s) ldn-ap-opened) (/= (aref *ldn-state* s) ldn-ap-created))
         rc-ldn-invalid-state
         (progn (setf (aref *ldn-host* s) 0) (ldn-set-state s ldn-initialized) rc-ok))))
  (create-network (ldn-create-step (aref *obj-data* self) config ldn-c-user ldn-c-network))
  ;; the private form carries the same pieces further in, and addresses that the kit has no use for
  (create-network-private (ldn-create-step (aref *obj-data* self) config ldn-p-user ldn-p-network))
  (destroy-network
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (/= (aref *ldn-state* s) ldn-ap-created)
         rc-ldn-invalid-state
         (progn (setf (aref *ldn-host* s) 0) (ldn-set-state s ldn-ap-opened) rc-ok))))
  (set-advertise-data
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (cond ((> data-size ldn-advertise-max) rc-ldn-advertise-too-large)
           ((= (aref *ldn-state* s) ldn-none) rc-ldn-invalid-state)
           (t (dotimes (i ldn-advertise-max)
                (setf (aref *ldn-adv* (+ (* s ldn-advertise-max) i))
                      (if (and (/= data 0) (< i data-size)) (wr8 (+ data i)) 0)))
              (setf (aref *ldn-adv-size* s) data-size)
              (when (= (aref *ldn-host* s) 1)
                (dotimes (i ldn-advertise-max)
                  (ldn-net-put s (+ ldn-i-advertise i) 1 (aref *ldn-adv* (+ (* s ldn-advertise-max) i))))
                (ldn-net-put s ldn-i-advertise-size 2 data-size))
              rc-ok))))
  (open-station
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (/= (aref *ldn-state* s) ldn-initialized)
         rc-ldn-invalid-state
         (progn (setf (aref *ldn-reason* s) 0) (ldn-set-state s ldn-station-opened) rc-ok))))
  (close-station
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (if (and (/= (aref *ldn-state* s) ldn-station-opened) (/= (aref *ldn-state* s) ldn-station-connected))
         rc-ldn-invalid-state
         (progn (ldn-set-state s ldn-initialized) rc-ok))))
  (connect
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (cond ((or (= info 0) (< info-size ldn-info)) rc-ldn-invalid-argument)
           ((/= (aref *ldn-state* s) ldn-station-opened) rc-ldn-invalid-state)
           ((= (wr8 (+ info ldn-i-node-count)) 0) rc-ldn-invalid-node-count)
           (t (when (= *ldn-said-connect* 0)
                (setq *ldn-said-connect* 1)
                (ipc-say 1 "ldn: the program joins a network, and the kit has no other console: ConnectFailure"))
              rc-ldn-connect-failure))))
  (disconnect
   (if (/= (aref *ldn-state* (aref *obj-data* self)) ldn-station-connected) rc-ldn-invalid-state rc-ok))
  (initialize (ldn-init (aref *obj-data* self)))
  (initialize-with-version (ldn-init (aref *obj-data* self)))
  (finalize
   (let ((s (aref *obj-data* self)))
     (declare (type (unsigned-byte 32) s))
     (setf (aref *ldn-state* s) ldn-none (aref *ldn-host* s) 0)
     rc-ok)))
