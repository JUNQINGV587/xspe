;;;; smoke.lisp - the freebsd-drm host's first run: a batch that writes a value into a buffer, run and read back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; It opens i915's render node, checks the device against the build's model, makes a context, allocates
;;;; two buffers (the batch, the target), writes the batch MI_STORE_DATA_IMM (C0FFEE15 to the target's
;;;; byte 16), MI_BATCH_BUFFER_END and an MI_NOOP (a batch's length a multiple of 8 bytes), runs it on the
;;;; render engine, waits, and reads the target back: "i915: PASS" when it holds C0FFEE15. Evaluated, the
;;;; reference kernel answers (the test i915_drm); lowered (the target i915_smoke), the device does.

(in-package :isa.i915)

(defvar *smoke* (make-i915-drm))
(declaim (type i915-drm *smoke*))

(defun smoke-batch (d)
  "the batch in buffer 0: its dwords"
  (declare (type i915-drm d))
  (let ((m (aref (drm-map d) 0)) (dst (+ (aref (drm-gpu d) 1) 16)))
    (host-dev-map-write32 m 0 (i915-cmd-header "MI_STORE_DATA_IMM"))
    (host-dev-map-write32 m 4 (ldb (byte 32 0) dst))
    (host-dev-map-write32 m 8 (ldb (byte 32 32) dst))
    (host-dev-map-write32 m 12 #xC0FFEE15)
    (host-dev-map-write32 m 16 (i915-cmd-header "MI_BATCH_BUFFER_END"))
    (host-dev-map-write32 m 20 (i915-cmd-header "MI_NOOP"))
    6))

(define-entry main "main" ()
  (let ((d *smoke*))
    (when (and (= (i915-drm-open d) 1) (= (i915-drm-check-chip d) 1) (= (i915-drm-context d) 1)
               (= (i915-drm-alloc d 4096) 0) (= (i915-drm-alloc d 4096) 1))
      (host-write-string "i915: device ")
      (host-write-hex (drm-chip d) 4)
      (host-write-string ", context ")
      (host-write-dec (drm-ctx d))
      (host-newline)
      (host-dev-map-write32 (aref (drm-map d) 1) 16 0)
      (let ((n (smoke-batch d)))
        (when (and (= (i915-drm-exec d 0 n (i915-kmd-const "I915_EXEC_RENDER")) 1) (= (i915-drm-wait d 0) 1))
          (let ((v (host-dev-map-read32 (aref (drm-map d) 1) 16)))
            (host-write-string "i915: the target holds ")
            (host-write-hex v 8)
            (host-newline)
            (host-write-string (if (= v #xC0FFEE15) "i915: PASS" "i915: FAIL"))
            (host-newline)))))
    (i915-drm-close d)))


