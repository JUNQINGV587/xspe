;;;; state.lisp - the RSX machine: registers, abstract state, memory windows, the FIFO's own state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RSX's state is its method registers (the last value written to each
;;;; of the 16384 method addresses), the abstract graphics state the methods
;;;; derive from them (GFX, src/core/gfx.lisp), and what the registers cannot
;;;; hold: the transform program and constants, the call return address, the
;;;; draw being collected between SET_BEGIN_END methods.
;;;;
;;;; Memory. The RSX addresses memory by offset within a location:
;;;;   local (CELL_GCM_LOCATION_LOCAL 0, DMA object #xFEED0000)  RSX local
;;;;     memory, at LOCAL-BASE (#xC0000000) in the guest's address space
;;;;   main (CELL_GCM_LOCATION_MAIN 1, DMA object #xFEED0001)  main memory
;;;;     through the IO map; the HLE maps IO offset 0 at IO-BASE, linearly
;;;;   semaphores (#x66606660 read/write, #x66616661 read)  the label area
;;;;     at LABEL-BASE; reports (#x66626660) at LABEL-BASE + #x1400
;;;; The FIFO's GET and PUT are IO offsets. CONTROL is the effective address
;;;; of the CellGcmControl registers: PUT at +0, GET at +4, REF at +8.

(in-package :lps3.rsx)

(defconstant +rsx-running+ 0)
(defconstant +rsx-idle+ 1)           ; GET reached PUT
(defconstant +rsx-spin+ 2)           ; a jump to itself: waiting for the PPU to patch it
(defconstant +rsx-blocked+ 3)        ; a semaphore acquire that does not hold yet
(defconstant +rsx-limit+ 4)          ; the command budget of RSX-RUN ran out
(defconstant +rsx-error+ 5)          ; an invalid command, a call within a call, a return without one

(defmacro rsx-program-words () 2176)    ; 544 transform instructions of 4 words
(defmacro rsx-constant-words () 1872)   ; 468 transform constants of 4 words

(defstruct (rsx (:conc-name rsx-))
  (gfx (make-gfx) :type gfx)
  (regs (make-array 16384 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16384)))
  ;; memory windows, set by the HLE (cellGcmSys)
  (io-base 0 :type u32)
  (io-size 0 :type u32)
  (local-base #xC0000000 :type u32)
  (control 0 :type u32)
  (label-base 0 :type u32)
  ;; the command processor
  (status 0 :type u8)
  (call-return 3 :type u32)             ; 3: no call in progress
  (commands 0 :type u32)                ; commands processed
  ;; the draw being collected between SET_BEGIN_END(primitive) and SET_BEGIN_END(0)
  (draw-open 0 :type u1)
  (draw-kind 0 :type u8)
  (draw-first 0 :type u32)
  (draw-count 0 :type u32)
  ;; the transform (vertex) program engine
  (program (make-array 2176 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (2176)))
  (program-uploads 0 :type u32)         ; words uploaded so far: part of the program's identity
  (constants (make-array 1872 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (1872)))
  ;; display and transfers
  (flips 0 :type u32)
  (flip-buffer 0 :type u32)
  (transfers 0 :type u32))

(defun rsx-io (rsx offset)
  "the effective address of IO offset OFFSET"
  (declare (type rsx rsx) (type u32 offset))
  (wrap 32 (+ (rsx-io-base rsx) offset)))

(defun rsx-address (rsx location offset)
  "the effective address of OFFSET in LOCATION (a CELL_GCM_LOCATION_ or a DMA object), 0 if unknown"
  (declare (type rsx rsx) (type u32 location offset))
  (case location
    ((0 #xFEED0000) (wrap 32 (+ (rsx-local-base rsx) offset)))
    ((1 #xFEED0001) (rsx-io rsx offset))
    ((#x66606660 #x66616661) (wrap 32 (+ (rsx-label-base rsx) offset)))
    (#x66626660 (wrap 32 (+ (rsx-label-base rsx) #x1400 offset)))
    (otherwise 0)))

(defun rsx-bit (value bit)
  "1 when bit BIT of VALUE is set"
  (declare (type u32 value) (type u8 bit))
  (ldb (byte 1 bit) value))

(defun rsx-unorm8 (value shift)
  "the byte of VALUE at SHIFT as a float in [0, 1]"
  (declare (type u32 value) (type u8 shift))
  (/ (float (ldb (byte 8 shift) value) 1.0) 255.0))
