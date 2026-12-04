;;;; cart.lisp - the cartridge: a ROM image to big-endian, its header, its CIC, its TV standard, its save type.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/memory/cart.c, include/aether64/cart.h and
;;;; src/core/n64.c (resolve_cart_settings) ([N64BREW] "ROM Header").
;;;;
;;;; ROM images come in three byte orders, told apart by the first header
;;;; word (the PI's domain 1 configuration, 80371240h on retail
;;;; cartridges) as it is in the file:
;;;;
;;;;   .z64  80 37 12 40   big-endian, as the console sees it
;;;;   .v64  37 80 40 12   16-bit byte-swapped (Doctor V64)
;;;;   .n64  40 12 37 80   32-bit little-endian words
;;;;
;;;; else by where its 80h byte is (other PI configurations of homebrew).
;;;; The file's name says nothing. The image goes to the core's guest
;;;; memory at +ROM-BASE+ (physical 1000_0000h, the cartridge's domain 1
;;;; address 2) and is made big-endian there; it is at least 1000h bytes
;;;; (the header and IPL3) and at most 0FC0_0000h.
;;;;
;;;; The header: 08h the entry point IPL3 jumps to, 10h and 14h CRC1 and
;;;; CRC2, 20h the title (20 bytes), 3Bh the media, 3Ch the game's two
;;;; characters, 3Eh the country, 3Fh the version. The country gives the TV
;;;; standard (D F H I L P S U W X Y PAL, B MPAL, else NTSC). The CIC is
;;;; known from the CRC-32 of IPL3 (bytes 40h-FFFh): each CIC family has its
;;;; own IPL3; an unknown one boots as a 6102. The save: the homebrew
;;;; header ("ED" as the game's characters, the type in 3Fh's top four
;;;; bits), else a 16 Kbit EEPROM for the few games known to have one
;;;; ([AETHER64]'s list), else unknown, which gets a 4 Kbit EEPROM; SRAM
;;;; and FlashRAM tell themselves apart when used (flash.lisp).
;;;;
;;;; LLE only: nothing.

(in-package :sys.n64)

(defconstant +rom-base+ #x10000000)
(defconstant +rom-max+ #x0FC00000)
(defconstant +cart-boot-size+ #x1000)

;; the TV standards, as IPL passes them to the game in s4
(defconstant +tv-pal+ 0)
(defconstant +tv-ntsc+ 1)
(defconstant +tv-mpal+ 2)

;; the CICs
(defconstant +cic-unknown+ 0)
(defconstant +cic-6101+ 1)
(defconstant +cic-6102+ 2)              ; also 7101
(defconstant +cic-6103+ 3)              ; also 7103
(defconstant +cic-6105+ 4)              ; also 7105
(defconstant +cic-6106+ 5)              ; also 7106
(defconstant +cic-7102+ 6)
(defconstant +cic-8303+ 7)              ; the 64DD's IPL

;; the save memory a cartridge carries
(defconstant +save-unknown+ 0)
(defconstant +save-none+ 1)
(defconstant +save-eeprom-4k+ 2)
(defconstant +save-eeprom-16k+ 3)
(defconstant +save-sram-256k+ 4)
(defconstant +save-sram-768k+ 5)
(defconstant +save-flash+ 6)
(defconstant +save-sram-1m+ 7)

;; the image's byte order in its file
(defconstant +rom-z64+ 1)
(defconstant +rom-v64+ 2)
(defconstant +rom-n64+ 3)

(declaim (type u32 *rom-size* *boot-crc*) (type u8 *rom-format* *cic* *cart-cic* *tv* *cart-tv* *save-type*))
(defparameter *rom-size* 0)            ; 0: no cartridge
(defparameter *rom-format* 0)
(defparameter *boot-crc* 0)            ; the CRC-32 of IPL3
(defparameter *cart-cic* 0)            ; the CIC the IPL3 shows
(defparameter *cart-tv* 1)             ; the TV standard the country shows
(defparameter *cic* +cic-6102+)        ; the machine's: the cartridge's, or an override (--cic)
(defparameter *tv* +tv-ntsc+)
(defparameter *save-type* 0)

(defun cart-detect-format (b0 b1 b3)
  "the format from the image's first bytes -> +ROM-Z64+ .. +ROM-N64+, or 0"
  (declare (type u8 b0 b1 b3))
  (cond ((= b0 #x80) +rom-z64+)
        ((= b1 #x80) +rom-v64+)
        ((= b3 #x80) +rom-n64+)
        (t 0)))

(defun cart-normalize (n fmt)
  "the N bytes at +ROM-BASE+ from FMT to big-endian"
  (declare (type u32 n) (type u8 fmt))
  (cond ((= fmt +rom-v64+)
         (let ((i 0))
           (declare (type u32 i))
           (loop while (<= (+ i 2) n) do
             (let ((a (+ +rom-base+ i)))
               (mem-write 16 a (bswap 16 (mem-read 16 a))))
             (setq i (+ i 2)))))
        ((= fmt +rom-n64+)
         (let ((i 0))
           (declare (type u32 i))
           (loop while (<= (+ i 4) n) do
             (let ((a (+ +rom-base+ i)))
               (mem-write 32 a (bswap 32 (mem-read 32 a))))
             (setq i (+ i 4))))))
  nil)

(defun crc32 (ea n)
  "the CRC-32 (IEEE 802.3, reflected, EDB88320h) of the N guest bytes at EA"
  (declare (type u32 ea n))
  (let ((crc #xFFFFFFFF))
    (declare (type u32 crc))
    (dotimes (i n)
      (setq crc (logxor crc (mem-read 8 (+ ea i))))
      (dotimes (b 8)
        (setq crc (logxor (ash crc -1) (if (logbitp 0 crc) #xEDB88320 0)))))
    (logxor crc #xFFFFFFFF)))

(defun detect-cic (crc)
  "the CIC whose IPL3 has CRC-32 CRC"
  (declare (type u32 crc))
  (case crc
    (#x6170A4A1 +cic-6101+)
    (#x90BB6CB5 +cic-6102+)
    (#x0B050EE0 +cic-6103+)
    (#x98BC2C86 +cic-6105+)
    (#xACC8580A +cic-6106+)
    (#x009E9EA3 +cic-7102+)
    (#x0E018159 +cic-8303+)
    (t +cic-unknown+)))

(defun cic-seed (cic)
  "the seed byte the PIF hands to IPL3 for its checksum"
  (declare (type u8 cic))
  (case cic
    (3 #x78) (4 #x91) (5 #x85) (7 #xDD)
    (t #x3F)))

(defun tv-from-country (c)
  (declare (type u8 c))
  (case c
    ((68 70 72 73 76 80 83 85 87 88 89) +tv-pal+)   ; D F H I L P S U W X Y
    (66 +tv-mpal+)                                  ; B
    (t +tv-ntsc+)))

(defun find-save-type ()
  "the save the header declares, or the known games' 16 Kbit EEPROM, or unknown"
  (let ((c0 (mem-read 8 (+ +rom-base+ #x3C))) (c1 (mem-read 8 (+ +rom-base+ #x3D))))
    (if (and (= c0 69) (= c1 68))                   ; "ED": the homebrew header
        (let ((u (ash (mem-read 8 (+ +rom-base+ #x3F)) -4)))
          (if (< u 7) (+ u 1) +save-unknown+))      ; none, 4K, 16K, SRAM 256K, 768K, FlashRAM, SRAM 1M
        (let ((id (logior (ash c0 8) c1)))
          (case id
            ;; The save chip is a part on the cartridge's board, not data in its
            ;; ROM: a retail header does not name it, and the game finds it only by
            ;; asking the joybus (EEPROM) or the PI (SRAM, FlashRAM). These game
            ;; IDs are boards fitted with the 16 Kbit EEPROM, a hardware fact of
            ;; those cartridges: [AETHER64]'s list (src/memory/cart.c) and the
            ;; games [MAME]'s software list (hash/n64.xml) notes as "Requires
            ;; [16KB EEPROM]" (Mario Party 3's board: U2 BK16D). 2M Madden NFL
            ;; 2002, 3D Doraemon 3, B7 Banjo-Tooie, CZ Custom Robo V2, D2
            ;; Doraemon 2, DO Donkey Kong 64, EP Star Wars Episode I Racer, EV
            ;; Neon Genesis Evangelion, FU Conker's Bad Fur Day, M8 Mario Tennis,
            ;; MV Mario Party 3, MX Excitebike 64, PD Perfect Dark, R7 Robot
            ;; Ponkottsu 64, RZ Ridge Racer 64, UB Ultraman Battle Collection 64,
            ;; YS Yoshi's Story. Every other retail board is "unknown" (cart-say
            ;; says so; n64-reset then fits a 4 Kbit EEPROM, and SRAM or
            ;; FlashRAM answer on the PI, as [AETHER64] does). A 16 Kbit game
            ;; given the 4 Kbit part can stop at boot (Mario Party 3 halts in
            ;; its own check).
            ((#x324D #x3344 #x4237 #x435A #x4432 #x444F #x4550 #x4556 #x4655
              #x4D38 #x4D56 #x4D58 #x5044 #x5237 #x525A #x5542 #x5953)
             +save-eeprom-16k+)
            (t +save-unknown+))))))

(defun cart-entry () (mem-read 32 (+ +rom-base+ 8)))
(defun cart-crc1 () (mem-read 32 (+ +rom-base+ #x10)))
(defun cart-crc2 () (mem-read 32 (+ +rom-base+ #x14)))

(defun cart-parse (n)
  "the N-byte image at +ROM-BASE+ (in its file's order) -> 0, or FMT-E-FORMAT"
  (declare (type u32 n))
  (let ((fmt (cart-detect-format (mem-read 8 +rom-base+) (mem-read 8 (+ +rom-base+ 1))
                                 (mem-read 8 (+ +rom-base+ 3)))))
    (cond ((< n +cart-boot-size+)
           (say 1 "cart: the image is too small (" (udec n) " bytes, at least 4096)")
           fmt-e-format)
          ((> n +rom-max+)
           (say 1 "cart: the image is too large (" (udec n) " bytes)")
           fmt-e-format)
          ((= fmt 0)
           (say 1 "cart: not an N64 ROM image (" (hex (mem-read 32 +rom-base+) 8) ")")
           fmt-e-format)
          (t
           (cart-normalize n fmt)
           (setq *rom-size* n *rom-format* fmt
                 *boot-crc* (crc32 (+ +rom-base+ #x40) (- +cart-boot-size+ #x40)))
           (setq *cart-cic* (detect-cic *boot-crc*)
                 *cart-tv* (tv-from-country (mem-read 8 (+ +rom-base+ #x3E)))
                 *save-type* (find-save-type))
           0))))

(defun cart-load (i)
  "the ROM image named by command-line argument I into the cartridge -> 0, or an error (said)"
  (declare (type u32 i))
  (let* ((name (stage-alloc 4096)) (len (host-arg i name 4000)) (h (if (< len 0) -1 (host-file-open name len))))
    (if (< h 0)
        (progn (say 0 "cart: cannot open the ROM image") fmt-e-io)
        (let ((size (host-file-size h)))
          (if (or (< size 0) (> size +rom-max+))
              (progn (host-file-close h) (say 0 "cart: the ROM image is too large") fmt-e-format)
              (let ((n (host-file-read h 0 +rom-base+ size)))
                (host-file-close h)
                (if (< n size) fmt-e-io (cart-parse size))))))))

(defun cart-say ()
  "the cartridge's lines: its title, ID, size, format; entry, CRCs, CIC, TV, save"
  (say 1 "cart: '" (text (+ +rom-base+ #x20) (cstr-len (+ +rom-base+ #x20) 20)) "' ["
       (text (+ +rom-base+ #x3B) (cstr-len (+ +rom-base+ #x3B) 4)) "] v"
       (udec (mem-read 8 (+ +rom-base+ #x3F))) ", " (udec (ash *rom-size* -10)) " KiB, "
       (udec *rom-format*) " (1 z64, 2 v64, 3 n64)")
  (when (= *save-type* +save-unknown+)
    (say 1 "cart: the board's save chip is unknown: a 4 Kbit EEPROM on the joybus, SRAM or FlashRAM on the PI"))
  (say 1 "cart: entry " (hex (cart-entry) 8) ", CRC " (hex (cart-crc1) 8) " " (hex (cart-crc2) 8)
       ", IPL3 CRC-32 " (hex *boot-crc* 8) ", CIC " (udec *cart-cic*) " (0 unknown), TV " (udec *cart-tv*)
       ", save " (udec *save-type*))
  nil)

(defun cart-resolve (cic-override tv-override)
  "the machine's CIC and TV standard from the cartridge's and the overrides (0: none; a TV is 1 + its number)"
  (declare (type u8 cic-override tv-override))
  (setq *tv* (if (/= tv-override 0) (- tv-override 1) (if (= *rom-size* 0) +tv-ntsc+ *cart-tv*)))
  (setq *cic* (if (/= cic-override 0) cic-override *cart-cic*))
  (when (= *cic* +cic-unknown+)
    (when (/= *rom-size* 0)
      (say 1 "boot: unknown CIC (IPL3 CRC-32 " (hex *boot-crc* 8) "): taken as a 6102"))
    (setq *cic* +cic-6102+))
  nil)
