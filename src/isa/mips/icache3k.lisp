;;;; icache3k.lisp - the R3000A's instruction cache as a timing model: which fetch hits, what a miss refills.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PSXSPX] "Memory Map", "i-Cache": 4096 bytes, direct-mapped, 256 lines of 4 words, the line chosen by
;;;; address bits 11..4 and tagged by the physical address, with a valid bit a word; it serves KUSEG and KSEG0,
;;;; not KSEG1. A miss under another tag fills the line from the fetched word to its end, with no wrapping
;;;; (IBLKSZ, the cache control register's bits 8-9, at 0 fills two words from word 0); a word not valid under
;;;; the line's own tag refills the whole line. Stores do not reach the cache; the BIOS's FlushCache clears the
;;;; valid bits through stores made with SR.IsC.
;;;;
;;;; Only the tags are kept, in an array of 256 words the machine owns (its state, saved with it): a line's
;;;; physical address (bits 31..4) and its words' valid bits (3..0). The words come from memory, so code written
;;;; over a cached line runs as written; the stale words a console would run until a flush are not modelled. The
;;;; machine charges its own costs for a hit and for each word refilled (the PS1's: src/sys/ps1/bus.lisp
;;;; FETCH-CYCLES); the PS2's IOP, an R3000A too, can keep a second array.

(in-package :isa.mips)

(defun r3k-icache-fetch (tags p two)
  "the fetch of the word at physical address P through the tags TAGS (256 words): the words it refilled from
   memory, 0 for a hit. TWO 1: IBLKSZ 0, a miss at word 0 fills two words"
  (declare (type (simple-array (unsigned-byte 32) (256)) tags) (type u32 p) (type u8 two))
  (let* ((i (logand (ash p -4) #xFF)) (w (logand (ash p -2) 3)) (e (aref tags i)) (line (logand p #xFFFFFFF0)))
    (declare (type u32 i w e line))
    (cond ((and (= (logand e #xFFFFFFF0) line) (logbitp w e)) 0)
          ((= (logand e #xFFFFFFF0) line) (setf (aref tags i) (logior line #xF)) 4)
          ((and (= w 0) (= two 1)) (setf (aref tags i) (logior line 3)) 2)
          (t (setf (aref tags i) (logior line (logand #xF (ash #xF w)))) (- 4 w)))))

(defun r3k-icache-invalidate (tags p)
  "a store with SR.IsC to physical address P: its line's words no longer valid"
  (declare (type (simple-array (unsigned-byte 32) (256)) tags) (type u32 p))
  (let ((i (logand (ash p -4) #xFF)))
    (setf (aref tags i) (logand (aref tags i) #xFFFFFFF0)))
  nil)

(defun r3k-icache-flush (tags)
  "every line empty"
  (declare (type (simple-array (unsigned-byte 32) (256)) tags))
  (dotimes (i 256) (setf (aref tags i) 0))
  nil)
