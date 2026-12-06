;;;; npdm.lisp - the program's metadata, main.npdm.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An NPDM (Switchbrew "NPDM"): "META", the flags at 0x0C (bit 0: 64-bit
;;;; instructions; bits 1-3: the address space type, 3 for 39 bits), the main
;;;; thread's priority at 0x0E and core at 0x0F, the system resource size at
;;;; 0x14 ([SCARLETNX] src/nx/runtime/main.c), its stack size at 0x1C, the
;;;; name at 0x20 (16 bytes), the ACI's offset and size at 0x70 and 0x74; the
;;;; ACI, "ACI0", has the program id at 0x10; the ACID's offset and size at
;;;; 0x78 and 0x7C. A program without one gets the
;;;; defaults of params.lisp (ScarletNX's default_npdm, after Eden's
;;;; program_metadata.cpp, GetDefault). The FAC, the SAC and the kernel
;;;; capabilities are not read yet: the HLE kernel will need the last.
;;;;
;;;; The ACID tells the machine (params.lisp, +ACID-MAGIC+): its magic at
;;;; this build's offset is this machine's program; at the other machine's
;;;; (+ACID-MAGIC-OTHER+) it is refused by name, once, FMT-E-UNSUPPORTED;
;;;; at neither, the NPDM is malformed. An NPDM with no ACID (a size of 0)
;;;; tells no machine, and is read as this one's.

(in-package :sys.horizon)

(declaim (type u8 *npdm-is64* *npdm-aspace* *npdm-prio* *npdm-core*)
         (type u32 *npdm-stack* *npdm-name* *npdm-sysres*) (type u64 *npdm-title*))
(defparameter *npdm-is64* 1)
(defparameter *npdm-aspace* 3)
(defparameter *npdm-prio* 44)
(defparameter *npdm-core* 0)
(defparameter *npdm-stack* +stack-size-default+)
(defparameter *npdm-title* 0)
(defparameter *npdm-name* 0)    ; the staged NPDM's name field (16 bytes), or 0
(defparameter *npdm-sysres* 0)  ; the system resource size: GetInfo 16, and what 21 and 22 leave out

(defun npdm-default ()
  (setq *npdm-is64* 1 *npdm-aspace* 3 *npdm-prio* 44 *npdm-core* 0 *npdm-stack* +stack-size-default+
        *npdm-title* 0 *npdm-name* 0 *npdm-sysres* 0))

(defmacro say-acid-other ()
  `(say 0 "npdm: refused: the NPDM is " ,*acid-other*))

(defun npdm-acid-at (f acid acid-size at)
  "whether the ACID of ACID-SIZE bytes at F + ACID has its magic at AT"
  (declare (type u32 f acid acid-size at))
  (and (>= acid-size (+ at 4)) (bytes= (+ f acid at) "ACID")))

(defun npdm-acid-check (f size)
  "the ACID of the NPDM of SIZE bytes staged at F: this machine's, or none ->
   FMT-OK; the other machine's -> FMT-E-UNSUPPORTED (said); else FMT-E-FORMAT"
  (declare (type u32 f size))
  (let ((acid (f32 f #x78)) (acid-size (f32 f #x7C)))
    (cond ((= acid-size 0) fmt-ok)
          ((or (> acid size) (> acid-size (- size acid))) fmt-e-format)
          ((npdm-acid-at f acid acid-size +acid-magic+) fmt-ok)
          ((npdm-acid-at f acid acid-size +acid-magic-other+) (say-acid-other) fmt-e-unsupported)
          (t fmt-e-format))))

(defun npdm-read (f size)
  "read the NPDM of SIZE bytes staged at F -> FMT-OK, or FMT-E-FORMAT"
  (declare (type u32 f size))
  (npdm-default)
  (if (or (< size #x80) (not (bytes= f "META")))
      fmt-e-format
      (let ((aci (f32 f #x70)) (aci-size (f32 f #x74)))
        (if (or (> (+ aci aci-size) size) (< aci-size #x18) (not (bytes= (+ f aci) "ACI0")))
            fmt-e-format
            (let ((flags (mem-read 8 (+ f #x0C))))
              (setq *npdm-is64* (logand flags 1)
                    *npdm-aspace* (logand (ash flags -1) 7)
                    *npdm-prio* (mem-read 8 (+ f #x0E))
                    *npdm-core* (mem-read 8 (+ f #x0F))
                    *npdm-sysres* (f32 f #x14)
                    *npdm-stack* (f32 f #x1C)
                    *npdm-name* (+ f #x20)
                    *npdm-title* (logior (f32 f (+ aci #x10)) (ash (f32 f (+ aci #x14)) 32)))
              (npdm-acid-check f size))))))
