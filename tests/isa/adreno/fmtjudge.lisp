;;;; fmtjudge.lisp - the formats read from a6xx_format's names (src/isa/adreno/format.lisp), judged by Mesa's own table.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Mesa's fd6_format_table.c ([MESAFD]) pairs each Gallium format with the a6xx format and swap its vertex
;;;; fetch, textures and colour targets use; u_format.yaml says where each Gallium format's channels lie
;;;; (from bit 0 up) and what they are. tests/isa/adreno/mesafmt.c turns both into the MESA-FMT forms
;;;; below; for each row and each use it has, the format this file's code names (ADRENO-FORMAT's code for
;;;; that format and swap; a vertex fetch's read as floats unless the Gallium format is a pure integer,
;;;; the scaled reading where it is USCALED or SSCALED) must be:
;;;;   plain    every channel Gallium stores at the bits and of the kind of one of our fields, and each
;;;;            of our fields at the bits of a Gallium channel (padding included: R8G8B8X8's X8 is our
;;;;            alpha's place); and, for an RGB format that is not an alpha, luminance or intensity one
;;;;            (fdl6_format_swiz gives those a view swizzle), each of r g b a that Gallium reads from a
;;;;            channel read by ours from the same bits
;;;;   codec    a block of Gallium's width, height and bytes
;;;; A format of the row that format.lisp names as not described is counted with its name. Mesa's own
;;;; exceptions to its table, as fd6_texture_format and fd6_texture_swap make them for linear textures,
;;;; are applied: A1R5G5B5 and A1B5G5R5 sampled as 1_5_5_5 (under WZYX and WXYZ), Y8 as 8_UNORM, X24S8
;;;; under XYZW; the colour targets of A1R5G5B5 and A1B5G5R5 (5_5_5_1, whose layout only tiled memory
;;;; shares with them, the table's comment says) are counted as that exception, not judged; and the
;;;; 32-bit depth with stencil (Z32_FLOAT_S8X24_UINT, X32_S8X24_UINT), which turnip splits into a depth
;;;; and a stencil plane (tu6_plane_count), is counted as planes: each plane's format is a row of its own.
;;;; Our field may also lie inside Gallium's padding (X24S8_UINT read as four bytes).
;;;; fmtjudge-end.lisp prints the counts; every disagreement is printed where it is found.

(in-package :isa.adreno)

(defvar *fj* (list :rows 0 :uses 0 :plain 0 :channels 0 :codec 0 :bad 0 :tiled 0 :planes 0))
(defvar *fj-none* nil "the FMT6 names of uses not described, with their counts")

(defun fj-count (k) (incf (getf *fj* k)))

(defun fj-kind (type bits)
  "u_format.yaml's channel type as a texfmt kind, nil for padding and for what texfmt has no kind of"
  (cond ((string= type "X") nil)
        ((string= type "UN") 'unorm) ((string= type "SN") 'snorm)
        ((string= type "UP") 'uint) ((string= type "SP") 'sint)
        ((string= type "U") 'uscaled) ((string= type "S") 'sscaled)
        ((string= type "F") (if (< bits 16) 'ufloat 'sfloat))
        (t :none)))

(defun fj-pipe-fields (channels)
  "((index lo bits kind) ...) of Gallium's channels, from bit 0 up"
  (let ((lo 0) (out nil))
    (loop for (type bits) in channels for i from 0
          do (push (list i lo bits (fj-kind type bits)) out)
             (incf lo bits))
    (nreverse out)))

(defun fj-our-fields (f)
  "((name lo bits kind) ...) of format F's fields, LO the bit of its block (words little-endian, in order)"
  (let ((base 0) (out nil))
    (dolist (w (tf-words f) (nreverse out))
      (let ((hi (first w)))
        (dolist (fl (rest w))
          (setq hi (- hi (second fl)))
          (push (list (first fl) (+ base hi) (second fl) (third fl)) out))
        (incf base (first w))))))

(defun fj-say (pipe use fmt swap what &rest args)
  (fj-count :bad)
  (format t "disagree: ~A as ~(~A~) (~A ~A): ~A~%" pipe use fmt swap (apply #'format nil what args)))

(defun fj-view-swizzled-p (sw)
  "the alpha, luminance, intensity and luminance-alpha formats: r g b one channel, or none and a one"
  (let ((r (first sw)) (g (second sw)) (b (third sw)))
    (or (and (string= r g) (string= g b) (find (char r 0) "XYZW"))
        (and (string= r "0") (string= g "0") (string= b "0")))))

(defun fj-judge (pipe use fmt swap space layout block channels sw)
  (let* ((code (and (not (string= fmt "NONE"))
                    (let ((v (+ #x1A000 (* 256 (adreno-enum-value-of "a3xx_color_swap" swap))
                                (adreno-enum-value-of "a6xx_format" (concatenate 'string "FMT6_" fmt)))))
                      (if (and (eq use :vertex) (some (lambda (c) (member (first c) '("U" "S") :test #'string=)) channels))
                          (+ v #x400)
                          v))))
         (f (and code (texfmt-find code nil))))
    (cond
      ((null code))
      ((null f)
       (let* ((name (concatenate 'string "FMT6_" fmt)) (e (assoc name *fj-none* :test #'string=)))
         (unless (assoc name (adreno-formats-not-described) :test #'string=)
           (fj-say pipe use fmt swap "no format, and format.lisp does not name it as not described"))
         (if e (incf (cdr e)) (push (cons name 1) *fj-none*))))
      ((tf-codec f)
       (fj-count :uses) (fj-count :codec)
       (let ((bytes (/ (reduce #'+ (mapcar #'second channels)) 8)))
         (unless (and (= (first block) (first (tf-block f))) (= (second block) (second (tf-block f)))
                      (= bytes (third (tf-block f))))
           (fj-say pipe use fmt swap "Gallium's block is ~D x ~D of ~D bytes, ~A's ~S" (first block) (second block)
                   bytes (tf-codec f) (tf-block f)))
         (unless (member layout '("s3tc" "rgtc" "bptc" "etc" "astc" "other") :test #'string=)
           (fj-say pipe use fmt swap "Gallium's layout ~A is no compressed one, ours the codec ~A" layout (tf-codec f)))))
      (t
       (fj-count :uses) (fj-count :plain)
       (let ((pf (fj-pipe-fields channels)) (of (fj-our-fields f)))
         (dolist (p pf)
           (when (fourth p)
             (unless (find-if (lambda (o) (and (= (second o) (second p)) (= (third o) (third p)) (eq (fourth o) (fourth p)))) of)
               (fj-say pipe use fmt swap "Gallium's channel ~D (~(~A~), bits ~D..~D) is none of ours: ~S" (first p)
                       (fourth p) (second p) (+ (second p) (third p) -1) (tf-words f)))))
         (dolist (o of)
           ;; on a channel's bits, or inside padding (X24S8_UINT's X24 holds three of the word's bytes)
           (unless (find-if (lambda (p) (or (and (= (second o) (second p)) (= (third o) (third p)))
                                            (and (null (fourth p)) (>= (second o) (second p))
                                                 (<= (+ (second o) (third o)) (+ (second p) (third p))))))
                            pf)
             (fj-say pipe use fmt swap "our field ~(~A~) (bits ~D..~D) lies on no channel of Gallium's ~S" (first o)
                     (second o) (+ (second o) (third o) -1) channels)))
         (when (and (member space '("RGB" "SRGB") :test #'string=) (not (fj-view-swizzled-p sw)))
           (fj-count :channels)
           (loop for c in '(r g b a) for s in sw for ours in (tf-channels f)
                 do (let ((k (position (char s 0) "XYZW")))
                      (when k
                        (let ((p (find k pf :key #'first))
                              (o (and (symbolp ours) (find (symbol-name ours) of :key (lambda (x) (symbol-name (first x)))
                                                                                :test #'string=))))
                          (unless (and o (= (second o) (second p)) (= (third o) (third p)))
                            (fj-say pipe use fmt swap "~(~A~) reads Gallium's channel ~D (bits ~D..~D), ours ~(~S~)" c k
                                    (second p) (+ (second p) (third p) -1)
                                    (if o (list (first o) (second o) (+ (second o) (third o) -1)) ours)))))))))))))

(defun mesa-fmt (pipe vtx tex rb swap space layout block channels sw)
  (fj-count :rows)
  ;; turnip keeps no interleaved 32-bit depth and stencil: a depth plane (Z32_FLOAT) and a stencil plane
  ;; (S8_UINT), whose own rows are judged (tu_image.cc, tu6_plane_count)
  (when (member pipe '("Z32_FLOAT_S8X24_UINT" "X32_S8X24_UINT") :test #'string=)
    (fj-count :planes)
    (return-from mesa-fmt nil))
  (fj-judge pipe :vertex vtx swap space layout block channels sw)
  ;; Mesa's linear textures (fd6_texture_format, fd6_texture_swap)
  (let ((tex (cond ((member pipe '("A1R5G5B5_UNORM" "A1B5G5R5_UNORM") :test #'string=) "1_5_5_5_UNORM")
                   ((string= pipe "Y8_UNORM") "8_UNORM")
                   (t tex)))
        (tswap (cond ((string= pipe "A1R5G5B5_UNORM") "WZYX") ((string= pipe "A1B5G5R5_UNORM") "WXYZ")
                     ((string= pipe "X24S8_UINT") "XYZW") (t swap))))
    (fj-judge pipe :texture tex tswap space layout block channels sw))
  (if (and (member pipe '("A1R5G5B5_UNORM" "A1B5G5R5_UNORM") :test #'string=) (string= rb "5_5_5_1_UNORM"))
      (fj-count :tiled)
      (fj-judge pipe :color rb swap space layout block channels sw)))
