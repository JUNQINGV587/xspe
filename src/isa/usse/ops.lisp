;;;; ops.lisp - the USSE operand model: banks, register numbers, swizzles, types, loads, stores and repeats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An instruction's operands are slots of USSE-OPS (state.lisp): slot 0 the
;;;; destination, 1-3 the sources 0-2. Each is decoded from a register field,
;;;; a bank field and an extension bit as ScarletNX's usse.c decode_dest,
;;;; decode_src0 and decode_src12 do (ported from Vita3K's
;;;; usse_decode_helpers.cpp) [SCARLETNX] [VITA3K]:
;;;;
;;;;   destination  normal temp out pa indexed1, extended sa special index indexed2
;;;;   source 0     normal temp pa, extended out sa
;;;;   sources 1, 2 normal temp out pa sa, extended indexed1 special imm indexed2
;;;;
;;;; A vector operand's number is doubled (a 64-bit register); a temporary
;;;; past the field's range less 8 (4 undoubled) is an internal register;
;;;; special is a constant (FPCONSTANT, the tables below) or, with bit 6, a
;;;; global (not read here); in the secondary program every register bank
;;;; is SA.
;;;;
;;;; A value is a vec4 of 32-bit lanes (core's VEC4: component x in lane 0):
;;;; a float type's components as f32 bits, an integer type's as the
;;;; integer in 32 bits (a signed one sign-extended). USSE-LOAD reads the
;;;; components of a mask in the slot's type, swizzled, its modifiers
;;;; applied; USSE-STORE writes the components of a mask in the
;;;; destination's type. A component the mask leaves out reads 0 and is not
;;;; written. Component k of a range of registers from word B in type T is
;;;; in word B + k / n at place k mod n, n the components a word holds
;;;; (USSE-PACKED-COUNT).
;;;;
;;;; Repeats (USSE-REP): an instruction with a repeat count runs again with
;;;; each operand's register advanced, by the instruction's repeat mode or
;;;; by the increments SMLSI and SMBO set (Vita3K's get_repeat_offset).
;;;;
;;;; Conversions (USSE-TO-FLOAT, USSE-TO-INT) scale to a type's range where
;;;; asked (usse_utilities.cpp convert_to_float, convert_to_int). The round
;;;; of USSE-TO-INT is GLSL's Round, whose half-way direction the
;;;; implementation chooses; here to even *(unverified)*.

(in-package :isa.usse)

;;; ---- the codes ------------------------------------------------------------------------------------

(defconstant +b-temp+ 0) (defconstant +b-pa+ 1) (defconstant +b-out+ 2) (defconstant +b-sa+ 3)
(defconstant +b-internal+ 4) (defconstant +b-special+ 5) (defconstant +b-global+ 6) (defconstant +b-const+ 7)
(defconstant +b-imm+ 8) (defconstant +b-index+ 9) (defconstant +b-indexed1+ 10) (defconstant +b-indexed2+ 11)
(defconstant +b-pred+ 12) (defconstant +b-invalid+ 13)

(defconstant +t-i8+ 0) (defconstant +t-i16+ 1) (defconstant +t-i32+ 2) (defconstant +t-c10+ 3)
(defconstant +t-f16+ 4) (defconstant +t-f32+ 5) (defconstant +t-u8+ 6) (defconstant +t-u16+ 7)
(defconstant +t-u32+ 8) (defconstant +t-o8+ 9) (defconstant +t-unk+ 10)

(defconstant +sw-x+ 0) (defconstant +sw-y+ 1) (defconstant +sw-z+ 2) (defconstant +sw-w+ 3)
(defconstant +sw-0+ 4) (defconstant +sw-1+ 5) (defconstant +sw-2+ 6) (defconstant +sw-h+ 7) (defconstant +sw-u+ 8)
(defconstant +swz-xyzw+ #x3210)         ; channel k in bits 4k..4k+3

;; the modifiers
(defconstant +f-abs+ 1) (defconstant +f-neg+ 2) (defconstant +f-gpi+ 4)
;; the repeat modes, and the operands' places in the increments
(defconstant +r-external+ 0) (defconstant +r-internal+ 1) (defconstant +r-both+ 2) (defconstant +r-slmsi+ 3)
(defconstant +r-none+ 4)                ; an instruction that has no repeats: every offset 0

;; why an operand cannot be read or written (USSE-WHY, :unsupported)
(defconstant +why-bank+ 1)              ; a bank no source describes (index, indexed, global, predicate as data)
(defconstant +why-range+ 2)             ; a register past its bank
(defconstant +why-swizzle+ 3)           ; an undefined swizzle channel
(defconstant +why-type+ 4)              ; a type with no layout (O8, unknown)
(defconstant +why-kind+ 5)              ; a float stored to an integer register or the reverse
(defconstant +why-encoding+ 6)          ; an encoding whose meaning no source gives (I8MAD, SPEC ...)
(defconstant +why-constant+ 7)          ; a constant register past the tables

(defun usse-type-size (type)
  "the bytes of one component"
  (declare (type (unsigned-byte 8) type))
  (case type ((0 6 9 3) 1) ((1 7 4) 2) (otherwise 4)))

(defun usse-float-type-p (type) (declare (type (unsigned-byte 8) type)) (or (= type 3) (= type 4) (= type 5)))
(defun usse-signed-type-p (type) (declare (type (unsigned-byte 8) type)) (or (= type 0) (= type 1) (= type 2)))

(defun usse-packed-count (type)
  "the components one 32-bit register holds: C10 three, else 4 / size"
  (declare (type (unsigned-byte 8) type))
  (if (= type +t-c10+) 3 (floor 4 (usse-type-size type))))

(defun usse-normalize-range (type)
  "the f32 bits a type's integer range scales to (convert_to_float)"
  (declare (type (unsigned-byte 8) type))
  (case type
    ((6 3) (fconst :f32 255.0)) (0 (fconst :f32 127.0)) (7 (fconst :f32 65535.0)) (1 (fconst :f32 32767.0))
    (8 (fconst :f32 4294967295.0)) (otherwise (fconst :f32 2147483647.0))))

;;; ---- the FPCONSTANT tables (Vita3K usse_constant_table.h, by ScarletNX's usse_constants.inc) ---------
;;; A 32-bit read takes bank 1 for channel y and bank 0 for the others; a
;;; 16-bit read takes bank c for channel c. The F16 tables are written as
;;; the f32 bits of ScarletNX's float literals (C's rounding of them), a
;;; NaN as #x7FC00000 and -NaN as #xFFC00000.

(defmacro define-const-table (name &rest words)
  (let ((var (intern (format nil "*~A*" name))))
    `(progn
       (defparameter ,var (make-array 64 :element-type 'u32 :initial-contents ',words))
       (declaim (type (simple-array u32 (64)) ,var))
       (defun ,name (i)
         (declare (type (unsigned-byte 6) i))
         (aref ,var i)))))

(define-const-table usse-f32-bank0
  #x00000000 #x00000000 #x3F800000 #x3F800000 #x40000000 #x41000000 #x42000000 #x43000000 #x44000000 #x45000000
  #x46000000 #x47000000 #x3F000000 #x3E000000 #x3D000000 #x3C000000 #x3B000000 #x3A000000 #x39000000 #x38000000
  #x402DF854 #x3FB504F3 #x40490FDB #x3F490FDB #x40C90FDB #x41C90FDB #x37800000 #x37800080 #x35D00D01 #x39888889
  #x3CAAAAAB #x3F000000 #x00000000 #x00000000 #x3C003C00 #x44004000 #x54005000 #x64006000 #x74007000 #x34003800
  #x24002800 #x14001800 #x04000800 #x35E2416F #x39A83DA8 #x3E484248 #x4A484648 #x00000000 #x00000000 #x30002555
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #xFFFFFFFF #xFFFFFFFF #xFFFFFFFF #xFFFFFFFF
  #x7FFF7FFF #x7FFF7FFF #x7FFF7FFF #x7FFF7FFF)
(define-const-table usse-f32-bank1
  #x00000000 #x3F800000 #x00000000 #x3F800000 #x40800000 #x41800000 #x42800000 #x43800000 #x44800000 #x45800000
  #x46800000 #x47800000 #x3E800000 #x3D800000 #x3C800000 #x3B800000 #x3A800000 #x39800000 #x38800000 #x37800000
  #x3EBC5AB2 #x3F3504F3 #x3FC90FDB #x3EC90FDB #x41490FDB #x00000000 #x38000000 #x38000100 #x37B60B61 #x3B2AAAAB
  #x3E000000 #x3F800000 #x3C000000 #x00000000 #x3C003C00 #x4C004800 #x5C005800 #x6C006800 #x00007800 #x2C003000
  #x1C002000 #x0C001000 #x00000000 #x00000000 #x00000000 #x36483A48 #x00004E48 #x00000000 #x19550C44 #x3C003800
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x00000000 #x00000000 #x00000000 #x00000000)
(define-const-table usse-f16-bank0
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x00000000 #x00000000 #x3F000000 #x00000000 #x00000000 #x00000000 #x3F800000 #x00000000 #x00000000 #x00000000
  #xC70A8000 #x389E5FF4 #x39FB6008 #x39FB6008 #x39FB6008 #x39FB6008 #x00000000 #x37000006 #x39A01F70 #xB9111F78
  #xBD556085 #x00000000 #x00000000 #x00000000 #x3F800000 #x40000000 #x42000000 #x44000000 #x46000000 #x3F000000
  #x3D000000 #x3AFFFF29 #x38FFFFD5 #x402DE00D #x3FB5013B #x4048FF97 #x40C90069 #x00000000 #x00000000 #x3CAA9F7B
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #xFFC00000 #xFFC00000 #xFFC00000 #xFFC00000
  #x7FC00000 #x7FC00000 #x7FC00000 #x7FC00000)
(define-const-table usse-f16-bank1
  #x00000000 #x00000000 #x3FF00000 #x3FF00000 #x40000000 #x40200000 #x40400000 #x40600000 #x40800000 #x40A00000
  #x40C00000 #x40E00000 #x3FE00000 #x3FC00000 #x3FA00000 #x3F800000 #x3F600000 #x3F400000 #x3F200000 #x3F000000
  #x4005A027 #x3FF6A162 #x4009205C #x3FE9205C #x4019205C #x4039205C #x3EF00000 #x3EF00000 #x3EB9FFD6 #x3F31003F
  #x3F953F7D #x3FE00000 #x00000000 #x00000000 #x3F800000 #x40800000 #x42800000 #x44800000 #x46800000 #x3E800000
  #x3C800000 #x3A7FFFD5 #x387FFFD5 #x3EBC408E #x3F34FFEB #x3FC8FF97 #x4149020C #x00000000 #x00000000 #x3E000000
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #xFFC00000 #xFFC00000 #xFFC00000 #xFFC00000
  #x7FC00000 #x7FC00000 #x7FC00000 #x7FC00000)
(define-const-table usse-f16-bank2
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x43564000 #x389E5FF4 #x39FB6008 #x39FB6008 #x39FB6008 #x00000000 #x00000000 #x37800074 #x396C20FB #xBD556085
  #x00000000 #x00000000 #x00000000 #x00000000 #x3F800000 #x41000000 #x43000000 #x45000000 #x47000000 #x3E000000
  #x3C000000 #x39FFFFD5 #x00000000 #x00000000 #x00000000 #x3F49003F #x41C90000 #x00000000 #x39887F96 #x3F000000
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x00000000 #x00000000 #x00000000 #x00000000)
(define-const-table usse-f16-bank3
  #x00000000 #x3FF00000 #x00000000 #x3FF00000 #x40100000 #x40300000 #x40500000 #x40700000 #x40900000 #x40B00000
  #x40D00000 #x40F00000 #x3FD00000 #x3FB00000 #x3F900000 #x3F700000 #x3F500000 #x3F300000 #x3F100000 #x3EF00000
  #x3FD78034 #x3FE6A162 #x3FF9205C #x3FD9205C #x4029205C #x00000000 #x3F000000 #x3F000000 #x3EF6BF87 #x3F654025
  #x3FC00000 #x3FF00000 #x3F800000 #x00000000 #x3F800000 #x41800000 #x43800000 #x45800000 #x00000000 #x3D800000
  #x3B80006B #x397FFFD5 #x00000000 #x00000000 #x00000000 #x3EC9003F #x00000000 #x00000000 #x3B2A9F7B #x3F800000
  #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000 #x00000000
  #x00000000 #x00000000 #x00000000 #x00000000)

(defun usse-const-bits (num channel size)
  "the FPCONSTANT register NUM's channel CHANNEL (0-3) for a read of SIZE bytes: its bits (4 bytes),
   or its value's f32 bits (2 bytes)"
  (declare (type (unsigned-byte 6) num) (type (unsigned-byte 2) channel) (type (unsigned-byte 3) size))
  (if (= size 4)
      (if (= channel 1) (usse-f32-bank1 num) (usse-f32-bank0 num))
      (case channel (0 (usse-f16-bank0 num)) (1 (usse-f16-bank1 num)) (2 (usse-f16-bank2 num))
        (otherwise (usse-f16-bank3 num)))))

;;; ---- decoding -------------------------------------------------------------------------------------

(defun usse-ops-reset-repeats (o)
  "the increments at program and phase boundaries: repeat i advances i, times 2 (ScarletNX reset_repeats)"
  (declare (type usse-ops o))
  (dotimes (w 4)
    (setf (aref (uo-mult o) w) 2)
    (dotimes (i 17) (setf (aref (uo-inc o) (+ (* 17 w) i)) i)))
  nil)

(defun usse-set-mult (o a b c d)
  (declare (type usse-ops o) (type (unsigned-byte 8) a b c d))
  (setf (aref (uo-mult o) 0) a (aref (uo-mult o) 1) b (aref (uo-mult o) 2) c (aref (uo-mult o) 3) d)
  nil)

(defun usse-slot (o k num bank)
  "slot K := register NUM of BANK, F32, swizzle xyzw, no modifier"
  (declare (type usse-ops o) (type (unsigned-byte 4) k) (type (unsigned-byte 16) num) (type (unsigned-byte 8) bank))
  (setf (aref (uo-num o) k) num (aref (uo-bank o) k) bank (aref (uo-type o) k) +t-f32+
        (aref (uo-swz o) k) +swz-xyzw+ (aref (uo-flags o) k) 0)
  nil)

(defun usse-finalize (o k doubled bits)
  "slot K's bank made final: an internal register past the temporaries, a constant or global, SA in
   the secondary program (finalize_register)"
  (declare (type usse-ops o) (type (unsigned-byte 4) k) (type (unsigned-byte 1) doubled) (type (unsigned-byte 4) bits))
  (let ((limit (- (ash 1 bits) (if (= doubled 1) 8 4))) (bank (aref (uo-bank o) k)) (num (aref (uo-num o) k)))
    (when (and (= bank +b-temp+) (>= num limit))
      (setf (aref (uo-bank o) k) +b-internal+
            (aref (uo-num o) k) (if (= doubled 1) (ash (- num limit) -1) (- num limit))))
    (when (= (aref (uo-bank o) k) +b-special+)
      (if (logbitp 6 num)
          (setf (aref (uo-bank o) k) +b-global+ (aref (uo-num o) k) (logand num #x3F))
          (setf (aref (uo-bank o) k) +b-const+)))
    (let ((b (aref (uo-bank o) k)))
      (when (and (= (uo-secondary o) 1) (/= b +b-internal+) (/= b +b-const+) (/= b +b-imm+))
        (setf (aref (uo-bank o) k) +b-sa+))))
  nil)

(defun usse-operand (o k n bank doubled bits normal extended)
  "slot K from register field N and BANK (the bank field and the extension bit at bit 2): its bank
   from NORMAL or EXTENDED (four bank codes, a byte each), doubled where DOUBLED"
  (declare (type usse-ops o) (type (unsigned-byte 4) k) (type (unsigned-byte 8) n) (type (unsigned-byte 3) bank)
           (type (unsigned-byte 1) doubled) (type (unsigned-byte 4) bits) (type (unsigned-byte 32) normal extended))
  (let ((b (ldb (byte 8 (* 8 (ldb (byte 2 0) bank))) (if (logbitp 2 bank) extended normal))))
    (usse-slot o k (if (and (= doubled 1) (/= b +b-special+) (/= b +b-imm+)) (logand (ash n 1) #xFF) n) b)
    (usse-finalize o k doubled bits)))

;; the bank tables of decode_dest, decode_src0 and decode_src12: code i in byte i
(defconstant +dest-normal+ #x0A010200)    ; temp out pa indexed1
(defconstant +dest-extended+ #x0B090503)  ; sa special index indexed2
(defconstant +src0-normal+ #x0100)        ; temp pa
(defconstant +src0-extended+ #x0302)      ; out sa
(defconstant +src12-normal+ #x03010200)   ; temp out pa sa
(defconstant +src12-extended+ #x0B08050A) ; indexed1 special imm indexed2

(defmacro usse-dest (o k n bank ext doubled bits)
  `(usse-operand ,o ,k ,n (logior ,bank (ash ,ext 2)) ,doubled ,bits +dest-normal+ +dest-extended+))
(defmacro usse-src0 (o k n bank ext doubled bits)
  `(usse-operand ,o ,k ,n (logior ,bank (ash ,ext 2)) ,doubled ,bits +src0-normal+ +src0-extended+))
(defmacro usse-src12 (o k n bank ext doubled bits)
  `(usse-operand ,o ,k ,n (logior ,bank (ash ,ext 2)) ,doubled ,bits +src12-normal+ +src12-extended+))

(defun usse-internal (o k n flags type)
  "slot K the internal register N, with FLAGS, of TYPE"
  (declare (type usse-ops o) (type (unsigned-byte 4) k) (type (unsigned-byte 8) n flags type))
  (usse-slot o k n +b-internal+)
  (setf (aref (uo-flags o) k) flags (aref (uo-type o) k) type)
  nil)

(defun usse-write-mask (bank mask f16)
  "decode_write_mask: MASK as the components the destination's bank takes (F32 in a 64-bit register:
   two; F16: halves; an internal register: four)"
  (declare (type (unsigned-byte 8) bank) (type (unsigned-byte 4) mask) (type (unsigned-byte 1) f16))
  (let ((normal (and (/= bank +b-pa+) (/= bank +b-sa+) (/= bank +b-out+) (/= bank +b-internal+) (/= bank +b-temp+))))
    (cond ((or (= bank +b-internal+) (and (= f16 1) normal)) mask)
          ((= f16 1) (logior (if (logbitp 0 mask) 3 0) (if (logbitp 2 mask) 12 0)))
          (t (logand mask 3)))))

(defun usse-swizzle4 (encoded)
  "twelve bits, three a channel (x lowest) -> the swizzle"
  (declare (type (unsigned-byte 12) encoded))
  (logior (ldb (byte 3 0) encoded) (ash (ldb (byte 3 3) encoded) 4) (ash (ldb (byte 3 6) encoded) 8)
          (ash (ldb (byte 3 9) encoded) 12)))

;; (swz x y z w): a swizzle of channel letters 0-8
(defmacro swz (x y z w) (logior x (ash y 4) (ash z 8) (ash w 12)))

(defun usse-vec34-swizzle (swizz extended type)
  "decode_vec34_swizzle: TYPE 0 scalar, 1 vec3, 2 vec4 (Vita3K's tables)"
  (declare (type (unsigned-byte 4) swizz) (type (unsigned-byte 1) extended) (type (unsigned-byte 2) type))
  (cond ((= type 0)
         (if (= extended 1)
             (swz 8 8 8 8)
             (case swizz (0 (swz 0 0 0 0)) (1 (swz 1 1 1 1)) (2 (swz 2 2 2 2)) (3 (swz 3 3 3 3)) (4 (swz 4 4 4 4))
               (5 (swz 5 5 5 5)) (6 (swz 6 6 6 6)) (7 (swz 7 7 7 7)) (otherwise (swz 8 8 8 8)))))
        ((= type 1)
         (if (= extended 1)
             (case swizz (0 (swz 0 1 1 0)) (1 (swz 1 0 1 0)) (2 (swz 0 0 2 0)) (3 (swz 1 0 0 0)) (4 (swz 0 1 4 0))
               (5 (swz 0 5 4 0)) (6 (swz 4 4 4 0)) (7 (swz 5 5 5 0)) (8 (swz 7 7 7 0)) (9 (swz 6 6 6 0))
               (10 (swz 0 4 4 0)) (otherwise (swz 8 8 8 8)))
             (case swizz (0 (swz 0 0 0 0)) (1 (swz 1 1 1 0)) (2 (swz 2 2 2 0)) (3 (swz 3 3 3 0)) (4 (swz 0 1 2 0))
               (5 (swz 1 2 3 0)) (6 (swz 0 0 1 0)) (7 (swz 0 1 0 0)) (8 (swz 1 1 0 0)) (9 (swz 1 1 2 0))
               (10 (swz 2 0 1 0)) (11 (swz 0 2 1 0)) (12 (swz 1 2 0 0)) (13 (swz 2 1 0 0)) (14 (swz 2 2 1 0))
               (otherwise (swz 0 1 5 0)))))
        (t
         (if (= extended 1)
             (case swizz (0 (swz 1 2 0 3)) (1 (swz 2 3 0 1)) (2 (swz 0 2 3 1)) (3 (swz 1 1 3 3)) (4 (swz 3 1 2 3))
               (5 (swz 3 2 3 2)) (6 (swz 0 1 2 0)) (7 (swz 2 2 3 3)) (8 (swz 0 3 2 0)) (9 (swz 1 1 1 0))
               (10 (swz 1 1 1 2)) (11 (swz 0 2 1 3)) (12 (swz 0 0 0 1)) (13 (swz 2 1 0 3)) (14 (swz 1 1 2 2))
               (otherwise (swz 2 2 2 1)))
             (case swizz (0 (swz 0 0 0 0)) (1 (swz 1 1 1 1)) (2 (swz 2 2 2 2)) (3 (swz 3 3 3 3)) (4 (swz 0 1 2 3))
               (5 (swz 1 2 3 3)) (6 (swz 0 1 2 2)) (7 (swz 0 0 1 2)) (8 (swz 0 1 0 1)) (9 (swz 0 1 3 2))
               (10 (swz 2 0 1 3)) (11 (swz 2 3 2 3)) (12 (swz 1 2 0 2)) (13 (swz 0 0 1 1)) (14 (swz 0 2 3 3))
               (otherwise (swz 0 1 2 5)))))))

(defun usse-modifier (m)
  "decode_modifier: 1 negated, 2 absolute, 3 both"
  (declare (type (unsigned-byte 2) m))
  (case m (1 +f-neg+) (2 +f-abs+) (3 (logior +f-neg+ +f-abs+)) (otherwise 0)))

;;; ---- repeats --------------------------------------------------------------------------------------

(defun usse-rep (o k r which mode)
  "slot K's register offset at repeat R (get_repeat_offset): WHICH 0 src0, 1 src1, 2 src2, 3 dest; MODE
   +r-external+ ... +r-slmsi+"
  (declare (type usse-ops o) (type (unsigned-byte 4) k) (type (unsigned-byte 5) r) (type (unsigned-byte 2) which)
           (type (unsigned-byte 8) mode))
  (let ((bank (aref (uo-bank o) k)))
    (cond ((and (or (= mode +r-internal+) (= mode +r-both+)) (= bank +b-internal+)) r)
          ((logtest (aref (uo-flags o) k) +f-gpi+) 0)
          ((= mode +r-both+) (if (= bank +b-internal+) r (* r 4)))
          ((and (= mode +r-external+) (/= bank +b-internal+)) (* r 4))
          ((= mode +r-slmsi+)
           (let ((inc (aref (uo-inc o) (+ (* 17 which) (min r 16)))))
             (wrap 32 (if (or (<= bank +b-sa+) (= bank +b-pred+) (= bank +b-indexed1+) (= bank +b-indexed2+))
                          (* (sext 32 inc) (aref (uo-mult o) which))
                          inc))))
          (t 0))))

;;; ---- loads and stores (on the invocation: the interpreter) -----------------------------------------

(defun usse-unsupported (cpu why)
  "the operand can't be read or written: :unsupported, the first reason kept"
  (declare (type usse cpu) (type (unsigned-byte 8) why))
  (with-isa (usse)
    (when (= (usse-exc cpu) 0)
      (setf (usse-why cpu) why)
      (raise :unsupported)))
  0)

(defun usse-word (cpu bank i)
  "word I of a register bank"
  (declare (type usse cpu) (type (unsigned-byte 8) bank) (type (unsigned-byte 32) i))
  (with-isa (usse)
    (cond ((>= i (if (= bank +b-internal+) 16 256)) (usse-unsupported cpu +why-range+))
          ((= bank +b-temp+) (reg temp i))
          ((= bank +b-pa+) (reg pa i))
          ((= bank +b-sa+) (reg sa i))
          ((= bank +b-out+) (reg out i))
          ((= bank +b-internal+) (reg fpi i))
          (t (usse-unsupported cpu +why-bank+)))))

(defun usse-set-word (cpu bank i v)
  (declare (type usse cpu) (type (unsigned-byte 8) bank) (type (unsigned-byte 32) i v))
  (with-isa (usse)
    (cond ((>= i (if (= bank +b-internal+) 16 256)) (usse-unsupported cpu +why-range+))
          ((= bank +b-temp+) (set-reg temp i v))
          ((= bank +b-pa+) (set-reg pa i v))
          ((= bank +b-sa+) (set-reg sa i v))
          ((= bank +b-out+) (set-reg out i v))
          ((= bank +b-internal+) (set-reg fpi i v))
          (t (usse-unsupported cpu +why-bank+))))
  nil)

(defun usse-to-float1 (x type signed normal)
  "the integer X (32 bits; SIGNED: two's complement) as an f32, scaled to TYPE's range with NORMAL"
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 8) type) (type (unsigned-byte 1) signed normal))
  (let ((f (int-to-f :f32 :rne (if (= signed 1) (sext 32 x) x))))
    (if (= normal 0)
        f
        (let ((q (fdiv :f32 :rne f (usse-normalize-range type)))
              (lo (if (= type +t-c10+) (fconst :f32 -2.0) (fconst :f32 -1.0))))
          (if (and (= signed 1) (= (flt :f32 q lo) 1)) lo q)))))

(defun usse-to-int1 (f type normal)
  "the f32 F as TYPE's integer (32 bits), from its range with NORMAL: clamped, scaled, rounded"
  (declare (type (unsigned-byte 32) f) (type (unsigned-byte 8) type) (type (unsigned-byte 1) normal))
  (let* ((uns (or (= type +t-u8+) (= type +t-u16+) (= type +t-u32+)))
         (g (if (= normal 0)
                f
                (let* ((lo (if uns 0 (if (= type +t-c10+) (fconst :f32 -2.0) (fconst :f32 -1.0))))
                       (hi (if (= type +t-c10+) (fconst :f32 2.0) (fconst :f32 1.0)))
                       (c (cond ((= (flt :f32 hi f) 1) hi) ((= (flt :f32 f lo) 1) lo) ((fnan-p :f32 f) lo) (t f))))
                  (fround-int :f32 :rne (fmul :f32 :rne c (usse-normalize-range type)))))))
    (if uns
        (wrap 32 (fcvt-to-int :f32 :rtz g 0 4294967295))
        (wrap 32 (fcvt-to-int :f32 :rtz g -2147483648 2147483647)))))

(defun usse-component (cpu bank base k type)
  "component K of the registers from word BASE of BANK, read in TYPE"
  (declare (type usse cpu) (type (unsigned-byte 8) bank type) (type (unsigned-byte 32) base) (type (unsigned-byte 2) k))
  (let* ((per (usse-packed-count type)) (w (usse-word cpu bank (wrap 32 (+ base (floor k per))))) (at (mod k per)))
    (case type
      ((5 2 8) w)
      (4 (fcvt :f32 :f16 :rne (ldb (byte 16 (* 16 at)) w)))
      (6 (ldb (byte 8 (* 8 at)) w))
      (7 (ldb (byte 16 (* 16 at)) w))
      ((0 1) (wrap 32 (if (= type 0) (sext 8 (ldb (byte 8 (* 8 at)) w)) (sext 16 (ldb (byte 16 (* 16 at)) w)))))
      (3 (usse-to-float1 (wrap 32 (sext 10 (ldb (byte 10 (* 10 at)) w))) +t-c10+ 1 1))
      (otherwise (usse-unsupported cpu +why-type+)))))

(defun usse-swizzle-constant (ch float)
  "the value of a constant channel (SW_0 0, SW_1 1, SW_2 2, SW_H 0.5) as a float's bits, or an integer"
  (declare (type (unsigned-byte 4) ch) (type (unsigned-byte 1) float))
  (if (= float 1)
      (case ch (4 0) (5 (fconst :f32 1.0)) (6 (fconst :f32 2.0)) (otherwise (fconst :f32 0.5)))
      (case ch (4 0) (5 1) (6 2) (otherwise 0))))

(defun usse-modify (x flags float)
  "X with the modifiers FLAGS: an absolute value, then a negation (apply_modifiers)"
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 8) flags) (type (unsigned-byte 1) float))
  (let* ((a (if (logtest flags +f-abs+)
                (if (= float 1) (fabs :f32 x) (if (logbitp 31 x) (wrap 32 (- x)) x))
                x)))
    (if (logtest flags +f-neg+) (if (= float 1) (fneg :f32 a) (wrap 32 (- a))) a)))

(defun usse-load (cpu k mask shift)
  "slot K's components of MASK, read at register offset SHIFT -> a vec4 (component c in lane c)"
  (declare (type usse cpu) (type (unsigned-byte 4) k mask) (type (unsigned-byte 32) shift))
  (let* ((o (usse-ops cpu)) (bank (aref (uo-bank o) k)) (num (aref (uo-num o) k)) (type (aref (uo-type o) k))
         (swz (aref (uo-swz o) k)) (flags (aref (uo-flags o) k))
         (int (= bank +b-internal+))
         (type (if int (case type (4 +t-f32+) ((0 1) +t-i32+) ((6 7) +t-u32+) (otherwise type)) type))
         (float (if (usse-float-type-p type) 1 0)))
    (vlanes 32 (c)
      (if (not (logbitp c mask))
          0
          (let ((ch (ldb (byte 4 (* 4 c)) swz)))
            (usse-modify
             (cond ((and (>= ch +sw-0+) (<= ch +sw-h+)) (usse-swizzle-constant ch float))
                   ((> ch +sw-w+) (usse-unsupported cpu +why-swizzle+))
                   ((= bank +b-const+)
                    (cond ((>= num 64) (usse-unsupported cpu +why-constant+))
                          ((= (usse-type-size type) 4) (usse-const-bits num ch 4))
                          ;; a 16-bit read: the value; an integer type its truncation
                          ((= float 1) (usse-const-bits num ch 2))
                          (t (wrap 32 (fcvt-to-int :f32 :rtz (usse-const-bits num ch 2) -2147483648 2147483647)))))
                   ((= bank +b-imm+) (if (= float 1) (int-to-f :f32 :rne num) num))
                   ((or (= bank +b-index+) (= bank +b-indexed1+) (= bank +b-indexed2+) (= bank +b-global+)
                        (= bank +b-special+) (= bank +b-pred+) (= bank +b-invalid+))
                    (usse-unsupported cpu +why-bank+))
                   (int (usse-component cpu bank (wrap 32 (* 4 (+ num shift))) ch type))
                   (t (usse-component cpu bank (wrap 32 (+ num shift)) ch type)))
             flags float))))))

(defun usse-store1 (cpu bank word at type x)
  "X (bits, an integer, or a float's bits for a float type) as component AT of word WORD in TYPE"
  (declare (type usse cpu) (type (unsigned-byte 8) bank type) (type (unsigned-byte 32) word x) (type (unsigned-byte 2) at))
  (case type
    ((5 2 8) (usse-set-word cpu bank word x))
    (4 (usse-set-word cpu bank word (dpb (fcvt :f16 :f32 :rne x) (byte 16 (* 16 at)) (usse-word cpu bank word))))
    ((0 6) (usse-set-word cpu bank word (dpb x (byte 8 (* 8 at)) (usse-word cpu bank word))))
    ((1 7) (usse-set-word cpu bank word (dpb x (byte 16 (* 16 at)) (usse-word cpu bank word))))
    (3 (usse-set-word cpu bank word (dpb (usse-to-int1 x +t-c10+ 1) (byte 10 (* 10 at)) (usse-word cpu bank word))))
    (otherwise (usse-unsupported cpu +why-type+)))
  nil)

(defun usse-store (cpu k v mask shift float)
  "the components of MASK of the vec4 V (FLOAT 1: f32 bits) into slot K, at register offset SHIFT"
  (declare (type usse cpu) (type (unsigned-byte 4) k mask) (type (unsigned-byte 128) v) (type (unsigned-byte 32) shift)
           (type (unsigned-byte 1) float))
  (let* ((o (usse-ops cpu)) (bank (aref (uo-bank o) k)) (num (aref (uo-num o) k)) (type (aref (uo-type o) k))
         (int (= bank +b-internal+))
         (type (if int (if (usse-float-type-p type) +t-f32+ (if (usse-signed-type-p type) +t-i32+ +t-u32+)) type)))
    (cond ((/= (if (usse-float-type-p type) 1 0) float) (usse-unsupported cpu +why-kind+))
          ((not (or (<= bank +b-internal+))) (usse-unsupported cpu +why-bank+))
          (t (let ((base (if int (* 4 (+ num shift)) (+ num shift))) (per (usse-packed-count type)))
               (dotimes (c 4)
                 (when (logbitp c mask)
                   (usse-store1 cpu bank (wrap 32 (+ base (floor c per))) (mod c per) type (lane 32 v c))))))))
  nil)

;; the f32 1.0
(defmacro one () (fconst :f32 1.0))
