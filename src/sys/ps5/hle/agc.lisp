;;;; agc.lisp - libSceAgc, the PS5's graphics library: declared, not described.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; libSceAgc takes the place of the PS4's libSceGnmDriver: command
;;;; buffers in the gfx10 command processor's PM4 packets, shaders in the
;;;; RDNA ISA. What a game calls first is described, in the order it calls
;;;; it (below); the facts (structures, packets, results, error codes) are
;;;; KytyPS5's src/libs/agc.cpp, src/graphics/shader/shader.h and
;;;; src/graphics/guest_gpu/pm4.h and gpu_defs.h [KYTYPS5], facts only, and a
;;;; function known only by its NID is defined by it ("#23LRUSvYu1M", Kyty's
;;;; name beside it). sceAgcInit (NID kW3GLb7QfPg,
;;;; checked against AnyPS5's docs/dev/debt/libSceAgc.md [ANYPS5]) says so
;;;; once, is counted as a TODO call, and returns ORBIS_KERNEL_ERROR_ENOSYS
;;;; (#x8002004E, shadPS4's src/core/libraries/kernel/orbis_error.h
;;;; [SHADPS4]), so that a program that needs the GPU stops there rather
;;;; than draws nothing in silence.

(in-package :sys.ps5)

(defconstant +orbis-enosys+ #x8002004E)

(declaim (type u8 *agc-said*))
(defparameter *agc-said* 0)

(defhle "libSceAgc" "sceAgcInit" ()
  (setq *hle-todo-calls* (+ *hle-todo-calls* 1))
  (when (= *agc-said* 0)
    (setq *agc-said* 1)
    (say 0 "hle: libSceAgc::sceAgcInit: the PS5's GPU is not described yet"))
  +orbis-enosys+)

;;; ---- the library's state ----------------------------------------------------------------------

;; AgcInit (state, version) -> 0; AgcGetIsTrinityMode (*result): not the PS5 Pro's mode (as
;; sceKernelIsTrinityMode); the suspend point, the tessellation rings: nothing to keep yet
(defhle "libSceAgc" "#23LRUSvYu1M" (state ver) 0)
(defhle "libSceAgc" "#BfBDZGbti7A" (result)
  (unless (= result 0) (mem-write 8 result 0 :le))
  0)
(defhle "libSceAgc" "sceAgcSuspendPoint" () 0)
(defhle "libSceAgcDriver" "sceAgcDriverSetTFRing" (base size) 0)
(defhle "libSceAgcDriver" "sceAgcDriverSetHsOffchipParam" (v0 v1 v2) 0)

;;; ---- register defaults -------------------------------------------------------------------------

;; sceAgcGetRegisterDefaults2 (version) and ...Internal (version) -> a struct RegisterDefaults: tables
;; 0..3 (pointer arrays: ShaderRegister** at 0, 8, #x10, #x18), their register counts (u32 at #x20 ..
;; #x2C), the types (u32* at #x30) and their count (u32 at #x38). A version past 13 is 13's. The
;; tables are agcregs.lisp's, written into guest memory on first use, once per table.
(declaim (type (simple-array u64 (28)) *agc-def-ea*))
(defparameter *agc-def-ea* (make-array 28 :element-type 'u64 :initial-element 0))

(defun agc-defaults (slot)
  "the guest's copy of *AGC-DEFS*'s table for SLOT (public version, or 14 + internal version) -> its
   struct's address, 0 when there is no memory"
  (declare (type u64 slot))
  (let ((at (aref *agc-def-at* slot)))
    ;; one copy per table: the versions that share one share it
    (dotimes (i 28)
      (when (and (= (aref *agc-def-ea* slot) 0) (= (aref *agc-def-at* i) at) (/= (aref *agc-def-ea* i) 0))
        (setf (aref *agc-def-ea* slot) (aref *agc-def-ea* i))))
    (when (= (aref *agc-def-ea* slot) 0)
      (let* ((nregs 0) (nptrs 0) (ntypes (aref *agc-defs* (+ at 8))))
        (dotimes (k 4)
          (setq nregs (+ nregs (aref *agc-defs* (+ at k))) nptrs (+ nptrs (aref *agc-defs* (+ at 4 k)))))
        (let ((p (sys.orbis::heap-alloc (+ #x40 (* 8 nregs) (* 8 nptrs) (* 12 ntypes)) 16)))
          (unless (= p 0)
            (let ((regs (+ p #x40)) (ptrs (+ p #x40 (* 8 nregs))) (src (+ at 9)) (psrc (+ at 9 (* 2 nregs))))
              (dotimes (k 4)
                (let ((n (aref *agc-defs* (+ at k))) (np (aref *agc-defs* (+ at 4 k))))
                  (dotimes (i n)
                    (mem-write 32 (+ regs (* 8 i)) (aref *agc-defs* (+ src (* 2 i))) :le)
                    (mem-write 32 (+ regs (* 8 i) 4) (aref *agc-defs* (+ src (* 2 i) 1)) :le))
                  (dotimes (i np)
                    (mem-write 64 (+ ptrs (* 8 i)) (+ regs (* 8 (aref *agc-defs* (+ psrc i)))) :le))
                  (mem-write 64 (+ p (* 8 k)) (if (= np 0) 0 ptrs) :le)
                  (mem-write 32 (+ p #x20 (* 4 k)) n :le)
                  (setq regs (+ regs (* 8 n)) ptrs (+ ptrs (* 8 np)) src (+ src (* 2 n)) psrc (+ psrc np))))
              (let ((types (+ p #x40 (* 8 nregs) (* 8 nptrs))))
                (dotimes (i (* 3 ntypes))
                  (mem-write 32 (+ types (* 4 i)) (aref *agc-defs* (+ psrc i)) :le))
                (mem-write 64 (+ p #x30) types :le)
                (mem-write 32 (+ p #x38) ntypes :le)))
            (setf (aref *agc-def-ea* slot) p)))))
    (aref *agc-def-ea* slot)))

(defhle "libSceAgc" "sceAgcGetRegisterDefaults2" (ver) (agc-defaults (min ver 13)))
(defhle "libSceAgc" "sceAgcGetRegisterDefaults2Internal" (ver) (agc-defaults (+ 14 (min ver 13))))

;;; ---- command buffers ---------------------------------------------------------------------------

;; struct CommandBuffer {bottom, top, cursor_up, cursor_down: u32*; callback, user_data; reserved_dw u32}:
;; a packet goes at cursor_up, which moves up by its dwords; with too little room between the cursors
;; (less the reserved dwords) the callback (buffer, dwords wanted + reserved, user_data) -> bool may
;; give more, or nothing is written
(defun agc-room (buf)
  (declare (type u64 buf))
  (let* ((up (mem-read 64 (+ buf #x10) :le)) (down (mem-read 64 (+ buf #x18) :le))
         (n (if (> up down) 0 (floor (- down up) 4))) (rsv (mem-read 32 (+ buf #x30) :le)))
    (if (<= n rsv) 0 (- n rsv))))

(defun agc-alloc (buf dw)
  "DW dwords of command buffer BUF -> their address, or 0"
  (declare (type u64 buf dw))
  (when (and (/= buf 0) (> dw (agc-room buf)))
    (let ((cb (mem-read 64 (+ buf #x20) :le)))
      (unless (= cb 0)
        (guest-call cb buf (+ dw (mem-read 32 (+ buf #x30) :le)) (mem-read 64 (+ buf #x28) :le)))))
  (if (or (= buf 0) (= dw 0) (> dw (agc-room buf)))
      (progn (say 1 "agc: command buffer " (hex buf 1) " has no room for " (udec dw) " dwords") 0)
      (let ((p (mem-read 64 (+ buf #x10) :le)))
        (mem-write 64 (+ buf #x10) (+ p (* 4 dw)) :le)
        p)))

;; a type-3 header of LEN dwords in all; R, the PS5's driver's field in bits 7:2 (KytyPS5's KYTY_PM4
;; macro, pm4.h: a marker's kind)
(defmacro agc-pm4 (len op &optional (r 0)) `(logior #xC0000000 (ash (- ,len 2) 16) (ash ,op 8) (ash (logand ,r #x3F) 2)))

;; dword I of the packet at P
(defmacro agc-w (p i v) `(mem-write 32 (+ ,p ,(* 4 i)) (wrap 32 ,v) :le))

;; RELEASE_MEM (#x49), 8 dwords: (buf action gcr_cntl dst cache_policy address | data_sel data gds_offset
;; gds_size interrupt interrupt_ctx_id) -> the packet. Event index 6 from action #x2F, else 5; a
;; gcr_cntl with [9:8] = 1 gets bit 9; interrupt 4 writes no address and no data; data_sel 5 the GDS
;; offset and size as the data
(defhle "libSceAgc" "sceAgcCbReleaseMem" (buf action gcr dst policy addr)
  (let ((p (agc-alloc buf 8))
        (sel (logand (stack-arg 0) 7)) (data (stack-arg 1)) (gdso (logand (stack-arg 2) #xFFFF))
        (gdss (logand (stack-arg 3) #xFFFF)) (int (logand (stack-arg 4) 7)) (ctx (stack-arg 5)))
    (unless (= p 0)
      (let ((g (if (= (logand gcr #x300) #x100) (logior (logand gcr #xFFFF) #x200) (logand gcr #xFFFF)))
            (a (if (= int 4) 0 addr))
            (d (cond ((= int 4) 0) ((= sel 5) (logior gdso (ash gdss 16))) (t data))))
        (mem-write 32 p (agc-pm4 8 #x49) :le)
        (mem-write 32 (+ p 4) (logior (logand action #x3F) (ash (if (>= (logand action #xFF) #x2F) 6 5) 8)
                                      (ash (logand g #xFFF) 12) (ash (logand policy 3) 25)) :le)
        (mem-write 32 (+ p 8) (logior (ash (logand dst 3) 16) (ash int 24) (ash sel 29)) :le)
        (mem-write 32 (+ p 12) (logand a #xFFFFFFFC) :le)
        (mem-write 32 (+ p 16) (ldb (byte 32 32) a) :le)
        (mem-write 32 (+ p 20) (ldb (byte 32 0) d) :le)
        (mem-write 32 (+ p 24) (ldb (byte 32 32) d) :le)
        (mem-write 32 (+ p 28) (logand ctx #x07FFFFFF) :le)))
    p))

;;; ---- shaders -----------------------------------------------------------------------------------

;; struct Shader: file_header u32 (#x34333231), version u32 (#x18), user_data 8, code #x10, cx_registers
;; #x18, sh_registers #x20, specials #x28, input_semantics #x30, output_semantics #x38 (pointers stored
;; relative to their own field), ..., type u8 #x5A, num_cx_registers #x5B, num_sh_registers #x5C. Its
;; user data {direct_resource_offset, sharp_resource_offset[4]} the same. A register {offset, value}.
(defun agc-rel (ea)
  "the pointer at EA, stored relative to EA (0: none), made absolute"
  (declare (type u64 ea))
  (let ((v (mem-read 64 ea :le)))
    (unless (= v 0) (mem-write 64 ea (wrap 64 (+ v ea)) :le)))
  nil)

;; the program address's low register per shader type (Cs 0, Ps 1, Gs 2, Hs 3, GsBack 6, HsBack 7;
;; GsFront 4, HsFront 5 and Fs 8 have none): COMPUTE_PGM_LO, SPI_SHADER_PGM_LO_PS, _ES, _LS, _GS, _HS
(defun agc-pgm-lo (type)
  (declare (type u64 type))
  (case type (0 #x20C) (1 #x8) (2 #xC8) (3 #x148) (6 #x88) (7 #x108) (otherwise 0)))

(defun agc-patch-pgm (h base)
  "the shader's program address registers (lo, then hi at the next offset) moved by BASE -> 0, or
   #x8A6C0005 (no such pair)"
  (declare (type u64 h base))
  (let ((lo (agc-pgm-lo (mem-read 8 (+ h #x5A) :le))) (regs (mem-read 64 (+ h #x20) :le))
        (n (mem-read 8 (+ h #x5C) :le)) (r #x8A6C0005) (more 1))
    (if (= lo 0)
        0
        (progn
          (dotimes (i n)
            (when (and (= more 1) (= (mem-read 32 (+ regs (* 8 i)) :le) lo))
              (setq more 0)
              (when (and (< (+ i 1) n) (= (mem-read 32 (+ regs (* 8 (+ i 1))) :le) (+ lo 1)))
                (let* ((lv (+ regs (* 8 i) 4)) (hv (+ regs (* 8 (+ i 1)) 4)) (hw (mem-read 32 hv :le))
                       (a (wrap 64 (+ base (logior (ash (mem-read 32 lv :le) 8) (ash (logand hw #xFF) 40))))))
                  (mem-write 32 lv (ldb (byte 32 8) a) :le)
                  (mem-write 32 hv (logior (logand hw #xFFFFFF00) (ldb (byte 8 40) a)) :le)
                  (setq r 0)))))
          (when (= regs 0) (setq r #x8A6C0005))
          r))))

;; (Shader **dst, header, code) -> 0: the header's pointers made absolute, its code CODE, its program
;; address registers moved to CODE, *dst the header. A header not #x34333231 version #x18:
;; #x8A6C0035 (the driver's invalid argument, *unverified* as this function's)
(defhle "libSceAgc" "sceAgcCreateShader" (dst h code)
  (if (or (= dst 0) (= h 0) (= code 0) (/= (mem-read 32 h :le) #x34333231) (/= (mem-read 32 (+ h 4) :le) #x18))
      (progn (say 1 "agc: shader " (hex h 1) " not one this knows") #x8A6C0035)
      (progn
        (agc-rel (+ h #x18)) (agc-rel (+ h #x20)) (agc-rel (+ h #x08)) (agc-rel (+ h #x28))
        (agc-rel (+ h #x30)) (agc-rel (+ h #x38))
        (let ((ud (mem-read 64 (+ h 8) :le)))
          (unless (= ud 0)
            (dotimes (i 5) (agc-rel (+ ud (* 8 i))))))
        (mem-write 64 (+ h #x10) code :le)
        (let ((r (agc-patch-pgm h code)))
          (when (= r 0) (mem-write 64 dst h :le))
          r))))
