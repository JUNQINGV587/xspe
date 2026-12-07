;;;; kmd.lisp - the kernel's interfaces (src/isa/adreno/kmd.lisp): their numbers, and the steps run against a kernel in Lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. Every ioctl number and argument struct the steps take (kmdlayout.lisp checks them against the
;;;;    headers in REGEN mode; here they are printed, so a change shows).
;;;; 2. The steps against the reference bodies' kernels: none (no node: each refusal names what it
;;;;    tried), msm and KGSL (each ioctl printed with the struct it was given): open, the chip checked,
;;;;    a context, two buffers, a command stream that writes a value into the second (CP_MEM_WRITE)
;;;;    written into the first, its submission and the wait.

(in-package :isa.adreno)

(format t "model ~(~A~), chip id ~8,'0X~%" (adreno-model) +kmd-model-chip-id+)
(dolist (i *kmd-ioctls*)
  (format t "~A: ~8,'0X~%" (first i) (kmd-ioctl-number (first i))))
(dolist (s (reverse *kmd-structs*))
  (format t "~A: ~D bytes~{ ~{~A@~D~}~}~%" (first s) (second s)
          (mapcar (lambda (f) (list (first f) (second f))) (fourth s))))

(defun memwrite-stream (k dst value)
  "into buffer 0: CP_MEM_WRITE of VALUE to buffer DST's start, then a CP_NOP: the dwords written"
  (let ((words (list (adreno-pkt7 (adreno-op "CP_MEM_WRITE") 3)
                     (ldb (byte 32 0) (aref (kmd-iova k) dst)) (ldb (byte 32 32) (aref (kmd-iova k) dst)) value
                     (adreno-pkt7 (adreno-op "CP_NOP") 0))))
    (loop for w in words for i from 0 do (host-adreno-map-write32 (aref (kmd-map k) 0) (* 4 i) w))
    (length words)))

(defun run-steps (kernel)
  (setq *kmd-kernel* kernel *kmd-maps* nil)
  (format t "~%kernel ~(~A~):~%" kernel)
  (let ((k (make-kmd)))
    (when (= (if (eq kernel :msm) (kmd-open-msm k) (kmd-open-kgsl k)) 1)
      (format t "open: fd ~D~%" (kmd-fd k))
      (when (and (= (kmd-check-chip k) 1) (= (kmd-context k) 1))
        (format t "chip ~8,'0X, queue ~D~%" (kmd-chip k) (kmd-queue k))
        (let ((a (kmd-alloc k 4096)) (b (kmd-alloc k 4096)))
          (format t "buffers ~D at ~X, ~D at ~X~%" a (aref (kmd-iova k) a) b (aref (kmd-iova k) b))
          (let ((n (memwrite-stream k b #xC0FFEE)))
            (format t "stream:~{ ~8,'0X~}~%" (loop for i below n collect (host-adreno-map-read32 (aref (kmd-map k) 0) (* 4 i))))
            (when (= (kmd-submit k 0 n) 1)
              (format t "submitted: fence ~D~%" (kmd-fence k))
              (format t "wait: ~D~%" (kmd-wait k 1000)))))))))

(run-steps :none)
(let ((k (make-kmd))) (format t "msm: ~D~%" (kmd-open-msm k)))
(run-steps :kgsl)
(run-steps :msm)
