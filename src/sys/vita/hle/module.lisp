;;;; module.lisp - the module manager: a game's own modules loaded, started, stopped and unloaded as guest code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; sceKernelLoadStartModule(path, args, argp, flags, opt, status*) and its
;;;; parts [VITAHEADERS psp2/kernel/modulemgr.h, psp2common/kernel/
;;;; modulemgr.h]. A module the game carries (an app0: path) is the game's
;;;; code: the loader places it at a free slot, relocates and binds it, and
;;;; binds the other modules' imports of what it exports
;;;; (loader/boot.lisp's module-load-late), as at the start. Its module_start
;;;; (args, argp) runs on the calling thread as guest code (guest.lisp's tail
;;;; call); its result is the status, and the call returns the module's UID
;;;; (#x10001 + 2 its row, kernel.lisp). A start that returns
;;;; SCE_KERNEL_START_NO_RESIDENT (1) or FAILED (2) leaves the module
;;;; unloaded. module_stop runs the same way at sceKernelStopModule. A
;;;; module of the system (a vs0: or os0: path: vs0:sys/external/...) is the
;;;; HLE's, as SceSysmodule's are: it loads at once with no code (its UID
;;;; #x20001 + 2 its count, its status 0). Another device's module cannot be
;;;; read from the platform's file system yet: refused, said.
;;;;
;;;; Unloading a module disables its exports (the imports bound to them
;;;; stay, as stubs into memory the console would have taken back) and frees
;;;; its slot. After a load and after an unload the code under the CPU has
;;;; changed (CPU-CODE-CHANGED): a build with the recompiler drops its blocks,
;;;; so an import stub translated before its bind is translated again.

(in-package :sys.vita)

(defconstant +mm-err-start+ #x8002D000)
(defconstant +mm-err-no-mod+ #x8002D011)
(defconstant +mm-err-not-started+ #x8002D015)
(defconstant +mm-err-noent+ #x8002D01C)
(defconstant +mm-err-started+ #x8002D014)

(declaim (type u32 *sys-modules*))
(defparameter *sys-modules* 0)

(defun module-of-uid (uid)
  "the row of the loaded module UID, or 16"
  (declare (type u32 uid))
  (let ((m (floor (- uid #x10001) 2)))
    (if (and (>= uid #x10001) (< uid #x20001) (= (logand (- uid #x10001) 1) 0) (< m *mod-count*)
             (/= (aref *mod-type* m) 0))
        m
        16)))

(defun module-load-path (path)
  "the module at the guest PATH loaded -> its UID, a system module's UID, or an error"
  (declare (type u32 path))
  (let* ((top *stage-top*) (sys (or (bytes= path "vs0:") (bytes= path "os0:"))) (p (if sys 0 (io-path path)))
         (r (cond (sys (setq *sys-modules* (+ *sys-modules* 1))
                       (say 1 "kernel: system module " (text path (cstr-len path 200)) " is the HLE's")
                       (+ #x20001 (* 2 *sys-modules*)))
                  ((/= *io-dev* 0)
                   (say 0 "kernel: module " (text path (cstr-len path 200)) " is not on app0: and is not loaded")
                   +mm-err-noent+)
                  (t (let ((m (module-load-late p *io-len*)))
                       (cond ((>= m 0) (cpu-code-changed) (module-uid (wrap 32 m)))
                             ((= m fmt-e-io) +mm-err-noent+)
                             (t (say 0 "kernel: module " (text path (cstr-len path 200)) " can't be loaded ("
                                     (dec m) ")")
                                +mm-err-no-mod+)))))))
    (setq *stage-top* top)
    r))

(defun module-unload (m)
  "module M's exports disabled, its slot free"
  (declare (type u32 m))
  (dotimes (e *exp-count*) (when (= (aref *exp-module* e) m) (setf (aref *exp-kind* e) 255)))
  (setf (aref *mod-type* m) 0 (aref *mod-base* m) 0 (aref *mod-end* m) 0 (aref *mod-started* m) 0)
  (cpu-code-changed)
  (say 1 "kernel: module " (udec m) " unloaded")
  nil)

(defun module-start (uid args argp status ret want-uid)
  "module UID's module_start(ARGS, ARGP) as the HLE function's tail, its result kept at STATUS; the call
   returns the UID (WANT-UID 1) or 0"
  (declare (type u32 uid args argp status ret want-uid))
  (let ((m (module-of-uid uid)))
    (cond ((>= uid #x20001) (unless (= status 0) (mem-write 32 status 0 :le)) uid)   ; a system module
          ((= m 16) +mm-err-no-mod+)
          ((= (aref *mod-started* m) 1) +mm-err-started+)
          ((= (aref *mod-start* m) 0)
           (setf (aref *mod-started* m) 1)
           (unless (= status 0) (mem-write 32 status 0 :le))
           (if (= want-uid 1) uid 0))
          (t (module-say-start m)
             (setf (aref *mod-started* m) 1)
             (hle-tail-call (aref *mod-start* m) ret +cont-module-start+ (logior m (ash want-uid 8)) status args argp 0 0)
             0))))

(defun module-started (ret a status r)
  "a module's start returned R: its status, the module's UID or 0 (unloaded when it does not stay)"
  (declare (type u32 ret a status r) (ignorable ret))
  (let ((m (logand a #xFF)))
    (say 1 "vita: module_start of " (text (aref *mod-name* m) (cstr-len (aref *mod-name* m) 27)) " returned "
         (hex r 8))
    (unless (= status 0) (mem-write 32 status r :le))
    (if (or (= r 1) (= r 2))
        (progn (module-unload m) (if (= r 2) +mm-err-start+ (if (logbitp 8 a) (module-uid m) 0)))
        (if (logbitp 8 a) (module-uid m) 0))))

(defun module-stop (uid args argp status unload ret)
  "module UID's module_stop(ARGS, ARGP) as the HLE function's tail; then unloaded when UNLOAD is 1"
  (declare (type u32 uid args argp status unload ret))
  (let ((m (module-of-uid uid)))
    (cond ((>= uid #x20001) (unless (= status 0) (mem-write 32 status 0 :le)) 0)
          ((= m 16) +mm-err-no-mod+)
          ((= (aref *mod-started* m) 0) (when (= unload 1) (module-unload m)) +mm-err-not-started+)
          ((= (aref *mod-stop* m) 0)
           (unless (= status 0) (mem-write 32 status 0 :le))
           (setf (aref *mod-started* m) 0)
           (when (= unload 1) (module-unload m))
           0)
          (t (hle-tail-call (aref *mod-stop* m) ret +cont-module-stop+ (logior m (ash unload 8)) status args argp 0 0)
             0))))

(defun module-stopped (ret a status r)
  "a module's stop returned R: its status; stopped (and unloaded when asked) unless it refused (1)"
  (declare (type u32 ret a status r) (ignorable ret))
  (let ((m (logand a #xFF)))
    (unless (= status 0) (mem-write 32 status r :le))
    (if (= r 1)
        #x8002D001                                          ; STOP_FAIL
        (progn (setf (aref *mod-started* m) 0) (when (logbitp 8 a) (module-unload m)) 0))))

(defvhle "sceKernelLoadStartModule" (path args argp flags opt status)
  (if (= path 0)
      +kerr-invalid-argument+
      (let ((uid (module-load-path path)))
        (if (or (>= uid #x80000000) (>= uid #x20001))
            (progn (unless (or (>= uid #x80000000) (= status 0)) (mem-write 32 status 0 :le)) uid)
            (module-start uid args argp status (gr 14) 1)))))
(defvhle "sceKernelLoadModule" (path) (if (= path 0) +kerr-invalid-argument+ (module-load-path path)))
(defvhle "sceKernelStartModule" (uid args argp flags opt status)
  (module-start uid args argp status (gr 14) 0))
(defvhle "sceKernelStopModule" (uid args argp flags opt status) (module-stop uid args argp status 0 (gr 14)))
(defvhle "sceKernelStopUnloadModule" (uid args argp flags opt status) (module-stop uid args argp status 1 (gr 14)))
(defvhle "sceKernelUnloadModule" (uid)
  (let ((m (module-of-uid uid)))
    (cond ((>= uid #x20001) 0)
          ((= m 16) +mm-err-no-mod+)
          ((= (aref *mod-started* m) 1) #x8002D016)          ; NOT_STOPPED
          (t (module-unload m) 0))))
