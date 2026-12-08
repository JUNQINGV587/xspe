;;;; main.lisp - the C bitcode as a program: load one program xcc made, run it, end with its exit status.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The C bitcode's part of the emulator binary of XSPE_MACHINE=cbc: kit
;;;; [options] IMAGE [-- ARGS]; the command line's shared options and the run
;;;; loop are the run interface's (src/run/machine.lisp). IMAGE is xcc --exe's
;;;; file (tools/xcc/main.c): fourteen 64-bit little-endian words (the magic
;;;; CBCEXE04, the base, the entry, the number of words, the flags, the TLS
;;;; block's size, the address and size of its initial values, the bytes after
;;;; the words that start as zeros, the host table's address and count, the
;;;; code words, the symbol table's place in the file and count), then the
;;;; words, read through the resolute's host files to the base, then the symbol
;;;; table, which the machine does not read; the zeroed bytes after the words
;;;; are guest memory that nothing wrote. The flags must be 0
;;;; (bit 0, the native memory mode, is an ahead-of-time image's); the one
;;;; thread's TLS block is from the stack's top to 1 GiB, r252 its address
;;;; (the thread pointer, src/isa/cbc/state.lisp). The program starts at
;;;; its entry (__xcc_start, tools/xcc/libc/start.c) with r255, the stack
;;;; pointer of xcc's convention, below 1 GiB, where the pages the sys call
;;;; map gives begin (src/isa/cbc/sys.lisp), and r254 at a halt, for an entry
;;;; that returns. Its argument 0 is IMAGE and the rest those after --. It
;;;; ends when it calls exit (sys 0) or halts (both :breakpoint), the status
;;;; in r0: the kit's exit status is the program's. Any other exception stops
;;;; the run as a fault, said with the pc. The machine has no display: it runs as with
;;;; --no-gpu. A "frame" is a slice of +SLICE+ instructions, for the
;;;; watchdog and --frames.

(defpackage :sys.cbc.main
  (:use :cl :core :lib :isa.cbc :run))

(in-package :sys.cbc.main)

(declaim (type u32 *opt-args*))
(defparameter *opt-args* arg-none)

(define-machine-options "IMAGE: a program tools/xcc made (xcc --exe), its argument 0"
  (:rest "--" *opt-args* "ARGS" "the program's arguments 1 and on"))

(defconstant +stage+ #x1000)              ; IMAGE's path, then its header, below any base xcc gives
(defconstant +stage-room+ #xF000)
(defconstant +stop+ #x8000)               ; a halt, for an entry that returns
(defconstant +stack+ #x3FF00000)          ; the stack's top: below the pages map gives (1 GiB and up)
(defconstant +tls+ #x3FF00000)            ; the one thread's TLS block, from the stack's top to 1 GiB
(defconstant +tls-room+ #x100000)
(defconstant +magic+ #x3430455845434243)  ; "CBCEXE04"
(defconstant +magic-v2+ #x3230455845434243) ; "CBCEXE02", refused: no image keeps it
(defconstant +magic-v3+ #x3330455845434243) ; "CBCEXE03", refused too
(defconstant +magic-old+ #x3130455845434243) ; "CBCEXE01", refused: no image keeps it
(defconstant +head+ 112)                  ; the header's fourteen words
(defconstant +slice+ 1000000)

(defvar *cpu* (make-cbc))
(declaim (type cbc *cpu*) (type u64 *cbc-insns* *cbc-slices*))
(defparameter *cbc-insns* 0)
(defparameter *cbc-slices* 0)

(define-state :packages (:sys.cbc.main))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *opt-no-gpu* 1))

;; the virtual clock: 1000 instructions a microsecond (a nominal rate: the bitcode has no timing)
(define-machine-counters :frames *cbc-slices* :insns *cbc-insns* :clock (floor *cbc-insns* 1000)
                         :loaded ((apply-options)))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address))

(defun say-image (what)
  (declare (type string what))
  (host-write-string "cbc: IMAGE ")
  (host-write-string what)
  (host-newline))

(defun say-header-word (what v)
  (declare (type string what) (type u64 v))
  (host-write-string what)
  (host-write-hex v 8))

(defun load-image ()
  "IMAGE's words to its base, its TLS block for the one thread, the state at its entry -> a fmt- status"
  (let ((n (host-arg *opt-image* +stage+ +stage-room+)))
    (if (or (<= n 0) (>= n +stage-room+))
        fmt-e-io
        (let ((h (host-file-open +stage+ (wrap 32 n))))
          (if (< h 0)
              fmt-e-io
              (let ((size (host-file-size h)))
                (if (or (< size +head+) (/= (host-file-read h 0 +stage+ +head+) +head+))
                    (progn (host-file-close h) (say-image "is shorter than xcc --exe's header of fourteen words")
                           fmt-e-format)
                    (let* ((magic (cbc-load 64 +stage+)) (base (cbc-load 64 (+ +stage+ 8)))
                           (entry (cbc-load 64 (+ +stage+ 16))) (words (cbc-load 64 (+ +stage+ 24)))
                           (flags (cbc-load 64 (+ +stage+ 32))) (tls-size (cbc-load 64 (+ +stage+ 40)))
                           (tls-init (cbc-load 64 (+ +stage+ 48))) (tls-init-size (cbc-load 64 (+ +stage+ 56)))
                           (bss (cbc-load 64 (+ +stage+ 64))) (nhosts (cbc-load 64 (+ +stage+ 80)))
                           (symoff (cbc-load 64 (+ +stage+ 96)))
                           (top (+ base (* 8 words))))
                      (cond ((= magic +magic-old+)
                             (host-file-close h)
                             (say-image "has CBCEXE01, an old header: rebuild it with this xcc")
                             fmt-e-format)
                            ((= magic +magic-v2+)
                             (host-file-close h)
                             (say-image "has CBCEXE02, an old header: rebuild it with this xcc")
                             fmt-e-format)
                            ((= magic +magic-v3+)
                             (host-file-close h)
                             (say-image "has CBCEXE03, an old header: rebuild it with this xcc")
                             fmt-e-format)
                            ((/= magic +magic+)
                             (host-file-close h)
                             (say 0 "cbc: IMAGE starts with " (hex magic 16) ", not xcc --exe's magic " (hex +magic+ 16))
                             fmt-e-format)
                            ((/= nhosts 0)
                             (host-file-close h)
                             (say 0 "cbc: IMAGE calls " (udec nhosts) " host functions: this machine calls none (an"
                                  " ahead-of-time object does)")
                             fmt-e-format)
                            ((/= flags 0)
                             (host-file-close h)
                             (say 0 "cbc: IMAGE's flags are " (hex flags 4) ": this machine runs an image in the bitcode's"
                                  " own memory (flags 0), and bit 0 is the native memory mode of an ahead-of-time image")
                             fmt-e-format)
                            ((or (/= symoff (+ +head+ (* 8 words))) (< size symoff))
                             (host-file-close h)
                             (say 0 "cbc: IMAGE has " (udec size) " bytes, and its header says " (udec words)
                                  " words after it, then its symbols at " (udec symoff) ": "
                                  (udec (+ +head+ (* 8 words))) " is where they start")
                             fmt-e-format)
                            ((or (< base #x10000) (> (+ top bss) +stack+) (< entry base) (>= entry top))
                             (host-file-close h)
                             (say 0 "cbc: IMAGE's words at " (hex base 8) " to " (hex top 8) " and " (udec bss)
                                  " zeroed bytes after them"
                                  " and its entry " (hex entry 8) " are not within " (hex #x10000 8) " to "
                                  (hex +stack+ 8))
                             fmt-e-space)
                            ((or (> tls-size +tls-room+) (> tls-init-size tls-size)
                                 (and (> tls-init-size 0) (or (< tls-init base) (> (+ tls-init tls-init-size) top))))
                             (host-file-close h)
                             (say-header-word "cbc: IMAGE's TLS block of " tls-size)
                             (say-header-word " bytes, its initial values at " tls-init)
                             (say-header-word ", " tls-init-size)
                             (say 0 " bytes, do not fit: the block takes at most " (hex +tls-room+ 8)
                                  " bytes, its values within the image")
                             fmt-e-space)
                            ((/= (host-file-read h +head+ (wrap 32 base) (wrap 32 (* 8 words))) (* 8 words))
                             (host-file-close h)
                             fmt-e-io)
                            (t
                             (host-file-close h)
                             (let ((cpu *cpu*))
                               (dotimes (i tls-size)
                                 (cbc-store 8 (+ +tls+ i) (if (< i tls-init-size) (cbc-load 8 (+ tls-init i)) 0)))
                               (cbc-store 64 +stop+ (ash #x3F 56))
                               (setf (aref (cbc-r cpu) +reg-lr+) +stop+
                                     (aref (cbc-r cpu) +reg-sp+) +stack+
                                     (aref (cbc-r cpu) +reg-tp+) +tls+
                                     (cbc-exc cpu) +exc-none+
                                     (cbc-pc cpu) entry))
                             fmt-ok))))))))))

(defun machine-boot ()
  (apply-options)
  (setq *cbc-arg-name* *opt-image*
        *cbc-arg-rest* *opt-args*)
  (load-image))

;; a slice of N instructions: recompiled (src/rec/cbcx86.lisp, which interprets under --interp), or
;; interpreted in a build without the recompiler (XSPE_MACHINE_INTERP)
(defmacro cpu-slice (cpu n)
  (let ((run (and (find-package :rec) (find-symbol "REC-RUN" :rec))))
    (if run `(,run ,cpu #xFFFFFFFFFFFFFFFF ,n) `(cbc-run ,cpu ,n))))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (let* ((cpu *cpu*) (k (cpu-slice cpu +slice+)))
    (setq *cbc-insns* (+ *cbc-insns* k) *cbc-slices* (+ *cbc-slices* 1))
    (cond ((= (cbc-exc cpu) +exc-none+) +run-go+)
          ;; exit (sys 0), halt, or the entry's return to the halt at +STOP+: the program is done
          ((= (cbc-exc cpu) +exc-halt+) +run-exit+)
          (t
           (if (= (cbc-exc cpu) +exc-illegal+)
               (say 0 "cbc: exception " (udec (cbc-exc cpu)) " (an illegal word) at pc " (hex (cbc-pc cpu) 8))
               (say 0 "cbc: exception " (udec (cbc-exc cpu)) " (a division by zero) at pc " (hex (cbc-pc cpu) 8)))
           +run-fault+))))

(defun machine-exit-status ()
  "the status the program gave exit, as a process's: its low 8 bits"
  (logand (aref (cbc-r *cpu*) 0) #xFF))

(defun machine-state-check (r)
  (declare (type (signed-byte 32) r))
  (if (= r 0)
      (progn
        (say 0 "cbc: no state loads: a program's state is also the host files it opened and the pages the"
             " resolute mapped, which no state holds")
        -4)
      r))

(defun machine-status ()
  (say 0 "ok frame " (udec *cbc-slices*) " insns " (udec *cbc-insns*) " pc " (hex (cbc-pc *cpu*) 8)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 1 "run: instructions " (udec *cbc-insns*)))

(define-machine-entry)
