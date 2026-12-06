;;;; cart.lisp - the cartridge: the ROM image's loader and its header's checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A ROM image is 192 bytes (its header) to 32 MiB (the cartridge's address
;;;; space); it is read whole to 08000000h. Its header (GBATEK "GBA Cartridge
;;;; Header" *(unverified)*, as [SCARLETNX-AGB] cartridge.c checks it): an ARM
;;;; branch at 0 (the program's entry), the title at A0h (12 bytes), the game
;;;; code at ACh (4), the maker code at B0h (2), the fixed byte 96h at B2h, the
;;;; version at BCh and the complement check at BDh, -(the sum of A0h-BCh) -
;;;; 19h. An image whose first word is no branch, or whose B2h is not 96h, is
;;;; refused, naming the value found; a complement check that does not match
;;;; is said and the image taken (the console's BIOS would not start it). The
;;;; logo at 04h is not checked: no copy of it is kept to check it against.
;;;;
;;;; The ROM's window holds the image over its extent, the image's size, but
;;;; a 1 MiB image four times over 4 MiB ([SCARLETNX-AGB], as mGBA has it);
;;;; past it a read gives the halfword address the cartridge latched (bus.lisp).

(in-package :sys.gba)

(declaim (type u32 *gamecode*))
(defparameter *gamecode* 0)              ; the header's game code, its four letters as a little-endian word

(defun header-complement ()
  "the complement check of the header as loaded: -(the sum of bytes A0h-BCh) - 19h"
  (let ((sum 0))
    (declare (type u32 sum))
    (loop for i from #xA0 to #xBC do (setq sum (+ sum (mem-read 8 (+ +rom-base+ i) :le))))
    (logand (- #x10000 sum #x19) #xFF)))   ; the sum is at most 29 x 255

(defun cart-parse ()
  "the loaded image's header checked -> 0, or an error (said)"
  (let ((entry (mem-read 32 +rom-base+ :le)) (fixed (mem-read 8 (+ +rom-base+ #xB2) :le))
        (sum (header-complement)) (said (mem-read 8 (+ +rom-base+ #xBD) :le)))
    (declare (type u32 entry fixed sum said))
    (cond ((/= (logand entry #xFF000000) #xEA000000)
           (say 0 "cart: the image starts with " (hex entry 8) ", not an ARM branch: no GBA program")
           fmt-e-format)
          ((/= fixed #x96)
           (say 0 "cart: the header's byte B2h is " (hex fixed 2) ", not the fixed 96h: no GBA program")
           fmt-e-format)
          (t (unless (= sum said)
               (say 0 "cart: the header's complement check (BDh) is " (hex said 2) " and its bytes A0h-BCh give "
                    (hex sum 2) ": taken as it is (the console's BIOS would not start it)"))
             (setq *gamecode* (mem-read 32 (+ +rom-base+ #xAC) :le)
                   *rom-extent* (if (= *rom-size* #x100000) #x400000 *rom-size*))
             fmt-ok))))

(defun gba-load-cart (image-arg)
  "the ROM image named by command-line argument IMAGE-ARG into the cartridge's window -> 0, or an error (said)"
  (declare (type u32 image-arg))
  (let* ((name (stage-alloc 4096)) (len (host-arg image-arg name 4000))
         (h (if (< len 0) -1 (host-file-open name len))))
    (if (< h 0)
        (progn (say 0 "cart: cannot open the image") fmt-e-io)
        (let ((size (host-file-size h)))
          (cond ((or (< size #xC0) (> size +rom-max+))
                 (host-file-close h)
                 (say 0 "cart: " (dec size) " bytes is no GBA ROM image (192 bytes to 32 MiB)")
                 fmt-e-format)
                ((< (host-file-read h 0 +rom-base+ size) size)
                 (host-file-close h)
                 (say 0 "cart: the image could not be read whole")
                 fmt-e-io)
                (t (host-file-close h)
                   (setq *rom-size* size)
                   (cart-parse)))))))

(defun board-load-say ()
  "the loaded cartridge in a line: its title, codes, version and size"
  (say 0 "cart: \"" (text (+ +rom-base+ #xA0) (cstr-len (+ +rom-base+ #xA0) 12)) "\" code "
       (text (+ +rom-base+ #xAC) 4) " maker " (text (+ +rom-base+ #xB0) 2) " version "
       (udec (mem-read 8 (+ +rom-base+ #xBC) :le)) ", " (udec *rom-size*) " bytes"))
