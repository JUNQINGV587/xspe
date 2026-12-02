;;;; self.lisp - the Vita's SELF container and its ELF: headers, program headers, a segment's bytes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A Vita executable or module (eboot.bin, a .suprx) is an ELF32 for ARM
;;;; [ELF], plain or wrapped in a SELF. The SELF's header starts with "SCE\0"
;;;; and version 3; its 64-bit fields at #x40, #x48 and #x58 are the file
;;;; offsets of the ELF header, of the program headers and of the segment
;;;; infos. Segment info I (32 bytes) says where program header I's bytes are
;;;; in the file (offset, length), whether they are compressed (1 plain, 2
;;;; zlib) and whether encrypted (1 encrypted, 2 plain): a dump decrypted for
;;;; Vita3K has every segment plain, maybe compressed, which is all this loader
;;;; reads; one that still needs keys is FMT-E-NOKEY [VITADEVWIKI "SELF File
;;;; Format"; SCARLETNX src/vita/loader/image.c, programs].
;;;;
;;;; The file is read whole into lib's staging area. (vita-image f size)
;;;; checks it; (img-segment i) is the address of program header I's bytes
;;;; (FILESZ of them; a compressed segment inflated into the staging area
;;;; first), 0 when the file has none, 1 when they are encrypted.

(in-package :sys.vita)

;; ELF types (e_type): a fixed-address module (a game's eboot.bin) and a relocatable one (a .suprx, homebrew)
(defconstant +et-sce-exec+ #xFE00)
(defconstant +et-sce-relexec+ #xFE04)
(defconstant +em-arm+ 40)
;; program header types: PT_LOAD, the SCE relocations
(defconstant +pt-load+ 1)
(defconstant +pt-sce-rela+ #x60000000)
;; "SCE\0" read little-endian
(defconstant +self-magic+ #x00454353)

(define-guest-struct elf32-ehdr (:order :le)
  (ident u8 16) (type u16) (machine u16) (version u32) (entry u32) (phoff u32) (shoff u32) (flags u32)
  (ehsize u16) (phentsize u16) (phnum u16) (shentsize u16) (shnum u16) (shstrndx u16))

(define-guest-struct elf32-phdr (:order :le)
  (type u32) (offset u32) (vaddr u32) (paddr u32) (filesz u32) (memsz u32) (flags u32) (align u32))

(define-guest-struct vself-seginfo (:order :le)
  (offset u64) (length u64) (compression u64) (encryption u64))

(declaim (type u32 *img-file* *img-size* *img-elf* *img-phdrs* *img-info* *img-self*))
(defparameter *img-file* 0)    ; the file's first byte in the staging area
(defparameter *img-size* 0)
(defparameter *img-self* 0)    ; 1 for a SELF
(defparameter *img-elf* 0)     ; the ELF header
(defparameter *img-phdrs* 0)   ; the program headers
(defparameter *img-info* 0)    ; the SELF's segment infos (0 for a plain ELF)

(defun vita-image (f size)
  "check the SIZE bytes at F, a SELF or an ELF32 for ARM -> FMT-OK, with *IMG-...* set"
  (declare (type u32 f size))
  (setq *img-file* f *img-size* size *img-self* 0 *img-elf* f *img-info* 0)
  (when (and (>= size #x78) (= (mem-read 32 f :le) +self-magic+))
    (let ((eo (mem-read 64 (+ f #x40) :le)) (po (mem-read 64 (+ f #x48) :le)) (io (mem-read 64 (+ f #x58) :le)))
      (if (or (> eo size) (> po size) (> io size))
          (return-from vita-image fmt-e-format)
          (setq *img-self* 1 *img-elf* (+ f eo) *img-phdrs* (+ f po) *img-info* (+ f io)))))
  (let ((e *img-elf*))
    (cond ((> (+ (- e f) (guest-sizeof elf32-ehdr)) size) fmt-e-format)
          ((/= (mem-read 32 e :be) elf-magic) fmt-e-format)
          ((or (/= (mem-read 8 (+ e 4)) 1) (/= (mem-read 8 (+ e 5)) 1)
               (/= (guest-ref elf32-ehdr machine e) +em-arm+))
           fmt-e-unsupported)
          ((> (guest-ref elf32-ehdr phnum e) 16) fmt-e-unsupported)
          (t
           (when (= *img-self* 0) (setq *img-phdrs* (+ f (guest-ref elf32-ehdr phoff e))))
           (if (> (+ (- *img-phdrs* f) (* 32 (guest-ref elf32-ehdr phnum e))) size)
               fmt-e-format
               fmt-ok)))))

(defun img-phnum () (guest-ref elf32-ehdr phnum *img-elf*))
(defun img-type () (guest-ref elf32-ehdr type *img-elf*))
(defun img-entry () (guest-ref elf32-ehdr entry *img-elf*))
(defun img-phdr (i) (declare (type u32 i)) (+ *img-phdrs* (* i 32)))

(defun img-segment (i)
  "the address of program header I's FILESZ bytes: 0 when the file has none, 1 when they are
   encrypted; a compressed segment is inflated into the staging area"
  (declare (type u32 i))
  (let* ((ph (img-phdr i)) (filesz (guest-ref elf32-phdr filesz ph)))
    (if (= *img-self* 0)
        (let ((off (guest-ref elf32-phdr offset ph)))
          (if (> (+ off filesz) *img-size*) 0 (+ *img-file* off)))
        (let* ((s (+ *img-info* (* i 32)))
               (off (guest-ref vself-seginfo offset s)) (len (guest-ref vself-seginfo length s)))
          (cond ((= len 0) (if (= filesz 0) *img-file* 0))
                ((= (guest-ref vself-seginfo encryption s) 1) 1)
                ((> (+ off len) *img-size*) 0)
                ((= (guest-ref vself-seginfo compression s) 2)
                 (let ((dst (stage-alloc (max filesz 1))))
                   (if (or (= dst 0)
                           (/= (zlib-inflate (wrap 32 (+ *img-file* off)) (wrap 32 len) dst filesz) filesz))
                       0
                       dst)))
                ((< len filesz) 0)
                (t (wrap 32 (+ *img-file* off))))))))

(defun file-read-stage (path len)
  "the host file named by the LEN bytes at PATH, read whole into the staging area -> its address,
   *IMG-SIZE* its size; 0 when it can't be read"
  (declare (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0)
        0
        (let* ((size (host-file-size h)) (buf (if (> size 0) (stage-alloc (wrap 32 size)) 0)))
          (when (and (/= buf 0) (/= (host-file-read h 0 buf (wrap 32 size)) size)) (setq buf 0))
          (host-file-close h)
          (setq *img-size* (if (> size 0) (wrap 32 size) 0))
          buf))))
