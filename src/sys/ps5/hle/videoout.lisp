;;;; videoout.lisp - libSceVideoOut's functions the PS5 adds: buffer attributes and registration, version 2.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The rest of the library is the Orbis HLE's (src/sys/orbis/hle/videoout.lisp),
;;;; whose port, flips and events these buffers go through. The PS5's buffer
;;;; attribute has a 64-bit pixel format and DCC fields:
;;;;
;;;;   SceVideoOutBufferAttribute2 (#x50 bytes) {u32 reserved0, tiling_mode,
;;;;     aspect_ratio, width, height, pitch_in_pixel; u64 option, pixel_format,
;;;;     dcc_cb_register_clear_color; u32 dcc_control, pad0; u64 reserved1[3]}
;;;;   SceVideoOutBuffers (#x20 bytes) {void *data, *metadata, *reserved[2]}
;;;;
;;;; and registration takes a set (an attribute group, 0-3) and a category
;;;; (0 uncompressed, 1 compressed: DCC; #x10, a headset's, is not
;;;; described). Layouts, arguments, checks and error codes as KytyPS5's
;;;; src/graphics/presentation/videoOut.cpp (VideoOutSetBufferAttribute2,
;;;; VideoOutRegisterBuffers2) and src/libs/errno.h have them [KYTYPS5]. A
;;;; registered buffer is the render-target tile mode's whatever its
;;;; attribute (src/sys/ps5/display.lisp).

(in-package :sys.ps5)

(defconstant +vo-error-invalid-value+ #x80290001)
(defconstant +vo-error-invalid-address+ #x80290002)
(defconstant +vo-error-invalid-index+ #x8029000A)
(defconstant +vo-error-invalid-handle+ #x8029000B)
(defconstant +vo-error-slot-occupied+ #x80290010)
(defconstant +vo-error-invalid-option+ #x8029001A)
(defconstant +vo-error-invalid-category+ #x8029001D)
(defconstant +vo-groups-max+ 4)

(declaim (type (simple-array u8 (4)) *vo2-group-used*) (type (simple-array u8 (16)) *vo2-buffer-used*))
(defparameter *vo2-group-used* (make-array 4 :element-type 'u8 :initial-element 0))
(defparameter *vo2-buffer-used* (make-array 16 :element-type 'u8 :initial-element 0))

;; (*attr pixel_format tiling_mode width height option [stack] dcc_control dcc_clear_color)
(defhle "libSceVideoOut" "sceVideoOutSetBufferAttribute2" (attr format tiling width height option)
  (dotimes (i 10) (mem-write 64 (+ attr (* 8 i)) 0 :le))
  (mem-write 32 (+ attr 4) tiling :le) (mem-write 32 (+ attr 12) width :le)
  (mem-write 32 (+ attr 16) height :le) (mem-write 64 (+ attr 24) option :le)
  (mem-write 64 (+ attr 32) format :le) (mem-write 64 (+ attr 40) (stack-arg 1) :le)
  (mem-write 32 (+ attr 48) (stack-arg 0) :le)
  0)

(defun vo2-register (set start buffers count attr category)
  "register COUNT buffers from BUFFERS at START with the attribute ATTR as group SET -> 0 or an error"
  (declare (type u64 set start buffers count attr category))
  (cond ((= buffers 0) +vo-error-invalid-address+)
        ((= attr 0) +vo-error-invalid-option+)
        ((or (>= set +vo-groups-max+) (>= start +display-buffers+) (< count 1) (> count +display-buffers+)
             (> (+ start count) +display-buffers+))
         +vo-error-invalid-value+)
        ((and (/= category 0) (/= category 1)) +vo-error-invalid-category+)
        ((= (aref *vo2-group-used* set) 1) +vo-error-invalid-index+)
        (t (let ((busy 0))
             (dotimes (i count) (when (= (aref *vo2-buffer-used* (+ start i)) 1) (setq busy 1)))
             (if (= busy 1)
                 +vo-error-slot-occupied+
                 (let ((format (mem-read 64 (+ attr 32) :le)) (w (mem-read 32 (+ attr 12) :le))
                       (h (mem-read 32 (+ attr 16) :le)))
                   (setf (aref *vo2-group-used* set) 1)
                   (dotimes (i count)
                     (let ((a (mem-read 64 (+ buffers (* 32 i)) :le)) (k (wrap 32 (+ start i))))
                       (setf (aref *vo2-buffer-used* k) 1)
                       (display-register k (wrap 32 a) format (mem-read 32 (+ attr 4) :le) w h w)
                       (say 1 "videoout: buffer " (udec k) " at " (hex a 8) " " (udec w) "x" (udec h)
                            " format " (hex format 16) " category " (udec category))))
                   0))))))

;; (handle set_index buffer_index_start *buffers buffer_num *attr [stack] category option)
(defhle "libSceVideoOut" "sceVideoOutRegisterBuffers2" (handle set start buffers count attr)
  (cond ((/= handle 1) +vo-error-invalid-handle+)
        ((/= (stack-arg 1) 0) +vo-error-invalid-option+)
        (t (vo2-register set start buffers count attr (wrap 32 (stack-arg 0))))))
