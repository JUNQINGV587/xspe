;;;; asm.lisp - the tests' RDP command words, built from the fields [N64BREW] gives, and a command list.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each builder puts the fields of one command where [N64BREW] "Reality
;;;; Display Processor/Commands" places them (opcode in bits 61-56); a
;;;; test appends the words with EMIT and runs them from RDRAM with
;;;; RUN-LIST, as a game's command list is run (rdp-process).

(in-package :isa.rdp)

(defmacro field (v pos width) `(ash (ldb (byte ,width 0) ,v) ,pos))

(defun op (code) (declare (type u8 code)) (ash code 56))

(defun c-sync-full () (op #x29))
(defun c-sync-pipe () (op #x27))
(defun c-other-modes (v) (declare (type u64 v)) (logior (op #x2F) (ldb (byte 56 0) v)))
(defun c-fill-color (v) (declare (type u32 v)) (logior (op #x37) v))
(defun c-blend-color (v) (declare (type u32 v)) (logior (op #x39) v))
(defun c-prim-color (v) (declare (type u32 v)) (logior (op #x3A) v))
(defun c-env-color (v) (declare (type u32 v)) (logior (op #x3B) v))
(defun c-prim-depth (z dz) (declare (type u16 z dz)) (logior (op #x2E) (field z 16 16) (field dz 0 16)))
(defun c-z-image (addr) (declare (type u32 addr)) (logior (op #x3E) (field addr 0 24)))

(defun c-image (code fmt size width addr)
  "Set Texture Image (3Dh) or Set Color Image (3Fh): WIDTH in texels/pixels"
  (declare (type u8 code fmt size) (type u32 width addr))
  (logior (op code) (field fmt 53 3) (field size 51 2) (field (- width 1) 32 10) (field addr 0 24)))

(defun c-color-image (fmt size width addr) (c-image #x3F fmt size width addr))
(defun c-tex-image (fmt size width addr) (c-image #x3D fmt size width addr))

(defun c-box (code xh yh xl yl)
  "a command of two 10.2 corners: XL YL in bits 55-32, XH YH in 23-0 (Fill Rectangle, Set
   Scissor with XH YH in 55-32: see C-SCISSOR)"
  (declare (type u8 code) (type u32 xh yh xl yl))
  (logior (op code) (field xl 44 12) (field yl 32 12) (field xh 12 12) (field yh 0 12)))

(defun c-scissor (xh yh xl yl)
  (declare (type u32 xh yh xl yl))
  (logior (op #x2D) (field xh 44 12) (field yh 32 12) (field xl 12 12) (field yl 0 12)))

(defun c-fill-rect (xh yh xl yl) (c-box #x36 xh yh xl yl))

(defun c-tile-cmd (code tile sl tl sh th)
  "Set Tile Size (32h), Load TLUT (30h), Load Block (33h, TH the DxT), Load Tile (34h)"
  (declare (type u8 code tile) (type u32 sl tl sh th))
  (logior (op code) (field sl 44 12) (field tl 32 12) (field tile 24 3) (field sh 12 12) (field th 0 12)))

(defun c-set-tile (fmt size line tmem tile palette cmt maskt cms masks)
  "Set Tile (35h): CMT and CMS 2 bits each, mirror (1) and clamp (2); shifts 0"
  (declare (type u8 fmt size tile palette cmt maskt cms masks) (type u16 line tmem))
  (logior (op #x35) (field fmt 53 3) (field size 51 2) (field line 41 9) (field tmem 32 9) (field tile 24 3)
          (field palette 20 4) (field cmt 18 2) (field maskt 14 4) (field cms 8 2) (field masks 4 4)))

(defun c-tex-rect (tile xh yh xl yl flip)
  (declare (type u8 tile flip) (type u32 xh yh xl yl))
  (logior (op (+ #x24 flip)) (field xl 44 12) (field yl 32 12) (field tile 24 3) (field xh 12 12) (field yh 0 12)))

(defun c-tex-coords (s tt dsdx dtdy)
  "a texture rectangle's second word: S T s10.5, DsDx DtDy s5.10"
  (declare (type s32 s tt dsdx dtdy))
  (logior (field s 48 16) (field tt 32 16) (field dsdx 16 16) (field dtdy 0 16)))

(defun c-combine2 (a0 b0 c0 d0 aa0 ab0 ac0 ad0 a1 b1 c1 d1 aa1 ab1 ac1 ad1)
  "Set Combine Mode (3Ch): cycle 0 colour (A-B)*C+D, alpha the same, then cycle 1, each input
   named by its number in its own table"
  (declare (type u8 a0 b0 c0 d0 aa0 ab0 ac0 ad0 a1 b1 c1 d1 aa1 ab1 ac1 ad1))
  (logior (op #x3C) (field a0 52 4) (field c0 47 5) (field aa0 44 3) (field ac0 41 3) (field a1 37 4)
          (field c1 32 5) (field b0 28 4) (field b1 24 4) (field aa1 21 3) (field ac1 18 3) (field d0 15 3)
          (field ab0 12 3) (field ad0 9 3) (field d1 6 3) (field ab1 3 3) (field ad1 0 3)))

(defun c-combine (a b c d aa ab ac ad)
  "the same thing in both cycles (aether64's tests' combine_cmd)"
  (c-combine2 a b c d aa ab ac ad a b c d aa ab ac ad))

;; (deftable name type (values...)): a typed array of constants, for the cases' data
(defmacro deftable (name type values)
  `(progn (declaim (type (simple-array ,type (,(length values))) ,name))
          (defvar ,name (make-array ,(length values) :element-type ',type :initial-contents ',values))))

;;; ---- the command list --------------------------------------------------------------------------

(defconstant +list+ #x4000)

(declaim (type (simple-array (unsigned-byte 64) (512)) *words*) (type u32 *nwords*))
(defvar *words* (make-array 512 :element-type '(unsigned-byte 64) :initial-element 0))
(defvar *nwords* 0)

(defun emit (w)
  (declare (type u64 w))
  (setf (aref *words* *nwords*) w)
  (setq *nwords* (+ *nwords* 1))
  nil)

(defun run-list (rdp)
  "the words emitted so far, written to RDRAM at +LIST+ and run; the list emptied; -> the new
   current address"
  (declare (type rdp rdp))
  (dotimes (i *nwords*) (mem-write 64 (+ +list+ (* 8 i)) (aref *words* i)))
  (let ((end (+ +list+ (* 8 *nwords*))))
    (setq *nwords* 0)
    (rdp-process rdp +list+ end 0)))

(defun clear-mem (rdp addr bytes)
  "BYTES of RDRAM from ADDR zero, and their hidden bits"
  (declare (type rdp rdp) (type u32 addr bytes))
  (dotimes (i bytes) (mem-write 8 (+ addr i) 0))
  (loop for a from addr below (+ addr bytes) by 4 do (rdp-hidden-write32 rdp a 0 #xFFFFFFFF))
  nil)

(defun mem-hash (rdp addr bytes)
  "a 64-bit FNV-1a of BYTES of RDRAM from ADDR, each 16-bit word's hidden bits after its bytes"
  (declare (type rdp rdp) (type u32 addr bytes))
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (dotimes (i bytes)
      (setq h (wrap 64 (* (logxor h (mem-read 8 (+ addr i))) #x100000001B3)))
      (when (= (logand i 1) 1)
        (setq h (wrap 64 (* (logxor h (rdp-hidden-ref rdp (+ addr i))) #x100000001B3)))))
    h))

;;; ---- printing and checking ------------------------------------------------------------------------

(declaim (type u32 *bad*))
(defvar *bad* 0 "the checks that failed")

(defun say-hex (s v digits)
  (host-write-string s) (host-write-hex v digits) nil)

(defun check (what got want)
  "a check: a line only when it fails"
  (declare (type u64 got want))
  (unless (= got want)
    (setq *bad* (+ *bad* 1))
    (host-write-string "BAD ") (host-write-string what)
    (say-hex " got " got 8) (say-hex " want " want 8) (host-newline))
  nil)

(defun check-at (what x y got want)
  (declare (type u32 x y) (type u64 got want))
  (unless (= got want)
    (setq *bad* (+ *bad* 1))
    (host-write-string "BAD ") (host-write-string what)
    (host-write-string " (") (host-write-udec x) (host-write-string ",") (host-write-udec y)
    (host-write-string ")") (say-hex " got " got 8) (say-hex " want " want 8) (host-newline))
  nil)
