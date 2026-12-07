;;;; bitread.lisp - the .bit reader (bitfile.lisp) on the twelve Opus test vectors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For each vector the command line names: its packets, their bytes, the
;;;; longest, and how many carry no final range (0, which opus_demo does
;;;; not check). The counts are what a reader of the format of
;;;; src/opus_demo.c finds; the decoder's tests walk the same packets.

(in-package :lib.opus)

(define-entry main "main" ()
  (let ((i 0))
    (declare (type u32 i))
    (loop
      (when (< (bit-open i) 0) (return))
      (let ((n 0) (bytes 0) (most 0) (zero 0))
        (declare (type u32 n bytes most zero))
        (loop while (= (bit-next) 1) do
          (setq n (+ n 1) bytes (+ bytes *bit-len*) most (max most *bit-len*))
          (when (= *bit-rng* 0) (setq zero (+ zero 1))))
        (host-write-string "vector ") (host-write-udec (+ i 1)) (host-write-string ": ")
        (host-write-udec n) (host-write-string " packets, ") (host-write-udec bytes)
        (host-write-string " bytes, the longest ") (host-write-udec most)
        (host-write-string ", ") (host-write-udec zero) (host-write-string " with no final range")
        (host-newline))
      (setq i (+ i 1)))))

#-ctil (main)
