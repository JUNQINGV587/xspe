;;;; cmd.lisp - the PICA200's command processor: a command list of our own run, its state and its draw checked.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The list sets up a vertex shader (MOV o0, v0; MOV o1, v1; END) through
;;;; the program and descriptor upload registers, a float32 and a float24
;;;; uniform, two vertex attributes in one loader (3 floats, 4 ubytes), the
;;;; output map (o0 the position, o1 the colour), and draws three vertices;
;;;; then the masked and consecutive writes, the TEV registers, the
;;;; interrupt that stops the list. The values come from the register
;;;; meanings in regs.lisp, cmd.lisp and draw.lisp. The format helpers
;;;; (tiles, pixels, ETC1) are checked on values worked out by hand.

(in-package :isa.pica)

(defconstant +list+ #x100000)
(defconstant +vbuf+ #x200000)
(defvar *words* nil)
(defun put (&rest ws) (setq *words* (append *words* ws)))
(defun cmd (id value &key (mask 15) more group)
  "a command: VALUE to ID, then MORE values (to ID again, or with GROUP to the next registers), padded"
  (put value (logior id (ash mask 16) (ash (length more) 20) (if group (ash 1 31) 0)))
  (apply #'put more)
  (when (oddp (length more)) (put 0)))
(defun load-words (at words)
  (loop for w in words for i from 0 do (mem-write 32 (+ at (* 4 i)) w :le)))

(defvar *g* (make-pica-gpu))
(pica-gpu-init *g*)

;; the vertices: (x y z) floats then (r g b a) ubytes, 16 bytes each
(load-words +vbuf+
            (list (f 1) (f 2) (f 3) #x01000100
                  (f -4) (f 5) (f 0.5) #x01010101
                  (f 7) (f -8) (f 9) #x02000000))

(let ((prog (list (pica-assemble 'mov :dest 0 :src1 0 :src2 0 :desc 0)
                  (pica-assemble 'mov :dest 1 :src1 1 :src2 0 :desc 0)
                  (pica-assemble 'end))))
  (cmd (+ +r-vs+ +sh-program-offset+) 0)
  (cmd (+ +r-vs+ +sh-program-word+) (first prog) :more (rest prog))
  (cmd (+ +r-vs+ +sh-opdesc-offset+) 0)
  (cmd (+ +r-vs+ +sh-opdesc-word+) (pica-opdesc-word)))
;; c5 = (1 2 3 4) as float32 (x last); c6 = (0.5 ...) as float24 words
(cmd (+ +r-vs+ +sh-uniform-setup+) (logior 5 (ash 1 31)))
(cmd (+ +r-vs+ +sh-uniform-value+) (f 4) :more (list (f 3) (f 2) (f 1)))
(cmd (+ +r-vs+ +sh-uniform-setup+) 6)
;; float24 0.5 = #x3E0000; w z y x packed: w0 = w<<8 | z>>16, w1 = z<<16 | y>>8, w2 = y<<24 | x
(let ((h #x3E0000))
  (cmd (+ +r-vs+ +sh-uniform-value+) (logior (ash h 8) (ash h -16))
       :more (list (ldb (byte 32 0) (logior (ash h 16) (ash h -8))) (ldb (byte 32 0) (logior (ash h 24) h)))))
;; inputs, outputs
(cmd (+ +r-vs+ +sh-input-config+) 1)
(cmd (+ +r-vs+ +sh-attr-map-low+) #x10)
(cmd (+ +r-vs+ +sh-output-mask+) 3)
(cmd +r-max-input-attr+ 1)
(cmd +r-vs-out-total+ 2)
(cmd +r-vs-out-map+ #x03020100 :more (list #x0B0A0908) :group t)
;; the loader
(cmd +r-attr-base+ (floor +vbuf+ 8))
(cmd +r-attr-format-lo+ #xDB :more (list #x10000000) :group t)
(cmd +r-attr-loaders+ 0 :more (list #x10 #x20100000) :group t)
(cmd +r-lighting-disable+ 1)
;; the draw
(cmd +r-topology+ 0)
(cmd +r-num-vertices+ 3)
(cmd +r-vertex-offset+ 0)
(cmd +r-draw+ 1)
;; masks, consecutive writes, the combiner, the frame buffer
(cmd +r-fog-color+ #xFFFFFFFF :mask 5)
(cmd +r-tev0+ #x00030E03 :more (list #x00000010 #x00010001 #x80402010 #x00010002) :group t)
(cmd +r-fog-mode+ #x00001100)
(cmd +r-fb-size+ (logior 240 (ash 399 12)))
(cmd +r-fb-color-format+ (ash 3 16))
(cmd +r-fb-color-addr+ (floor #x18000000 8))
(cmd +r-om-depth-color+ (logior 1 (ash 4 4) (ash #xF 8) (ash 1 12)))
(cmd +r-fb-depth-write+ 3)
(cmd +r-fb-color-write+ 15)
(cmd +r-fb-depth-format+ 3)
;; another draw of the same vertices, then the interrupt that stops the list
(cmd +r-draw+ 1)
(cmd +r-irq-request+ #x00000078)
(cmd #x002 #xAB)

(load-words +list+ *words*)
(check "list result" (pica-cmd-run *g* +list+ (* 4 (length *words*))) +pica-ok+)
(check "P3D raised" (pg-irq *g*) (ash 1 5))
(check "stopped at the interrupt" (pg-reg *g* 2) 0)
(check "two draws" (pg-draws *g*) 2)
(check "two triangles" (pb-triangles (pg-batch *g*)) 2)
(check "program" (aref (pica-code (pg-vs *g*)) 2) (pica-assemble 'end))
(check "program shared with the GS" (aref (pica-code (pg-gs *g*)) 1) (aref (pica-code (pg-vs *g*)) 1))
(check "program offset advanced" (pg-reg *g* (+ +r-vs+ +sh-program-offset+)) 3)
(check "c5 float32" (floats (pica-unif-ref (pg-vs *g*) 5)) '(1.0 2.0 3.0 4.0))
(check "c6 float24" (floats (pica-unif-ref (pg-vs *g*) 6)) '(0.5 0.5 0.5 0.5))
(check "c5 shared" (floats (pica-unif-ref (pg-gs *g*) 5)) '(1.0 2.0 3.0 4.0))
(check "uniform index advanced" (ldb (byte 7 0) (pg-reg *g* (+ +r-vs+ +sh-uniform-setup+))) 7)
(check "masked write" (pg-reg *g* +r-fog-color+) #x00FF00FF)
(check "consecutive writes" (pg-reg *g* (+ +r-tev0+ 4)) #x00010002)

;; the last batch's vertices: position and colour (|c| clamped to 1), the rest 1.0
(let ((w (pb-words (pg-batch *g*))))
  (flet ((vf (v k) (bits-f32 (aref w (+ (* v +pica-vertex-words+) k)))))
    (check "v0 position" (loop for k below 4 collect (vf 0 k)) '(1.0 2.0 3.0 1.0))
    (check "v1 position" (loop for k below 4 collect (vf 1 k)) '(-4.0 5.0 0.5 1.0))
    (check "v0 colour" (loop for k from 8 below 12 collect (vf 0 k)) '(0.0 1.0 0.0 1.0))
    (check "v2 colour clamped" (loop for k from 8 below 12 collect (vf 2 k)) '(0.0 0.0 0.0 1.0))
    (check "v2 tc0 unset" (vf 2 12) 1.0)))

;; the state derived for the draw
(let ((gfx (pg-gfx *g*)))
  (check "pass" (list (gs pass width) (gs pass height)) '(240 400))
  (check "colour format RGB565" (gs color-target 0 format) (texfmt-code pica-c-rgb565))
  (check "colour address" (gs attachment 0 address) #x18000000)
  (check "depth D24S8" (gs depth-target format) (texfmt-code pica-d24s8))
  (check "depth test" (list (gs depth test) (gs depth write) (gs depth compare))
         (list 1 1 (gfx-code compare-op less)))
  (check "stage 0 sources" (list (gs env-stage 0 color-source0) (gs env-stage 0 color-source1)
                                 (gs env-stage 0 color-source2))
         (list (gfx-code env-source texture0) (gfx-code env-source shade) (gfx-code env-source constant)))
  (check "stage 0 operands" (list (gs env-stage 0 color-operand0) (gs env-stage 0 color-operand1))
         (list (gfx-code env-operand color) (gfx-code env-operand one-minus-color)))
  (check "stage 0 ops" (list (gs env-stage 0 color-op) (gs env-stage 0 alpha-op))
         (list (gfx-code env-op modulate) (gfx-code env-op modulate)))
  (check "stage 0 constant, scales" (list (gs env-stage 0 constant) (gs env-stage 0 color-scale)
                                          (gs env-stage 0 alpha-scale))
         (list #x80402010 4 2))
  (check "buffer updates" (list (gs env-stage 0 buffer-color) (gs env-stage 0 buffer-alpha)
                                (gs env-stage 1 buffer-color))
         '(1 1 0)))

;; tiles, pixels, ETC1
(check "morton (3, 5)" (pica-morton8 3 5) 39)
(check "tile8 offset" (pica-tile8-offset 11 13 16 4) (* 4 (+ 39 64 (* 8 16))))
(dotimes (n 5)
  (let ((c (pica-rgba #xF8 #xFC #x08 #xFF)))
    (check (format nil "pixel ~D round trip" n) (pica-pixel-decode n (pica-pixel-encode n c))
           (case n (1 (pica-rgba #xF8 #xFC #x08 #xFF)) (2 (pica-rgba #xFF #xFF #x08 #xFF))
             (3 (pica-rgba #xFF #xFF #x08 #xFF)) (4 (pica-rgba #xFF #xFF #x00 #xFF)) (t c)))))
(check "etc1 individual" (pica-etc1 #x88888800 0 1 2) #x8A8A8A)
(check "etc1 negated" (pica-etc1 #x88888800 (ash 1 (+ 16 6)) 1 2) #x868686)
;; an RGBA8 texture of one tile: texel (x, y) is the word at 4 * morton
(load-words #x300000 (loop for i below 64 collect (logior #x11223300 i)))
(check "texel RGBA8" (pica-texel #x300000 8 0 3 5) (pica-rgba #x11 #x22 #x33 39))

(format t "pica_cmd: ~D checks passed~%" *checks*)
