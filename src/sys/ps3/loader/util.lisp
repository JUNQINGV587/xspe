;;;; util.lisp - loader status codes, the log, the staging area, guest byte helpers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The loader works in guest memory: files are read into a staging area
;;;; (a range of guest addresses the PS3 process never uses), decrypted and
;;;; unpacked there, and only the final segments are copied to their
;;;; addresses. The staging area is a bump allocator, emptied by STAGE-RESET.

(in-package :sys.ps3.loader)

;;; ---- status codes: 0 is success, every failure a negative code ---------------------

(defconstant ldr-ok 0)
(defconstant ldr-e-io -1)           ; a host file is missing or unreadable
(defconstant ldr-e-format -2)       ; not the format expected / malformed
(defconstant ldr-e-nokey -3)        ; no key: unknown revision, no license, no disc key
(defconstant ldr-e-decrypt -4)      ; decryption gave garbage (wrong key)
(defconstant ldr-e-inflate -5)      ; a zlib stream is corrupt
(defconstant ldr-e-space -6)        ; the staging area or a table is full
(defconstant ldr-e-unsupported -7)  ; a valid file this loader cannot handle yet
(defconstant ldr-e-notfound -8)     ; no such file in the disc image

;;; ---- the log -------------------------------------------------------------------------

(declaim (type (unsigned-byte 8) *ldr-verbose*))
(defparameter *ldr-verbose* 1
  "0 quiet, 1 a summary of each step, 2 every import too")

;; (say level item...): print ITEMs and a newline when *ldr-verbose* >= LEVEL.
;; An item is a string literal, (hex x digits), (dec x), (udec x) or
;; (text ea len), LEN guest bytes as text.
(defmacro say (level &rest items)
  `(when (>= *ldr-verbose* ,level)
     ,@(mapcar (lambda (i)
                 (cond ((stringp i) `(host-write-string ,i))
                       ((eq (car i) 'hex) `(host-write-hex ,(second i) ,(third i)))
                       ((eq (car i) 'dec) `(host-write-dec ,(second i)))
                       ((eq (car i) 'udec) `(host-write-udec ,(second i)))
                       ((eq (car i) 'text) `(host-write-bytes ,(second i) ,(third i)))
                       (t (error "bad SAY item ~S" i))))
               items)
     (host-newline)))

;;; ---- the staging area ------------------------------------------------------------------

(defconstant stage-base #x60000000)
(defconstant stage-size #x20000000)    ; 512 MiB

(declaim (type u32 *stage-top*))
(defparameter *stage-top* stage-base)

(defun stage-reset () (setq *stage-top* stage-base))

(defun stage-alloc (n)
  "-> the guest address of N fresh bytes, 64-byte aligned, or 0 when full"
  (declare (type u32 n))
  (let ((ea *stage-top*) (end (+ *stage-top* (* 64 (ceiling n 64)))))
    (if (> end (+ stage-base stage-size))
        0
        (progn (setq *stage-top* end) ea))))

;;; ---- guest bytes ------------------------------------------------------------------------

(defun guest-zero (ea n)
  (declare (type u32 ea) (type u64 n))
  (dotimes (i n) (mem-write 8 (+ ea i) 0)))

(defun guest-move (dst src n)
  "copy N bytes from SRC to DST (the ranges do not overlap)"
  (declare (type u32 dst src) (type u64 n))
  (let ((i 0))
    (declare (type u64 i))
    (loop while (< (+ i 8) n) do
      (mem-write 64 (+ dst i) (mem-read 64 (+ src i)))
      (setq i (+ i 8)))
    (loop while (< i n) do
      (mem-write 8 (+ dst i) (mem-read 8 (+ src i)))
      (setq i (+ i 1)))))

;; little-endian reads (ISO 9660 and PARAM.SFO keep both or only LE fields)
(defun le16 (ea) (declare (type u32 ea)) (bswap 16 (mem-read 16 ea)))
(defun le32 (ea) (declare (type u32 ea)) (bswap 32 (mem-read 32 ea)))

;; T when the bytes at EA are those of the string literal S
(defmacro bytes= (ea s)
  (let ((e (gensym "EA")))
    `(let ((,e ,ea))
       (and ,@(loop for c across s for k from 0
                    collect `(= (mem-read 8 (+ ,e ,k)) ,(char-code c)))))))

;; store the string literal S (no NUL) at EA -> its length
(defmacro put-literal (ea s)
  (let ((e (gensym "EA")))
    `(let ((,e ,ea))
       ,@(loop for c across s for k from 0
               collect `(mem-write 8 (+ ,e ,k) ,(char-code c)))
       ,(length s))))

;; the ASCII byte C in upper case
(defun upcase8 (c)
  (declare (type u8 c))
  (if (and (>= c 97) (<= c 122)) (- c 32) c))

;; T when the N bytes at A and B are equal ignoring ASCII case
(defun bytes-equal-ci (a b n)
  (declare (type u32 a b n))
  (dotimes (i n t)
    (unless (= (upcase8 (mem-read 8 (+ a i))) (upcase8 (mem-read 8 (+ b i))))
      (return nil))))

;; copy N bytes of a compile-time table (a (simple-array u8 (*))) from
;; offset OFF to guest memory at EA
(defmacro put-table (ea table off n)
  (let ((e (gensym "EA")) (o (gensym "OFF")) (i (gensym "I")))
    `(let ((,e ,ea) (,o ,off))
       (dotimes (,i ,n) (mem-write 8 (+ ,e ,i) (aref ,table (+ ,o ,i)))))))
