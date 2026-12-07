;; nvnget.lisp - the NVN state getters (src/sys/nx/nvn/stateget.lisp) and the debug calls (debug.lisp).
;; SPDX-License-Identifier: GPL-3.0-or-later
;; The values to check by hand:
;;  - each getter gives back what its setter of state.lisp stored: the defaults of state.lisp first (blend ONE,
;;    ZERO, ADD; logic op COPY 3, alpha test ALWAYS 8; depth func LESS 2, write on; stencil ALWAYS 8, ops KEEP 1;
;;    front face CCW 1, mode FILL 2; multisample on, 1 sample), then the values set;
;;  - a stencil getter of the back face (2) reads the back fields, of the front face (1) the front ones;
;;  - an index outside 0..7 gives 0 (a blend enable) or four 0s (a channel mask);
;;  - the channel mask's outputs are bytes, the stencil ops and blend funcs 4 bytes, the attrib's offset 8;
;;  - the debug domain IDs count up from 0; the debug IDs are 0, and the checkpoint calls give true (1);
;;  - each name of the two files resolves now (no 0), and a getter runs through the hook trap.
(in-package :sys.nx.nvn)

(host-wmem-reserve 39)

(defconstant +s+ #x1000010000)      ; the state object
(defconstant +o+ #x1000020000)      ; the outputs, 16 bytes apart
(defconstant +str+ #x1000030000)    ; the names to look up

(defun o (i) (+ +o+ (* i 16)))
(defun clear-out () (dotimes (i 8) (nw64 (o i) #xAAAAAAAAAAAAAAAA)))
(defun show (what &rest vs) (format t "~A:~{ ~X~}~%" what vs))

;;; ---- the blend, color and channel mask states -------------------------------------------------------------

(nvn-blend-state-set-defaults +s+)
(clear-out)
(nvn-blend-state-get-blend-func +s+ (o 0) (o 1) (o 2) (o 3))
(nvn-blend-state-get-blend-equation +s+ (o 4) (o 5))
(show "blend defaults: target, funcs, equations" (nvn-blend-state-get-blend-target +s+)
      (nr64 (o 0)) (nr64 (o 1)) (nr64 (o 2)) (nr64 (o 3)) (nr64 (o 4)) (nr64 (o 5)))
(nvn-blend-state-set-blend-target +s+ 5)
(nvn-blend-state-set-blend-func +s+ #x05 #x06 #x61 #x13)
(nvn-blend-state-set-blend-equation +s+ 3 5)
(nvn-blend-state-get-blend-func +s+ (o 0) (o 1) (o 2) (o 3))
(nvn-blend-state-get-blend-equation +s+ (o 4) (o 5))
(show "blend set: target 5, funcs 5 6 61 13, equations 3 5" (nvn-blend-state-get-blend-target +s+)
      (nr32 (o 0)) (nr32 (o 1)) (nr32 (o 2)) (nr32 (o 3)) (nr32 (o 4)) (nr32 (o 5)))

(nvn-color-state-set-defaults +s+)
(show "color defaults: logic op, alpha test, blend 0" (nvn-color-state-get-logic-op +s+)
      (nvn-color-state-get-alpha-test +s+) (nvn-color-state-get-blend-enable +s+ 0))
(nvn-color-state-set-blend-enable +s+ 3 1)
(nvn-color-state-set-logic-op +s+ 6)
(nvn-color-state-set-alpha-test +s+ 5)
(show "color set: logic op 6, alpha test 5, blend 2 3 7 -1 8" (nvn-color-state-get-logic-op +s+)
      (nvn-color-state-get-alpha-test +s+) (nvn-color-state-get-blend-enable +s+ 2)
      (nvn-color-state-get-blend-enable +s+ 3) (nvn-color-state-get-blend-enable +s+ 7)
      (nvn-color-state-get-blend-enable +s+ -1) (nvn-color-state-get-blend-enable +s+ 8))

(nvn-channel-mask-state-set-defaults +s+)
(nvn-channel-mask-state-set-channel-mask +s+ 2 1 0 1 0)
(clear-out)
(nvn-channel-mask-state-get-channel-mask +s+ 2 (o 0) (o 1) (o 2) (o 3))
(show "channel mask 2 (1 0 1 0), each a byte" (nr64 (o 0)) (nr64 (o 1)) (nr64 (o 2)) (nr64 (o 3)))
(nvn-channel-mask-state-get-channel-mask +s+ 1 (o 0) (o 1) (o 2) (o 3))
(show "channel mask 1, the default (1 1 1 1)" (nr8 (o 0)) (nr8 (o 1)) (nr8 (o 2)) (nr8 (o 3)))
(nvn-channel-mask-state-get-channel-mask +s+ 9 (o 0) (o 1) (o 2) (o 3))
(show "channel mask 9: 0 0 0 0" (nr8 (o 0)) (nr8 (o 1)) (nr8 (o 2)) (nr8 (o 3)))

;;; ---- the depth stencil state --------------------------------------------------------------------------------

(nvn-depth-stencil-state-set-defaults +s+)
(show "depth stencil defaults: test, write, func, stencil test, funcs front back"
      (nvn-depth-stencil-state-get-depth-test-enable +s+) (nvn-depth-stencil-state-get-depth-write-enable +s+)
      (nvn-depth-stencil-state-get-depth-func +s+) (nvn-depth-stencil-state-get-stencil-test-enable +s+)
      (nvn-depth-stencil-state-get-stencil-func +s+ 1) (nvn-depth-stencil-state-get-stencil-func +s+ 2))
(nvn-depth-stencil-state-set-depth-test-enable +s+ 1)
(nvn-depth-stencil-state-set-depth-write-enable +s+ 0)
(nvn-depth-stencil-state-set-depth-func +s+ 7)
(nvn-depth-stencil-state-set-stencil-test-enable +s+ 1)
(nvn-depth-stencil-state-set-stencil-func +s+ +nvn-face-front+ 3)
(nvn-depth-stencil-state-set-stencil-func +s+ +nvn-face-back+ 6)
(nvn-depth-stencil-state-set-stencil-op +s+ +nvn-face-front+ 2 3 4)
(nvn-depth-stencil-state-set-stencil-op +s+ +nvn-face-back+ 5 7 8)
(show "depth stencil set: 1 0 7 1, funcs front 3, back 6, both faces (3: the front's) 3"
      (nvn-depth-stencil-state-get-depth-test-enable +s+) (nvn-depth-stencil-state-get-depth-write-enable +s+)
      (nvn-depth-stencil-state-get-depth-func +s+) (nvn-depth-stencil-state-get-stencil-test-enable +s+)
      (nvn-depth-stencil-state-get-stencil-func +s+ 1) (nvn-depth-stencil-state-get-stencil-func +s+ 2)
      (nvn-depth-stencil-state-get-stencil-func +s+ 3))
(clear-out)
(nvn-depth-stencil-state-get-stencil-op +s+ +nvn-face-front+ (o 0) (o 1) (o 2))
(nvn-depth-stencil-state-get-stencil-op +s+ +nvn-face-back+ (o 3) (o 4) (o 5))
(show "stencil ops front 2 3 4, back 5 7 8, each 4 bytes"
      (nr64 (o 0)) (nr64 (o 1)) (nr64 (o 2)) (nr64 (o 3)) (nr64 (o 4)) (nr64 (o 5)))

;;; ---- the polygon, multisample and vertex states ------------------------------------------------------------

(nvn-polygon-state-set-defaults +s+)
(show "polygon defaults: cull, front, mode, offsets" (nvn-polygon-state-get-cull-face +s+)
      (nvn-polygon-state-get-front-face +s+) (nvn-polygon-state-get-polygon-mode +s+)
      (nvn-polygon-state-get-polygon-offset-enables +s+))
(nvn-polygon-state-set-cull-face +s+ 3)
(nvn-polygon-state-set-front-face +s+ 0)
(nvn-polygon-state-set-polygon-mode +s+ 1)
(nvn-polygon-state-set-polygon-offset-enables +s+ 5)
(show "polygon set: 3 0 1 5" (nvn-polygon-state-get-cull-face +s+) (nvn-polygon-state-get-front-face +s+)
      (nvn-polygon-state-get-polygon-mode +s+) (nvn-polygon-state-get-polygon-offset-enables +s+))

(nvn-multisample-state-set-defaults +s+)
(show "multisample defaults: enable, samples, alpha to coverage"
      (nvn-multisample-state-get-multisample-enable +s+) (nvn-multisample-state-get-samples +s+)
      (nvn-multisample-state-get-alpha-to-coverage-enable +s+))
(nvn-multisample-state-set-multisample-enable +s+ 0)
(nvn-multisample-state-set-samples +s+ 4)
(nvn-multisample-state-set-alpha-to-coverage-enable +s+ 1)
(show "multisample set: 0 4 1" (nvn-multisample-state-get-multisample-enable +s+)
      (nvn-multisample-state-get-samples +s+) (nvn-multisample-state-get-alpha-to-coverage-enable +s+))

(nvn-vertex-attrib-state-set-defaults +s+)
(nvn-vertex-attrib-state-set-format +s+ #x2A #x1234)
(nvn-vertex-attrib-state-set-stream-index +s+ 13)
(clear-out)
(nvn-vertex-attrib-state-get-format +s+ (o 0) (o 1))
(show "vertex attrib: format 2A (4 bytes), offset 1234 (8 bytes), stream 13 (D)" (nr64 (o 0)) (nr64 (o 1))
      (nvn-vertex-attrib-state-get-stream-index +s+))
(nvn-vertex-stream-state-set-defaults +s+)
(nvn-vertex-stream-state-set-stride +s+ 40)
(nvn-vertex-stream-state-set-divisor +s+ 3)
(show "vertex stream: stride 40 (28), divisor 3" (nvn-vertex-stream-state-get-stride +s+)
      (nvn-vertex-stream-state-get-divisor +s+))

;;; ---- the debug calls ----------------------------------------------------------------------------------------

(nvn-reset)
(show "debug domain IDs" (nvn-device-generate-debug-domain-id) (nvn-device-generate-debug-domain-id)
      (nvn-device-generate-debug-domain-id))
(nvn-reset)
(show "after nvn-reset" (nvn-device-generate-debug-domain-id))

;;; ---- the lookups and the trap ------------------------------------------------------------------------------

(defun put-name (a text)
  (loop for c across text for k from 0 do (nw8 (+ a k) (char-code c)))
  (nw8 (+ a (length text)) 0)
  a)

(hook-install)
(defvar *names*
  '("nvnBlendStateGetBlendEquation" "nvnBlendStateGetBlendFunc" "nvnBlendStateGetBlendTarget"
    "nvnChannelMaskStateGetChannelMask" "nvnColorStateGetAlphaTest" "nvnColorStateGetBlendEnable"
    "nvnColorStateGetLogicOp" "nvnDepthStencilStateGetDepthFunc" "nvnDepthStencilStateGetDepthTestEnable"
    "nvnDepthStencilStateGetDepthWriteEnable" "nvnDepthStencilStateGetStencilFunc"
    "nvnDepthStencilStateGetStencilOp" "nvnDepthStencilStateGetStencilTestEnable"
    "nvnMultisampleStateGetAlphaToCoverageEnable" "nvnMultisampleStateGetMultisampleEnable"
    "nvnMultisampleStateGetSamples" "nvnPolygonStateGetCullFace" "nvnPolygonStateGetFrontFace"
    "nvnPolygonStateGetPolygonMode" "nvnPolygonStateGetPolygonOffsetEnables" "nvnVertexAttribStateGetFormat"
    "nvnVertexAttribStateGetStreamIndex" "nvnVertexStreamStateGetDivisor" "nvnVertexStreamStateGetStride"
    "nvnBufferGetDebugID" "nvnBufferSetDebugLabel" "nvnCommandBufferInsertCheckpointDynamic"
    "nvnCommandBufferInsertCheckpointStatic" "nvnCommandBufferInsertDebugMarker"
    "nvnCommandBufferInsertDebugMarkerCompute" "nvnCommandBufferInsertDebugMarkerDynamic"
    "nvnCommandBufferInsertDebugMarkerGraphics" "nvnCommandBufferInsertDebugMarkerStatic"
    "nvnCommandBufferPopDebugGroup" "nvnCommandBufferPopDebugGroupCompute" "nvnCommandBufferPopDebugGroupGraphics"
    "nvnCommandBufferPopDebugGroupId" "nvnCommandBufferPushDebugGroup" "nvnCommandBufferPushDebugGroupCompute"
    "nvnCommandBufferPushDebugGroupDynamic" "nvnCommandBufferPushDebugGroupGraphics"
    "nvnCommandBufferPushDebugGroupStatic" "nvnCommandBufferSetDebugLabel" "nvnDeviceApplyDeferredFinalizes"
    "nvnDeviceGenerateDebugDomainId" "nvnDeviceInstallDebugCallback" "nvnDeviceIsExternalDebuggerAttached"
    "nvnDeviceSetAutomaticCheckpointsByDebugGroup" "nvnDeviceSetAutomaticCheckpointsEnable"
    "nvnDeviceSetAutomaticCheckpointsMask" "nvnDeviceSetAutomaticCheckpointsSamplingInterval"
    "nvnDeviceSetCheckpointCallStacksEnable" "nvnDeviceSetCheckpointMaxCallStacksDepth" "nvnDeviceSetDebugLabel"
    "nvnDeviceWalkDebugDatabase" "nvnMemoryPoolSetDebugLabel" "nvnProgramSetDebugLabel" "nvnQueueSetDebugLabel"
    "nvnSamplerGetDebugID" "nvnSamplerPoolSetDebugLabel" "nvnSamplerSetDebugLabel"
    "nvnSetExternalDebuggerEnabledNVX" "nvnTextureGetDebugID" "nvnTexturePoolSetDebugLabel"
    "nvnTextureSetDebugLabel"))
(defun lookup (name) (nvn-device-get-proc-address 0 (put-name +str+ name)))
(let ((zero (remove-if-not (lambda (n) (= (lookup n) 0)) *names*)))
  (format t "lookups: ~D names, ~D give 0~{ ~A~}~%" (length *names*) (length zero) zero))

(defun trap (name &rest args)
  "call the stub that NAME's lookup gave, with ARGS in X0.., from 0x400000 -> X0"
  (let ((cpu (make-a64)) (stub (lookup name)))
    (loop for a in args for i from 0 do (setf (aref (a64-x cpu) i) a))
    (setf (aref (a64-x cpu) 30) #x400000)
    (hook-trap cpu (ldb (byte 16 5) (nr32 stub)))
    (aref (a64-x cpu) 0)))

(nvn-color-state-set-defaults +s+)
(nvn-color-state-set-blend-enable +s+ 4 1)
(show "trap: nvnColorStateGetBlendEnable 4, 5, -1 (all ones in w1)" (trap "nvnColorStateGetBlendEnable" +s+ 4)
      (trap "nvnColorStateGetBlendEnable" +s+ 5) (trap "nvnColorStateGetBlendEnable" +s+ #xFFFFFFFF))
(nvn-depth-stencil-state-set-defaults +s+)
(nvn-depth-stencil-state-set-stencil-op +s+ +nvn-face-back+ 5 7 8)
(clear-out)
(trap "nvnDepthStencilStateGetStencilOp" +s+ 2 (o 0) (o 1) (o 2))
(show "trap: nvnDepthStencilStateGetStencilOp back 5 7 8" (nr64 (o 0)) (nr64 (o 1)) (nr64 (o 2)))
(show "trap: nvnDeviceGenerateDebugDomainId, nvnCommandBufferInsertCheckpointStatic, nvnTextureGetDebugID"
      (trap "nvnDeviceGenerateDebugDomainId" 0 0) (trap "nvnCommandBufferInsertCheckpointStatic" 0 0)
      (trap "nvnTextureGetDebugID" +s+))
