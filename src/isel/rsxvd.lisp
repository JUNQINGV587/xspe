;;;; rsxvd.lisp - the RSX's pair with the Voodoo2: its clears and draws as Voodoo writes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RSX (src/isa/rsx) collects every method into the abstract state and calls RSX-EVENT
;;;; at each clear, draw and flip; in a build whose GPU host is the Voodoo the PS3's
;;;; presenter (src/sys/ps3/presentvd.lisp) gives them here. The hybrid of docs/gfx.md ("A GPU
;;;; with a CPU assist"), as src/isel/rdpvd.lisp is the N64 RDP's:
;;;;
;;;;   target   colour target 0 is the card's back buffer, shrunk by the smallest whole step
;;;;            that fits the screen (+VD-SCREEN-W+ x +VD-SCREEN-H+), as presentvd.lisp shrinks a
;;;;            display buffer it shows as a picture; the depth target is the auxiliary buffer,
;;;;            16 bits. The card holds one target: a new one is valid once a clear covers it,
;;;;            else it is loaded from guest memory by LFB writes before the first draw
;;;;            ([SST1] 5.20, format 0: RGB 565). Nothing is written back to guest memory
;;;;   vertices the vertex program on the CPU (src/isa/rsx/vp.lisp's interpreter, VP-RUN) for
;;;;            each vertex the draw reads (its arrays, or the run of immediate vertices), kept
;;;;            in a cache of 256 by index
;;;;   geometry the RSX's primitives assembled into triangles (quads, strips, fans, polygons);
;;;;            each clipped in clip space against w > 0 and the view volume's x and y sides
;;;;            (every output of the vertex program interpolated there); culled by each
;;;;            triangle's facing (a quad is two); points and lines as squares and quads of their
;;;;            size and width (at least a card pixel), and so a polygon mode of points or lines
;;;;            (the guest's edges only: GL's edge flags); then the CPU's triangle
;;;;            setup: start values at vertex A and the gradients (the Voodoo2 iterates them,
;;;;            [SST1] 5.4 - 5.14), the parameters moved to the first pixel's centre by the
;;;;            card (fbzColorPath param-adjust)
;;;;   colour   the fragment program (fp.lisp's interpreter, FP-RUN) at each vertex of a
;;;;            clipped polygon, its colour R0 (H0) iterated by the colour and alpha units as
;;;;            the shade: the configuration VD-COMBINE-MATCH (src/isel/vd.lisp) proves equal to
;;;;            the shade, and the alpha unit's proved equal to the shade's alpha, found when
;;;;            the pair is built. This is exact when the program is affine in its inputs over
;;;;            the triangle: each triangle is checked at its centre (the program on the
;;;;            inputs' mean against the mean of its values at the vertices, within
;;;;            +RD-AFFINE-ERROR+ of 255); a program that is not affine there is refused.
;;;;            A program that samples a texture, kills, or takes derivatives is refused by name
;;;;            (the texture's download into texture memory and the texel's place in the combine
;;;;            units are not described here yet)
;;;;   state    fbzMode (depth, the colour writes, the clip) and alphaMode (the blend, the alpha
;;;;            test): the register words the state planner (VD-STATE-PLAN, splan.lisp) gives for
;;;;            each value of each gfx field, baked when the pair is built (DEFINE-RD-WORD); a
;;;;            value the planner refuses (a constant blend factor) is refused here by name
;;;;   clear    fastfillCMD over the clear's rectangle: color1, zaColor ([SST1] 5.23)
;;;;   flip     a flip of the display buffer the card drew is the card's back buffer shown
;;;;            (RD-FLIP-SHOWS: the presenter swaps it in); any other flip stays a picture
;;;;
;;;; Every case the card does not draw is counted with its reason, said once (RD-COUNT,
;;;; *RD-REASONS*); each approximation too. All of it is in the static subset (docs/lisp.md).

(defpackage :rsxvd
  (:use :cl :core :isa.voodoo :isa.rsx)
  (:export #:rd-clear #:rd-draw #:rd-flip-shows #:rd-flip-width #:rd-flip-height #:rd-sync #:rd-forget
           #:rd-status #:rd-summary))

(in-package :rsxvd)

;;; ---- counts --------------------------------------------------------------------------------------
;;; Each reason a constant; its kind :mapped (said never), :approx or :refused (said once); a
;;; text with ~D takes the largest value counted with it.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rd-reasons*
    '((+rd-clear+ :mapped "clear (fastfill)")
      (+rd-triangle+ :mapped "triangle drawn")
      (+rd-culled+ :mapped "primitive culled or outside the view volume")
      (+rd-load+ :mapped "colour target loaded from guest memory (LFB writes)")
      (+rd-shown+ :mapped "flip of the card's drawing")
      (+rd-r-target+ :refused "a colour target the card does not hold (format code ~D)")
      (+rd-r-no-target+ :refused "no colour target 0")
      (+rd-r-mrt+ :refused "colour targets 1 to 3 (the card holds one)")
      (+rd-r-size+ :refused "a colour target wider than 4096 pixels")
      (+rd-r-fp-texture+ :refused "a fragment program that samples a texture (texture memory not described here yet)")
      (+rd-r-fp-kill+ :refused "a fragment program that kills fragments")
      (+rd-r-fp-ddx+ :refused "a fragment program that takes derivatives")
      (+rd-r-fp-long+ :refused "a fragment program that does not end within 4096 instructions")
      (+rd-r-fp-depth+ :refused "a fragment program that exports depth")
      (+rd-r-fp-affine+ :refused "a fragment program not affine in its inputs over a triangle (off by ~D of 255 at its centre)")
      (+rd-r-no-fp+ :refused "no fragment program")
      (+rd-r-vp-long+ :refused "a vertex program that does not end within 1000 instructions")
      (+rd-r-cmp+ :refused "a vertex array of type CMP (its 11:11:10 packing not read here)")
      (+rd-a-clip-edges+ :approx "a clipped polygon in a polygon mode of points or lines: its edges from the clip drawn too")
      (+rd-r-topology+ :refused "a topology the RSX does not draw (code ~D)")
      (+rd-r-blend+ :refused "a blend the card's alphaMode does not make (constant factors, an operation other than add)")
      (+rd-r-dst-alpha+ :refused "a blend factor of the destination's alpha (the card's RGB 565 buffer keeps none)")
      (+rd-r-write-mask+ :refused "a colour write mask of some of R, G and B")
      (+rd-r-stencil+ :refused "the stencil test (the auxiliary buffer holds the depth)")
      (+rd-r-logic-op+ :refused "a logic operation")
      (+rd-r-guard+ :refused "a point or line past the card's 12.4 coordinates")
      (+rd-r-readback+ :refused "the card's drawing read back by the PPU or an SPU (nothing written back to guest memory)")
      (+rd-a-565+ :approx "pixels stored as RGB 565")
      (+rd-a-scale+ :approx "a colour target drawn at 1/~D of its size")
      (+rd-a-screen+ :approx "colours interpolated in screen space (the card iterates no perspective)")
      (+rd-a-depth16+ :approx "depth kept in 16 bits")
      (+rd-a-depth-load+ :approx "a depth target not cleared on the card: the depth the auxiliary buffer holds")
      (+rd-a-line+ :approx "a line drawn as a quad of its width (no stipple, no smoothing)")
      (+rd-a-point+ :approx "a point drawn as a square of its size")
      (+rd-a-smooth+ :approx "polygon smoothing or stipple drawn without")
      (+rd-a-instances+ :approx "a draw of more than one instance drawn once"))))

(defmacro define-rd-reasons ()
  `(progn ,@(loop for (name) in *rd-reasons* for i from 0 collect `(defconstant ,name ,i))
          (defconstant +rd-reasons+ ,(length *rd-reasons*))))
(define-rd-reasons)

(declaim (type (simple-array u32 (64)) *rd-count* *rd-count-max*) (type (simple-array u8 (64)) *rd-said*)
         (type u64 *rd-writes*))
(defvar *rd-count* (make-array 64 :element-type 'u32 :initial-element 0))
(defvar *rd-count-max* (make-array 64 :element-type 'u32 :initial-element 0))
(defvar *rd-said* (make-array 64 :element-type 'u8 :initial-element 0))
(defvar *rd-writes* 0 "register and LFB writes")

(defmacro rd-reason-text (i v)
  "say reason I's kind and text, V the value for its ~D"
  `(case ,i
     ,@(loop for (nil kind text) in *rd-reasons* for k from 0
             collect (let ((at (search "~D" text)))
                       `(,k (host-write-string ,(format nil "~(~A~): ~A" kind (subseq text 0 (or at (length text)))))
                            ,@(when at `((host-write-udec ,v) (host-write-string ,(subseq text (+ at 2))))))))
     (t nil)))

(defmacro rd-reason-quiet-p (i)
  `(case ,i ,@(loop for (nil kind) in *rd-reasons* for k from 0 when (eq kind :mapped) collect `(,k t)) (t nil)))

(defun rd-count-value (why v)
  "count reason WHY with the value V; say it the first time (unless it is a mapped one)"
  (declare (type u8 why) (type u32 v))
  (setf (aref *rd-count* why) (wrap 32 (+ (aref *rd-count* why) 1))
        (aref *rd-count-max* why) (max v (aref *rd-count-max* why)))
  (when (and (= (aref *rd-said* why) 0) (not (rd-reason-quiet-p why)))
    (setf (aref *rd-said* why) 1)
    (host-write-string "rsxvd: Voodoo: ")
    (rd-reason-text why v)
    (host-write-string " (counted; said once)")
    (host-newline))
  nil)

(defun rd-count (why)
  (declare (type u8 why))
  (rd-count-value why 0))

(defun rd-summary ()
  "the counts by reason, a line each"
  (dotimes (i +rd-reasons+)
    (unless (= (aref *rd-count* i) 0)
      (host-write-string "rsxvd: ")
      (rd-reason-text i (aref *rd-count-max* i))
      (host-write-string ": ")
      (host-write-udec (aref *rd-count* i))
      (host-newline)))
  nil)

(defun rd-status ()
  "the status line's part: triangles drawn, primitives refused"
  (let ((refused 0))
    (declare (type u32 refused))
    (macrolet ((sum-refused ()
                 `(progn ,@(loop for (nil kind) in *rd-reasons* for k from 0 when (eq kind :refused)
                                 collect `(setq refused (wrap 32 (+ refused (aref *rd-count* ,k))))))))
      (sum-refused))
    (host-write-string " rsxvd triangles ") (host-write-udec (aref *rd-count* +rd-triangle+))
    (host-write-string " clears ") (host-write-udec (aref *rd-count* +rd-clear+))
    (host-write-string " refused ") (host-write-udec refused))
  nil)

;;; ---- register writes -----------------------------------------------------------------------------
;;; Through VD-OUT (display.lisp: the card, or the reference Voodoo). A state register is written
;;; only when its value differs from the last one written (*VD-SHADOW*, shared with the presenter).

(defmacro rd-w (name v)
  "register NAME (a constant) written with V"
  `(progn (vd-out (vd-reg-address ,name) (logand ,v #xFFFFFFFF)) (setq *rd-writes* (wrap 64 (+ *rd-writes* 1)))))

(defmacro rd-ws (name v)
  "state register NAME written with V when it changes"
  (let ((a (second (isa.voodoo::vd-find-register (isa.voodoo::vd-build-table) name))))
    `(let ((x (logand ,v #xFFFFFFFF)))
       (declare (type u32 x))
       (unless (= x (aref *vd-shadow* ,(ash a -2)))
         (vd-out ,a x) (setq *rd-writes* (wrap 64 (+ *rd-writes* 1)))))))

(defmacro rd-round (x)
  "the float X to the nearest integer (halves up)"
  `(floor (+ ,x 0.5)))

;;; ---- state words, planned when the pair is built -------------------------------------------------
;;; (define-rd-word NAME REGISTER FIXED VARS): FIXED ((place value) ...) and VARS ((var place
;;; (value ...)) ...); VD-STATE-PLAN gives REGISTER's word for each value of each var, the
;;; others at their first value; the word at run time is the first values' word with each var's
;;; change (an XOR of the fields it moves) applied. The build checks the composition against
;;; the planner on the last values. NAME returns the word; NAME-REFUSED 1 when a var's value is
;;; one the planner refuses. The searches are kept in the build's search cache (PAIR-SEARCH).
;;; (present-bake, src/present/bake.lisp, is this for the presenter, which loads after src/isel.)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rd-plan-word (register fixed vars ks)
    "REGISTER's planned word for FIXED and VARS at the values KS, or nil when refused"
    (let ((wants (append fixed (loop for v in vars for k in ks collect (list (second v) k)))))
      (multiple-value-bind (writes refused) (vd-state-plan (make-vd) wants)
        (if refused nil (or (cdr (assoc register writes :test #'string-equal)) 0)))))

  (defun rd-plan-search (register fixed vars)
    "-> (base ((value . delta-or-nil) ...) per var)"
    (let* ((ks0 (mapcar (lambda (v) (first (third v))) vars))
           (base (or (rd-plan-word register fixed vars ks0)
                     (error "rsxvd: the state planner refuses ~A's first values ~S" register ks0)))
           (deltas (loop for v in vars for i from 0
                         collect (loop for k in (third v)
                                       collect (let ((ks (copy-list ks0)))
                                                 (setf (nth i ks) k)
                                                 (let ((w (rd-plan-word register fixed vars ks)))
                                                   (cons k (and w (logxor w base)))))))))
      ;; the check: every var at its last value the planner takes
      (let* ((ks (loop for d in deltas collect (car (car (last (remove-if-not #'cdr d))))))
             (w (rd-plan-word register fixed vars ks))
             (c (let ((x base)) (loop for d in deltas for k in ks do (setq x (logxor x (cdr (assoc k d))))) x)))
        (unless (eql w c)
          (error "rsxvd: ~A's fields do not compose: ~S planned ~X, composed ~X" register ks w c)))
      (list base deltas))))

(defmacro define-rd-word (name register fixed vars)
  (destructuring-bind (base deltas)
      (isel::pair-search (format nil "rsxvd ~A ~A ~S ~S" name register fixed vars)
                         (lambda () (rd-plan-search register fixed vars)))
    `(progn
       (defun ,name ,(mapcar #'first vars)
         (declare (type u32 ,@(mapcar #'first vars)))
         (logxor ,base
                 ,@(loop for v in vars for d in deltas
                         collect `(case ,(first v)
                                    ,@(loop for (k . x) in d when (and x (/= x 0)) collect `(,k ,x))
                                    (t 0)))))
       (defun ,(intern (format nil "~A-REFUSED" name)) ,(mapcar #'first vars)
         (declare (type u32 ,@(mapcar #'first vars)))
         (if (or ,@(loop for v in vars for d in deltas
                         collect `(case ,(first v)
                                    (,(loop for (k . x) in d when x collect k) nil)
                                    (t t))))
             1 0)))))

;; fbzMode: depth test, write, compare; RGB writes on or off; the clip rectangle on; dither on;
;; y down from the top; the depth a Z ([SST1] 5.19). The draw buffer (back) is the layout's
;; (display.lisp), set after.
(define-rd-word rd-fbz-mode "fbzMode"
  (((scissor count) 1) ((raster dither) 1) ((coordinates origin-bottom) 0) ((depth kind) 0))
  ((test (depth test) (0 1))
   (write (depth write) (0 1))
   (compare (depth compare) (0 1 2 3 4 5 6 7))
   (mask (blend 0 write-mask) (7 0))))

;; alphaMode: the blend and its colour factors (gfx blend-factor codes), the alpha test and its
;; compare ([SST1] 5.18); the reference is set after (alpha-ref: the reference times 255)
(define-rd-word rd-alpha-mode "alphaMode"
  ()
  ((on (blend 0 enable) (0 1))
   (sf (blend 0 src-color) (1 0 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19))
   (df (blend 0 dst-color) (0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19))
   (at (alpha-test enable) (0 1))
   (ac (alpha-test compare) (7 0 1 2 3 4 5 6))))

;;; ---- the colour path: the shade, proved ----------------------------------------------------------
;;; The colour unit's configuration that computes the shade (VD-COMBINE-MATCH, as the PS1's
;;; presenter finds it: src/present/vdraster.lisp), and the alpha unit's that computes the
;;; shade's alpha under the selects the colour unit's configuration shares (aselect,
;;; cca_localselect): the alpha configurations' outputs on VD2-SAMPLES, the first equal on all
;;; proved for every input (VD2-PROVE). Param-adjust on: the starts at vertex A moved to the
;;; first pixel's centre ([SST1] 5.16 bit 26).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rd-shade-path-search ()
    (let* ((m (isel::vd-combine-match 'isel::sh))
           (c (second m)))
      (unless (and (eq (first m) :exact) (= (getf c :shade-scale 1) 1))
        (error "rsxvd: the colour unit has no exact configuration for the shade: ~S" m))
      (let ((samples (isel::vd2-samples 40)) (found nil))
        (dolist (k (isel::vd2-controls))
          (let ((a (list :shade 0 :aselect (getf c :aselect) :alocalselect (getf c :alocalselect) :controls k)))
            (when (and (not found)
                       (every (lambda (in) (= (isel::vd2-alpha-out a in) (fourth in))) samples)
                       (eq (isel::vd2-prove 'isel::sa a t 0) :proved))
              (setq found a))))
        (unless found
          (error "rsxvd: the alpha unit has no exact configuration for the shade's alpha"))
        (destructuring-bind (zo sl ms rv ad iv) (getf found :controls)
          (let ((v (vd-config-register c)))
            (setq v (vd-set-field fbzColorPath cca-zero-other v zo)
                  v (vd-set-field fbzColorPath cca-sub-clocal v sl)
                  v (vd-set-field fbzColorPath cca-mselect v ms)
                  v (vd-set-field fbzColorPath cca-reverse-blend v rv)
                  ;; the alpha unit's local and A_LOCAL are one source: add 1 and 2 add it
                  v (vd-set-field fbzColorPath cca-add-clocal v 0)
                  v (vd-set-field fbzColorPath cca-add-alocal v (if (> ad 0) 1 0))
                  v (vd-set-field fbzColorPath cca-invert-output v iv)
                  v (vd-set-field fbzColorPath param-adjust v 1))
            v))))))

(defmacro rd-shade-path ()
  (isel::pair-search "rsxvd shade path" #'rd-shade-path-search))

;;; ---- the target ----------------------------------------------------------------------------------

(declaim (type u32 *rd-addr* *rd-pitch* *rd-format* *rd-width* *rd-height* *rd-step* *rd-zeta*)
         (type u8 *rd-valid* *rd-drawn* *rd-zvalid*))
(defparameter *rd-addr* 0)       ; the guest address of the target the back buffer holds, 0 none
(defparameter *rd-pitch* 0)
(defparameter *rd-format* 0)
(defparameter *rd-width* 0)      ; the target's size in its pixels
(defparameter *rd-height* 0)
(defparameter *rd-step* 1)       ; a card pixel is STEP x STEP of the target's
(defparameter *rd-valid* 0)      ; 1: the back buffer holds the target's pixels (cleared, loaded or drawn)
(defparameter *rd-drawn* 0)      ; 1: the card drew into the target since it was bound or shown
(defparameter *rd-zeta* 0)       ; the depth target the auxiliary buffer holds
(defparameter *rd-zvalid* 0)

(defun rd-forget ()
  "the card's copies forgotten (a state was loaded)"
  (setq *rd-addr* 0 *rd-valid* 0 *rd-drawn* 0 *rd-zeta* 0 *rd-zvalid* 0)
  nil)

(defun rd-format-held (code)
  "1 when the card can hold a colour target of format CODE (it is loaded from memory as it is)"
  (declare (type u32 code))
  (if (or (= code (texfmt-code rsx-surf-a8r8g8b8)) (= code (texfmt-code rsx-surf-x8r8g8b8-z))
          (= code (texfmt-code rsx-surf-x8r8g8b8-o)) (= code (texfmt-code rsx-surf-a8b8g8r8))
          (= code (texfmt-code rsx-surf-x8b8g8r8-z)) (= code (texfmt-code rsx-surf-x8b8g8r8-o))
          (= code (texfmt-code rsx-surf-r5g6b5)))
      1 0))

(defun rd-pixel-565 (format at)
  "the target's pixel at guest address AT as RGB 565"
  (declare (type u32 format at))
  (if (= format (texfmt-code rsx-surf-r5g6b5))
      (mem-read 16 at)
      (let* ((v (mem-read 32 at))
             (abgr (or (= format (texfmt-code rsx-surf-a8b8g8r8)) (= format (texfmt-code rsx-surf-x8b8g8r8-z))
                       (= format (texfmt-code rsx-surf-x8b8g8r8-o))))
             (r (if abgr (ldb (byte 8 0) v) (ldb (byte 8 16) v)))
             (b (if abgr (ldb (byte 8 16) v) (ldb (byte 8 0) v))))
        (declare (type u32 v r b))
        (logior (ash (ash r -3) 11) (ash (ldb (byte 6 10) v) 5) (ash b -3)))))

(defun rd-load ()
  "the target's pixels from guest memory into the back buffer (LFB writes, format 0: RGB 565),
   one in STEP of each row and column"
  (let ((w (floor *rd-width* *rd-step*)) (h (floor *rd-height* *rd-step*))
        (bpp (if (= *rd-format* (texfmt-code rsx-surf-r5g6b5)) 2 4)))
    (declare (type u32 w h bpp))
    (when (= *vd-card* 1) (vd-fifo-wait 1))
    (rd-w "lfbMode" (vd-set-field lfbMode write-buffer 0 1))
    (dotimes (y (min h +vd-screen-h+))
      (let ((row (wrap 32 (+ *rd-addr* (* y *rd-step* *rd-pitch*)))) (x 0))
        (declare (type u32 row x))
        (loop
          (when (>= x (min w +vd-screen-w+)) (return))
          (let ((c0 (rd-pixel-565 *rd-format* (wrap 32 (+ row (* x *rd-step* bpp)))))
                (c1 (rd-pixel-565 *rd-format* (wrap 32 (+ row (* (+ x 1) *rd-step* bpp))))))
            (declare (type u32 c0 c1))
            (vd-out (+ +vd-lfb-base+ (ash y 11) (ash x 1)) (logior c0 (ash c1 16)))
            (setq *rd-writes* (wrap 64 (+ *rd-writes* 1))))
          (setq x (+ x 2)))))
    (rd-count +rd-load+))
  nil)

(defun rd-bind (rsx full)
  "colour target 0 of RSX as the back buffer -> 1, or 0 (refused, counted). FULL 1: what comes
   covers the target (a clear of all of it), so it need not be loaded"
  (declare (type rsx rsx) (type u8 full))
  (let* ((gfx (rsx-gfx rsx))
         (addr (wrap 32 (gs attachment 0 address))) (format (gs color-target 0 format))
         (w (+ (max 0 (gs pass x)) (gs pass width))) (h (+ (max 0 (gs pass y)) (gs pass height)))
         (pitch (gs attachment 0 pitch)))
    (declare (type u32 addr format w h pitch))
    (cond ((= addr 0) (rd-count +rd-r-no-target+) (return-from rd-bind 0))
          ((= (rd-format-held format) 0) (rd-count-value +rd-r-target+ format) (return-from rd-bind 0))
          ((or (> w 4096) (> h 4096) (= w 0) (= h 0)) (rd-count +rd-r-size+) (return-from rd-bind 0)))
    (when (> (gs color-target count) 1) (rd-count +rd-r-mrt+))
    (when (= pitch 0) (setq pitch (* w (if (= format (texfmt-code rsx-surf-r5g6b5)) 2 4))))
    (let ((step (max 1 (max (ceiling w +vd-screen-w+) (ceiling h +vd-screen-h+)))))
      (declare (type u32 step))
      (unless (and (= addr *rd-addr*) (= pitch *rd-pitch*) (= format *rd-format*) (= w *rd-width*) (= h *rd-height*))
        (setq *rd-addr* addr *rd-pitch* pitch *rd-format* format *rd-width* w *rd-height* h *rd-step* step
              *rd-valid* 0 *rd-drawn* 0))
      (when (and (= *rd-valid* 0) (= full 0))
        (rd-load)
        (setq *rd-valid* 1))
      (when (> step 1) (rd-count-value +rd-a-scale+ step)))
    1))

(defun rd-clip-rect (x y w h)
  "the clip rectangle: the target's pixels X Y W H on the card, edges rounded out, in the screen
   ([SST1] 5.21: left and low Y inclusive, right and high Y exclusive)"
  (declare (type s32 x y) (type u32 w h))
  (let* ((s *rd-step*)
         (x0 (min +vd-screen-w+ (floor (max 0 x) s))) (y0 (min +vd-screen-h+ (floor (max 0 y) s)))
         (x1 (min +vd-screen-w+ (ceiling (max 0 (+ x w)) s) (floor *rd-width* s)))
         (y1 (min +vd-screen-h+ (ceiling (max 0 (+ y h)) s) (floor *rd-height* s))))
    (declare (type s32 s x0 y0 x1 y1))
    (rd-ws "clipLeftRight" (logior (ash x0 16) (max x0 x1)))
    (rd-ws "clipLowYHighY" (logior (ash y0 16) (max y0 y1)))
    (if (or (>= x0 x1) (>= y0 y1)) 0 1)))

;;; ---- clears ------------------------------------------------------------------------------------

(defun rd-clear (rsx)
  "the clear in RSX's state on the card: fastfill over its rectangle"
  (declare (type rsx rsx))
  (let* ((gfx (rsx-gfx rsx)) (aspects (gs clear aspects))
         (x (gs clear x)) (y (gs clear y)) (w (gs clear width)) (h (gs clear height))
         (full (if (and (<= x 0) (<= y 0) (>= (+ x w) (+ (max 0 (gs pass x)) (gs pass width)))
                        (>= (+ y h) (+ (max 0 (gs pass y)) (gs pass height))))
                   1 0))
         (colour (logand aspects 1)) (depth (ldb (byte 1 1) aspects)))
    (declare (type u8 aspects colour depth full) (type s32 x y) (type u32 w h))
    (when (and (= colour 1) (/= (gs clear attachment) 0))
      (rd-count +rd-r-mrt+)
      (return-from rd-clear nil))
    (when (and (= colour 1) (/= (logand (gs clear write-mask) 7) 7) (/= (logand (gs clear write-mask) 7) 0))
      (rd-count +rd-r-write-mask+)
      (return-from rd-clear nil))
    (when (and (= colour 1) (= (logand (gs clear write-mask) 7) 0)) (setq colour 0))
    (when (and (= depth 1) (= (gs depth-attachment address) 0)) (setq depth 0))
    (when (and (= colour 0) (= depth 0))
      (return-from rd-clear nil))
    (when (= (rd-bind rsx (if (= colour 1) full 0)) 0)
      (return-from rd-clear nil))
    (when (= colour 1)
      (when (= full 1) (setq *rd-valid* 1))
      (setq *rd-drawn* 1))
    (when (= depth 1)
      (when (/= (wrap 32 (gs depth-attachment address)) *rd-zeta*)
        (setq *rd-zeta* (wrap 32 (gs depth-attachment address)) *rd-zvalid* 0))
      (when (= full 1) (setq *rd-zvalid* 1))
      (rd-count +rd-a-depth16+))
    (when (= *vd-card* 1) (vd-fifo-wait 8))
    (when (= (rd-clip-rect x y w h) 1)
      (rd-ws "color1" (logior (ash (min 255 (max 0 (rd-round (* 255.0 (gs clear r))))) 16)
                              (ash (min 255 (max 0 (rd-round (* 255.0 (gs clear g))))) 8)
                              (min 255 (max 0 (rd-round (* 255.0 (gs clear b)))))))
      (rd-ws "zaColor" (min 65535 (max 0 (rd-round (* 65535.0 (gs clear depth))))))
      ;; the planned word: no depth test, the depth written when cleared, RGB written when cleared
      (rd-ws "fbzMode" (vd-set-field fbzMode draw-buffer (rd-fbz-mode 0 depth 7 (if (= colour 1) 7 0)) 1))
      (rd-w "fastfillCMD" 0)
      (rd-count +rd-clear+)
      (when (= colour 1) (rd-count +rd-a-565+))))
  nil)

;;; ---- vertices: the vertex program on the CPU -----------------------------------------------------

(defconstant +rd-out-words+ 64)          ; a vertex: the 16 outputs of the vertex program, 4 floats each

(declaim (type shade *rd-vsh* *rd-fsh*)
         (type (simple-array u32 (256)) *rd-vc-key*) (type (simple-array u32 (16384)) *rd-vc*)
         (type (simple-array u32 (320)) *rd-ring*) (type u32 *rd-vc-draw*))
(defvar *rd-vsh* (make-shade))
(defvar *rd-fsh* (make-shade))
;; the vertex cache: entry i holds the vertex whose index has its low 8 bits i: key index + 1 (0
;; empty), the outputs; emptied at each draw
(defvar *rd-vc-key* (make-array 256 :element-type 'u32 :initial-element 0))
(defvar *rd-vc* (make-array 16384 :element-type 'u32 :initial-element 0))
(defvar *rd-vc-draw* 0)
;; the assembler's vertices: the last four of the stream (position k at k mod 4) and the first (4)
(defvar *rd-ring* (make-array 320 :element-type 'u32 :initial-element 0))

(defun rd-attribute (gfx sh i v)
  "attribute I of vertex V (its array's element, by the frequency) into input I of SH; missing
   components 0, 0, 0, 1 -> 0, or 1 for a type not read here"
  (declare (type gfx gfx) (type shade sh) (type u8 i) (type u32 v))
  (let* ((code (gs vertex-attribute i format)) (type (ldb (byte 4 4) code)) (size (ldb (byte 4 0) code))
         (stride (gs vertex-binding i stride)) (f (gs vertex-buffer i frequency))
         (e (cond ((<= f 1) v) ((= (gs vertex-buffer i modulo) 1) (mod v f)) (t (floor v f))))
         (at (wrap 32 (+ (gs vertex-buffer i address) (* stride e)))))
    (declare (type u32 code type size stride f e at))
    (when (= type 6) (return-from rd-attribute 1))
    (dotimes (k 4)
      (setf (aref (sh-in sh) (+ (* 4 i) k))
            (if (>= k size)
                (if (= k 3) #x3F800000 0)
                (case type
                  (1 (let ((x (mem-read 16 (wrap 32 (+ at (* 2 k))))))
                       (f32-bits (max -1.0 (/ (float (if (>= x #x8000) (- x #x10000) x) 1.0) 32767.0)))))
                  (2 (mem-read 32 (wrap 32 (+ at (* 4 k)))))
                  (3 (f32-bits (bits16-f32 (mem-read 16 (wrap 32 (+ at (* 2 k)))))))
                  (4 (f32-bits (/ (float (mem-read 8 (wrap 32 (+ at k))) 1.0) 255.0)))
                  (5 (let ((x (mem-read 16 (wrap 32 (+ at (* 2 k))))))
                       (f32-bits (float (if (>= x #x8000) (- x #x10000) x) 1.0))))
                  (7 (f32-bits (float (mem-read 8 (wrap 32 (+ at k))) 1.0)))
                  (otherwise 0)))))
    0))

(defun rd-vertex (rsx index into)
  "vertex INDEX of the draw through the vertex program: its outputs at word INTO of *RD-RING*
   -> 0, or a reason it is refused"
  (declare (type rsx rsx) (type u32 index into))
  (let* ((slot (logand index 255)) (base (* slot +rd-out-words+)))
    (declare (type u32 slot base))
    (unless (= (aref *rd-vc-key* slot) (wrap 32 (+ index 1)))
      (let ((gfx (rsx-gfx rsx)) (sh *rd-vsh*) (immediate (rsx-immediate-count rsx)))
        (declare (type u32 immediate))
        (shade-reset sh)
        (dotimes (i 16)
          (cond ((/= immediate 0)
                 (dotimes (k 4)
                   (setf (aref (sh-in sh) (+ (* 4 i) k))
                         (aref (rsx-immediate rsx) (+ (* 64 (min index 1023)) (* 4 i) k)))))
                ((= (gs vertex-attribute i enable) 1)
                 (unless (= (rd-attribute gfx sh i index) 0)
                   (return-from rd-vertex +rd-r-cmp+)))
                (t (dotimes (k 4)
                     (setf (aref (sh-in sh) (+ (* 4 i) k)) (aref (rsx-regs rsx) (+ (ash #x1C00 -2) (* 4 i) k)))))))
        (vp-run sh (rsx-program rsx) (ldb (byte 16 0) (gs program (gfx-code shade-stage vertex) identity)) 1000)
        (when (= (sh-done sh) 0)
          (return-from rd-vertex +rd-r-vp-long+))
        (dotimes (k +rd-out-words+) (setf (aref *rd-vc* (+ base k)) (aref (sh-out sh) k)))
        (setf (aref *rd-vc-key* slot) (wrap 32 (+ index 1)))))
    (dotimes (k +rd-out-words+) (setf (aref *rd-ring* (+ into k)) (aref *rd-vc* (+ base k))))
    0))

;;; ---- the fragment program ------------------------------------------------------------------------

(declaim (type u32 *rd-fp-addr* *rd-fp-why*))
(defparameter *rd-fp-addr* 0)
(defparameter *rd-fp-why* 0)            ; the program's reason it is refused, 0 none

(defun rd-fp-scan (address)
  "what the fragment program at ADDRESS does that the card cannot: 0 nothing, else a reason"
  (declare (type u32 address))
  (let ((slot 0))
    (declare (type u32 slot))
    (loop
      (when (>= slot 1024) (return +rd-r-fp-long+))
      (let* ((insn (fp-fetch address slot)) (op (fp-opcode insn)))
        (declare (type u8 op))
        (case op
          ((#x17 #x18 #x19 #x2F #x31 #x33 #x34 #x35 #x37) (return +rd-r-fp-texture+))
          (#x12 (return +rd-r-fp-kill+))
          ((#x15 #x16) (return +rd-r-fp-ddx+))
          (otherwise nil))
        (setq slot (+ slot 1 (fp-has-constant insn)))
        (when (= (ldb (byte 1 96) insn) 1) (return 0))))))

(defun rd-fp-check (rsx)
  "the draw's fragment program: 0 the card draws it, else the reason it is refused"
  (declare (type rsx rsx))
  (let* ((gfx (rsx-gfx rsx)) (address (wrap 32 (gs program (gfx-code shade-stage fragment) identity))))
    (declare (type u32 address))
    (cond ((= address 0) +rd-r-no-fp+)
          ((logtest (aref (rsx-regs rsx) (ash #x1D60 -2)) #x0E) +rd-r-fp-depth+)
          (t (setq *rd-fp-addr* address *rd-fp-why* (rd-fp-scan address))
             *rd-fp-why*))))

;; the fragment program's inputs from the vertex program's outputs ([RPCS3] by way of
;; src/isel/rsxspvt.lisp's stage interface): COL0 1 <- o[1], COL1 2 <- o[2], FOGC 3 <- o[5],
;; TEX0..7 4..11 <- o[7..14], TEX8 12 <- o[15], TEX9 13 <- o[6]
(defmacro rd-fp-source (input)
  `(case ,input (1 1) (2 2) (3 5) (12 15) (13 6) (t (+ ,input 3))))

(declaim (type (simple-array f32 (4)) *rd-rgba*))
(defvar *rd-rgba* (make-array 4 :element-type 'f32 :initial-element 0.0))

(defun rd-fp-run (rsx v at xw yw zw rw facing)
  "the fragment program on the outputs at word AT of V (a vertex of a clipped polygon), at the
   window position XW YW ZW, 1/w RW -> 0 and *RD-RGBA* (0..255), or the reason"
  (declare (type rsx rsx) (type (simple-array u32 (640)) v) (type u32 at) (type f32 xw yw zw rw) (type u8 facing))
  (let ((sh *rd-fsh*))
    (shade-reset sh)
    (setf (aref (sh-in sh) 0) (f32-bits xw) (aref (sh-in sh) 1) (f32-bits yw)
          (aref (sh-in sh) 2) (f32-bits zw) (aref (sh-in sh) 3) (f32-bits rw))
    (loop for i from 1 below 14
          do (let ((o (rd-fp-source i)))
               (dotimes (k 4) (setf (aref (sh-in sh) (+ (* 4 i) k)) (aref v (+ at (* 4 o) k))))))
    (dotimes (k 4) (setf (aref (sh-in sh) (+ 56 k)) (if (= facing 1) #x3F800000 #xBF800000)))
    (setf (sh-facing sh) facing)
    (fp-run sh *rd-fp-addr* 4096)
    (when (= (sh-done sh) 0)
      (return-from rd-fp-run +rd-r-fp-long+))
    (let ((r (if (logtest (aref (rsx-regs rsx) (ash #x1D60 -2)) #x40)
                 (shade-temp sh 0)
                 (isa.rsx::fp-read-h sh 0))))
      (dotimes (k 4)
        (let ((x (bits-f32 (lane 32 r k))))
          (declare (type f32 x))
          (setf (aref *rd-rgba* k) (if (> x 1.0) 255.0 (if (> x 0.0) (* x 255.0) 0.0))))))
    0))

;;; ---- clipping ------------------------------------------------------------------------------------
;;; A polygon of up to 9 vertices (the tenth slot is RD-AFFINE's), each the 64 output words; clipped against w > +RD-W-MIN+ and
;;; the four sides -w <= x, y <= w, every output interpolated in clip space.

(defconstant +rd-poly+ 640)
(declaim (type (simple-array u32 (640)) *rd-pa* *rd-pb*) (type u32 *rd-pn*))
(defvar *rd-pa* (make-array 640 :element-type 'u32 :initial-element 0))
(defvar *rd-pb* (make-array 640 :element-type 'u32 :initial-element 0))
(defparameter *rd-pn* 0)
(declaim (type u8 *rd-clipped*))
(defparameter *rd-clipped* 0)           ; 1 when RD-CLIP cut the polygon
(defconstant +rd-w-min+ 1.0e-5)

(defmacro rd-of (v at k) `(bits-f32 (aref ,v (+ ,at ,k))))

(defun rd-plane-distance (v at plane)
  "the distance of the vertex at AT of V inside PLANE (0 w, 1 -x, 2 +x, 3 -y, 4 +y): >= 0 inside"
  (declare (type (simple-array u32 (640)) v) (type u32 at) (type u8 plane))
  (let ((x (rd-of v at 0)) (y (rd-of v at 1)) (w (rd-of v at 3)))
    (declare (type f32 x y w))
    (case plane (0 (- w +rd-w-min+)) (1 (+ w x)) (2 (- w x)) (3 (+ w y)) (t (- w y)))))

(defun rd-clip-plane (from n to plane)
  "the polygon of N vertices in FROM clipped by PLANE into TO -> its vertices"
  (declare (type (simple-array u32 (640)) from to) (type u32 n) (type u8 plane))
  (let ((m 0))
    (declare (type u32 m))
    (dotimes (i n)
      (let* ((j (if (= (+ i 1) n) 0 (+ i 1)))
             (a (* i +rd-out-words+)) (b (* j +rd-out-words+))
             (da (rd-plane-distance from a plane)) (db (rd-plane-distance from b plane)))
        (declare (type u32 j a b) (type f32 da db))
        (when (< da 0.0) (setq *rd-clipped* 1))
        (when (and (>= da 0.0) (< m 9))
          (dotimes (k +rd-out-words+) (setf (aref to (+ (* m +rd-out-words+) k)) (aref from (+ a k))))
          (setq m (+ m 1)))
        (when (and (or (and (>= da 0.0) (< db 0.0)) (and (< da 0.0) (>= db 0.0))) (< m 9))
          (let ((s (/ da (- da db))))
            (declare (type f32 s))
            (dotimes (k +rd-out-words+)
              (setf (aref to (+ (* m +rd-out-words+) k))
                    (f32-bits (+ (rd-of from a k) (* s (- (rd-of from b k) (rd-of from a k)))))))
            (setq m (+ m 1))))))
    m))

(defun rd-clip (n planes)
  "*RD-PA*'s polygon of N vertices clipped by PLANES (bit p: plane p), the result in *RD-PA* -> its vertices"
  (declare (type u32 n) (type u8 planes))
  (setq *rd-clipped* 0)
  (dotimes (p 5)
    (when (and (logbitp p planes) (>= n 1))
      (setq n (rd-clip-plane *rd-pa* n *rd-pb* p))
      (dotimes (k (* n +rd-out-words+)) (setf (aref *rd-pa* k) (aref *rd-pb* k)))))
  n)

;;; ---- the window and the triangle setup -----------------------------------------------------------

;; a clipped polygon's vertices on the card: x, y (the card's pixels), z (0..65535), r g b a
;; (0..255), w; at most 10, then slots 10 to 13 for the quad of a point or a line (RD-QUAD)
(declaim (type (simple-array f32 (140)) *rd-px*))
(defvar *rd-px* (make-array 140 :element-type 'f32 :initial-element 0.0))
(defconstant +rd-q+ 10)                 ; the quad's first slot
(defmacro rdp (i k) `(aref *rd-px* (+ (* 10 ,i) ,k)))

(defun rd-window (gfx i)
  "vertex I of *RD-PA* to the window: *RD-PX*'s x y z w of it, and the window's x y z in the
   target's pixels into *RD-RGBA*'s first three (for the fragment program's WPOS)"
  (declare (type gfx gfx) (type u32 i))
  (let* ((at (* i +rd-out-words+)) (w (rd-of *rd-pa* at 3)) (rw (/ 1.0 w))
         (xw (+ (gs viewport 0 x) (* (+ 1.0 (* (rd-of *rd-pa* at 0) rw)) 0.5 (gs viewport 0 width))))
         (yw (+ (gs viewport 0 y) (* (+ 1.0 (* (rd-of *rd-pa* at 1) rw)) 0.5 (gs viewport 0 height))))
         (zw (+ (gs viewport 0 min-depth) (* (rd-of *rd-pa* at 2) rw
                                             (- (gs viewport 0 max-depth) (gs viewport 0 min-depth)))))
         (s (/ 1.0 (float *rd-step* 1.0))))
    (declare (type u32 at) (type f32 w rw xw yw zw s))
    (setf (rdp i 0) (* xw s) (rdp i 1) (* yw s) (rdp i 2) (* 65535.0 (min 1.0 (max 0.0 zw))) (rdp i 7) w
          (aref *rd-rgba* 0) xw (aref *rd-rgba* 1) yw (aref *rd-rgba* 2) zw (aref *rd-rgba* 3) rw)
    nil))

(defmacro rd-fixed (x) `(rd-round (* 16.0 ,x)))

(defmacro rd-plane-regs (start ddx ddy k scale)
  "parameter K of the sorted vertices A B C (*RD-T*'s) as start (at A) and gradients, times SCALE"
  `(let* ((a (rdt 0 ,k)) (b (rdt 1 ,k)) (c (rdt 2 ,k))
          (gx (/ (- (* (- b a) dy2) (* (- c a) dy1)) det))
          (gy (/ (- (* (- c a) dx1) (* (- b a) dx2)) det)))
     (declare (type f32 a b c gx gy))
     (rd-w ,start (rd-round (* a ,scale)))
     (rd-w ,ddx (rd-round (* gx ,scale)))
     (rd-w ,ddy (rd-round (* gy ,scale)))))

;; the triangle's vertices sorted by y: x y (fixed 12.4, as integers) then z r g b a
(declaim (type (simple-array f32 (30)) *rd-t*) (type (simple-array s32 (6)) *rd-tx*))
(defvar *rd-t* (make-array 30 :element-type 'f32 :initial-element 0.0))
(defvar *rd-tx* (make-array 6 :element-type 's32 :initial-element 0))
(defmacro rdt (i k) `(aref *rd-t* (+ (* 10 ,i) ,k)))

(defun rd-put-vertex (slot i)
  "polygon vertex I into the triangle's SLOT"
  (declare (type u32 slot i))
  (setf (aref *rd-tx* (* 2 slot)) (rd-fixed (rdp i 0)) (aref *rd-tx* (+ (* 2 slot) 1)) (rd-fixed (rdp i 1)))
  (dotimes (k 5) (setf (rdt slot (+ k 2)) (rdp i (+ k 2))))
  nil)

(defmacro rd-swap (a b) `(let ((tmp ,a)) (setf ,a ,b ,b tmp)))
(defmacro rd-swap-slots (p q)
  `(progn (rd-swap (aref *rd-tx* (* 2 ,p)) (aref *rd-tx* (* 2 ,q)))
          (rd-swap (aref *rd-tx* (+ (* 2 ,p) 1)) (aref *rd-tx* (+ (* 2 ,q) 1)))
          (dotimes (k 5) (rd-swap (rdt ,p (+ k 2)) (rdt ,q (+ k 2))))))

(defun rd-triangle (i0 i1 i2)
  "the polygon's vertices I0 I1 I2 as a Voodoo triangle: sorted by y, the CPU's setup, then
   triangleCMD with the sign of its area (bit 31: B left of the edge AC, the card's spans then
   run right to left: [86BOX] vid_voodoo_render.c's xdir)"
  (declare (type u32 i0 i1 i2))
  (rd-put-vertex 0 i0) (rd-put-vertex 1 i1) (rd-put-vertex 2 i2)
  (when (< (aref *rd-tx* 3) (aref *rd-tx* 1)) (rd-swap-slots 0 1))
  (when (< (aref *rd-tx* 5) (aref *rd-tx* 1)) (rd-swap-slots 0 2))
  (when (< (aref *rd-tx* 5) (aref *rd-tx* 3)) (rd-swap-slots 1 2))
  (let* ((ax (aref *rd-tx* 0)) (ay (aref *rd-tx* 1)) (bx (aref *rd-tx* 2)) (by (aref *rd-tx* 3))
         (cx (aref *rd-tx* 4)) (cy (aref *rd-tx* 5))
         (cross (- (* (- bx ax) (- cy ay)) (* (- by ay) (- cx ax)))))
    (declare (type s32 ax ay bx by cx cy) (type s64 cross))
    (when (= cross 0)
      (return-from rd-triangle nil))
    (let* ((dx1 (/ (float (- bx ax) 1.0) 16.0)) (dy1 (/ (float (- by ay) 1.0) 16.0))
           (dx2 (/ (float (- cx ax) 1.0) 16.0)) (dy2 (/ (float (- cy ay) 1.0) 16.0))
           (det (- (* dx1 dy2) (* dx2 dy1))))
      (declare (type f32 dx1 dy1 dx2 dy2 det))
      (when (= *vd-card* 1) (vd-fifo-wait 32))
      (rd-plane-regs "startR" "dRdX" "dRdY" 3 4096.0)
      (rd-plane-regs "startG" "dGdX" "dGdY" 4 4096.0)
      (rd-plane-regs "startB" "dBdX" "dBdY" 5 4096.0)
      (rd-plane-regs "startA" "dAdX" "dAdY" 6 4096.0)
      (rd-plane-regs "startZ" "dZdX" "dZdY" 2 4096.0)
      (rd-w "vertexAx" ax) (rd-w "vertexAy" ay) (rd-w "vertexBx" bx) (rd-w "vertexBy" by)
      (rd-w "vertexCx" cx) (rd-w "vertexCy" cy)
      (rd-w "triangleCMD" (if (< cross 0) #x80000000 0))
      (rd-count +rd-triangle+)))
  nil)

;;; ---- a primitive: clipped, culled, its colours, drawn --------------------------------------------

(defconstant +rd-affine-error+ 2.0)

(declaim (type u8 *rd-why*) (type u32 *rd-why-value*))
(defparameter *rd-why* 0)               ; the draw's first refusal of a primitive, 0 none
(defparameter *rd-why-value* 0)

(defun rd-refuse (why v)
  (declare (type u8 why) (type u32 v))
  (rd-count-value why v)
  nil)

(defun rd-colours (rsx n facing)
  "the fragment program at the polygon's N vertices (*RD-PA*, windows in *RD-PX*) -> 0, or a reason"
  (declare (type rsx rsx) (type u32 n) (type u8 facing))
  (let ((gfx (rsx-gfx rsx)))
    (dotimes (i n)
      (rd-window gfx i)
      (let ((why (rd-fp-run rsx *rd-pa* (* i +rd-out-words+) (aref *rd-rgba* 0) (aref *rd-rgba* 1)
                            (aref *rd-rgba* 2) (aref *rd-rgba* 3) facing)))
        (declare (type u8 why))
        (unless (= why 0) (return-from rd-colours why)))
      (dotimes (k 4) (setf (rdp i (+ 3 k)) (aref *rd-rgba* k))))
    0))

(defun rd-affine (rsx i0 i1 i2 facing)
  "the largest difference (of 255) at the triangle's centre between the fragment program on the
   mean of its inputs (a vertex of index 9 of *RD-PA*) and the mean of its values at the vertices"
  (declare (type rsx rsx) (type u32 i0 i1 i2) (type u8 facing))
  (let ((c (* 9 +rd-out-words+)) (third (/ 1.0 3.0)) (e 0.0))
    (declare (type u32 c) (type f32 third e))
    (dotimes (k +rd-out-words+)
      (setf (aref *rd-pa* (+ c k))
            (f32-bits (* third (+ (rd-of *rd-pa* (* i0 +rd-out-words+) k) (rd-of *rd-pa* (* i1 +rd-out-words+) k)
                                  (rd-of *rd-pa* (* i2 +rd-out-words+) k))))))
    (let ((xw (* third (float *rd-step* 1.0) (+ (rdp i0 0) (rdp i1 0) (rdp i2 0))))
          (yw (* third (float *rd-step* 1.0) (+ (rdp i0 1) (rdp i1 1) (rdp i2 1))))
          (zw (* third (/ 1.0 65535.0) (+ (rdp i0 2) (rdp i1 2) (rdp i2 2))))
          (rw (* third (+ (/ 1.0 (rdp i0 7)) (/ 1.0 (rdp i1 7)) (/ 1.0 (rdp i2 7))))))
      (declare (type f32 xw yw zw rw))
      (unless (= (rd-fp-run rsx *rd-pa* c xw yw zw rw facing) 0)
        (return-from rd-affine 255.0)))
    (dotimes (k 4)
      (let ((d (- (aref *rd-rgba* k) (* third (+ (rdp i0 (+ 3 k)) (rdp i1 (+ 3 k)) (rdp i2 (+ 3 k)))))))
        (declare (type f32 d))
        (setq e (max e d (- d)))))
    e))

(defun rd-front-p (gfx area)
  "1 when a polygon of window AREA (x right, y down, the GL sum) faces front: counter-clockwise
   as the target's rows are stored (row 0 at the top) is the front face of FRONT_FACE CCW. As
   seen in [PS3AUTO] rsx/primitives' expected picture, with a y-flipping viewport and
   SET_SHADER_WINDOW #x1438 (origin bit 12 set); the other window origin is not seen
   *(unverified)*"
  (declare (type gfx gfx) (type f32 area))
  (if (= (gs raster front-face) (gfx-code front-face counter-clockwise))
      (if (< area 0.0) 1 0)
      (if (> area 0.0) 1 0)))

;;; Points and lines: a square of the point's size, a quad of the line's width, in the window
;;; (each vertex clipped against w > 0 only: the card's clip rectangle does the rest, within its
;;; 12.4 coordinates); their colours the fragment program at their vertices. A polygon mode of
;;; points or lines draws its vertices and edges so.

(defun rd-quad ()
  "the four window vertices of slots +RD-Q+ to +RD-Q+ + 3 (their colours set) as two triangles,
   in the card's 12.4 range"
  (loop for i from +rd-q+ below (+ +rd-q+ 4)
        do (when (or (< (rdp i 0) -2000.0) (> (rdp i 0) 2000.0) (< (rdp i 1) -2000.0) (> (rdp i 1) 2000.0))
             (rd-count +rd-r-guard+)
             (return-from rd-quad nil)))
  (rd-triangle +rd-q+ (+ +rd-q+ 1) (+ +rd-q+ 2))
  (rd-triangle +rd-q+ (+ +rd-q+ 2) (+ +rd-q+ 3))
  nil)

(defun rd-dot (gfx i)
  "window vertex I as a square of the point size, at least a pixel of the card's (a target drawn
   smaller keeps its points)"
  (declare (type gfx gfx) (type u32 i))
  (let ((h (* 0.5 (max 1.0 (/ (gs raster point-size) (float *rd-step* 1.0)))))
        (x (rdp i 0)) (y (rdp i 1)))
    (declare (type f32 h x y))
    (loop for q from +rd-q+ below (+ +rd-q+ 4) do (dotimes (k 8) (setf (rdp q k) (rdp i k))))
    (setf (rdp +rd-q+ 0) (- x h) (rdp +rd-q+ 1) (- y h)
          (rdp (+ +rd-q+ 1) 0) (+ x h) (rdp (+ +rd-q+ 1) 1) (- y h)
          (rdp (+ +rd-q+ 2) 0) (+ x h) (rdp (+ +rd-q+ 2) 1) (+ y h)
          (rdp (+ +rd-q+ 3) 0) (- x h) (rdp (+ +rd-q+ 3) 1) (+ y h))
    (rd-count +rd-a-point+)
    (rd-quad))
  nil)

(defun rd-edge (gfx i j)
  "the line from window vertex I to J as a quad of the line width, at least a pixel of the card's"
  (declare (type gfx gfx) (type u32 i j))
  (let* ((dx (- (rdp j 0) (rdp i 0))) (dy (- (rdp j 1) (rdp i 1)))
         (len (bits-f32 (fsqrt :f32 :rne (f32-bits (+ (* dx dx) (* dy dy))))))
         (h (* 0.5 (max 1.0 (/ (gs raster line-width) (float *rd-step* 1.0)))))
         (a +rd-q+) (b (+ +rd-q+ 1)) (c (+ +rd-q+ 2)) (d (+ +rd-q+ 3)))
    (declare (type f32 dx dy len h) (type u32 a b c d))
    (when (= len 0.0)
      (rd-count +rd-culled+)
      (return-from rd-edge nil))
    (let ((nx (* h (/ (- dy) len))) (ny (* h (/ dx len))))
      (declare (type f32 nx ny))
      (dotimes (k 8) (setf (rdp a k) (rdp i k) (rdp d k) (rdp i k) (rdp b k) (rdp j k) (rdp c k) (rdp j k)))
      (setf (rdp a 0) (+ (rdp i 0) nx) (rdp a 1) (+ (rdp i 1) ny)
            (rdp d 0) (- (rdp i 0) nx) (rdp d 1) (- (rdp i 1) ny)
            (rdp b 0) (+ (rdp j 0) nx) (rdp b 1) (+ (rdp j 1) ny)
            (rdp c 0) (- (rdp j 0) nx) (rdp c 1) (- (rdp j 1) ny)))
    (rd-count +rd-a-line+)
    (rd-quad))
  nil)

(defun rd-polygon (rsx n edges)
  "the polygon of N vertices in *RD-PA* (a triangle): clipped, culled, its colours, then drawn in
   its face's polygon mode: filled (a fan of triangles), its vertices, or its edges. EDGES bit i:
   edge i (vertex i to i + 1) is an edge of the guest's primitive (GL's edge flags: a triangle of
   a quad or a polygon has edges inside it, not drawn as lines)"
  (declare (type rsx rsx) (type u32 n) (type u8 edges))
  (let ((gfx (rsx-gfx rsx)))
    (setq n (rd-clip n #x1F))
    (when (< n 3)
      (rd-count +rd-culled+)
      (return-from rd-polygon nil))
    (dotimes (i n) (rd-window gfx i))
    (let ((area 0.0))
      (declare (type f32 area))
      (dotimes (i n)
        (let ((j (if (= (+ i 1) n) 0 (+ i 1))))
          (declare (type u32 j))
          (setq area (+ area (- (* (rdp i 0) (rdp j 1)) (* (rdp j 0) (rdp i 1)))))))
      (let* ((front (rd-front-p gfx area)) (cull (gs raster cull-mode))
             (mode (if (= front 1) (gs raster polygon-mode-front) (gs raster polygon-mode-back))))
        (declare (type u8 front cull mode))
        (when (or (= area 0.0)
                  (and (= front 1) (logbitp 0 cull)) (and (= front 0) (logbitp 1 cull)))
          (rd-count +rd-culled+)
          (return-from rd-polygon nil))
        (let ((why (rd-colours rsx n front)))
          (declare (type u8 why))
          (unless (= why 0)
            (rd-count why)
            (return-from rd-polygon nil)))
        (unless (= mode (gfx-code polygon-mode fill))
          (when (= *rd-clipped* 1)
            (rd-count +rd-a-clip-edges+)
            (setq edges #xFF))
          (dotimes (i n)
            (when (logbitp (min i 7) edges)
              (if (= mode (gfx-code polygon-mode point))
                  (rd-dot gfx i)
                  (rd-edge gfx i (if (= (+ i 1) n) 0 (+ i 1))))))
          (return-from rd-polygon nil))
        (loop for i from 1 below (- n 1)
              do (let ((e (rd-affine rsx 0 i (+ i 1) front)))
                   (declare (type f32 e))
                   (if (> e +rd-affine-error+)
                       (rd-count-value +rd-r-fp-affine+ (min 255 (rd-round e)))
                       (rd-triangle 0 i (+ i 1)))))
        (unless (and (= (rdp 0 7) (rdp 1 7)) (= (rdp 0 7) (rdp 2 7)))
          (rd-count +rd-a-screen+)))))
  nil)

(defun rd-ring-copy (from to)
  "the assembler's vertex at word FROM of *RD-RING* to vertex TO of *RD-PA*"
  (declare (type u32 from to))
  (dotimes (k +rd-out-words+) (setf (aref *rd-pa* (+ (* to +rd-out-words+) k)) (aref *rd-ring* (+ from k))))
  nil)

(defmacro rd-at (pos) `(* (logand ,pos 3) +rd-out-words+))
(defconstant +rd-first+ 256)            ; the stream's first vertex in *RD-RING*

(defun rd-flat (rsx n)
  "flat shading: the colours (o[1] to o[4]) of the provoking vertex in all N of *RD-PA*"
  (declare (type rsx rsx) (type u32 n))
  (let ((gfx (rsx-gfx rsx)))
    (when (= (gs raster shade-model) (gfx-code shade-model flat))
      (let ((p (if (= (gs raster provoking-vertex) (gfx-code provoking-vertex last-vertex)) (- n 1) 0)))
        (declare (type u32 p))
        (dotimes (i n)
          (unless (= i p)
            (loop for k from 4 below 20
                  do (setf (aref *rd-pa* (+ (* i +rd-out-words+) k)) (aref *rd-pa* (+ (* p +rd-out-words+) k)))))))))
  nil)

(defun rd-tri (rsx p0 p1 p2 edges)
  "a triangle of the ring's vertices at words P0 P1 P2, EDGES its guest edges (RD-POLYGON)"
  (declare (type rsx rsx) (type u32 p0 p1 p2) (type u8 edges))
  (rd-ring-copy p0 0) (rd-ring-copy p1 1) (rd-ring-copy p2 2)
  (rd-flat rsx 3)
  (rd-polygon rsx 3 edges))

;; a quad's four vertices, flat shaded as one, kept while its two triangles are drawn
(declaim (type (simple-array u32 (256)) *rd-pq*))
(defvar *rd-pq* (make-array 256 :element-type 'u32 :initial-element 0))

(defun rd-quad-prim (rsx p0 p1 p2 p3)
  "the quad of the ring's vertices at words P0 P1 P2 P3 (in order around it): two triangles,
   0 1 2 and 0 2 3, each culled by its own facing (a quad not flat is two faces)"
  (declare (type rsx rsx) (type u32 p0 p1 p2 p3))
  (rd-ring-copy p0 0) (rd-ring-copy p1 1) (rd-ring-copy p2 2) (rd-ring-copy p3 3)
  (rd-flat rsx 4)
  (dotimes (k 256) (setf (aref *rd-pq* k) (aref *rd-pa* k)))
  (rd-polygon rsx 3 #b011)
  (dotimes (k +rd-out-words+)
    (setf (aref *rd-pa* k) (aref *rd-pq* k)
          (aref *rd-pa* (+ +rd-out-words+ k)) (aref *rd-pq* (+ (* 2 +rd-out-words+) k))
          (aref *rd-pa* (+ (* 2 +rd-out-words+) k)) (aref *rd-pq* (+ (* 3 +rd-out-words+) k))))
  (rd-polygon rsx 3 #b110))

(defun rd-point (rsx p0)
  (declare (type rsx rsx) (type u32 p0))
  (let ((gfx (rsx-gfx rsx)))
    (rd-ring-copy p0 0)
    (when (< (rd-of *rd-pa* 0 3) +rd-w-min+)
      (rd-count +rd-culled+)
      (return-from rd-point nil))
    (let ((why (rd-colours rsx 1 1)))
      (declare (type u8 why))
      (unless (= why 0) (rd-count why) (return-from rd-point nil)))
    (rd-dot gfx 0))
  nil)

(defun rd-line (rsx p0 p1)
  (declare (type rsx rsx) (type u32 p0 p1))
  (let ((gfx (rsx-gfx rsx)))
    (rd-ring-copy p0 0) (rd-ring-copy p1 1)
    (rd-flat rsx 2)
    (when (or (< (rd-of *rd-pa* 0 3) +rd-w-min+) (< (rd-of *rd-pa* +rd-out-words+ 3) +rd-w-min+))
      (rd-count +rd-culled+)
      (return-from rd-line nil))
    (let ((why (rd-colours rsx 2 1)))
      (declare (type u8 why))
      (unless (= why 0) (rd-count why) (return-from rd-line nil)))
    (rd-edge gfx 0 1))
  nil)

;;; ---- the draw ------------------------------------------------------------------------------------

(defun rd-state (rsx)
  "the card's state for the draw -> 0, or the reason it is refused"
  (declare (type rsx rsx))
  (let* ((gfx (rsx-gfx rsx))
         (mask (logand (gs blend 0 write-mask) 7))
         (ztest (if (= (gs depth-attachment address) 0) 0 (gs depth test)))
         (zwrite (if (= ztest 1) (gs depth write) 0))
         (blend (gs blend 0 enable)) (sf (gs blend 0 src-color)) (df (gs blend 0 dst-color))
         (at (gs alpha-test enable)) (ac (gs alpha-test compare)))
    (declare (type u32 mask ztest zwrite blend sf df at ac))
    (cond ((and (/= mask 7) (/= mask 0)) (return-from rd-state +rd-r-write-mask+))
          ((= (gs stencil test) 1) (return-from rd-state +rd-r-stencil+))
          ((= (gs logic-op enable) 1) (return-from rd-state +rd-r-logic-op+)))
    (when (= blend 1)
      (when (or (/= (gs blend 0 color-op) (gfx-code blend-op add))
                (= (rd-alpha-mode-refused 1 sf df 0 7) 1))
        (return-from rd-state +rd-r-blend+))
      (when (or (= sf (gfx-code blend-factor dst-alpha)) (= sf (gfx-code blend-factor one-minus-dst-alpha))
                (= df (gfx-code blend-factor dst-alpha)) (= df (gfx-code blend-factor one-minus-dst-alpha)))
        (return-from rd-state +rd-r-dst-alpha+)))
    (when (= ztest 1)
      (when (/= (wrap 32 (gs depth-attachment address)) *rd-zeta*)
        (setq *rd-zeta* (wrap 32 (gs depth-attachment address)) *rd-zvalid* 0))
      (when (= *rd-zvalid* 0) (rd-count +rd-a-depth-load+))
      (rd-count +rd-a-depth16+))
    (rd-ws "fbzMode" (vd-set-field fbzMode draw-buffer (rd-fbz-mode ztest zwrite (gs depth compare) (if (= mask 0) 0 7)) 1))
    (rd-ws "alphaMode" (vd-set-field alphaMode alpha-ref
                                     (rd-alpha-mode (if (= blend 1) 1 0) (if (= blend 1) sf 1) (if (= blend 1) df 0)
                                                    at (if (= at 1) ac 7))
                                     (min 255 (max 0 (rd-round (* 255.0 (gs alpha-test reference)))))))
    (rd-ws "fbzColorPath" (rd-shade-path))
    (when (= (gs raster line-stipple) 1) (rd-count +rd-a-smooth+))
    0))

(defun rd-index (rsx k)
  "the index of the draw's K-th vertex (an indexed draw's from its index array), offset"
  (declare (type rsx rsx) (type u32 k))
  (let ((gfx (rsx-gfx rsx)))
    (if (= (gs draw kind) (gfx-code draw-kind indexed))
        (let* ((u16 (= (gs index type) (gfx-code index-type uint16)))
               (a (wrap 32 (+ (gs index address) (* (+ (gs draw first) k) (if u16 2 4)))))
               (i (if u16 (mem-read 16 a) (mem-read 32 a))))
          (declare (type u32 a i))
          (if (and (= (gs primitive restart) 1) (= i (gs primitive restart-index)))
              #xFFFFFFFF
              (wrap 32 (+ i (gs draw vertex-offset)))))
        (wrap 32 (+ (gs draw first) k)))))

(defun rd-draw (rsx)
  "the draw in RSX's state on the card: its primitives assembled from the vertex stream"
  (declare (type rsx rsx))
  (let* ((gfx (rsx-gfx rsx)) (top (gs primitive topology))
         (immediate (rsx-immediate-count rsx))
         (count (if (/= immediate 0) immediate (gs draw count)))
         (why (rd-fp-check rsx)))
    (declare (type u32 top immediate count) (type u8 why))
    (unless (= why 0)
      (rd-count why)
      (return-from rd-draw nil))
    (when (= (rd-bind rsx 0) 0)
      (return-from rd-draw nil))
    (setq why (rd-state rsx))
    (unless (= why 0)
      (rd-count why)
      (return-from rd-draw nil))
    (when (> (gs draw instances) 1) (rd-count +rd-a-instances+))
    (dotimes (i 256) (setf (aref *rd-vc-key* i) 0))
    ;; the vertex program's constants and branch bits, once a draw (SHADE-RESET keeps them)
    (dotimes (k 1872) (setf (aref (sh-const *rd-vsh*) k) (aref (rsx-constants rsx) k)))
    (setf (sh-branch-bits *rd-vsh*) (aref (rsx-regs rsx) (ash #x1FF8 -2))) ; NV4097_SET_TRANSFORM_BRANCH_BITS
    (setq *rd-drawn* 1 *rd-vc-draw* (wrap 32 (+ *rd-vc-draw* 1)))
    (let ((k 0) (first-of-run 1))
      (declare (type u32 k) (type u8 first-of-run))
      (dotimes (s count)
        (let ((index (if (/= immediate 0) s (rd-index rsx s))))
          (declare (type u32 index))
          (if (= index #xFFFFFFFF)
              (setq k 0 first-of-run 1)    ; the restart index: a new primitive
              (let ((r (rd-vertex rsx index (rd-at k))))
                (declare (type u8 r))
                (unless (= r 0)
                  (rd-count r)
                  (return-from rd-draw nil))
                (when (= first-of-run 1)
                  (dotimes (w +rd-out-words+) (setf (aref *rd-ring* (+ +rd-first+ w)) (aref *rd-ring* (+ (rd-at k) w))))
                  (setq first-of-run 0))
                (cond
                  ((= top (gfx-code topology point-list)) (rd-point rsx (rd-at k)))
                  ((= top (gfx-code topology line-list)) (when (logbitp 0 k) (rd-line rsx (rd-at (- k 1)) (rd-at k))))
                  ((or (= top (gfx-code topology line-strip)) (= top (gfx-code topology line-loop)))
                   (when (>= k 1) (rd-line rsx (rd-at (- k 1)) (rd-at k))))
                  ((= top (gfx-code topology triangle-list))
                   (when (= (mod k 3) 2) (rd-tri rsx (rd-at (- k 2)) (rd-at (- k 1)) (rd-at k) 7)))
                  ((= top (gfx-code topology triangle-strip))
                   (when (>= k 2)
                     (if (logbitp 0 k)
                         (rd-tri rsx (rd-at (- k 1)) (rd-at (- k 2)) (rd-at k) 7)
                         (rd-tri rsx (rd-at (- k 2)) (rd-at (- k 1)) (rd-at k) 7))))
                  ((= top (gfx-code topology triangle-fan))
                   (when (>= k 2) (rd-tri rsx +rd-first+ (rd-at (- k 1)) (rd-at k) 7)))
                  ((= top (gfx-code topology polygon))
                   ;; a fan; its edges from the first vertex are the polygon's only at its ends
                   (when (>= k 2)
                     (rd-tri rsx +rd-first+ (rd-at (- k 1)) (rd-at k)
                             (logior 2 (if (= k 2) 1 0)
                                     (if (or (= (+ s 1) count)
                                             (and (= immediate 0) (= (rd-index rsx (+ s 1)) #xFFFFFFFF)))
                                         4 0)))))
                  ((= top (gfx-code topology quad-list))
                   (when (= (mod k 4) 3)
                     (rd-quad-prim rsx (rd-at (- k 3)) (rd-at (- k 2)) (rd-at (- k 1)) (rd-at k))))
                  ((= top (gfx-code topology quad-strip))
                   (when (and (>= k 3) (logbitp 0 k))
                     (rd-quad-prim rsx (rd-at (- k 3)) (rd-at (- k 2)) (rd-at k) (rd-at (- k 1)))))
                  (t (rd-count-value +rd-r-topology+ top)
                     (return-from rd-draw nil)))
                (setq k (+ k 1))))))
      ;; a line loop's closing line
      (when (and (= top (gfx-code topology line-loop)) (>= k 2))
        (rd-line rsx (rd-at (- k 1)) +rd-first+))))
  (rd-count +rd-a-565+)
  nil)

;;; ---- flips and syncs -----------------------------------------------------------------------------

(defun rd-flip-shows (rsx)
  "1 when the flip's display buffer is the target the card drew: the back buffer is to be shown
   (then the back buffer is the old front: the target's copy is no longer there)"
  (declare (type rsx rsx))
  (let* ((b (ldb (byte 3 0) (rsx-flip-buffer rsx)))
         (base (wrap 32 (+ (rsx-local-base rsx) (aref (rsx-display-offset rsx) b)))))
    (declare (type u32 b base))
    (if (and (= *rd-drawn* 1) (/= *rd-addr* 0) (= base *rd-addr*) (< b (max 1 (rsx-display-count rsx))))
        (progn (setq *rd-drawn* 0 *rd-valid* 0)
               (rd-count +rd-shown+)
               1)
        0)))

(defun rd-flip-width () (floor *rd-width* *rd-step*))
(defun rd-flip-height () (floor *rd-height* *rd-step*))

(defun rd-sync (rsx)
  "a semaphore after drawing: the PPU or an SPU may read the target the card drew"
  (declare (type rsx rsx) (ignorable rsx))
  (when (= *rd-drawn* 1) (rd-count +rd-r-readback+))
  nil)
