;;;; xbe.lisp - the XBE loader: the image header, the sections, the kernel thunk table, TLS, the libraries.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An Xbox executable [XBOXDEVWIKI] ("Xbe") [CAUSTIK-XBE]: the image header
;;;; ("XBEH" at 0, the base address at 104h, the headers' size at 108h, the
;;;; image's at 10Ch, the certificate's address at 118h, the sections' count
;;;; and headers' address at 11Ch and 120h, the entry point at 128h, the TLS
;;;; directory's address at 12Ch, the stack size at 130h, the kernel thunk
;;;; table's address at 158h, the library versions' count and address at 160h
;;;; and 164h). The headers are loaded at the base address; every address in
;;;; them is a loaded one.
;;;;
;;;; The entry point and the thunk table's address are XORed with a key of
;;;; the build: debug (94859D4Bh, EFB1F152h) or retail (A8FC57ABh,
;;;; 5B6D40B6h). The loader tries the debug key, then the retail one, as the
;;;; wiki says, and takes the first that puts the address in the image.
;;;;
;;;; A section header is 56 bytes [CAUSTIK-XBE]: flags (1 writable, 2
;;;; preload, 4 executable, 8 inserted file, 10h and 20h the head and tail
;;;; page read only), the virtual address and size, the file's offset and
;;;; size of its bytes, its name's address, its reference count, the
;;;; addresses of its head and tail pages' counts, its SHA-1. A preload
;;;; section is loaded at boot; the others when the program asks the kernel
;;;; (XeLoadSection, which calls XBE-LOAD-SECTION). The bytes past a
;;;; section's file size are 0.
;;;;
;;;; The kernel thunk table is a list of words ended by 0; a word with bit
;;;; 31 set imports the kernel's export of the ordinal in its low bits. The
;;;; loader writes there what the kernel gives (XBOX-EXPORT: a function's
;;;; trap, or a datum's address; cpu.lisp's default is the trap). The TLS
;;;; directory (PE's [XBOXDEVWIKI] "TLS Table": the data's start and end,
;;;; the index's address, the callbacks', the zero fill) is kept for the
;;;; kernel's threads. The library versions (8-byte name, major, minor,
;;;; build, flags: QFE 13 bits, approved 2, debug 1) are said at --log 1.

(in-package :sys.xbox)

(defconstant +xbe-magic+ #x48454258)              ; "XBEH"
(defconstant +key-entry-debug+ #x94859D4B)
(defconstant +key-entry-retail+ #xA8FC57AB)
(defconstant +key-thunk-debug+ #xEFB1F152)
(defconstant +key-thunk-retail+ #x5B6D40B6)
(defconstant +sec-preload+ 2)

(defconstant +xbe-e-image+ -20)    ; no default.xbe on the image
(defconstant +xbe-e-format+ -21)   ; not an XBE, or its addresses lie outside its image or RAM
(defconstant +xbe-e-space+ -22)    ; the image's pages are not free

(declaim (type u32 *xbe-base* *xbe-image-size* *xbe-entry* *xbe-thunk* *xbe-stack* *xbe-lba* *xbe-file-size*
               *xbe-sections* *xbe-sec-headers* *xbe-cert* *xbe-title-id* *xbe-tls-start* *xbe-tls-end*
               *xbe-tls-index* *xbe-tls-zero* *xbe-imports* *xbe-sections-loaded*)
         (type u8 *xbe-debug*))
(defparameter *xbe-base* 0)
(defparameter *xbe-image-size* 0)
(defparameter *xbe-entry* 0)
(defparameter *xbe-thunk* 0)
(defparameter *xbe-stack* 0)
(defparameter *xbe-lba* 0)              ; default.xbe on the disc
(defparameter *xbe-file-size* 0)
(defparameter *xbe-sections* 0)
(defparameter *xbe-sec-headers* 0)
(defparameter *xbe-cert* 0)
(defparameter *xbe-title-id* 0)
(defparameter *xbe-tls-start* 0)
(defparameter *xbe-tls-end* 0)
(defparameter *xbe-tls-index* 0)
(defparameter *xbe-tls-zero* 0)
(defparameter *xbe-imports* 0)          ; the thunk table's entries
(defparameter *xbe-sections-loaded* 0)
(defparameter *xbe-debug* 0)            ; 1: the debug keys decoded it

(defmacro xbe-field (off) `(rd32 (+ *xbe-base* ,off)))

(defun xbe-in-image-p (a)
  (declare (type u32 a))
  (and (>= a *xbe-base*) (< a (+ *xbe-base* *xbe-image-size*))))

(defun xbe-read (off n ea)
  "N bytes at byte OFF of default.xbe to EA -> the bytes read"
  (declare (type u32 off n ea))
  (let ((r (xdvd-read *xbe-lba* *xbe-file-size* off n ea)))
    (if (< r 0) 0 r)))

(defun xbe-name-len (a n)
  "the length of the name at A: its bytes to the first 0 or to a byte that is not printable ASCII, at most N"
  (declare (type u32 a n))
  (dotimes (i n n)
    (let ((c (rd8 (+ a i))))
      (unless (and (>= c 32) (< c 127)) (return i)))))

(defun xbe-load-section (i)
  "section I's bytes from the file, the rest of its virtual size 0 -> 0, or +XBE-E-FORMAT+"
  (declare (type u32 i))
  (let* ((h (+ *xbe-sec-headers* (* 56 i))) (va (rd32 (+ h 4))) (vs (rd32 (+ h 8)))
         (raw (rd32 (+ h 12))) (rs (min (rd32 (+ h 16)) vs)))
    (declare (type u32 h va vs raw rs))
    (unless (and (xbe-in-image-p va) (<= (+ va vs) (+ *xbe-base* *xbe-image-size*)))
      (return-from xbe-load-section +xbe-e-format+))
    (mem-zero va vs)
    (xbe-read raw rs va)
    (setq *xbe-sections-loaded* (+ *xbe-sections-loaded* 1))
    0))

(defun xbe-say-libraries ()
  (let ((n (xbe-field #x160)) (a (xbe-field #x164)))
    (declare (type u32 n a))
    (when (>= *fmt-verbose* 1)
      (dotimes (i (min n 64))
        (let ((l (+ a (* 16 i))))
          (say 1 "xbe: library " (text l (xbe-name-len l 8)) " " (udec (rd16 (+ l 8))) "." (udec (rd16 (+ l 10))) "." (udec (rd16 (+ l 12)))
               " QFE " (udec (logand (rd16 (+ l 14)) #x1FFF)) ", approved " (udec (ldb (byte 2 13) (rd16 (+ l 14))))
               ", debug " (udec (ldb (byte 1 15) (rd16 (+ l 14)))))))))
  nil)

(defun xbe-bind-thunks ()
  "each import of the kernel thunk table replaced by what the kernel gives for its ordinal"
  (let ((a *xbe-thunk*) (n 0))
    (declare (type u32 a n))
    (loop while (and (< n 1024) (/= (rd32 a) 0)) do
      (let ((w (rd32 a)))
        (when (logbitp 31 w)
          (wr32 a (xbox-export (logand w #x1FF)))))
      (setq a (+ a 4) n (+ n 1)))
    (setq *xbe-imports* n))
  nil)

(defun xbe-load (lba size)
  "default.xbe (at LBA, SIZE bytes, on the attached disc) loaded and bound -> 0, or an +XBE-E-+ code"
  (declare (type u32 lba size))
  (setq *xbe-lba* lba *xbe-file-size* size *xbe-sections-loaded* 0)
  (let ((hdr (stage-alloc #x1000)))
    (declare (type u32 hdr))
    (when (< (xbe-read 0 #x1000 hdr) #x180) (return-from xbe-load +xbe-e-format+))
    (unless (= (rd32 hdr) +xbe-magic+) (return-from xbe-load +xbe-e-format+))
    (setq *xbe-base* (rd32 (+ hdr #x104)) *xbe-image-size* (rd32 (+ hdr #x10C)))
    (let ((hsize (rd32 (+ hdr #x108))))
      (declare (type u32 hsize))
      (unless (and (= (mod *xbe-base* +page+) 0) (>= *xbe-base* +page+) (<= hsize *xbe-image-size*)
                   (<= (+ *xbe-base* *xbe-image-size*) +kernel-phys+))
        (return-from xbe-load +xbe-e-format+))
      (let ((first (floor *xbe-base* +page+)) (pages (ceiling *xbe-image-size* +page+)))
        (declare (type u32 first pages))
        (unless (and (pages-free-p first pages) (>= (al-add first pages +al-image+) 0))
          (return-from xbe-load +xbe-e-space+)))
      (mem-zero *xbe-base* *xbe-image-size*)
      (xbe-read 0 hsize *xbe-base*)))
  ;; the keys: debug first, then retail
  (let ((e (xbe-field #x128)) (k (xbe-field #x158)))
    (declare (type u32 e k))
    (cond ((and (xbe-in-image-p (logxor e +key-entry-debug+)) (xbe-in-image-p (logxor k +key-thunk-debug+)))
           (setq *xbe-entry* (logxor e +key-entry-debug+) *xbe-thunk* (logxor k +key-thunk-debug+) *xbe-debug* 1))
          ((and (xbe-in-image-p (logxor e +key-entry-retail+)) (xbe-in-image-p (logxor k +key-thunk-retail+)))
           (setq *xbe-entry* (logxor e +key-entry-retail+) *xbe-thunk* (logxor k +key-thunk-retail+) *xbe-debug* 0))
          (t (return-from xbe-load +xbe-e-format+))))
  (setq *xbe-sections* (xbe-field #x11C) *xbe-sec-headers* (xbe-field #x120) *xbe-cert* (xbe-field #x118)
        *xbe-stack* (xbe-field #x130))
  (unless (and (< *xbe-sections* 256) (xbe-in-image-p *xbe-sec-headers*) (xbe-in-image-p *xbe-cert*))
    (return-from xbe-load +xbe-e-format+))
  (setq *xbe-title-id* (rd32 (+ *xbe-cert* 8)))
  (dotimes (i *xbe-sections*)
    (when (logbitp 1 (rd32 (+ *xbe-sec-headers* (* 56 i))))
      (unless (= (xbe-load-section i) 0) (return-from xbe-load +xbe-e-format+))))
  ;; TLS: its directory, in a loaded section
  (let ((tls (xbe-field #x12C)))
    (declare (type u32 tls))
    (setq *xbe-tls-start* 0 *xbe-tls-end* 0 *xbe-tls-index* 0 *xbe-tls-zero* 0)
    (when (xbe-in-image-p tls)
      (setq *xbe-tls-start* (rd32 tls) *xbe-tls-end* (rd32 (+ tls 4)) *xbe-tls-index* (rd32 (+ tls 8))
            *xbe-tls-zero* (rd32 (+ tls 16)))))
  (xbe-bind-thunks)
  (say 1 "xbe: title " (hex *xbe-title-id* 8) ", debug keys " (udec *xbe-debug*) ", base "
       (hex *xbe-base* 8) ", image " (hex *xbe-image-size* 8) ", entry " (hex *xbe-entry* 8) ", thunks at "
       (hex *xbe-thunk* 8) " (" (udec *xbe-imports*) " imports), sections " (udec *xbe-sections*) " ("
       (udec *xbe-sections-loaded*) " preloaded), stack " (hex *xbe-stack* 8))
  (say 1 "xbe: TLS data " (hex *xbe-tls-start* 8) ".." (hex *xbe-tls-end* 8) ", zero fill " (udec *xbe-tls-zero*)
       ", index at " (hex *xbe-tls-index* 8))
  (xbe-say-libraries)
  0)

;;; ---- the boot ------------------------------------------------------------------------------------

(declaim (type (signed-byte 32) *disc-handle*))
(defparameter *disc-handle* -1)       ; the XISO image, the D: drive's (sys/xbox/kernel)

(defun xbox-boot (path len)
  "the XISO image whose host path is LEN bytes at PATH: RAM made, default.xbe loaded and bound, the CPU at
   its start -> 0, or an error (said)"
  (declare (type u32 path len))
  (mem-reset)
  (mem-realias)
  (let ((h (host-file-open path len)))
    (when (< h 0)
      (say 0 "xbox: the image cannot be opened")
      (return-from xbox-boot fmt-e-io))
    (setq *disc-handle* h)
    (unless (= (xdvd-attach h) 0)
      (say 0 "xbox: the image is not an XISO (no MICROSOFT*XBOX*MEDIA at sector 32)")
      (return-from xbox-boot fmt-e-format))
    (let ((name (stage-alloc 16)))
      (unless (= (xdvd-lookup name (put-literal name "default.xbe")) 0)
        (say 0 "xbox: the image has no default.xbe")
        (return-from xbox-boot +xbe-e-image+)))
    (let ((r (xbe-load *xdvd-file-lba* *xdvd-file-size*)))
      (unless (= r 0)
        (say 0 "xbox: default.xbe is refused: " (dec r)
             " (-21 not an XBE or its addresses are outside its image, -22 its pages are not free)")
        (return-from xbox-boot r))))
  (xbox-start)
  0)
