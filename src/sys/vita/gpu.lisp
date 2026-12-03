;;;; gpu.lisp - the PS Vita's GPU in the machine: its time, the values it writes when a scene is done, its draws.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU's state is src/isa/gxm's (*SGX*), which the driver writes (the
;;;; HLE's SceGxm). Here is what the machine adds:
;;;;
;;;;   time     a scene is the GPU's from its end on, and done at
;;;;            *GPU-DONE-AT* (in the guest's instructions): its end, or the
;;;;            previous scene's done, plus +GPU-SCENE-INSNS+ and
;;;;            +GPU-DRAW-INSNS+ a draw (a model of the GPU's time, not a
;;;;            measurement)
;;;;   fences   the values the GPU writes to memory when the work before them
;;;;            is done (a scene's notifications): queued with the done time,
;;;;            written by GPU-TICK, in order, once the guest's time is there
;;;;   events   GXM-EVENT (src/isa/gxm/state.lisp) defined again: each draw's
;;;;            abstract state derived, then drawn by the presenter
;;;;            (src/isel/gxmvk.lisp) when it is open
;;;;
;;;; Nothing here depends on the HLE. The display (display.lisp) shows a
;;;; frame buffer the GPU drew from the presenter's image of it.

(in-package :sys.vita)

(defconstant +gpu-scene-insns+ (* 50 +insns-per-usec+))   ; 50 us a scene
(defconstant +gpu-draw-insns+ (* 2 +insns-per-usec+))     ; 2 us a draw
(defconstant +gpu-fences+ 64)

(declaim (type u64 *gpu-done-at* *gpu-scene-draws* *gpu-fences-written*)
         (type u32 *gpu-fence-count*)
         (type (simple-array u32 (64)) *gpu-fence-address* *gpu-fence-value*)
         (type (simple-array u64 (64)) *gpu-fence-due*))
(defparameter *gpu-done-at* 0)
(defparameter *gpu-scene-draws* 0)
(defparameter *gpu-fences-written* 0)
(defparameter *gpu-fence-count* 0)
(defparameter *gpu-fence-address* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *gpu-fence-value* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *gpu-fence-due* (make-array 64 :element-type 'u64 :initial-element 0))

(defun gpu-write-fences (n)
  "write the N oldest fences"
  (declare (type u32 n))
  (dotimes (i n)
    (mem-write 32 (aref *gpu-fence-address* i) (aref *gpu-fence-value* i) :le))
  (dotimes (i (- *gpu-fence-count* n))
    (setf (aref *gpu-fence-address* i) (aref *gpu-fence-address* (+ i n))
          (aref *gpu-fence-value* i) (aref *gpu-fence-value* (+ i n))
          (aref *gpu-fence-due* i) (aref *gpu-fence-due* (+ i n))))
  (setq *gpu-fence-count* (- *gpu-fence-count* n) *gpu-fences-written* (+ *gpu-fences-written* n))
  nil)

(defun gpu-tick ()
  "the fences whose time has come, written"
  (let ((n 0))
    (declare (type u32 n))
    (loop while (and (< n *gpu-fence-count*) (<= (aref *gpu-fence-due* n) *cpu-insns*)) do (setq n (+ n 1)))
    (unless (= n 0) (gpu-write-fences n)))
  nil)

(defun gpu-fence (address value)
  "VALUE written at ADDRESS once the GPU's work so far is done (the oldest written now when the queue is full)"
  (declare (type u32 address value))
  (when (= *gpu-fence-count* +gpu-fences+) (gpu-write-fences 1))
  (setf (aref *gpu-fence-address* *gpu-fence-count*) address (aref *gpu-fence-value* *gpu-fence-count*) value
        (aref *gpu-fence-due* *gpu-fence-count*) (max *gpu-done-at* *cpu-insns*))
  (setq *gpu-fence-count* (+ *gpu-fence-count* 1))
  nil)

(defun gpu-fence-due (address)
  "the time the last pending fence at ADDRESS is written, 0 when none is pending"
  (declare (type u32 address))
  (let ((due 0))
    (declare (type u64 due))
    (dotimes (i *gpu-fence-count*)
      (when (= (aref *gpu-fence-address* i) address) (setq due (aref *gpu-fence-due* i))))
    due))

(defun gpu-scene-end ()
  "the scene being recorded is the GPU's: its done time"
  (setq *gpu-done-at* (+ (max *gpu-done-at* *cpu-insns*) +gpu-scene-insns+ (* *gpu-scene-draws* +gpu-draw-insns+))
        *gpu-scene-draws* 0)
  *gpu-done-at*)

;;; ---- the events ----------------------------------------------------------------------------------------

(defun isa.gxm:gxm-event (g kind)
  (declare (type sgx g) (type u8 kind))
  (cond ((= kind +gxm-event-draw+)
         (setq *gpu-scene-draws* (+ *gpu-scene-draws* 1))
         (gxm-derive g)
         (gxm-trace-draw g)
         (gxmvk:present-vita-draw g))
        ((= kind +gxm-event-scene-begin+)
         (say 2 "gxm: scene " (udec (sgx-scenes g)) " " (udec (sgx-target-width g)) "x" (udec (sgx-target-height g))
              " colour " (hex (sgx-color-data g) 8) " format " (hex (sgx-color-format g) 8) " stride "
              (udec (sgx-color-stride g)) " type " (hex (sgx-color-type g) 8) " depth " (hex (sgx-depth-data g) 8)
              " format " (hex (sgx-depth-format g) 8))
         (gxm-derive g)
         (gxmvk:present-vita-scene-begin g))
        ((= kind +gxm-event-scene-end+)
         (gxmvk:present-vita-scene-end g)))
  nil)
