;;;; vu.lisp - the RSP's vector unit as lanes: its registers and the operations the graphics microcode uses, for the HLE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The graphics HLE (src/sys/n64/gfx/README.md) does the microcode's
;;;; arithmetic as the microcode does it: with the vector unit's own
;;;; operations, so that its RDP commands are the LLE path's to the bit.
;;;; This file holds the vector unit's state for the HLE and one macro for
;;;; each operation the microcode uses. Each macro takes its registers and
;;;; element selectors as constants and expands to the eight lanes as
;;;; straight code: no decode, and the C compiler drops what is not used.
;;;;
;;;; The semantics are src/isa/mips/rspvu.lisp's ([AETHER64] rsp_vu.c), lane
;;;; by lane, here on arrays: *V* the 32 registers of 8 lanes (register R,
;;;; lane N at index 8R + N; lane 0 the most significant, as rspvu.lisp
;;;; reads them), *ACC* the 48-bit accumulators (signed), *VCO*, *VCC*,
;;;; *VCE*, and the reciprocal unit's latches. The reciprocal ROM is
;;;; rspvu.lisp's (RSP-RECIP).
;;;;
;;;; The syntax follows the microcode's assembly ([F3DEX2] f3dex2.s): a
;;;; register is a symbol V0 ... V31 or a name of *VNAMES*; an operand with
;;;; an element selector is (REG SEL): SEL an integer K is [K] (selector 8 +
;;;; K), :Q0 :Q1 are [0q] [1q], :H0 ... :H3 are [0h] ... [3h]. A load or
;;;; store takes (REG BYTE) and a DMEM address form. The single-lane
;;;; operations (VRCP, VMOV, ...) take (VD LANE) and (VT K).
;;;;
;;;; LLE only: nothing (an HLE area).

(in-package :sys.n64.gfx)

;;; ---- the state ----------------------------------------------------------------------------

(declaim (type (simple-array (unsigned-byte 16) (256)) *v*)
         (type (simple-array (signed-byte 64) (8)) *acc*)
         (type (unsigned-byte 16) *vco* *vcc* *divin* *divout*)
         (type (unsigned-byte 8) *vce* *dph*))
(defvar *v* (make-array 256 :element-type '(unsigned-byte 16) :initial-element 0))
(defvar *acc* (make-array 8 :element-type '(signed-byte 64) :initial-element 0))
(defparameter *vco* 0)
(defparameter *vcc* 0)
(defparameter *vce* 0)
(defparameter *divin* 0)
(defparameter *divout* 0)
(defparameter *dph* 0)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vnames ()
    "the microcode's names of vector registers ([F3DEX2] f3dex2.s, \"Register Use Map\")"
    '((vzero . 0) (vone . 1)
      (mxr0i . 8) (mxr1i . 9) (mxr2i . 10) (mxr3i . 11)
      (mxr0f . 12) (mxr1f . 13) (mxr2f . 14) (mxr3f . 15)
      (vvpfgscale . 16) (vvpfgoffset . 17) (vvpmisc . 18) (vfogmask . 19) (vvpnegscale . 21)
      (vpairst . 22) (vpairmvpposf . 23) (vpairmvpposi . 24) (vpairrgba . 27) (vpairalpha37 . 28)
      (vpairnx . 7) (vpairny . 6) (vpairnz . 5) (ltcolor . 29)
      (mvtc0f . 3) (mvtc0i . 4) (mvtc1i . 21) (mvtc1f . 28) (mvtc2i . 30) (mvtc2f . 31)))

  (defun vreg (x)
    "the number of the vector register named X"
    (cond ((integerp x) x)
          ((assoc x (vnames)) (cdr (assoc x (vnames))))
          ((and (symbolp x) (char-equal (char (symbol-name x) 0) #\V)
                (every #'digit-char-p (subseq (symbol-name x) 1))
                (> (length (symbol-name x)) 1))
           (parse-integer (symbol-name x) :start 1))
          (t (error "vu: ~S is not a vector register" x))))

  (defun vsel (s)
    "the element selector of the operand selector S"
    (cond ((null s) 0)
          ((integerp s) (+ 8 s))
          (t (ecase s (:q0 2) (:q1 3) (:h0 4) (:h1 5) (:h2 6) (:h3 7)))))

  (defun vopnd (x)
    "register and element selector of operand X"
    (if (consp x) (values (vreg (first x)) (vsel (second x))) (values (vreg x) 0)))

  (defun velane (e n)
    "the lane of vt that lane N reads through selector E (rspvu.lisp RSP-ELEM)"
    (cond ((< e 2) n)
          ((< e 4) (logior (logand n 6) (logand e 1)))
          ((< e 8) (logior (logand n 4) (logand e 3)))
          (t (logand e 7)))))

;; lane N of register R (both constants), and the same with run-time indices
(defmacro vl (r n) `(aref *v* ,(+ (* (vreg r) 8) n)))
(defmacro vlr (r n) `(aref *v* (+ (* ,r 8) ,n)))

;; the byte B (0 the most significant) of register R, both at run time
(defun vbyte (r b)
  (declare (type u32 r b))
  (let ((l (vlr r (ash (logand b 15) -1))))
    (if (logbitp 0 b) (logand l #xFF) (ash l -8))))

(defun set-vbyte (r b x)
  (declare (type u32 r b x))
  (let* ((i (+ (* r 8) (ash (logand b 15) -1))) (l (aref *v* i)))
    (setf (aref *v* i) (if (logbitp 0 b)
                           (logior (logand l #xFF00) (logand x #xFF))
                           (logior (logand l #xFF) (ash (logand x #xFF) 8)))))
  nil)

;;; ---- DMEM, as the RSP reads it -------------------------------------------------------------

;; a byte at DMEM offset A wrapped to 12 bits; 16 and 32 bits as bytes, each
;; address wrapped (rsp.lisp's RSP-DMEM-READ: an access may be unaligned and
;; wrap at 4 KiB)
(defmacro dmem8 (a) `(mem-read 8 (+ +dmem+ (logand ,a #xFFF))))
(defmacro set-dmem8 (a x) `(mem-write 8 (+ +dmem+ (logand ,a #xFFF)) (logand ,x #xFF)))

(defun %dmem16 (a)
  (declare (type u32 a))
  (if (= (logand a 1) 0)
      (mem-read 16 (+ +dmem+ (logand a #xFFF)))
      (logior (ash (dmem8 a) 8) (dmem8 (+ a 1)))))

(defun %set-dmem16 (a x)
  (declare (type u32 a x))
  (if (= (logand a 1) 0)
      (mem-write 16 (+ +dmem+ (logand a #xFFF)) (logand x #xFFFF))
      (progn (set-dmem8 a (ash x -8)) (set-dmem8 (+ a 1) x)))
  nil)

(defun %dmem32 (a)
  (declare (type u32 a))
  (if (= (logand a 3) 0)
      (mem-read 32 (+ +dmem+ (logand a #xFFF)))
      (logior (ash (dmem8 a) 24) (ash (dmem8 (+ a 1)) 16) (ash (dmem8 (+ a 2)) 8) (dmem8 (+ a 3)))))

(defun %set-dmem32 (a x)
  (declare (type u32 a x))
  (if (= (logand a 3) 0)
      (mem-write 32 (+ +dmem+ (logand a #xFFF)) x)
      (progn (set-dmem8 a (ash x -24)) (set-dmem8 (+ a 1) (ash x -16))
             (set-dmem8 (+ a 2) (ash x -8)) (set-dmem8 (+ a 3) x)))
  nil)

(defmacro dmem16 (a) `(%dmem16 (logand ,a #xFFF)))
(defmacro set-dmem16 (a x) `(%set-dmem16 (logand ,a #xFFF) (logand ,x #xFFFF)))
(defmacro dmem32 (a) `(%dmem32 (logand ,a #xFFF)))
(defmacro set-dmem32 (a x) `(%set-dmem32 (logand ,a #xFFF) (logand ,x #xFFFFFFFF)))

;;; ---- the computational operations -----------------------------------------------------------

;; vd's eight lanes from BODY, evaluated with S lane N of vs and TV lane N
;; of vt through its selector (all read before vd is written); N is bound
;; to the lane, a constant
(defmacro vop ((vd vs vt) (s tv n) &body body)
  (multiple-value-bind (rt e) (vopnd vt)
    (let ((rd (vreg vd)) (rs (vreg vs)) (outs (loop repeat 8 collect (gensym "R"))))
      `(let* (,@(loop for k below 8 for o in outs
                      collect `(,o (let ((,s (vl ,rs ,k)) (,tv (vl ,rt ,(velane e k))) (,n ,k))
                                     (declare (type (unsigned-byte 16) ,s ,tv) (ignorable ,s ,tv ,n))
                                     (the (unsigned-byte 16) (progn ,@body))))))
         ,@(loop for k below 8 for o in outs collect `(setf (vl ,rd ,k) ,o))
         nil))))

(defmacro acc-lo (n x) `(setf (aref *acc* ,n) (logior (logand (aref *acc* ,n) (lognot #xFFFF)) ,x)))

(defmacro clamp-signed (a) `(wrap 16 (saturate -32768 32767 (ash ,a -16))))
(defmacro clamp-unsigned (a)
  (let ((hm (gensym "HM")))
    `(let ((,hm (ash ,a -16))) (cond ((< ,hm 0) 0) ((> ,hm 32767) #xFFFF) (t ,hm)))))
(defmacro clamp-low (a)
  (let ((hm (gensym "HM")))
    `(let ((,hm (ash ,a -16))) (cond ((< ,hm -32768) 0) ((> ,hm 32767) #xFFFF) (t (wrap 16 ,a))))))

(defmacro vproduct (kind s tv)
  (ecase kind
    ((:f :u) `(* (sext 16 ,s) (sext 16 ,tv) 2))
    (:dl `(ash (* ,s ,tv) -16))
    (:dm `(* (sext 16 ,s) ,tv))
    (:dn `(* ,s (sext 16 ,tv)))
    (:dh `(* (* (sext 16 ,s) (sext 16 ,tv)) 65536))))

(defmacro vmul (vd vs vt kind accumulate round)
  `(vop (,vd ,vs ,vt) (s tv n)
     (let ((a (sext 48 (+ ,(cond (accumulate '(aref *acc* n)) (round #x8000) (t 0))
                          (vproduct ,kind s tv)))))
       (setf (aref *acc* n) a)
       ,(ecase kind
          ((:f :dm :dh) '(clamp-signed a))
          (:u '(clamp-unsigned a))
          ((:dl :dn) '(clamp-low a))))))

(defmacro vmulf (vd vs vt) `(vmul ,vd ,vs ,vt :f nil t))
(defmacro vmulu (vd vs vt) `(vmul ,vd ,vs ,vt :u nil t))
(defmacro vmudl (vd vs vt) `(vmul ,vd ,vs ,vt :dl nil nil))
(defmacro vmudm (vd vs vt) `(vmul ,vd ,vs ,vt :dm nil nil))
(defmacro vmudn (vd vs vt) `(vmul ,vd ,vs ,vt :dn nil nil))
(defmacro vmudh (vd vs vt) `(vmul ,vd ,vs ,vt :dh nil nil))
(defmacro vmacf (vd vs vt) `(vmul ,vd ,vs ,vt :f t nil))
(defmacro vmacu (vd vs vt) `(vmul ,vd ,vs ,vt :u t nil))
(defmacro vmadl (vd vs vt) `(vmul ,vd ,vs ,vt :dl t nil))
(defmacro vmadm (vd vs vt) `(vmul ,vd ,vs ,vt :dm t nil))
(defmacro vmadn (vd vs vt) `(vmul ,vd ,vs ,vt :dn t nil))
(defmacro vmadh (vd vs vt) `(vmul ,vd ,vs ,vt :dh t nil))

;; VADD, VSUB: with VCO's carry, saturated; VCO cleared
(defmacro vadd (vd vs vt)
  `(progn (vop (,vd ,vs ,vt) (s tv n)
            (let ((r (+ (sext 16 s) (sext 16 tv) (ldb (byte 1 n) *vco*))))
              (acc-lo n (wrap 16 r))
              (wrap 16 (saturate -32768 32767 r))))
          (setq *vco* 0)))
(defmacro vsub (vd vs vt)
  `(progn (vop (,vd ,vs ,vt) (s tv n)
            (let ((r (- (sext 16 s) (sext 16 tv) (ldb (byte 1 n) *vco*))))
              (acc-lo n (wrap 16 r))
              (wrap 16 (saturate -32768 32767 r))))
          (setq *vco* 0)))

;; VADDC, VSUBC: carry (and not-equal) out to VCO
(defmacro vaddc (vd vs vt)
  `(progn (setq *vco* 0)
          (vop (,vd ,vs ,vt) (s tv n)
            (let ((r (+ s tv)))
              (acc-lo n (wrap 16 r))
              (when (logbitp 16 r) (setq *vco* (logior *vco* (ash 1 n))))
              (wrap 16 r)))))
(defmacro vsubc (vd vs vt)
  `(progn (setq *vco* 0)
          (vop (,vd ,vs ,vt) (s tv n)
            (let ((r (- s tv)))
              (acc-lo n (wrap 16 r))
              (when (< r 0) (setq *vco* (logior *vco* (ash 1 n))))
              (when (/= r 0) (setq *vco* (logior *vco* (ash 1 (+ n 8)))))
              (wrap 16 r)))))

;; VABS: vt times the sign of vs
(defmacro vabs (vd vs vt)
  `(vop (,vd ,vs ,vt) (s tv n)
     (if (logbitp 15 s)
         (let ((a (wrap 16 (- tv))))
           (acc-lo n a)
           (if (= tv #x8000) #x7FFF a))
         (let ((a (if (= s 0) 0 tv)))
           (acc-lo n a)
           a))))

;; VSAR as the microcode writes it: (vreadacc vd :upper | :middle | :lower)
(defmacro vreadacc (vd which)
  (let ((pos (ecase which (:upper 32) (:middle 16) (:lower 0))))
    `(progn ,@(loop for k below 8 collect `(setf (vl ,vd ,k) (ldb (byte 16 ,pos) (aref *acc* ,k)))))))

;; the compares: vd = cond ? s : t, VCC's low byte the conditions, its high byte and VCO cleared
(defmacro vcompare (vd vs vt cond)
  `(let ((cc 0))
     (declare (type (unsigned-byte 16) cc))
     (vop (,vd ,vs ,vt) (s tv n)
       (let* ((ss (sext 16 s)) (ts (sext 16 tv))
              (carry (logbitp n *vco*)) (ne (logbitp (+ n 8) *vco*)) (eq (= ss ts)) (c ,cond)
              (r (if c s tv)))
         (declare (ignorable ss ts carry ne eq))
         (when c (setq cc (logior cc (ash 1 n))))
         (acc-lo n r)
         r))
     (setq *vcc* cc *vco* 0)))

(defmacro vlt (vd vs vt) `(vcompare ,vd ,vs ,vt (or (< ss ts) (and eq carry ne))))
(defmacro veq (vd vs vt) `(vcompare ,vd ,vs ,vt (and eq (not ne))))
(defmacro vne (vd vs vt) `(vcompare ,vd ,vs ,vt (or (not eq) ne)))
(defmacro vge (vd vs vt) `(vcompare ,vd ,vs ,vt (or (> ss ts) (and eq (not (and carry ne))))))

;; VMRG: by VCC; VCO cleared
(defmacro vmrg (vd vs vt)
  `(progn (vop (,vd ,vs ,vt) (s tv n)
            (let ((r (if (logbitp n *vcc*) s tv)))
              (acc-lo n r)
              r))
          (setq *vco* 0)))

;; VCH: clip test high
(defmacro vch (vd vs vt)
  `(let ((cc 0) (co 0) (ce 0))
     (declare (type (unsigned-byte 16) cc co) (type (unsigned-byte 8) ce))
     (vop (,vd ,vs ,vt) (s tv n)
       (let* ((ss (sext 16 s)) (ts (sext 16 tv)) (sign (< (logxor ss ts) 0))
              (le nil) (ge nil) (cle nil) (eq nil) (r 0))
         (declare (type (unsigned-byte 16) r))
         (if sign
             (let ((sum (+ ss ts)))
               (setq le (<= sum 0) ge (< ts 0) cle (= sum -1) eq (= sum 0)
                     r (if le (wrap 16 (- ts)) s)))
             (let ((diff (- ss ts)))
               (setq le (< ts 0) ge (>= diff 0) eq (= diff 0)
                     r (if ge tv s))))
         (when le (setq cc (logior cc (ash 1 n))))
         (when ge (setq cc (logior cc (ash 1 (+ n 8)))))
         (when sign (setq co (logior co (ash 1 n))))
         (unless (or eq cle) (setq co (logior co (ash 1 (+ n 8)))))
         (when cle (setq ce (logior ce (ash 1 n))))
         (acc-lo n r)
         r))
     (setq *vcc* cc *vco* co *vce* ce)))

;; VCL: clip test low (after VCH)
(defmacro vcl (vd vs vt)
  `(let ((cc *vcc*))
     (declare (type (unsigned-byte 16) cc))
     (vop (,vd ,vs ,vt) (s tv n)
       (let ((lo (logbitp n *vcc*)) (hi (logbitp (+ n 8) *vcc*)) (r 0))
         (declare (type (unsigned-byte 16) r))
         (if (logbitp n *vco*)
             (progn
               (unless (logbitp (+ n 8) *vco*)
                 (let* ((sum (+ s tv)) (carry (> sum #xFFFF)) (zero (= (wrap 16 sum) 0)))
                   (setq lo (if (logbitp n *vce*) (or zero (not carry)) (and zero (not carry))))))
               (setq r (if lo (wrap 16 (- tv)) s)))
             (progn
               (unless (logbitp (+ n 8) *vco*)
                 (setq hi (>= s tv)))
               (setq r (if hi tv s))))
         (setq cc (logior (logand cc (lognot (logior (ash 1 n) (ash 1 (+ n 8)))))
                          (if lo (ash 1 n) 0) (if hi (ash 1 (+ n 8)) 0)))
         (acc-lo n r)
         r))
     (setq *vcc* cc *vco* 0 *vce* 0)))

;; VCR: clip test low, one's complement
(defmacro vcr (vd vs vt)
  `(let ((cc 0))
     (declare (type (unsigned-byte 16) cc))
     (vop (,vd ,vs ,vt) (s tv n)
       (let* ((ss (sext 16 s)) (ts (sext 16 tv)) (sign (< (logxor ss ts) 0))
              (le (if sign (<= (+ ss ts 1) 0) (< ts 0)))
              (ge (if sign (< ts 0) (>= (- ss ts) 0)))
              (r (if sign (if le (wrap 16 (lognot tv)) s) (if ge tv s))))
         (when le (setq cc (logior cc (ash 1 n))))
         (when ge (setq cc (logior cc (ash 1 (+ n 8)))))
         (acc-lo n r)
         r))
     (setq *vcc* cc *vco* 0 *vce* 0)))

(defmacro vlogic (vd vs vt form)
  `(vop (,vd ,vs ,vt) (s tv n)
     (let ((v (wrap 16 ,form)))
       (acc-lo n v)
       v)))
(defmacro vand (vd vs vt) `(vlogic ,vd ,vs ,vt (logand s tv)))
(defmacro vor (vd vs vt) `(vlogic ,vd ,vs ,vt (logior s tv)))
(defmacro vxor (vd vs vt) `(vlogic ,vd ,vs ,vt (logxor s tv)))
(defmacro vnxor (vd vs vt) `(vlogic ,vd ,vs ,vt (lognot (logxor s tv))))

;; vcopy and vclr of the microcode's macros
(defmacro vcopy (vd vs) `(vadd ,vd ,vs (vzero 0)))
(defmacro vclr (vd) `(vxor ,vd ,vd ,vd))

;;; ---- the single-lane operations ------------------------------------------------------------

;; every lane's low accumulator slice is vt through e; vd's lane DE takes OUT
(defmacro vsingle ((vd de) vt &body out)
  (multiple-value-bind (rt e) (vopnd vt)
    `(let* ((src (vl ,rt ,(logand e 7))) (o (progn ,@out)))
       (declare (type (unsigned-byte 16) src) (ignorable src))
       ,@(loop for k below 8 collect `(acc-lo ,k (vl ,rt ,(velane e k))))
       (setf (vl ,vd ,de) (wrap 16 o))
       nil)))

(defmacro vrecip-low (vd vt rsq)
  `(vsingle ,vd ,vt
     (let ((r (rsp-recip (if (= *dph* 1) (sext 32 (logior (ash *divin* 16) src)) (sext 16 src)) ,rsq)))
       (setq *divout* (ldb (byte 16 16) (wrap 32 r)) *dph* 0)
       (wrap 16 r))))
(defmacro vrecip-single (vd vt rsq)
  `(vsingle ,vd ,vt
     (let ((r (rsp-recip (sext 16 src) ,rsq)))
       (setq *divout* (ldb (byte 16 16) (wrap 32 r)) *dph* 0)
       (wrap 16 r))))
(defmacro vrecip-high (vd vt)
  `(vsingle ,vd ,vt
     (let ((o *divout*))
       (setq *divin* src *dph* 1)
       o)))

(defmacro vrcp (vd vt) `(vrecip-single ,vd ,vt 0))
(defmacro vrcpl (vd vt) `(vrecip-low ,vd ,vt 0))
(defmacro vrcph (vd vt) `(vrecip-high ,vd ,vt))
(defmacro vrsql (vd vt) `(vrecip-low ,vd ,vt 1))
(defmacro vrsqh (vd vt) `(vrecip-high ,vd ,vt))

;; VMOV: vd[de] = (vt through e)[de]
(defmacro vmov ((vd de) vt)
  (multiple-value-bind (rt e) (vopnd vt)
    `(vsingle (,vd ,de) ,vt (vl ,rt ,(velane e de)))))

;;; ---- moves -----------------------------------------------------------------------------

;; MTC2 rt, vs[e]: the byte E and the next of vs from the low 16 bits of X
(defmacro mtc2 (x (vs e))
  `(let ((v ,x))
     (declare (type u32 v))
     (set-vbyte ,(vreg vs) ,e (ldb (byte 8 8) v))
     ,@(unless (= e 15) `((set-vbyte ,(vreg vs) ,(+ e 1) (ldb (byte 8 0) v))))
     nil))

;; MFC2: the signed 16 bits at byte E of vs
(defmacro mfc2 ((vs e))
  `(sext 16 (logior (ash (vbyte ,(vreg vs) ,e) 8) (vbyte ,(vreg vs) ,(+ e 1)))))

;;; ---- loads and stores (rspvu.lisp's LWC2 and SWC2) ------------------------------------------

;; LBV LSV LLV LDV: SIZE bytes into vt from byte E (not past 16)
(defmacro vload-bytes ((vt e) addr size)
  `(let ((a (wrap 32 ,addr)))
     (declare (type u32 a))
     ,@(loop for b from e below (min (+ e size) 16)
             collect `(set-vbyte ,(vreg vt) ,b (dmem8 (+ a ,(- b e)))))
     nil))
(defmacro lbv (vt addr) `(vload-bytes ,vt ,addr 1))
(defmacro lsv (vt addr) `(vload-bytes ,vt ,addr 2))
(defmacro llv (vt addr) `(vload-bytes ,vt ,addr 4))
(defmacro ldv (vt addr) `(vload-bytes ,vt ,addr 8))

;; LQV: to the 16-byte boundary
(defmacro lqv ((vt e) addr)
  `(let ((a (wrap 32 ,addr)))
     (declare (type u32 a))
     (loop for b of-type u32 from ,e below (min 16 (- ,(+ 16 e) (logand a 15)))
           do (set-vbyte ,(vreg vt) b (dmem8 (+ a (- b ,e)))))
     nil))

;; LPV, LUV: bytes << 8 or << 7, from the 8-aligned base, rotated within 16
(defmacro vload-packed ((vt e) addr shift)
  `(let* ((a (wrap 32 ,addr)) (index (- (logand a 7) ,e)) (base (logand a (lognot 7))))
     (declare (type u32 a base) (type (signed-byte 32) index))
     ,@(loop for k below 8
             collect `(setf (vl ,vt ,k) (ash (dmem8 (+ base (logand (+ index ,k) 15))) ,shift)))
     nil))
(defmacro lpv (vt addr) `(vload-packed ,vt ,addr 8))
(defmacro luv (vt addr) `(vload-packed ,vt ,addr 7))

;; SBV SSV SLV SDV: SIZE bytes from byte E (wrapping within the register)
(defmacro vstore-bytes ((vt e) addr size)
  `(let ((a (wrap 32 ,addr)))
     (declare (type u32 a))
     ,@(loop for k below size
             collect `(set-dmem8 (+ a ,k) (vbyte ,(vreg vt) ,(logand (+ e k) 15))))
     nil))
(defmacro sbv (vt addr) `(vstore-bytes ,vt ,addr 1))
(defmacro ssv (vt addr) `(vstore-bytes ,vt ,addr 2))
(defmacro slv (vt addr) `(vstore-bytes ,vt ,addr 4))
(defmacro sdv (vt addr) `(vstore-bytes ,vt ,addr 8))

;; SQV: to the 16-byte boundary
(defmacro sqv ((vt e) addr)
  `(let ((a (wrap 32 ,addr)))
     (declare (type u32 a))
     (loop for b of-type u32 from ,e below (+ ,e (- 16 (logand a 15)))
           do (set-dmem8 (+ a (- b ,e)) (vbyte ,(vreg vt) b)))
     nil))

;; SPV, SUV: eight bytes, each the high byte of a lane (SPV) or the lane >> 7 (SUV), by the
;; byte's half
(defmacro vstore-packed ((vt e) addr spv)
  `(let ((a (wrap 32 ,addr)))
     (declare (type u32 a))
     ,@(loop for b from e below (+ e 8)
             collect `(set-dmem8 (+ a ,(- b e))
                                 ,(if (if spv (< (logand b 15) 8) (>= (logand b 15) 8))
                                      `(vbyte ,(vreg vt) ,(ash (logand b 7) 1))
                                      `(ldb (byte 8 7) (vl ,vt ,(logand b 7))))))
     nil))
(defmacro spv (vt addr) `(vstore-packed ,vt ,addr t))
(defmacro suv (vt addr) `(vstore-packed ,vt ,addr nil))

;;; ---- the state in and out ------------------------------------------------------------------

(defun vu-from-rsp (rsp)
  "the HLE's vector unit takes the RSP's (what the last microcode left)"
  (declare (type mips rsp))
  (dotimes (r 32)
    (let ((v (aref (mips-rspvr rsp) r)))
      (dotimes (k 8) (setf (vlr r k) (lane-be 16 v k)))))
  (dotimes (k 8) (setf (aref *acc* k) (sext 48 (aref (mips-rspacc rsp) k))))
  (setq *vco* (mips-rspvco rsp) *vcc* (mips-rspvcc rsp) *vce* (mips-rspvce rsp)
        *divin* (mips-rspdivin rsp) *divout* (mips-rspdivout rsp) *dph* (mips-rspdph rsp))
  nil)

(defun vu-to-rsp (rsp)
  "the RSP's vector unit takes the HLE's (what the microcode leaves for the next)"
  (declare (type mips rsp))
  (dotimes (r 32)
    (let ((v 0))
      (declare (type (unsigned-byte 128) v))
      (dotimes (k 8) (setq v (set-lane-be 16 v k (vlr r k))))
      (setf (aref (mips-rspvr rsp) r) v)))
  (dotimes (k 8) (setf (aref (mips-rspacc rsp) k) (wrap 48 (aref *acc* k))))
  (setf (mips-rspvco rsp) *vco* (mips-rspvcc rsp) *vcc* (mips-rspvce rsp) *vce*
        (mips-rspdivin rsp) *divin* (mips-rspdivout rsp) *divout* (mips-rspdph rsp) *dph*)
  nil)
