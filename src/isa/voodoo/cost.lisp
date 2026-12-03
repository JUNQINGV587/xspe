;;;; cost.lisp - what the Voodoo's work costs, in its graphics clocks: the build model's figures.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (Fractions as decimals: the reader has no ratios.) The unit is one graphics clock of the build's model (model/<model>.lisp :clock-mhz). A row:
;;;; (class (:x latency cost nil nil source)), COST the clocks per item:
;;;;
;;;;   :pixel     a triangle pixel through the pipeline: 1 ([SST1] 2: "1 pixel per clock",
;;;;              50 Mpixels/s at 50 MHz; [V2SPEC] 2: 75 Mpixels/s at 75 MHz), texturing on
;;;;              every TMU included (each TMU has its own pipeline, [SST1] 3)
;;;;   :fill      a FASTFILL pixel: 1/2 ([SST1] 2, 3.3: two pixels a clock; [V2SPEC] 2: 150
;;;;              Mpixels/s)
;;;;   :setup     a triangle's setup: 7, 16 with subpixel correction ([SST1] 5.16, bit 26)
;;;;   :state     a register write: one FIFO entry. AN OPEN GAP (refs.md [VDGAPS]): not
;;;;              measured, and neither specification gives a figure; set to 1 clock (the FBI takes one entry a clock), so a state change
;;;;              is cheap against any draw, as the specifications' advice to batch by state
;;;;              ([SST1] 3) is about the CPU's PCI writes, not the card
;;;;   :pci-write one 32-bit PCI write of the host, in graphics clocks: the 33 MHz bus's clock,
;;;;              50/33 or 75/33 clocks, a write a bus clock at best ([SST1] 3.1, the PCI bus)
;;;;   :swap      a buffer swap: waits for the vertical retrace when swapbufferCMD bit 0 asks
;;;;              ([SST1] 5.24); counted as 0 here (the frame's time, not the card's work)
;;;;   :texel-download a texel written through the texture window: one PCI write of two 16-bit
;;;;              texels, half a :pci-write each
;;;;
;;;; The measured table of [SST1] 2 (Ktriangles/s by size and mode) agrees: 1000-pixel textured
;;;; triangles at 43 K/s are 43 Mpixels/s, 86% of the peak; the small ones are setup bound
;;;; (10 pixels: 1911 K/s flat, 26 clocks a triangle). [V2SPEC] 2's table is empty.

(in-package :isa.voodoo)

(defmacro define-vd-cost-model ()
  "the build's model's cost model: the SST-1's or the Voodoo2's"
  (if (string= (symbol-name (isa-model 'voodoo)) "SST1")
   '(defcostmodel voodoo-sst1 :isa :voodoo :role :gpu :unit :clock
     :doc "3dfx Voodoo Graphics at 50 MHz: graphics clocks per pixel, triangle, register write"
     :props (:clock-mhz 50 :pixels-per-clock 1 :fill-pixels-per-clock 2)
     :rows ((:pixel (:x nil 1 nil nil :sst1-2)) (:fill (:x nil 0.5 nil nil :sst1-2))
            (:setup (:x 7 7 nil nil :sst1-5.16)) (:setup-subpixel (:x 16 16 nil nil :sst1-5.16))
            (:state (:x nil 1 nil nil :unverified)) (:pci-write (:x nil 1.515 nil nil :sst1-3.1))
            (:swap (:x nil 0 nil nil :sst1-5.24)) (:texel-download (:x nil 0.758 nil nil :sst1-3.1))))
   '(defcostmodel voodoo-v2 :isa :voodoo :role :gpu :unit :clock
     :doc "3dfx Voodoo2 at 75 MHz: graphics clocks per pixel, triangle, register write"
     :props (:clock-mhz 75 :pixels-per-clock 1 :fill-pixels-per-clock 2)
     :rows ((:pixel (:x nil 1 nil nil :v2-2)) (:fill (:x nil 0.5 nil nil :v2-2))
            (:setup (:x 7 7 nil nil :sst1-5.16)) (:setup-subpixel (:x 16 16 nil nil :sst1-5.16))
            (:state (:x nil 1 nil nil :unverified)) (:pci-write (:x nil 2.273 nil nil :sst1-3.1))
            (:swap (:x nil 0 nil nil :sst1-5.24)) (:texel-download (:x nil 1.136 nil nil :sst1-3.1))))))
(define-vd-cost-model)

(defparameter *vd-cost-classes*
  '((:draw . :setup) (:fill . :fill) (:swap . :swap) (:state . :state))
  "a DEFVD's cost class -> the cost model's class of one instruction")

(defun vd-cost (register &key (pixels 0))
  "the cost of one write of REGISTER (a DEFVD) drawing PIXELS pixels, in core's cost units:
   thousandths of a clock (COST-UNITS)"
  (let* ((sem (or (vd-sem register) (error "no DEFVD ~A" register)))
         (model (if (string= (symbol-name (isa-model 'voodoo)) "SST1") 'voodoo-sst1 'voodoo-v2))
         (class (cdr (assoc (second sem) *vd-cost-classes*)))
         (one (cost-units (cost-class-entry model class))))
    (+ one (* pixels (cost-units (cost-class-entry model (if (eq class :fill) :fill :pixel)))))))
