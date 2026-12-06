;;;; cart.lisp - the NES's cartridge: an iNES image, its mapper's ROM, RAM and nametable wiring.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "INES", "NES 2.0", "NROM", "Mirroring". An image is a 16-byte
;;;; header ("NES" $1A; PRG ROM in 16 KiB units, CHR ROM in 8 KiB units; flags 6:
;;;; bit 0 the nametables' wiring, 1 a battery, 2 a 512-byte trainer, 3 four
;;;; screens, 4-7 the mapper's low nibble; flags 7: 4-7 its high nibble, 2-3
;;;; $08 for NES 2.0, whose extra bits this reads as zero), the trainer, PRG ROM,
;;;; CHR ROM (none: 8 KiB of CHR RAM).
;;;;
;;;; NROM (mapper 0): PRG ROM at $8000-$FFFF, 16 KiB mirrored or 32 KiB; the
;;;; pattern tables at the PPU's $0000-$1FFF; the nametables wired horizontally
;;;; (PPU A11 picks one of the console's two) or vertically (A10). Nothing sits at
;;;; $4020-$7FFF, unless the header gives a battery: then 8 KiB of PRG RAM at
;;;; $6000 (Family BASIC's board; a choice for the rest). An image with another
;;;; mapper is refused by its number.
;;;;
;;;; The saves (--saves): a battery's PRG RAM in the file nes/NAME.sav of the
;;;; platform's file system root, NAME the image's file name, read at power on
;;;; (none yet: the RAM starts at 0) and written back once a frame when the RAM
;;;; changed (lib's DEFINE-SAVE-FILE, the Game Boy's too).

(in-package :sys.nes)

(defconstant +prg-rom-max+ (* 4 1024 1024))
(defconstant +chr-max+ (* 1024 1024))

(declaim (type u32 *prg-size* *chr-size* *prg-ram-size* *cart-name* *cart-name-len*)
         (type u16 *mapper*) (type u8 *chr-ram* *mirror* *battery*))
(defparameter *prg-size* 0)             ; PRG ROM's bytes
(defparameter *chr-size* 0)             ; CHR's bytes (ROM, or 8 KiB of RAM)
(defparameter *chr-ram* 0)              ; 1: CHR is RAM
(defparameter *prg-ram-size* 0)         ; PRG RAM's bytes at $6000 (0: none)
(defparameter *mapper* 0)
(defparameter *mirror* 0)               ; 0 horizontal, 1 vertical, 2 four screens
(defparameter *battery* 0)
(defparameter *cart-name* 0)            ; staging: the image's file name (the saves')
(defparameter *cart-name-len* 0)
(declaim (type u8 *saves* *cart-dirty*) (type u32 *save-buf*))
(defparameter *saves* 0)                ; --saves
(defparameter *cart-dirty* 0)           ; 1: PRG RAM written since the last save
(defparameter *save-buf* 0)             ; staging: the save's path

(defun cart-read (a open)
  "the CPU's read at A ($4020-$FFFF): the cartridge's byte, or OPEN, the data bus, where it drives nothing"
  (declare (type u16 a) (type u8 open))
  (cond ((>= a #x8000) (mem-read 8 (+ +prg-rom+ (mod (- a #x8000) *prg-size*))))
        ((and (>= a #x6000) (> *prg-ram-size* 0)) (mem-read 8 (+ +prg-ram+ (mod (- a #x6000) *prg-ram-size*))))
        (t open)))

(defun cart-write (a v)
  "the CPU's write of V at A ($4020-$FFFF): PRG RAM's, or nothing (NROM's ROM takes no write)"
  (declare (type u16 a) (type u8 v))
  (when (and (>= a #x6000) (< a #x8000) (> *prg-ram-size* 0))
    (mem-write 8 (+ +prg-ram+ (mod (- a #x6000) *prg-ram-size*)) v)
    (setq *cart-dirty* 1))
  nil)

(defun chr-read (a)
  "the pattern tables' byte at the PPU's A ($0000-$1FFF)"
  (declare (type u16 a))
  (mem-read 8 (+ +chr+ (mod a *chr-size*))))

(defun chr-write (a v)
  (declare (type u16 a) (type u8 v))
  (when (= *chr-ram* 1) (mem-write 8 (+ +chr+ (mod a *chr-size*)) v))
  nil)

(defun nametable-offset (a)
  "the console's nametable RAM's offset for the PPU's A ($2000-$3EFF), by the cartridge's wiring"
  (declare (type u16 a))
  (let ((n (logand a #x0FFF)))
    (declare (type u16 n))
    (case *mirror*
      (0 (logior (logand n #x3FF) (if (logbitp 11 n) #x400 0)))      ; horizontal: A11
      (1 (logand n #x7FF))                                            ; vertical: A10
      (t n))))

(defun say-mapper-name (m)
  "the common name of mapper M, when it has one the README lists"
  (declare (type u16 m))
  (host-write-string (case m (1 "(MMC1) ") (2 "(UxROM) ") (3 "(CNROM) ") (4 "(MMC3) ") (7 "(AxROM) ") (t "")))
  nil)

(defun cart-load (i)
  "the image named by command-line argument I -> 0, or an error (said): not an iNES image, too large, or a mapper
   that is not described"
  (declare (type u32 i))
  (let* ((name (stage-alloc 4096)) (len (host-arg i name 4000)) (h (if (< len 0) -1 (host-file-open name len)))
         (head (stage-alloc 16)))
    (if (< h 0)
        (progn (say 0 "cart: cannot open the cartridge image") fmt-e-io)
        (let ((size (host-file-size h)))
          (if (or (< size 16) (< (host-file-read h 0 head 16) 16)
                  (/= (mem-read 32 head :le) #x1A53454E))
              (progn (host-file-close h)
                     (say 0 "cart: the image is no iNES image (its first bytes are not \"NES\" $1A)")
                     fmt-e-format)
              (let* ((f6 (mem-read 8 (+ head 6))) (f7 (mem-read 8 (+ head 7)))
                     (prg (* (mem-read 8 (+ head 4)) 16384)) (chr (* (mem-read 8 (+ head 5)) 8192))
                     (skip (+ 16 (if (logbitp 2 f6) 512 0)))
                     (m (logior (ash f6 -4) (logand f7 #xF0))))
                (declare (type u8 f6 f7) (type u32 prg chr skip) (type u16 m))
                (cond ((or (= prg 0) (> prg +prg-rom-max+) (> chr +chr-max+) (< size (+ skip prg chr)))
                       (host-file-close h)
                       (say 0 "cart: the header gives " (udec prg) " bytes of PRG ROM and " (udec chr)
                            " of CHR ROM, which the image's " (dec size) " bytes do not hold")
                       fmt-e-format)
                      ((/= m 0)
                       (host-file-close h)
                       (host-write-string "cart: mapper ")
                       (host-write-udec m)
                       (host-write-string " ")
                       (say-mapper-name m)
                       (say 0 "is not described yet (NROM, mapper 0, is; src/sys/nes/README.md)")
                       fmt-e-unsupported)
                      (t
                       (host-file-read h skip +prg-rom+ prg)
                       (when (> chr 0) (host-file-read h (+ skip prg) +chr+ chr))
                       (host-file-close h)
                       (setq *prg-size* prg *chr-size* (if (= chr 0) 8192 chr) *chr-ram* (if (= chr 0) 1 0)
                             *mapper* m *mirror* (if (logbitp 3 f6) 2 (logand f6 1)) *battery* (bit-at f6 1)
                             *prg-ram-size* (if (= (bit-at f6 1) 1) 8192 0)
                             *cart-name* (path-name-start name len)
                             *cart-name-len* (- len (- (path-name-start name len) name)))
                       0))))))))

(defun cart-say ()
  "the cartridge as loaded, at --log 1"
  (when (>= *fmt-verbose* 1)
    (host-write-string "cart: mapper ")
    (host-write-udec *mapper*)
    (host-write-string ", PRG ROM ")
    (host-write-udec (floor *prg-size* 1024))
    (host-write-string (if (= *chr-ram* 1) " KiB, CHR RAM " " KiB, CHR ROM "))
    (host-write-udec (floor *chr-size* 1024))
    (host-write-string (case *mirror* (0 " KiB, nametables horizontal") (1 " KiB, nametables vertical")
                         (t " KiB, four screens")))
    (host-write-string (if (= *battery* 1) ", battery" ""))
    (host-newline))
  nil)

;;; ---- the saves (--saves) -------------------------------------------------------------------------

;; the platform's file system (its root KIT_FS_ROOT), as the Game Boy's saves use it (src/sys/gb/cart.lisp)
(defhost host-fs-open ((path u32) (len u32) (flags u32)) s32 -1)
(defhost host-fs-close ((h u32)) s32 0)
(defhost host-fs-read ((h u32) (ea u32) (n u64)) s64 0)
(defhost host-fs-write ((h u32) (ea u32) (n u64)) s64 n)
(defhost host-fs-mkdir ((path u32) (len u32)) s32 0)

(define-save-file save-file-load save-file-store "nes" *cart-name* *cart-name-len* *save-buf*)

(defun cart-save-load ()
  "the battery's PRG RAM from the save, with --saves; --saves with no battery said"
  (dotimes (j *prg-ram-size*) (mem-write 8 (+ +prg-ram+ j) 0))
  (cond ((= *saves* 0) nil)
        ((= *battery* 0)
         (say 0 "cart: --saves given, but the cartridge has no battery: nothing of this image is saved"))
        (t
         (let ((n (save-file-load +prg-ram+ *prg-ram-size* 0 0)))
           (declare (type s64 n))
           (cond ((< n 0)
                  (say 1 "cart: no save yet (nes/" (text *cart-name* *cart-name-len*) ".sav): the PRG RAM starts at 0"))
                 ((< n *prg-ram-size*)
                  (say 0 "cart: the save has " (dec n) " bytes of the PRG RAM's " (udec *prg-ram-size*)
                       ": the rest stays 0"))
                 (t nil)))))
  (setq *cart-dirty* 0)
  nil)

(defun cart-save ()
  "the battery's PRG RAM back to the save, once a frame when it changed (--saves)"
  (when (and (= *saves* 1) (= *battery* 1) (= *cart-dirty* 1))
    (setq *cart-dirty* 0)
    (when (= (save-file-store +prg-ram+ *prg-ram-size* 0 0) 0)
      (say 0 "cart: the save nes/" (text *cart-name* *cart-name-len*) ".sav cannot be written: the PRG RAM is kept "
           "in the run only")))
  nil)
