;;;; spec.lisp - the VAX operand specifiers: every addressing mode as one decoder, driven by the access and data type.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Operand Specifiers" and "Addressing Modes" *(unverified:
;;;; every fact of this file is from memory)*. A specifier is a byte, the
;;;; mode in bits 7-4 and the register Rn in bits 3-0, and what follows it
;;;; in the stream:
;;;;
;;;;   0-3  short literal: the 6 bits of the byte (below)
;;;;   4    index [Rx]: a base specifier follows (below)
;;;;   5    register Rn          6  register deferred (Rn)
;;;;   7    autodecrement -(Rn)  8  autoincrement (Rn)+   9  @(Rn)+
;;;;   A B  byte displacement B^d(Rn), deferred @B^d(Rn)
;;;;   C D  word displacement, deferred
;;;;   E F  longword displacement, deferred
;;;;
;;;; With Rn = PC (R15): 8 is immediate #x (the operand's bytes follow), 9 is
;;;; absolute @#a (a longword address follows), A-F are PC-relative, from
;;;; the address after the displacement; 5, 6 and 7 are UNPREDICTABLE.
;;;; Autoincrement and autodecrement step by the operand's size (the size
;;;; of its data type, for an address operand too), and index mode adds
;;;; Rx times that size to the base's address.
;;;;
;;;; What each access allows (anything else is a reserved addressing mode
;;;; fault, SCB #x1C):
;;;;   read     all; a literal or an immediate is the value
;;;;   modify, write   not a literal; immediate is UNPREDICTABLE
;;;;   address  not a literal, not a register; immediate gives the address
;;;;            of the data in the stream
;;;;   field    (v) as address, but a register is the field's base register
;;;;   index    the base not a literal, a register or an index; Rx not PC;
;;;;            Rx the base's autoincrement or autodecrement register is
;;;;            UNPREDICTABLE, as is an immediate base
;;;; A register operand wider than a longword is Rn, Rn+1 (Rn+2, Rn+3), Rn
;;;; the low longword; one that would reach PC is UNPREDICTABLE. A register
;;;; written at a byte or a word keeps its other bits.
;;;;
;;;; The short literal of a read operand is the integer 0-63 for an
;;;; integer type; for a floating type, bits 5-3 are an exponent e and bits
;;;; 2-0 a fraction f, the value (8 + f)/16 * 2^e (0.5 to 120): the biased
;;;; exponent 128 + e (F, D), 1024 + e (G), 16384 + e (H) and f the three
;;;; leading fraction bits [VAXARM], "Literal Mode" *(unverified)*.
;;;;
;;;; A LOC, the place of an operand (the decoder's result for modify, write
;;;; and field operands): bit 32 1 for a register (its number in bits 3-0),
;;;; else the address in bits 31-0.

(in-package :isa.vax)

(defmacro loc-reg-p (loc) `(= (bit-at ,loc 32) 1))
(defmacro loc-val (loc) `(wrap 32 ,loc))
(defmacro reg-loc (n) `(logior (ash 1 32) ,n))

;; the BYTES-byte value at LOC
(defmacro loc-read (bytes loc)
  `(if (loc-reg-p ,loc)
       (let ((n (wrap 4 ,loc)))
         ,(case bytes
            ((1 2 4) `(wrap ,(* 8 bytes) (reg r n)))
            (8 `(logior (reg r n) (ash (reg r (+ n 1)) 32)))
            (t `(logior (reg r n) (ash (reg r (+ n 1)) 32) (ash (reg r (+ n 2)) 64) (ash (reg r (+ n 3)) 96)))))
       (rd ,(* 8 bytes) (loc-val ,loc))))

;; write the BYTES-byte V at LOC
(defmacro loc-write (bytes loc v)
  (let ((x (gensym "V")))
    `(let ((,x ,v))
       (if (loc-reg-p ,loc)
           (let ((n (wrap 4 ,loc)))
             ,(case bytes
                ((1 2) `(set-reg-ext r n ,(* 8 bytes) (wrap ,(* 8 bytes) ,x) :keep))
                (4 `(set-reg r n (wrap 32 ,x)))
                (t `(progn ,@(loop for k from 0 below (/ bytes 4)
                                   collect `(set-reg r (+ n ,k) (bit-field ,x ,(* 32 k) 32)))))))
           (wr ,(* 8 bytes) (loc-val ,loc) ,x)))))

;; the address of the memory specifier S (mode 6-F) for an operand of
;; BYTES; INDEXED 1 when it is the base of an index specifier
(defvaxfn spec-addr ((s (unsigned-byte 8)) (bytes (unsigned-byte 5)) (indexed (unsigned-byte 1)))
  (let ((mode (bit-field s 4 4)) (rn (bit-field s 0 4)))
    (case mode
      (6 (if (= rn 15) (progn (unpredictable +unpred-pc-register+) 0) (reg r rn)))
      (7 (if (= rn 15)
             (progn (unpredictable +unpred-pc-register+) 0)
             (let ((a (wrap 32 (- (reg r rn) bytes))))
               (set-reg r rn a)
               a)))
      (8 (if (= rn 15)
             (if (= indexed 1)
                 (progn (unpredictable +unpred-index-base+) 0)
                 (let ((a (vax-npc cpu)))
                   (setf (vax-npc cpu) (wrap 32 (+ a bytes)))
                   a))
             (let ((a (reg r rn)))
               (set-reg r rn (wrap 32 (+ a bytes)))
               a)))
      (9 (if (= rn 15)
             (next-long)
             (let ((p (reg r rn)))
               (set-reg r rn (wrap 32 (+ p 4)))
               (rd 32 p))))
      (t
       ;; displacements: A/B byte, C/D word, E/F long; the odd modes deferred
       (let* ((d (case (bit-field mode 1 3)
                   (5 (wrap 32 (sext 8 (next-byte))))
                   (6 (wrap 32 (sext 16 (next-word))))
                   (t (next-long))))
              (a (wrap 32 (+ (if (= rn 15) (vax-npc cpu) (reg r rn)) d))))
         (if (= (bit-at mode 0) 1) (rd 32 a) a))))))

;; an index specifier's address: S the index byte (mode 4), then the base
(defvaxfn index-addr ((s (unsigned-byte 8)) (bytes (unsigned-byte 5)))
  (let ((rx (bit-field s 0 4)))
    (if (= rx 15)
        (progn (raise :reserved-addressing) 0)
        (let* ((b (next-byte)) (bm (bit-field b 4 4)) (bn (bit-field b 0 4)))
          (cond ((<= bm 5) (raise :reserved-addressing) 0)
                ((and (or (= bm 7) (= bm 8) (= bm 9)) (= bn rx) (/= bn 15))
                 (unpredictable +unpred-index-base+) 0)
                (t (let ((base (mcall spec-addr b bytes 1)))
                     (exit-if-raised)
                     (wrap 32 (+ base (* (reg r rx) bytes))))))))))

;; the register operand Rn of BYTES: the registers must stop before PC
(defmacro reg-operand (rn bytes)
  `(if (> (+ ,rn (max 0 (- (ash ,bytes -2) 1))) (if (= ,rn 15) 15 14))
       (progn (unpredictable (if (= ,rn 15) +unpred-pc-register+ +unpred-reg-range+)) 0)
       (reg-loc ,rn)))

;; the LOC of a modify or write operand of BYTES (FIELD 0), or of a field
;; base (FIELD 1, BYTES 1)
(defvaxfn (opnd-loc (unsigned-byte 33)) ((bytes (unsigned-byte 5)) (field (unsigned-byte 1)))
  (let* ((s (next-byte)) (mode (bit-field s 4 4)) (rn (bit-field s 0 4)))
    (cond ((< mode 4) (raise :reserved-addressing) 0)
          ((= mode 4) (mcall index-addr s bytes))
          ((= mode 5) (if (= rn 15)
                          (progn (unpredictable +unpred-pc-register+) 0)
                          (reg-operand rn bytes)))
          ((and (= s #x8F) (= field 0)) (unpredictable +unpred-imm-write+) 0)
          (t (mcall spec-addr s bytes 0)))))

;; the address of an address operand of BYTES
(defvaxfn opnd-addr ((bytes (unsigned-byte 5)))
  (let* ((s (next-byte)) (mode (bit-field s 4 4)))
    (cond ((or (< mode 4) (= mode 5)) (raise :reserved-addressing) 0)
          ((= mode 4) (mcall index-addr s bytes))
          (t (mcall spec-addr s bytes 0)))))

;; the short literal L of a read operand of literal kind FT (0 an integer,
;; 1 F, 2 D, 3 G, 4 H): the operand's low 64 bits (an H literal's fraction
;; bits are in its second word)
(defmacro literal-value (l ft)
  `(let ((e (bit-field ,l 3 3)) (f (bit-field ,l 0 3)))
     (case ,ft
       (0 ,l)
       ((1 2) (logior (ash (+ 128 e) 7) (ash f 4)))
       (3 (logior (ash (+ 1024 e) 4) (ash f 1)))
       (t (logior (+ 16384 e) (ash f 29))))))

;; the value of a read operand of BYTES (at most 8) and literal kind FT
(defvaxfn (opnd-read (unsigned-byte 64)) ((bytes (unsigned-byte 5)) (ft (unsigned-byte 3)))
  (let* ((s (next-byte)) (mode (bit-field s 4 4)) (rn (bit-field s 0 4)))
    (cond ((< mode 4) (literal-value (wrap 6 s) ft))
          ((= mode 5)
           (let ((loc (reg-operand rn bytes)))
             (exit-if-raised)
             (if (= bytes 8) (loc-read 8 loc) (wrap 32 (loc-read 4 loc)))))
          (t (let ((a (if (= mode 4) (mcall index-addr s bytes) (mcall spec-addr s bytes 0))))
               (exit-if-raised)
               (case bytes (1 (rd 8 a)) (2 (rd 16 a)) (4 (rd 32 a)) (t (rd 64 a))))))))

;; the value of a read operand of 16 bytes (octaword, H) and kind FT
(defvaxfn (opnd-read128 (unsigned-byte 128)) ((ft (unsigned-byte 3)))
  (let* ((s (next-byte)) (mode (bit-field s 4 4)) (rn (bit-field s 0 4)))
    (cond ((< mode 4) (literal-value (wrap 6 s) ft))
          ((= mode 5)
           (let ((loc (reg-operand rn 16)))
             (exit-if-raised)
             (loc-read 16 loc)))
          (t (let ((a (if (= mode 4) (mcall index-addr s 16) (mcall spec-addr s 16 0))))
               (exit-if-raised)
               (rd 128 a))))))
