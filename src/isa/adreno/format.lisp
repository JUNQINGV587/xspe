;;;; format.lisp - the a6xx's colour, texture and vertex formats (a6xx_format with a3xx_color_swap) as the core's texel formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every format is read from its name in the register database (gen/regs.lisp's a6xx_format), the
;;;; way freedreno names them ([MESAFD] adreno_common.xml): FMT6_<widths>_<kind>, the widths of the
;;;; components X Y Z W from bit 0 up (10_10_10_2: X is bits 0..9, W bits 30..31), the kind UNORM,
;;;; SNORM, UINT, SINT or FLOAT (16 and 32 bits IEEE, 11 and 10 bits unsigned floats). Components of
;;;; one width that is a whole number of bytes lie one per word, in memory order (an array format);
;;;; any other set is one little-endian word, its fields most significant first (texfmt.lisp). A
;;;; component named Xn is padding; A8 is an alpha alone; 1_5_5_5 has W's bit first (what Mesa samples
;;;; linear A1R5G5B5 through); the compressed formats are codecs named as
;;;; Vulkan's format classes name them (src/isa/vk/format.lisp), so a host plan matches them byte for
;;;; byte.
;;;;
;;;; The swap (a3xx_color_swap: RB_MRT[i].BUF_INFO's COLOR_SWAP, VFD_FETCH_INSTR[i].INSTR's SWAP) says
;;;; which channel each component is: its name's letters, read from the right, are the channels of X,
;;;; Y, Z and W, the letter X meaning red, Y green, Z blue and W alpha. WZYX is red in X (RGBA), WXYZ
;;;; blue in X (BGRA), XYZW alpha in X (ABGR), ZYXW alpha in X and red in Y (ARGB): what Mesa's
;;;; fd6_format_table.c pairs with Gallium's formats of those layouts ([MESAFD]). A format of two or
;;;; more components is described with each swap; one of one component, and a codec, with WZYX alone,
;;;; the only swap Mesa's table gives them.
;;;;
;;;; A vertex attribute's UINT and SINT formats are read as integers when VFD_FETCH_INSTR's FLOAT is 0
;;;; and converted to floats when it is 1 (USCALED, SSCALED: the table's R8_USCALED is 8_UINT, and
;;;; turnip writes FLOAT for every format that is not an integer one); a UNORM, SNORM or FLOAT format
;;;; with FLOAT 0 is nothing Mesa writes, so it is no format here (-1).
;;;;
;;;; Codes: #x1A000 + 1024 scaled + 256 swap + format (scaled 1 for the USCALED/SSCALED reading).
;;;;
;;;;   (adreno-format fmt swap)           the code of a colour target's or a texture's format, -1 for none
;;;;   (adreno-vertex-format fmt swap f)  the code of a vertex attribute's (F its FLOAT bit), -1 for none
;;;;   (adreno-formats-not-described)     ((name . why) ...): the values this file does not describe
;;;;
;;;; Both forms are plain integer expressions over their arguments (DEFA6XX's clauses use them, and the
;;;; search reads them). Each format is a host format (:host t, props :endian :little): a guest's
;;;; formats are planned onto them. Which uses each format has on the GPU (vertex, texture, colour
;;;; target: the table's columns) is the next step (README.md).

(in-package :isa.adreno)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defconstant +adreno-format-base+ #x1A000)

  (defparameter *adreno-format-codecs*
    '(("DXT1" "BC1_RGBA" 4 4 8 (r g b a)) ("DXT3" "BC2" 4 4 16 (r g b a)) ("DXT5" "BC3" 4 4 16 (r g b a))
      ("RGTC1_UNORM" "BC4" 4 4 8 (r 0 0 1)) ("RGTC1_UNORM_FAST" "BC4" 4 4 8 (r 0 0 1))
      ("RGTC1_SNORM" "BC4_SNORM" 4 4 8 (r 0 0 1)) ("RGTC1_SNORM_FAST" "BC4_SNORM" 4 4 8 (r 0 0 1))
      ("RGTC2_UNORM" "BC5" 4 4 16 (r g 0 1)) ("RGTC2_UNORM_FAST" "BC5" 4 4 16 (r g 0 1))
      ("RGTC2_SNORM" "BC5_SNORM" 4 4 16 (r g 0 1)) ("RGTC2_SNORM_FAST" "BC5_SNORM" 4 4 16 (r g 0 1))
      ("BPTC" "BC7" 4 4 16 (r g b a)) ("BPTC_UFLOAT" "BC6H_UF16" 4 4 16 (r g b 1))
      ("BPTC_FLOAT" "BC6H_SF16" 4 4 16 (r g b 1))
      ("ETC1" "ETC1" 4 4 8 (r g b 1)) ("ETC2_RGB8" "ETC2_RGB" 4 4 8 (r g b 1))
      ("ETC2_RGB8A1" "ETC2_RGBA" 4 4 8 (r g b a)) ("ETC2_RGBA8" "ETC2_EAC_RGBA" 4 4 16 (r g b a))
      ("ETC2_R11_UNORM" "EAC_R" 4 4 8 (r 0 0 1)) ("ETC2_R11_SNORM" "EAC_R_SNORM" 4 4 8 (r 0 0 1))
      ("ETC2_RG11_UNORM" "EAC_RG" 4 4 16 (r g 0 1)) ("ETC2_RG11_SNORM" "EAC_RG_SNORM" 4 4 16 (r g 0 1))
      ("9_9_9_E5_FLOAT" "E5B9G9R9" 1 1 4 (r g b 1)))
    "(name-after-FMT6_ codec block-w block-h block-bytes channels): the compressed formats and the shared exponent")

  (defparameter *adreno-format-kinds*
    '(("UNORM" . unorm) ("SNORM" . snorm) ("UINT" . uint) ("SINT" . sint) ("FLOAT" . float))
    "the last word of a format's name and its kind (FLOAT: sfloat, or ufloat below 16 bits)")

  (defun adreno-split (s c)
    "S cut at each character C"
    (let ((out nil) (start 0))
      (loop for p = (position c s :start start)
            do (push (subseq s start p) out)
               (if p (setq start (1+ p)) (return)))
      (nreverse out)))

  (defun adreno-digits-p (s) (and (> (length s) 0) (every #'digit-char-p s)))

  (defun adreno-format-parse (name)
    "what the a6xx_format value NAME is: (:codec codec (w h bytes) channels), (:plain comps) with comps
     ((width kind role [component]) ...) from bit 0 up, role :c a colour component (X Y Z W in order unless
     COMPONENT, 0 to 3, says which), :a alpha alone, :x padding, :d depth, :s stencil; or (:none why)"
    (let* ((n (if (and (> (length name) 5) (string= (subseq name 0 5) "FMT6_")) (subseq name 5)
                  (return-from adreno-format-parse (list :none "not an FMT6_ name"))))
           (codec (assoc n *adreno-format-codecs* :test #'string=)))
      (cond
        (codec (list :codec (second codec) (list (third codec) (fourth codec) (fifth codec)) (sixth codec)))
        ;; ASTC_<w>x<h>: 16-byte blocks of w x h texels, Vulkan's class name
        ((and (> (length n) 5) (string= (subseq n 0 5) "ASTC_"))
         (let* ((wh (subseq n 5)) (x (position #\x wh)))
           (unless (and x (adreno-digits-p (subseq wh 0 x)) (adreno-digits-p (subseq wh (1+ x))))
             (error "a6xx_format ~A: ~A is no block of w x h texels" name wh))
           (list :codec n (list (parse-integer (subseq wh 0 x)) (parse-integer (subseq wh (1+ x))) 16) '(r g b a))))
        ((string= n "NONE") (list :none "no format (what a column of Mesa's table without one holds)"))
        ((or (search "NV12" n) (search "NV21" n) (search "P010" n) (search "TP10" n) (search "422" n)
             (search "420" n))
         (list :none "a YUV format: subsampled or in planes (Vulkan's host leaves them out too)"))
        ((string= n "Z24_UNORM_S8_UINT_AS_R8G8B8A8")
         (list :none "the depth and stencil word read as four bytes: 8_8_8_8_UNORM's layout under another name"))
        ((string= n "Z24_UNORM_S8_UINT") (list :plain '((24 unorm :d) (8 uint :s))))
        ((string= n "Z24_UINT_S8_UINT") (list :plain '((24 uint :d) (8 uint :s))))
        ;; W's one bit first: Mesa samples linear A1R5G5B5 through it under WZYX and A1B5G5R5 under WXYZ
        ;; (fd6_texture_format and fd6_texture_swap), alpha in bit 0 both times
        ((string= n "1_5_5_5_UNORM") (list :plain '((1 unorm :c 3) (5 unorm :c 0) (5 unorm :c 1) (5 unorm :c 2))))
        (t
         (let* ((parts (adreno-split n #\_))
                (dest (string= (car (last parts)) "DEST"))
                (parts (if dest (butlast parts) parts))
                (kind (cdr (assoc (car (last parts)) *adreno-format-kinds* :test #'string=)))
                (widths (butlast parts)))
           (cond
             ((string= (car (last parts)) "FIXED")
              (list :none "16.16 fixed point: the core's texel formats have no fixed-point kind"))
             ((null kind) (error "a6xx_format ~A: the kind ~A is none of ~{~A~^ ~}" name (car (last parts))
                                 (mapcar #'car *adreno-format-kinds*)))
             ((and (= (length widths) 2) (string= (first widths) "L8") (string= (second widths) "A8"))
              (list :none "luminance and alpha: Mesa's table reads L8A8 through 8_8 and a view's swizzle"))
             (t
              (let ((comps (mapcar (lambda (w)
                                     (cond ((adreno-digits-p w) (list (parse-integer w) kind :c))
                                           ((and (char= (char w 0) #\X) (adreno-digits-p (subseq w 1)))
                                            (list (parse-integer (subseq w 1)) kind :x))
                                           ((and (char= (char w 0) #\A) (adreno-digits-p (subseq w 1)) (null (cdr widths)))
                                            (list (parse-integer (subseq w 1)) kind :a))
                                           (t (error "a6xx_format ~A: ~A is no component width (n, Xn, or An alone)" name w))))
                                   widths)))
                (when (or (null comps) (> (length comps) 4))
                  (error "a6xx_format ~A: ~D components (1 to 4 read)" name (length comps)))
                (list :plain (mapcar (lambda (c)
                                       (if (eq (second c) 'float)
                                           (list (first c) (if (< (first c) 16) 'ufloat 'sfloat) (third c))
                                           c))
                                     comps))))))))))

  (defun adreno-swap-channels (swap-name)
    "the channels (r g b a) components X Y Z W are under the swap SWAP-NAME (a3xx_color_swap's value name)"
    (unless (and (= (length swap-name) 4) (every (lambda (c) (find c "XYZW")) swap-name))
      (error "a3xx_color_swap ~A: not four of the letters X Y Z W" swap-name))
    (loop for i from 3 downto 0
          collect (ecase (char swap-name i) (#\X 'r) (#\Y 'g) (#\Z 'b) (#\W 'a))))

  (defun adreno-format-words (comps channels scaled)
    "the texfmt words of COMPS (from X up) with component i named (nth i CHANNELS); SCALED reads uint and
     sint as uscaled and sscaled"
    (let* ((named (loop for c in comps for i from 0
                        collect (list (ecase (third c)
                                        (:c (nth (or (fourth c) i) channels)) (:a 'a) (:x 'x) (:d 'd) (:s 's))
                                      (first c)
                                      (if scaled (case (second c) (uint 'uscaled) (sint 'sscaled) (t (second c)))
                                          (second c)))))
           (w (first (first comps))))
      (if (and (= (mod w 8) 0) (every (lambda (c) (= (first c) w)) comps) (notany (lambda (c) (eq (third c) :d)) comps))
          (mapcar (lambda (f) (list (second f) f)) named)
          (let ((sum (reduce #'+ (mapcar #'first comps))))
            (unless (member sum '(8 16 32))
              (error "a6xx components ~S fill ~D bits: a packed word is 8, 16 or 32" comps sum))
            (list (cons sum (reverse named)))))))

  (defun adreno-format-rows ()
    "((name fmt swap scaled code words-or-codec channels) ...): every format this file describes"
    (let* ((swaps (mapcar (lambda (v) (cons (first v) (second v)))
                          (remove-if-not (lambda (v) (adreno-on-chip-p (cddr v) (adreno-chip)))
                                         (cddr (adreno-enum-spec "a3xx_color_swap")))))
           (rows nil))
      (dolist (v (cddr (adreno-enum-spec "a6xx_format")) (nreverse rows))
        (when (and (second v) (adreno-on-chip-p (cddr v) (adreno-chip)))
          (let ((p (adreno-format-parse (first v))) (fmt (second v)))
            (case (first p)
              (:codec (push (list (first v) fmt 0 0 (+ +adreno-format-base+ fmt)
                                  (list :codec (second p) (third p)) (fourth p))
                            rows))
              (:plain
               (let* ((comps (second p))
                      (int (member (second (first comps)) '(uint sint)))
                      (depth (find :d comps :key #'third)))
                 (dolist (s (if (or depth (null (cdr comps))) (list (assoc "WZYX" swaps :test #'string=)) swaps))
                   (dolist (scaled (if (and int (not depth)) '(0 1) '(0)))
                     (let ((ch (adreno-swap-channels (car s))))
                       (push (list (first v) fmt (cdr s) scaled
                                   (+ +adreno-format-base+ (* 1024 scaled) (* 256 (cdr s)) fmt)
                                   (adreno-format-words comps ch (= scaled 1))
                                   (if depth '(d s 0 1) nil))
                             rows))))))))))))

  (defun adreno-formats-not-described ()
    "((name . why) ...): the a6xx_format values of the model's chip this file does not describe"
    (loop for v in (cddr (adreno-enum-spec "a6xx_format"))
          for p = (adreno-format-parse (first v))
          when (and (adreno-on-chip-p (cddr v) (adreno-chip)) (eq (first p) :none))
            collect (cons (first v) (second p))))

  (defun adreno-format-sym (row)
    (intern (format nil "ADRENO-~A-~A~A" (subseq (first row) 5)
                    (adreno-enum-name-of "a3xx_color_swap" (third row))
                    (if (= (fourth row) 1) "-SCALED" ""))
            :isa.adreno)))

(defmacro define-adreno-formats ()
  `(progn
     ,@(mapcar (lambda (r)
                 (let ((w (sixth r)))
                   (if (eq (first w) :codec)
                       `(texfmt-register :name ',(adreno-format-sym r) :code ,(fifth r) :host t
                                         :codec ,(second w) :block ',(third w) :channels ',(seventh r)
                                         :usage '(:texture) :props '(:endian :little))
                       `(texfmt-register :name ',(adreno-format-sym r) :code ,(fifth r) :host t
                                         :words ',w :channels ',(seventh r)
                                         :usage ',(if (= (fourth r) 1) '(:vertex) '(:texture :color :vertex))
                                         :props '(:endian :little)))))
               (adreno-format-rows))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (define-adreno-formats))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-format-form (fmt swap float)
    "the code of the format FMT under SWAP as an integer expression (FLOAT nil: a colour target's or a
     texture's; else the vertex attribute's FLOAT bit), -1 where none is described"
    (let* ((rows (remove-if (lambda (r) (and float (eq (first (sixth r)) :codec))) (adreno-format-rows)))
           (base (lambda (r) (and (= (fourth r) 0) r)))
           (by-swap (lambda (pred)
                      ;; formats of every swap, then those of WZYX alone
                      (let* ((all (remove-duplicates (mapcar #'second (remove-if-not pred rows))))
                             (every-swap (remove-if-not (lambda (f) (= (count-if (lambda (r) (and (= (second r) f) (funcall pred r)))
                                                                                  rows)
                                                                        4))
                                                        all))
                             (one (set-difference all every-swap)))
                        (list every-swap one))))
           (member-form (lambda (fs) (if fs `(or ,@(mapcar (lambda (f) `(= ,fmt ,f)) (sort (copy-list fs) #'<))) nil)))
           (code (lambda (fs scaled)
                   (let ((s (funcall by-swap (lambda (r) (and (member (second r) fs) (= (fourth r) 0))))))
                     `(if ,(or (funcall member-form (first s)) nil)
                          (+ ,(+ +adreno-format-base+ (* 1024 scaled)) (ash ,swap 8) ,fmt)
                          (if (and (= ,swap 0) ,(or (funcall member-form (second s)) nil))
                              (+ ,(+ +adreno-format-base+ (* 1024 scaled)) ,fmt)
                              -1))))))
      (declare (ignorable base))
      (if (null float)
          (funcall code (remove-duplicates (mapcar #'second rows)) 0)
          (let* ((ints (remove-duplicates (mapcar #'second (remove-if-not (lambda (r) (= (fourth r) 1)) rows))))
                 (others (set-difference (remove-duplicates (mapcar #'second rows)) ints)))
            `(if (= ,float 1)
                 (if ,(funcall member-form ints) ,(funcall code ints 1) ,(funcall code others 0))
                 (if ,(funcall member-form ints) ,(funcall code ints 0) -1)))))))

(defmacro adreno-format (fmt swap)
  "the core code of a colour target's or a texture's format FMT under SWAP, -1 for one not described"
  (adreno-format-form fmt swap nil))

(defmacro adreno-vertex-format (fmt swap float)
  "the core code of a vertex attribute's format FMT under SWAP with VFD_FETCH_INSTR's FLOAT bit, -1 for none"
  (adreno-format-form fmt swap float))
