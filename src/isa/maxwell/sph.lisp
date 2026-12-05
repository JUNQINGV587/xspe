;;;; sph.lisp - the shader program header (SPH): its fields, the attribute words its maps name, a dual vertex program's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A Maxwell program starts with a header of +SPH-WORDS+ (20) words; its
;;;; code follows at word 20 (byte 80). The fields are NVIDIA's
;;;; ([OPENGPUDOC] cla097sph.h, gen/sph.lisp: SPHV3T1_ for type 1, the
;;;; vertex, tessellation and geometry programs, and SPHV3T2_ for type 2, the
;;;; pixel programs), read by name with MXS: (mxs :vtg words shader-type),
;;;; (mxs :ps words generic-imap-x 3). SPH_TYPE, at the same bits in both,
;;;; says which.
;;;;
;;;; The maps. IMAP says which input attribute words a program reads, OMAP
;;;; which output words it writes ([OPENGPUDOC] Shader-Program-Header.html,
;;;; Tables 8 on). In type 1 each is one bit for each 4-byte attribute word,
;;;; in address order: the word at address a is IMAP bit a/4 and OMAP bit
;;;; a/4. Two facts place them: generic vector 0 is the word at 0x80
;;;; ([SCARLETNX] sm53_io.sail's header), and GENERIC_IMAP_X(0) and
;;;; GENERIC_OMAP_X(0) are its bits (gen/sph.lisp). So IMAP starts at bit
;;;; 160 and OMAP at bit 400, as Mesa writes them ([MESANVC0]
;;;; nvc0_vtgp_gen_header: hdr[5 + a / 32] for input word a, hdr[13 + (a -
;;;; 0x10) / 32] for output word a), and the position at 0x70 is
;;;; IMAP_POSITION_X, the primitive's number at 0x60 IMAP_PRIMITIVE_ID, the
;;;; vertex at 0x2fc IMAP_VERTEX_ID, as the field order gives.
;;;;
;;;; Type 2 is not one bit for each word: a generic, colour or texture
;;;; coordinate word has two bits, its interpolation (0 unused, 1 constant,
;;;; 2 perspective, 3 screen linear), and its other words one. Its regions,
;;;; each from the first field of its kind in gen/sph.lisp and the word's
;;;; address (Mesa's nvc0_fp_gen_header writes the same places):
;;;;
;;;;   0x000-0x07c  one bit, at 160 + a/4 (as type 1)
;;;;   0x080-0x27c  the generics, two bits at GENERIC_IMAP_X(0) + 2 (a - 0x80)/4
;;;;   0x280-0x29c  the front colours, two bits at IMAP_COLOR_DIFFUSE_RED + 2 (a - 0x280)/4
;;;;   0x2c0-0x2fc  one bit at IMAP_CLIP_DISTANCE0 + (a - 0x2c0)/4
;;;;   0x300-0x39c  the texture coordinates, two bits at TEX_IMAP_S(0) + 2 (a - 0x300)/4
;;;;
;;;; A pixel program's OMAP is its colour targets' components
;;;; (OMAP_RED(i) ...), the sample mask and the depth: no attribute words.
;;;;
;;;;   (mx-sph-input words a)    type 1: 1 if the program reads the word at
;;;;                             address A; type 2: the word's interpolation
;;;;                             (two bits) or its bit
;;;;   (mx-sph-output words a)   type 1: 1 if it writes the word at A
;;;;   (mx-sph-dual a b out)     OUT the header of a dual vertex program
;;;;                             (VertexA A and VertexB B, NVN's)
;;;;
;;;; A dual vertex program (the maintainer's choice, step 9's Q5 (b)):
;;;; B's header with the union of A's and B's IMAP and OMAP. UNVERIFIED:
;;;; ScarletNX takes B's header alone, and no source says what the hardware
;;;; reads; an Amberlith case is to settle it.
;;;;
;;;; UNVERIFIED: IMAP_TESSELLATION_LOD_LEFT ... _INTERIOR_V are the words
;;;; 0x10-0x24 by this reading, where ScarletNX's translator has a patch's
;;;; tessellation levels at 0x00-0x1f; Mesa writes no IMAP bit for a patch
;;;; word. Tessellation is not described yet.

(in-package :isa.maxwell)

(defconstant +sph-words+ 20)
(defconstant +sph-type-vtg+ (mxsv :vtg sph-type type-01-vtg))
(defconstant +sph-type-ps+ (mxsv :vtg sph-type type-02-ps))

;;; where the maps start: generic vector 0's bit less its word's number (0x80 / 4)
(defconstant +sph-imap-bit+ (- (mx-sph-lo :vtg 'generic-imap-x) (/ #x80 4)))
(defconstant +sph-omap-bit+ (- (mx-sph-lo :vtg 'generic-omap-x) (/ #x80 4)))
(defconstant +sph-ps-generic-bit+ (mx-sph-lo :ps 'generic-imap-x))
(defconstant +sph-ps-color-bit+ (mx-sph-lo :ps 'imap-color-diffuse-red))
(defconstant +sph-ps-clip-bit+ (mx-sph-lo :ps 'imap-clip-distance0))
(defconstant +sph-ps-tex-bit+ (mx-sph-lo :ps 'tex-imap-s))

;; the W bits of WORDS at bit B (they do not cross a word)
(defun mx-sph-bits (words b w)
  (declare (type (simple-array (unsigned-byte 32) (20)) words) (type (unsigned-byte 16) b w))
  (logand (ash (aref words (ash b -5)) (- (logand b 31))) (- (ash 1 w) 1)))

(defun mx-sph-input (words a)
  "what the header WORDS says of the input attribute word at byte address A (see the header)"
  (declare (type (simple-array (unsigned-byte 32) (20)) words) (type (unsigned-byte 32) a))
  (let ((n (ash a -2)))
    (cond ((>= a #x400) 0)
          ((/= (mxs :vtg words sph-type) +sph-type-ps+) (mx-sph-bits words (+ +sph-imap-bit+ n) 1))
          ((< a #x80) (mx-sph-bits words (+ +sph-imap-bit+ n) 1))
          ((< a #x280) (mx-sph-bits words (+ +sph-ps-generic-bit+ (* 2 (- n #x20))) 2))
          ((< a #x2a0) (mx-sph-bits words (+ +sph-ps-color-bit+ (* 2 (- n #xa0))) 2))
          ((< a #x2c0) 0)
          ((< a #x300) (mx-sph-bits words (+ +sph-ps-clip-bit+ (- n #xb0)) 1))
          ((< a #x3a0) (mx-sph-bits words (+ +sph-ps-tex-bit+ (* 2 (- n #xc0))) 2))
          (t 0))))

(defun mx-sph-output (words a)
  "1 if the type 1 header WORDS says its program writes the output attribute word at byte address A"
  (declare (type (simple-array (unsigned-byte 32) (20)) words) (type (unsigned-byte 32) a))
  (if (or (>= a #x400) (/= (mxs :vtg words sph-type) +sph-type-vtg+))
      0
      (mx-sph-bits words (+ +sph-omap-bit+ (ash a -2)) 1)))

(defun mx-sph-dual (a b out)
  "OUT the header of the dual vertex program of A and B: B's, its maps A's and B's (UNVERIFIED, see the header)"
  (declare (type (simple-array (unsigned-byte 32) (20)) a b out))
  (dotimes (i +sph-words+)
    (setf (aref out i)
          (if (< (* 32 i) +sph-imap-bit+) (aref b i) (logior (aref a i) (aref b i)))))
  out)
