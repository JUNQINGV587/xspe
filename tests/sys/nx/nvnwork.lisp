;; nvnwork.lisp - the command buffer's other work (src/sys/nx/nvn/cmdwork.lisp), run through the 3D and copy
;; engines of src/isa/sm53.
;; SPDX-License-Identifier: GPL-3.0-or-later
;; The values to check by hand:
;;  - ClearColorui writes its four words as they are, then CLEAR_SURFACE for target 1 and the channels R and A
;;    (bits 2 and 5, target at bit 6: #x64);
;;  - ClearBuffer of 18 bytes fills 4 whole words and leaves the fifth;
;;  - ReportValue writes its word; ReportCounter of samples passed writes the address and SET_REPORT_SEMAPHORE_D
;;    report-only (2), pipeline all (#xF at bit 12), the report ZPASS_PIXEL_CNT64 at bit 23; a timestamp has
;;    report 0; ResetCounter of samples passed clears report value type 1;
;;  - DrawTexture of dst {10 20 74 52} and src {0 0 32 16} writes x0 #xA000, y0 #x14000, width #x40000, height
;;    #x20000 (12 fractional bits), du and dv 0.5 (frac #x80000000, int 0), sampler 3, texture 7; an empty
;;    destination writes nothing;
;;  - BeginTransformFeedback turns stream output on and starts the write pointers at 0, Pause turns it off,
;;    Resume on, End off;
;;  - CopyCommands runs the words of a command that is not submitted itself;
;;  - Downsample copies the whole of a 4x2 texture onto another;
;;  - each name resolves (no 0), and the work that is not run says so once.
(in-package :sys.nx.nvn)

(t-reset)

(defun put32s (at &rest vs) (loop for v in vs for i from 0 do (nw32 (+ at (* 4 i)) v)))
(defun regs (ch &rest ms) (mapcar (lambda (m) (mx-r3d ch m)) ms))

(let* ((objs (t-setup-basic))
       (dev (first objs))
       (mp (second objs))
       (q (third objs))
       (cb (fourth objs))
       (ch (nvn-queue-channel q))
       (gva (nvn-memory-pool-get-buffer-address mp))
       (arr (+ +t-obj-base+ #x800))
       (handles (+ +t-obj-base+ #x900))
       (texb (+ +t-obj-base+ #xA00))
       (src-tex (+ +t-obj-base+ #xA80))
       (dst-tex (+ +t-obj-base+ #xB00)))
  ;; clears, reports, the texture draw, transform feedback
  (put32s (+ +t-pool-mem+ #x20000) 1 2 3 4 5)
  (nvn-cmd-begin-recording cb)
  (put32s arr #xFFFFFFFF 7 #x80000000 9)
  (nvn-cmd-clear-color cb 1 arr 9)
  (nvn-cmd-clear-buffer cb (+ gva #x20000) 18 #xDEADBEEF)
  (nvn-cmd-report-value cb #x1234 (+ gva #x21000))
  (nvn-cmd-report-counter cb 1 #x1200000040)
  (nvn-cmd-reset-counter cb 1)
  (put32s (+ arr #x20) (f32-bits 10.0) (f32-bits 20.0) (f32-bits 74.0) (f32-bits 52.0))
  (put32s (+ arr #x30) (f32-bits 0.0) (f32-bits 0.0) (f32-bits 32.0) (f32-bits 16.0))
  (nvn-cmd-draw-texture cb (logior (ash 3 20) 7) (+ arr #x20) (+ arr #x30))
  (put32s (+ arr #x40) (f32-bits 50.0) (f32-bits 20.0) (f32-bits 40.0) (f32-bits 52.0))
  (nvn-cmd-draw-texture cb 0 (+ arr #x40) (+ arr #x30))
  (nvn-cmd-transform-feedback cb 0)
  (nw64 handles (nvn-cmd-end-recording cb))
  (nvn-queue-submit-commands q 1 handles)
  (nvn-queue-finish q)
  (t-check "clear colorui: values, surface"
           (regs ch (mxr :3d set-color-clear-value 0) (mxr :3d set-color-clear-value 1)
                 (mxr :3d set-color-clear-value 2) (mxr :3d set-color-clear-value 3) (mxr :3d clear-surface))
           '(#xFFFFFFFF 7 #x80000000 9 #x64))
  (t-check "clear buffer: 4 words of 18 bytes"
           (loop for i below 5 collect (nr32 (+ +t-pool-mem+ #x20000 (* 4 i))))
           '(#xDEADBEEF #xDEADBEEF #xDEADBEEF #xDEADBEEF 5))
  (t-check "report value" (nr32 (+ +t-pool-mem+ #x21000)) #x1234)
  (t-check "report counter: samples passed"
           (regs ch (mxr :3d set-report-semaphore-a) (mxr :3d set-report-semaphore-b)
                 (mxr :3d set-report-semaphore-d))
           (list #x12 #x40 (logior 2 (ash #xF 12) (ash (mxv :3d set-report-semaphore-d report zpass-pixel-cnt64) 23))))
  (format t "report zpass-pixel-cnt64: ~X~%" (mxv :3d set-report-semaphore-d report zpass-pixel-cnt64))
  (t-check "report of a timestamp, reset of samples passed" (list (nvn-counter-report 0) (mx-r3d ch (mxr :3d clear-report-value)))
           '(0 1))
  (t-check "draw texture"
           (regs ch (mxr :3d draw-texture-dst-x0) (mxr :3d draw-texture-dst-y0) (mxr :3d draw-texture-dst-width)
                 (mxr :3d draw-texture-dst-height) (mxr :3d draw-texture-dx-du-frac) (mxr :3d draw-texture-dx-du-int)
                 (mxr :3d draw-texture-dy-dv-frac) (mxr :3d draw-texture-dy-dv-int) (mxr :3d draw-texture-src-sampler)
                 (mxr :3d draw-texture-src-texture) (mxr :3d draw-texture-src-x0) (mxr :3d draw-texture-src-y0))
           '(#xA000 #x14000 #x40000 #x20000 #x80000000 0 #x80000000 0 3 7 0 0))
  (t-check "begin transform feedback: output, write pointer 3"
           (regs ch (mxr :3d set-stream-output) (mxr :3d set-stream-out-buffer-load-write-pointer 3))
           '(1 0))
  (nvn-cmd-begin-recording cb)
  (nvn-cmd-transform-feedback cb 2)
  (nw64 handles (nvn-cmd-end-recording cb))
  (nvn-queue-submit-commands q 1 handles)
  (nvn-queue-finish q)
  (let ((paused (mx-r3d ch (mxr :3d set-stream-output))))
    (nvn-cmd-begin-recording cb)
    (nvn-cmd-transform-feedback cb 3)
    (nw64 handles (nvn-cmd-end-recording cb))
    (nvn-queue-submit-commands q 1 handles)
    (nvn-queue-finish q)
    (let ((resumed (mx-r3d ch (mxr :3d set-stream-output))))
      (nvn-cmd-begin-recording cb)
      (nvn-cmd-transform-feedback cb 1)
      (nw64 handles (nvn-cmd-end-recording cb))
      (nvn-queue-submit-commands q 1 handles)
      (nvn-queue-finish q)
      (t-check "pause, resume, end" (list paused resumed (mx-r3d ch (mxr :3d set-stream-output))) '(0 1 0))))

  ;; CopyCommands: command A is copied into B, and only B is submitted
  (nvn-cmd-begin-recording cb)
  (nvn-cmd-report-value cb #x55 (+ gva #x21020))
  (nw64 arr (nvn-cmd-end-recording cb))
  (nvn-cmd-begin-recording cb)
  (nvn-cmd-copy-commands cb 1 arr)
  (nw64 handles (nvn-cmd-end-recording cb))
  (nvn-queue-submit-commands q 1 handles)
  (nvn-queue-finish q)
  (t-check "copy commands" (nr32 (+ +t-pool-mem+ #x21020)) #x55)

  ;; Downsample: two linear 4x2 RGBA8 textures
  (nvn-texture-builder-set-defaults texb)
  (nvn-texture-builder-set-device texb dev)
  (nvn-texture-builder-set-flags texb +nvn-tex-flag-linear+)
  (nvn-texture-builder-set-size-2d texb 4 2)
  (nvn-texture-builder-set-format texb #x25)
  (nvn-texture-builder-set-stride texb 16)
  (nvn-texture-builder-set-storage texb mp #x22000)
  (nvn-texture-initialize src-tex texb)
  (nvn-texture-builder-set-storage texb mp #x23000)
  (nvn-texture-initialize dst-tex texb)
  (dotimes (i 8) (nw32 (+ +t-pool-mem+ #x22000 (* 4 i)) (+ #x01010101 (* i #x10))))
  (nvn-cmd-begin-recording cb)
  (nvn-cmd-downsample cb src-tex 0 dst-tex 0)
  (nw64 handles (nvn-cmd-end-recording cb))
  (nvn-queue-submit-commands q 1 handles)
  (nvn-queue-finish q)
  (t-check "downsample: the whole texture"
           (loop for i below 8 collect (nr32 (+ +t-pool-mem+ #x23000 (* 4 i))))
           (loop for i below 8 collect (+ #x01010101 (* i #x10))))
  (nvn-cmd-finalize cb)
  (nvn-queue-finalize q))

;; the names resolve, and the work that is not run says so once
(defun put-name (at s)
  (dotimes (i (length s)) (nw8 (+ at i) (char-code (char s i))))
  (nw8 (+ at (length s)) 0)
  at)
(defparameter *names*
  '("nvnCommandBufferClearColori" "nvnCommandBufferClearColorui" "nvnCommandBufferClearBuffer"
    "nvnCommandBufferClearTexture" "nvnCommandBufferClearTexturei" "nvnCommandBufferClearTextureui"
    "nvnCommandBufferDrawTexture" "nvnCommandBufferReportCounter" "nvnCommandBufferReportValue"
    "nvnCommandBufferResetCounter" "nvnCommandBufferBeginTransformFeedback" "nvnCommandBufferEndTransformFeedback"
    "nvnCommandBufferPauseTransformFeedback" "nvnCommandBufferResumeTransformFeedback"
    "nvnCommandBufferCopyCommands" "nvnCommandBufferDownsample" "nvnCommandBufferDownsampleTextureView"
    "nvnCommandBufferTiledDownsample" "nvnCommandBufferTiledDownsampleTextureView"
    "nvnCommandBufferDrawArraysIndirect" "nvnCommandBufferDrawElementsIndirect"
    "nvnCommandBufferMultiDrawArraysIndirectCount" "nvnCommandBufferMultiDrawElementsIndirectCount"
    "nvnCommandBufferDispatchComputeIndirect" "nvnCommandBufferDrawTransformFeedback"
    "nvnCommandBufferDrawMeshTasks" "nvnCommandBufferDrawMeshTasks3D" "nvnCommandBufferDrawMeshTasksIndirect"
    "nvnCommandBufferDrawMeshTasks3DIndirect" "nvnCommandBufferMultiDrawMeshTasksIndirect"
    "nvnCommandBufferMultiDrawMeshTasks3DIndirect" "nvnCommandBufferMultiDrawMeshTasksIndirectCount"
    "nvnCommandBufferMultiDrawMeshTasks3DIndirectCount" "nvnCommandBufferPushGraphicsConstants"
    "nvnCommandBufferPushComputeConstants" "nvnCommandBufferEvaluateDlss"
    "nvnCommandBufferBindAccelerationStructure" "nvnCommandBufferBuildAccelerationStructures"
    "nvnCommandBufferCompactAccelerationStructure"))
(defun lookup (name) (nvn-device-get-proc-address 0 (put-name (+ +t-obj-base+ #xF000) name)))
(let ((zero (remove-if-not (lambda (n) (= (lookup n) 0)) *names*)))
  (format t "lookups: ~D names, ~D give 0~{ ~A~}~%" (length *names*) (length zero) zero))

(defun trap (name &rest args)
  "call the stub that NAME's lookup gave, with ARGS in X0.., from 0x400000 -> X0"
  (let ((cpu (make-a64)) (stub (lookup name)))
    (loop for a in args for i from 0 do (setf (aref (a64-x cpu) i) a))
    (setf (aref (a64-x cpu) 30) #x400000)
    (hook-trap cpu (ldb (byte 16 5) (nr32 stub)))
    (aref (a64-x cpu) 0)))

(dolist (n '("nvnCommandBufferDrawArraysIndirect" "nvnCommandBufferDrawElementsIndirect"
             "nvnCommandBufferDrawTransformFeedback" "nvnCommandBufferDrawMeshTasks"
             "nvnCommandBufferPushGraphicsConstants" "nvnCommandBufferEvaluateDlss"
             "nvnCommandBufferBuildAccelerationStructures" "nvnCommandBufferClearTexture"))
  (trap n (+ +t-obj-base+ #x400)))
