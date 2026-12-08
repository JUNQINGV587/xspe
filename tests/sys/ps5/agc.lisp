;;;; agc.lisp - libSceAgc's first calls (src/sys/ps5/hle/agc.lisp): init, a release-mem packet, a shader.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; AgcInit and AgcGetIsTrinityMode by their NIDs; RELEASE_MEM written into a command buffer and its
;;;; cursor moved, then a buffer with no room; a made-up shader header (relative pointers, a pixel
;;;; shader's program address registers) made into a shader at a code address, and one of a version
;;;; it does not know. Each line: the call and RAX, then what it wrote.

(in-package :sys.orbis)

(defmacro t-call (label f a0 a1 a2 &optional (a3 0) (a4 0) (a5 0))
  "run the HLE function F with RDI .. R9; say LABEL and RAX -> RAX"
  `(let ((c *cpu*))
     (setf (gpr 7) ,a0 (gpr 6) ,a1 (gpr 2) ,a2 (gpr 1) ,a3 (gpr 8) ,a4 (gpr 9) ,a5 (gpr 0) #xDEAD)
     (,f c)
     (say 0 ,label " " (hex (gpr 0) 1))
     (gpr 0)))

;; no guest code here to call (a command buffer's grow callback): GUEST-CALL says so and answers 0
(defun guest-call (addr a0 a1 a2)
  (declare (type u64 addr a0 a1 a2) (ignorable a0 a1 a2))
  (say 0 "  guest-call " (hex addr 1))
  0)

(defun t-dwords (p n)
  (declare (type u64 p n))
  (dotimes (i n) (say 0 "  " (hex (mem-read 32 (+ p (* 4 i)) :le) 8)))
  nil)

(define-entry main "main" ()
  (stage-reset)
  (let* ((m (stage-alloc #x1000)) (cb m) (buf (+ m #x100)) (h (+ m #x400)) (ud (+ h #x80)) (regs (+ h #xC0))
         (dst (+ m #x300)) (out (+ m #x308)) (sp (+ m #xF00)))
    (setf (gpr 4) sp)
    (t-call "AgcInit" hle/nid-db72d1512bd8bb53 out 9 0)
    (mem-write 8 out #xFF)
    (t-call "AgcGetIsTrinityMode" hle/nid-05f0436466ed8bb0 out 0 0)
    (say 0 "  trinity " (udec (mem-read 8 out :le)))
    ;; the register defaults of version 13 (public: version 11's tables, the same copy) and internal 13
    (let ((d (t-call "sceAgcGetRegisterDefaults2 13" hle/sceagcgetregisterdefaults2 13 0 0)))
      (say 0 "  register counts " (udec (mem-read 32 (+ d #x20) :le)) " " (udec (mem-read 32 (+ d #x24) :le))
           " " (udec (mem-read 32 (+ d #x28) :le)) " " (udec (mem-read 32 (+ d #x2C) :le))
           " types " (udec (mem-read 32 (+ d #x38) :le)))
      (let ((r (mem-read 64 (mem-read 64 d :le) :le)))
        (say 0 "  table 0's first pointer: register " (hex (mem-read 32 r :le) 1) " = " (hex (mem-read 32 (+ r 4) :le) 1)))
      (say 0 "  first type " (hex (mem-read 32 (mem-read 64 (+ d #x30) :le) :le) 8))
      (say 0 "  version 11 the same copy "
           (udec (if (= d (sys.ps5::agc-defaults 11)) 1 0))))
    (let ((d (t-call "sceAgcGetRegisterDefaults2Internal 13" hle/sceagcgetregisterdefaults2internal 13 0 0)))
      (say 0 "  register counts " (udec (mem-read 32 (+ d #x20) :le)) " " (udec (mem-read 32 (+ d #x24) :le))
           " " (udec (mem-read 32 (+ d #x28) :le)) " " (udec (mem-read 32 (+ d #x2C) :le))
           " types " (udec (mem-read 32 (+ d #x38) :le)))
      ;; table 1's registers #x81 and #x101: version 13's own values
      (let ((t1 (mem-read 64 (+ d 8) :le)))
        (dotimes (i (mem-read 32 (+ d #x24) :le))
          (let ((r (mem-read 64 (+ t1 (* 8 i)) :le)))
            (when (or (= (mem-read 32 r :le) #x81) (= (mem-read 32 r :le) #x101))
              (say 0 "  table 1 register " (hex (mem-read 32 r :le) 1) " = " (hex (mem-read 32 (+ r 4) :le) 1)))))))
    ;; a buffer of 64 dwords, its cursors at its ends
    (mem-write 64 cb buf :le) (mem-write 64 (+ cb 8) (+ buf #x100) :le)
    (mem-write 64 (+ cb #x10) buf :le) (mem-write 64 (+ cb #x18) (+ buf #x100) :le)
    ;; data_sel 2, data, GDS 0 0, interrupt 0, context #x1234 on the stack
    (mem-write 64 (+ sp 8) 2 :le) (mem-write 64 (+ sp 16) #xAABBCCDD11223344 :le)
    (mem-write 64 (+ sp 24) 0 :le) (mem-write 64 (+ sp 32) 0 :le) (mem-write 64 (+ sp 40) 0 :le)
    (mem-write 64 (+ sp 48) #x1234 :le)
    (let ((p (t-call "sceAgcCbReleaseMem" hle/sceagccbreleasemem cb #x28 #x100 1 2 #x12345678)))
      (say 0 "  at the buffer's start " (udec (if (= p buf) 1 0))))
    (say 0 "  packet") (t-dwords buf 8)
    (say 0 "  cursor up " (hex (- (mem-read 64 (+ cb #x10) :le) buf) 1))
    (mem-write 64 (+ cb #x18) (+ (mem-read 64 (+ cb #x10) :le) 4) :le)
    (mem-write 64 (+ cb #x20) #xCA11BAC0 :le)
    (t-call "sceAgcCbReleaseMem, no room, its callback none" hle/sceagccbreleasemem cb #x28 0 0 0 0)
    ;; the shader: its user data at +#x80, its 2 SH registers at +#xC0 (relative to their fields), a
    ;; pixel shader (type 1); SPI_SHADER_PGM_LO_PS #x10 (#x1000 from the code), HI 0
    (mem-write 32 h #x34333231 :le) (mem-write 32 (+ h 4) #x18 :le)
    (mem-write 64 (+ h 8) (- ud (+ h 8)) :le)
    (mem-write 64 (+ h #x20) (- regs (+ h #x20)) :le)
    (mem-write 8 (+ h #x5A) 1) (mem-write 8 (+ h #x5C) 2)
    (mem-write 64 ud #x20 :le)
    (mem-write 32 regs 8 :le) (mem-write 32 (+ regs 4) #x10 :le)
    (mem-write 32 (+ regs 8) 9 :le) (mem-write 32 (+ regs 12) #xAB00 :le)
    (t-call "sceAgcCreateShader" hle/sceagccreateshader dst h #x100000)
    (say 0 "  dst is the header " (udec (if (= (mem-read 64 dst :le) h) 1 0))
         " code " (hex (mem-read 64 (+ h #x10) :le) 1)
         " user data +" (hex (- (mem-read 64 (+ h 8) :le) h) 1)
         " its first +" (hex (- (mem-read 64 ud :le) h) 1)
         " registers +" (hex (- (mem-read 64 (+ h #x20) :le) h) 1))
    (say 0 "  registers") (t-dwords regs 4)
    (mem-write 32 (+ h 4) #x17 :le)
    (t-call "sceAgcCreateShader, version #x17" hle/sceagccreateshader dst h #x100000)
    ;; a frame's command buffer (agcdcb.lisp): wait until buffer 0 is safe, a marker, a draw, the flip
    ;; to buffer 0 with argument #x1234, submitted; its event in an equeue that added graphics event 0
    (let ((eqp (+ m #x310)) (pk (+ m #x320)) (dcb (+ m #x1000)) (c2 (+ m #x380)))
      (t-call "sceKernelCreateEqueue" hle/scekernelcreateequeue eqp 0 0)
      (t-call "sceAgcDriverAddEqEvent 0" hle/sceagcdriveraddeqevent (mem-read 32 eqp :le) 0 #x77)
      (mem-write 64 c2 dcb :le) (mem-write 64 (+ c2 8) (+ dcb #x800) :le)
      (mem-write 64 (+ c2 #x10) dcb :le) (mem-write 64 (+ c2 #x18) (+ dcb #x800) :le)
      (mem-write 64 (+ c2 #x20) 0 :le) (mem-write 32 (+ c2 #x30) 0 :le)
      (t-call "sceAgcDcbWaitUntilSafeForRendering 0" hle/sceagcdcbwaituntilsafeforrendering c2 1 0)
      (put-literal (+ m #x3F0) "frame") (mem-write 8 (+ m #x3F5) 0)
      (t-call "sceAgcDcbPushMarker" hle/sceagcdcbpushmarker c2 (+ m #x3F0) 0)
      (t-call "sceAgcDcbSetIndexSize 16-bit" hle/sceagcdcbsetindexsize c2 1 0)
      (t-call "sceAgcDcbDrawIndex 3" hle/sceagcdcbdrawindex c2 3 #x200000 0)
      (t-call "sceAgcDcbPopMarker" hle/sceagcdcbpopmarker c2 0 0)
      (t-call "sceAgcDcbSetFlip 0, #x1234" hle/sceagcdcbsetflip c2 1 0 1 #x1234)
      (let ((dw (floor (- (mem-read 64 (+ c2 #x10) :le) dcb) 4)))
        (say 0 "  dwords " (udec dw))
        (mem-write 64 pk dcb :le) (mem-write 32 (+ pk 8) dw :le)
        (t-call "sceAgcDriverSubmitDcb" hle/sceagcdriversubmitdcb pk 0 0))
      (say 0 "  draws " (udec (isa.pm4:lvp-draws isa.pm4:*lvp*)) " unknown " (udec (isa.pm4:lvp-unknown isa.pm4:*lvp*))
           " waits failed " (udec (isa.pm4:lvp-waits-failed isa.pm4:*lvp*))
           " flips " (udec sys.ps5:*gpu-flips*) " queued " (udec *dsp-q-count*)
           " label 0 " (udec (mem-read 64 +display-labels+ :le))
           " event triggered " (udec (aref *ev-triggered* 0)))))
  nil)
#-ctil (main)
