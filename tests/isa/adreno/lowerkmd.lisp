;;;; lowerkmd.lisp - the steps lowered to C with the adreno resolute, on a host with no Adreno: what each refusal names.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; KGSL's node is absent from any host but an Adreno phone: its refusal names /dev/kgsl-3d0 and the
;;;; error. The msm scan opens each render node there is, asks its driver (DRM_IOCTL_VERSION) and closes
;;;; each that another driver owns (amdgpu here); its refusal names the range it tried.

(in-package :isa.adreno)

(defvar *kmd0* (make-kmd))
(declaim (type kmd *kmd0*))

(define-entry main "main" ()
  (let ((kgsl (kmd-open-kgsl *kmd0*)))
    (host-write-string "kgsl open: ")
    (host-write-dec kgsl)
    (host-newline))
  (let ((msm (kmd-open-msm *kmd0*)))
    (host-write-string "msm open: ")
    (host-write-dec msm)
    (host-newline)))

#-ctil (main)
