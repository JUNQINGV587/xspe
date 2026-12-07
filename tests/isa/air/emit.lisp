;;;; emit.lisp - Emit reference vertex, fragment ([[color(0)]]), and compute MTLB/AIR modules.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.air)

(defvar *air-out-dir* nil "When bound to a directory path, write vs/fs/cs.metallib there.")

(defun write-metallib-file (path lib len)
  (with-open-file (f path :direction :output :if-exists :supersede
                     :element-type '(unsigned-byte 8))
    (let ((buf (air-mtlb-bytes lib)))
      (dotimes (i len)
        (write-byte (aref buf i) f)))))

(defun show-mtlb (label sh len)
  (let* ((lib (ash-mtlb sh))
         (buf (air-mtlb-bytes lib)))
    (format t "~A: failed=~D overflow=~D bc=~D mtlb=~D type=~D magic=#x~2,'0X~2,'0X~2,'0X~2,'0X ver=~D.~D.~D hash="
            label
            (ais-failed sh)
            (am-overflow lib)
            (air-bc-length (ash-bc sh))
            len
            (aref (am-fn-type lib) 0)
            (aref buf 3) (aref buf 2) (aref buf 1) (aref buf 0)
            (logand (aref buf 4) #xFF) (aref buf 6) (aref buf 8))
    (dotimes (k 32)
      (format t "~2,'0X" (aref (am-fn-hash lib) k)))
    (terpri)))

(defun build-ref-vertex (sh)
  (let ((iface (make-shade-iface)))
    (shade-iface-reset iface (gfx-code shade-stage vertex))
    (shade-iface-input iface 0 (gfx-code shade-slot attribute) 0 (gfx-code shade-interp smooth))
    (shade-iface-input iface 1 (gfx-code shade-slot attribute) 1 (gfx-code shade-interp smooth))
    (setf (sif-in-used iface) #b11)
    (shade-iface-output iface 0 (gfx-code shade-slot position) 0)
    (shade-iface-output iface 1 (gfx-code shade-slot varying) 0)
    (setf (sif-out-used iface) #b11)
    (ais-begin-vertex sh iface)
    (ais-out sh 0 (ais-in sh 0))
    (ais-out sh 1 (ais-in sh 1))
    (ais-finish sh)))

(defun build-ref-fragment (sh)
  ;; Fragment shader with [[color(0)]] programmable blending: out = in.col + prev
  (let ((iface (make-shade-iface)))
    (shade-iface-reset iface (gfx-code shade-stage fragment))
    (shade-iface-input iface 0 (gfx-code shade-slot frag-coord) 0 (gfx-code shade-interp noperspective))
    (shade-iface-input iface 1 (gfx-code shade-slot varying) 0 (gfx-code shade-interp smooth))
    (setf (sif-in-used iface) #b11)
    (setf (sif-reads-color iface) 1)
    (shade-iface-output iface 0 (gfx-code shade-slot color) 0)
    (setf (sif-out-used iface) #b1)
    (ais-begin-fragment sh iface)
    (let* ((col (ais-in sh 1))
           (prev (ash-color-in-handle sh))
           (sum (ais-fop sh +aty-v4f32+ +binop-add+ col prev)))
      (ais-out sh 0 sum))
    (ais-finish sh)))

(defun build-ref-compute (sh)
  ;; Compute kernel: out[tid] = a[tid] + b[tid] (device float4 buffers 0,1,2)
  (ais-begin-compute sh)
  (let* ((pa (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-v4f32-dev+ 0 0))
         (pb (ais-add-param sh +ap-buf-dev-ro+ +aty-ptr-v4f32-dev+ 1 0))
         (pout (ais-add-param sh +ap-buf-dev-rw+ +aty-ptr-v4f32-dev+ 2 0))
         (tid (ais-add-param sh +ap-tid+ +aty-i32+ 0 0))
         (va (ais-buffer-load sh pa +aty-v4f32+ +aty-ptr-v4f32-dev+ tid 16))
         (vb (ais-buffer-load sh pb +aty-v4f32+ +aty-ptr-v4f32-dev+ tid 16))
         (sum (ais-fop sh +aty-v4f32+ +binop-add+ va vb)))
    (ais-buffer-store sh pout +aty-v4f32+ +aty-ptr-v4f32-dev+ tid sum 16)
    (ais-ret sh 0))
  (ais-finish sh))

(let ((sh (make-air-shader)))
  (let ((vs-len (build-ref-vertex sh)))
    (show-mtlb "vs" sh vs-len)
    (when *air-out-dir*
      (write-metallib-file (format nil "~A/vs.metallib" *air-out-dir*) (ash-mtlb sh) vs-len)))
  (let ((fs-len (build-ref-fragment sh)))
    (show-mtlb "fs" sh fs-len)
    (when *air-out-dir*
      (write-metallib-file (format nil "~A/fs.metallib" *air-out-dir*) (ash-mtlb sh) fs-len)))
  (let ((cs-len (build-ref-compute sh)))
    (show-mtlb "cs" sh cs-len)
    (when *air-out-dir*
      (write-metallib-file (format nil "~A/cs.metallib" *air-out-dir*) (ash-mtlb sh) cs-len))))
