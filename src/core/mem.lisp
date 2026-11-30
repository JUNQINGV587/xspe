;;;; mem.lisp - the guest's main memory, as host interfaces.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Main memory (the PS3's 32-bit effective address space as the PPU and the
;;;; MFC see it) is provided by the platform: a resolute maps it so that loads
;;;; and stores are plain host memory accesses. The reference implementation
;;;; below is a sparse byte store, enough for ECL to run tests.
;;;; All accesses are big-endian, as the Cell's.

(in-package :core)

(defvar *guest-memory* (make-hash-table)
  "Reference implementation only: page number -> 4 KiB byte vector")

(defun guest-page (ea)
  (let ((pn (ash ea -12)))
    (or (gethash pn *guest-memory*)
        (setf (gethash pn *guest-memory*)
              (make-array 4096 :element-type '(unsigned-byte 8) :initial-element 0)))))

(defhost host-mem-read8 ((ea (unsigned-byte 32))) (unsigned-byte 8)
  (aref (guest-page ea) (logand ea 4095)))

(defhost host-mem-write8 ((ea (unsigned-byte 32)) (value (unsigned-byte 8))) nil
  (setf (aref (guest-page ea) (logand ea 4095)) value)
  nil)

(defhost host-mem-read16 ((ea (unsigned-byte 32))) (unsigned-byte 16)
  (logior (ash (host-mem-read8 ea) 8) (host-mem-read8 (ldb (byte 32 0) (+ ea 1)))))
(defhost host-mem-read32 ((ea (unsigned-byte 32))) (unsigned-byte 32)
  (logior (ash (host-mem-read16 ea) 16) (host-mem-read16 (ldb (byte 32 0) (+ ea 2)))))
(defhost host-mem-read64 ((ea (unsigned-byte 32))) (unsigned-byte 64)
  (logior (ash (host-mem-read32 ea) 32) (host-mem-read32 (ldb (byte 32 0) (+ ea 4)))))
(defhost host-mem-read128 ((ea (unsigned-byte 32))) (unsigned-byte 128)
  (logior (ash (host-mem-read64 ea) 64) (host-mem-read64 (ldb (byte 32 0) (+ ea 8)))))

(defhost host-mem-write16 ((ea (unsigned-byte 32)) (value (unsigned-byte 16))) nil
  (host-mem-write8 ea (ldb (byte 8 8) value))
  (host-mem-write8 (ldb (byte 32 0) (+ ea 1)) (ldb (byte 8 0) value)))
(defhost host-mem-write32 ((ea (unsigned-byte 32)) (value (unsigned-byte 32))) nil
  (host-mem-write16 ea (ldb (byte 16 16) value))
  (host-mem-write16 (ldb (byte 32 0) (+ ea 2)) (ldb (byte 16 0) value)))
(defhost host-mem-write64 ((ea (unsigned-byte 32)) (value (unsigned-byte 64))) nil
  (host-mem-write32 ea (ldb (byte 32 32) value))
  (host-mem-write32 (ldb (byte 32 0) (+ ea 4)) (ldb (byte 32 0) value)))
(defhost host-mem-write128 ((ea (unsigned-byte 32)) (value (unsigned-byte 128))) nil
  (host-mem-write64 ea (ldb (byte 64 64) value))
  (host-mem-write64 (ldb (byte 32 0) (+ ea 8)) (ldb (byte 64 0) value)))

;; (mem-read n ea) / (mem-write n ea value): n-bit big-endian access, n one
;; of 8 16 32 64 128; ea is taken modulo 2^32
(defmacro mem-read (n ea)
  `(,(ecase n (8 'host-mem-read8) (16 'host-mem-read16) (32 'host-mem-read32)
              (64 'host-mem-read64) (128 'host-mem-read128))
    (ldb (byte 32 0) ,ea)))

(defmacro mem-write (n ea value)
  `(,(ecase n (8 'host-mem-write8) (16 'host-mem-write16) (32 'host-mem-write32)
              (64 'host-mem-write64) (128 'host-mem-write128))
    (ldb (byte 32 0) ,ea) (ldb (byte ,n 0) ,value)))

;; a 64-bit FNV-1a hash of BYTES of guest memory at EA: what a cache of
;; data derived from guest memory (textures) compares to see a change
(defhost host-mem-hash ((ea (unsigned-byte 32)) (bytes (unsigned-byte 32))) (unsigned-byte 64)
  (let ((h #xCBF29CE484222325))
    (dotimes (i bytes h)
      (setq h (ldb (byte 64 0) (* (logxor h (host-mem-read8 (ldb (byte 32 0) (+ ea i)))) #x100000001B3))))))
