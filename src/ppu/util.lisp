;;;; util.lisp - the PPU ISA, its register accessors and MSB-0 helpers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; PowerPC manuals number bits MSB-0: bit 0 of an n-bit value is its most
;;;; significant bit. The core (src/core/bits.lisp) is LSB-0; the helpers here
;;;; convert. Encoding strings are written MSB first as everywhere.
;;;;
;;;; The Cell PPU runs in 64-bit mode (MSR[SF] = 1) for user code, so every
;;;; GPR result, CR0 comparison and branch address is 64-bit. Effective
;;;; addresses are 64-bit too; main memory (mem-read/mem-write) takes them
;;;; modulo 2^32, the PS3's user address space.
;;;;
;;;; Every macro below that touches the machine state refers to the variable
;;;; CPU, which definsn binds in every semantics body.

(defisa ppu :width 32 :endian :big :state ppu
  :doc "Cell Broadband Engine PPU: 64-bit PowerPC (PowerISA 2.02) with VMX")

;;; (defppu name (piece...) options-and-body...) is (definsn ppu name ...)
;;; with the encoding string built from pieces: a string is copied, a list
;;; (value width) becomes width binary digits. So the extended opcodes stay
;;; readable as the decimal numbers the manuals use:
;;;   (defppu add ((31 6) "rt:5 ra:5 rb:5 oe:1" (266 9) "rc:1") ...)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ppu-enc (pieces)
    (let ((parts nil))
      (dolist (p pieces)
        (push (if (stringp p)
                  p
                  (let ((s ""))
                    (dotimes (i (second p) s)
                      (setq s (concatenate 'string s
                                           (if (logbitp (- (second p) 1 i) (first p)) "1" "0"))))))
              parts))
      (let ((out "")) (dolist (p (nreverse parts) out) (setq out (concatenate 'string out " " p)))))))

(defmacro defppu (name pieces &rest options-and-body)
  `(definsn ppu ,name ,(ppu-enc pieces) ,@options-and-body))

;;; pending exceptions (ppu-exc), polled by the step function's caller
(defconstant +exc-none+ 0)
(defconstant +exc-trap+ 1)              ; tw/td/twi/tdi condition met
(defconstant +exc-illegal+ 2)           ; undefined or unsupported encoding
(defconstant +exc-spr+ 3)               ; mfspr/mtspr of an unsupported SPR

;;; MSB-0 views

;; bit i (MSB-0) of the n-bit value x
(defmacro msb-bit (n x i) `(bit-at ,x (- ,(1- n) ,i)))

;; w bits of the n-bit value x starting at MSB-0 bit i
(defmacro msb-field (n x i w) `(bit-field ,x (- ,n ,i ,w) ,w))

;; MASK(mb, me) of PowerISA Book I, 64-bit, MSB-0: ones from bit mb to bit me
;; inclusive, wrapping around when mb > me.
(defmacro ppc-mask (mb me)
  (let ((b (gensym "MB")) (e (gensym "ME")))
    `(let* ((,b ,mb) (,e ,me)
            (hi (ash #xFFFFFFFFFFFFFFFF (- ,b)))                  ; bits mb..63
            (lo (wrap 64 (ash #xFFFFFFFFFFFFFFFF (- 63 ,e)))))    ; bits 0..me
       (if (<= ,b ,e) (logand hi lo) (logior hi lo)))))

;; ROTL32(x, n) of Book I: the low word of x doubled (x[32:63] || x[32:63])
;; and rotated left by n, as 64 bits
(defmacro rotl32x (x n)
  (let ((r (gensym "R")))
    `(let ((,r (rotl 32 ,x ,n))) (logior (ash ,r 32) ,r))))

;;; register files

(defmacro gpr (n) `(aref (ppu-gpr cpu) ,n))
;; (RA|0): register ra, or 0 when ra is 0
(defmacro gpr0 (n) (let ((r (gensym "R"))) `(let ((,r ,n)) (if (= ,r 0) 0 (gpr ,r)))))
(defmacro fpr (n) `(aref (ppu-fpr cpu) ,n))
(defmacro vr (n) `(aref (ppu-vr cpu) ,n))

;;; CR: 8 fields of 4 bits, CR0 in the most significant nibble, each field
;;; LT GT EQ SO from its most significant bit down

;; CR bit i, MSB-0 (0 = CR0[LT])
(defmacro cr-bit (i) `(msb-bit 32 (ppu-cr cpu) ,i))
(defmacro set-cr-bit (i v) `(setf (ppu-cr cpu) (dpb ,v (byte 1 (- 31 ,i)) (ppu-cr cpu))))
(defmacro cr-field (n) `(msb-field 32 (ppu-cr cpu) (* 4 ,n) 4))
(defmacro set-cr-field (n v) `(setf (ppu-cr cpu) (dpb ,v (byte 4 (* 4 (- 7 ,n))) (ppu-cr cpu))))

;;; XER (64-bit, PowerPC layout): SO = bit 32, OV = 33, CA = 34 (MSB-0),
;;; the string byte count in bits 57..63

(defmacro xer-so () `(msb-bit 64 (ppu-xer cpu) 32))
(defmacro xer-ov () `(msb-bit 64 (ppu-xer cpu) 33))
(defmacro xer-ca () `(msb-bit 64 (ppu-xer cpu) 34))
(defmacro xer-count () `(msb-field 64 (ppu-xer cpu) 57 7))
(defmacro set-xer-ca (v) `(setf (ppu-xer cpu) (dpb ,v (byte 1 29) (ppu-xer cpu))))
;; OV <- v; SO <- SO | v
(defmacro set-xer-ov (v)
  (let ((o (gensym "OV")))
    `(let ((,o ,v))
       (setf (ppu-xer cpu) (logior (dpb ,o (byte 1 30) (ppu-xer cpu)) (ash ,o 31))))))

;; a CR field value from a comparison: LT GT EQ, and SO copied from XER
(defmacro cmp-field (lt gt)
  (let ((l (gensym "LT")) (g (gensym "GT")))
    `(let ((,l ,lt) (,g ,gt))
       (logior (ash (b2i ,l) 3) (ash (b2i ,g) 2)
               (ash (b2i (not (or ,l ,g))) 1) (xer-so)))))

;; CR field bf <- signed / unsigned comparison of a and b
(defmacro set-cr-cmps (bf a b)
  (let ((x (gensym "A")) (y (gensym "B")))
    `(let ((,x ,a) (,y ,b)) (set-cr-field ,bf (cmp-field (< ,x ,y) (> ,x ,y))))))

;; CR0 <- the 64-bit result v compared with 0 (record forms, Rc = 1)
(defmacro update-cr0 (v) `(set-cr-cmps 0 (sext 64 ,v) 0))

;; the record-form tail every Rc instruction shares
(defmacro rc-cr0 (v) `(when (= rc 1) (update-cr0 ,v)))

;;; next instruction

;; branch: the next instruction is at address target (64-bit)
(defmacro branch-to (target) `(setf (ppu-npc cpu) (wrap 64 ,target)))

;; raise a pending exception; the step function's caller handles it
(defmacro raise (code) `(setf (ppu-exc cpu) ,code))
