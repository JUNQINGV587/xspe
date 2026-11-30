;;;; hosts.lisp - the host interfaces of an emulator binary: arguments, settings, real time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A binary reads its command line byte by byte (the options are compared
;;;; with literals by macros, cli.lisp), hands the options that are platform
;;;; settings to the platform (a resolute reads them as environment
;;;; variables: unix's <PREFIX>_<NAME>, KIT_PRESENT_DUMP say), and paces the
;;;; machine's virtual clock to the host's real one (pace.lisp).
;;;;
;;;; The references keep everything in memory: *REF-HOST-ARGS* (src/lib) is
;;;; the command line, the clock is simulated and sleeping advances it.

(in-package :run)

(defvar *ref-host-settings* (make-hash-table :test 'equal) "Reference only: setting name -> string")
(defvar *ref-exit-status* 0 "Reference only: the status the binary exits with")
(defvar *ref-real-usec* 0 "Reference only: the simulated real clock")

;; byte K of command-line argument I (0 = the first after the program name)
;; -> 0..255, -1 past its end, -2 when there is no argument I
(defhost host-arg-byte ((i u32) (k u32)) s32
  (let ((a (nth i lib:*ref-host-args*)))
    (cond ((null a) -2)
          ((>= k (length a)) -1)
          (t (char-code (char a k))))))

;; the platform setting NAME (unix: the environment variable <PREFIX>_NAME)
;; becomes command-line argument I -> 0, or -1 when there is no argument I
(defhost host-arg-setting ((name string) (i u32)) s32
  (let ((a (nth i lib:*ref-host-args*)))
    (if (null a)
        -1
        (progn (setf (gethash name *ref-host-settings*) a) 0))))

;; monotonic real time: microseconds since the first call
(defhost host-real-usec () u64
  *ref-real-usec*)

;; sleep about US microseconds of real time
(defhost host-sleep-usec ((us u64)) nil
  (setq *ref-real-usec* (+ *ref-real-usec* us))
  nil)

;; the status the binary exits with once the entry returns
(defhost host-exit-status ((status s32)) nil
  (setq *ref-exit-status* status)
  nil)

;; write the character of code C to the console
(defhost host-write-char ((c u32)) nil
  (write-char (code-char c))
  nil)
