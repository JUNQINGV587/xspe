;;;; swlanes.lisp - a machine's vertex and fragment programs as the CPU's vector code on the software rasterizer's lanes: its grv graphs through grvx64.lisp.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine's pair runs each fragment on its own interpreter (PRESENT-SW-FRAGMENT, swshade.lisp). Here, where
;;;; the build has the CPU back end (src/isel/files.cmake: XSPE_GRVX64), a draw's fragment program is a grv graph
;;;; the pair builds (PRESENT-GRV-FP-GRAPH), compiled once per program (the pair's hash of it: PRESENT-GRV-FP-HASH)
;;;; and run on eight lanes, two 2x2 quads (swraster.lisp's SW-QUADS: helper lanes run, so the quads' derivatives
;;;; and implicit levels of detail are the hardware's). Its constants are the draw's (bank 1,
;;;; PRESENT-GRV-FP-CONSTANTS); a sample is swshade.lisp's PRESENT-SW-SAMPLE on each lane, its implicit level of
;;;; detail the quad's gradients ([VKSPEC] "Scale Factor Operation", as SW-GRADIENT-LOD). A program the pair or
;;;; the back end refuses runs on the pair's interpreter as before: the interpreter stays the reference
;;;; (*SWGRV-ON* 0: always).
;;;;
;;;; The vertex program the same way (PRESENT-GRV-VP-GRAPH, cached by PRESENT-GRV-VP-HASH): eight vertices a call
;;;; (the rasterizer's PRESENT-SW-VERTEX-LANES), the frame's eight lanes run as the build's class takes them
;;;; (four-lane classes in two groups: GRVX64-RUN), its constants bank 0 (PRESENT-GRV-VP-CONSTANTS), parameter
;;;; word 0 the pair's (PRESENT-GRV-VP-PARAM); refused, the pair's interpreter a vertex as before.
;;;;
;;;; The pair calls SWGRV-PROGRAM-READY once a draw's programs are known (from its PRESENT-SW-PROGRAM-BEGIN).

(in-package :present)

;;; ---- the pair's programs as grv graphs: a machine's pair defines these again ------------------------------

(defconstant +grv-in-position+ 254 "a fragment input that is the window position (x y z 1/w), not a varying")
(defconstant +grv-in-facing+ 253 "a fragment input that is the facing: 1.0 on a front face, -1.0 on a back one")

(declaim (notinline present-grv-vp-hash present-grv-vp-graph present-grv-vp-constants present-grv-vp-inputs
                    present-grv-vp-param present-grv-fp-hash present-grv-fp-graph present-grv-fp-constants
                    present-grv-fp-input present-grv-fp-writes-depth))

(defun present-grv-vp-hash ()
  "the draw's vertex program's identity, or 0 when there is none to compile. Here: none"
  0)

(defun present-grv-vp-graph ()
  "the draw's vertex program as a grv graph (GRV-RESET first) -> 1, or 0 refused. Here: refused"
  0)

(defun present-grv-vp-constants (banks)
  "the draw's vertex program's constants into BANKS' bank 0. Here: nothing"
  (declare (type (simple-array u32 (4096)) banks) (ignorable banks))
  nil)

(defun present-grv-vp-inputs (gfx sh v)
  "vertex V's inputs into SH, as the pair's interpreter takes them. Here: nothing"
  (declare (type gfx gfx) (type shade sh) (type u32 v) (ignorable gfx sh v))
  nil)

(defun present-grv-vp-param ()
  "the vertex program's parameter word 0. Here: 0"
  0)

(defun present-grv-fp-hash ()
  "the draw's fragment program's identity, or 0 when there is none to compile. Here: none"
  0)

(defun present-grv-fp-graph ()
  "the draw's fragment program as a grv graph (GRV-RESET first) -> 1, or 0 refused. Here: refused"
  0)

(defun present-grv-fp-constants (banks)
  "the draw's fragment program's constants into BANKS' bank 1. Here: nothing"
  (declare (type (simple-array u32 (4096)) banks) (ignorable banks))
  nil)

(defun present-grv-fp-input (input back)
  "what the fragment program's input INPUT (0..15) reads on a front face (BACK 0) or a back one (BACK 1): the
   rasterizer's varying (0..15), +GRV-IN-POSITION+, +GRV-IN-FACING+, or 255 (none: 0). Here: none"
  (declare (type u32 input back) (ignorable input back))
  255)

(defun present-grv-fp-writes-depth ()
  "1 when the draw's fragment program writes depth (its output 16). Here: 0"
  0)

;;; ---- the programs met, by their hashes ---------------------------------------------------------------------

(defstruct (swl-lanes (:conc-name swl-))
  (frame (make-array 8192 :element-type 'u32 :initial-element 0) :type (simple-array u32 (8192)))
  (st (make-array 16 :element-type 'single-float :initial-element 0.0) :type (simple-array single-float (16))))

(declaim (type (simple-array swl-lanes (32)) *swl-lanes*) (type (simple-array u32 (4096)) *swl-banks*)
         (type (simple-array u64 (1024)) *swl-fp-hash* *swl-vp-hash*)
         (type (simple-array u32 (1024)) *swl-fp-entry-of* *swl-vp-entry-of*)
         (type (simple-array u8 (32)) *swl-in*)
         (type u32 *swl-on* *swl-epoch* *swl-fp-n* *swl-fp-entry* *swl-fp-compiled* *swl-fp-refused*
               *swl-vp-n* *swl-vp-entry* *swl-vp-compiled* *swl-vp-refused* *swl-depth*))
(defparameter *swl-lanes* (let ((v (make-array 32))) (dotimes (i 32 v) (setf (aref v i) (make-swl-lanes)))))
(defvar *swl-banks* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *swl-on* 1 "1: a program runs as the CPU's vector code where it can; 0: always on the pair's interpreter")
(defparameter *swl-epoch* 0 "the code region's resets when the tables were last good (HOST-CODE-EPOCH-GRV)")
(defvar *swl-fp-hash* (make-array 1024 :element-type 'u64 :initial-element 0) "the fragment programs met: their hashes")
(defvar *swl-fp-entry-of* (make-array 1024 :element-type 'u32 :initial-element 0) "and their code, or +GRV-NONE+")
(defparameter *swl-fp-n* 0)
(defparameter *swl-fp-entry* #xFFFFFFFF "the draw's fragment code, or +GRV-NONE+: the pair's interpreter")
(defparameter *swl-fp-compiled* 0 "fragment programs compiled")
(defparameter *swl-fp-refused* 0 "fragment programs refused (the pair's or the back end's reason): the interpreter")
(defvar *swl-vp-hash* (make-array 1024 :element-type 'u64 :initial-element 0) "the vertex programs met: their hashes")
(defvar *swl-vp-entry-of* (make-array 1024 :element-type 'u32 :initial-element 0) "and their code, or +GRV-NONE+")
(defparameter *swl-vp-n* 0)
(defparameter *swl-vp-entry* #xFFFFFFFF "the draw's vertex code, or +GRV-NONE+: the pair's interpreter")
(defparameter *swl-vp-compiled* 0 "vertex programs compiled")
(defparameter *swl-vp-refused* 0 "vertex programs refused: the interpreter")
;; the draw's fragment inputs (PRESENT-GRV-FP-INPUT, front faces 0..15 then back faces 16..31) and its depth output
(defvar *swl-in* (make-array 32 :element-type 'u8 :initial-element 255))
(defparameter *swl-depth* 0)

(defun swl-vp-ready ()
  "the draw's vertex program as code: found by its hash or made; the draw's constants in bank 0"
  (setq *swl-vp-entry* isel::+grv-none+)
  (when (= *swl-on* 0) (return-from swl-vp-ready nil))
  (let ((h (present-grv-vp-hash)) (i 0) (found isel::+grv-none+))
    (declare (type u64 h) (type u32 i found))
    (when (= h 0) (return-from swl-vp-ready nil))
    (loop
      (when (>= i *swl-vp-n*) (return))
      (when (= (aref *swl-vp-hash* i) h) (setq found (aref *swl-vp-entry-of* i)) (return))
      (setq i (+ i 1)))
    (when (>= i *swl-vp-n*)
      (setq found (if (= (present-grv-vp-graph) 1) (isel::grvx64-compile) isel::+grv-none+))
      (if (= found isel::+grv-none+)
          (setq *swl-vp-refused* (+ *swl-vp-refused* 1))
          (setq *swl-vp-compiled* (+ *swl-vp-compiled* 1)))
      (when (>= *swl-vp-n* 1024) (setq *swl-vp-n* 0))
      (setf (aref *swl-vp-hash* *swl-vp-n*) h (aref *swl-vp-entry-of* *swl-vp-n*) found)
      (setq *swl-vp-n* (+ *swl-vp-n* 1)))
    (setq *swl-vp-entry* found)
    (unless (= found isel::+grv-none+)
      (present-grv-vp-constants *swl-banks*)))
  nil)

(defun swl-program-ready ()
  "the draw's programs as code: found by their hashes or made; the draw's constants in bank 0 (vertex) and
   bank 1 (fragment), its fragment inputs and depth output"
  ;; the recompiler's reset of the code region took every program's code with it: the tables start again
  (let ((e (isel::host-code-epoch-grv)))
    (declare (type u32 e))
    (unless (= e *swl-epoch*) (setq *swl-fp-n* 0 *swl-vp-n* 0 *swl-epoch* e)))
  (swl-vp-ready)
  (setq *swl-fp-entry* isel::+grv-none+)
  (when (= *swl-on* 0) (return-from swl-program-ready nil))
  (let ((h (present-grv-fp-hash)) (i 0) (found isel::+grv-none+))
    (declare (type u64 h) (type u32 i found))
    (when (= h 0) (return-from swl-program-ready nil))
    (loop
      (when (>= i *swl-fp-n*) (return))
      (when (= (aref *swl-fp-hash* i) h) (setq found (aref *swl-fp-entry-of* i)) (return))
      (setq i (+ i 1)))
    (when (>= i *swl-fp-n*)
      (setq found (if (= (present-grv-fp-graph) 1) (isel::grvx64-compile) isel::+grv-none+))
      (if (= found isel::+grv-none+)
          (setq *swl-fp-refused* (+ *swl-fp-refused* 1))
          (setq *swl-fp-compiled* (+ *swl-fp-compiled* 1)))
      ;; a full table starts again (the code region keeps the old code until the recompiler's next reset,
      ;; which drops the table too: above)
      (when (>= *swl-fp-n* 1024) (setq *swl-fp-n* 0))
      (setf (aref *swl-fp-hash* *swl-fp-n*) h (aref *swl-fp-entry-of* *swl-fp-n*) found)
      (setq *swl-fp-n* (+ *swl-fp-n* 1)))
    (setq *swl-fp-entry* found)
    (unless (= found isel::+grv-none+)
      (present-grv-fp-constants *swl-banks*)
      (dotimes (k 32) (setf (aref *swl-in* k) (present-grv-fp-input (logand k 15) (ash k -4))))
      (setq *swl-depth* (present-grv-fp-writes-depth))))
  nil)

;;; ---- the rasterizer's lanes through the code ---------------------------------------------------------------

(defun present-sw-vertex-lanes-p ()
  (if (= *swl-vp-entry* isel::+grv-none+) 0 1))

(defun present-sw-vertex-lanes (gfx w i n)
  "draw positions I .. I + N - 1 through the draw's vertex code on worker W's eight lanes: each lane's inputs
   as the pair's interpreter takes them (staged on the worker's machine), parameter word 0 the pair's"
  (declare (type gfx gfx) (type u32 w i n))
  (let ((f (swl-frame (aref *swl-lanes* w))) (sh (sw-shade w)) (m (- (ash 1 n) 1)))
    (declare (type (simple-array u32 (8192)) f) (type u32 m))
    (dotimes (k 512) (setf (aref f k) 0))
    (dotimes (l n)
      (present-grv-vp-inputs gfx sh (aref *sw-index* (+ i l)))
      (dotimes (k 64) (setf (aref f (+ (* 8 k) l)) (aref (sh-in sh) k))))
    (setf (aref f isel::+gf-ctl+) m (aref f (+ isel::+gf-ctl+ 1)) m (aref f isel::+gf-param+) (present-grv-vp-param))
    (isel::grvx64-run *swl-vp-entry* f *swl-banks*)
    (dotimes (l n)
      (dotimes (k 64)
        (setf (aref *sw-vls* (+ (* 544 w) (* 68 l) k)) (bits-f32 (aref f (+ isel::+gf-out+ (* 8 k) l)))))))
  nil)

(defun present-sw-quads-p ()
  (if (= *swl-fp-entry* isel::+grv-none+) 0 1))

(defun present-sw-quads (w run covered)
  "worker W's eight lanes through the draw's code: each lane's inputs as PRESENT-GRV-FP-INPUT names them"
  (declare (type u32 w run covered))
  (let ((f (swl-frame (aref *swl-lanes* w))))
    (declare (type (simple-array u32 (8192)) f))
    (dotimes (i 512) (setf (aref f i) 0))
    (dotimes (l 8)
      (let ((back (if (= (sw-q-facing w l) 1) 0 1)))
        (declare (type u32 back))
        (dotimes (a 16)
          (let ((src (aref *swl-in* (+ (* 16 back) a))))
            (declare (type u32 src))
            (cond ((= src +grv-in-position+)
                   (dotimes (c 4) (setf (aref f (+ (* 8 (+ (* 4 a) c)) l)) (f32-bits (sw-q-pos w l c)))))
                  ((= src +grv-in-facing+)
                   (dotimes (c 4) (setf (aref f (+ (* 8 (+ (* 4 a) c)) l)) (if (= back 1) #xBF800000 #x3F800000))))
                  ((< src 16)
                   (dotimes (c 4) (setf (aref f (+ (* 8 (+ (* 4 a) c)) l)) (f32-bits (sw-q-in w l src c))))))))))
    (setf (aref f isel::+gf-ctl+) run (aref f (+ isel::+gf-ctl+ 1)) covered)
    (isel::grvx64-run *swl-fp-entry* f *swl-banks*)
    (dotimes (l 8)
      (when (logbitp l covered)
        (dotimes (k 16)
          (setf (sw-q-out w l (ash k -2) (logand k 3)) (bits-f32 (aref f (+ isel::+gf-out+ (* 8 k) l)))))
        (setf (sw-q-depth w l) (bits-f32 (aref f (+ isel::+gf-out+ (* 8 16) l))))))
    (logior (aref f (+ isel::+gf-ctl+ 2)) (if (= *swl-depth* 1) 256 0))))

;; the sampler of the code's call outs: each lane of MASK through PRESENT-SW-SAMPLE; the implicit level of detail
;; from the lane's quad (the fine differences of the projected coordinates, as the code's DDX and DDY)

(defun isel::grvrun-sample (frame imm n mask)
  (declare (type (simple-array u32 (8192)) frame) (type u32 imm n mask))
  (let ((u (logand imm 255)) (kind (logand (ash imm -12) 15)) (flags (ash imm -16)) (sa isel::+gf-sarg+)
        (st (swl-st (aref *swl-lanes* (par-worker)))))
    (declare (type u32 u kind flags sa) (type (simple-array single-float (16)) st) (ignorable n))
    (dotimes (l 8)
      (let ((s (bits-f32 (aref frame (+ sa l)))) (tt (bits-f32 (aref frame (+ sa 8 l)))))
        (declare (type single-float s tt))
        (when (logtest flags +shade-sample-project+)
          (let ((q (bits-f32 (aref frame (+ sa 24 l)))))
            (declare (type single-float q))
            (unless (= q 0.0) (setq s (/ s q) tt (/ tt q)))))
        (setf (aref st (* 2 l)) s (aref st (+ (* 2 l) 1)) tt)))
    ;; a vertex texture (units 16..19: an explicit level), as the interpreter's SHADE-SAMPLE asks it: no gradients
    (when (>= u 16)
      (dotimes (l 8)
        (when (logbitp l mask)
          (let ((v (present-sw-sample u (aref st (* 2 l)) (aref st (+ (* 2 l) 1)) kind (aref frame (+ sa 32 l)) 0 0)))
            (declare (type vec4 v))
            (dotimes (c 4) (setf (aref frame (+ isel::+gf-sres+ (* 8 c) l)) (vec4-ref v c))))))
      (return-from isel::grvrun-sample nil))
    (dotimes (l 8)
      (when (logbitp l mask)
        (let* ((s (aref st (* 2 l))) (tt (aref st (+ (* 2 l) 1)))
               (x0 (logand l 6)) (x1 (logior l 1)) (y0 (logand l 5)) (y1 (logior l 2))
               (dx (vec4-bits (f32-bits (- (aref st (* 2 x1)) (aref st (* 2 x0))))
                              (f32-bits (- (aref st (+ (* 2 x1) 1)) (aref st (+ (* 2 x0) 1)))) 0 0))
               (dy (vec4-bits (f32-bits (- (aref st (* 2 y1)) (aref st (* 2 y0))))
                              (f32-bits (- (aref st (+ (* 2 y1) 1)) (aref st (+ (* 2 y0) 1)))) 0 0))
               (v (cond ((= kind (gfx-code shade-lod implicit))
                         (present-sw-sample u s tt (gfx-code shade-lod gradient) 0 dx dy))
                        ((= kind (gfx-code shade-lod bias))
                         (present-sw-sample u s tt (gfx-code shade-lod explicit)
                                            (f32-bits (+ (sw-gradient-lod u dx dy) (bits-f32 (aref frame (+ sa 32 l)))))
                                            dx dy))
                        ((= kind (gfx-code shade-lod explicit))
                         (present-sw-sample u s tt kind (aref frame (+ sa 32 l)) dx dy))
                        (t (present-sw-sample
                            u s tt kind 0
                            (vec4-bits (aref frame (+ sa 32 l)) (aref frame (+ sa 40 l)) (aref frame (+ sa 48 l)) 0)
                            (vec4-bits (aref frame (+ sa 56 l)) (aref frame (+ sa 64 l)) (aref frame (+ sa 72 l)) 0))))))
          (declare (type single-float s tt) (type u32 x0 x1 y0 y1) (type vec4 dx dy v))
          (dotimes (c 4) (setf (aref frame (+ isel::+gf-sres+ (* 8 c) l)) (vec4-ref v c)))))))
  nil)
