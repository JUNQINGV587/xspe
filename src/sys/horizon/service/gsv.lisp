;;;; gsv.lisp - the Switch 2's graphics supervisor (gsv), its sessions, the camera, and the native video's pools.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/gsv.c, native_video.c and
;;;; native_video_core.c ([SCARLETNX] at 6954af42). CalculateNativeImageSize's
;;;; layout is the one ScarletNX takes from Eden's PR #4588 (GPL-2.0-or-later):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;;
;;;; The interfaces are gsv.swipc's and native_video.swipc's (copies of
;;;; ScarletNX's, here; src/sys/horizon/ipc/gen/ifaces.lisp). gsv is a TIPC
;;;; service that has no name: am's ISelfController GetGraphicsSupervisor
;;;; (2000) gives a session to its UserSession (below, with the other
;;;; ISelfController bodies in am.lisp). Only the Switch 2 has command 2000:
;;;; the Switch refuses it by name, UnknownMethodId (params.lisp,
;;;; +AM-GRAPHICS-SUPERVISOR+). Each session below is an object of
;;;; the IPC area; the state of the supervisor is one for the process, as
;;;; ScarletNX keeps it.
;;;;
;;;;   * UserSession: the contexts (create, initialize, destroy) succeed and
;;;;     keep nothing. The sessions: camera (602), syncpoint (202), display
;;;;     (305, vi2's IVi2Session), GPU (497), graphics frame (1121), chat
;;;;     (1202), nvdrv2 (1402: nvdrv's INvDrvServices, whose commands
;;;;     ScarletNX shares with it), and the video decoder's and encoder's
;;;;     contexts (902, 905, 906, 1002). BootNativeMemoryManagement answers
;;;;     attributes 0 (the native memory stays cached), GetPostBootMode 0 (the
;;;;     SDK boots on without command 120).
;;;;   * The native memories: CreateNativeMemory (a size of whole pages, else
;;;;     InvalidSize) gives the handles 1, 2, ... (GSV-HANDLES - 1 at most,
;;;;     then InvalidCurrentMemory); DestroyNativeMemory forgets its size;
;;;;     BindNativeMemory and BindNativeMemoryToCpu keep the CPU address of a
;;;;     memory whose size holds the range, page aligned, in the address space
;;;;     (+ASPACE-BITS+), with a zero offset (else InvalidCurrentMemory).
;;;;     Not checked yet: that the pages are mapped (the kernel has no memory
;;;;     map).
;;;;   * The native images: CreateNativeImage of a live memory gives the
;;;;     handles 1, 2, ..., and a video pool takes COUNT handles together;
;;;;     SetDisplayLayerImage takes a layer and an image made, else
;;;;     InvalidCurrentMemory. CalculateNativeImageSize: 64-byte GOB rows, a
;;;;     block height of 2^p4 rows, times the image count (p16); a preference
;;;;     of another layout, InvalidSize.
;;;;   * The camera's session, as a console with no camera plugged in: its
;;;;     Initialize (3) gives the device 0, Finalize (4) succeeds, GetEvent
;;;;     (21) gives an event nobody signals, and each other command answers
;;;;     the camera's DeviceNotDetected (452-3, 0x7C4), said once.
;;;;   * The GPU session: event ids 0 to 32, each CreateEvent a new event,
;;;;     signaled; address space 1; device type 1; the user partition from
;;;;     0x8000000 to 0xC000000000 and the supervisor's from there to 1 << 40.
;;;;     The KUserWorker session that it gives has no bodies yet (below).
;;;;   * The graphics frame session: Ping echoes the token, the GPU time span
;;;;     is 0 (nothing measures it). Chat: the event id 0, events nobody
;;;;     signals. Syncpoint: Ping echoes. vi2: the notification and session
;;;;     limits 0, the request group limit 7.
;;;;   * The video: the decoder and the encoder initialize and finalize with
;;;;     success; a context's CreateCodec gives a codec session (its data:
;;;;     1 for the encoder's). The image pools (911, 912, 961, 991, and chat's
;;;;     1211, 1212, 1291, which send the same and read the same answers): a
;;;;     preference of an NV12 kind (1, 4: a plane of a byte a pixel and one
;;;;     of half its rows) or of 4 bytes a pixel (2, 3, 5, 6), rows of a
;;;;     pitch of 256 bytes, 16 rows at a time, each image of whole pages;
;;;;     a pool in a bound native memory that holds its COUNT images (1 to
;;;;     256), 32 pools; QueryVideoImage the CPU descriptor of an image.
;;;;     The codec's results are module 111's, 3001 to 3004 (the names are
;;;;     ScarletNX's).
;;;;
;;;; Not ported yet (each a command with no body: a stub, counted and said
;;;; once): the syncpoint cache (BindSyncpointMemory, which needs transfer
;;;; memory) and the syncpoint session's waits, the KUserWorker's GPU
;;;; memories and maps, the native images' GPU maps (426 to 428), the codec's
;;;; commands (the decode waits for the codec step of the plan), the display
;;;; session's displays, clients and presents. A command that no interface
;;;; declares is refused (UnknownMethodId), as ScarletNX's gsv_user_unknown
;;;; and gsv_kuser_unknown do after their log.

(in-package :sys.horizon.service)

(defconstant rc-camera-device-not-detected #x7C4)    ; 452-3 DeviceNotDetected
(defconstant rc-codec-bad-argument #x17726F)         ; 111-3001
(defconstant rc-codec-not-found #x17766F)            ; 111-3003
(defconstant rc-codec-no-room #x17786F)              ; 111-3004

(defconstant gsv-handles 4096)                       ; the native memories and images, each (ScarletNX's GSV_HANDLES)
(defconstant gsv-pools 32)                           ; the video image pools (ScarletNX's NVIDEO_POOLS)

(declaim (type (unsigned-byte 32) *gsv-memories* *gsv-images*)
         (type (simple-array (unsigned-byte 64) (4096)) *gsv-mem-size* *gsv-mem-cpu*)
         (type (simple-array (unsigned-byte 32) (32)) *gsv-pool-first* *gsv-pool-count* *gsv-pool-kind*
               *gsv-pool-extent*))
(defparameter *gsv-memories* 0)                      ; the native memories made: the next is this + 1
(defparameter *gsv-images* 0)                        ; the native images made, the pools' too
(defparameter *gsv-mem-size* (make-array 4096 :element-type '(unsigned-byte 64) :initial-element 0)) ; 0: none
(defparameter *gsv-mem-cpu* (make-array 4096 :element-type '(unsigned-byte 64) :initial-element 0))  ; 0: not bound
(defparameter *gsv-pool-first* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)) ; 0: free
(defparameter *gsv-pool-count* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gsv-pool-kind* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gsv-pool-extent* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0))

;; gsv's part of SERVICES-RESET (hooks.lisp): no memory, image or pool made
(defun gsv-reset ()
  (setq *gsv-memories* 0 *gsv-images* 0)
  (dotimes (i gsv-handles) (setf (aref *gsv-mem-size* i) 0 (aref *gsv-mem-cpu* i) 0))
  (dotimes (i gsv-pools)
    (setf (aref *gsv-pool-first* i) 0 (aref *gsv-pool-count* i) 0 (aref *gsv-pool-kind* i) 0
          (aref *gsv-pool-extent* i) 0))
  nil)

;; a session to a new object of IFACE whose data is DATA, its handle into VAR -> the result
(defmacro gsv-session (var iface &optional (data 0))
  (let ((o (gensym "OBJ")))
    `(let ((,o (obj-new (iface-of ,iface) 0)))
       (declare (type (unsigned-byte 32) ,o))
       (if (= ,o obj-max)
           rc-out-of-handles
           (progn (setf (aref *obj-data* ,o) ,data)
                  (setq ,var (session-new ,o))
                  (if (= ,var 0) rc-out-of-handles rc-ok))))))

;; a new event for one handle into VAR -> the result
(defmacro gsv-event (var signaled)
  `(progn (setq ,var (event-give ,signaled)) (if (= ,var 0) rc-out-of-handles rc-ok)))

(defun gsv-align (v a)
  "V up to a multiple of A, a power of two"
  (declare (type (unsigned-byte 64) v a))
  (wrap 64 (logand (+ v (- a 1)) (lognot (- a 1)))))

;;; ---- the native memories and images ------------------------------------------------------------------------

(defun gsv-memory-p (m)
  "T when M is a native memory's handle, with its size"
  (declare (type (unsigned-byte 32) m))
  (and (> m 0) (< m gsv-handles) (/= (aref *gsv-mem-size* m) 0)))

(defun gsv-bind (m cpu size)
  "native memory M bound to the CPU's pages from CPU, SIZE bytes -> the result"
  (declare (type (unsigned-byte 32) m) (type (unsigned-byte 64) cpu size))
  (let ((end (ash 1 +aspace-bits+)))
    (declare (type (unsigned-byte 64) end))
    (if (and (gsv-memory-p m) (>= (aref *gsv-mem-size* m) size) (/= size 0)
             (= (logand cpu #xFFF) 0) (= (logand size #xFFF) 0) (< cpu end) (<= size (- end cpu)))
        (progn (setf (aref *gsv-mem-cpu* m) cpu) rc-ok)
        rc-invalid-current-memory)))

(defun gsv-images-reserve (count)
  "COUNT native images' handles together -> the first, or 0 when they do not fit"
  (declare (type (unsigned-byte 32) count))
  (let ((first (+ *gsv-images* 1)))
    (declare (type (unsigned-byte 32) first))
    (if (or (= count 0) (> count (- gsv-handles first)))
        0
        (progn (setq *gsv-images* (+ *gsv-images* count)) first))))

(defun gsv-image-size (p)
  "the bytes of the native images the 17 words of preference at P describe, or 0 for a preference of another
   layout"
  (declare (type (unsigned-byte 64) p))
  (let ((zero t))
    (loop for i from 8 below 16 do (unless (= (wr32 (+ p (* 4 i))) 0) (setq zero nil)))
    (let ((kind (wr32 (+ p 4))) (extent (wr32 (+ p 8))) (bh-log (wr32 (+ p 16))) (gobs (wr32 (+ p 20)))
          (fmt (wr32 (+ p 24))) (n (wr32 (+ p 64))))
      (declare (type (unsigned-byte 32) kind extent bh-log gobs fmt n))
      (if (not (and zero (= (wr32 p) 0) (or (= kind 1) (= kind 2)) (= (wr32 (+ p 12)) 0) (>= bh-log 3) (<= bh-log 8)
                    (or (= fmt 1) (= fmt 4)) (= (wr32 (+ p 28)) 1) (/= n 0)))
          0
          (let* ((width (+ (logand extent #xFFFF) 1)) (height (+ (ash extent -16) 1))
                 (rows (gsv-align height (ash 1 bh-log))) (bytes (* gobs 64 rows)))
            (declare (type (unsigned-byte 64) width height rows bytes))
            (if (or (< gobs (ash (+ (* width 4) 63) -6)) (> gobs 4096) (> bytes (floor (ash 1 48) n)))
                0
                (* bytes n)))))))

;;; ---- the video image pools -----------------------------------------------------------------------------------

(defun gsv-nv12-p (kind)
  (declare (type (unsigned-byte 32) kind))
  (or (= kind 1) (= kind 4)))

(defun gsv-video-kind-p (kind)
  (declare (type (unsigned-byte 32) kind))
  (or (gsv-nv12-p kind) (= kind 2) (= kind 3) (= kind 5) (= kind 6)))

(defun gsv-video-pitch (kind extent)
  (declare (type (unsigned-byte 32) kind extent))
  (gsv-align (* (+ (logand extent #xFFFF) 1) (if (gsv-nv12-p kind) 1 4)) 256))

(defun gsv-video-rows (extent)
  (declare (type (unsigned-byte 32) extent))
  (gsv-align (+ (ash extent -16) 1) 16))

(defun gsv-video-chroma-rows (kind extent)
  (declare (type (unsigned-byte 32) kind extent))
  (if (gsv-nv12-p kind) (ash (gsv-video-rows extent) -1) 0))

(defun gsv-video-image-bytes (kind extent)
  "an image's bytes, whole pages: its rows, with an NV12 image's chroma rows after them"
  (declare (type (unsigned-byte 32) kind extent))
  (gsv-align (* (gsv-video-pitch kind extent) (+ (gsv-video-rows extent) (gsv-video-chroma-rows kind extent))) 4096))

(defun gsv-video-preference-p (p count)
  "T when the 16 words of the preference at P and COUNT describe images the pools hold"
  (declare (type (unsigned-byte 64) p) (type (unsigned-byte 32) count))
  (let ((ok (and (= (wr32 p) 0) (> count 0) (<= count 256) (gsv-video-kind-p (wr32 (+ p 4))))))
    (loop for i from 3 below 16 do (unless (= (wr32 (+ p (* 4 i))) 0) (setq ok nil)))
    (and ok (<= (gsv-video-image-bytes (wr32 (+ p 4)) (wr32 (+ p 8))) #xFFFFFFFF))))

(defun gsv-pool-of (image)
  "the pool that holds IMAGE, or GSV-POOLS"
  (declare (type (unsigned-byte 32) image))
  (dotimes (i gsv-pools gsv-pools)
    (let ((f (aref *gsv-pool-first* i)))
      (when (and (/= f 0) (>= image f) (< (- image f) (aref *gsv-pool-count* i))) (return i)))))

(defmacro gsv-requirements (size alignment preference count)
  `(if (not (gsv-video-preference-p ,preference ,count))
       rc-codec-bad-argument
       (progn (setq ,size (* (gsv-video-image-bytes (wr32 (+ ,preference 4)) (wr32 (+ ,preference 8))) ,count)
                    ,alignment 4096)
              rc-ok)))

(defun gsv-pool-create (p count m)
  "a pool of COUNT images of the preference at P in native memory M -> its first image, or the result's
   complement: (lognot rc)"
  (declare (type (unsigned-byte 64) p) (type (unsigned-byte 32) count m))
  (if (not (gsv-video-preference-p p count))
      (wrap 32 (lognot rc-codec-bad-argument))
      (let ((kind (wr32 (+ p 4))) (extent (wr32 (+ p 8))))
        (declare (type (unsigned-byte 32) kind extent))
        (cond ((not (and (gsv-memory-p m) (/= (aref *gsv-mem-cpu* m) 0))) (wrap 32 (lognot rc-codec-not-found)))
              ((< (aref *gsv-mem-size* m) (* (gsv-video-image-bytes kind extent) count))
               (wrap 32 (lognot rc-codec-bad-argument)))
              (t (let ((slot (dotimes (i gsv-pools gsv-pools) (when (= (aref *gsv-pool-first* i) 0) (return i)))))
                   (declare (type (unsigned-byte 32) slot))
                   (let ((first (if (= slot gsv-pools) 0 (gsv-images-reserve count))))
                     (declare (type (unsigned-byte 32) first))
                     (if (= first 0)
                         (wrap 32 (lognot rc-codec-no-room))
                         (progn (setf (aref *gsv-pool-first* slot) first (aref *gsv-pool-count* slot) count
                                      (aref *gsv-pool-kind* slot) kind (aref *gsv-pool-extent* slot) extent)
                                first)))))))))

(defmacro gsv-pool-answer (image form)
  "IMAGE from GSV-POOL-CREATE's FORM -> the result"
  (let ((r (gensym "R")))
    `(let ((,r (gsv-pool-create ,@form)))
       (declare (type (unsigned-byte 32) ,r))
       (if (logbitp 31 ,r) (wrap 32 (lognot ,r)) (progn (setq ,image ,r) rc-ok)))))

(defun gsv-pool-destroy (image)
  "the pool whose first image is IMAGE goes -> the result"
  (declare (type (unsigned-byte 32) image))
  (let ((i (gsv-pool-of image)))
    (declare (type (unsigned-byte 32) i))
    (if (or (= i gsv-pools) (/= (aref *gsv-pool-first* i) image))
        rc-codec-not-found
        (progn (setf (aref *gsv-pool-first* i) 0 (aref *gsv-pool-count* i) 0) rc-ok))))

(defun gsv-cpu-descriptor (image d)
  "IMAGE's CPU descriptor, 16 words, into the reply's data at D -> the result"
  (declare (type (unsigned-byte 32) image d))
  (let ((i (gsv-pool-of image)))
    (declare (type (unsigned-byte 32) i))
    (if (= i gsv-pools)
        rc-codec-not-found
        (let* ((kind (aref *gsv-pool-kind* i)) (extent (aref *gsv-pool-extent* i))
               (pitch (gsv-video-pitch kind extent)) (rows (gsv-video-rows extent))
               (at (* (- image (aref *gsv-pool-first* i)) (gsv-video-image-bytes kind extent))))
          (declare (type (unsigned-byte 32) kind extent) (type (unsigned-byte 64) pitch rows at))
          (dotimes (k 16) (out-put (+ d (* 8 k)) 8 0))
          (out-put d 8 (logior (cond ((gsv-nv12-p kind) #xA) ((or (= kind 2) (= kind 5)) 9) (t 8)) (ash extent 32)))
          (out-put (+ d 8) 8 (wrap 64 (logior at (ash (* pitch rows) 32))))
          (out-put (+ d 16) 8 pitch)
          (when (gsv-nv12-p kind)
            (out-put (+ d 24) 8 (wrap 64 (logior (+ at (* pitch rows))
                                                 (ash (* pitch (gsv-video-chroma-rows kind extent)) 32))))
            (out-put (+ d 32) 8 pitch))
          rc-ok))))

;;; ---- the interfaces -------------------------------------------------------------------------------------------

;; am's ISelfController GetGraphicsSupervisor (2000): on the Switch 2, a session of the supervisor; on the Switch,
;; a command that its console does not have, refused by name (+AM-GRAPHICS-SUPERVISOR+ and *AM-GSV-OTHER*,
;; params.lisp). The machine's constant picks the body when it is made: no run-time test. am.lisp has the other bodies
(defmacro am-graphics-supervisor (var)
  (if (= +am-graphics-supervisor+ 1)
      `(gsv-session ,var "nn::gsv::UserSession")
      `(progn (setq *ipc-unknown* (+ *ipc-unknown* 1))
              (when (ipc-say-once (logior (ash (+ (aref *obj-iface* self) 1) 16) 2000))
                (ipc-say 1 "am: refused: ISelfController cmd 2000 (GetGraphicsSupervisor): " ,*am-gsv-other*
                         " -> UnknownMethodId"))
              rc-sf-unknown-method)))

(defservice amself "nn::am::service::ISelfController"
  (get-graphics-supervisor (am-graphics-supervisor session)))

(defservice gsvu "nn::gsv::UserSession"
  (boot-with-remote-memory rc-ok)
  (set-current-process-handle rc-ok)
  (create-context rc-ok)
  (create-native-memory
   (let ((size (wr64 (+ request 4))))
     (declare (type (unsigned-byte 64) size))
     (cond ((or (= size 0) (/= (logand size #xFFF) 0)) rc-invalid-size)
           ((>= (+ *gsv-memories* 1) gsv-handles) rc-invalid-current-memory)
           (t (setq *gsv-memories* (+ *gsv-memories* 1) memory-handle *gsv-memories*)
              (setf (aref *gsv-mem-size* memory-handle) size (aref *gsv-mem-cpu* memory-handle) 0)
              rc-ok))))
  (destroy-native-memory
   (when (< memory-handle gsv-handles)
     (setf (aref *gsv-mem-size* memory-handle) 0 (aref *gsv-mem-cpu* memory-handle) 0))
   rc-ok)
  (bind-native-memory-to-cpu
   (if (= (wr64 offset) 0) (gsv-bind memory-handle (wr64 address) (wr64 size)) rc-invalid-current-memory))
  (boot-native-memory-management (setq attributes 0) rc-ok)
  (get-post-boot-mode (setq mode 0) rc-ok)
  (create-syncpt-context rc-ok)
  (initialize-syncpt-context (gsv-session session "nn::gsv::SyncptSession"))
  (create-display-context rc-ok)
  (finalize-display-context rc-ok)
  (initialize-display-context (gsv-session session "nn::vi2::IVi2Session"))
  (set-display-layer-image
   (if (and (/= layer-id 0) (/= image-handle 0) (<= image-handle *gsv-images*)) rc-ok rc-invalid-current-memory))
  (create-gpu-context rc-ok)
  (initialize-gpu-context rc-ok)
  (bind-native-memory (gsv-bind (wr32 request) (wr64 (+ request 4)) (wr64 (+ request 12))))
  (create-native-image
   (let ((m (wr32 (+ request #x44))))
     (declare (type (unsigned-byte 32) m))
     (if (not (gsv-memory-p m))
         rc-invalid-current-memory
         (let ((first (gsv-images-reserve 1)))
           (declare (type (unsigned-byte 32) first))
           (if (= first 0) rc-invalid-current-memory (progn (setq image-handle first) rc-ok))))))
  (exists-address-space rc-ok)
  (calculate-native-image-size
   (setq size (gsv-image-size preference))
   (if (= size 0) rc-invalid-size rc-ok))
  (create-gpu-session-with-remote-memory (gsv-session session "nn::gsv::GpuSession"))
  ;; nn::camera::sdk::CreateCameraContext sends 601, then 602, and a game stops if they fail: the context exists
  ;; whether or not a camera does
  (create-camera-context rc-ok)
  (initialize-camera-context (gsv-session session "nn::gsv::CameraSession"))
  (destroy-camera-context rc-ok)
  (initialize-video-decoder rc-ok)
  (finalize-video-decoder rc-ok)
  (open-video-decoder-context (gsv-session context "nn::gsv::INativeVideoContext" 0))
  (open-video-decoder-context-with-flag (gsv-session context "nn::gsv::INativeVideoContext" 0))
  (open-video-decoder-context-with-version (gsv-session context "nn::gsv::INativeVideoContext" 0))
  (initialize-video-encoder rc-ok)
  (finalize-video-encoder rc-ok)
  (open-video-encoder-context (gsv-session context "nn::gsv::INativeVideoContext" 1))
  (create-video-image-pool (gsv-pool-answer image (preference count memory-handle)))
  (destroy-video-image-pool (gsv-pool-destroy image))
  (query-video-image (gsv-cpu-descriptor image descriptor))
  (calculate-video-image-requirements (gsv-requirements size alignment preference count))
  (create-chat-context rc-ok)
  (initialize-chat-context (gsv-session session "nn::gsv::ChatSession"))
  (destroy-chat-context rc-ok)
  (create-chat-image-pool (gsv-pool-answer image (preference count memory-handle)))
  (destroy-chat-image-pool (gsv-pool-destroy image))
  (calculate-chat-image-requirements (gsv-requirements size alignment preference count))
  (create-graphics-frame-context rc-ok)
  (initialize-graphics-frame-context rc-ok)
  (open-graphics-frame-session (gsv-session session "nn::gsv::GraphicsFrameSession"))
  (create-nv-drv2-user-session-with-remote-memory (gsv-session session "nns::nvdrv::INvDrvServices")))

(defservice gsvcam "nn::gsv::CameraSession"
  ;; the device handle of the camera that NAME names ("Default"), which the SDK gives back in its calls on that
  ;; camera: none comes while no camera is plugged in, so the value is the session's choice
  (initialize (setq device 0) rc-ok)
  (finalize rc-ok)
  ;; the module attaches it as a system event as it starts: with no camera, nothing changes to signal it
  (get-event (gsv-event event 0)))

(defservice gsvframe "nn::gsv::GraphicsFrameSession"
  (ping (setq echo token) rc-ok)
  ;; the GPU time the application used between two points, which nothing here measures
  (query-application-gpu-time-span (setq span 0) rc-ok))

(defservice gsvchat "nn::gsv::ChatSession"
  (get-event-id (setq id 0) rc-ok)
  (get-event (gsv-event event 0)))

(defservice gsvsync "nn::gsv::SyncptSession"
  (ping (setq echoed-tick tick) rc-ok))

(defservice gsvgpu "nn::gsv::GpuSession"
  (get-event-id-range (setq min-id 0 max-id 32) rc-ok)
  (create-event (gsv-event event 1))
  (request-k-user-worker-session rc-ok)
  (get-k-user-worker-session (gsv-session session "nn::gsv::KUserWorkerSession"))
  (create-gpu-address-space (setq address-space 1) rc-ok)
  (create-graphics-device (setq device-type 1) rc-ok)
  (get-user-partition-gpu-address (setq min-address #x8000000 max-address #xC000000000) rc-ok)
  (get-gsv-partition-gpu-address (setq min-address #xC000000000 max-address #x10000000000) rc-ok))

(defservice gsvvideo "nn::gsv::INativeVideoContext"
  (create-codec (gsv-session codec "nn::gsv::INativeVideoCodec" (aref *obj-data* self))))

(defservice vi2 "nn::vi2::IVi2Session"
  (get-notification-limit (setq limit 0) rc-ok)
  (get-session-limit (setq limit 0) rc-ok)
  (get-request-group-limit (setq limit 7) rc-ok))

;;; ---- the fallbacks ---------------------------------------------------------------------------------------------

;; a command the camera's interface does not declare: no camera is plugged in, said once
(defun gsv-camera-none (o)
  (declare (type (unsigned-byte 32) o))
  (when (ipc-say-once (logior (ash (+ (aref *obj-iface* o) 1) 16) (logand *rq-cmd* #xFFFF)))
    (ipc-say 1 "gsv: camera cmd " (udec *rq-cmd*) ": no camera is plugged in, DeviceNotDetected"))
  rc-camera-device-not-detected)

(defun gsv-unknown (o)
  (declare (type (unsigned-byte 32) o))
  (ipc-unknown o))

(defipc-fallback "gsv_camera_none" gsv-camera-none)
(defipc-fallback "gsv_user_unknown" gsv-unknown)
(defipc-fallback "gsv_kuser_unknown" gsv-unknown)
