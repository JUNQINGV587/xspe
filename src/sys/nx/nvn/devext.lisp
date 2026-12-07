;;;; devext.lisp - the device's handles, timestamps and hints, its command and message buffers, the events' getters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; After ScarletNX's src/nx/gpu/nvn/nvn_object.c and nvn_obj.h ([SCARLETNX]).
;;;;
;;;; A texel fetch handle is the texture's id with bit 32 set, as a separate
;;;; texture's. A uniform buffer's handle is the address in 16-byte units in
;;;; the low bits and the size in 16-byte units, rounded up, from bit 45, as
;;;; the game's driver makes it. A counter's timestamp (the second word of
;;;; its 16-byte report) is in the GPU's ticks, 384 for each 625 ns.
;;;;
;;;; The fast clear values are hints to the hardware's compression, and each
;;;; one is taken (1). The intermediate shader cache and the release of a
;;;; command handle do nothing, as the release driver returns at once. The
;;;; sizes of an acceleration structure are made up (0x10000 each), as in
;;;; ScarletNX, for a game that sizes its structures as it starts; this is
;;;; said once.
;;;;
;;;; A device command buffer (0x30 bytes) and a device message buffer (0x28
;;;; bytes) keep their fields at the offsets of the game's driver. Their
;;;; SetDefaults keeps the device.

(in-package :sys.nx.nvn)

;; NVNdeviceCommandBuffer
(defconstant +dcb-device+ 0)
(defconstant +dcb-memory+ 8)
(defconstant +dcb-offset+ 16)
(defconstant +dcb-size+ 24)
(defconstant +dcb-command-size+ 32)
(defconstant +dcb-compute-size+ 40)
(defconstant +dcb-bytes+ #x30)
;; NVNdeviceMessageBuffer
(defconstant +dmb-device+ 0)
(defconstant +dmb-pool+ 8)
(defconstant +dmb-offset+ 16)               ; i32
(defconstant +dmb-size+ 20)                 ; i32
(defconstant +dmb-begin+ 24)
(defconstant +dmb-end+ 32)
(defconstant +dmb-bytes+ #x28)

(defun nvn-uniform-buffer-handle (address size)
  (declare (type (unsigned-byte 64) address size))
  (logior (logand (wrap 64 (+ #x1E0000000000 (ash size 41))) #xFFFFE00000000000) (ash address -4)))

(defun nvn-ns-of-ticks (ticks)
  "the GPU's TICKS (384 for each 625 ns) in ns, with no overflow of the product"
  (declare (type (unsigned-byte 64) ticks))
  (+ (* (floor ticks 384) 625) (floor (* (mod ticks 384) 625) 384)))

(defun nvn-keep-device (b bytes dev-off)
  "zero the BYTES of B, but keep its device at DEV-OFF"
  (declare (type (unsigned-byte 64) b bytes dev-off))
  (let ((d (nr64 (+ b dev-off))))
    (declare (type (unsigned-byte 64) d))
    (nvn-zero b bytes)
    (nw64 (+ b dev-off) d))
  nil)

(defun nvn-acceleration-sizes (size scratch update)
  (declare (type (unsigned-byte 64) size scratch update))
  (when (nvn-say-once 63)
    (say 0 "nvn: an acceleration structure's sizes asked for, and made up: no ray tracing"))
  (nw64 size #x10000)
  (nw64 scratch #x10000)
  (nw64 update #x10000)
  nil)

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defhook nvn-device-get-texel-fetch-handle (d id) (logior (wrap 64 id) (ash 1 32)))
(defhook nvn-device-get-uniform-buffer-handle (d address size) (nvn-uniform-buffer-handle address size))
(defhook nvn-device-get-timestamp-in-nanoseconds (d counter) (nvn-ns-of-ticks (nr64 (+ counter 8))))
(defhook nvn-device-register-fast-clear-color (d color format) 1)
(defhook nvn-device-register-fast-clear-colori (d color format) 1)
(defhook nvn-device-register-fast-clear-colorui (d color format) 1)
(defhook nvn-device-register-fast-clear-depth (d depth) 1)
(defhook nvn-device-register-fast-clear-stencil (d stencil) 1)
(defhook nvn-device-set-intermediate-shader-cache (d on) 0)
(defhook nvn-device-finalize-command-handle (d handle) 0)
(defhook nvn-device-calculate-acceleration-structure-memory-requirements (d info size scratch update)
  (nvn-acceleration-sizes size scratch update))

(defhook nvn-device-command-buffer-set-defaults (b) (nvn-keep-device b +dcb-bytes+ +dcb-device+))
(defhook nvn-device-command-buffer-set-device (b d) (nw64 (+ b +dcb-device+) d) 0)
(defhook nvn-device-command-buffer-set-storage (b pool offset size)
  (nw64 (+ b +dcb-memory+) pool)
  (nw64 (+ b +dcb-offset+) (wrap 64 offset))
  (nw64 (+ b +dcb-size+) size)
  0)
(defhook nvn-device-command-buffer-set-command-memory-size (b size) (nw64 (+ b +dcb-command-size+) size) 0)
(defhook nvn-device-command-buffer-set-compute-memory-size (b size) (nw64 (+ b +dcb-compute-size+) size) 0)

(defhook nvn-device-message-buffer-set-defaults (b) (nvn-keep-device b +dmb-bytes+ +dmb-device+))
(defhook nvn-device-message-buffer-set-device (b d) (nw64 (+ b +dmb-device+) d) 0)
(defhook nvn-device-message-buffer-set-storage (b pool offset size)
  (nw64 (+ b +dmb-pool+) pool)
  (nw32 (+ b +dmb-offset+) (wrap 32 offset))
  (nw32 (+ b +dmb-size+) (wrap 32 size))
  0)
(defhook nvn-device-message-buffer-end-messages (b)
  (nw64 (+ b +dmb-begin+) 0)
  (nw64 (+ b +dmb-end+) 0)
  0)

(defhook nvn-event-builder-get-memory-pool (b) (nr64 (+ b +evtb-pool+)))
(defhook nvn-event-builder-get-memory-offset (b) (nr64 (+ b +evtb-offset+)))
(defhook nvn-event-builder-get-storage (b offset)
  (nw64 offset (nr64 (+ b +evtb-offset+)))
  (nr64 (+ b +evtb-pool+)))
(defhook nvn-event-get-memory-pool (e) (nr64 (+ e +evt-pool+)))
(defhook nvn-event-get-memory-offset (e) (nr64 (+ e +evt-offset+)))
