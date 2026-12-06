;;;; pusher.lisp - push buffers the test makes, through the PFIFO DMA pusher into the Kelvin class.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The test builds a channel as a driver does ([XEMU] pfifo.c, pgraph.c read
;;;; for facts): a RAMHT in PRAMIN with the Kelvin object and a DMA object, a
;;;; push buffer DMA object, the channel in DMA mode. Each push buffer is
;;;; assembled at compile time (NV2A-ASSEMBLE) into a test RAM. The lines print
;;;; what the hardware does by [XEMU] (in parentheses) and what the description
;;;; did.

(in-package :isa.nv2a)

(declaim (type (simple-array (unsigned-byte 32) (262144)) *ram*))
(defvar *ram* (make-array 262144 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type nv2a *g*))
(defvar *g* (make-nv2a))
(declaim (type (simple-array (unsigned-byte 32) (4)) *seen*))
(defvar *seen* (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0))

;; the machine's hooks: 1 MiB of RAM at physical 0
(defun nv2a-ram-read32 (address)
  (declare (type u32 address))
  (aref *ram* (logand (ash address -2) 262143)))
(defun nv2a-ram-write32 (address value)
  (declare (type u32 address value))
  (setf (aref *ram* (logand (ash address -2) 262143)) value)
  nil)
(defun nv2a-event (nv2a kind)
  (declare (type nv2a nv2a) (type u8 kind) (ignorable nv2a))
  (setf (aref *seen* kind) (+ (aref *seen* kind) 1))
  nil)

(defun show (what v)
  (declare (type string what) (type u64 v))
  (host-write-string what) (host-write-string ": ") (host-write-hex v 1) (host-newline))
(defun showf (what v)
  (declare (type string what) (type single-float v))
  (show what (f32-bits v)))

(defun wr (off v) (declare (type u32 off v)) (nv2a-mmio-write *g* off 4 v))
(defun rd (off) (declare (type u32 off)) (nv2a-mmio-read *g* off 4))

(defconstant +pb+ #x10000)                 ; the push buffer's RAM address
(defconstant +kelvin-handle+ #xBEEF0097)
(defconstant +dma-handle+ #xD0000001)

(defun ramht-put (handle instance)
  "an entry: HANDLE, its instance (a byte offset in PRAMIN) for engine 1 (graphics), channel 0, valid"
  (declare (type u32 handle instance))
  (let ((e (* 8 (ramht-hash *g* handle))))
    (wr (+ #x700000 e) handle)
    (wr (+ #x700000 e 4) (logior (ash instance -4) (ash 1 16) (ash 1 31)))))

(defun channel ()
  (let ((g *g*))
    (nv2a-reset g)
    (dotimes (i 262144) (setf (aref *ram* i) 0))
    ;; PRAMIN: the RAMHT at 0 (4 KiB), a DMA object of all RAM at #x1000 and #x1020, Kelvin at #x1010
    (wr #x701000 #x0000303D) (wr #x701004 #x000FFFFF) (wr #x701008 #x00000003)
    (wr #x701010 #x00000097)
    (wr #x701020 #x0000303D) (wr #x701024 #x000FFFFF) (wr #x701028 #x00000003)
    (ramht-put +kelvin-handle+ #x1010)
    (ramht-put +dma-handle+ #x1020)
    ;; PFIFO: the RAMHT at 0; channel 0 in DMA mode; the pusher and the puller on; the push buffer object
    (wr #x2210 0) (wr #x2504 1) (wr #x3204 #x100) (wr #x3200 1) (wr #x3220 1) (wr #x322C #x100) (wr #x3250 1)
    ;; PGRAPH: FIFO access, channel 0 current and valid
    (wr #x400720 1) (wr #x400144 #x10000) (wr #x400148 0)
    (wr #x3244 +pb+)))

(defmacro push-buffer (&rest items)
  "write the assembled ITEMS at +PB+ and set DMA_PUT to their end"
  (let ((words (nv2a-assemble +pb+ items)))
    `(progn
       ,@(loop for w in words for i from 0 collect `(setf (aref *ram* ,(+ (ash +pb+ -2) i)) ,w))
       (wr #x3240 ,(+ +pb+ (* 4 (length words)))))))

(defmacro kreg* (g name) `(let ((nv2a ,g)) (kreg ,name)))

(defun run (budget)
  (declare (type u32 budget))
  (nv2a-pusher-step *g* budget))

(defun pusher-headers ()
  (channel)
  ;; a jump over a bad word, a call and return, a non-increasing run
  (push-buffer
   (NV097_SET_OBJECT #xBEEF0097)
   (:jump over)
   (:word #xFFFFFFFF)
   over
   (:call sub)
   (:ni NV097_SET_CLEAR_RECT_HORIZONTAL #x00010002 #x00030004)
   (:jump end)
   sub
   (NV097_SET_ZSTENCIL_CLEAR_VALUE #x11223344 #x55667788)   ; increasing: ZSTENCIL, then COLOR
   (:return)
   end)
  (let ((used (run 1000)))
    (show "words taken (12)" used)
    (show "DMA_GET = DMA_PUT" (if (= (rd #x3244) (rd #x3240)) 1 0))
    (show "DMA_STATE error (0)" (bit-field (rd #x3228) 29 3))
    (show "subchannel 0 class (97)" (logand (rd #x400160) #xFF))
    (show "ZSTENCIL_CLEAR_VALUE (11223344)" (kreg* *g* NV097_SET_ZSTENCIL_CLEAR_VALUE))
    (show "COLOR_CLEAR_VALUE, the next method (55667788)" (kreg* *g* NV097_SET_COLOR_CLEAR_VALUE))
    (show "CLEAR_RECT_HORIZONTAL after a non-increasing run: the last (30004)"
          (kreg* *g* NV097_SET_CLEAR_RECT_HORIZONTAL))
    (show "CLEAR_RECT_VERTICAL untouched (0)" (kreg* *g* NV097_SET_CLEAR_RECT_VERTICAL)))
  ;; a return with no call: error RETURN (3), the pusher suspended
  (channel)
  (push-buffer (:return) (NV097_SET_DEPTH_MASK 1))
  (run 1000)
  (show "DMA_STATE error after a lone return (3)" (bit-field (rd #x3228) 29 3))
  (show "DMA_PUSH STATUS suspended (1)" (bit-at (rd #x3220) 12))
  ;; a reserved header: error RESERVED_CMD (4)
  (channel)
  (push-buffer (:word #x80000000))
  (run 1000)
  (show "DMA_STATE error after a reserved header (4)" (bit-field (rd #x3228) 29 3))
  ;; the budget: one word a step
  (channel)
  (push-buffer (NV097_SET_OBJECT #xBEEF0097) (NV097_SET_DEPTH_MASK 1))
  (show "a step of budget 1 takes (1)" (run 1))
  (show "then (3)" (+ (run 1) (run 1) (run 1) (run 1))))

(defun pusher-state (nv2a)
  (declare (type nv2a nv2a))
  (let ((gfx (nv2a-gfx nv2a)))
    (show "colour format (19208 A8R8G8B8)" (gs color-target 0 format))
    (show "depth format (19302 Z24S8)" (gs depth-target format))
    (show "pass width (280 = 640)" (gs pass width))
    (show "pass height (1E0 = 480)" (gs pass height))
    (show "colour pitch (A00)" (gs attachment 0 pitch))
    (show "colour address (DMA 0 + 40000)" (gs attachment 0 address))
    (show "depth address (DMA 0 + 80000)" (gs depth-attachment address))
    (show "depth test (1)" (gs depth test))
    (show "depth compare (less-or-equal)" (if (= (gs depth compare) (gfx-code compare-op less-or-equal)) 1 0))
    (show "blend enable (1)" (gs blend 0 enable))
    (show "src factor src-alpha (1)" (if (= (gs blend 0 src-color) (gfx-code blend-factor src-alpha)) 1 0))
    (show "dst factor one-minus-src-alpha (1)"
          (if (= (gs blend 0 dst-color) (gfx-code blend-factor one-minus-src-alpha)) 1 0))
    (show "cull back (1)" (if (= (gs raster cull-mode) (gfx-code cull-mode back)) 1 0))
    (show "colour write mask R G B, not A (7)" (gs blend 0 write-mask))
    (show "clear aspects colour depth stencil (7)" (gs clear aspects))
    (showf "clear red 0x33/255 (3E4CCCCD = 0.2)" (gs clear r))
    (showf "clear alpha 0xFF/255 (3F800000)" (gs clear a))
    (showf "clear depth (3F800000)" (gs clear depth))
    (show "clear stencil (0)" (gs clear stencil))
    (show "clear width (280)" (gs clear width))))

(defun pusher-draws ()
  (channel)
  (push-buffer
   (NV097_SET_OBJECT #xBEEF0097)
   (NV097_SET_CONTEXT_DMA_COLOR #xD0000001 #xD0000001)   ; COLOR, ZETA
   (NV097_SET_CONTEXT_DMA_VERTEX_A #xD0000001)
   (NV097_SET_SURFACE_CLIP_HORIZONTAL #x02800000 #x01E00000 #x128 #x0A000A00 #x40000 #x80000)
   (NV097_SET_DEPTH_TEST_ENABLE 1)
   (NV097_SET_DEPTH_FUNC #x203)
   (NV097_SET_BLEND_ENABLE 1)
   (NV097_SET_BLEND_FUNC_SFACTOR #x302 #x303)
   (NV097_SET_CULL_FACE_ENABLE 1)
   (NV097_SET_CULL_FACE #x405)
   (NV097_SET_COLOR_MASK #x00010101)
   (NV097_SET_ZSTENCIL_CLEAR_VALUE #xFFFFFF00 #xFF333333)
   (NV097_SET_CLEAR_RECT_HORIZONTAL #x027F0000 #x01DF0000)
   (NV097_CLEAR_SURFACE #xF3)
   ;; attribute 0: 3 floats, 12 bytes apart, at RAM #x20000
   ((NV097_SET_VERTEX_DATA_ARRAY_OFFSET 0) #x20000)
   ((NV097_SET_VERTEX_DATA_ARRAY_FORMAT 0) #x0C32)
   ;; arrays: two ranges that join, then one apart: 2 draws
   (NV097_SET_BEGIN_END 5)
   (:ni NV097_DRAW_ARRAYS #x02000000 #x02000003 #x0200000A)
   (NV097_SET_BEGIN_END 0)
   ;; indexed: 16-bit pairs, 4 indices
   (NV097_SET_BEGIN_END 6)
   (:ni NV097_ARRAY_ELEMENT16 #x00010000 #x00030002)
   (NV097_SET_BEGIN_END 0)
   ;; inline: 2 vertices of 3 words
   (NV097_SET_BEGIN_END 1)
   (:ni NV097_INLINE_ARRAY 1.0 2.0 3.0 4.0 5.0 6.0)
   (NV097_SET_BEGIN_END 0)
   ;; immediate: a colour, three vertices
   (NV097_SET_BEGIN_END 5)
   (NV097_SET_DIFFUSE_COLOR4UB #xFF00FF00)
   (NV097_SET_VERTEX3F 0.0 0.0 0.0)
   (NV097_SET_VERTEX3F 1.0 0.0 0.0)
   (NV097_SET_VERTEX3F 0.0 1.0 0.0)
   (NV097_SET_BEGIN_END 0)
   ;; a method of no name and one not described
   (:method #x1FFC 1)
   (NV097_SET_WINDOW_CLIP_TYPE 0))
  (let ((g *g*))
    (run 10000)
    (show "DMA_STATE error (0)" (bit-field (rd #x3228) 29 3))
    (show "clears (1)" (nv2a-clears g))
    (show "draws: 2 arrays, 1 indexed, 1 inline, 1 immediate (5)" (nv2a-draws g))
    (show "draw events (5)" (aref *seen* +nv2a-event-draw+))
    (pusher-state g)
    (let ((gfx (nv2a-gfx g)))
      (show "last draw: direct (0)" (gs draw kind))
      (show "last draw count: 3 immediate vertices (3)" (gs draw count))
      (show "topology triangle-list (1)" (if (= (gs primitive topology) (gfx-code topology triangle-list)) 1 0))
      (show "attribute 0 format (19123: f32 x3)" (gs vertex-attribute 0 format))
      (show "binding 0 stride (C)" (gs vertex-binding 0 stride))
      (show "buffer 0 address (20000)" (gs vertex-buffer 0 address))
      (show "inline words of the last draw: 64 a vertex (C0)" (nv2a-inline-count g))
      (show "vertex 1 x (3F800000)" (aref (nv2a-inline g) 64))
      (show "vertex 1 colour green 1.0 (3F800000)" (aref (nv2a-inline g) (+ 64 12 1)))
      (show "vertex 1 colour red 0 (0)" (aref (nv2a-inline g) (+ 64 12))))
    (show "refused: 1FFC and WINDOW_CLIP_TYPE (2)" (nv2a-refused g))))

(defun pusher-flip ()
  (channel)
  (push-buffer
   (NV097_SET_OBJECT #xBEEF0097)
   (NV097_SET_FLIP_MODULO 2)
   (NV097_FLIP_INCREMENT_WRITE 0)
   (NV097_FLIP_STALL 0)
   (NV097_FLIP_INCREMENT_WRITE 0)
   (NV097_FLIP_STALL 0)
   (NV097_SET_DEPTH_MASK 1))
  (run 1000)
  ;; after write 1, read 0 the first stall passes; at write 0 = read 0 the second waits
  (show "words left: DEPTH_MASK's header is taken, its data waits (1)" (ash (- (rd #x3240) (rd #x3244)) -2))
  (wr #x40071C 2)                                      ; the CPU: READ_3D + 1, the frame was shown
  (run 1000)
  (show "words left after READ_3D + 1 (0)" (ash (- (rd #x3240) (rd #x3244)) -2))
  (show "DEPTH_MASK (1)" (kreg* *g* NV097_SET_DEPTH_MASK))
  ;; the semaphore: the value at the semaphore object + offset
  (channel)
  (push-buffer
   (NV097_SET_OBJECT #xBEEF0097)
   (NV097_SET_CONTEXT_DMA_SEMAPHORE #xD0000001)
   (NV097_SET_SEMAPHORE_OFFSET #x30)
   (NV097_BACK_END_WRITE_SEMAPHORE_RELEASE #x600DF00D))
  (run 1000)
  (show "RAM at 30 (600DF00D)" (aref *ram* (ash #x30 -2)))
  ;; a NOP with a parameter: PGRAPH ERROR, the pusher waits until the CPU clears it
  (channel)
  (push-buffer (NV097_SET_OBJECT #xBEEF0097) (NV097_NO_OPERATION 5) (NV097_SET_DEPTH_MASK 1))
  (run 1000)
  (show "PGRAPH_INTR ERROR (100000)" (logand (rd #x400100) #x100000))
  (show "words left: DEPTH_MASK's data waits (1)" (ash (- (rd #x3240) (rd #x3244)) -2))
  (wr #x400100 #x100000)
  (run 1000)
  (show "words left after the clear (0)" (ash (- (rd #x3240) (rd #x3244)) -2)))

(define-entry main "main" ()
  (pusher-headers)
  (pusher-draws)
  (pusher-flip))
