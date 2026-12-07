;;;; elflow.lisp - the code object writer (src/isa/rdna/elf.lisp) lowered to C (lower_rdna_elf): each file's size and hash, and what it refuses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; RDNA-CO-WRITE, as a kit runs it, on kernels of pseudo-random dwords
;;;; under two names (MessagePack's short string and its str 8) and the
;;;; processors the HSA agent can name: for each, the file's byte count and
;;;; an FNV-1a hash of its bytes; then the values it refuses, each with its
;;;; reason. Evaluated, (MAIN) prints the same: the lowered C and the
;;;; evaluated writer, which rdna_elf and rdna_elf_llvm read back, write the
;;;; same files.

(in-package :isa.rdna)

(defvar *elow-co* (make-rdna-co))
(defvar *elow-dwords* (make-array 16384 :element-type '(unsigned-byte 32) :initial-element 0))
(defvar *elow-seed* 20261207)
(declaim (type rdna-co *elow-co*) (type (simple-array (unsigned-byte 32) (16384)) *elow-dwords*)
         (type (unsigned-byte 31) *elow-seed*))

(defun elow-rnd ()
  "32 pseudo-random bits from two steps of the generator"
  (let ((r 0))
    (declare (type (unsigned-byte 32) r))
    (dotimes (i 2)
      (setq *elow-seed* (wrap 31 (+ (* *elow-seed* 1103515245) 12345))
            r (wrap 32 (logior (ash r 16) (ldb (byte 16 15) *elow-seed*)))))
    r))

(defun elow-one (n gfx args vgprs sgprs workgroup)
  "a kernel of N random dwords written for the processor GFX: its byte count, why, and its bytes' hash"
  (declare (type u32 n gfx args vgprs sgprs workgroup))
  (let ((co *elow-co*) (h #xCBF29CE484222325))
    (declare (type (unsigned-byte 64) h))
    (dotimes (i (min n 16384)) (setf (aref *elow-dwords* i) (elow-rnd)))
    (let ((m (rdna-co-write co *elow-dwords* n (rdna-elf-mach-of gfx) args vgprs sgprs workgroup)))
      (declare (type u32 m))
      (dotimes (i m) (setq h (wrap 64 (* (logxor h (aref (rdna-co-bytes co) i)) #x100000001B3))))
      (host-write-string "gfx")
      (host-write-hex gfx 4)
      (host-write-string " name ")
      (host-write-dec (rdna-co-name-length co))
      (host-write-string " dwords ")
      (host-write-dec n)
      (host-write-string " args ")
      (host-write-dec args)
      (host-write-string " vgprs ")
      (host-write-dec vgprs)
      (host-write-string " sgprs ")
      (host-write-dec sgprs)
      (host-write-string " workgroup ")
      (host-write-dec workgroup)
      (host-write-string ": ")
      (host-write-dec m)
      (host-write-string " bytes why ")
      (host-write-dec (rdna-co-why co))
      (host-write-string " hash ")
      (host-write-hex h 16)
      (host-newline))))

(define-entry main "main" ()
  (rdna-co-set-name *elow-co* "xspe_main")
  (elow-one 2 #x1030 3 6 13 64)
  (elow-one 583 #x1031 3 131 25 64)
  (elow-one 4000 #x1036 15 256 106 1024)
  (elow-one 16384 #x1032 1 1 1 256)
  (rdna-co-set-name *elow-co* "a_kernel_named_past_the_thirty_one_bytes_of_a_short_string")
  (elow-one 77 #x1034 7 9 40 128)
  ;; refused: a processor with no machine flag (mach 0), no VGPR, 107 SGPRs, no argument, a workgroup of
  ;; 1025, no dword, a kernel past the writer's dwords
  (elow-one 2 #x1100 3 6 13 64)
  (elow-one 2 #x1031 3 0 13 64)
  (elow-one 2 #x1031 3 6 107 64)
  (elow-one 2 #x1031 0 6 13 64)
  (elow-one 2 #x1031 3 6 13 1025)
  (elow-one 0 #x1031 3 6 13 64)
  (elow-one 16385 #x1031 3 6 13 64))
