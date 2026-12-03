;;;; ussespvx.lisp - USSE programs as SPIR-V modules for a key: translated once, cached (the sceGxm side's entry).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (ussespv-program addr stage key) -> a USSESPV-MODULE: the SPIR-V words
;;;;   (USM-WORDS, USM-COUNT; 0 words when the program cannot be translated:
;;;;   USM-WHY, USM-FAIL-OP, USM-FAIL-PC say why) and the stage interface
;;;;   (USM-IFACE, a SHADE-IFACE: the input and output slots, the uniform
;;;;   bank's size, the samplers) of the GXP program at ADDR, for STAGE (a
;;;;   shade-stage code) under KEY (a USSE-SHADE-KEY: the attributes' kinds,
;;;;   the textures' formats).
;;;;
;;;; The cache keeps +USSESPV-MODULES+ modules by the hash of the program's
;;;; code and literals (GXP-HASH), the stage and the key, as rsxvkpg.lisp
;;;; keeps the RSX's; a miss translates (USSESPV-TRANSLATE), a full cache
;;;; replaces round robin. A module is the cache's: valid until a later call
;;;; replaces it (the caller makes its Vulkan module from it at once).
;;;; A program that fails is cached too, so that it is refused once
;;;; (USC-FAILED counts them).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(ussespv-program ussespv-module usm-words usm-count usm-iface usm-hash usm-stage usm-why usm-fail-op
            usm-fail-pc *ussespv-cache* usc-made usc-failed usc-hits ussespv-cache-reset ussespv-say-why)))

(defmacro ussespv-modules () 32)
(defmacro ussespv-module-words () 32768)

(defstruct (ussespv-module (:conc-name usm-))
  (words (make-array 32768 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32768)))
  (count 0 :type u32)
  (iface (make-shade-iface) :type shade-iface)
  (hash 0 :type (unsigned-byte 64))
  (stage 0 :type u8)
  (why 0 :type u8) (fail-op -1 :type s32) (fail-pc 0 :type u32))

(defstruct (ussespv-cache (:conc-name usc-))
  (x (make-usse-xl) :type usse-xl)
  (mods (let ((v (make-array 32)))
          (dotimes (i 32 v) (setf (aref v i) (make-ussespv-module))))
   :type (simple-array ussespv-module (32)))
  (n 0 :type u32) (next 0 :type u32)
  (made 0 :type u32) (failed 0 :type u32) (hits 0 :type u32))

(declaim (type ussespv-cache *ussespv-cache*))
(defvar *ussespv-cache* (make-ussespv-cache))

(defun ussespv-cache-reset ()
  "forget every module"
  (let ((c *ussespv-cache*))
    (setf (usc-n c) 0 (usc-next c) 0 (usc-made c) 0 (usc-failed c) 0 (usc-hits c) 0))
  nil)

(defun ussespv-say-why (m)
  "the reason module M was not made, as words on the console: the reason, its instruction's name and place"
  (declare (type ussespv-module m))
  (case (usm-why m)
    (1 (host-write-string "an operand bank no source describes"))
    (2 (host-write-string "a register past its bank"))
    (3 (host-write-string "an undefined swizzle channel"))
    (4 (host-write-string "a type with no layout"))
    (5 (host-write-string "a float stored to an integer register or the reverse"))
    (6 (host-write-string "an encoding whose meaning no source gives, or no program"))
    (7 (host-write-string "a constant register past the tables"))
    (32 (host-write-string "an instruction not translated"))
    (33 (host-write-string "it reads its pixel's colour, which this device cannot read in place"))
    (34 (host-write-string "a varying of a kind not translated"))
    (35 (host-write-string "a texture read past the coordinates or the units"))
    (otherwise (host-write-string "?")))
  (when (>= (usm-fail-op m) 0)
    (host-write-string ": ")
    (isa.usse:usse-insn-name (usm-fail-op m))
    (host-write-string " at word ")
    (host-write-udec (usm-fail-pc m)))
  nil)

(defun ussespv-iface-copy (to from)
  (declare (type shade-iface to from))
  (setf (sif-stage to) (sif-stage from) (sif-in-used to) (sif-in-used from) (sif-out-used to) (sif-out-used from)
        (sif-sampler-used to) (sif-sampler-used from) (sif-kills to) (sif-kills from)
        (sif-derivatives to) (sif-derivatives from) (sif-reads-color to) (sif-reads-color from))
  (dotimes (i 32)
    (setf (aref (sif-in-kind to) i) (aref (sif-in-kind from) i) (aref (sif-in-index to) i) (aref (sif-in-index from) i)
          (aref (sif-in-interp to) i) (aref (sif-in-interp from) i)
          (aref (sif-out-kind to) i) (aref (sif-out-kind from) i) (aref (sif-out-index to) i) (aref (sif-out-index from) i)))
  (dotimes (i 2) (setf (aref (sif-bank-size to) i) (aref (sif-bank-size from) i)))
  (dotimes (i 20) (setf (aref (sif-sampler-dim to) i) (aref (sif-sampler-dim from) i)
                        (aref (sif-sampler-flags to) i) (aref (sif-sampler-flags from) i)))
  nil)

(defun ussespv-program (addr stage key)
  "the SPIR-V module and interface of the GXP program at ADDR for STAGE under KEY (cached)"
  (declare (type u32 addr) (type u8 stage) (type usse-shade-key key))
  (let* ((c *ussespv-cache*) (g (isa.usse:gxp-parse addr))
         (h (wrap 64 (* (logxor (wrap 64 (* (logxor (isa.usse:gxp-hash g) (ussespv-key-hash key)) #x100000001B3)) stage)
                        #x100000001B3))))
    (dotimes (i (usc-n c))
      (let ((m (aref (usc-mods c) i)))
        (when (and (= (usm-hash m) h) (= (usm-stage m) stage))
          (setf (usc-hits c) (+ (usc-hits c) 1))
          (return-from ussespv-program m))))
    (let* ((slot (if (< (usc-n c) (ussespv-modules)) (usc-n c) (usc-next c)))
           (m (aref (usc-mods c) slot)) (x (usc-x c)))
      (if (< (usc-n c) (ussespv-modules))
          (setf (usc-n c) (+ (usc-n c) 1))
          (setf (usc-next c) (mod (+ (usc-next c) 1) (ussespv-modules))))
      ;; the key is the caller's: copied into the translator's
      (dotimes (i 16)
        (setf (aref (usk-attr-kind (ux-key x)) i) (aref (usk-attr-kind key) i)
              (aref (usk-tex-format (ux-key x)) i) (aref (usk-tex-format key) i)))
      (setf (usk-harness (ux-key x)) 0 (usk-local-read (ux-key x)) (usk-local-read key)
            (usk-depth-form (ux-key x)) (usk-depth-form key))
      (let ((n (if (= (isa.usse:gxp-fragment g) (if (= stage (gfx-code shade-stage fragment)) 1 0))
                   (ussespv-translate x addr)
                   (progn (setf (ux-why x) 6) 0))))
        (when (> n (ussespv-module-words)) (setq n 0) (setf (ux-why x) 2))
        (setf (usm-hash m) h (usm-stage m) stage (usm-count m) n (usm-why m) (ux-why x)
              (usm-fail-op m) (ux-fail-op x) (usm-fail-pc m) (ux-fail-pc x))
        (dotimes (i n) (setf (aref (usm-words m) i) (aref (ux-words x) i)))
        (ussespv-iface-copy (usm-iface m) (isa.spirv::sps-iface (ux-sh x)))
        (if (= n 0) (setf (usc-failed c) (+ (usc-failed c) 1)) (setf (usc-made c) (+ (usc-made c) 1)))
        m))))
