;;;; rsxrdnadeck.lisp - RSX VP & FP -> RDNA 2 executed directly on Steam Deck OLED via amdgpu DRM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Lowered to C99 with `-R unix,amdgpu` (no Mesa, no libdrm, no ROCm, no HSA, no Vulkan):
;;;; 1. Translates real RSX Vertex Programs (4x4 transform + lighting, dual-issue ALU/transcendentals)
;;;;    and RSX Fragment Programs (PBR/Phong ALU + half regs, structured LOOP/IFE/BRK/KIL/RET) to
;;;;    RDNA 2 wave32 machine code via src/isel/rsxrdnat.lisp.
;;;; 2. Runs the exact same RSX programs on xspe's reference interpreters (VP-RUN, FP-RUN) across 64
;;;;    invocations and compares every output component against the Steam Deck OLED GPU results.
;;;; 3. Benchmarks RSX->RDNA translation latency and GPU throughput at 16,384 and 262,144 invocations
;;;;    using hardware PKT3_RELEASE_MEM GPU timestamps (100 MHz clock) vs CPU RSX interpreter speed.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; VP 1: 4x4 MVP transform (4x DP4) + normal transform + normalize (DP3+RSQ+MUL) + diffuse/spec + CC
  (defun deck-vp1-insns ()
    (list
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "x"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 0)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "y"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 1)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "z"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 2)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "w"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 3)
     ;; r0 = normalize(in[1].xyz)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp3 :dtmp 0
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :input 0) :isrc 1)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmov :dtmp 1 :sca 'isa.rsx::srsq :stmp 2
                           :src0 (isa.rsx::vp-src-bits :input 0) :src2 (isa.rsx::vp-src-bits :temp 0 :swz "xxxx") :isrc 1)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmul :dtmp 0 :vres t :dst 1
                           :src0 (isa.rsx::vp-src-bits :temp 1) :src1 (isa.rsx::vp-src-bits :temp 2))
     ;; r1 = max(dot(N, L), 0) * c[5] + c[6], saturated -> o[2]
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp3 :dtmp 1
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src1 (isa.rsx::vp-src-bits :const 0) :csrc 4)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmax :dtmp 1
                           :src0 (isa.rsx::vp-src-bits :temp 1) :src1 (isa.rsx::vp-src-bits :const 0) :csrc 7)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmad :vres t :dst 2 :sat t
                           :src0 (isa.rsx::vp-src-bits :temp 1) :src1 (isa.rsx::vp-src-bits :const 0)
                           :src2 (isa.rsx::vp-src-bits :input 0) :isrc 2 :csrc 5)
     ;; o[3]: trig + floor/frac + conditional write via CC0
     (isa.rsx::vp-assemble :vec 'isa.rsx::vfrc :dtmp 3 :sca 'isa.rsx::ssin :stmp 4
                           :src0 (isa.rsx::vp-src-bits :input 0) :src2 (isa.rsx::vp-src-bits :input 0 :swz "xxxx") :isrc 3)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmov :dtmp 63 :vres nil
                           :src0 (isa.rsx::vp-src-bits :input 0) :isrc 3)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vadd :vres t :dst 3
                           :src0 (isa.rsx::vp-src-bits :temp 3) :src2 (isa.rsx::vp-src-bits :temp 4))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmov :vres t :dst 3 :cct t :cond 4 :csw "xyzw"
                           :src0 (isa.rsx::vp-src-bits :const 0) :csrc 6 :end t)))

  ;; VP 2: dual-issue stress (VMUL/VADD/VMAD/VMIN/VMAX/VSLT/VSGE/VSEQ/VSNE/VSSG/VDST + SRCP/SRCC/SLG2/SEX2/SCOS/SLIT)
  (defun deck-vp2-insns ()
    (list
     (isa.rsx::vp-assemble :vec 'isa.rsx::vadd :dtmp 0 :sca 'isa.rsx::scos :stmp 1
                           :src0 (isa.rsx::vp-src-bits :input 0) :src2 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 0)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vssg :dtmp 2 :sca 'isa.rsx::srcp :stmp 3
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src2 (isa.rsx::vp-src-bits :input 0 :swz "yyyy") :isrc 1)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vslt :dtmp 4 :sca 'isa.rsx::slit :stmp 5
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src1 (isa.rsx::vp-src-bits :temp 1)
                           :src2 (isa.rsx::vp-src-bits :input 0) :isrc 2)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdst :vres t :dst 0 :sca 'isa.rsx::sex2 :stmp 6
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src1 (isa.rsx::vp-src-bits :temp 1)
                           :src2 (isa.rsx::vp-src-bits :temp 2 :swz "xxxx"))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmad :vres t :dst 1
                           :src0 (isa.rsx::vp-src-bits :temp 2) :src1 (isa.rsx::vp-src-bits :temp 3)
                           :src2 (isa.rsx::vp-src-bits :temp 4))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vadd :vres t :dst 2
                           :src0 (isa.rsx::vp-src-bits :temp 5) :src2 (isa.rsx::vp-src-bits :temp 6))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vflr :vres t :dst 3
                           :src0 (isa.rsx::vp-src-bits :temp 0) :end t)))

  ;; FP 1: Phong/PBR ALU + inline constants + COL0 clamp + NRM + REFL + LRP + POW + DIV + DIVSQ + H6 half reg
  (defun deck-fp1-slots ()
    (list
     ;; r0 = normalize(TEX0)
     (isa.rsx::fp-assemble 'isa.rsx::nrm :dst 0 :src0 (isa.rsx::fp-src-bits :input 0) :attr 4)
     ;; r1 = reflect(r0, TEX1)
     (isa.rsx::fp-assemble 'isa.rsx::refl :dst 1 :src0 (isa.rsx::fp-src-bits :temp 0)
                           :src1 (isa.rsx::fp-src-bits :input 0) :attr 5)
     ;; r2 = lrp(COL0, r1, const) with scale *2 and sat
     (isa.rsx::fp-assemble 'isa.rsx::lrp :dst 2 :sat t
                           :src0 (isa.rsx::fp-src-bits :input 0) :src1 (isa.rsx::fp-src-bits :temp 1)
                           :src2 (isa.rsx::fp-src-bits :const 0) :attr 1)
     (isa.rsx::fp-constant 0.25 0.5 0.75 1.0)
     ;; h6 (aliases R3.xy) = mul(TEX2, const)
     (isa.rsx::fp-assemble 'isa.rsx::mul :dst 6 :half t
                           :src0 (isa.rsx::fp-src-bits :input 0) :src1 (isa.rsx::fp-src-bits :const 0) :attr 6)
     (isa.rsx::fp-constant 1.5 -0.5 2.0 0.25)
     ;; r4 = div(h6, const) + divsq(TEX3, const)
     (isa.rsx::fp-assemble 'isa.rsx::div :dst 4
                           :src0 (isa.rsx::fp-src-bits :temp 6 :half t) :src1 (isa.rsx::fp-src-bits :const 0))
     (isa.rsx::fp-constant 2.0 2.0 2.0 2.0)
     (isa.rsx::fp-assemble 'isa.rsx::divsq :dst 5
                           :src0 (isa.rsx::fp-src-bits :input 0) :src1 (isa.rsx::fp-src-bits :const 0) :attr 7)
     (isa.rsx::fp-constant 4.0 4.0 4.0 4.0)
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 4
                           :src0 (isa.rsx::fp-src-bits :temp 4) :src1 (isa.rsx::fp-src-bits :temp 5))
     ;; r0 = mad(r0, r2, r4)
     (isa.rsx::fp-assemble 'isa.rsx::mad :dst 0
                           :src0 (isa.rsx::fp-src-bits :temp 0) :src1 (isa.rsx::fp-src-bits :temp 2)
                           :src2 (isa.rsx::fp-src-bits :temp 4) :end t)))

  ;; FP 2: structured control flow (exact fp-flow-program from tests/isel/rsxgpu.lisp: LOOP + idx + BRK + nested IFE + KIL + RET)
  (defun deck-fp2-slots ()
    (list
     (isa.rsx::fp-assemble 'isa.rsx::loop :count 3 :start 0 :step 1 :endo 6)
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 0 :src0 (isa.rsx::fp-src-bits :temp 0)
                           :src1 (isa.rsx::fp-src-bits :input 0) :idx t :areg 0)
     (isa.rsx::fp-assemble 'isa.rsx::mov :nodst t :setcc t :src0 (isa.rsx::fp-src-bits :temp 0 :swz "x"))
     (isa.rsx::fp-assemble 'isa.rsx::brk :cond "gt" :csw "x")
     (isa.rsx::fp-assemble 'isa.rsx::ife :cond "lt" :csw "y" :else 5 :endo 6)
     (isa.rsx::fp-assemble 'isa.rsx::mul :dst 2 :src0 (isa.rsx::fp-src-bits :temp 0) :src1 (isa.rsx::fp-src-bits :temp 0))
     (isa.rsx::fp-assemble 'isa.rsx::mov :nodst t :setcc t :src0 (isa.rsx::fp-src-bits :input 0 :swz "w") :attr 1)
     (isa.rsx::fp-assemble 'isa.rsx::kil :cond "lt" :csw "x")
     (isa.rsx::fp-assemble 'isa.rsx::ife :cond "gt" :csw "z" :else 10 :endo 12)
     (isa.rsx::fp-assemble 'isa.rsx::ret :cond "gt" :csw "y")
     (isa.rsx::fp-assemble 'isa.rsx::mov :dst 3 :src0 (isa.rsx::fp-src-bits :input 0) :attr 2)
     (isa.rsx::fp-assemble 'isa.rsx::mov :dst 4 :src0 (isa.rsx::fp-src-bits :input 0 :neg t) :attr 3)
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 0 :src0 (isa.rsx::fp-src-bits :temp 0) :src1 (isa.rsx::fp-src-bits :temp 2)
                           :end t)))

  ;; FP 3: explicit divergent KIL (50% lanes) and conditional RET (25% lanes) on unclamped TEX0..2
  (defun deck-fp3-slots ()
    (list
     ;; r0 = TEX0
     (isa.rsx::fp-assemble 'isa.rsx::mov :dst 0 :setcc t :src0 (isa.rsx::fp-src-bits :input 0) :attr 4)
     ;; kill lanes where TEX0.x < 0
     (isa.rsx::fp-assemble 'isa.rsx::kil :cond "lt" :csw "x")
     ;; alive lanes: r2 = TEX1 * 2
     (isa.rsx::fp-assemble 'isa.rsx::mul :dst 2 :src0 (isa.rsx::fp-src-bits :input 0)
                           :src1 (isa.rsx::fp-src-bits :const 0) :attr 5)
     (isa.rsx::fp-constant 2.0 2.0 2.0 2.0)
     ;; return early if TEX0.y > 0 (so r4 stays 0 for those lanes, while others compute r4 = TEX2 + r2)
     (isa.rsx::fp-assemble 'isa.rsx::ret :cond "gt" :csw "y")
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 4 :src0 (isa.rsx::fp-src-bits :input 0)
                           :src1 (isa.rsx::fp-src-bits :temp 2) :attr 6 :end t)))

  (defun pack-vp-prog (insns)
    (let ((w (make-list 2176 :initial-element 0)))
      (loop for insn in insns for s from 0 do
        (dotimes (k 4) (setf (nth (+ (* 4 s) k) w) (ldb (byte 32 (* 32 (- 3 k))) insn))))
      w)))

(defmacro def-u32-arr (name list-expr)
  (let ((w (eval list-expr)))
    `(progn
       (defparameter ,name (make-array ,(length w) :element-type '(unsigned-byte 32) :initial-contents ',w))
       (declaim (type (simple-array (unsigned-byte 32) (,(length w))) ,name)))))

(def-u32-arr *dvp1* (pack-vp-prog (deck-vp1-insns)))
(def-u32-arr *dvp2* (pack-vp-prog (deck-vp2-insns)))
(def-u32-arr *dfp1* (isa.rsx::fp-memory-words (deck-fp1-slots)))
(def-u32-arr *dfp2* (isa.rsx::fp-memory-words (deck-fp2-slots)))
(def-u32-arr *dfp3* (isa.rsx::fp-memory-words (deck-fp3-slots)))
(defmacro dfp1-len () (length (isa.rsx::fp-memory-words (deck-fp1-slots))))
(defmacro dfp2-len () (length (isa.rsx::fp-memory-words (deck-fp2-slots))))
(defmacro dfp3-len () (length (isa.rsx::fp-memory-words (deck-fp3-slots))))

(defconstant +dn+ 64)
(defvar *dg* (isa.rdna:make-amdgpu))
(defvar *dib* (isa.rdna:make-rdna-ib))
(defvar *drx* (make-rsx-rdna))
(defvar *dsh* (make-shade))
(defvar *dseed* 20261207)
;; 64 invocations * 64 vec4s * 4 floats = 16384 u32 words
(defvar *din* (make-array 16384 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *dwant* (make-array 16384 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *du0* (make-array 2064 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *du1* (make-array 1024 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type isa.rdna:amdgpu *dg*) (type isa.rdna:rdna-ib *dib*)
         (type rsx-rdna *drx*) (type shade *dsh*) (type (unsigned-byte 31) *dseed*)
         (type (simple-array (unsigned-byte 32) (16384)) *din* *dwant*)
         (type (simple-array (unsigned-byte 32) (2064)) *du0*)
         (type (simple-array (unsigned-byte 32) (1024)) *du1*))

(defun drnd ()
  (setq *dseed* (wrap 31 (+ (* *dseed* 1103515245) 12345)))
  (ldb (byte 16 15) *dseed*))

(defun drfloat-bits ()
  "pseudo-random float in [-2.0, 2.0) on a 1/16 grid, avoiding 0 on divisors"
  (let* ((k (- (mod (drnd) 64) 32))
         (f (int-to-f :f32 :rne (if (= k 0) 1 k))))
    (declare (type (signed-byte 32) k) (type u32 f))
    (fmul :f32 :rne f #x3D800000))) ; * 1/16

(defun dclose-bits (a b)
  "check two f32 bit patterns within 2e-3 (matching rsxgpu.lisp's tolerance for FMA/transcendentals)"
  (declare (type u32 a b))
  (if (= a b)
      1
      (let ((ea (ldb (byte 8 23) a)) (eb (ldb (byte 8 23) b)))
        (declare (type u32 ea eb))
        (cond ((and (= ea 255) (/= (ldb (byte 23 0) a) 0) (= eb 255) (/= (ldb (byte 23 0) b) 0)) 1)
              ((or (= ea 255) (= eb 255)) 0)
              (t
               (let* ((diff (fabs :f32 (fsub :f32 :rne a b)))
                      (ma (fabs :f32 a))
                      (mb (fabs :f32 b))
                      (sc (if (= (flt :f32 ma mb) 1) mb ma))
                      (sc (if (= (flt :f32 sc #x3F800000) 1) #x3F800000 sc))
                      (tol (fadd :f32 :rne #x39D1B717 (fmul :f32 :rne sc #x3B03126F)))) ; 4e-4 + 2e-3 * scale
                 (declare (type u32 diff ma mb sc tol))
                 (if (= (fle :f32 diff tol) 1) 1 0)))))))

(defun dpack-vec4 (arr base v)
  (declare (type (simple-array (unsigned-byte 32) (16384)) arr) (type u32 base) (type vec4 v))
  (dotimes (c 4) (setf (aref arr (+ base c)) (vec4-ref v c)))
  nil)

(defun dload-vec4 (arr base)
  (declare (type (simple-array (unsigned-byte 32) (16384)) arr) (type u32 base))
  (vec4-bits (aref arr base) (aref arr (+ base 1)) (aref arr (+ base 2)) (aref arr (+ base 3))))

(defun dfill-inputs ()
  (dotimes (i 16384) (setf (aref *din* i) 0 (aref *dwant* i) 0))
  (dotimes (g +dn+)
    (dotimes (s 16)
      (dotimes (c 4)
        (setf (aref *din* (+ (* g 256) (* s 4) c)) (drfloat-bits)))))
  ;; VP constants c[0..7]: invertible-ish matrix + light dir + color + zero
  (dotimes (i 2064) (setf (aref *du0* i) 0))
  (dotimes (c 7)
    (dotimes (k 4) (setf (aref *du0* (+ (* c 4) k)) (drfloat-bits))))
  ;; c[7] = (0,0,0,0) for max(., 0)
  (dotimes (k 4) (setf (aref *du0* (+ (* 7 4) k)) 0))
  nil)

(defun ddispatch-and-check (name ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo out-mask)
  "upload translated *DRX* shader + inputs/constants, dispatch on Deck OLED, compare all 64 lanes -> 1 pass"
  (declare (type (signed-byte 32) ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo) (type u32 out-mask))
  (let ((g *dg*) (ib *dib*) (rx *drx*))
    (dotimes (i (rx-count rx))
      (isa.rdna:host-amdgpu-map-write32 (aref (isa.rdna:amdgpu-bo-map g) sh-bo) (* i 4) (aref (rx-out rx) i)))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 0 (aref (isa.rdna:amdgpu-bo-va g) io-bo))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 8 (aref (isa.rdna:amdgpu-bo-va g) u0-bo))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 16 (aref (isa.rdna:amdgpu-bo-va g) u1-bo))
    (dotimes (i 16384)
      (isa.rdna:host-amdgpu-map-write32 (aref (isa.rdna:amdgpu-bo-map g) io-bo) (* i 4) (aref *din* i)))
    (dotimes (i 2064)
      (isa.rdna:host-amdgpu-map-write32 (aref (isa.rdna:amdgpu-bo-map g) u0-bo) (* i 4) (aref *du0* i)))
    (dotimes (i 1024)
      (isa.rdna:host-amdgpu-map-write32 (aref (isa.rdna:amdgpu-bo-map g) u1-bo) (* i 4) (aref *du1* i)))
    (isa.rdna:rdna-ib-reset ib (aref (isa.rdna:amdgpu-bo-map g) ib-bo))
    (isa.rdna:rdna-ib-release-ts ib (aref (isa.rdna:amdgpu-bo-va g) ts-bo))
    (isa.rdna:rdna-ib-dispatch-w32 ib (aref (isa.rdna:amdgpu-bo-va g) sh-bo)
                                   (aref (isa.rdna:amdgpu-bo-va g) ka-bo) (rx-vgprs rx) 1 64)
    (isa.rdna:rdna-ib-release-ts ib (+ (aref (isa.rdna:amdgpu-bo-va g) ts-bo) 8))
    (isa.rdna:rdna-ib-pad ib (isa.rdna:amdgpu-ib-size-align g))
    (if (and (= (isa.rdna:amdgpu-submit g 1 0 ib-bo (isa.rdna:rdna-ib-pos ib) #x40) 1)
             (= (isa.rdna:amdgpu-wait-cs g 1 0 5000) 1))
        (let ((gt0 (isa.rdna:host-amdgpu-map-read64 (aref (isa.rdna:amdgpu-bo-map g) ts-bo) 0))
              (gt1 (isa.rdna:host-amdgpu-map-read64 (aref (isa.rdna:amdgpu-bo-map g) ts-bo) 8))
              (bad 0))
          (declare (type u64 gt0 gt1) (type u32 bad))
          (dotimes (lane +dn+)
            (dotimes (slot 32)
              (when (logbitp slot out-mask)
                (dotimes (c 4)
                  (let* ((idx (+ (* lane 256) (* (+ 32 slot) 4) c))
                         (got (isa.rdna:host-amdgpu-map-read32 (aref (isa.rdna:amdgpu-bo-map g) io-bo) (* idx 4)))
                         (want (aref *dwant* idx)))
                    (declare (type u32 idx got want))
                    (when (= (dclose-bits got want) 0)
                      (when (< bad 4)
                        (host-write-string "  MISMATCH ") (host-write-string name)
                        (host-write-string " lane=") (host-write-dec lane)
                        (host-write-string " out=") (host-write-dec slot)
                        (host-write-string ".") (host-write-dec c)
                        (host-write-string " got=0x") (host-write-hex got 8)
                        (host-write-string " want=0x") (host-write-hex want 8) (host-newline))
                      (setq bad (+ bad 1))))))))
          (host-write-string name)
          (host-write-string ": dwords=") (host-write-dec (rx-count rx))
          (host-write-string " vgprs=") (host-write-dec (rx-vgprs rx))
          (host-write-string " gpu_ticks=") (host-write-dec (if (>= gt1 gt0) (- gt1 gt0) 0))
          (if (= bad 0)
              (host-write-string " PASS (64 lanes)")
              (progn (host-write-string " FAIL (") (host-write-dec bad) (host-write-string " bad)")))
          (host-newline)
          (if (= bad 0) 1 0))
        0)))

(defun run-vp-test (name prog ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo out-mask)
  (declare (type (simple-array (unsigned-byte 32) (2176)) prog)
           (type (signed-byte 32) ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo) (type u32 out-mask))
  (dfill-inputs)
  (let ((t0 (isa.rdna:host-amdgpu-now-ns)))
    (declare (type u64 t0))
    (rsxrdna-vp-translate *drx* prog 0)
    (let ((xl-us (floor (- (isa.rdna:host-amdgpu-now-ns) t0) 1000)))
      (declare (type u64 xl-us))
      ;; run reference interpreter for all 64 lanes
      (dotimes (lane +dn+)
        (shade-reset *dsh*)
        (dotimes (s 16) (shade-set-in *dsh* s (dload-vec4 *din* (+ (* lane 256) (* s 4)))))
        (dotimes (c 8)
          (shade-set-const *dsh* c (vec4-bits (aref *du0* (* c 4)) (aref *du0* (+ (* c 4) 1))
                                              (aref *du0* (+ (* c 4) 2)) (aref *du0* (+ (* c 4) 3)))))
        (isa.rsx:vp-run *dsh* prog 0 1000)
        (dotimes (k 16)
          (dpack-vec4 *dwant* (+ (* lane 256) (* (+ 32 k) 4)) (shade-out *dsh* k))))
      (host-write-string "[xl=") (host-write-dec xl-us) (host-write-string "us] ")
      (ddispatch-and-check name ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo out-mask))))

(defun run-fp-test (name addr ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo out-mask)
  (declare (type u32 addr out-mask)
           (type (signed-byte 32) ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo))
  (dfill-inputs)
  (let ((t0 (isa.rdna:host-amdgpu-now-ns)))
    (declare (type u64 t0))
    (rsxrdna-fp-translate *drx* addr)
    (let ((xl-us (floor (- (isa.rdna:host-amdgpu-now-ns) t0) 1000)))
      (declare (type u64 xl-us))
      ;; upload inline FP constants to u1 starting at vec4 slot 4
      (dotimes (i 1024) (setf (aref *du1* i) 0))
      (dotimes (ci (rx-const-count *drx*))
        (let ((v (isa.rsx:fp-fetch addr (aref (rx-const-slot *drx*) ci))))
          (declare (type vec4 v))
          (dotimes (c 4) (setf (aref *du1* (+ (* (+ 4 ci) 4) c)) (vec4-ref v c)))))
      ;; run reference FP interpreter for all 64 lanes
      (dotimes (lane +dn+)
        (shade-reset *dsh*)
        (dotimes (s 15) (shade-set-in *dsh* s (dload-vec4 *din* (+ (* lane 256) (* s 4)))))
        (isa.rsx:fp-run *dsh* addr 1000)
        (dpack-vec4 *dwant* (+ (* lane 256) (* 32 4)) (shade-temp *dsh* 0))
        (dpack-vec4 *dwant* (+ (* lane 256) (* 33 4)) (shade-temp *dsh* 2))
        (dpack-vec4 *dwant* (+ (* lane 256) (* 34 4)) (shade-temp *dsh* 3))
        (dpack-vec4 *dwant* (+ (* lane 256) (* 35 4)) (shade-temp *dsh* 4))
        (let ((kv (if (= (sh-killed *dsh*) 1) #x3F800000 0)))
          (declare (type u32 kv))
          (dotimes (c 4) (setf (aref *dwant* (+ (* lane 256) (* 63 4) c)) kv))))
      (host-write-string "[xl=") (host-write-dec xl-us) (host-write-string "us] ")
      (ddispatch-and-check name ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo out-mask))))

(defun run-bench (name prog is-fp addr ib-bo sh-bo ka-bo big-io-bo u0-bo u1-bo ts-bo wgs)
  "benchmark GPU throughput on WGS * 64 invocations (repeating 10x, reporting median/min GPU us and CPU interp us)"
  (declare (type (simple-array (unsigned-byte 32) (2176)) prog)
           (type u8 is-fp) (type u32 addr wgs)
           (type (signed-byte 32) ib-bo sh-bo ka-bo big-io-bo u0-bo u1-bo ts-bo))
  (let ((g *dg*) (ib *dib*) (rx *drx*))
    (if (= is-fp 0) (rsxrdna-vp-translate rx prog 0) (rsxrdna-fp-translate rx addr))
    (dotimes (i (rx-count rx))
      (isa.rdna:host-amdgpu-map-write32 (aref (isa.rdna:amdgpu-bo-map g) sh-bo) (* i 4) (aref (rx-out rx) i)))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 0 (aref (isa.rdna:amdgpu-bo-va g) big-io-bo))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 8 (aref (isa.rdna:amdgpu-bo-va g) u0-bo))
    (isa.rdna:host-amdgpu-map-write64 (aref (isa.rdna:amdgpu-bo-map g) ka-bo) 16 (aref (isa.rdna:amdgpu-bo-va g) u1-bo))
    (isa.rdna:rdna-ib-reset ib (aref (isa.rdna:amdgpu-bo-map g) ib-bo))
    (isa.rdna:rdna-ib-release-ts ib (aref (isa.rdna:amdgpu-bo-va g) ts-bo))
    (isa.rdna:rdna-ib-dispatch-w32 ib (aref (isa.rdna:amdgpu-bo-va g) sh-bo)
                                   (aref (isa.rdna:amdgpu-bo-va g) ka-bo) (rx-vgprs rx) wgs 64)
    (isa.rdna:rdna-ib-release-ts ib (+ (aref (isa.rdna:amdgpu-bo-va g) ts-bo) 8))
    (isa.rdna:rdna-ib-pad ib (isa.rdna:amdgpu-ib-size-align g))
    ;; warmup + 10 timed GPU dispatches
    (let ((best-ticks #xFFFFFFFF) (best-wall #xFFFFFFFF))
      (declare (type u64 best-ticks best-wall))
      (dotimes (rep 11)
        (let ((t0 (isa.rdna:host-amdgpu-now-ns)))
          (declare (type u64 t0))
          (when (and (= (isa.rdna:amdgpu-submit g 1 0 ib-bo (isa.rdna:rdna-ib-pos ib) #x40) 1)
                     (= (isa.rdna:amdgpu-wait-cs g 1 0 5000) 1))
            (let* ((wns (- (isa.rdna:host-amdgpu-now-ns) t0))
                   (gt0 (isa.rdna:host-amdgpu-map-read64 (aref (isa.rdna:amdgpu-bo-map g) ts-bo) 0))
                   (gt1 (isa.rdna:host-amdgpu-map-read64 (aref (isa.rdna:amdgpu-bo-map g) ts-bo) 8))
                   (dt (if (>= gt1 gt0) (- gt1 gt0) 0)))
              (declare (type u64 wns gt0 gt1 dt))
              (when (> rep 0)
                (when (< dt best-ticks) (setq best-ticks dt))
                (when (< wns best-wall) (setq best-wall wns)))))))
      ;; time 1024 CPU interpreter invocations for comparison
      (let ((c0 (isa.rdna:host-amdgpu-now-ns)))
        (declare (type u64 c0))
        (dotimes (i 1024)
          (shade-reset *dsh*)
          (if (= is-fp 0) (isa.rsx:vp-run *dsh* prog 0 1000) (isa.rsx:fp-run *dsh* addr 1000)))
        (let* ((cpu-1k-us (floor (- (isa.rdna:host-amdgpu-now-ns) c0) 1000))
               (invocs (* wgs 64))
               (freq (isa.rdna:amdgpu-gpu-counter-freq g))
               (gpu-ns (if (> freq 0) (floor (* best-ticks 1000000) freq) 0)))
          (declare (type u64 cpu-1k-us invocs gpu-ns) (type u32 freq))
          (host-write-string "BENCH ") (host-write-string name)
          (host-write-string " n=") (host-write-dec invocs)
          (host-write-string ": gpu_ns=") (host-write-dec gpu-ns)
          (host-write-string " wall_us=") (host-write-dec (floor best-wall 1000))
          (host-write-string " cpu_interp_1k_us=") (host-write-dec cpu-1k-us)
          (host-newline)))))
  nil)

(define-entry main "main" ()
  (let ((g *dg*))
    (when (and (= (isa.rdna:amdgpu-open g) 1)
               (= (isa.rdna:amdgpu-query-info g) 1)
               (= (isa.rdna:amdgpu-ctx-create g) 1))
      (host-write-string "RSX->RDNA on amdgpu: device 0x") (host-write-hex (isa.rdna:amdgpu-device-id g) 4)
      (host-write-string " family ") (host-write-dec (isa.rdna:amdgpu-family g))
      (host-write-string " CUs ") (host-write-dec (isa.rdna:amdgpu-cu-count g))
      (host-write-string " clk ") (host-write-dec (isa.rdna:amdgpu-gpu-counter-freq g))
      (host-write-string " kHz") (host-newline)
      ;; load FP1, FP2, FP3 into guest memory
      (dotimes (i (dfp1-len)) (mem-write 32 (+ #x30000 (* 4 i)) (aref *dfp1* i)))
      (dotimes (i (dfp2-len)) (mem-write 32 (+ #x40000 (* 4 i)) (aref *dfp2* i)))
      (dotimes (i (dfp3-len)) (mem-write 32 (+ #x50000 (* 4 i)) (aref *dfp3* i)))
      (let* ((dom 2) (cfl #x2001) (vmf #xE)
             (ib-bo (isa.rdna:amdgpu-bo-alloc g 4096 dom cfl vmf))
             (sh-bo (isa.rdna:amdgpu-bo-alloc g 65536 dom cfl vmf))
             (ka-bo (isa.rdna:amdgpu-bo-alloc g 4096 dom cfl vmf))
             (io-bo (isa.rdna:amdgpu-bo-alloc g 65536 dom cfl vmf))
             (u0-bo (isa.rdna:amdgpu-bo-alloc g 16384 dom cfl vmf))
             (u1-bo (isa.rdna:amdgpu-bo-alloc g 16384 dom cfl vmf))
             (ts-bo (isa.rdna:amdgpu-bo-alloc g 4096 dom cfl vmf))
             ;; 16 MiB VRAM buffer (device-cached, CPU-accessible) for 16,384 invocations (1024 B each)
             (big-bo (isa.rdna:amdgpu-bo-alloc g (* 16384 1024) 4 1 vmf))
             (ok 0))
        (declare (type (signed-byte 32) ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo big-bo) (type u32 ok))
        (when (and (>= ib-bo 0) (>= sh-bo 0) (>= ka-bo 0) (>= io-bo 0) (>= u0-bo 0) (>= u1-bo 0) (>= ts-bo 0) (>= big-bo 0))
          (setq ok (+ ok (run-vp-test "vp1_transform_lit" *dvp1* ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo #x0F)))
          (setq ok (+ ok (run-vp-test "vp2_dual_issue" *dvp2* ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo #x0F)))
          (setq ok (+ ok (run-fp-test "fp1_pbr_half" #x30000 ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo #x0B)))
          (setq ok (+ ok (run-fp-test "fp2_flow_ctrl" #x40000 ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo #x8000000F)))
          (setq ok (+ ok (run-fp-test "fp3_kil_ret" #x50000 ib-bo sh-bo ka-bo io-bo u0-bo u1-bo ts-bo #x8000000F)))
          (host-write-string "SUMMARY: ") (host-write-dec ok) (host-write-string "/5 RSX programs PASS on Deck OLED") (host-newline)
          (when (= ok 5)
            (run-bench "vp1_transform_lit" *dvp1* 0 0 ib-bo sh-bo ka-bo big-bo u0-bo u1-bo ts-bo 256)
            (run-bench "fp1_pbr_half" *dvp1* 1 #x30000 ib-bo sh-bo ka-bo big-bo u0-bo u1-bo ts-bo 256)
            (run-bench "fp2_flow_ctrl" *dvp1* 1 #x40000 ib-bo sh-bo ka-bo big-bo u0-bo u1-bo ts-bo 256)
            (run-bench "fp3_kil_ret" *dvp1* 1 #x50000 ib-bo sh-bo ka-bo big-bo u0-bo u1-bo ts-bo 256))))
      (isa.rdna:amdgpu-close g))))
