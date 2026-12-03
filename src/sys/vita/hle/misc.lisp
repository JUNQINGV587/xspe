;;;; misc.lisp - the rest of what a game asks the system: libc's time, I/O's other calls, the camera, LiveArea.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VITAHEADERS psp2/kernel/processmgr.h, io/fcntl.h, io/stat.h,
;;;; camera.h, livearea.h, rtc.h; SCARLETNX src/vita/hle/kernel.c, io.c]
;;;;
;;;;   sceKernelLibcTime, sceKernelLibcClock: libc's time() (seconds since
;;;;     1970, the RTC's: kernel.lisp) and clock() (the process's
;;;;     microseconds: CLOCKS_PER_SEC 1000000 (unverified))
;;;;   sceKernelCallAbortHandler: abort(): the run stops, a fault
;;;;   sceKernelCallModuleExit: exit(): the process exits
;;;;   thread event handlers: kept nowhere (no event comes)
;;;;   sceIoPwrite, sceIoRename, sceIoRmdir, sceIoChstat (a file there: done;
;;;;     the attributes are the host's), sceIoSync, sceIoDevctl and sceIoIoctl
;;;;     (no device command is known: the output zeroed, said once)
;;;;   the camera: there is none (SCE_CAMERA_ERROR_NOT_MOUNTED #x802E0010)
;;;;   LiveArea, the screenshot overlay and the shutter sound: nothing shown
;;;;   SceFios2Kernel's overlays: none can be added (EINVAL); none is there to
;;;;     list, resolve or read

(in-package :sys.vita)

(defhost host-fs-rmdir ((path u32) (len u32)) s32 -1)
(defhost host-fs-rename ((from u32) (flen u32) (to u32) (tlen u32)) s32 -1)

(defun unix-seconds () (floor (- (rtc-tick) +ticks-1970+) 1000000))

(defvhle "sceKernelLibcTime" (out)
  (let ((s (wrap 32 (unix-seconds)))) (unless (= out 0) (mem-write 32 out s :le)) s))
(defvhle "sceKernelLibcClock" () (wrap 32 (process-usec)))
(defvhle "sceKernelCallAbortHandler" ()
  (say 0 "kernel: the program aborted (abort(), from " (hex (gr 14) 8) ")")
  (setq *cpu-stopped* 1 *cpu-faulted* 1 *exit-code* 134 *cpu-pc-set* 1)
  0)
(defvhle "sceKernelCallModuleExit" (code)
  (say 1 "kernel: the program exits (" (hex code 8) ")")
  (setq *cpu-stopped* 1 *exit-code* code *cpu-pc-set* 1)
  0)
(declaim (type u32 *thread-event-handlers*))
(defparameter *thread-event-handlers* 0)
(defvhle "sceKernelRegisterThreadEventHandler" ()
  (setq *thread-event-handlers* (+ *thread-event-handlers* 1))
  (+ #x50010001 (* 2 *thread-event-handlers*)))
(defvhle "sceKernelUnregisterThreadEventHandler" () 0)
;; libfios2's priority query (SceThreadmgr's user export): the calling thread's
(defvhle "_sceKernelGetThreadCurrentPriority" () (aref *thr-prio* *cur-thread*))

;;; ---- I/O ------------------------------------------------------------------------------------------

;; sceIoPwrite(fd, data, size, offset)
(defvhle "sceIoPwrite" (fd data size a3 off-lo off-hi)
  (cond ((not (fd-ok fd)) (io-error 9))
        ((/= (aref *fd-kind* fd) +fd-fs+) (io-error 30))
        (t (let* ((h (aref *fd-host* fd)) (back (host-fs-seek h 0 1)))
             (host-fs-seek h (sext 64 (logior off-lo (ash off-hi 32))) 0)
             (let ((r (host-fs-write h data size)))
               (host-fs-seek h back 0)
               (if (< r 0) (io-error (fs-errno r)) r))))))

(defvhle "sceIoSync" () 0)

(defvhle "sceIoRmdir" (dir)
  (let* ((top *stage-top*) (p (io-path dir)) (r (if (= *io-dev* 0) -7 (host-fs-rmdir p *io-len*))))
    (setq *stage-top* top)
    (if (< r 0) (io-error (if (= r -7) 30 (fs-errno r))) 0)))

(defvhle "sceIoRename" (from to)
  (let* ((top *stage-top*) (p (io-path from)) (pd *io-dev*) (pl *io-len*)
         (q (io-path to))
         (r (if (or (= pd 0) (= *io-dev* 0)) -7 (host-fs-rename p pl q *io-len*))))
    (setq *stage-top* top)
    (if (< r 0) (io-error (if (= r -7) 30 (fs-errno r))) 0)))

;; sceIoChstat(path, stat, bits): the host keeps its own attributes; a path that is not there is ENOENT
(defvhle "sceIoChstat" (path)
  (let* ((top *stage-top*) (p (io-path path)) (r (if (= *io-dev* 0) 0 (host-fs-stat p *io-len*))))
    (setq *stage-top* top)
    (if (and (< r 0) (/= r +host-fs-isdir+)) (io-error 2) 0)))
(defvhle "sceIoChstatByFd" (fd) (if (fd-ok fd) 0 (io-error 9)))

(declaim (type u32 *io-cmd-said*))
(defparameter *io-cmd-said* 0)
(defun io-command (what cmd out out-len)
  "a device or file command that no device here knows: its output zeroed, 0"
  (declare (type u32 what cmd out out-len))
  (when (= *io-cmd-said* 0)
    (setq *io-cmd-said* 1)
    (if (= what 0)
        (say 1 "io: devctl " (hex cmd 8) " is not a known command: its output zeroed")
        (say 1 "io: ioctl " (hex cmd 8) " is not a known command: its output zeroed")))
  (unless (or (= out 0) (> out-len #x10000)) (guest-zero out out-len))
  0)
;; sceIoDevctl(dev, cmd, in, in_len, out, out_len); sceIoIoctl(fd, cmd, in, in_len, out, out_len)
(defvhle "sceIoDevctl" (dev cmd in in-len out out-len) (io-command 0 cmd out out-len))
(defvhle "sceIoIoctl" (fd cmd in in-len out out-len) (if (fd-ok fd) (io-command 1 cmd out out-len) (io-error 9)))

;; sceRtcGetCurrentClock(SceDateTime*, time zone in minutes)
(defvhle "sceRtcGetCurrentClock" (out tz)
  (if (= out 0)
      #x80251001
      (progn (rtc-write-date out (wrap 64 (+ (rtc-tick) (* (sext 32 tz) 60000000)))) 0)))

;; sceDbgAssertionHandler(file, line, stop, component, message, ...): said; the program goes on
(defvhle "sceDbgAssertionHandler" (file line)
  (unless (= file 0)
    (say 0 "dbg: an assertion failed at " (text file (cstr-len file 200)) ":" (udec line)))
  0)

;;; ---- the camera: none -------------------------------------------------------------------------------

(defvhle "sceCameraOpen" () #x802E0010)
(defvhle "sceCameraClose" () #x802E0004)
(defvhle "sceCameraStart" () #x802E0004)
(defvhle "sceCameraStop" () #x802E0004)
(defvhle "sceCameraRead" () #x802E0004)
(defvhle "sceCameraIsActive" () 0)
(defvhle "sceCameraSetEffect" () #x802E0004)

;;; ---- LiveArea, the screen shot, the shutter sound ---------------------------------------------------

(defvhle "sceLiveAreaGetStatus" (out) (unless (= out 0) (mem-write 32 out 0 :le)) 0)
(defvhle "sceLiveAreaUpdateFrameSync" () 0)
(defvhle "sceLiveAreaUpdateFrameAsync" () 0)
(defvhle "sceShutterSoundPlay" () 0)
(defvhle "sceScreenShotEnable" () 0)
(defvhle "sceScreenShotDisable" () 0)
(defvhle "sceScreenShotSetOverlayImage" () 0)

;;; ---- SceFios2Kernel's overlays: none ------------------------------------------------------------------

(defvhle "_sceFiosKernelOverlayAdd" () (io-error 22))
(defvhle "_sceFiosKernelOverlayAddForProcess" () (io-error 22))
(defvhle "_sceFiosKernelOverlayRemove" () (io-error 22))
(defvhle "_sceFiosKernelOverlayRemoveForProcess" () (io-error 22))
(defvhle "_sceFiosKernelOverlayModify" () (io-error 22))
(defvhle "_sceFiosKernelOverlayModifyForProcess" () (io-error 22))
(defvhle "_sceFiosKernelOverlayGetInfo" () (io-error 22))
(defvhle "_sceFiosKernelOverlayGetInfoForProcess" () (io-error 22))
(defvhle "_sceFiosKernelOverlayThreadIsDisabled" () 0)
;; resolving a path with no overlay: itself (sys.lisp's ...WithRangeSync)
(defvhle "_sceFiosKernelOverlayResolveSync" (pid flags in out size)
  (let ((n (+ (cstr-len in 1023) 1))) (if (> n size) (io-error 22) (progn (guest-move out in n) 0))))
(defvhle "_sceFiosKernelOverlayDHOpenSync" () (io-error 2))
(defvhle "_sceFiosKernelOverlayDHReadSync" () (io-error 9))
(defvhle "_sceFiosKernelOverlayDHCloseSync" () (io-error 9))
(defvhle "_sceFiosKernelOverlayDHStatSync" () (io-error 9))
(defvhle "_sceFiosKernelOverlayDHSyncSync" () (io-error 9))
(defvhle "_sceFiosKernelOverlayDHChstatSync" () (io-error 9))

;; ULT's debug objects and the profiler's fiber packets: nothing records them
(defvhle "SceUlobjDbg_D7F0F610" () 0)
(defvhle "SceUlobjDbg_F9C0F5DA" () 0)
(defvhle "_sceRazorCpuWriteFiberUltPkt" () 0)

;;; ---- timers: a UID's elapsed microseconds on the guest's clock ------------------------------------------
;;; [VITAHEADERS psp2/kernel/threadmgr.h] An object of kind +obj-timer+: a and b the time kept (64 bits),
;;; c and d the time it started at plus 1 (0: stopped)

(defconstant +obj-timer+ 12)
(defun timer-now (o)
  "timer row O's time, microseconds"
  (declare (type u32 o))
  (let ((kept (logior (aref *obj-a* o) (ash (aref *obj-b* o) 32)))
        (start (logior (aref *obj-c* o) (ash (aref *obj-d* o) 32))))
    (if (= start 0) kept (+ kept (- (process-usec) (- start 1))))))
(defun timer-set (o v run)
  (declare (type u32 o run) (type u64 v))
  (let ((s (if (= run 1) (+ (process-usec) 1) 0)))
    (setf (aref *obj-a* o) (ldb (byte 32 0) v) (aref *obj-b* o) (ldb (byte 32 32) v)
          (aref *obj-c* o) (ldb (byte 32 0) s) (aref *obj-d* o) (ldb (byte 32 32) s)))
  nil)
(defmacro with-timer ((o uid) &body body)
  `(let ((,o (obj-of ,uid +obj-timer+))) (if (= ,o +max-objects+) +kerr-unknown-uid+ (progn ,@body))))

(defvhle "sceKernelCreateTimer" (name)
  (let ((o (obj-new +obj-timer+ name))) (if (= o +max-objects+) +kerr-no-memory+ (obj-uid o))))
(defvhle "sceKernelDeleteTimer" (uid) (with-timer (o uid) (obj-delete o) 0))
;; start and stop: 0, or 1 when it was so already (unverified: the console's answer)
(defvhle "sceKernelStartTimer" (uid)
  (with-timer (o uid) (if (/= (logior (aref *obj-c* o) (aref *obj-d* o)) 0) 1 (progn (timer-set o (timer-now o) 1) 0))))
(defvhle "sceKernelStopTimer" (uid)
  (with-timer (o uid) (if (= (logior (aref *obj-c* o) (aref *obj-d* o)) 0) 1 (progn (timer-set o (timer-now o) 0) 0))))
(defvhle "sceKernelGetTimerTimeWide" (uid)
  (let ((o (obj-of uid +obj-timer+))) (if (= o +max-objects+) 0 (timer-now o))))
(defvhle "sceKernelSetTimerTimeWide" (uid time)
  (let ((o (obj-of uid +obj-timer+)))
    (if (= o +max-objects+)
        0
        (let ((old (timer-now o)))
          (timer-set o time (if (= (logior (aref *obj-c* o) (aref *obj-d* o)) 0) 0 1))
          old))))

;;; ---- ScePgf: the system's fonts, which this console does not have ---------------------------------------
;;; [SCARLETNX misc.c] sceFontNewLib and sceFontOpen give no handle, SCE_FONT_ERROR_HANDLER_OPEN_FAILED
;;; (#x80460005) where the error goes; the rest fail with it

(defvhle "sceFontNewLib" (params err) (unless (= err 0) (mem-write 32 err #x80460005 :le)) 0)
(defvhle "sceFontOpen" (lib index mode err) (unless (= err 0) (mem-write 32 err #x80460005 :le)) 0)
(defvhle "sceFontDoneLib" () 0)
(defvhle "sceFontClose" () 0)
(defvhle "sceFontGetCharInfo" () #x80460005)
(defvhle "sceFontGetCharGlyphImage" () #x80460005)

;; the other name of _sceAppMgrGetAppState (sys.lisp): nothing pending
(defvhle "__sceAppMgrGetAppState" (state size) (if (= state 0) #x80802016 (progn (guest-zero state (min size 128)) 0)))
;; another program in the game's place, which the kit can't start: the run ends, said
(defvhle "sceAppMgrLoadExec" (path)
  (say 0 "appmgr: the game starts another program (" (text path (cstr-len path 200)) "): the run ends")
  (setq *cpu-stopped* 1 *cpu-pc-set* 1)
  0)
(defvhle-todo "sceKernelCancelSema")
