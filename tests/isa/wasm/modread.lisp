;;;; modread.lisp - the module reader (src/lib/wasmmod.lisp) on module b (wmods.lisp) and on broken copies of it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The reader runs on b's bytes in guest memory and prints the index: the version, each section's count, the
;;;; imports (module, name, kind and description), the global's initializer, the export and the code's size. Then
;;;; the failures: a short module, a wrong magic and a section out of order (a's, its memory section a second
;;;; function section) are FMT-E-FORMAT (-2), the version 2
;;;; FMT-E-UNSUPPORTED (-7), no room for the tables FMT-E-SPACE (-6).

(in-package :sys.wasm)

(defconstant +m+ #x100000)
(defconstant +ix+ #x200000)

(defun mr-word (k) (declare (type u32 k)) (mem-read 32 (+ +ix+ k)))

(defun mr-show ()
  (host-write-string "version ") (host-write-dec (mr-word wmod-ix-version))
  (host-write-string " types ") (host-write-dec (mr-word wmod-ix-ntypes))
  (host-write-string " imports ") (host-write-dec (mr-word wmod-ix-nimports))
  (host-write-string " (functions ") (host-write-dec (mr-word wmod-ix-ifuncs))
  (host-write-string " memories ") (host-write-dec (mr-word wmod-ix-imems))
  (host-write-string " globals ") (host-write-dec (mr-word wmod-ix-iglobals))
  (host-write-string ") functions ") (host-write-dec (mr-word wmod-ix-nfuncs))
  (host-write-string " globals ") (host-write-dec (mr-word wmod-ix-nglobals))
  (host-write-string " exports ") (host-write-dec (mr-word wmod-ix-nexports))
  (host-write-string " code ") (host-write-dec (mr-word wmod-ix-ncode))
  (host-newline)
  (dotimes (k (mr-word wmod-ix-nimports))
    (let ((e (+ (mr-word wmod-ix-imports) (* k wmod-import-size))))
      (declare (type u32 e))
      (host-write-string " import ")
      (host-write-bytes (+ +m+ (mem-read 32 (+ e wmod-i-module))) (mem-read 32 (+ e wmod-i-module-len)))
      (host-write-string " ")
      (host-write-bytes (+ +m+ (mem-read 32 (+ e wmod-i-name))) (mem-read 32 (+ e wmod-i-name-len)))
      (host-write-string " kind ") (host-write-dec (mem-read 32 (+ e wmod-i-kind)))
      (host-write-string " ") (host-write-hex (mem-read 32 (+ e wmod-i-d0)) 2)
      (host-write-string " ") (host-write-hex (mem-read 32 (+ e wmod-i-d1)) 8)
      (host-write-string " ") (host-write-hex (mem-read 32 (+ e wmod-i-d2)) 8)
      (host-newline)))
  (let ((g (mr-word wmod-ix-globals)))
    (declare (type u32 g))
    (host-write-string " global type ") (host-write-hex (mem-read 32 g) 2)
    (host-write-string " mut ") (host-write-dec (mem-read 32 (+ g 4)))
    (host-write-string " init")
    (dotimes (k (mem-read 32 (+ g 12)))
      (host-write-string " ") (host-write-hex (mem-read 8 (+ +m+ (mem-read 32 (+ g 8)) k)) 2))
    (host-newline))
  (let ((e (mr-word wmod-ix-exports)))
    (declare (type u32 e))
    (host-write-string " export ") (host-write-bytes (+ +m+ (mem-read 32 e)) (mem-read 32 (+ e 4)))
    (host-write-string " kind ") (host-write-dec (mem-read 32 (+ e 8)))
    (host-write-string " index ") (host-write-dec (mem-read 32 (+ e 12)))
    (host-newline))
  (host-write-string " code size ") (host-write-dec (mem-read 32 (+ (mr-word wmod-ix-code) 4)))
  (host-newline)
  nil)

(defun mr-try (what size room)
  (declare (type u32 size room))
  (host-write-string what)
  (host-write-dec (wasm-mod-parse +m+ size +ix+ room))
  (host-newline)
  nil)

(defun main ()
  (put-table +m+ *wm-b* 0 +wm-b-size+)
  (mr-try "parse: " +wm-b-size+ #x1000)
  (mr-show)
  (mr-try "short: " (- +wm-b-size+ 1) #x1000)
  (mr-try "no room: " +wm-b-size+ 120)
  (mem-write 8 (+ +m+ 4) 2)
  (mr-try "version 2: " +wm-b-size+ #x1000)
  (mem-write 8 (+ +m+ 4) 1)
  (mem-write 8 +m+ 1)
  (mr-try "magic: " +wm-b-size+ #x1000)
  (mem-write 8 +m+ 0)
  ;; a's sections: its memory section (at byte 20, after the header and the type and function sections) made a
  ;; second function section, out of order before its content is read
  (put-table +m+ *wm-a* 0 +wm-a-size+)
  (mr-try "a: " +wm-a-size+ #x1000)
  (mem-write 8 (+ +m+ 20) 3)
  (mr-try "out of order: " +wm-a-size+ #x1000)
  0)
