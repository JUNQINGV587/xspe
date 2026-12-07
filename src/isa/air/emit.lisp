;;;; emit.lisp - Static-Lisp binary LLVM bitcode bitstream writer for AIR 2.9.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Writes LLVM bitstream blocks, VBR integers, abbreviations, and
;;;; records into a fixed-size byte buffer in the static Lisp subset
;;;; ([LLVMBC], docs/lisp.md).

(in-package :isa.air)

(defmacro air-bc-cap () 65536)

(defstruct (air-bc (:conc-name ab-))
  (buf (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (65536)))
  (len 0 :type u32)
  (cur 0 :type u8)
  (bits 0 :type u8)
  (codelen 2 :type u8)
  (overflow 0 :type u1))

(defun air-bc-bytes (bc) (ab-buf bc))
(defun air-bc-length (bc) (ab-len bc))

(defun air-bc-reset (bc)
  "Reset BC and write the 4-byte LLVM bitcode stream magic BC\\xc0\\xde."
  (declare (type air-bc bc))
  (let ((buf (ab-buf bc)))
    (setf (aref buf 0) #x42 (aref buf 1) #x43 (aref buf 2) #xC0 (aref buf 3) #xDE))
  (setf (ab-len bc) 4 (ab-cur bc) 0 (ab-bits bc) 0 (ab-codelen bc) 2 (ab-overflow bc) 0)
  nil)

(defun ab-byte (bc b)
  (declare (type air-bc bc) (type u8 b))
  (let ((n (ab-len bc)))
    (if (< n (air-bc-cap))
        (progn (setf (aref (ab-buf bc) n) b)
               (setf (ab-len bc) (+ n 1)))
        (setf (ab-overflow bc) 1)))
  nil)

(defun ab-emit-bits (bc val nbits)
  "Emit the low NBITS of VAL in LSB-first bitstream order."
  (declare (type air-bc bc) (type u64 val) (type u8 nbits))
  (let ((v val) (n nbits) (cur (ab-cur bc)) (b (ab-bits bc)))
    (declare (type u64 v) (type u8 n cur b))
    (loop while (> n 0) do
      (let* ((avail (- 8 b))
             (take (if (< n avail) n avail))
             (mask (- (ash 1 take) 1)))
        (setq cur (ldb (byte 8 0) (logior cur (ash (logand v mask) b))))
        (setq b (+ b take))
        (setq v (ash v (- take)))
        (setq n (- n take))
        (when (= b 8)
          (ab-byte bc cur)
          (setq cur 0 b 0))))
    (setf (ab-cur bc) cur (ab-bits bc) b))
  nil)

(defun ab-emit-vbr (bc val width)
  "Emit unsigned VAL as a WIDTH-bit variable-bit-rate integer."
  (declare (type air-bc bc) (type u64 val) (type u8 width))
  (let* ((v val)
         (step (- width 1))
         (mask (- (ash 1 step) 1))
         (cont (ash 1 step)))
    (declare (type u64 v mask cont) (type u8 step))
    (loop
      (let ((chunk (logand v mask)))
        (setq v (ash v (- step)))
        (if (= v 0)
            (progn (ab-emit-bits bc chunk width)
                   (return))
            (ab-emit-bits bc (logior chunk cont) width)))))
  nil)

(defun ab-encode-svbr (x)
  "Encode signed integer X as LLVM bitcode unsigned VBR (LSB is sign)."
  (declare (type s64 x))
  (if (>= x 0)
      (ash x 1)
      (logior (ash (- x) 1) 1)))

(defun ab-align32 (bc)
  "Pad bitstream to the next 32-bit word boundary with zero bits."
  (declare (type air-bc bc))
  (when (> (ab-bits bc) 0)
    (ab-emit-bits bc 0 (- 8 (ab-bits bc))))
  (loop while (/= (logand (ab-len bc) 3) 0) do
    (ab-byte bc 0))
  nil)

(defun ab-write-u16-le (buf pos val)
  (declare (type (simple-array (unsigned-byte 8) (65536)) buf) (type u32 pos) (type u16 val))
  (setf (aref buf pos) (ldb (byte 8 0) val)
        (aref buf (+ pos 1)) (ldb (byte 8 8) val))
  nil)

(defun ab-write-u32-le (buf pos val)
  (declare (type (simple-array (unsigned-byte 8) (65536)) buf) (type u32 pos) (type u32 val))
  (setf (aref buf pos) (ldb (byte 8 0) val)
        (aref buf (+ pos 1)) (ldb (byte 8 8) val)
        (aref buf (+ pos 2)) (ldb (byte 8 16) val)
        (aref buf (+ pos 3)) (ldb (byte 8 24) val))
  nil)

(defun ab-write-u64-le (buf pos val)
  (declare (type (simple-array (unsigned-byte 8) (65536)) buf) (type u32 pos) (type u64 val))
  (dotimes (i 8)
    (setf (aref buf (+ pos i)) (ldb (byte 8 (* i 8)) val)))
  nil)

(defun ab-enter-subblock (bc bid sub-codelen)
  "Enter subblock BID with abbreviation bit width SUB-CODELEN.
   Returns the byte offset of the 32-bit word-count placeholder."
  (declare (type air-bc bc) (type u8 bid sub-codelen))
  (ab-emit-bits bc +bc-enter-subblock+ (ab-codelen bc))
  (ab-emit-vbr bc bid 8)
  (ab-emit-vbr bc sub-codelen 4)
  (ab-align32 bc)
  (let ((pos (ab-len bc)))
    (dotimes (i 4) (ab-byte bc 0))
    (setf (ab-codelen bc) sub-codelen)
    pos))

(defun ab-exit-block (bc pos outer-codelen)
  "End the current subblock, patch its 32-bit word count at POS, and restore OUTER-CODELEN."
  (declare (type air-bc bc) (type u32 pos) (type u8 outer-codelen))
  (ab-emit-bits bc +bc-end-block+ (ab-codelen bc))
  (ab-align32 bc)
  (let ((words (ash (- (ab-len bc) (+ pos 4)) -2)))
    (when (< (+ pos 3) (air-bc-cap))
      (ab-write-u32-le (ab-buf bc) pos words)))
  (setf (ab-codelen bc) outer-codelen)
  nil)

(defun ab-unabbrev-start (bc code count)
  (declare (type air-bc bc) (type u32 code count))
  (ab-emit-bits bc +bc-unabbrev-record+ (ab-codelen bc))
  (ab-emit-vbr bc code 6)
  (ab-emit-vbr bc count 6)
  nil)

(defun ab-unabbrev-arg (bc val)
  (declare (type air-bc bc) (type u64 val))
  (ab-emit-vbr bc val 6)
  nil)

(defun ab-unabbrev0 (bc code)
  (declare (type air-bc bc) (type u32 code))
  (ab-unabbrev-start bc code 0))

(defun ab-unabbrev1 (bc code a)
  (declare (type air-bc bc) (type u32 code) (type u64 a))
  (ab-unabbrev-start bc code 1)
  (ab-unabbrev-arg bc a))

(defun ab-unabbrev2 (bc code a b)
  (declare (type air-bc bc) (type u32 code) (type u64 a b))
  (ab-unabbrev-start bc code 2)
  (ab-unabbrev-arg bc a)
  (ab-unabbrev-arg bc b))

(defun ab-unabbrev3 (bc code a b c)
  (declare (type air-bc bc) (type u32 code) (type u64 a b c))
  (ab-unabbrev-start bc code 3)
  (ab-unabbrev-arg bc a)
  (ab-unabbrev-arg bc b)
  (ab-unabbrev-arg bc c))

(defun ab-unabbrev4 (bc code a b c d)
  (declare (type air-bc bc) (type u32 code) (type u64 a b c d))
  (ab-unabbrev-start bc code 4)
  (ab-unabbrev-arg bc a)
  (ab-unabbrev-arg bc b)
  (ab-unabbrev-arg bc c)
  (ab-unabbrev-arg bc d))

(defun ab-unabbrev-arr (bc code arr start count)
  (declare (type air-bc bc) (type u32 code start count)
           (type (simple-array (unsigned-byte 32) (64)) arr))
  (ab-unabbrev-start bc code count)
  (dotimes (i count)
    (ab-unabbrev-arg bc (aref arr (+ start i))))
  nil)

(defun ab-unabbrev-bytes (bc code bytes start count)
  (declare (type air-bc bc) (type u32 code start count)
           (type (simple-array (unsigned-byte 8) (64)) bytes))
  (ab-unabbrev-start bc code count)
  (dotimes (i count)
    (ab-unabbrev-arg bc (aref bytes (+ start i))))
  nil)

(defmacro ab-unabbrev-lit (bc code str)
  "Emit STR (a compile-time literal string) as an UNABBREV record of character codes."
  (let ((n (length str)))
    `(progn
       (ab-unabbrev-start ,bc ,code ,n)
       ,@(loop for i below n
               collect `(ab-unabbrev-arg ,bc ,(char-code (char str i))))
       nil)))

(defun ab-define-blob-abbrev (bc code)
  "Define abbreviation [literal(CODE), blob] in the current block."
  (declare (type air-bc bc) (type u32 code))
  (ab-emit-bits bc +bc-define-abbrev+ (ab-codelen bc))
  (ab-emit-vbr bc 2 5)
  (ab-emit-bits bc +bc-abbrev-literal+ 1)
  (ab-emit-vbr bc code 8)
  (ab-emit-bits bc 0 1)
  (ab-emit-bits bc +bc-abbrev-blob+ 3)
  nil)

(defun ab-emit-blob (bc abbrev-id bytes start count)
  "Emit a blob record using ABBREV-ID for COUNT bytes from BYTES[START..]."
  (declare (type air-bc bc) (type u32 abbrev-id start count)
           (type (simple-array (unsigned-byte 8) (1024)) bytes))
  (ab-emit-bits bc abbrev-id (ab-codelen bc))
  (ab-emit-vbr bc count 6)
  (ab-align32 bc)
  (dotimes (i count)
    (ab-byte bc (aref bytes (+ start i))))
  (ab-align32 bc)
  nil)
