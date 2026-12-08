;;;; agcdcb.lisp - libSceAgc's draw command buffer: the packets its Dcb and Cb functions write, the submission.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each function writes into a command buffer (agc.lisp's AGC-ALLOC) the
;;;; packets KytyPS5's src/libs/agc.cpp writes for it [KYTYPS5], whose
;;;; dwords are the PS5 driver's as KytyPS5 has reconstructed them: their
;;;; layouts rest on it alone (*unverified* where Mesa's sid.h [MESADEV] has
;;;; no such packet: the indirect register sets #x63, #x64, #x9F, the
;;;; markers' NOPs with their kind in the header's bits 7:2, the driver's
;;;; tags in SQ_THREAD_TRACE_USERDATA_2). The command processor that runs
;;;; them is src/isa/pm4's; a submission runs at once (src/sys/ps5/gpu.lisp),
;;;; then its end-of-pipe interrupt is the graphics event of the queues that
;;;; added it (sceAgcDriverAddEqEvent). Each function returns the packet's
;;;; address, or 0 when the buffer has no room.

(in-package :sys.ps5)

(defconstant +agc-r-push-marker+ #x0B)
(defconstant +agc-r-pop-marker+ #x0C)
(defconstant +userdata-2+ #x342)                    ; SQ_THREAD_TRACE_USERDATA_2 (UCONFIG)
(defconstant +tag-wait-flip-done+ #xCB000000)
(defconstant +tag-reset-queue+ #xCE000000)
(defconstant +agc-filter-graphics+ #xFFF2)          ; EVFILT_GRAPHICS, -14 (the PS4's Gnm's too)

;;; ---- registers ----------------------------------------------------------------------------------

;; (buffer, ShaderRegister *regs, count): the registers from the list, by the indirect set of their
;; space: context #x9F, SH #x63, UCONFIG #x64
(defun agc-regs-indirect (buf regs n op)
  (declare (type u64 buf regs n op))
  (let ((p (agc-alloc buf 5)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 5 op)) (agc-w p 1 (logand regs #xFFFFFFFC)) (agc-w p 2 (ash regs -32))
      (agc-w p 3 #x80000000) (agc-w p 4 (logand n #x3FFF)))
    p))
(defhle "libSceAgc" "sceAgcDcbSetCxRegistersIndirect" (buf regs n) (agc-regs-indirect buf regs n #x9F))
(defhle "libSceAgc" "sceAgcDcbSetShRegistersIndirect" (buf regs n) (agc-regs-indirect buf regs n #x63))
(defhle "libSceAgc" "sceAgcDcbSetUcRegistersIndirect" (buf regs n) (agc-regs-indirect buf regs n #x64))

;; (buffer, offset, *values, count): SET_SH_REG of the values
(defhle "libSceAgc" "sceAgcCbSetShRegisterRangeDirect" (buf off values n)
  (let ((p (agc-alloc buf (+ n 2))))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 (+ n 2) #x76)) (agc-w p 1 (logand off #xFFFF))
      (dotimes (i n)
        (mem-write 32 (+ p 8 (* 4 i)) (if (= values 0) 0 (mem-read 32 (+ values (* 4 i)) :le)) :le)))
    p))

;;; ---- markers and events -------------------------------------------------------------------------

;; (buffer, string, colour): a NOP of the marker kind holding the string and its NUL
(defhle "libSceAgc" "sceAgcDcbPushMarker" (buf str color)
  (let* ((len (if (= str 0) 1 (+ 1 (sys.orbis::c-strlen str)))) (dw (+ 1 (max 1 (floor (+ len 3) 4))))
         (p (agc-alloc buf dw)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 dw #x10 +agc-r-push-marker+))
      (dotimes (i (- dw 1)) (mem-write 32 (+ p 4 (* 4 i)) 0 :le))
      (unless (= str 0) (dotimes (i len) (mem-write 8 (+ p 4 i) (mem-read 8 (+ str i) :le) :le))))
    p))
(defhle "libSceAgc" "sceAgcDcbPopMarker" (buf)
  (let ((p (agc-alloc buf 2)))
    (unless (= p 0) (agc-w p 0 (agc-pm4 2 #x10 +agc-r-pop-marker+)) (agc-w p 1 0))
    p))

;; (buffer, event type, address): EVENT_WRITE; types 7, 15, 16 with event index 4, #x38 and #x39 with an
;; address (event index 1)
(defhle "libSceAgc" "sceAgcDcbEventWrite" (buf type addr)
  (let* ((t6 (logand type #x3F)) (addressed (= (logand type #xFE) #x38)) (p (agc-alloc buf (if addressed 4 2))))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 (if addressed 4 2) #x46))
      (cond ((or (= t6 7) (= t6 15) (= t6 16)) (agc-w p 1 (logior #x400 t6)))
            (addressed (agc-w p 1 (logior #x100 t6)) (agc-w p 2 (logand addr #xFFFFFFF8)) (agc-w p 3 (ash addr -32)))
            (t (agc-w p 1 t6))))
    p))

;; (buffer, engine, cb_db_op, gcr_cntl, base, size in bytes, poll cycles): ACQUIRE_MEM, 8 dwords; a DB
;; flush (cb_db_op bit 26) over the whole address space
(defhle "libSceAgc" "sceAgcDcbAcquireMem" (buf engine op gcr base size)
  (let ((p (agc-alloc buf 8)) (poll (stack-arg 0)))
    (unless (= p 0)
      (let* ((db (logbitp 26 op)) (op2 (if db (logior op #x4000) op)) (va (if db #x100 base))
             (sz (if db #xFFFFFFFFFFFF size)) (g (if db (logior (logand gcr #xFFFFEFF4) (min (logand gcr 3) 1)) gcr))
             (units (ash (min (+ (logand (+ (logand va #xFF) sz) #xFFFFFFFFFFFF) #xFF)
                              (- #xFFFFFFFFFF00 va))
                         -8))
             (g2 (logior g (ash (logand g #x4000) 1))))
        (agc-w p 0 (agc-pm4 8 #x58)) (agc-w p 1 (logior (ash (logand engine 1) 31) (logand op2 #x06007FC0)))
        (agc-w p 2 units) (agc-w p 3 (logand (ash units -32) #xFF)) (agc-w p 4 (ash va -8)) (agc-w p 5 (ash va -40))
        (agc-w p 6 (min (ash poll -4) #xFFFF)) (agc-w p 7 (logand g2 #x7FFFF))))
    p))

;;; ---- draws and dispatches -----------------------------------------------------------------------

;; (buffer, index size, cache policy): VGT_INDEX_TYPE by SET_UCONFIG_REG_INDEX
(defhle "libSceAgc" "sceAgcDcbSetIndexSize" (buf size policy)
  (let ((p (agc-alloc buf 3)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 3 #x7A)) (agc-w p 1 (logior #x20000000 #x243))
      (agc-w p 2 (logior #x400 (logand size 3) (ash (logand policy 3) 6))))
    p))
(defhle "libSceAgc" "sceAgcDcbSetNumInstances" (buf n)
  (let ((p (agc-alloc buf 2)))
    (unless (= p 0) (agc-w p 0 (agc-pm4 2 #x2F)) (agc-w p 1 n))
    p))
;; (buffer, index count, index address, modifier): DRAW_INDEX_2; the initiator's bit 5 from the
;; modifier's bit 8 unless its bit 32 is set
(defhle "libSceAgc" "sceAgcDcbDrawIndex" (buf count addr modifier)
  (let ((p (agc-alloc buf 6)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 6 #x27)) (agc-w p 1 (if (= count 0) 1 count)) (agc-w p 2 addr) (agc-w p 3 (ash addr -32))
      (agc-w p 4 count) (agc-w p 5 (if (logbitp 32 modifier) 0 (logand (ash (wrap 32 modifier) -3) #x20))))
    p))
;; (buffer, x, y, z, modifier): DISPATCH_DIRECT
(defhle "libSceAgc" "sceAgcCbDispatch" (buf x y z modifier)
  (let ((p (agc-alloc buf 5)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 5 #x15)) (agc-w p 1 x) (agc-w p 2 y) (agc-w p 3 z)
      (agc-w p 4 (logior (logand modifier #xA038) #x41)))
    p))

;;; ---- the queue and flips ------------------------------------------------------------------------

;; a tag in SQ_THREAD_TRACE_USERDATA_2: SET_UCONFIG_REG, 3 dwords
(defun agc-tag (p tag)
  (declare (type u64 p tag))
  (agc-w p 0 (agc-pm4 3 #x79 1)) (agc-w p 1 +userdata-2+) (agc-w p 2 tag)
  nil)

;; (buffer, op, state): the tag, then by OP's bits: NUM_INSTANCES 1 (bit 3); the index type, base and
;; size (bit 4); SET_BASE 2 and 1 cleared (bit 5); ACQUIRE_MEM of every cache (bit 6)
(defhle "libSceAgc" "sceAgcDcbResetQueue" (buf op state)
  (let* ((dw (+ 3 (if (logbitp 3 op) 2 0) (if (logbitp 4 op) 8 0) (if (logbitp 5 op) 8 0) (if (logbitp 6 op) 8 0)))
         (p (agc-alloc buf dw)))
    (unless (= p 0)
      (agc-w p 0 (agc-pm4 3 #x79 1)) (agc-w p 1 +userdata-2+) (agc-w p 2 (logior +tag-reset-queue+ (logand op #xFFF)))
      (let ((q (+ p 12)))
        (when (logbitp 3 op)
          (mem-write 32 q (agc-pm4 2 #x2F) :le) (mem-write 32 (+ q 4) 1 :le) (setq q (+ q 8)))
        (when (logbitp 4 op)
          (agc-w q 0 (agc-pm4 3 #x7A)) (agc-w q 1 (logior #x20000000 #x243)) (agc-w q 2 #x480)
          (agc-w q 3 (agc-pm4 3 #x26)) (agc-w q 4 0) (agc-w q 5 0)
          (agc-w q 6 (agc-pm4 2 #x13)) (agc-w q 7 #xFFFFFFFF) (setq q (+ q 32)))
        (when (logbitp 5 op)
          (agc-w q 0 (logior (agc-pm4 4 #x11) 2)) (agc-w q 1 1) (agc-w q 2 0) (agc-w q 3 0)
          (agc-w q 4 (agc-pm4 4 #x11)) (agc-w q 5 1) (agc-w q 6 0) (agc-w q 7 0) (setq q (+ q 32)))
        (when (logbitp 6 op)
          (agc-w q 0 (agc-pm4 8 #x58)) (agc-w q 1 #x86007FC0) (agc-w q 2 #xFFFFFFFE) (agc-w q 3 #xFF)
          (agc-w q 4 1) (agc-w q 5 0) (agc-w q 6 #x19) (agc-w q 7 #xC3E1))))
    p))

;; (buffer, video out handle, buffer index): 32 dwords: the wait-flip-done tag, a WAIT_REG_MEM_64 until
;; the buffer's label is 0 (none for an index < 0: a NOP), the tag again with bit 5, a NOP to the end
(defhle "libSceAgc" "sceAgcDcbWaitUntilSafeForRendering" (buf handle index)
  (let ((i (wrap 32 index)))
    (if (and (> i 15) (< i #xFFFFFFFE))
        0
        (let ((p (agc-alloc buf 32)) (shown (< i 16)))
          (unless (= p 0)
            (agc-tag p (logior +tag-wait-flip-done+ (logand i #x1F)))
            (if shown
                (let ((label (+ +display-labels+ (* 8 i))))
                  (agc-w p 3 (agc-pm4 9 #x93)) (agc-w p 4 (logior #x10 3 (ash 1 8) (ash 3 25)))
                  (agc-w p 5 (logand label #xFFFFFFF8)) (agc-w p 6 (logand (ash label -32) #x3FFFF))
                  (agc-w p 7 0) (agc-w p 8 0) (agc-w p 9 #xFFFFFFFF) (agc-w p 10 #xFFFFFFFF) (agc-w p 11 #x40))
                (agc-w p 3 (agc-pm4 9 #x10)))
            (agc-w (+ p 48) 0 (agc-pm4 3 #x79 1)) (agc-w (+ p 48) 1 +userdata-2+)
            (agc-w (+ p 48) 2 (logior +tag-wait-flip-done+ #x20 (logand i #x1F)))
            (agc-w p 15 (agc-pm4 17 #x10)))
          p))))

;; (buffer, video out handle, buffer index, flip mode, flip argument): 64 dwords: the flip tag (mode
;; 11:8, buffer 7:3, bits 16 and 2:0 set) and the bus; WRITE_DATA of the argument's two dwords into
;; SQ_THREAD_TRACE_USERDATA_3; RELEASE_MEM: end of pipe, 1 into a shown buffer's label (64 bits),
;; the interrupt, the handle as its context; a NOP to the end
(defhle "libSceAgc" "sceAgcDcbSetFlip" (buf handle index mode arg)
  (let ((i (wrap 32 index)))
    (if (and (> i 15) (< i #xFFFFFFFE))
        0
        (let ((p (agc-alloc buf 64)) (shown (< i 16)))
          (unless (= p 0)
            (let ((label (if shown (+ +display-labels+ (* 8 i)) 0)))
              (agc-w p 0 (agc-pm4 4 #x79 1)) (agc-w p 1 +userdata-2+)
              (agc-w p 2 (logior #xC7000000 #x10000 (ash (logand mode #xF) 8) (ash (logand i #x1F) 3) 7))
              (agc-w p 3 0)
              (agc-w p 4 (agc-pm4 6 #x37 1)) (agc-w p 5 #x06010000) (agc-w p 6 #xC343) (agc-w p 7 0)
              (agc-w p 8 arg) (agc-w p 9 (ash arg -32))
              (agc-w p 10 (agc-pm4 8 #x49)) (agc-w p 11 #x06200504)
              (agc-w p 12 (if shown #x42010000 #x02010000))
              (agc-w p 13 (logand label #xFFFFFFFC)) (agc-w p 14 (ash label -32))
              (agc-w p 15 (if shown 1 0)) (agc-w p 16 0) (agc-w p 17 (logand handle #x0FFFFFFF))
              (agc-w p 18 (agc-pm4 46 #x10))))
          p))))

;;; ---- submission and events ----------------------------------------------------------------------

(defun agc-take-irqs ()
  "the GPU's end-of-pipe interrupt as the graphics event 0 of the queues that added it (data: the
   interrupt's context in 31:16, the event in 15:0)"
  (when (logtest (gpu-take-irq) +irq-eop+)
    (sys.orbis::equeue-trigger 0 +agc-filter-graphics+ (ash (logand (lvp-eop-context *lvp*) #xFFFF) 16)))
  nil)

;; (struct {u32 *addr; u32 dwords; u8 flags} *): run it
(defhle "libSceAgcDriver" "sceAgcDriverSubmitDcb" (packet)
  (if (= packet 0)
      #x80020016
      (progn (gpu-submit (mem-read 64 packet :le) (mem-read 32 (+ packet 8) :le))
             (agc-take-irqs)
             0)))
;; (u32 **addresses, u32 *sizes, count)
(defhle "libSceAgcDriver" "sceAgcDriverSubmitMultiDcbs" (addrs sizes n)
  (cond ((= n 0) #x8A6D0109)
        ((or (= addrs 0) (= sizes 0)) #x80020016)
        (t (dotimes (i n)
             (gpu-submit (mem-read 64 (+ addrs (* 8 i)) :le) (mem-read 32 (+ sizes (* 4 i)) :le)))
           (agc-take-irqs)
           0)))

;; (queue, id, udata): the graphics event ID (filter -14), its data the id
(defhle "libSceAgcDriver" "sceAgcDriverAddEqEvent" (eq id udata)
  (sys.orbis::equeue-add eq id +agc-filter-graphics+ #x21 udata))
(defhle "libSceAgcDriver" "sceAgcDriverDeleteEqEvent" (eq id)
  (sys.orbis::equeue-delete eq id +agc-filter-graphics+))

;;; ---- interpolants -------------------------------------------------------------------------------

;; (ShaderRegister regs[32], const Shader *gs, const Shader *ps) -> 0: SPI_PS_INPUT_CNTL_0..31
;; (context #x191 + i). Input i of the pixel shader reads the parameter the geometry shader's output of
;; the same semantic (bits 7:0 of a ShaderSemantic word) is mapped to (its bits 15:8); an input with no
;; such output, and the slots past the inputs, read parameter i. KytyPS5's AgcCreateInterpolantMapping2
;; sets more of the register (flat shading, 16-bit and default values): not done, *unverified* as the
;; driver's
(defhle "libSceAgc" "sceAgcCreateInterpolantMapping2" (regs gs ps)
  (let ((nin (if (= ps 0) 0 (mem-read 32 (+ ps #x50) :le))) (pin (if (= ps 0) 0 (mem-read 64 (+ ps #x30) :le)))
        (nout (if (= gs 0) 0 (mem-read 16 (+ gs #x56) :le))) (gout (if (= gs 0) 0 (mem-read 64 (+ gs #x38) :le))))
    (dotimes (i 32)
      (let ((v i))
        (when (and (< i nin) (/= pin 0))
          (let ((sem (mem-read 8 (+ pin (* 4 i)) :le)))
            (dotimes (j nout)
              (when (= (mem-read 8 (+ gout (* 4 j)) :le) sem)
                (setq v (mem-read 8 (+ gout (* 4 j) 1) :le))))))
        (mem-write 32 (+ regs (* 8 i)) (+ #x191 i) :le)
        (mem-write 32 (+ regs (* 8 i) 4) v :le)))
    0))
