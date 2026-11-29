;;;; gcmsys.lisp - cellGcmSys: RSX initialisation, configuration, display buffers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Scaffold. Records what the game sets up; the RSX side (FIFO, flips,
;;;; local memory) is not connected yet. RSX local memory is at 0xC0000000;
;;;; the IO region (main memory the RSX sees) starts at the ioAddress given
;;;; to _cellGcmInitBody and is mapped at IO offset 0.

(in-package :lps3.hle)

(defconstant cell_gcm_error_failure #x802100FF)
(defconstant cell_gcm_error_no_io_page_table #x80210001)
(defconstant cell_gcm_error_invalid_enum #x80210002)
(defconstant cell_gcm_error_invalid_value #x80210003)
(defconstant cell_gcm_error_invalid_alignment #x80210004)
(defconstant cell_gcm_error_address_overwrap #x80210005)

(defconstant rsx-local-base #xC0000000)
(defconstant rsx-local-size #x0F900000)

(define-guest-struct cell-gcm-config
  (local-address u32) (io-address u32) (local-size u32) (io-size u32)
  (memory-frequency u32) (core-frequency u32))

(define-guest-struct cell-gcm-context-data
  (begin u32) (end u32) (current u32) (callback u32))

(declaim (type (unsigned-byte 32) *gcm-io-address* *gcm-io-size* *gcm-context* *gcm-control*
               *gcm-buffer-count*)
         (type (simple-array (unsigned-byte 32) (8)) *gcm-buf-offset* *gcm-buf-pitch*
               *gcm-buf-width* *gcm-buf-height*))
(defparameter *gcm-io-address* 0)
(defparameter *gcm-io-size* 0)
(defparameter *gcm-context* 0)       ; the CellGcmContextData, 0 before init
(defparameter *gcm-control* 0)       ; the FIFO control registers (put, get, ref)
(defparameter *gcm-buffer-count* 0)
(defparameter *gcm-buf-offset* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gcm-buf-pitch* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gcm-buf-width* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *gcm-buf-height* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))

(defun gcm-reset ()
  (setq *gcm-io-address* 0 *gcm-io-size* 0 *gcm-context* 0 *gcm-control* 0 *gcm-buffer-count* 0)
  (dotimes (i 8)
    (setf (aref *gcm-buf-offset* i) 0 (aref *gcm-buf-pitch* i) 0
          (aref *gcm-buf-width* i) 0 (aref *gcm-buf-height* i) 0)))

(defhle "cellGcmSys" "_cellGcmInitBody" ((context u32) (cmd-size u32) (io-size u32) (io-address u32))
  (cond ((or (= context 0) (= io-address 0)) cell_gcm_error_failure)
        ((/= (logand io-address #xFFFFF) 0) cell_gcm_error_invalid_alignment)
        (t
         (setq *gcm-io-address* io-address
               *gcm-io-size* io-size)
         (when (= *gcm-context* 0)
           (setq *gcm-context* (hle-alloc (guest-sizeof cell-gcm-context-data) 16)
                 *gcm-control* (hle-alloc #x1000 #x1000)))
         ;; the command buffer is the start of the IO region
         ;; TODO: reserve what the real library reserves at its start, and
         ;; set the callback that wraps the buffer
         (guest-set cell-gcm-context-data begin *gcm-context* io-address)
         (guest-set cell-gcm-context-data end *gcm-context* (- (+ io-address cmd-size) 4))
         (guest-set cell-gcm-context-data current *gcm-context* io-address)
         (guest-set cell-gcm-context-data callback *gcm-context* 0)
         (mem-write 32 context *gcm-context*)
         cell_ok)))

(defhle "cellGcmSys" "cellGcmGetConfiguration" ((config u32))
  (:returns void)
  (guest-set cell-gcm-config local-address config rsx-local-base)
  (guest-set cell-gcm-config io-address config *gcm-io-address*)
  (guest-set cell-gcm-config local-size config rsx-local-size)
  (guest-set cell-gcm-config io-size config *gcm-io-size*)
  (guest-set cell-gcm-config memory-frequency config 650000000)
  (guest-set cell-gcm-config core-frequency config 500000000))

(defhle "cellGcmSys" "cellGcmGetControlRegister" ()
  (:returns u32)
  *gcm-control*)

(defhle "cellGcmSys" "cellGcmSetDisplayBuffer"
    ((id u8) (offset u32) (pitch u32) (width u32) (height u32))
  (if (> id 7)
      cell_gcm_error_failure
      (progn
        (setf (aref *gcm-buf-offset* id) offset (aref *gcm-buf-pitch* id) pitch
              (aref *gcm-buf-width* id) width (aref *gcm-buf-height* id) height)
        (when (> (+ id 1) *gcm-buffer-count*) (setq *gcm-buffer-count* (+ id 1)))
        cell_ok)))

(defhle "cellGcmSys" "cellGcmAddressToOffset" ((address u32) (offset u32))
  (cond ((= offset 0) cell_gcm_error_failure)
        ((and (>= address rsx-local-base) (< (- address rsx-local-base) rsx-local-size))
         (mem-write 32 offset (- address rsx-local-base))
         cell_ok)
        ((and (/= *gcm-io-size* 0) (>= address *gcm-io-address*)
              (< (- address *gcm-io-address*) *gcm-io-size*))
         (mem-write 32 offset (- address *gcm-io-address*))
         cell_ok)
        (t cell_gcm_error_failure)))

(defhle "cellGcmSys" "cellGcmGetTiledPitchSize" ((size u32))
  (:returns u32)
  ;; TODO: the table of tiled pitches; the scaffold rounds up to 256
  (logand (+ size 255) (lognot 255)))

(defhle-todo "cellGcmSys"
  "cellGcmGetFlipStatus" "cellGcmResetFlipStatus" "cellGcmSetFlipMode" "cellGcmSetFlipHandler"
  "cellGcmSetVBlankHandler" "cellGcmSetGraphicsHandler" "cellGcmGetLabelAddress"
  "cellGcmGetReportDataAddressLocation" "cellGcmMapMainMemory" "cellGcmMapEaIoAddress"
  "cellGcmUnmapIoAddress" "cellGcmSetTile" "cellGcmSetZcull" "cellGcmBindTile" "cellGcmBindZcull"
  "cellGcmSetWaitFlip" "cellGcmSetPrepareFlip"
  "cellGcmGetCurrentField" "cellGcmGetLastFlipTime" "cellGcmSetDebugOutputLevel"
  "cellGcmInitDefaultFifoMode" "cellGcmSetDefaultFifoSize" "cellGcmGetDefaultCommandWordSize"
  "cellGcmGetDefaultSegmentWordSize" "cellGcmSetUserHandler" "cellGcmSetSecondVFrequency"
  "_cellGcmSetFlipCommand")
