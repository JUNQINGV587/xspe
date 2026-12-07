;;;; debug.lisp - the NVN calls for NVIDIA's debug tools: labels, markers, groups, checkpoints, the debugger.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; After ScarletNX's src/nx/gpu/nvn/nvn_object.c, nvn_cmd.c and nvn.hook ([SCARLETNX]).
;;;;
;;;; These calls name the work for NVIDIA's tools. The release driver
;;;; records nothing for them, and nothing reads them back, so each one has
;;;; no effect and gives the value that ScarletNX gives: a debug ID of 0
;;;; (only the debug layer numbers objects), no external debugger, true for
;;;; the checkpoint settings and the checkpoints, and a new debug domain ID
;;;; at each call, counting up from 0. The labels, markers and groups write
;;;; nothing into the command buffer. A game that looks one up gets a
;;;; function in place of 0.

(in-package :sys.nx.nvn)

(defun nvn-device-generate-debug-domain-id ()
  "a new debug domain ID, counting up from 0 at each call"
  (let ((id *nvn-debug-domain*))
    (declare (type (unsigned-byte 32) id))
    (setq *nvn-debug-domain* (wrap 32 (+ id 1)))
    id))

;;; ---- the device and the debugger ------------------------------------------------------------------------------

(defhook nvn-set-external-debugger-enabled-nvx (enabled) 0)
(defhook nvn-device-apply-deferred-finalizes (d age) 0)
(defhook nvn-device-generate-debug-domain-id (d name) (nvn-device-generate-debug-domain-id))
(defhook nvn-device-install-debug-callback (d fn data enable) 0)
(defhook nvn-device-is-external-debugger-attached (d) 0)
(defhook nvn-device-walk-debug-database (d kind fn data) 0)
(defhook nvn-device-set-automatic-checkpoints-by-debug-group (d on) 1)
(defhook nvn-device-set-automatic-checkpoints-enable (d on) 1)
(defhook nvn-device-set-automatic-checkpoints-mask (d mask) 1)
(defhook nvn-device-set-automatic-checkpoints-sampling-interval (d interval) 1)
(defhook nvn-device-set-checkpoint-call-stacks-enable (d on) 1)
(defhook nvn-device-set-checkpoint-max-call-stacks-depth (d depth) 1)

;;; ---- the objects' labels and IDs ------------------------------------------------------------------------------

(defhook nvn-device-set-debug-label (o label) 0)
(defhook nvn-queue-set-debug-label (o label) 0)
(defhook nvn-command-buffer-set-debug-label (o label) 0)
(defhook nvn-memory-pool-set-debug-label (p label) 0)
(defhook nvn-buffer-set-debug-label (buf label) 0)
(defhook nvn-texture-set-debug-label (tex label) 0)
(defhook nvn-sampler-set-debug-label (s label) 0)
(defhook nvn-texture-pool-set-debug-label (o label) 0)
(defhook nvn-sampler-pool-set-debug-label (o label) 0)
(defhook nvn-program-set-debug-label (o label) 0)
(defhook nvn-sync-set-debug-label (o label) 0)
(defhook nvn-window-set-debug-label (o label) 0)
(defhook nvn-buffer-get-debug-id (buf) 0)
(defhook nvn-texture-get-debug-id (tex) 0)
(defhook nvn-sampler-get-debug-id (s) 0)

;;; ---- the command buffer's markers, groups and checkpoints -----------------------------------------------------

(defhook nvn-command-buffer-insert-debug-marker (cb text) 0)
(defhook nvn-command-buffer-insert-debug-marker-dynamic (cb domain text) 0)
(defhook nvn-command-buffer-insert-debug-marker-static (cb domain text) 0)
(defhook nvn-command-buffer-push-debug-group (cb domain text) 0)
(defhook nvn-command-buffer-push-debug-group-dynamic (cb domain text) 0)
(defhook nvn-command-buffer-push-debug-group-static (cb domain text) 0)
(defhook nvn-command-buffer-pop-debug-group (cb) 0)
(defhook nvn-command-buffer-pop-debug-group-id (cb domain) 0)
(defhook nvn-command-buffer-insert-checkpoint-dynamic (cb label) 1)
(defhook nvn-command-buffer-insert-checkpoint-static (cb label) 1)
