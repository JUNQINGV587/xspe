;;;; crypto.lisp - CRC32 and CRC32C, and the Cryptographic Extension's AES, SHA-1 and SHA-256 instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As vfp.lisp, on [instrs32]'s decode and execute functions, A32 and T32
;;;; sharing each body (DEFVFP). Both are the a57's (ARMv8's optional
;;;; features the Cortex-A57 has [A57TRM]); the a9 has neither, so they
;;;; decode as no instruction there.
;;;;
;;;; CRC32 (:crc32): the pseudocode's BitReverse(Poly32Mod2(BitReverse(acc):0
;;;; EOR BitReverse(val):0, poly)) is the reflected CRC of val's bytes, the
;;;; least significant first, from acc, with no final inversion: one table
;;;; lookup per byte, the tables (of the reflected polynomials 0xEDB88320 for
;;;; 0x04C11DB7 and 0x82F63B78 for CRC32C's 0x1EDC6F41) made at transpile time.
;;;;
;;;; The crypto (:crypto) on Q registers, byte i of the AES state its bits
;;;; 8i to 8i + 7 (column i / 4, row i mod 4: [FIPS197]'s order): AESE is
;;;; SubBytes(ShiftRows(Qd EOR Qm)), AESD the inverses, AESMC MixColumns,
;;;; AESIMC its inverse, with the S-boxes and GF(2^8) products as tables made
;;;; at transpile time. SHA1C, SHA1P, SHA1M, SHA1H, SHA1SU0, SHA1SU1,
;;;; SHA256H, SHA256H2, SHA256SU0, SHA256SU1 follow the pseudocode's
;;;; SHA1hash and SHA256hash words ([FIPS180]), word e of a Q register its
;;;; bits 32e to 32e + 31. VMULL.P64 is neon-int.lisp's.

(in-package :isa.a32)

;;; ---- tables -------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun crc-entry (i poly)
    (let ((c i)) (dotimes (k 8 c) (setq c (if (oddp c) (logxor (ash c -1) poly) (ash c -1))))))
  ;; GF(2^8) of AES (x^8 + x^4 + x^3 + x + 1)
  (defun gf-mul (a b)
    (let ((p 0))
      (dotimes (k 8 p)
        (when (oddp b) (setq p (logxor p a)))
        (setq a (logand (logxor (ash a 1) (if (>= a 128) #x11B 0)) #xFF) b (ash b -1)))))
  (defun gf-inv (a)
    ;; a^254
    (let ((r 1)) (dotimes (k 254 r) (setq r (gf-mul r a)))))
  (defun aes-sbox-entry (i)
    (let* ((b (if (= i 0) 0 (gf-inv i))) (s b))
      (dotimes (k 4) (setq b (logand (logior (ash b 1) (ash b -7)) #xFF) s (logxor s b)))
      (logxor s #x63))))

(declaim (type (simple-array (unsigned-byte 32) (256)) *crc32-table* *crc32c-table*)
         (type (simple-array (unsigned-byte 8) (256)) *aes-sbox* *aes-inv-sbox*
               *gf-mul2* *gf-mul3* *gf-mul9* *gf-mul11* *gf-mul13* *gf-mul14*))
;; (table-of type (i) expr): a 256-entry table of TYPE, entry I being EXPR, made at transpile time
(defmacro table-of (type (i) expr)
  `(let ((v (make-array 256 :element-type ',type))) (dotimes (,i 256 v) (setf (aref v ,i) ,expr))))
(defvar *crc32-table* (table-of (unsigned-byte 32) (i) (crc-entry i #xEDB88320)))
(defvar *crc32c-table* (table-of (unsigned-byte 32) (i) (crc-entry i #x82F63B78)))
(defvar *aes-sbox* (table-of (unsigned-byte 8) (i) (aes-sbox-entry i)))
(defvar *aes-inv-sbox*
  (let ((v (make-array 256 :element-type '(unsigned-byte 8)))) (dotimes (i 256 v) (setf (aref v (aes-sbox-entry i)) i))))
(defvar *gf-mul2* (table-of (unsigned-byte 8) (i) (gf-mul i 2)))
(defvar *gf-mul3* (table-of (unsigned-byte 8) (i) (gf-mul i 3)))
(defvar *gf-mul9* (table-of (unsigned-byte 8) (i) (gf-mul i 9)))
(defvar *gf-mul11* (table-of (unsigned-byte 8) (i) (gf-mul i 11)))
(defvar *gf-mul13* (table-of (unsigned-byte 8) (i) (gf-mul i 13)))
(defvar *gf-mul14* (table-of (unsigned-byte 8) (i) (gf-mul i 14)))

;;; ---- CRC32 ------------------------------------------------------------------------------
;; CRC32, CRC32C (C 1) of Rm's low 1 << sz bytes from Rn; sz 11, a register
;; 15 and (A32) a condition other than AL are UNPREDICTABLE
(defmacro crc32-op ()
  `(if (or (= sz 3) (= rd 15) (= rn 15) (= rm 15))
       (raise :unpredictable)
       (let ((acc (r rn)) (v (r rm)))
         (dotimes (k (ash 1 sz))
           (let ((b (logand (logxor acc (ash v (* -8 k))) #xFF)))
             (setq acc (logxor (if (= c 1) (aref *crc32c-table* b) (aref *crc32-table* b)) (ash acc -8)))))
         (set-r rd acc))))
(defa32 crc32-a1 (:feature :crc32) (if (/= cond 14) (raise :unpredictable) (crc32-op)))
(deft32 crc32-t1 (:feature :crc32) (if (in-it-block) (raise :unpredictable) (crc32-op)))

;;; ---- AES ----------------------------------------------------------------------------------
;; size 00 only; Vd or Vm odd UNDEFINED
(defmacro aes-checks (&body body)
  `(if (or (/= size 0) (= (logand vd 1) 1) (= (logand vm 1) 1)) (raise :illegal) (progn ,@body)))

;; the state's byte I after ShiftRows (DIR 1) or InvShiftRows (DIR -1): row
;; r = I mod 4 of column I / 4 comes from column (I / 4 + DIR * r) mod 4
(defmacro aes-shift (s i dir)
  `(el 8 ,s (+ (* 4 (mod (+ (floor ,i 4) (* ,dir (mod ,i 4))) 4)) (mod ,i 4))))
;; MixColumns' byte I: 2 a_r ^ 3 a_r+1 ^ a_r+2 ^ a_r+3 of its column (INV:
;; 14 a_r ^ 11 a_r+1 ^ 13 a_r+2 ^ 9 a_r+3)
(defmacro aes-mix (s i inv)
  `(let* ((col (* 4 (floor ,i 4))) (row (mod ,i 4))
          (a0 (el 8 ,s (+ col row))) (a1 (el 8 ,s (+ col (mod (+ row 1) 4))))
          (a2 (el 8 ,s (+ col (mod (+ row 2) 4)))) (a3 (el 8 ,s (+ col (mod (+ row 3) 4)))))
     ,(if inv
          '(logxor (aref *gf-mul14* a0) (aref *gf-mul11* a1) (aref *gf-mul13* a2) (aref *gf-mul9* a3))
          '(logxor (aref *gf-mul2* a0) (aref *gf-mul3* a1) a2 a3))))

(defvfp (aese-a1 aese-t1) (:feature :crypto)
  (aes-checks (let ((s (logxor (qreg (dn-of vd d)) (qreg (dn-of vm m)))))
                (set-qreg (dn-of vd d) (lanes128 8 (i) (aref *aes-sbox* (aes-shift s i 1)))))))
(defvfp (aesd-a1 aesd-t1) (:feature :crypto)
  (aes-checks (let ((s (logxor (qreg (dn-of vd d)) (qreg (dn-of vm m)))))
                (set-qreg (dn-of vd d) (lanes128 8 (i) (aref *aes-inv-sbox* (aes-shift s i -1)))))))
(defvfp (aesmc-a1 aesmc-t1) (:feature :crypto)
  (aes-checks (let ((s (qreg (dn-of vm m)))) (set-qreg (dn-of vd d) (lanes128 8 (i) (aes-mix s i nil))))))
(defvfp (aesimc-a1 aesimc-t1) (:feature :crypto)
  (aes-checks (let ((s (qreg (dn-of vm m)))) (set-qreg (dn-of vd d) (lanes128 8 (i) (aes-mix s i t))))))

;;; ---- SHA-1, SHA-256 -------------------------------------------------------------------------
;; the three-register forms: Q 1, and Vd, Vn, Vm even, else UNDEFINED
(defmacro sha3-checks (&body body)
  `(if (or (= q 0) (= (logand vd 1) 1) (= (logand vn 1) 1) (= (logand vm 1) 1)) (raise :illegal) (progn ,@body)))
;; the two-register forms: size 10, Vd and Vm even
(defmacro sha2-checks (&body body)
  `(if (or (/= size 2) (= (logand vd 1) 1) (= (logand vm 1) 1)) (raise :illegal) (progn ,@body)))

;; four words as a Q register's value
(defmacro words128 (w0 w1 w2 w3) `(logior ,w0 (ash ,w1 32) (ash ,w2 64) (ash ,w3 96)))

;; SHA1C, SHA1P, SHA1M: four rounds of SHA1hash with FN (SHAchoose,
;; SHAparity, SHAmajority) on X = Qd, Y = Qn<31:0>, W = Qm
(defmacro sha1-rounds (fn)
  `(sha3-checks
     (let* ((x (qreg (dn-of vd d))) (w (qreg (dn-of vm m)))
            (x0 (el 32 x 0)) (x1 (el 32 x 1)) (x2 (el 32 x 2)) (x3 (el 32 x 3))
            (y (el 32 (qreg (dn-of vn n)) 0)))
       (dotimes (e 4)
         (let* ((tt ,(ecase fn
                       (:choose '(logxor (logand (logxor x2 x3) x1) x3))
                       (:parity '(logxor x1 x2 x3))
                       (:majority '(logior (logand x1 x2) (logand (logior x1 x2) x3)))))
                (y2 (wrap 32 (+ y (rotl 32 x0 5) tt (el 32 w e)))))
           (setq y x3 x3 x2 x2 (rotl 32 x1 30) x1 x0 x0 y2)))
       (set-qreg (dn-of vd d) (words128 x0 x1 x2 x3)))))
(defvfp (sha1c-a1 sha1c-t1) (:feature :crypto) (sha1-rounds :choose))
(defvfp (sha1p-a1 sha1p-t1) (:feature :crypto) (sha1-rounds :parity))
(defvfp (sha1m-a1 sha1m-t1) (:feature :crypto) (sha1-rounds :majority))

;; SHA1H: ROL(Qm<31:0>, 30), zero-extended
(defvfp (sha1h-a1 sha1h-t1) (:feature :crypto)
  (sha2-checks (set-qreg (dn-of vd d) (rotl 32 (el 32 (qreg (dn-of vm m)) 0) 30))))
;; SHA1SU0: (Qn<63:0>:Qd<127:64>) EOR Qd EOR Qm
(defvfp (sha1su0-a1 sha1su0-t1) (:feature :crypto)
  (sha3-checks
    (let ((x (qreg (dn-of vd d))) (y (qreg (dn-of vn n))) (z (qreg (dn-of vm m))))
      (set-qreg (dn-of vd d) (logxor (logior (ash x -64) (ash (logand y #xFFFFFFFFFFFFFFFF) 64)) x z)))))
;; SHA1SU1: T = Qd EOR (Qm >> 32); the words ROL 1, the last EOR ROL(T<31:0>, 2)
(defvfp (sha1su1-a1 sha1su1-t1) (:feature :crypto)
  (sha2-checks
    (let ((tt (logxor (qreg (dn-of vd d)) (ash (qreg (dn-of vm m)) -32))))
      (set-qreg (dn-of vd d)
                (words128 (rotl 32 (el 32 tt 0) 1) (rotl 32 (el 32 tt 1) 1) (rotl 32 (el 32 tt 2) 1)
                          (logxor (rotl 32 (el 32 tt 3) 1) (rotl 32 (el 32 tt 0) 2)))))))

;; SHA256hash(X, Y, W, part1): four rounds; X if PART1 else Y
(defmacro sha256-hash (xv yv wv part1)
  `(let* ((xq ,xv) (yq ,yv) (w ,wv)
          (x0 (el 32 xq 0)) (x1 (el 32 xq 1)) (x2 (el 32 xq 2)) (x3 (el 32 xq 3))
          (y0 (el 32 yq 0)) (y1 (el 32 yq 1)) (y2 (el 32 yq 2)) (y3 (el 32 yq 3)))
     (dotimes (e 4)
       (let* ((chs (logxor (logand y0 y1) (logand (logxor y0 #xFFFFFFFF) y2)))
              (maj (logxor (logand x0 x1) (logand x0 x2) (logand x1 x2)))
              (tt (wrap 32 (+ y3 (logxor (rotr 32 y0 6) (rotr 32 y0 11) (rotr 32 y0 25)) chs (el 32 w e))))
              (nx3 (wrap 32 (+ tt x3)))
              (ny3 (wrap 32 (+ tt (logxor (rotr 32 x0 2) (rotr 32 x0 13) (rotr 32 x0 22)) maj))))
         ;; <Y, X> = ROL(Y:X, 32)
         (setq x3 x2 x2 x1 x1 x0 x0 ny3
               y3 y2 y2 y1 y1 y0 y0 nx3)))
     ,(if part1 '(words128 x0 x1 x2 x3) '(words128 y0 y1 y2 y3))))
;; SHA256H: SHA256hash(Qd, Qn, Qm, TRUE); SHA256H2: SHA256hash(Qn, Qd, Qm, FALSE)
(defvfp (sha256h-a1 sha256h-t1) (:feature :crypto)
  (sha3-checks (set-qreg (dn-of vd d) (sha256-hash (qreg (dn-of vd d)) (qreg (dn-of vn n)) (qreg (dn-of vm m)) t))))
(defvfp (sha256h2-a1 sha256h2-t1) (:feature :crypto)
  (sha3-checks (set-qreg (dn-of vd d) (sha256-hash (qreg (dn-of vn n)) (qreg (dn-of vd d)) (qreg (dn-of vm m)) nil))))
;; SHA256SU0: T = Qm<31:0>:Qd<127:32>; word e sigma0(T_e) + Qd_e
(defvfp (sha256su0-a1 sha256su0-t1) (:feature :crypto)
  (sha2-checks
    (let* ((x (qreg (dn-of vd d))) (tt (logior (ash x -32) (ash (el 32 (qreg (dn-of vm m)) 0) 96))))
      (set-qreg (dn-of vd d)
                (lanes128 32 (e) (let ((v (el 32 tt e)))
                                   (+ (logxor (rotr 32 v 7) (rotr 32 v 18) (ash v -3)) (el 32 x e))))))))
;; SHA256SU1: T0 = Qm<31:0>:Qn<127:32>, T1 = Qm<127:64>; words 0-1 from T1,
;; words 2-3 from the result's words 0-1: sigma1(.) + Qd_e + T0_e
(defvfp (sha256su1-a1 sha256su1-t1) (:feature :crypto)
  (sha3-checks
    (let* ((x (qreg (dn-of vd d))) (z (qreg (dn-of vm m)))
           (t0 (logior (ash (qreg (dn-of vn n)) -32) (ash (el 32 z 0) 96)))
           (r0 (wrap 32 (+ (let ((v (el 32 z 2))) (logxor (rotr 32 v 17) (rotr 32 v 19) (ash v -10)))
                           (el 32 x 0) (el 32 t0 0))))
           (r1 (wrap 32 (+ (let ((v (el 32 z 3))) (logxor (rotr 32 v 17) (rotr 32 v 19) (ash v -10)))
                           (el 32 x 1) (el 32 t0 1))))
           (r2 (wrap 32 (+ (logxor (rotr 32 r0 17) (rotr 32 r0 19) (ash r0 -10)) (el 32 x 2) (el 32 t0 2))))
           (r3 (wrap 32 (+ (logxor (rotr 32 r1 17) (rotr 32 r1 19) (ash r1 -10)) (el 32 x 3) (el 32 t0 3)))))
      (set-qreg (dn-of vd d) (words128 r0 r1 r2 r3)))))
