;; The shader program header (src/isa/maxwell/sph.lisp, gen/sph.lisp): our own headers, built by hand from the
;; fields' bits (no header of a game). Each line prints a field by name or what the maps say of an attribute word,
;; and the value the bits give, worked out in the comments. The same words in Mesa's form (nvc0_program.c,
;; [MESANVC0]) are the checks: hdr[0] = 0x20061 | (1 << 10) for a vertex program, 0x20062 | (5 << 10) for a pixel
;; program; the vertex id an input at hdr[10] bit 31; a pixel program's position w at hdr[5] bit 31, its first
;; target's components hdr[18] bits 0-3, the depth hdr[19] bit 1.
(in-package :isa.maxwell)

(defvar *fails* 0)

(defun want (what got expected)
  (format t "~40A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun sph (&rest pairs)
  "a header: word i is the value after i in PAIRS, the others 0"
  (let ((w (make-array 20 :element-type '(unsigned-byte 32) :initial-element 0)))
    (loop for (i v) on pairs by #'cddr do (setf (aref w i) v))
    w))

;; a vertex program: version 3, SASS version 1; 256 bytes of local memory (word 1); reads generic 0's four words
;; (bits 192-195: word 6 bits 0-3) and the vertex id (bit 351: word 10 bit 31); writes the position (bits 428-431:
;; word 13 bits 12-15) and generic 1 (bits 436-439: word 13 bits 20-23)
(defparameter *vs* (sph 0 (logior #x20061 (ash 1 10)) 1 #x100 6 #xF 10 #x80000000 13 #x00F0F000))
(want "vs sph-type" (mxs :vtg *vs* sph-type) +sph-type-vtg+)
(want "vs shader-type (vertex 1)" (mxs :vtg *vs* shader-type) (mxsv :vtg shader-type vertex))
(want "vs version" (mxs :vtg *vs* version) 3)
(want "vs sass-version" (mxs :vtg *vs* sass-version) 1)
(want "vs local memory low" (mxs :vtg *vs* shader-local-memory-low-size) #x100)
(want "vs generic-imap-x(0)" (mxs :vtg *vs* generic-imap-x 0) 1)
(want "vs generic-imap-x(1)" (mxs :vtg *vs* generic-imap-x 1) 0)
(want "vs imap-vertex-id" (mxs :vtg *vs* imap-vertex-id) 1)
(want "vs omap-position-w" (mxs :vtg *vs* omap-position-w) 1)
(want "vs generic-omap-z(1)" (mxs :vtg *vs* generic-omap-z 1) 1)
;; by address: a[0x80]-a[0x8c] read, a[0x90] not, a[0x2fc] (the vertex) read; a[0x70]-a[0x7c] and a[0x90]-a[0x9c]
;; written, a[0x80] not
(want "vs input a[0x80]" (mx-sph-input *vs* #x80) 1)
(want "vs input a[0x8c]" (mx-sph-input *vs* #x8c) 1)
(want "vs input a[0x90]" (mx-sph-input *vs* #x90) 0)
(want "vs input a[0x2fc]" (mx-sph-input *vs* #x2fc) 1)
(want "vs output a[0x70]" (mx-sph-output *vs* #x70) 1)
(want "vs output a[0x7c]" (mx-sph-output *vs* #x7c) 1)
(want "vs output a[0x80]" (mx-sph-output *vs* #x80) 0)
(want "vs output a[0x90]" (mx-sph-output *vs* #x90) 1)
(want "vs output a[0x9c]" (mx-sph-output *vs* #x9c) 1)
(want "vs output a[0x400]" (mx-sph-output *vs* #x400) 0)

;; a pixel program that kills pixels (bit 15): reads the position's w (bit 191: word 5 bit 31), generic 0's four
;; words in perspective (2 at bits 192-199: word 6 #xAA), generic 1's x as a constant (1 at bits 200-201: word 6 bit
;; 8), the first clip distance (bit 464: word 14 bit 16); writes target 0's components (bits 576-579: word 18 bits
;; 0-3) and the depth (bit 609: word 19 bit 1)
(defparameter *ps* (sph 0 (logior #x20062 (ash 5 10) #x8000) 5 #x80000000 6 #x1AA 14 #x10000 18 #xF 19 2))
(want "ps sph-type" (mxs :ps *ps* sph-type) +sph-type-ps+)
(want "ps shader-type (pixel 5)" (mxs :ps *ps* shader-type) (mxsv :ps shader-type pixel))
(want "ps kills-pixels" (mxs :ps *ps* kills-pixels) 1)
(want "ps generic-imap-w(0) (perspective 2)" (mxs :ps *ps* generic-imap-w 0) (mxsv :ps generic-imap-w perspective))
(want "ps generic-imap-x(1) (constant 1)" (mxs :ps *ps* generic-imap-x 1) (mxsv :ps generic-imap-x constant))
(want "ps omap-alpha(0)" (mxs :ps *ps* omap-alpha 0) 1)
(want "ps omap-red(1)" (mxs :ps *ps* omap-red 1) 0)
(want "ps omap-depth" (mxs :ps *ps* omap-depth) 1)
(want "ps omap-sample-mask" (mxs :ps *ps* omap-sample-mask) 0)
;; by address: a[0x7c] (w) 1; a[0x80] and a[0x8c] perspective 2; a[0x90] constant 1, a[0x94] unused 0; a[0x2c0]
;; (clip 0) 1; a[0x300] (texture 0's s) unused 0
(want "ps input a[0x7c]" (mx-sph-input *ps* #x7c) 1)
(want "ps input a[0x80]" (mx-sph-input *ps* #x80) 2)
(want "ps input a[0x8c]" (mx-sph-input *ps* #x8c) 2)
(want "ps input a[0x90]" (mx-sph-input *ps* #x90) 1)
(want "ps input a[0x94]" (mx-sph-input *ps* #x94) 0)
(want "ps input a[0x2c0]" (mx-sph-input *ps* #x2c0) 1)
(want "ps input a[0x300]" (mx-sph-input *ps* #x300) 0)
(want "ps output a[0x70] (none)" (mx-sph-output *ps* #x70) 0)

;; a dual vertex program: VertexA reads generic 0 and writes generic 2 (bits 440-443: word 13 bits 24-27), with
;; 512 bytes of local memory; VertexB is *VS*. The header: *VS*'s fields (local memory #x100), the maps' union
;; (word 13 #x0FF0F000)
(defparameter *va* (sph 0 (logior #x20061 (ash 1 10)) 1 #x200 6 #xF 13 #x0F000000))
(defparameter *dual* (mx-sph-dual *va* *vs* (sph)))
(want "dual local memory low (B's)" (mxs :vtg *dual* shader-local-memory-low-size) #x100)
(want "dual word 13" (aref *dual* 13) #x0FF0F000)
(want "dual output a[0xa0] (A's generic 2)" (mx-sph-output *dual* #xa0) 1)
(want "dual output a[0x90] (B's generic 1)" (mx-sph-output *dual* #x90) 1)
(want "dual input a[0x2fc] (B's vertex id)" (mx-sph-input *dual* #x2fc) 1)

(format t "~:[FAIL~;PASS~]~%" (= *fails* 0))
