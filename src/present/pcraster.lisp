;;;; pcraster.lisp - a rasterizer's primitives planned onto the PICA200, or its CPU side: the PS1's VRAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine whose GPU draws into a VRAM of 16-bit pixels (the PS1: src/sys/ps1/show.lisp) gives
;;;; its primitives as abstract gfx state (gfx.lisp: IMMEDIATE vertices, PRIMITIVE TOPOLOGY, the
;;;; SCISSOR, RASTER, COMBINE, TEXTURE, MASK-BIT). The presenter keeps a copy of the VRAM as a
;;;; PICA colour buffer (1024 x 512, RGB5A1, 8 x 8 tiles) and draws each primitive the PICA
;;;; draws as the guest does; the reference GPU of the machine draws every primitive too, and
;;;; what the PICA does not draw is uploaded from it (2: the CPU side, PRESENT-RASTER-WANT-*).
;;;; Nothing here is written by hand for the PICA's registers:
;;;;
;;;;   the open state   the colour buffer, the pass, the viewport, no depth, no blend (the logic
;;;;                    op copy), all four channels written, no culling: planned when the presenter is built by
;;;;                    PICA-STATE-PLAN (src/isa/pica/splan.lisp), every register the places
;;;;                    read written (the GPU's state is not known)
;;;;   the scissor      the drawing area per draw: baked (bake.lisp) from the same planner, each
;;;;                    register affine in the scissor's x, y, width and height
;;;;   the program      the vertex transform (pixel to clip coordinates) and the colour's scale,
;;;;                    lane expressions covered by the PICA's own instructions (src/isel/pica.lisp:
;;;;                    its tiles are its lane semantics) and assembled
;;;;
;;;; The shader unit's setup (the program and uniform uploads, the input and output maps, the
;;;; immediate mode's vertex writes) is not gfx state: PICA-DERIVE reads no register of it. It is
;;;; written from the meanings cmd.lisp and draw.lisp give those registers (a gap: a description
;;;; of the shader unit's setup as gfx's PROGRAM and VERTEX-INPUT places would let the planner
;;;; give it too).
;;;;
;;;; The mapping. The PS1 draws a pixel whose top-left corner a triangle covers, the top and
;;;; left edges in, the bottom and right ones out ([PSXSPX] *(unverified)*); the PICA draws a
;;;; pixel whose centre it covers, the edges of its "right or flat bottom" out in window
;;;; coordinates whose y grows upward (raster.lisp: PR-PROCESS). A PS1 point (X, Y) is placed at
;;;; window (X + OX/16, Y + OY/16), or with y flipped at (X + OX/16, 511 + OY/16 - Y): the flip and the
;;;; offset are searched and checked (PC-OFFSET, below). The search finds no flip, the corner at the
;;;; centre (8, 8): the PICA's flat-bottom edge, in window coordinates whose y grows upward, is then the
;;;; PS1's bottom edge, out in both (with the flip, the PS1's flat top edges were out: no offset gives
;;;; them). The copy of VRAM holds the guest's row Y at window row Y (PC-ROW), buffer row 511 - Y
;;;; (raster.lisp: PR-PIXEL-AT, the register's height - 1 minus y).
;;;;
;;;;   the blend       each combine equation the guest's description declares (gfx.lisp's
;;;;                    GFX-DECLARE-COMBINES: the PS1's four modes) matched onto the PICA's blend
;;;;                    when the presenter is built: PICA-BLEND-MATCH (src/isel/pica.lisp) searches
;;;;                    the equations, factors and constant and proves its find by SAT, once with
;;;;                    a flat source and once with a smooth one; each found configuration's
;;;;                    registers planned and baked as an :enum of the blend's places (the
;;;;                    maintainer chose (b) for D: a build-time search and proof, the constant
;;;;                    alpha searched, not 128/255 taken as 1/2)
;;;;
;;;; The mask bit is the colour buffer's 1-bit alpha (RGB5A1's A; the maintainer chose (a) for F):
;;;; uploads and reads carry it there; a forced bit is the source's alpha (the vertices' alpha 1.0); a
;;;; tested bit is a guest expression of DM, "the stored pixel where DM is 1", so the blend unit's
;;;; search above finds it too (the destination alpha as a factor), the alpha channel's configuration
;;;; by PICA-BLEND-ALPHA-MATCH. The blend searches are keyed by the equation (or none), the source
;;;; (flat or smooth), the test and the force.
;;;;
;;;; A flat colour is given with its low 3 bits 0: the guest keeps the top 5 bits of the colour of
;;;; each pixel ([PSXSPX] *(unverified)*, psxgpu raster.lisp SAT5), and a flat colour is the same at
;;;; each pixel, so the guest's pixels are the same; the blend's search takes that domain (FLAT).
;;;;
;;;; Refused (counted, drawn by the CPU side): textured, a blend
;;;; equation that no PICA blend equals (searched and proved at build time: of the PS1's modes,
;;;; B+F and B-F with a flat source are found, B/2+F/2, B+F/4 and every smooth source are not),
;;;; dithering, another rule set, another target, too large a primitive, and a primitive the
;;;; CPU side does cheaper. Approximate (counted, drawn by the PICA): a triangle with an inexact edge
;;;; (below, "the vertex offset"), a line (two triangles: line.lisp; the maintainer chose (a) for G),
;;;; and Gouraud colours one 5-bit step apart (the maintainer chose (a) for E: accepted, named, counted).

(in-package :present)

;;; ---- the memory -------------------------------------------------------------------------------------

;; the presenter's memory at physical #x18000000 (the 3DS's VRAM [3DBREW] *(unverified)*): the colour
;; buffer (1 MiB), the command list after it; with no PICA the reference reads and writes it here
(defconstant +pc-base+ #x18000000)
(defconstant +pc-list-at+ #x18100000)
(defconstant +pc-mem-words+ 393216)        ; 1.5 MiB
(declaim (type (simple-array u32 (393216)) *pc-mem*))
(defvar *pc-mem* (make-array 393216 :element-type 'u32 :initial-element 0))

(defun isa.pica:pica-read32 (pa)
  "the presenter's memory (with a PICA, the platform's linear memory)"
  (declare (type u32 pa))
  (if (= *pc-gpu* 1)
      (host-pica-read32 pa)
      (let ((i (ash (wrap 32 (- pa +pc-base+)) -2)))
        (declare (type u32 i))
        (if (< i +pc-mem-words+) (aref *pc-mem* i) 0))))

(defun isa.pica:pica-write32 (pa v)
  (declare (type u32 pa v))
  (if (= *pc-gpu* 1)
      (host-pica-write32 pa v)
      (let ((i (ash (wrap 32 (- pa +pc-base+)) -2)))
        (declare (type u32 i))
        (when (< i +pc-mem-words+) (setf (aref *pc-mem* i) v))))
  nil)

(defun isa.pica:pica-triangles (g b)
  "the batch's triangles: the reference draws them (a PICA drew them already)"
  (declare (type pica-gpu g) (type pica-batch b))
  (setf (pb-triangles b) (wrap 32 (+ (pb-triangles b) (floor (pb-count b) 3))))
  (when (= *pc-gpu* 0)
    (pica-raster-batch g b))
  nil)

;; the presenter's PICA: its registers as the lists left them (the reference's, and with a PICA the
;; copy the pixel addresses are computed from)
(declaim (type pica-gpu *pc-g*))
(defvar *pc-g* (make-pica-gpu))

;;; ---- the counts ----------------------------------------------------------------------------------

(defconstant +pc-pica+ 0)
(defconstant +pc-topology+ 1)
(defconstant +pc-size+ 2)
(defconstant +pc-rules+ 3)
(defconstant +pc-target+ 4)
(defconstant +pc-textured+ 5)
(defconstant +pc-blend+ 7)
(defconstant +pc-dither+ 8)
(defconstant +pc-cheaper+ 10)
(defconstant +pc-empty+ 11)
(defconstant +pc-list+ 12)
(defconstant +pc-blend-none+ 13)
(defconstant +pc-a-edge+ 14)
(defconstant +pc-a-shade+ 15)
(defconstant +pc-a-line+ 9)
(declaim (type (simple-array u64 (16)) *pc-count*))
(defvar *pc-count* (make-array 16 :element-type 'u64 :initial-element 0))
(defmacro pc-count (why) `(setf (aref *pc-count* ,why) (+ (aref *pc-count* ,why) 1)))

(defun pc-reason-text (i)
  (declare (type u32 i))
  (host-write-string
    (case i
      (0 "drawn by the PICA") (1 "refused: a topology with no plan") (2 "refused: larger than the buffer")
      (3 "refused: another rule set") (4 "refused: another target") (5 "refused: textured (no texture upload yet)")
      (6 "(not used: the mask bit is the buffer's alpha)")
      (7 "refused: a combine equation the description did not declare, or whose factor is no constant")
      (8 "refused: dithered (the PICA has no dither)") (9 "approx: a line drawn as two triangles (line.lisp), not the guest's line steps")
      (10 "the CPU side, cheaper by the cost models") (11 "empty in the scissor")
      (12 "refused: the command list did not fit")
      (13 "refused: blended, and no PICA blend equals the combine equation on this source (searched and proved when the presenter was built)")
      (14 "approx: a triangle with an inexact edge: the PS1's 16.16 steps leave the exact line, and no vertex offset gives its pixels (searched when the presenter was built)")
      (15 "approx: Gouraud colours may differ by one 5-bit step (the PICA interpolates in floats, the guest in fixed point)")
      (t "?")))
  nil)

(defun pc-raster-summary ()
  "the counts by reason"
  (dotimes (i 16)
    (unless (= (aref *pc-count* i) 0)
      (host-write-string "present: raster ")
      (pc-reason-text i)
      (host-write-string ": ")
      (host-write-udec (aref *pc-count* i))
      (host-newline)))
  nil)

;;; ---- the state, planned when the presenter is built ---------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pc-pass () '(((pass width) 1024) ((pass height) 512)))

  (defun pc-plan (wants)
    "PICA-STATE-PLAN's writes for WANTS on a reset PICA, every register the wants read: the build stops on
     a refusal"
    (let ((g (make-pica-gpu)))
      (pica-gpu-init g)
      (multiple-value-bind (writes refused) (pica-state-plan g wants :all t)
        (when refused
          (error "present (PICA200): the state planner refuses ~S" refused))
        writes)))

  (defun pc-open-wants ()
    (append (pc-pass)
            `(((color-target 0 format) ,(texfmt-code pica-c-rgb5a1)) ((attachment 0 address) ,+pc-base+)
              ((viewport 0 width) 1024.0) ((viewport 0 height) 512.0) ((viewport 0 x) 0.0) ((viewport 0 y) 0.0)
              ;; with the blend off the PICA writes through its logic op (derive.lisp): copy
              ((depth test) 0) ((depth write) 0) ((blend 0 enable) 0) ((logic-op op) ,(gfx-code logic-op copy))
              ((blend 0 write-mask) 15)
              ((raster cull-mode) ,(gfx-code cull-mode none))))))

(defmacro define-pc-open-state (name)
  "(NAME): the open state's registers, planned now, into the command list"
  `(defun ,name ()
     ,@(mapcar (lambda (w) `(pica-list-put ,(car w) ,(cdr w))) (present-search "pc-state-open" (lambda () (pc-plan (pc-open-wants)))))
     nil))

(define-pc-open-state pc-state-open)

(declaim (type (simple-array u32 (768)) *pc-shadow*) (type u8 *pc-force* *pc-slot*))
(defparameter *pc-slot* 0)
(defvar *pc-shadow* (make-array 768 :element-type 'u32 :initial-element 0))
(defparameter *pc-force* 1)

(defmacro pc-set (id value)
  "register ID written with VALUE when it differs from its last write"
  `(let ((v ,value))
     (declare (type u32 v))
     (when (or (= *pc-force* 1) (/= v (aref *pc-shadow* ,id)))
       (setf (aref *pc-shadow* ,id) v)
       (pica-list-put ,id v))))

(defmacro define-pc-state (name fixed vars)
  "(NAME var ...): the registers giving FIXED and VARS ((var place :linear (p0 ... pn)) or :enum), baked
   (bake.lisp) from the planner now; a value or a domain (:eval form) is FORM's value now"
  (flet ((now (x) (if (and (consp x) (eq (first x) :eval)) (eval (second x)) x)))
    (setq fixed (mapcar (lambda (w) (list (first w) (now (second w)))) fixed)
          vars (mapcar (lambda (v) (list (first v) (second v) (third v) (now (fourth v)))) vars)))
  (destructuring-bind (regs base deltas) (present-bake #'pc-plan fixed vars :what name)
    `(defun ,name ,(mapcar #'first vars)
       (declare (type s32 ,@(mapcar #'first vars)))
       ,@(loop for r in regs for b in base for j from 0
               collect `(pc-set ,r (wrap 32 (+ ,b ,@(loop for v in vars for d in deltas
                                                          collect (present-bake-form v d j))))))
       nil)))

;; the scissor in window coordinates (the pass fixed): x, y, width, height
(define-pc-state pc-state-scissor
    (((pass width) 1024) ((pass height) 512))
  ;; planned at (2, 2, 5, 5), one more each, and (900, 400, 100, 100); the planner is order-sensitive at a
  ;; scissor of width 2 and height 1 at 0, 0 (it solves the width by the pass: a gap, named in the report)
  ((sx (scissor 0 x) :linear (2 3 900))
   (sy (scissor 0 y) :linear (2 3 400))
   (sw (scissor 0 width) :linear (5 6 100))
   (sh (scissor 0 height) :linear (5 6 100))))

;;; ---- the blend, searched and proved when the presenter is built -----------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pc-blend-guest (a b d fixed)
    "the guest's stored channel under the combine equation ((A - B) * FIXED >> 7) + D, clamped to the
     target's 5 bits (docs/gfx.md, 'Combining'): an expression of the source's 8-bit channel S8 (the guest
     keeps its top 5 bits) and the stored channel D5"
    (flet ((term (x) (cond ((= x (gfx-code combine-color source)) '(ash isel::s8 -3))
                           ((= x (gfx-code combine-color destination)) 'isel::d5)
                           (t 0))))
      `(min (max (+ (ash (* (- ,(term a) ,(term b)) ,fixed) -7) ,(term d)) 0) 31)))

  (defvar *pc-blend-plans* nil)
  (defun pc-blend-plans ()
    "((equation flat test force (config aconfig)) ...): EQUATION (a b c d fixed) of each declared combine
     equation with a fixed factor, or nil (no blend) when the mask bit is tested; each with a FLAT (1) and a
     smooth (0) source, the mask TEST and FORCE (0, 1); the PICA's colour and alpha configurations that
     equal them (nil: none)"
    (or *pc-blend-plans*
        (setq *pc-blend-plans*
              (present-search "the PICA blend plans" (lambda () (loop for e in (cons nil *gfx-combines*)
                    when (or (null e) (= (third e) (gfx-code combine-alpha fixed)))
                      append
                      (loop for (flat test force) in '((1 0 0) (1 0 1) (1 1 0) (1 1 1) (0 0 0) (0 0 1) (0 1 0) (0 1 1))
                            unless (and (null e) (= test 0))
                              collect
                              (let* ((base (if e (destructuring-bind (a b c d fixed) e
                                                   (declare (ignore c))
                                                   (pc-blend-guest a b d fixed))
                                               '(ash isel::s8 -3)))
                                     (guest (if (= test 1) `(if (= isel::dm 1) isel::d5 ,base) base))
                                     (aguest (if (= test 1) `(if (= isel::dm 1) 1 ,force) force))
                                     (m (isel:pica-blend-match guest :flat (= flat 1) :sa (* 255 force)))
                                     (am (and (eq (first m) :exact)
                                              (isel:pica-blend-alpha-match aguest :sa (* 255 force)
                                                                           :ka (getf (second m) :ka)))))
                                (list e flat test force
                                      (and am (eq (first am) :exact) (list (second m) (second am))))))))))))

  (defun pc-blend-configs ()
    "the distinct configurations found, in order: slot 1 up (slot 0 the blend off)"
    (remove-duplicates (remove nil (mapcar #'fifth (pc-blend-plans))) :test #'equal :from-end t))

  (defun pc-blend-tuples ()
    "each slot's values of the blend's places: the blend off, then each configuration"
    (cons (list 0 (gfx-code blend-op add) 1 0 0.0 0.0 0.0 0.0 (gfx-code blend-op add) 1 0)
          (mapcar (lambda (cc)
                    (destructuring-bind (c a) cc
                      (let ((kc (/ (float (getf c :kc) 1.0) 255.0)))
                        (list 1 (getf c :eq) (getf c :sf) (getf c :df) kc kc kc (/ (float (getf c :ka) 1.0) 255.0)
                              (getf a :eq) (getf a :sf) (getf a :df)))))
                  (pc-blend-configs)))))

;; the blend's places: on, the colour equation, its factors, the constant (its colour channels one value),
;; the alpha's equation and factors (the logic op copy when the blend is off: the source's alpha)
(define-pc-state pc-state-blend
    (((pass width) 1024) ((pass height) 512) ((logic-op op) (:eval (gfx-code logic-op copy)))
     ((blend 0 write-mask) 15))
  ((slot (:each (blend 0 enable) (blend 0 color-op) (blend 0 src-color) (blend 0 dst-color)
                (blend-constant r) (blend-constant g) (blend-constant b) (blend-constant a)
                (blend 0 alpha-op) (blend 0 src-alpha) (blend 0 dst-alpha))
         :enum (:eval (pc-blend-tuples)))))

(defmacro define-pc-blend-slot (name)
  "(NAME g flat) -> the slot of G's combine equation and mask bit on a FLAT (1) or smooth source: 0 the blend
   off, 1 up a found configuration, 254 no PICA blend equals it, 255 an equation not declared"
  (let ((configs (pc-blend-configs)))
    `(defun ,name (g flat)
       (declare (type gfx g) (type u8 flat))
       (let ((on (gfx-ref g combine enable)) (a (gfx-ref g combine a)) (b (gfx-ref g combine b))
             (c (gfx-ref g combine c)) (d (gfx-ref g combine d)) (fixed (gfx-ref g combine fixed))
             (test (gfx-ref g mask-bit test)) (force (gfx-ref g mask-bit force)))
         (declare (type u32 on a b c d fixed test force))
         (cond
           ((and (= on 0) (= test 0)) 0)
           ,@(loop for (e pflat ptest pforce config) in (pc-blend-plans)
                   collect `((and ,(if e
                                       (destructuring-bind (pa pb pc pd pfixed) e
                                         `(and (= on 1) (= a ,pa) (= b ,pb) (= c ,pc) (= d ,pd) (= fixed ,pfixed)))
                                       '(= on 0))
                                  (= flat ,pflat) (= test ,ptest) (= force ,pforce))
                             ,(if config (+ 1 (position config configs :test #'equal)) 254)))
           (t 255))))))

(define-pc-blend-slot pc-blend-slot)

;;; ---- the program, covered when the presenter is built ---------------------------------------------

;;; ---- the vertex offset, searched when the presenter is built ----------------------------------------
;;; The PS1's span rule (gfx raster-rules psx-spans) is the PS1 reference's coverage as functions
;;; (src/isa/psxgpu/raster.lisp: GPU-COVERS, checked against the reference's own triangles by the test
;;; psxgpu_spans). The PICA's is PICA-COVERS (raster.lisp: PR-PROCESS's test). A PS1 vertex (X, Y) goes to
;;; the PICA's window at (16 X + OX, 16 Y + OY) in 12.4, its pixel (x, y) the window's (x, y), or with
;;; y flipped at (16 X + OX, 16 (511 - Y) + OY), its pixel the window's (x, 511 - y): the flip and the
;;; offset (OX, OY) are searched (0-15 each) so that the two coverages are the same on
;;; every pixel of a domain of triangles: every non-degenerate triangle of a 5 x 5 grid of vertices and
;;; 120 pseudo-random ones up to 40 pixels, each with no inexact edge (GPU-EDGE-EXACT-P: the DDA's
;;; truncated slope keeps every span's first pixel on the exact line's). The maintainer chose (b) for H.
;;; The same search on triangles with an inexact edge finds no offset (the PICA's vertices are 12.4,
;;; the DDA's error less than a sixteenth): such a triangle is drawn and counted as approximate
;;; (+PC-A-EDGE+), the fall-back the maintainer asked for.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pc-tri-exact-p (tri)
    "1 when no edge of the PS1 triangle TRI (x0 y0 x1 y1 x2 y2) is inexact"
    (destructuring-bind (x0 y0 x1 y1 x2 y2) tri
      (if (every (lambda (e) (destructuring-bind (ax ay bx by) e
                               (or (= ay by)
                                   (= 1 (if (< ay by) (isa.psxgpu:gpu-edge-exact-p ax ay bx by)
                                            (isa.psxgpu:gpu-edge-exact-p bx by ax ay))))))
                 (list (list x0 y0 x1 y1) (list x1 y1 x2 y2) (list x2 y2 x0 y0)))
          1 0)))

  (defun pc-offset-domains ()
    "-> (exact inexact): triangles with no inexact edge (a 5 x 5 grid's, then pseudo-random), and some with one"
    (let ((exact nil) (inexact nil) (seed 20261207) (pts nil))
      (flet ((rnd (n) (setq seed (mod (+ (* seed 1103515245) 12345) 2147483648)) (mod (ash seed -8) n))
             (area (tri) (destructuring-bind (x0 y0 x1 y1 x2 y2) tri
                           (- (* (- x1 x0) (- y2 y0)) (* (- x2 x0) (- y1 y0))))))
        ;; pseudo-random first: the large ones end a wrong offset soonest
        (loop while (< (length exact) 120)
              do (let ((tri (loop repeat 6 collect (rnd 41))))
                   (unless (= (area tri) 0)
                     (if (= (pc-tri-exact-p tri) 1)
                         (push tri exact)
                         (when (< (length inexact) 60) (push tri inexact))))))
        (setq exact (nreverse exact) inexact (nreverse inexact))
        (dotimes (i 25) (push (list (mod i 5) (floor i 5)) pts))
        (let ((grid nil))
          (loop for (a . rest) on pts
                do (loop for (b . rest2) on rest
                         do (dolist (c rest2)
                              (let ((tri (append a b c)))
                                (when (and (/= (area tri) 0) (= (pc-tri-exact-p tri) 1))
                                  (push tri grid))))))
          (list (append exact grid) inexact)))))

  (defun pc-offset-same-p (flip ox oy tris)
    "is the PICA's coverage with FLIP (1: y flipped) at the offset (OX, OY) the PS1's on every pixel near
     each of TRIS?"
    (dolist (tri tris t)
      (destructuring-bind (x0 y0 x1 y1 x2 y2) tri
        (flet ((wx (x) (+ (* 16 x) ox)) (wy (y) (+ (* 16 (if (= flip 1) (- 511 y) y)) oy)))
          (loop for y from (- (min y0 y1 y2) 1) to (+ (max y0 y1 y2) 1)
                do (loop for x from (- (min x0 x1 x2) 1) to (+ (max x0 x1 x2) 1)
                         do (unless (= (isa.psxgpu:gpu-covers x0 y0 x1 y1 x2 y2 x y)
                                       (isa.pica::pica-covers (wx x0) (wy y0) (wx x1) (wy y1) (wx x2) (wy y2)
                                                              (+ (* 16 x) 8)
                                                              (+ (* 16 (if (= flip 1) (- 511 y) y)) 8)))
                              (return-from pc-offset-same-p nil))))))))

  (defvar *pc-offset* nil)
  (defun pc-offset ()
    "(flip ox oy found inexact-found): the flip and offset taken (no flip first, then the offset nearest the
     pixel's centre), every (flip ox oy) the same on the exact domain, every one the same on the inexact one
     (none expected)"
    (or *pc-offset*
        (setq *pc-offset*
              (present-search "the PICA vertex offset" (lambda () (destructuring-bind (exact inexact) (pc-offset-domains)
                (let ((found nil) (found-inexact nil))
                  (dotimes (flip 2)
                    (dotimes (oy 16)
                      (dotimes (ox 16)
                        (when (pc-offset-same-p flip ox oy exact) (push (list flip ox oy) found))
                        (when (pc-offset-same-p flip ox oy inexact) (push (list flip ox oy) found-inexact)))))
                  (unless found
                    (error "present (PICA200): no flip and vertex offset give the PS1's spans on its exact triangles"))
                  (let ((best (first (sort (copy-list found) #'<
                                           :key (lambda (o) (+ (* 100 (first o)) (abs (- (second o) 8)) (abs (- (third o) 8))))))))
                    (append best (list (nreverse found) (nreverse found-inexact)))))))))))

  (defun pc-flip () (first (pc-offset)))

  ;; position: p * k + b; colour: c * s; p (X, Y, 0, 1) and c (R, G, B, A) the inputs v0 and v1
  (defun pc-uniforms ()
    ;; c0 k, c1 b, c2 s: window (X + OX / 16, Y + OY / 16), flipped (X + OX / 16, 511 + OY / 16 - Y)
    ;; (PC-OFFSET), as clip coordinates of the 1024 x 512 viewport, z -0.5 (inside 0 >= z >= -w:
    ;; raster.lisp PR-EDGE-DISTANCE), w 1; a colour byte to 0..1
    (let ((ox (/ (float (second (pc-offset)) 1.0) 16.0)) (oy (/ (float (third (pc-offset)) 1.0) 16.0)))
      (list (list 0 (/ 1.0 512.0) (if (= (pc-flip) 1) (/ -1.0 256.0) (/ 1.0 256.0)) 0.0 0.0)
            (list 1 (- (/ ox 512.0) 1.0) (if (= (pc-flip) 1) (- (/ (+ 511.0 oy) 256.0) 1.0) (- (/ oy 256.0) 1.0))
                  -0.5 1.0)
            (list 2 (/ 1.0 255.0) (/ 1.0 255.0) (/ 1.0 255.0) (/ 1.0 255.0)))))

  (defun pc-program ()
    "the program's words: the position to o0, the colour to o1, then END"
    (flet ((one (expr classes out)
             (multiple-value-bind (cost plan) (isel::pica-cover expr classes)
               (unless plan (error "present (PICA200): no cover of ~S" expr))
               (values (isel::pica-program plan out '((p . 0) (c . 1)) '((k . 0) (b . 1) (s . 2))) cost))))
      (let ((pos (one '(fadd :f32 :rne (pica-mul-lane p k) b) '((p . :input) (k . :uniform) (b . :uniform)) 0))
            (col (one '(pica-mul-lane c s) '((c . :input) (s . :uniform)) 1)))
        ;; the first's END dropped: one program
        (append (butlast pos) col))))

  (defun pc-f24-words (x y z w)
    "a vec4 as three float24 words (w, z, y, x packed from the first word's top: cmd.lisp PICA-UNPACK)"
    (flet ((f (v) (pica-f32->f24 (f32-bits (float v 1.0)))))
      (let ((fx (f x)) (fy (f y)) (fz (f z)) (fw (f w)))
        (list (ldb (byte 32 0) (logior (ash fw 8) (ash fz -16)))
              (ldb (byte 32 0) (logior (ash fz 16) (ash fy -8)))
              (ldb (byte 32 0) (logior (ash fy 24) fx)))))))

(defmacro pc-offset-said ()
  "the search's result, as text"
  (destructuring-bind (flip ox oy found inexact) (pc-offset)
    `(host-write-string ,(format nil "present: PICA200: y ~:[not flipped~;flipped~], the vertex offset (~D, ~D)/16, of ~D exact on the PS1's exact-edged triangles; ~D on those with an inexact edge"
                                 (= flip 1) ox oy (length found) (length inexact)))))

(defmacro pc-scissor-y (sy sh)
  "the window's bottom row of the guest's scissor rows SY to SY + SH - 1"
  (if (= (pc-flip) 1) `(- 512 (+ ,sy ,sh)) sy))

(defmacro pc-row (y)
  "the PICA's window row of the guest's row Y (PC-FLIP)"
  (if (= (pc-flip) 1) `(- 511 ,y) y))

(defmacro define-pc-program (name)
  "(NAME): the program, its operand descriptor, its uniforms and the shader unit's setup into the list"
  (let ((words (pc-program)) (vs isa.pica::+r-vs+))
    `(defun ,name ()
       ;; the program from word 0, its descriptor 0 (all xyzw)
       (pica-list-put ,(+ vs isa.pica::+sh-program-offset+) 0)
       (pica-list-head ,(+ vs isa.pica::+sh-program-word+) ,(first words) ,(- (length words) 1) 0)
       ,@(mapcar (lambda (w) `(pica-list-more ,w)) (rest words))
       (pica-list-align)
       (pica-list-put ,(+ vs isa.pica::+sh-opdesc-offset+) 0)
       (pica-list-put ,(+ vs isa.pica::+sh-opdesc-word+) ,(pica-opdesc-word))
       ;; the uniforms, float24
       ,@(loop for (index x y z w) in (pc-uniforms)
               for f = (pc-f24-words x y z w)
               append `((pica-list-put ,(+ vs isa.pica::+sh-uniform-setup+) ,index)
                        (pica-list-head ,(+ vs isa.pica::+sh-uniform-value+) ,(first f) 2 0)
                        (pica-list-more ,(second f)) (pica-list-more ,(third f)) (pica-list-align)))
       ;; two inputs (v0 attribute 0, v1 attribute 1), two outputs: o0 the position, o1 the colour
       (pica-list-put ,(+ vs isa.pica::+sh-input-config+) 1)
       (pica-list-put ,(+ vs isa.pica::+sh-attr-map-low+) #x10)
       (pica-list-put ,(+ vs isa.pica::+sh-output-mask+) 3)
       (pica-list-put ,isa.pica::+r-max-input-attr+ 1)
       (pica-list-put ,isa.pica::+r-vs-out-total+ 2)
       (pica-list-head ,isa.pica::+r-vs-out-map+ #x03020100 1 1)
       (pica-list-more #x0B0A0908)
       (pica-list-align)
       (pica-list-put ,isa.pica::+r-lighting-disable+ 1)
       nil)))

(define-pc-program pc-state-program)

;;; ---- the costs, from the models, when the presenter is built ------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pc-units (class) (or (cost-units (cost-class-entry (pica-cost-model) class)) 0)))
(defconstant +pc-pixel+ (pc-units :pixel))
(defconstant +pc-state+ (pc-units :state))
(defconstant +pc-setup+ (pc-units :setup))
(defconstant +pc-texel+ (pc-units :texel))
;; a triangle's list words: the vertices (3 x 2 attributes x 3 words, headers), the draw's end
(defconstant +pc-tri-words+ 40)

;;; ---- the memory's uploads and reads -------------------------------------------------------------

(declaim (type u8 *pc-raster*) (type (simple-array u16 (524288)) *pc-stage*)
         (type u32 *pc-want-x* *pc-want-y* *pc-want-w* *pc-want-h*))
(defparameter *pc-raster* 0)
(defvar *pc-stage* (make-array 524288 :element-type 'u16 :initial-element 0))
(defparameter *pc-want-x* 0)
(defparameter *pc-want-y* 0)
(defparameter *pc-want-w* 0)
(defparameter *pc-want-h* 0)

(defun present-raster-want-x () *pc-want-x*)
(defun present-raster-want-y () *pc-want-y*)
(defun present-raster-want-w () *pc-want-w*)
(defun present-raster-want-h () *pc-want-h*)

(defun pc-run ()
  "the list written so far, finished, run: by the PICA and in the presenter's copy of its registers"
  (let ((bytes (pica-list-finish 0)))
    (declare (type u32 bytes))
    (if (= bytes 0)
        (progn (pc-count +pc-list+) (setq *pc-force* 1))
        (let ((g0 *pc-gpu*))
          (declare (type u8 g0))
          (dotimes (i (ash bytes -2))
            (isa.pica:pica-write32 (+ +pc-list-at+ (* 4 i)) (aref *pica-list* i)))
          (when (= g0 1)
            (host-pica-flush +pc-list-at+ bytes)
            (host-pica-submit +pc-list-at+ bytes)
            (host-pica-wait))
          ;; the presenter's registers (with a PICA its triangles are not drawn again: PICA-TRIANGLES)
          (pica-cmd-run *pc-g* +pc-list-at+ bytes)))
    (pica-list-begin))
  nil)

(defun present-raster-open (width height)
  "the rasterizer's memory, WIDTH x HEIGHT 16-bit pixels -> 0, or negative: -1 no presenter, -2 more
   than 1024 x 512"
  (declare (type u32 width height))
  (cond ((= *pc-open* 0) -1)
        ((= *pc-raster* 1) 0)
        ((or (> width 1024) (> height 512)) -2)
        (t
         (pica-gpu-init *pc-g*)
         (pc-offset-said)
         (host-newline)
         (setq *pc-raster* 1 *pc-force* 1)
         (pica-list-begin)
         (pc-state-open)
         (pc-state-program)
         (pc-run)
         0)))

(defun present-raster-upload-begin (w h)
  "room for W x H pixels -> the byte offset to PUT16 them at (rows packed)"
  (declare (type u32 w h) (ignorable w h))
  0)

(defmacro present-raster-put16 (at v)
  "the pixel at byte offset AT of the room PRESENT-RASTER-UPLOAD-BEGIN gave"
  `(setf (aref *pc-stage* (logand (ash ,at -1) 524287)) (logand ,v #xFFFF)))

(defmacro pc-ps1-rgba (p)
  "a VRAM pixel (a1b5g5r5) as #xAABBGGRR: each channel's 5 bits at the top of its byte, the mask bit the alpha's top"
  `(let ((p ,p))
     (declare (type u32 p))
     (pica-rgba (ash (ldb (byte 5 0) p) 3) (ash (ldb (byte 5 5) p) 3) (ash (ldb (byte 5 10) p) 3)
                (ash (ldb (byte 1 15) p) 7))))

(defmacro pc-rgba-ps1 (c)
  `(let ((c ,c))
     (declare (type u32 c))
     (logior (ldb (byte 5 3) c) (ash (ldb (byte 5 11) c) 5) (ash (ldb (byte 5 19) c) 10) (ash (ldb (byte 1 31) c) 15))))

(defun present-raster-upload (x y w h at)
  "the pixels put at AT into the copy's rectangle (X, Y, W, H): the reference's own pixel writes
   (raster.lisp PR-PUT-COLOR), row Y at window row PC-ROW"
  (declare (type u32 x y w h at))
  (when (= *pc-raster* 1)
    (let ((base (ash at -1)))
      (declare (type u32 base))
      (dotimes (j h)
        (dotimes (i w)
          (isa.pica::pr-put-color *pc-g* (logand (+ x i) 1023) (pc-row (logand (+ y j) 511))
                                  (pc-ps1-rgba (aref *pc-stage* (logand (+ base (* j w) i) 524287))))))))
  nil)

(defmacro pc-get (x y)
  `(pc-rgba-ps1 (isa.pica::pr-get-color *pc-g* (logand ,x 1023) (pc-row (logand ,y 511)))))

(defun present-raster-read (x y w h)
  "the copy's rectangle read back -> 0, or -1; then (present-raster-get (* 2 i) 2) is pixel i, rows packed"
  (declare (type u32 x y w h))
  (if (or (= *pc-raster* 0) (> (* w h) 524288))
      -1
      (progn
        (dotimes (j h)
          (dotimes (i w)
            (setf (aref *pc-stage* (+ (* j w) i)) (pc-get (+ x i) (+ y j)))))
        0)))

(defun present-raster-get (at bytes)
  "the 16-bit pixel at byte offset AT of the last PRESENT-RASTER-READ (BYTES 2)"
  (declare (type u32 at bytes) (ignorable bytes))
  (aref *pc-stage* (logand (ash at -1) 524287)))

(defun present-raster-show (x y w h wide)
  "the copy's display area (X, Y, W x H; WIDE 1 24-bit) to the screen -> 0, or 1 when it cannot show it
   (24-bit: the copy holds 16-bit pixels, not the guest's bytes)"
  (declare (type u32 x y w h wide))
  (cond ((= *pc-raster* 0) 1)
        ((= wide 1) 1)
        (t
         (let ((sw (min w +pc-screen-w+)) (sh (min h +pc-screen-h+)))
           (declare (type u32 sw sh))
           (dotimes (j sh)
             (dotimes (i sw)
               (let ((c (isa.pica::pr-get-color *pc-g* (logand (+ x i) 1023) (pc-row (logand (+ y j) 511)))))
                 (declare (type u32 c))
                 (host-scr-put (+ (* j sw) i) (logior (logand c #xFFFFFF) #xFF000000)))))
           (pc-screen-out sw sh)
           0))))

;;; ---- the primitives ----------------------------------------------------------------------------

(defmacro px (g i field) `(gfx-ref ,g immediate ,i ,field))

(defun pc-attr (x y z w)
  "an immediate vertex's attribute: four floats as three float24 words"
  (declare (type single-float x y z w))
  (let ((fx (pica-f32->f24 (f32-bits x))) (fy (pica-f32->f24 (f32-bits y)))
        (fz (pica-f32->f24 (f32-bits z))) (fw (pica-f32->f24 (f32-bits w))))
    (declare (type u32 fx fy fz fw))
    (pica-list-head isa.pica::+r-default-attr-value+ (wrap 32 (logior (ash fw 8) (ash fz -16))) 2 1)
    (pica-list-more (wrap 32 (logior (ash fz 16) (ash fy -8))))
    (pica-list-more (wrap 32 (logior (ash fy 24) fx)))
    (pica-list-align))
  nil)

(defun pc-vertex (x y c)
  "an immediate vertex: the position (X, Y, 0, 1) and the colour #xAABBGGRR's bytes (R, G, B, A)"
  (declare (type s32 x y) (type u32 c))
  (pc-attr (float x 1.0) (float y 1.0) 0.0 1.0)
  (pc-attr (float (ldb (byte 8 0) c) 1.0) (float (ldb (byte 8 8) c) 1.0) (float (ldb (byte 8 16) c) 1.0)
           (float (ldb (byte 8 24) c) 1.0))
  nil)

(defmacro pc-colour (g i)
  "vertex I's colour: vertex 0's when flat, its low 3 bits 0 (the guest keeps the top 5 bits of a pixel's
   colour; the blend's search took that domain); its alpha 255 when the mask bit is forced, else 0"
  `(logior (ash (* 255 (gfx-ref ,g mask-bit force)) 24)
           (if (= (gfx-ref ,g raster shade-model) (gfx-code shade-model flat))
               (logand (px ,g 0 color) #xF8F8F8)
               (logand (px ,g ,i color) #xFFFFFF))))

(defun pc-geometry (g kind)
  "the primitive's triangles as immediate vertices: KIND 1 a triangle, 2 two (a quad's strip), 3 a line
   (two: line.lisp), 4 a rectangle"
  (declare (type gfx g) (type u8 kind))
  ;; a triangle list; immediate mode (default attribute index 15)
  (pica-list-put isa.pica::+r-topology+ 0)
  (pica-list-put isa.pica::+r-default-attr-index+ 15)
  (case kind
    (3
     ;; two triangles (line.lisp)
     (let ((c0 (pc-colour g 0)) (c1 (pc-colour g 1)))
       (declare (type u32 c0 c1))
       (present-line-triangles (px g 0 x) (px g 0 y) (px g 1 x) (px g 1 y))
       (dotimes (i 6)
         (pc-vertex (aref *line-x* i) (aref *line-y* i) (if (= (aref *line-end* i) 0) c0 c1)))))
    ((1 2)
     (pc-vertex (px g 0 x) (px g 0 y) (pc-colour g 0))
     (pc-vertex (px g 1 x) (px g 1 y) (pc-colour g 1))
     (pc-vertex (px g 2 x) (px g 2 y) (pc-colour g 2))
     (when (= kind 2)
       (pc-vertex (px g 1 x) (px g 1 y) (pc-colour g 1))
       (pc-vertex (px g 2 x) (px g 2 y) (pc-colour g 2))
       (pc-vertex (px g 3 x) (px g 3 y) (pc-colour g 3))))
    (t
     (let ((x0 (px g 0 x)) (y0 (px g 0 y)) (x1 (px g 1 x)) (y1 (px g 1 y)) (c (pc-colour g 0)))
       (declare (type s32 x0 y0 x1 y1) (type u32 c))
       (pc-vertex x0 y0 c) (pc-vertex x1 y0 c) (pc-vertex x0 y1 c)
       (pc-vertex x1 y0 c) (pc-vertex x1 y1 c) (pc-vertex x0 y1 c))))
  nil)

(defun pc-tri-approx (g a b c)
  "count triangle A B C of G's immediate vertices as approximate when an edge of it is inexact
   (GPU-EDGE-EXACT-P: no vertex offset gives its pixels)"
  (declare (type gfx g) (type u8 a b c))
  (let ((ok 1))
    (declare (type u8 ok))
    (dotimes (e 3)
      (let* ((i (case e (0 a) (1 b) (t c))) (j (case e (0 b) (1 c) (t a)))
             (ax (px g i x)) (ay (px g i y)) (bx (px g j x)) (by (px g j y)))
        (declare (type u8 i j) (type s32 ax ay bx by))
        (cond ((< ay by) (when (= (isa.psxgpu:gpu-edge-exact-p ax ay bx by) 0) (setq ok 0)))
              ((> ay by) (when (= (isa.psxgpu:gpu-edge-exact-p bx by ax ay) 0) (setq ok 0)))
              (t nil))))
    (when (= ok 0) (pc-count +pc-a-edge+)))
  nil)

(defun pc-refuse (why)
  "what the PICA does not draw: the CPU side (2)"
  (declare (type u8 why))
  (pc-count why)
  2)

(defun present-raster-draw (g)
  "the draw the state G holds (its immediate vertices, PRIMITIVE TOPOLOGY), planned -> 1 drawn by the
   PICA (or nothing to draw), 2 the CPU side: upload PRESENT-RASTER-WANT-*"
  (declare (type gfx g))
  (when (= *pc-raster* 0)
    (return-from present-raster-draw 0))
  (let* ((topology (gfx-ref g primitive topology)) (n (gfx-ref g immediate count))
         (kind (cond ((and (= topology (gfx-code topology triangle-list)) (>= n 3)) 1)
                     ((and (= topology (gfx-code topology triangle-strip)) (>= n 3)) (if (>= n 4) 2 1))
                     ((and (= topology (gfx-code topology line-list)) (>= n 2)) 3)
                     ((and (= topology (gfx-code topology rectangle-list)) (>= n 2)) 4)
                     (t 0)))
         (used (case kind (1 3) (2 4) (t 2)))
         (xmin 0) (xmax 0) (ymin 0) (ymax 0))
    (declare (type u8 kind used) (type s32 xmin xmax ymin ymax))
    (when (= kind 0)
      (pc-count +pc-topology+)
      (return-from present-raster-draw 0))
    ;; the rectangle the primitive may reach, in the scissor
    (setq xmin (px g 0 x) xmax (px g 0 x) ymin (px g 0 y) ymax (px g 0 y))
    (dotimes (i used)
      (setq xmin (min xmin (px g i x)) xmax (max xmax (px g i x))
            ymin (min ymin (px g i y)) ymax (max ymax (px g i y))))
    (when (or (>= (- xmax xmin) 1024) (>= (- ymax ymin) 512))
      (setq *pc-want-w* 0 *pc-want-h* 0)
      (return-from present-raster-draw (pc-refuse +pc-size+)))
    (let ((x0 (max xmin (gfx-ref g scissor 0 x))) (y0 (max ymin (gfx-ref g scissor 0 y)))
          (x1 (min xmax (- (+ (gfx-ref g scissor 0 x) (gfx-ref g scissor 0 width)) 1)))
          (y1 (min ymax (- (+ (gfx-ref g scissor 0 y) (gfx-ref g scissor 0 height)) 1))))
      (declare (type s32 x0 y0 x1 y1))
      (when (or (> x0 x1) (> y0 y1))
        (pc-count +pc-empty+)
        (return-from present-raster-draw 1))
      (setq *pc-want-x* x0 *pc-want-y* y0 *pc-want-w* (+ (- x1 x0) 1) *pc-want-h* (+ (- y1 y0) 1)))
    (cond ((/= (gfx-ref g raster rules) (gfx-code raster-rules psx-spans))
           (return-from present-raster-draw (pc-refuse +pc-rules+)))
          ((or (/= (gfx-ref g color-target 0 format) (texfmt-code a1b5g5r5))
               (/= (gfx-ref g attachment 0 address) 0) (/= (gfx-ref g attachment 0 pitch) 2048))
           (return-from present-raster-draw (pc-refuse +pc-target+)))
          ((= (gfx-ref g texture 0 enable) 1)
           (return-from present-raster-draw (pc-refuse +pc-textured+)))
          ((and (= (gfx-ref g raster dither) 1) (= (gfx-ref g raster shade-model) (gfx-code shade-model smooth)))
           (return-from present-raster-draw (pc-refuse +pc-dither+))))
    ;; the blend: the slot of its configuration, found when the presenter was built
    (let ((slot (pc-blend-slot g (if (= (gfx-ref g raster shade-model) (gfx-code shade-model flat)) 1 0))))
      (declare (type u8 slot))
      (cond ((= slot 255) (return-from present-raster-draw (pc-refuse +pc-blend+)))
            ((= slot 254) (return-from present-raster-draw (pc-refuse +pc-blend-none+))))
      (setq *pc-slot* slot))
    ;; the PICA's price against the CPU side's (its upload), both in thousandths of a GPU clock
    (let* ((tris (if (= kind 1) 1 2))
           ;; a line's length; a triangle's half its rectangle; a quad's or rectangle's all of it
           (pixels (if (= kind 3)
                       (+ 1 (max (- xmax xmin) (- ymax ymin)))
                       (ash (* (+ 1 (- xmax xmin)) (+ 1 (- ymax ymin)) (if (= kind 1) 1 2)) -1)))
           (pica (+ (* tris (+ +pc-setup+ (* +pc-tri-words+ +pc-state+))) (* pixels +pc-pixel+)))
           (cpu (* *pc-want-w* *pc-want-h* +pc-texel+)))
      (declare (type u64 tris pixels pica cpu))
      (when (< cpu pica)
        (return-from present-raster-draw (pc-refuse +pc-cheaper+))))
    ;; the PICA: the scissor in window coordinates (PC-ROW), the vertices, run
    (let ((sx (gfx-ref g scissor 0 x)) (sy (gfx-ref g scissor 0 y))
          (sw (gfx-ref g scissor 0 width)) (sh (gfx-ref g scissor 0 height)))
      (declare (type s32 sx sy sw sh))
      (setq sx (max 0 (min sx 1023)) sy (max 0 (min sy 511)))
      (setq sw (max 1 (min sw (- 1024 sx))) sh (max 1 (min sh (- 512 sy))))
      (pc-state-scissor sx (pc-scissor-y sy sh) sw sh))
    (pc-state-blend *pc-slot*)
    (setq *pc-force* 0)
    (pc-geometry g kind)
    (pc-run)
    (pc-count +pc-pica+)
    (case kind
      (1 (pc-tri-approx g 0 1 2))
      (2 (pc-tri-approx g 0 1 2) (pc-tri-approx g 1 2 3))
      (3 (pc-count +pc-a-line+))
      (t nil))
    (when (= (gfx-ref g raster shade-model) (gfx-code shade-model smooth)) (pc-count +pc-a-shade+))
    1))
