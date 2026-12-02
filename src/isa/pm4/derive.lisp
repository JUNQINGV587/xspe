;;;; derive.lisp - Liverpool's registers as the abstract graphics state, at each draw.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The registers are the GPU's state; before each draw and dispatch the
;;;; parts of the abstract state (src/core/gfx.lisp, docs/gfx.md) they make
;;;; up are derived from them, so a consumer of pm4-event reads GFX as it
;;;; reads the RSX's: the colour targets (CB_COLOR0..7: base, pitch, slice,
;;;; info, attrib; CB_TARGET_MASK), viewport 0 (PA_CL_VPORT_*), scissor 0
;;;; (the screen scissor), the topology (VGT_PRIMITIVE_TYPE), the programs
;;;; (SPI_SHADER_PGM_LO_VS/PS: the address >> 8), the index buffer and the
;;;; draw. Formats the core has no code for yet are 0 (TODO: GCN's data and
;;;; number formats in texfmt.lisp, docs/texfmt.md). Done so far: what a
;;;; draw's target, viewport and programs need; depth, stencil, blend,
;;;; cull and the vertex input (fetch shaders, V#) are to come.
;;;;
;;;; Field layouts from AMD's Sea Islands register reference as Mesa's
;;;; src/amd/common/sid.h spells them (CB_COLOR0_INFO: FORMAT [6:2],
;;;; NUMBER_TYPE [10:8], COMP_SWAP [12:11]; CB_COLOR0_ATTRIB: TILE_MODE_INDEX
;;;; [4:0]; CB_COLOR0_PITCH: TILE_MAX [10:0], pitch / 8 - 1;
;;;; CB_COLOR0_SLICE: TILE_MAX [21:0], pitch * height / 64 - 1;
;;;; PA_SC_SCREEN_SCISSOR_TL/BR: X [15:0], Y [31:16]; VGT_PRIMITIVE_TYPE
;;;; DI_PT_*) and shadPS4's src/video_core/amdgpu/regs_color.h [SHADPS4].

(in-package :isa.pm4)

(defconstant +cb-format-8-8-8-8+ #xA)

(defun lvp-target-pitch (lvp i)
  "colour target I's pitch in pixels"
  (declare (type lvp lvp) (type u32 i))
  (* 8 (+ 1 (ldb (byte 11 0) (pm4-reg lvp (+ +cb-color0-base+ (* i +cb-color-stride+) 1))))))

(defun lvp-target-height (lvp i)
  (declare (type lvp lvp) (type u32 i))
  (floor (* 64 (+ 1 (ldb (byte 22 0) (pm4-reg lvp (+ +cb-color0-base+ (* i +cb-color-stride+) 2)))))
         (lvp-target-pitch lvp i)))

(defun lvp-target-format (lvp i)
  "colour target I's format as a core texel format code, 0 when none or not known"
  (declare (type lvp lvp) (type u32 i))
  (let ((info (pm4-reg lvp (+ +cb-color0-base+ (* i +cb-color-stride+) 4))))
    (if (= (ldb (byte 5 2) info) +cb-format-8-8-8-8+)
        (texfmt-code gcn-8-8-8-8-unorm)
        0)))

(defun lvp-blend-factor (f)
  "a CB_BLEND*_CONTROL factor (BLEND_ZERO 0 .. as sid.h's V_028780_BLEND_*) as the canonical blend-factor"
  (declare (type u32 f))
  (case f
    (0 (gfx-code blend-factor zero)) (1 (gfx-code blend-factor one))
    (2 (gfx-code blend-factor src-color)) (3 (gfx-code blend-factor one-minus-src-color))
    (4 (gfx-code blend-factor src-alpha)) (5 (gfx-code blend-factor one-minus-src-alpha))
    (6 (gfx-code blend-factor dst-alpha)) (7 (gfx-code blend-factor one-minus-dst-alpha))
    (8 (gfx-code blend-factor dst-color)) (9 (gfx-code blend-factor one-minus-dst-color))
    (10 (gfx-code blend-factor src-alpha-saturate))
    (13 (gfx-code blend-factor constant-color)) (14 (gfx-code blend-factor one-minus-constant-color))
    (15 (gfx-code blend-factor src1-color)) (16 (gfx-code blend-factor one-minus-src1-color))
    (17 (gfx-code blend-factor src1-alpha)) (18 (gfx-code blend-factor one-minus-src1-alpha))
    (19 (gfx-code blend-factor constant-alpha)) (20 (gfx-code blend-factor one-minus-constant-alpha))
    (otherwise (gfx-code blend-factor one))))

(defun lvp-blend-op (f)
  "COMB_FCN: DST_PLUS_SRC 0, SRC_MINUS_DST 1, MIN 2, MAX 3, DST_MINUS_SRC 4"
  (declare (type u32 f))
  (case f
    (1 (gfx-code blend-op subtract)) (2 (gfx-code blend-op min)) (3 (gfx-code blend-op max))
    (4 (gfx-code blend-op reverse-subtract)) (otherwise (gfx-code blend-op add))))

(defun lvp-topology (prim)
  (declare (type u32 prim))
  (case prim
    (1 (gfx-code topology point-list)) (2 (gfx-code topology line-list)) (3 (gfx-code topology line-strip))
    (5 (gfx-code topology triangle-fan)) (6 (gfx-code topology triangle-strip))
    (#x13 (gfx-code topology quad-list))
    (otherwise (gfx-code topology triangle-list))))     ; 4, and the rectangle list (#x11): TODO

(defun pm4-derive (lvp)
  "the abstract state of LVP's draw from its registers"
  (declare (type lvp lvp))
  (let ((gfx (lvp-gfx lvp)) (mask (pm4-reg lvp +cb-target-mask+)) (n 0))
    (declare (type u32 mask n))
    (dotimes (i 8)
      (let ((base (pm4-reg lvp (+ +cb-color0-base+ (* i +cb-color-stride+)))))
        (when (and (/= base 0) (/= (ldb (byte 4 (* 4 i)) mask) 0))
          (setq n (+ i 1)))
        (setf (gs color-target i format) (if (= base 0) 0 (lvp-target-format lvp i))
              (gs attachment i address) (ash base 8)
              (gs attachment i pitch) (* 4 (lvp-target-pitch lvp i))
              (gs attachment i layout) (gfx-code texture-layout linear))
        ;; CB_BLENDi_CONTROL: ENABLE [30], SEPARATE_ALPHA [29], factors and functions; CB_TARGET_MASK's nibble
        (let* ((b (pm4-reg lvp (+ +cb-blend0-control+ i))) (sep (ldb (byte 1 29) b)))
          (setf (gs blend i enable) (ldb (byte 1 30) b)
                (gs blend i src-color) (lvp-blend-factor (ldb (byte 5 0) b))
                (gs blend i color-op) (lvp-blend-op (ldb (byte 3 5) b))
                (gs blend i dst-color) (lvp-blend-factor (ldb (byte 5 8) b))
                (gs blend i src-alpha) (lvp-blend-factor (ldb (byte 5 (if (= sep 1) 16 0)) b))
                (gs blend i alpha-op) (lvp-blend-op (ldb (byte 3 (if (= sep 1) 21 5)) b))
                (gs blend i dst-alpha) (lvp-blend-factor (ldb (byte 5 (if (= sep 1) 24 8)) b))
                (gs blend i write-mask) (ldb (byte 4 (* 4 i)) mask)))))
    (setf (gs color-target count) n
          (gs blend count) n
          ;; the rendering's size: target 0's (its pitch, its slice's rows)
          (gs pass width) (if (= n 0) 0 (lvp-target-pitch lvp 0))
          (gs pass height) (if (= n 0) 0 (lvp-target-height lvp 0)))
    (let ((x (bits-f32 (pm4-reg lvp +pa-cl-vport-xscale+))) (xo (bits-f32 (pm4-reg lvp (+ +pa-cl-vport-xscale+ 1))))
          (y (bits-f32 (pm4-reg lvp (+ +pa-cl-vport-xscale+ 2)))) (yo (bits-f32 (pm4-reg lvp (+ +pa-cl-vport-xscale+ 3))))
          (z (bits-f32 (pm4-reg lvp (+ +pa-cl-vport-xscale+ 4)))) (zo (bits-f32 (pm4-reg lvp (+ +pa-cl-vport-xscale+ 5)))))
      (setf (gs viewport count) 1
            (gs viewport 0 x) (- xo x) (gs viewport 0 width) (* 2.0 x)
            (gs viewport 0 y) (- yo y) (gs viewport 0 height) (* 2.0 y)
            (gs viewport 0 min-depth) zo (gs viewport 0 max-depth) (+ zo z)))
    (let ((tl (pm4-reg lvp +pa-sc-screen-scissor-tl+)) (br (pm4-reg lvp +pa-sc-screen-scissor-br+)))
      (setf (gs scissor count) 1
            (gs scissor 0 x) (ldb (byte 16 0) tl) (gs scissor 0 y) (ldb (byte 16 16) tl)
            (gs scissor 0 width) (max 0 (- (ldb (byte 16 0) br) (ldb (byte 16 0) tl)))
            (gs scissor 0 height) (max 0 (- (ldb (byte 16 16) br) (ldb (byte 16 16) tl)))))
    (setf (gs primitive topology) (lvp-topology (pm4-reg lvp +vgt-primitive-type+))
          (gs program vertex) (ash (logior (pm4-reg lvp +spi-shader-pgm-lo-vs+)
                                           (ash (ldb (byte 8 0) (pm4-reg lvp (+ +spi-shader-pgm-lo-vs+ 1))) 32))
                                   8)
          (gs program fragment) (ash (logior (pm4-reg lvp +spi-shader-pgm-lo-ps+)
                                             (ash (ldb (byte 8 0) (pm4-reg lvp (+ +spi-shader-pgm-lo-ps+ 1))) 32))
                                     8)
          (gs index address) (lvp-index-base lvp)
          (gs index type) (if (= (lvp-index-type lvp) 1) (gfx-code index-type uint32) (gfx-code index-type uint16))))
  nil)

(defun int-of (v)
  "V rounded down, or -1 when out of range"
  (declare (type single-float v))
  (if (and (< v 1.0e9) (> v -1.0e9)) (floor v) -1))

(defun pm4-trace-draw (lvp)
  "at --log 2: one line per draw: count, topology, programs, target 0, viewport, scissor"
  (declare (type lvp lvp))
  (when (>= *fmt-verbose* 2)
    (let ((gfx (lvp-gfx lvp)))
      (say 2 "pm4: draw " (udec (lvp-draws lvp)) " n " (udec (lvp-draw-count lvp)) " idx " (udec (lvp-draw-index lvp))
           " prim " (hex (pm4-reg lvp +vgt-primitive-type+) 1)
           " vs " (hex (gs program vertex) 8) " ps " (hex (gs program fragment) 8)
           " rt0 " (hex (gs attachment 0 address) 8) " " (udec (lvp-target-pitch lvp 0)) "x" (udec (lvp-target-height lvp 0))
           " info " (hex (pm4-reg lvp (+ +cb-color0-base+ 4)) 8) " tile " (udec (ldb (byte 5 0) (pm4-reg lvp (+ +cb-color0-base+ 5))))
           " mask " (hex (pm4-reg lvp +cb-target-mask+) 1)
           " vp " (dec (int-of (gs viewport 0 x))) " " (dec (int-of (gs viewport 0 y)))
           " " (dec (int-of (gs viewport 0 width))) " " (dec (int-of (gs viewport 0 height)))
           " sc " (udec (gs scissor 0 width)) "x" (udec (gs scissor 0 height)))))
  nil)
