;;;; main.lisp - WebAssembly as a program: a WASI command module run from the command line.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine of XSPE_MACHINE=wasm: kit [options] MODULE [-- ARGS...]. MODULE is a binary module ([WASM3] 5)
;;;; whose imports are the WASI preview 1 functions wasi.lisp gives. It is read into guest memory, the host's WASI
;;;; module instantiated and registered, then MODULE instantiated (link.lisp: its imports by name and type, its
;;;; segments written); a failure there says which import or segment and why. Then its start function runs, if it
;;;; has one, and then its export _start (a WASI command), or with --invoke NAME its export NAME, which takes no
;;;; parameters (its results are said). Each runs in slices of +SLICE+ instructions (run.lisp: WASM-CALL-BEGIN,
;;;; WASM-CALL-RESUME), a slice a "frame" for the watchdog and --frames.
;;;;
;;;; args_get gives MODULE's path as the first argument, then ARGS. fd_write's fd 1 is the console, fd 2 its error
;;;; text. The exit status is proc_exit's code, or 0 when the call returns. A trap stops the run as a fault, said
;;;; with its kind. No display: it runs as with --no-gpu. No state: its store is not in one yet.

(defpackage :sys.wasm.main
  (:use :cl :core :lib :isa.wasm :sys.wasm :run))

(in-package :sys.wasm.main)

(declaim (type u32 *opt-more* *opt-invoke*))
(defparameter *opt-more* arg-none)
(defparameter *opt-invoke* arg-none)

(define-machine-options "MODULE: a WebAssembly binary module, a WASI command"
  (:path "--invoke" *opt-invoke* "NAME" "call the export NAME (no parameters; its results said) in place of _start")
  (:rest "--" *opt-more* "ARGS" "the module's arguments after its own path (args_get)"))

(defconstant +stage+ #x1000)              ; a path or a name
(defconstant +stage-room+ #xF000)
(defconstant +args+ #x10000)              ; the arguments, a NUL after each
(defconstant +args-room+ #x10000)
(defconstant +wasi+ #x20000)              ; the host's module, its name after it
(defconstant +wasi-ix+ #x30000)
(defconstant +wasi-room+ #x10000)
(defconstant +module+ #x01000000)         ; MODULE's bytes
(defconstant +module-room+ #x0F000000)
(defconstant +index+ #x10000000)          ; its index (src/lib/wasmmod.lisp), below the memories' region
(defconstant +index-room+ #x10000000)
(defconstant +slice+ 1000000)

(declaim (type u32 *inst* *phase* *calling* *exit-code* *module-size*) (type u64 *slices*))
(defparameter *inst* 0 "MODULE's instance")
(defparameter *phase* 0 "the call to begin next: 0 the start function, 1 _start (or --invoke's), 2 none")
(defparameter *calling* 0 "1: a call runs")
(defparameter *exit-code* 0)
(defparameter *module-size* 0)
(defparameter *slices* 0)

(define-state :packages (:sys.wasm.main))

(defun apply-options ()
  (setq *fmt-verbose* (min *opt-log* 3) *opt-no-gpu* 1))

;; the virtual clock: 1000 instructions a microsecond (a nominal rate: the module has no timing of its own)
(define-machine-counters :frames *slices* :insns *wr-ran* :clock (floor *wr-ran* 1000)
                         :loaded ((apply-options)))
(defun machine-peek (address) (declare (type u32 address)) (mem-read 32 address))

;;; ---- loading ---------------------------------------------------------------------------

(defun open-arg (i)
  "host argument I as a file -> its handle, or a negative number"
  (declare (type u32 i))
  (let ((n (host-arg i +stage+ +stage-room+)))
    (if (or (<= n 0) (>= n +stage-room+))
        -1
        (host-file-open +stage+ (wrap 32 n)))))

(defun load-module ()
  "MODULE's bytes at +MODULE+ -> a fmt- status"
  (let ((h (open-arg *opt-image*)))
    (if (< h 0)
        (progn (say 0 "wasm: the module does not open") fmt-e-io)
        (let ((size (host-file-size h)))
          (if (or (< size 0) (> size +module-room+) (/= (host-file-read h 0 +module+ (wrap 32 size)) size))
              (progn (host-file-close h)
                     (say 0 "wasm: the module does not read whole (at most " (udec +module-room+) " bytes)")
                     fmt-e-io)
              (progn (host-file-close h)
                     (setq *module-size* (wrap 32 size))
                     fmt-ok))))))

(defun put-arg (i at)
  "host argument I's bytes at AT, a NUL after them -> the next free byte, or 0 when it does not fit"
  (declare (type u32 i at))
  (let ((room (- (+ +args+ +args-room+) at)))
    (declare (type u32 room))
    (if (< room 2)
        0
        (let ((n (host-arg i at (- room 1))))
          (if (or (< n 0) (>= n (- room 1)))
              0
              (progn (mem-write 8 (+ at n) 0) (wrap 32 (+ at n 1))))))))

(defun load-args ()
  "the arguments args_get gives: MODULE's path, then those after -- -> a fmt- status"
  (let ((at (put-arg *opt-image* +args+)))
    (declare (type u32 at))
    (when (and (/= at 0) (/= *opt-more* arg-none))
      (let ((i *opt-more*))
        (declare (type u32 i))
        (loop
          (when (or (= at 0) (<= (host-arg i +stage+ +stage-room+) 0)) (return))
          (setq at (put-arg i at) i (+ i 1)))))
    (if (= at 0)
        (progn (say 0 "wasm: the arguments take more than " (udec +args-room+) " bytes") fmt-e-space)
        (progn (wasi-set-args +args+ (- at +args+)) fmt-ok))))

(defun say-import (k)
  "import K of MODULE: its module and field names"
  (declare (type u32 k))
  (let ((e (+ (mem-read 32 (+ +index+ wmod-ix-imports)) (* wmod-import-size k))))
    (declare (type u32 e))
    (host-write-string "import ") (host-write-udec k) (host-write-string " (")
    (host-write-bytes (+ +module+ (mem-read 32 (+ e wmod-i-module))) (mem-read 32 (+ e wmod-i-module-len)))
    (host-write-string " ")
    (host-write-bytes (+ +module+ (mem-read 32 (+ e wmod-i-name))) (mem-read 32 (+ e wmod-i-name-len)))
    (host-write-string ")")))

(defun say-link-failure ()
  "why MODULE did not instantiate (link.lisp's *WL-WHY* and *WL-ARG*)"
  (let ((why *wl-why*) (arg *wl-arg*))
    (declare (type u32 why arg))
    (host-console-error 1)
    (host-write-string "wasm: the module does not instantiate: ")
    (case why
      (1 (host-write-string "the module reader refuses it (FMT- code ") (host-write-dec (sext 32 arg))
         (host-write-string ")"))
      (2 (say-import arg)
         (host-write-string " names a module nothing is registered under (only wasi_snapshot_preview1 is)"))
      (3 (say-import arg)
         (host-write-string " is no export of WASI preview 1 here (fd_write, proc_exit, args_sizes_get, args_get, ")
         (host-write-string "clock_time_get)"))
      (4 (say-import arg) (host-write-string " names an export of another kind"))
      (5 (say-import arg) (host-write-string " does not match the export's type"))
      (6 (host-write-string "the store is full (") (host-write-udec arg) (host-write-string ")"))
      (7 (host-write-string "table ") (host-write-udec arg) (host-write-string "'s minimum is past its room"))
      (8 (host-write-string "memory ") (host-write-udec arg) (host-write-string "'s minimum is past its room (")
         (host-write-udec *wl-mem-cap*) (host-write-string " pages)"))
      (9 (host-write-string "element segment ") (host-write-udec arg) (host-write-string " is past its table"))
      (10 (host-write-string "data segment ") (host-write-udec arg) (host-write-string " is past its memory"))
      (t (host-write-string "reason ") (host-write-udec why)))
    (host-newline)
    (host-console-error 0)))

(defun machine-boot ()
  (apply-options)
  (wasm-store-reset)
  (setq *phase* 0 *calling* 0 *exit-code* 0 *inst* 0 *slices* 0 *wr-ran* 0)
  (let ((r (load-module)))
    (when (= r fmt-ok) (setq r (load-args)))
    (when (= r fmt-ok)
      (when (= (wasi-instantiate +wasi+ +wasi-ix+ +wasi-room+) 0)
        (say 0 "wasm: the WASI module does not instantiate: reason " (udec *wl-why*))
        (setq r fmt-e-format)))
    (when (= r fmt-ok)
      (setq *inst* (wasm-instantiate +module+ *module-size* +index+ +index-room+))
      (if (= *inst* 0)
          (progn (say-link-failure) (setq r fmt-e-format))
          (say 1 "wasm: " (udec *module-size*) " bytes, instance " (udec *inst*))))
    r))

;;; ---- running ---------------------------------------------------------------------------

(defmacro put-text (at s)
  "the constant string S's bytes at guest AT -> their count"
  `(progn ,@(loop for c across s for k from 0 collect `(mem-write 8 (+ ,at ,k) ,(char-code c))) ,(length s)))

(defun begin-next ()
  "the next call begun -> +WR-MORE+, or its outcome when it cannot start; +WR-DONE+ with *PHASE* 2 when none is
   left"
  (let ((s +wr-done+))
    (declare (type u32 s))
    (when (= *phase* 0)
      (setq *phase* 1)
      (let ((start (mem-read 32 (+ +index+ wmod-ix-start))))
        (declare (type u32 start))
        (unless (= start 0) (setq s (wasm-call-begin (wasm-func-addr *inst* (- start 1)) 0)))))
    (when (and (= s +wr-done+) (= *phase* 1))
      (setq *phase* 2)
      (let* ((len (if (= *opt-invoke* arg-none)
                      (put-text +stage+ "_start")
                      (max 0 (host-arg *opt-invoke* +stage+ +stage-room+))))
             (i (wasm-export-index *inst* +stage+ (wrap 32 len) 0)))
        (declare (type u32 i))
        (if (= i #xFFFFFFFF)
            (progn (host-console-error 1) (host-write-string "wasm: the module exports no function ")
                   (host-write-bytes +stage+ (wrap 32 len)) (host-newline) (host-console-error 0)
                   (setq s +wr-bad-call+))
            (setq s (wasm-call-begin (wasm-func-addr *inst* i) 0)))))
    (when (= s +wr-more+) (setq *calling* 1))
    s))

(defun say-trap ()
  "the trap that stopped the run: its kind (the ISA's, src/isa/wasm/state.lisp, or run.lisp's) and what it is"
  (when (>= *fmt-verbose* 0)
    (host-console-error 1)
    (host-write-string "wasm: trap ") (host-write-udec *wr-trap*)
    (case *wr-trap*
      (1 (host-write-string " (illegal: an instruction the runner cannot read or does not do)"))
      (2 (host-write-string " (unreachable)")) (3 (host-write-string " (integer divide by zero)"))
      (4 (host-write-string " (integer overflow)")) (5 (host-write-string " (invalid conversion to integer)"))
      (6 (host-write-string " (out of bounds)")) (7 (host-write-string " (unaligned atomic)"))
      (8 (host-write-string " (call stack or value stack exhausted)")) (9 (host-write-string " (null reference)"))
      (10 (host-write-string " (cast failure)")) (11 (host-write-string " (heap full)"))
      (16 (host-write-string " (not done by this machine yet)"))
      (32 (host-write-string " (indirect call type mismatch)")))
    (host-write-string " after ") (host-write-udec *wr-ran*) (host-write-string " instructions")
    (host-newline)
    (host-console-error 0)))

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (let ((s +wr-more+))
    (declare (type u32 s))
    (if (= *calling* 1)
        (setq s (wasm-call-resume +slice+))
        (setq s (begin-next)))
    (setq *slices* (+ *slices* 1))
    (unless (= s +wr-more+) (setq *calling* 0))
    (cond ((= s +wr-more+) +run-go+)
          ((= s +wr-done+)
           (when (and (= *phase* 2) (/= *opt-invoke* arg-none))
             (dotimes (k *wr-nresults*)
               (host-write-string "result ") (host-write-udec k) (host-write-string " ")
               (host-write-udec (aref *wr-results* k)) (host-newline)))
           (if (= *phase* 2) +run-exit+ +run-go+))
          ((= s +wr-exit+) (setq *exit-code* *wr-exit-code*) +run-exit+)
          ((= s +wr-trap+) (say-trap) +run-fault+)
          ((= s +wr-bad-call+) +run-fault+)
          (t (say 0 "wasm: the call ended unexpectedly, outcome " (udec s)) +run-fault+))))

(defun machine-exit-status () (the (signed-byte 32) (sext 32 *exit-code*)))

(defun machine-state-check (r)
  (declare (type (signed-byte 32) r))
  (if (= r 0)
      (progn (say 0 "wasm: no state loads: the store of instances is not in a state yet") -4)
      r))

(defun machine-status ()
  (say 0 "ok frame " (udec *slices*) " insns " (udec *wr-ran*)))

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 1 "run: instructions " (udec *wr-ran*)))

(define-machine-entry)
