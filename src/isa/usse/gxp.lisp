;;;; gxp.lisp - the GXP program (SceGxmProgram) in guest memory: its header, tables, and a run of it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A GXP program is the bytes a game gives sceGxmShaderPatcherRegisterProgram:
;;;; a header, the USSE code of its primary program (once per vertex or
;;;; pixel) and secondary program (once per draw, its results in SA), and
;;;; tables. The layout is ScarletNX's gxp.h (Vita3K's gxm/types.h)
;;;; [SCARLETNX] [VITA3K]; the bytes are little-endian, and an offset field
;;;; counts from where it is. GXP-PARSE resolves the offsets to guest
;;;; addresses.
;;;;
;;;;   header    0 magic "GXP\0", 20 flags (bit 0 fragment, 3 discard, 4 depth,
;;;;             5 sprite coordinates, 6 native colour, 7 fragment colour
;;;;             read), 36 parameter count, 40 parameters, 44 varyings,
;;;;             48 primary registers (u16), 50 secondary registers (u16),
;;;;             52 temporaries, 60 primary count, 64 primary, 68 secondary
;;;;             count, 72 secondary, 76 its end, 88 the literal buffer's
;;;;             bytes, 100 default uniforms, 104 literal data, 112 literal
;;;;             count, 116 literals, 120 uniform buffer count, 124 uniform
;;;;             buffers, 128 dependent sampler count, 132 dependent samplers,
;;;;             144 container count, 148 containers
;;;;   parameter 16 bytes: 0 its name (an offset), 4 category (low 4 bits:
;;;;             attribute, uniform, sampler, auxiliary surface, uniform
;;;;             buffer) and type (high 4: F32 F16 C10 U32 S32 U16 S16 U8 S8
;;;;             aggregate), 5 components (low 4) and container (high 4),
;;;;             6 semantic, 7 semantic index (bit 4 of a sampler's: a cube),
;;;;             8 array size, 12 resource index (its register)
;;;;   container 8 bytes: 0 index (u16), 4 base SA register (u16), 6 size in
;;;;             words (u16); container 14 is the default uniform buffer, 19
;;;;             the base of the literals' and dependent samplers' registers
;;;;   literal   8 bytes: a register from container 19's base, its word
;;;;   dependent sampler  4 bytes: the texture's index times 4 (u16), its SA
;;;;             register from container 19's base (u16)
;;;;   uniform buffer  8 bytes: the buffer (u16; 16 the literal buffer), the
;;;;             register from container 19's base that holds its address
;;;;             (u16), the start in bytes (u32)
;;;;   varyings  vertex: 16 vo1 (bit 11 colour 0, 10 colour 1, 9 fog, 8 point
;;;;             size), 20 vo2 (three bits each of texture coordinates 0-9:
;;;;             1 two components, 2 a third, 4 a fourth); fragment: 8 the
;;;;             output register, 10 the output's type, 12 the count of its
;;;;             input descriptors (u16), 16 those (an offset), 16 bytes each:
;;;;             info, resource, size, components (ScarletNX fragment_inputs)

(in-package :isa.usse)

(defstruct (gxp (:conc-name gxp-))
  (addr 0 :type u32)
  (valid 0 :type u1)                    ; the magic is there
  (fragment 0 :type u1)
  (flags 0 :type u32)
  (param-count 0 :type u32) (params 0 :type u32)
  (varyings 0 :type u32)
  (primary-regs 0 :type u32) (secondary-regs 0 :type u32) (temp-regs 0 :type u32)
  (primary-count 0 :type u32) (primary 0 :type u32)
  (secondary-count 0 :type u32) (secondary 0 :type u32)
  (default-uniforms 0 :type u32)
  (literal-data 0 :type u32) (literal-bytes 0 :type u32)
  (literal-count 0 :type u32) (literals 0 :type u32)
  (ubuf-count 0 :type u32) (ubufs 0 :type u32)
  (dep-count 0 :type u32) (deps 0 :type u32)
  (container-count 0 :type u32) (containers 0 :type u32)
  (vo1 0 :type u32) (vo2 0 :type u32)
  (out-reg 0 :type u8) (out-type 0 :type u8)
  (in-count 0 :type u32) (inputs 0 :type u32)
  (sa-base 0 :type u32))                ; container 19's base register, 0 without one

(defconstant +gxp-magic+ #x00505847)
(defconstant +gxp-default-container+ 14)
(defconstant +gxp-base-container+ 19)

(defmacro gxp-u32 (a) `(usse-mem 32 (wrap 32 ,a)))
(defmacro gxp-u16 (a) `(usse-mem 16 (wrap 32 ,a)))
(defmacro gxp-u8 (a) `(usse-mem 8 (wrap 32 ,a)))
(defun gxp-at (a)
  "the address the offset field at A points to"
  (declare (type u32 a))
  (wrap 32 (+ a (gxp-u32 a))))

(defvar *gxp* (make-gxp))
(declaim (type gxp *gxp*))

(defun gxp-parse (addr)
  "the header of the GXP program at ADDR, its tables' offsets as guest addresses -> *GXP*, which the next call
   fills again; GXP-VALID 0 when it has no magic"
  (declare (type u32 addr))
  (let ((g *gxp*))
    (setf (gxp-addr g) addr (gxp-valid g) (if (= (gxp-u32 addr) +gxp-magic+) 1 0)
          (gxp-flags g) (gxp-u32 (+ addr 20)) (gxp-fragment g) (ldb (byte 1 0) (gxp-u32 (+ addr 20)))
          (gxp-param-count g) (gxp-u32 (+ addr 36)) (gxp-params g) (gxp-at (+ addr 40))
          (gxp-varyings g) (gxp-at (+ addr 44))
          (gxp-primary-regs g) (gxp-u16 (+ addr 48)) (gxp-secondary-regs g) (gxp-u16 (+ addr 50))
          (gxp-temp-regs g) (gxp-u32 (+ addr 52))
          (gxp-primary-count g) (gxp-u32 (+ addr 60)) (gxp-primary g) (gxp-at (+ addr 64))
          (gxp-secondary g) (gxp-at (+ addr 72))
          (gxp-default-uniforms g) (gxp-u32 (+ addr 100))
          (gxp-literal-data g) (gxp-at (+ addr 104)) (gxp-literal-bytes g) (gxp-u32 (+ addr 88))
          (gxp-literal-count g) (gxp-u32 (+ addr 112)) (gxp-literals g) (gxp-at (+ addr 116))
          (gxp-ubuf-count g) (gxp-u32 (+ addr 120)) (gxp-ubufs g) (gxp-at (+ addr 124))
          (gxp-dep-count g) (gxp-u32 (+ addr 128)) (gxp-deps g) (gxp-at (+ addr 132))
          (gxp-container-count g) (gxp-u32 (+ addr 144)) (gxp-containers g) (gxp-at (+ addr 148)))
    ;; the secondary program: its count, or the words between its start and its end where those say more
    (let ((start (gxp-secondary g)) (end (gxp-at (+ addr 76))))
      (setf (gxp-secondary-count g) (if (> end start) (floor (- end start) 8) (gxp-u32 (+ addr 68)))))
    (let ((v (gxp-varyings g)))
      (setf (gxp-vo1 g) (gxp-u32 (+ v 16)) (gxp-vo2 g) (gxp-u32 (+ v 20))
            (gxp-out-reg g) (gxp-u8 (+ v 8)) (gxp-out-type g) (gxp-u8 (+ v 10))
            (gxp-in-count g) (gxp-u16 (+ v 12)) (gxp-inputs g) (gxp-at (+ v 16))))
    (let ((c (gxp-container g +gxp-base-container+)))
      (setf (gxp-sa-base g) (if (= c 0) 0 (gxp-u16 (+ c 4)))))
    g))

;;; ---- the tables ---------------------------------------------------------------------------------

(defun gxp-param (g i) "the address of parameter I" (declare (type gxp g) (type u32 i)) (wrap 32 (+ (gxp-params g) (* 16 i))))
(defun gxp-param-name (p) "the address of a parameter's name" (declare (type u32 p)) (gxp-at p))
(defun gxp-param-category (p) (declare (type u32 p)) (ldb (byte 4 0) (gxp-u8 (+ p 4))))
(defun gxp-param-type (p) (declare (type u32 p)) (ldb (byte 4 4) (gxp-u8 (+ p 4))))
(defun gxp-param-components (p) (declare (type u32 p)) (ldb (byte 4 0) (gxp-u8 (+ p 5))))
(defun gxp-param-container (p) (declare (type u32 p)) (ldb (byte 4 4) (gxp-u8 (+ p 5))))
(defun gxp-param-semantic (p) (declare (type u32 p)) (gxp-u8 (+ p 6)))
(defun gxp-param-semantic-index (p) (declare (type u32 p)) (gxp-u8 (+ p 7)))
(defun gxp-param-array-size (p) (declare (type u32 p)) (gxp-u32 (+ p 8)))
(defun gxp-param-resource (p) (declare (type u32 p)) (gxp-u32 (+ p 12)))

(defun gxp-container (g index)
  "the address of the container INDEX, 0 for none"
  (declare (type gxp g) (type u32 index))
  (let ((c (gxp-containers g)))
    (dotimes (i (min (gxp-container-count g) 64) 0)
      (when (= (gxp-u16 (+ c (* 8 i))) index) (return (wrap 32 (+ c (* 8 i))))))))

(defun gxp-param-store-type (type)
  "a parameter type's register type (ScarletNX parameter_store_type)"
  (declare (type u8 type))
  (case type (0 +t-f32+) (1 +t-f16+) (2 +t-c10+) (3 +t-u32+) (4 +t-i32+) (5 +t-u16+) (6 +t-i16+) (7 +t-u8+)
    (8 +t-i8+) (otherwise +t-f32+)))

(defun gxp-sampler-cube (g resource)
  "1 when the sampler parameter of RESOURCE is a cube (its semantic index's bit 4)"
  (declare (type gxp g) (type u32 resource))
  (dotimes (i (min (gxp-param-count g) 1024) 0)
    (let ((p (gxp-param g i)))
      (when (and (= (gxp-param-category p) 2) (= (gxp-param-resource p) resource))
        (return (ldb (byte 1 4) (gxp-param-semantic-index p)))))))

(defun gxp-hash (g)
  "a hash of the program's code and literals (FNV-1a over the words), for caches"
  (declare (type gxp g))
  (let ((h #xCBF29CE484222325))
    (declare (type (unsigned-byte 64) h))
    (dotimes (i (* 2 (min (gxp-primary-count g) 65536)))
      (setq h (wrap 64 (* (logxor h (gxp-u32 (+ (gxp-primary g) (* 4 i)))) #x100000001B3))))
    (dotimes (i (* 2 (min (gxp-secondary-count g) 65536)))
      (setq h (wrap 64 (* (logxor h (gxp-u32 (+ (gxp-secondary g) (* 4 i)))) #x100000001B3))))
    (dotimes (i (min (gxp-literal-count g) 4096))
      (setq h (wrap 64 (* (logxor h (gxp-u32 (+ (gxp-literals g) (* 4 i) 4))) #x100000001B3))))
    (setq h (wrap 64 (* (logxor h (gxp-flags g)) #x100000001B3)))
    h))

;;; ---- a run (the reference interpreter of a whole program) -----------------------------------------

(defun gxp-setup (cpu g uniforms)
  "the registers a program finds when it starts: the default uniform buffer (its words at UNIFORMS in guest
   memory, 0 for none) from container 14's base, the literals and the dependent samplers from container 19's"
  (declare (type usse cpu) (type gxp g) (type u32 uniforms))
  (let ((c (gxp-container g +gxp-default-container+)))
    (when (and (/= uniforms 0) (/= c 0))
      (let ((start (gxp-u16 (+ c 4))) (n (gxp-u16 (+ c 6))))
        (dotimes (k n)
          (when (< (+ start k) 256)
            (setf (aref (usse-sa cpu) (+ start k)) (gxp-u32 (+ uniforms (* 4 k)))))))))
  (let ((base (gxp-sa-base g)))
    (dotimes (i (min (gxp-literal-count g) 256))
      (let ((r (+ base (gxp-u32 (+ (gxp-literals g) (* 8 i))))))
        (when (< r 256) (setf (aref (usse-sa cpu) r) (gxp-u32 (+ (gxp-literals g) (* 8 i) 4))))))
    (dotimes (i (min (gxp-dep-count g) 256))
      (let ((tex (floor (gxp-u16 (+ (gxp-deps g) (* 4 i))) 4)) (r (+ base (gxp-u16 (+ (gxp-deps g) (* 4 i) 2)))))
        (when (and (< tex 16) (< r 256)) (setf (aref (usse-dependent cpu) r) (+ tex 1))))))
  nil)

(defun gxp-run (cpu g uniforms limit)
  "run the GXP program G on CPU, whose PA (the attributes or varyings) the caller filled after USSE-RESET:
   its setup (GXP-SETUP), the secondary program, then the primary -> the exception code (0: it ran to its end)"
  (declare (type usse cpu) (type gxp g) (type u32 uniforms limit))
  (setf (usse-fragment cpu) (gxp-fragment g))
  (gxp-setup cpu g uniforms)
  (when (> (gxp-secondary-count g) 0)
    (setf (uo-secondary (usse-ops cpu)) 1)
    (usse-run cpu (gxp-secondary g) (gxp-secondary-count g) limit)
    (setf (uo-secondary (usse-ops cpu)) 0)
    (usse-ops-reset-repeats (usse-ops cpu)))
  (when (= (usse-exc cpu) 0)
    (setf (usse-steps cpu) 0)
    (usse-run cpu (gxp-primary g) (gxp-primary-count g) limit))
  (usse-exc cpu))

;;; ---- a GXP written (the host role, at build time) ------------------------------------------------
;;;
;;; Where the SGX is the GPU host, a presenter's programs are GXPs it writes when it is built: the
;;; header above with only what a program without parameters needs, its primary program, no
;;; secondary one, no literals, uniforms or containers. A vertex program says its varyings (vo1,
;;; vo2); a fragment program its inputs (ScarletNX fragment_inputs: 16 bytes each, info, resource,
;;; size, components), its colour's output register and type (0: F32, in PA from register 0).
;;;
;;;   (gxp-image words :fragment f :vo1 v :vo2 v :inputs ((info size) ...)) -> the GXP as u32 words

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun gxp-image (code &key (fragment 0) (vo1 0) (vo2 0) inputs (temps 16))
    "the GXP of primary program CODE (64-bit words) -> its bytes as little-endian u32 words"
    (let* ((code-at 256) (n (+ (/ code-at 4) (* 2 (length code))))
           (w (make-array n :initial-element 0))
           (empty 152) (vary 160) (ins 192))
      (flet ((put (at v) (setf (aref w (/ at 4)) (ldb (byte 32 0) v)))
             (off (at to) (setf (aref w (/ at 4)) (ldb (byte 32 0) (- to at)))))
        (put 0 #x00505847)
        (put 20 fragment)
        (off 40 empty) (off 44 vary)
        (put 52 temps)
        (put 60 (length code)) (off 64 code-at)
        (off 72 code-at) (off 76 code-at)
        (off 104 empty) (off 116 empty) (off 124 empty) (off 132 empty) (off 148 empty)
        (if (= fragment 1)
            (progn (put (+ vary 8) 0)              ; the output register 0, type 0 (F32)
                   (put (+ vary 12) (length inputs))
                   (off (+ vary 16) ins)
                   (loop for (info size) in inputs for i from 0
                         do (put (+ ins (* 16 i)) info) (put (+ ins (* 16 i) 8) size)))
            (progn (put (+ vary 16) vo1) (put (+ vary 20) vo2)))
        (loop for c in code for i from 0
              do (put (+ code-at (* 8 i)) (ldb (byte 32 0) c))
                 (put (+ code-at (* 8 i) 4) (ldb (byte 32 32) c))))
      (coerce w 'list))))
