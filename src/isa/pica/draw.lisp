;;;; draw.lisp - the PICA200's draws: vertex loaders, index buffers, the vertex shader, primitive assembly.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A draw (a write of TRIGGER_DRAW or TRIGGER_DRAW_INDEXED) or an
;;;; immediate-mode vertex (DEFAULT_ATTR_VALUE with index 15) runs the
;;;; geometry stage here, as Azahar's software path does [SCARLETNX]
;;;; (draw.c) [AZAHAR] (vertex_loader.cpp, primitive_assembly.cpp):
;;;;
;;;;   1. the vertex loaders: ATTR_BASE (in 16-byte units), the format of
;;;;      each of 12 attributes (byte, ubyte, short, float; 1-4 elements; a
;;;;      fixed attribute reads the default attributes), 12 loaders of 3
;;;;      words (offset; up to 12 components, each an attribute 0-11, or
;;;;      12-15 padding of 1-4 words; the stride), each element aligned to
;;;;      its size
;;;;   2. the index buffer (INDEX_ARRAY: an offset from the base, bit 31
;;;;      16-bit indices), or VERTEX_OFFSET + i without one
;;;;   3. the vertex shader (exec.lisp): inputs by the attribute map, the
;;;;      output registers by the output mask
;;;;   4. the output map: up to 7 output registers, each of 4 components
;;;;      a semantic of the 24 of a vertex (position, quaternion, colour,
;;;;      texture coordinates 0-2, tc0's w, view), the rest 1.0; colour
;;;;      as |c| clamped to 1
;;;;   5. the primitive assembler: lists, strips, fans; its state stays
;;;;      across draws until TOPOLOGY or RESTART is written
;;;;
;;;; The triangles land in the vertex batch (PG-BATCH: three vertices of
;;;; +PICA-VERTEX-WORDS+ f32 words each); a full batch, the end of a draw and
;;;; the end of immediate vertices give it to PICA-TRIANGLES with the
;;;; abstract state of the draw (derive.lisp). The geometry shader is not
;;;; described yet: a draw through it is refused by name and counted.

(in-package :isa.pica)

(declaim (notinline pica-triangles))
(defun pica-triangles (g b)
  "the triangles of B (PB-COUNT vertices) drawn with G's abstract state (PG-GFX): the presenter's (the machine
   defines this again); here they are only counted"
  (declare (type pica-gpu g) (type pica-batch b) (ignorable g))
  (setf (pb-triangles b) (wrap 32 (+ (pb-triangles b) (floor (pb-count b) 3))))
  nil)

;;; ---- the batch --------------------------------------------------------------------------------------

(defun pica-flush (g b)
  "give the batch's triangles to the presenter, the state derived; the batch empty"
  (declare (type pica-gpu g) (type pica-batch b))
  (when (> (pb-count b) 0)
    (pica-derive g)
    (pica-triangles g b)
    (setf (pg-draws g) (wrap 32 (+ (pg-draws g) 1)))
    (setf (pb-count b) 0))
  nil)

(defun pica-put-triangle (g b i0 i1 i2)
  "the triangle of the vertices at I0 I1 I2: 0, 1 the kept ones, 2 the vertex being formed"
  (declare (type pica-gpu g) (type pica-batch b) (type (unsigned-byte 2) i0 i1 i2))
  (when (>= (pb-count b) +pica-batch-vertices+) (pica-flush g b))
  (dotimes (k 3)
    (let ((i (case k (0 i0) (1 i1) (otherwise i2)))
          (at (* (+ (pb-count b) k) +pica-vertex-words+)))
      (dotimes (w +pica-vertex-words+)
        (setf (aref (pb-words b) (+ at w))
              (if (= i 2) (aref (pb-vertex b) w) (aref (pb-kept b) (+ (* i +pica-vertex-words+) w)))))))
  (setf (pb-count b) (+ (pb-count b) 3))
  nil)

(defun pica-keep (b slot)
  "the vertex being formed kept as the assembler's vertex SLOT"
  (declare (type pica-batch b) (type (unsigned-byte 1) slot))
  (dotimes (w +pica-vertex-words+)
    (setf (aref (pb-kept b) (+ (* slot +pica-vertex-words+) w)) (aref (pb-vertex b) w)))
  nil)

(defun pica-assemble-vertex (g b)
  "PrimitiveAssembler::SubmitVertex of the vertex being formed: lists every three vertices, strips and fans
   from the third on (topology 0 list, 1 strip, 2 fan, 3 the geometry shader's list)"
  (declare (type pica-gpu g) (type pica-batch b))
  (let ((topology (pg-asm-topology g)) (index (pg-asm-index g)))
    (if (or (= topology 0) (= topology 3))
        (if (< index 2)
            (progn (pica-keep b index) (setf (pg-asm-index g) (+ index 1)))
            (progn
              (setf (pg-asm-index g) 0)
              (if (and (= topology 3) (= (pg-asm-winding g) 1))
                  (progn (pica-put-triangle g b 1 0 2) (setf (pg-asm-winding g) 0))
                  (pica-put-triangle g b 0 1 2))))
        (progn
          (when (= (pg-asm-strip-ready g) 1) (pica-put-triangle g b 0 1 2))
          (pica-keep b (ldb (byte 1 0) index))
          (when (= index 1) (setf (pg-asm-strip-ready g) 1))
          (setf (pg-asm-index g) (if (= topology 1) (- 1 (ldb (byte 1 0) index)) 1)))))
  nil)

;;; ---- the vertex shader --------------------------------------------------------------------------

(defun pica-output-vertex (g b)
  "OutputVertex: the vertex unit's output registers (those of the output mask, in order) through the output
   map into the vertex being formed; colour |c| clamped to 1"
  (declare (type pica-gpu g) (type pica-batch b))
  (let* ((cpu (pg-vs g)) (mask (ldb (byte 16 0) (pg-reg g (+ +r-vs+ +sh-output-mask+))))
         (total (ldb (byte 3 0) (pg-reg g +r-vs-out-total+))) (n 0))
    (declare (type u32 n))
    (dotimes (w +pica-vertex-words+) (setf (aref (pb-vertex b) w) +f32-one+))
    (dotimes (reg 16)
      (when (logbitp reg mask)
        (when (< n total)
          (let ((map (pg-reg g (+ +r-vs-out-map+ n)))
                (base (+ (* 64 (pica-bank cpu)) (* 4 reg))))
            (dotimes (c 4)
              (let ((slot (ldb (byte 5 (* 8 c)) map)))
                (when (< slot +pica-vertex-words+)
                  (setf (aref (pb-vertex b) slot) (aref (pica-out cpu) (+ base c))))))))
        (setq n (+ n 1))))
    (dotimes (k 4)
      (let ((c (logand (aref (pb-vertex b) (+ 8 k)) #x7FFFFFFF)))
        (setf (aref (pb-vertex b) (+ 8 k)) (if (= (flt :f32 c +f32-one+) 1) c +f32-one+)))))
  nil)

(defun pica-shade-vertex (g b)
  "run the vertex program on its loaded inputs, the result the vertex being formed, then assemble it"
  (declare (type pica-gpu g) (type pica-batch b))
  (let ((cpu (pg-vs g)))
    (pica-run cpu (ldb (byte 16 0) (pg-reg g (+ +r-vs+ +sh-main-offset+))) +pica-shader-limit+)
    (when (= (pica-exc cpu) +exc-unsupported+) (pica-refuse g +gwhy-shader+))
    (pica-output-vertex g b)
    (pica-assemble-vertex g b))
  nil)

(defun pica-load-input (g attr v)
  "attribute ATTR's vec4 V into the input register the vertex unit's attribute map gives it"
  (declare (type pica-gpu g) (type u32 attr) (type vec4 v))
  (let* ((lo (pg-reg g (+ +r-vs+ +sh-attr-map-low+))) (hi (pg-reg g (+ +r-vs+ +sh-attr-map-high+)))
         (reg (if (< attr 8) (ldb (byte 4 (* 4 attr)) lo) (ldb (byte 4 (* 4 (- attr 8))) hi))))
    (pica-set-input (pg-vs g) reg v))
  nil)

;;; ---- the vertex loaders -------------------------------------------------------------------------

(defun pica-element-bytes (format)
  "the bytes of an element of attribute format FORMAT (0 byte, 1 ubyte, 2 short, 3 float)"
  (declare (type (unsigned-byte 2) format))
  (case format (3 4) (2 2) (otherwise 1)))

(defun pica-attr-format (g attr)
  "attribute ATTR's 4 format bits: type (bits 0-1), elements - 1 (bits 2-3)"
  (declare (type pica-gpu g) (type u32 attr))
  (if (< attr 8)
      (ldb (byte 4 (* 4 attr)) (pg-reg g +r-attr-format-lo+))
      (ldb (byte 4 (* 4 (- attr 8))) (pg-reg g +r-attr-format-hi+))))

(defun pica-attr-fixed-p (g attr)
  "1 when attribute ATTR reads the default attributes (12-15 always)"
  (declare (type pica-gpu g) (type u32 attr))
  (if (or (>= attr 12) (logbitp attr (ldb (byte 12 16) (pg-reg g +r-attr-format-hi+)))) 1 0))

(defun pica-attr-place (g attr)
  "where attribute ATTR lies: (loader << 16) | its offset inside a vertex of that loader; #xFFFFFFFF in none.
   Each element aligned to its size, padding components 12-15 word aligned [SCARLETNX] (loader_setup)"
  (declare (type pica-gpu g) (type u32 attr))
  (dotimes (n 12)
    (let* ((at (+ +r-attr-loaders+ (* 3 n)))
           (lo (pg-reg g (+ at 1))) (hi (pg-reg g (+ at 2)))
           (count (min 12 (ldb (byte 4 28) hi))) (offset 0))
      (declare (type u32 offset))
      (dotimes (c count)
        (let ((a (if (< c 8) (ldb (byte 4 (* 4 c)) lo) (ldb (byte 4 (* 4 (- c 8))) hi))))
          (if (< a 12)
              (let* ((f (pica-attr-format g a)) (align (pica-element-bytes (ldb (byte 2 0) f))))
                (setq offset (* (floor (+ offset align -1) align) align))
                (when (= a attr) (return-from pica-attr-place (logior (ash n 16) offset)))
                (setq offset (+ offset (* align (+ 1 (ldb (byte 2 2) f))))))
              (setq offset (+ (* (floor (+ offset 3) 4) 4) (* 4 (- a 11)))))))))
  #xFFFFFFFF)

(defun pica-element (format pa)
  "an element of FORMAT at physical PA as f32 bits"
  (declare (type (unsigned-byte 2) format) (type u32 pa))
  (let* ((word (pica-read32 (logand pa (lognot 3)))) (shift (* 8 (logand pa 3))))
    (case format
      (0 (let ((x (ldb (byte 8 shift) word))) (int-to-f :f32 :rne (the s32 (if (>= x 128) (- x 256) x)))))
      (1 (int-to-f :f32 :rne (the s32 (ldb (byte 8 shift) word))))
      (2 (let ((x (if (= shift 24)
                      (logior (ldb (byte 8 24) word) (ash (ldb (byte 8 0) (pica-read32 (+ pa 1))) 8))
                      (ldb (byte 16 shift) word))))
           (int-to-f :f32 :rne (the s32 (if (>= x 32768) (- x 65536) x)))))
      (otherwise (if (= shift 0) word
                     (logior (ash word (- shift)) (ldb (byte 32 0) (ash (pica-read32 (+ (logand pa (lognot 3)) 4)) (- 32 shift)))))))))

(defun pica-load-vertex (g vertex)
  "the inputs of vertex VERTEX: each attribute up to the input count from its loader or the defaults"
  (declare (type pica-gpu g) (type u32 vertex))
  (let ((base (* 16 (ldb (byte 28 1) (pg-reg g +r-attr-base+))))
        (total (+ 1 (ldb (byte 4 28) (pg-reg g +r-attr-format-hi+)))))
    (dotimes (i total)
      (if (= (pica-attr-fixed-p g i) 1)
          (let ((d (* 4 i)))
            (pica-load-input g i (vec4-bits (aref (pg-default-attr g) d) (aref (pg-default-attr g) (+ d 1))
                                            (aref (pg-default-attr g) (+ d 2)) (aref (pg-default-attr g) (+ d 3)))))
          (let ((place (pica-attr-place g i)))
            (when (/= place #xFFFFFFFF)
              (let* ((n (ldb (byte 16 16) place)) (at (+ +r-attr-loaders+ (* 3 n)))
                     (stride (ldb (byte 8 16) (pg-reg g (+ at 2))))
                     (f (pica-attr-format g i)) (type (ldb (byte 2 0) f)) (elements (+ 1 (ldb (byte 2 2) f)))
                     (size (pica-element-bytes type))
                     (pa (wrap 32 (+ base (ldb (byte 28 0) (pg-reg g at)) (ldb (byte 16 0) place) (* stride vertex))))
                     (x (pica-element type pa))
                     (y (if (> elements 1) (pica-element type (wrap 32 (+ pa size))) 0))
                     (z (if (> elements 2) (pica-element type (wrap 32 (+ pa (* 2 size)))) 0))
                     (w (if (> elements 3) (pica-element type (wrap 32 (+ pa (* 3 size)))) +f32-one+)))
                (pica-load-input g i (vec4-bits x y z w))))))))
  nil)

;;; ---- draws --------------------------------------------------------------------------------------

(defun pica-draw (g indexed)
  "a draw of NUM_VERTICES vertices, through the index buffer when INDEXED is 1. A draw through the geometry
   shader is refused (counted); an index buffer outside memory draws nothing"
  (declare (type pica-gpu g) (type (unsigned-byte 1) indexed))
  (when (/= (ldb (byte 2 0) (pg-reg g +r-use-gs+)) 0)
    (pica-refuse g +gwhy-geometry+)
    (return-from pica-draw nil))
  (let* ((b (pg-batch g))
         (base (* 16 (ldb (byte 28 1) (pg-reg g +r-attr-base+))))
         (info (pg-reg g +r-index-array+))
         (indices (wrap 32 (+ base (ldb (byte 28 0) info))))
         (wide (ldb (byte 1 31) info)))
    (setf (pg-gfx-indexed g) indexed (pg-gfx-vertices g) (pg-reg g +r-num-vertices+))
    (dotimes (i (pg-reg g +r-num-vertices+))
      (let ((vertex (if (= indexed 1)
                        (if (= wide 1)
                            (let ((pa (wrap 32 (+ indices (* 2 i)))))
                              (ldb (byte 16 (* 8 (logand pa 2))) (pica-read32 (logand pa (lognot 3)))))
                            (let ((pa (wrap 32 (+ indices i))))
                              (ldb (byte 8 (* 8 (logand pa 3))) (pica-read32 (logand pa (lognot 3))))))
                        (wrap 32 (+ i (pg-reg g +r-vertex-offset+))))))
        (pica-load-vertex g vertex)
        (pica-shade-vertex g b)))
    (pica-flush g b))
  nil)

(defun pica-default-attr-word (g value)
  "a word of DEFAULT_ATTR_VALUE: three make a float24 vec4, a default attribute at the index (which advances), or
   with index 15 an immediate vertex's next input; the last input runs the vertex"
  (declare (type pica-gpu g) (type u32 value))
  (let ((q (pg-imm-queue g)) (n (pg-imm-queued g)))
    (setf (aref q n) value)
    (if (< n 2)
        (setf (pg-imm-queued g) (+ n 1))
        (let ((v (pica-unpack q 0)) (index (pg-reg g +r-default-attr-index+)))
          (setf (pg-imm-queued g) 0)
          (cond
            ((> index 15) nil)                                    ; an invalid index: ignored
            ((< index 15)
             (let ((d (* 4 index)))
               (setf (aref (pg-default-attr g) d) (lane 32 v 0) (aref (pg-default-attr g) (+ d 1)) (lane 32 v 1)
                     (aref (pg-default-attr g) (+ d 2)) (lane 32 v 2) (aref (pg-default-attr g) (+ d 3)) (lane 32 v 3)
                     (pg-reg g +r-default-attr-index+) (+ index 1))))
            (t
             (let ((a (pg-imm-attr g)))
               (pica-load-input g a v)
               (if (< a (ldb (byte 4 0) (pg-reg g +r-max-input-attr+)))
                   (setf (pg-imm-attr g) (+ a 1))
                   (progn
                     (setf (pg-imm-attr g) 0)
                     (if (/= (ldb (byte 2 0) (pg-reg g +r-use-gs+)) 0)
                         (pica-refuse g +gwhy-geometry+)
                         (progn
                           (setf (pg-imm-given g) 1 (pg-imm-reset g) 0
                                 (pg-imm-vertices g) (wrap 32 (+ (pg-imm-vertices g) 1)))
                           (pica-shade-vertex g (pg-batch g))))))))))))
  nil)

(defun pica-vertices-end (g)
  "the immediate vertices given so far drawn, with the state they were given in"
  (declare (type pica-gpu g))
  (setf (pg-imm-given g) 0 (pg-gfx-indexed g) 0 (pg-gfx-vertices g) 0)
  (pica-flush g (pg-batch g))
  nil)
