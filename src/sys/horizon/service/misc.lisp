;;;; misc.lisp - nfp:user, nfc:user, aoc:u and pctl: the small services of a console offline, with no NFC device.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/misc.c ([SCARLETNX]; its
;;;; pctl part as commit 9d371eb8 has it, before ScarletNX answered nn::pctl
;;;; natively), which is ported from Eden (src/core/hle/service/nfc/,
;;;; aoc/addon_content_manager.cpp, aoc/purchase_event_manager.cpp,
;;;; pctl/parental_control_service.cpp):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2018, 2022, 2024 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interfaces are misc.swipc's and pctl.swipc's (copies of ScarletNX's,
;;;; here; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * nfp:user and nfc:user: CreateUserInterface gives an IUser. Its
;;;;     state (the object's data) is 0 until Initialize, 1 after, 0 after
;;;;     Finalize; GetState reads it. There is no device: each command on a
;;;;     device is DeviceNotFound once initialized, else nfp's NfcDisabled or
;;;;     nfc's NfcNotInitialized. GetDeviceState is Finalized (6). NFC is
;;;;     enabled. AttachAvailabilityChangeEvent gives an event that nothing
;;;;     signals.
;;;;   * aoc:u: the program has no add-on content (the kit reads no DLC):
;;;;     the counts are 0, a list from 0 lists nothing and a list from past
;;;;     the end is am's TitleIdNotFound (the offset read unsigned, as the
;;;;     console reads it). The base id: the application's id less its low
;;;;     13 bits, and 0x1000 (the SDK's default, with no control.nacp read);
;;;;     another application's too. The list changed and purchased events
;;;;     are never signaled. PopPurchasedProductInfo: none
;;;;     (NoPurchasedProductInfoAvailable). The contents authorization token
;;;;     needs a network: NoInternetConnection.
;;;;   * pctl, pctl:a, pctl:s, pctl:r: no parental controls set. The
;;;;     commands with no body answer success and zeros: nothing is
;;;;     restricted, the safety level is none and free communication is
;;;;     permitted. Stereo vision is permitted. The play timer's display is
;;;;     NotConfigured (7 in its first byte; zeros read as TimesUp). The
;;;;     events are never signaled.
;;;;
;;;; Results: Switchbrew "Error codes": nfp 115, nfc 127, am 128, ec 164,
;;;; nifm 110.

(in-package :sys.horizon.service)

(defconstant rc-nfp-device-not-found #x8073)       ; 115-64 DeviceNotFound
(defconstant rc-nfp-nfc-disabled #xA073)           ; 115-80 NfcDisabled
(defconstant rc-nfc-device-not-found #x807F)       ; 127-64 DeviceNotFound
(defconstant rc-nfc-not-initialized #x9A7F)        ; 127-77 NfcNotInitialized
(defconstant rc-am-title-id-not-found #x4A80)      ; 128-37 TitleIdNotFound
(defconstant rc-ec-no-purchased-product #x320A4)   ; 164-400 NoPurchasedProductInfoAvailable
(defconstant rc-nifm-no-internet #x2586E)          ; 110-300 NoInternetConnection
(defconstant nfc-finalized 6)                      ; nn::nfp::DeviceState of a device that is not there
(defconstant pctl-play-timer-not-configured 7)

;; an object of IFACE out into VAR -> the result
(defmacro misc-give (var iface)
  (let ((o (gensym "OBJ")))
    `(let ((,o (obj-new (iface-of ,iface) (aref *obj-name* self))))
       (declare (type (unsigned-byte 32) ,o))
       (if (= ,o obj-max)
           rc-out-of-handles
           (progn (setf (aref *obj-data* ,o) 0) (setq ,var (+ ,o 1)) rc-ok)))))

;; a new event for one handle, never signaled, into VAR -> the result
(defmacro misc-event (var)
  `(progn (setq ,var (event-give 0)) (if (= ,var 0) rc-out-of-handles rc-ok)))

;;; ---- nfp and nfc: no device -----------------------------------------------------------------------

(defun nfp-device (self)
  "what an nfp command on a device answers: there is none"
  (declare (type (unsigned-byte 32) self))
  (if (/= (aref *obj-data* self) 0) rc-nfp-device-not-found rc-nfp-nfc-disabled))

(defun nfc-device (self)
  (declare (type (unsigned-byte 32) self))
  (if (/= (aref *obj-data* self) 0) rc-nfc-device-not-found rc-nfc-not-initialized))

(defservice nfpmgr "nn::nfp::detail::IUserManager"
  (create-user-interface (misc-give user "nn::nfp::detail::IUser")))

(defservice nfcmgr "nn::nfc::detail::IUserManager"
  (create-user-interface (misc-give user "nn::nfc::detail::IUser")))

(defservice nfpuser "nn::nfp::detail::IUser"
  (initialize (setf (aref *obj-data* self) 1) rc-ok)
  (finalize (setf (aref *obj-data* self) 0) rc-ok)
  (list-devices (nfp-device self))
  (start-detection (nfp-device self))
  (stop-detection (nfp-device self))
  (mount (nfp-device self))
  (unmount (nfp-device self))
  (open-application-area (nfp-device self))
  (get-application-area (nfp-device self))
  (set-application-area (nfp-device self))
  (flush (nfp-device self))
  (restore (nfp-device self))
  (create-application-area (nfp-device self))
  (get-tag-info (nfp-device self))
  (get-register-info (nfp-device self))
  (get-common-info (nfp-device self))
  (get-model-info (nfp-device self))
  (attach-activate-event (nfp-device self))
  (attach-deactivate-event (nfp-device self))
  (get-state (setq state (aref *obj-data* self)) rc-ok)
  (get-device-state (setq state nfc-finalized) rc-ok)
  (get-npad-id (nfp-device self))
  (get-application-area-size (nfp-device self))
  (attach-availability-change-event (misc-event event))
  (recreate-application-area (nfp-device self))
  (start-detection-with-filter (nfp-device self)))

(defservice nfcuser "nn::nfc::detail::IUser"
  (initialize-old (setf (aref *obj-data* self) 1) rc-ok)
  (finalize-old (setf (aref *obj-data* self) 0) rc-ok)
  (get-state-old (setq state (aref *obj-data* self)) rc-ok)
  (is-nfc-enabled-old (setq enabled 1) rc-ok)
  (initialize (setf (aref *obj-data* self) 1) rc-ok)
  (finalize (setf (aref *obj-data* self) 0) rc-ok)
  (get-state (setq state (aref *obj-data* self)) rc-ok)
  (is-nfc-enabled (setq enabled 1) rc-ok)
  (list-devices (nfc-device self))
  (get-device-state (setq state nfc-finalized) rc-ok)
  (get-npad-id (nfc-device self))
  (attach-availability-change-event (misc-event event))
  (start-detection (nfc-device self))
  (stop-detection (nfc-device self))
  (get-tag-info (nfc-device self))
  (attach-activate-event (nfc-device self))
  (attach-deactivate-event (nfc-device self)))

;;; ---- aoc:u: no add-on content -----------------------------------------------------------------------

(defun aoc-base-id (application)
  "the add-on content base id of APPLICATION: the SDK's default, with no control.nacp read"
  (declare (type (unsigned-byte 64) application))
  (+ (logand application #xFFFFFFFFFFFFE000) #x1000))

(defun aoc-list (offset)
  "a list from OFFSET of no add-on content -> the result"
  (declare (type (signed-byte 32) offset))
  (if (/= offset 0) rc-am-title-id-not-found rc-ok))

(defservice aoc "nn::aocsrv::detail::IAddOnContentManager"
  (count-add-on-content-by-application-id (setq count 0) rc-ok)
  (list-add-on-content-by-application-id (setq out-count 0) (aoc-list offset))
  (count-add-on-content (setq count 0) rc-ok)
  (list-add-on-content (setq out-count 0) (aoc-list offset))
  (get-add-on-content-base-id-by-application-id (setq base-id (aoc-base-id application-id)) rc-ok)
  (get-add-on-content-base-id (setq base-id (aoc-base-id *npdm-title*)) rc-ok)
  (prepare-add-on-content-by-application-id rc-ok)
  (prepare-add-on-content rc-ok)
  (get-add-on-content-list-changed-event (misc-event event))
  (get-add-on-content-list-changed-event-with-process-id (misc-event event))
  (create-ec-purchased-event-manager (misc-give manager "nn::ec::IPurchaseEventManager"))
  (create-permanent-ec-purchased-event-manager (misc-give manager "nn::ec::IPurchaseEventManager"))
  (create-contents-service-manager (misc-give manager "nn::ec::IContentsServiceManager")))

(defservice ecpurchase "nn::ec::IPurchaseEventManager"
  (get-purchased-event-readable-handle (misc-event event))
  (pop-purchased-product-info rc-ec-no-purchased-product)
  (pop-purchased-product-info-with-uid rc-ec-no-purchased-product))

(defservice eccontents "nn::ec::IContentsServiceManager"
  (request-contents-authorization-token rc-nifm-no-internet))

;;; ---- pctl: no parental controls set -------------------------------------------------------------

(defun pctl-play-timer (off)
  "the play timer's display at OFF of the reply as nobody configured it"
  (declare (type (unsigned-byte 32) off))
  (out-put off 8 pctl-play-timer-not-configured)
  (out-put (+ off 8) 8 0)
  (out-put (+ off 16) 8 0)
  rc-ok)

(defservice pctlfactory "nn::pctl::detail::ipc::IParentalControlServiceFactory"
  (create-service (misc-give service "nn::pctl::detail::ipc::IParentalControlService"))
  (create-service-without-initialize (misc-give service "nn::pctl::detail::ipc::IParentalControlService")))

(defservice pctlsvc "nn::pctl::detail::ipc::IParentalControlService"
  (is-stereo-vision-permitted (setq permitted 1) rc-ok)
  (get-synchronization-event (misc-event event))
  (get-play-timer-event-to-request-suspension (misc-event event))
  (get-play-timer-remaining-time-display-info (pctl-play-timer info))
  (unknown1460 (pctl-play-timer info))
  (get-unlinked-event (misc-event event)))
