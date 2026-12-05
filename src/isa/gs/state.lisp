;;;; state.lisp - the GS as a machine: local memory, its registers, the vertex queue, transfers, the CLUT.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Graphics Synthesizer [GSUM] is driven by writes of 64-bit values to
;;;; its general registers (addresses #x00-#x7F, through the GIF: gif.lisp)
;;;; and by the EE's accesses to its privileged registers (#x12000000 on,
;;;; priv.lisp). Its state:
;;;;
;;;;  - mem:   the 4 MiB local memory, as 1M little-endian words; frame,
;;;;           depth and texture buffers live in it in their swizzled
;;;;           layouts (lmem.lisp). It is kept exact: transfers and reads
;;;;           back see what drawing wrote, byte for byte.
;;;;  - reg:   the last value written to each general register (by
;;;;           address); semantics read their fields with GSF.
;;;;  - priv:  the privileged registers: 0-15 for #x12000000 + 16 i (PMODE
;;;;           ... BGCOLOR), 16-31 for #x12001000 + 16 i (CSR, IMR, BUSDIR,
;;;;           SIGLBLID ...).
;;;;  - the vertex queue (vx vy vz vc vq vs vt vu vv vf, 3 entries): what the
;;;;    drawing kicks see; the current RGBAQ/ST/UV/FOG values (cur-*),
;;;;    and the internal Q a PACKED ST sets (gif.lisp).
;;;;  - transfers (BITBLTBUF/TRXPOS/TRXREG/TRXDIR, HWREG): the position of
;;;;    the next pixel, the bits of an incomplete one (24-bit, 4-bit).
;;;;  - clut:  the CLUT buffer, 256 entries as 32 bits (a 16-bit CLUT's
;;;;           entries in their low halves), loaded by TEX0/TEX2's CLD.
;;;;  - gfx:   the abstract graphics state (src/core/gfx.lisp) the register
;;;;           semantics also describe where it has the concept (scissor,
;;;;           depth, alpha test, blending enable, topology).
;;;;  - counters: draws (primitives drawn), pixels written, transfers,
;;;;           unknown register writes, events (SIGNAL/FINISH/LABEL).

(in-package :isa.gs)

(defconstant +gs-words+ 1048576 "the local memory: 4 MiB")

;;; pixel storage modes [GSUM] "PSM": TEX0, FRAME, ZBUF, BITBLTBUF, DISPFB
(defconstant +psmct32+ #x00)
(defconstant +psmct24+ #x01)
(defconstant +psmct16+ #x02)
(defconstant +psmct16s+ #x0A)
(defconstant +psmt8+ #x13)
(defconstant +psmt4+ #x14)
(defconstant +psmt8h+ #x1B)
(defconstant +psmt4hl+ #x24)
(defconstant +psmt4hh+ #x2C)
(defconstant +psmz32+ #x30)
(defconstant +psmz24+ #x31)
(defconstant +psmz16+ #x32)
(defconstant +psmz16s+ #x3A)

;; (gsf value lo size): the unsigned field of SIZE bits at bit LO of a register value
(defmacro gsf (value lo size) `(ldb (byte ,size ,lo) ,value))

(defstruct (gsm (:conc-name gsm-))
  (mem (make-array 1048576 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (1048576)))
  (reg (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (priv (make-array 32 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (32)))
  ;; the vertex queue: X Y in 12.4 less XYOFFSET, Z, colour RGBA (R low), Q S T, U V (12.4), fog
  (vx (make-array 4 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (4)))
  (vy (make-array 4 :element-type '(signed-byte 32) :initial-element 0) :type (simple-array (signed-byte 32) (4)))
  (vz (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (4)))
  (vc (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (4)))
  (vq (make-array 4 :element-type 'single-float :initial-element 1.0) :type (simple-array single-float (4)))
  (vs (make-array 4 :element-type 'single-float :initial-element 0.0) :type (simple-array single-float (4)))
  (vt (make-array 4 :element-type 'single-float :initial-element 0.0) :type (simple-array single-float (4)))
  (vu (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (4)))
  (vv (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (4)))
  (vf (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0) :type (simple-array (unsigned-byte 8) (4)))
  (vn 0 :type (unsigned-byte 8))          ; vertices queued since the last primitive (or PRIM)
  (vstrip 0 :type (unsigned-byte 32))     ; vertices of the strip or fan so far
  (cur-c #x80000000 :type (unsigned-byte 32))   ; RGBAQ's colour
  (cur-q 1.0 :type single-float)          ; RGBAQ's Q
  (cur-s 0.0 :type single-float)
  (cur-t 0.0 :type single-float)
  (cur-u 0 :type (unsigned-byte 32))
  (cur-v 0 :type (unsigned-byte 32))
  (cur-f 0 :type (unsigned-byte 8))
  (packed-q 1.0 :type single-float)       ; the Q of the last PACKED ST, for the next PACKED RGBAQ
  ;; transfers (xfer.lisp)
  (xfer-dir 3 :type (unsigned-byte 8))    ; TRXDIR's XDIR: 0 host->local, 1 local->host, 2 local->local, 3 none
  (xfer-x 0 :type (unsigned-byte 32))     ; the next pixel, relative to the rectangle's corner
  (xfer-y 0 :type (unsigned-byte 32))
  (xfer-acc 0 :type (unsigned-byte 64))   ; bits of an incomplete pixel (24-bit) not yet written
  (xfer-bits 0 :type (unsigned-byte 8))
  (clut (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (clut-loads 0 :type (unsigned-byte 32)) ; CLUT loads made, and the count GS-STATE last said the CLUT at
  (clut-said #xFFFFFFFF :type (unsigned-byte 32))
  (cbp0 0 :type (unsigned-byte 32))       ; the CLUT base pointers CLD 2..5 compare with
  (cbp1 0 :type (unsigned-byte 32))
  (gfx (make-gfx) :type gfx)
  ;; counters
  (draws 0 :type (unsigned-byte 64))
  (prims 0 :type (unsigned-byte 64))
  (pixels 0 :type (unsigned-byte 64))
  (xfers 0 :type (unsigned-byte 64))
  (events 0 :type (unsigned-byte 32))
  (unknown 0 :type (unsigned-byte 32)))

;; CSR and IMR are the privileged registers 16 and 17
(defmacro gsm-csr (g) `(aref (gsm-priv ,g) 16))
(defmacro gsm-imr (g) `(aref (gsm-priv ,g) 17))

;;; ---- what a presenter that keeps local memory is told ---------------------------------------------
;;; A machine defines these again to keep a copy of local memory on a GPU (src/sys/ps2/show.lisp): what
;;; the reference wrote, and the words of a host to local transfer, each before the reference takes it.

(declaim (notinline gs-written gs-transfer-begun gs-transfer-word gs-reading gs-drawn-elsewhere gs-traced))

(defun gs-traced (g attr)
  "the primitive of attributes ATTR whose vertices are queued is about to be drawn (a machine's trace says it)"
  (declare (type gsm g) (type (unsigned-byte 32) attr) (ignorable g attr))
  nil)

(defun gs-reading (g bp bw psm x0 y0 x1 y1)
  "the reference is about to read pixels X0..X1, Y0..Y1 of a buffer (a CLUT load, a local to host or local to
   local transfer's source, a local to local transfer's destination it writes only part of a page of)"
  (declare (type gsm g) (type (unsigned-byte 32) bp bw x0 y0 x1 y1) (type (unsigned-byte 8) psm)
           (ignorable g bp bw psm x0 y0 x1 y1))
  nil)

(defun gs-drawn-elsewhere (g)
  "the primitive the abstract state holds (GS-STATE) is about to be drawn -> 1 when a presenter drew it, and
   the reference does not; 0 when the reference draws it (and says what it wrote, GS-WRITTEN); 2 when a
   presenter drew it and the reference draws it too, to compare, saying nothing"
  (declare (type gsm g) (ignorable g))
  0)

(defun gs-written (g bp bw psm x0 y0 x1 y1)
  "pixels X0..X1, Y0..Y1 (inclusive, each 0..2047) of the buffer at block BP, BW * 64 wide, of format PSM were
   written by the reference: a primitive drawn, a local to local transfer"
  (declare (type gsm g) (type (unsigned-byte 32) bp bw x0 y0 x1 y1) (type (unsigned-byte 8) psm)
           (ignorable g bp bw psm x0 y0 x1 y1))
  nil)

(defun gs-transfer-begun (g)
  "a host to local transfer begins: BITBLTBUF, TRXPOS and TRXREG hold it"
  (declare (type gsm g) (ignorable g))
  nil)

(defun gs-transfer-word (g value)
  "64 bits of the host to local transfer arrive (HWREG), before the reference stores them"
  (declare (type gsm g) (type (unsigned-byte 64) value) (ignorable g value))
  nil)

(defun gs-reset (g)
  "the GS after a reset: registers zero, CSR's revision and id, IMR all masked, the queue empty"
  (declare (type gsm g))
  (let ((a (gsm-reg g))) (dotimes (i (length a)) (setf (aref a i) 0)))
  (let ((a (gsm-priv g))) (dotimes (i (length a)) (setf (aref a i) 0)))
  ;; CSR: REV #x1B, ID #x55 (bits 16-23, 24-31), FIFO empty (14-15 = 1) [GSUM] "CSR"
  (setf (gsm-csr g) #x551B4000 (gsm-imr g) #xFF00)
  (setf (gsm-vn g) 0 (gsm-vstrip g) 0 (gsm-xfer-dir g) 3 (gsm-xfer-bits g) 0
        (gsm-cur-c g) #x80000000 (gsm-cur-q g) 1.0 (gsm-packed-q g) 1.0)
  nil)
