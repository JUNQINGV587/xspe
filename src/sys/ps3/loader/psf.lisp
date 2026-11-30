;;;; psf.lisp - PARAM.SFO (PSF): the key/value table of a game's metadata.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A PSF is little-endian: a 20-byte header ("\0PSF", version, key table
;;;; offset, data table offset, entry count), then 16-byte entries (key
;;;; offset, format, length, maximum length, data offset). Formats: 0x0004
;;;; a UTF-8 string without its NUL, 0x0204 a NUL-terminated UTF-8 string,
;;;; 0x0404 an unsigned 32-bit integer. Layout facts from RPCS3's
;;;; Loader/PSF.cpp.
;;;;
;;;; (psf-check base size) -> 0 or an error; (psf-find base key-ea key-len)
;;;; -> the address of the entry whose key is the KEY-LEN bytes at KEY-EA,
;;;; or 0; (psf-entry base "TITLE_ID") the same for a literal key. Then
;;;; (psf-value base entry) is the value's address, (psf-length entry) its
;;;; length (a string's without its NUL), (psf-int base entry) an integer's
;;;; value.

(in-package :sys.ps3.loader)

(defconstant psf-magic #x46535000)     ; "\0PSF" read little-endian
(defconstant psf-fmt-utf8-special #x0004)
(defconstant psf-fmt-utf8 #x0204)
(defconstant psf-fmt-int #x0404)

(defun psf-check (base size)
  (declare (type u32 base size))
  (if (and (>= size 20) (= (le32 base) psf-magic)
           (<= (+ 20 (* 16 (le32 (+ base 16)))) size)
           (< (le32 (+ base 8)) size) (<= (le32 (+ base 12)) size))
      ldr-ok
      ldr-e-format))

(defun psf-count (base) (declare (type u32 base)) (le32 (+ base 16)))
(defun psf-entry-at (base i) (declare (type u32 base i)) (+ base 20 (* 16 i)))
(defun psf-key (base entry)
  (declare (type u32 base entry))
  (+ base (le32 (+ base 8)) (le16 entry)))
(defun psf-format (entry) (declare (type u32 entry)) (le16 (+ entry 2)))
(defun psf-value (base entry)
  (declare (type u32 base entry))
  (+ base (le32 (+ base 12)) (le32 (+ entry 12))))

(defun psf-length (base entry)
  "the value's length in bytes; a string's without its NUL"
  (declare (type u32 base entry))
  (let ((len (le32 (+ entry 4))))
    (if (= (psf-format entry) psf-fmt-utf8)
        (cstr-len (psf-value base entry) len)
        len)))

(defun psf-int (base entry)
  (declare (type u32 base entry))
  (le32 (psf-value base entry)))

(defun psf-find (base key len)
  (declare (type u32 base key len))
  (dotimes (i (psf-count base) 0)
    (let* ((e (psf-entry-at base i)) (k (psf-key base e)))
      (when (and (= (mem-read 8 (+ k len)) 0)
                 (dotimes (j len t)
                   (unless (= (mem-read 8 (+ k j)) (mem-read 8 (+ key j))) (return nil))))
        (return e)))))

(defmacro psf-entry (base key)
  (let ((b (gensym "BASE")) (i (gensym "I")) (e (gensym "E")) (k (gensym "K")))
    `(let ((,b ,base))
       (dotimes (,i (psf-count ,b) 0)
         (let* ((,e (psf-entry-at ,b ,i)) (,k (psf-key ,b ,e)))
           (when (and (bytes= ,k ,key) (= (mem-read 8 (+ ,k ,(length key))) 0))
             (return ,e)))))))

;; print a string entry: "key: value" (nothing when it is missing)
(defmacro psf-say (base key)
  (let ((b (gensym "BASE")) (e (gensym "E")))
    `(let* ((,b ,base) (,e (psf-entry ,b ,key)))
       (when (/= ,e 0)
         (if (= (psf-format ,e) psf-fmt-int)
             (say 1 ,(format nil "psf: ~A " key) (hex (psf-int ,b ,e) 8))
             (say 1 ,(format nil "psf: ~A " key) (text (psf-value ,b ,e) (psf-length ,b ,e))))))))
