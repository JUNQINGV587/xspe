;;;; devrun.lisp - the first run on a device: a command stream that writes a value into GPU memory, submitted and read back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Not a ctest (no device here): src/isa/adreno/README.md, "Running on a device", gives the commands
;;;; that build it for a phone and run it, each needing the maintainer's OK. It opens KGSL's node on
;;;; Android and the msm render node elsewhere, checks the chip against the build's model, makes a
;;;; context, allocates two buffers, writes CP_MEM_WRITE of C0FFEE to the second into the first, submits
;;;; it, waits a second, and reads the second back: "adreno: PASS" when it holds C0FFEE.

(in-package :isa.adreno)

(defvar *dev* (make-kmd))
(declaim (type kmd *dev*))

(defun devrun-stream (k)
  (declare (type kmd k))
  (let ((m (aref (kmd-map k) 0)) (dst (aref (kmd-iova k) 1)))
    (host-adreno-map-write32 m 0 (adreno-pkt7 (adreno-op "CP_MEM_WRITE") 3))
    (host-adreno-map-write32 m 4 (ldb (byte 32 0) dst))
    (host-adreno-map-write32 m 8 (ldb (byte 32 32) dst))
    (host-adreno-map-write32 m 12 #xC0FFEE)
    (host-adreno-map-write32 m 16 (adreno-pkt7 (adreno-op "CP_NOP") 0))
    5))

(define-entry main "main" ()
  (let ((k *dev*))
    ;; KGSL on Android, else the msm render node (a host without KGSL says so first)
    (when (= (if (= (kmd-open-kgsl k) 1) 1 (kmd-open-msm k)) 1)
      (when (and (= (kmd-check-chip k) 1) (= (kmd-context k) 1) (= (kmd-alloc k 4096) 0) (= (kmd-alloc k 4096) 1))
        (host-adreno-map-write32 (aref (kmd-map k) 1) 0 0)
        (when (and (= (kmd-submit k 0 (devrun-stream k)) 1) (= (kmd-wait k 1000) 1))
          (let ((v (host-adreno-map-read32 (aref (kmd-map k) 1) 0)))
            (host-write-string (if (= v #xC0FFEE) "adreno: PASS" "adreno: FAIL, the buffer holds "))
            (unless (= v #xC0FFEE) (host-write-hex v 8))
            (host-newline)))))))

#-ctil (main)
