;;;; texfmt.lisp - texel formats, memory layouts and their derived matches: one vocabulary for guest and host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A GPU's formats (texture texels, vertex attributes, render surfaces)
;;;; are described here once, in the same terms for a guest (the RSX's
;;;; CELL_GCM_TEXTURE_A8R8G8B8, the Wii's RGB5A3 later) and a host
;;;; (VK_FORMAT_B8G8R8A8_UNORM, from the registry's <formats>). Matching a
;;;; guest format to a host format, and the conversion between them, is then
;;;; derived at build time, the way isel derives instruction matches, and
;;;; the cheapest match wins (TEXFMT-SELECT). Nothing here runs at run time
;;;; but the small helpers at the end (Morton offsets, field conversions);
;;;; the conversions themselves are generated code, one per format pair.
;;;;
;;;;   (deftexfmt rsx-a1r5g5b5 (:code #x10082 :usage (:texture))
;;;;     (16 (a 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
;;;;   (deftexfmt rsx-g8b8 (:code #x1008B :usage (:texture) :channels (b g b g))
;;;;     (16 (g 8 unorm) (b 8 unorm)))
;;;;   (deftexfmt rsx-dxt1 (:code #x10086 :usage (:texture) :codec "BC1_RGBA" :block (4 4 8)))
;;;;
;;;; A format is a list of WORDS in memory order. A word is (width field...)
;;;; with its fields most significant first; a field is (name bits kind),
;;;; kind one of unorm snorm uint sint uscaled sscaled sfloat ufloat srgb.
;;;; Byte order is not part of the format: it is the memory's (guest
;;;; :big, host :little), so a word of 16 bits holds the same value in
;;;; either and lies in memory as its bytes in that order. A field named X
;;;; (or any name not in the channels) is padding.
;;;;
;;;; CHANNELS is what sampling (or a vertex fetch) yields, in the order R G B
;;;; A (x y z w): a field name, or 0 or 1. The default is the fields named
;;;; r g b a, a missing colour channel 0 and alpha 1, as Vulkan's. A depth
;;;; format names its fields d (and s).
;;;;
;;;; A block-compressed format has a CODEC instead of words: its blocks are
;;;; opaque bytes, and match a host format with the same codec only, byte
;;;; for byte. BLOCK is (width height bytes) of a block, (1 1 bytes) for a
;;;; plain format.
;;;;
;;;; Codes. Every format has a number, the canonical format code the
;;;; abstract graphics state (gfx.lisp) holds: a host format's is the host
;;;; API's (a VkFormat value), a guest format's is #x10000 and above. A code
;;;; names its format at build time ((texfmt-code name)); a run-time CASE
;;;; on a code is generated from the formats registered.
;;;;
;;;; The match (TEXFMT-PLAN guest host). Guest bytes become host bytes by a
;;;; TRANSFORM:
;;;;   :copy        the same bytes
;;;;   (:swap n)    every n bytes reversed (a big-endian word to little-endian)
;;;;   :repack      each field read, converted (widened, or to float) and
;;;;                written to the host field it is assigned
;;;; and the plan's ASSIGNMENT says which host field holds each guest field.
;;;; :copy and :swap hold when every used guest field lands on exactly the
;;;; bits of a host field of the same kind; :repack when each fits a host
;;;; field (TEXFMT-FITS). Then the host view's component mapping follows
;;;; (TEXFMT-SWIZZLE): output channel c reads the host field that holds the
;;;; guest's channel c, or a constant 0 or 1. Uses without a swizzle (vertex
;;;; input, render targets) ask for an identity mapping (:swizzle nil).
;;;;
;;;; The cost (TEXFMT-COST) is per texel, in sixteenths: the transform
;;;; (copy 0, swap 16, repack 48 plus 16 per field), the host's bytes
;;;; (memory and bandwidth, 8 per byte), and 64 for each field that is
;;;; widened inexactly. Among the
;;;; host formats that have the feature a use needs, TEXFMT-SELECT returns
;;;; the cheapest plan, the first in the host's order on a tie.
;;;;
;;;; Layouts. A level of a texture lies in memory either :linear (rows a
;;;; pitch apart) or :morton (texels in Z order: x, y (and z) bits
;;;; interleaved from bit 0, x first, for as many bits as the smaller
;;;; dimension has; the larger dimension's remaining bits above), with
;;;; power-of-two sizes. TEXFMT-MORTON-2D and -3D give a texel's index. Where
;;;; levels and faces lie is the guest ISA's (src/isa/<isa>).

(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defstruct (texfmt (:conc-name tf-))
    name          ; symbol (a guest's) or string (a host's registry name)
    code          ; the canonical format code
    words         ; ((width (name bits kind) ...) ...), memory order; nil with a codec
    codec         ; nil, or the codec of opaque blocks (a string: "BC1_RGBA", "BC2", ...)
    block         ; (width height bytes)
    channels      ; (r g b a): field names, 0 or 1
    usage         ; what a guest uses it for: :texture :vertex :color :depth
    host          ; t for a host format
    props)        ; a plist the side that registered it keeps (host features, ...)

  (defvar *texfmts* nil "every registered format, the last registered first")
  (defvar *texfmt-names* (make-hash-table :test 'equal) "name key -> format")
  (defvar *texfmt-codes* (make-hash-table) "code -> format")
  (defvar *texfmt-guest-code* #x10000 "the first code of guest formats")

  (defun texfmt-key (name)
    (if (symbolp name) (symbol-name name) (string-upcase name)))

  (defun texfmt-find (name &optional (errorp t))
    "the format named NAME (a symbol or a host's registry name), or its code"
    (or (if (integerp name)
            (gethash name *texfmt-codes*)
            (gethash (texfmt-key name) *texfmt-names*))
        (and errorp (error "no texel format ~S" name))))

  (defun texfmt-fields (f)
    "every field of F: ((name bits kind) ...), in memory order of words, msb first"
    (apply #'append (mapcar #'cdr (tf-words f))))

  (defun texfmt-field (f name)
    (find (symbol-name name) (texfmt-fields f) :key (lambda (x) (symbol-name (first x))) :test #'string=))

  (defun texfmt-block-bytes (f)
    (third (tf-block f)))

  (defun texfmt-default-channels (words)
    "the fields named r g b a (Vulkan's defaults for missing ones: 0 0 0 1)"
    (let ((fields (apply #'append (mapcar #'cdr words))))
      (mapcar (lambda (c default)
                (let ((x (find c fields :key (lambda (fl) (symbol-name (first fl))) :test #'string=)))
                  (if x (first x) default)))
              '("R" "G" "B" "A") '(0 0 0 1))))

  (defun texfmt-register (&key name code words codec block channels usage host props)
    (unless (or codec words)
      (error "texel format ~S has neither words nor a codec" name))
    (dolist (w words)
      (unless (= (first w) (reduce #'+ (mapcar #'second (rest w))))
        (error "texel format ~S: the fields of word ~S do not fill it" name w)))
    (let* ((bytes (if codec (third block) (/ (reduce #'+ (mapcar #'first words)) 8)))
           (f (make-texfmt :name name :code code :words words :codec codec
                           :block (if codec block (list 1 1 bytes))
                           :channels (or channels (texfmt-default-channels words))
                           :usage usage :host host :props props))
           (old (texfmt-find name nil)))
      (when (and (not old) (texfmt-find code nil))
        (error "texel format ~S: code ~X is taken by ~S" name code (tf-name (texfmt-find code))))
      (setq *texfmts* (if old (substitute f old *texfmts*) (cons f *texfmts*)))
      (setf (gethash (texfmt-key name) *texfmt-names*) f (gethash code *texfmt-codes*) f)
      f))

  ;;; ---- where a field's bits lie --------------------------------------------------------------------

  (defun texfmt-field-bits (f name endian)
    "the (byte . bit) of each bit of field NAME of F, least significant first, with words
     stored in ENDIAN (:big or :little) order"
    (let ((base 0))
      (dolist (w (tf-words f) nil)
        (let ((width (first w)) (hi (first w)))
          (dolist (fl (rest w))
            (setq hi (- hi (second fl)))      ; now the field's lowest bit
            (when (string= (symbol-name (first fl)) (symbol-name name))
              (return-from texfmt-field-bits
                (loop for k below (second fl)
                      collect (let* ((p (+ hi k)) (byte (floor p 8)))
                                (cons (+ base (if (eq endian :big) (- (/ width 8) 1 byte) byte))
                                      (mod p 8)))))))
          (setq base (+ base (/ width 8)))))))

  (defun texfmt-transform-byte (transform b)
    "where byte B of a guest block lies after TRANSFORM (:copy or (:swap n))"
    (if (consp transform)
        (let ((n (second transform)))
          (+ (- b (mod b n)) (- n 1 (mod b n))))
        b))

  (defun texfmt-used-fields (f)
    "the names of the fields the channels read"
    (remove-duplicates (remove-if-not #'symbolp (tf-channels f))
                       :test (lambda (a b) (string= (symbol-name a) (symbol-name b)))))

  ;;; ---- what fits where -----------------------------------------------------------------------------

  (defun texfmt-kind-name (k) (symbol-name k))

  (defun texfmt-fits (gbits gkind hbits hkind)
    "can a host field (HBITS HKIND) hold a guest field (GBITS GKIND)? -> nil, :exact or :inexact"
    (let ((g (texfmt-kind-name gkind)) (h (texfmt-kind-name hkind)))
      (cond ((and (string= g h) (= gbits hbits)) :exact)
            ((and (string= g h) (> hbits gbits)
                  (member g '("UINT" "SINT" "USCALED" "SSCALED") :test #'string=))
             :exact)                                            ; zero or sign extension
            ((and (string= g h) (> hbits gbits) (member g '("UNORM" "SNORM") :test #'string=))
             :inexact)                                          ; bit replication
            ((and (string= h "SFLOAT") (= hbits 32)
                  (or (member g '("UNORM" "SNORM" "USCALED" "SSCALED") :test #'string=)
                      (and (string= g "SFLOAT") (= gbits 16))
                      (and (string= g "UFLOAT") (= gbits 24))))
             (if (and (member g '("UNORM" "SNORM") :test #'string=) (> gbits 24)) :inexact :exact))
            (t nil))))

  (defun texfmt-same-bits-p (guest gname host hname transform)
    (let ((g (texfmt-field-bits guest gname :big)) (h (texfmt-field-bits host hname :little)))
      (and (= (length g) (length h))
           (every (lambda (gb hb)
                    (and (= (texfmt-transform-byte transform (car gb)) (car hb)) (= (cdr gb) (cdr hb))))
                  g h))))

  (defun texfmt-host-names (host)
    (mapcar (lambda (fl) (symbol-name (first fl))) (texfmt-fields host)))

  (defun texfmt-identity-ok (guest host assignment)
    "with ASSIGNMENT ((guest-field . host-field) ...), does guest channel c land on host channel c?"
    (let ((names (texfmt-host-names host)))
      (every (lambda (ch hname)
               (if (symbolp ch)
                   (let ((a (assoc (symbol-name ch) assignment :key #'symbol-name :test #'string=)))
                     (and a (string= (symbol-name (cdr a)) hname)))
                   ;; a constant: the host has no such field, and Vulkan's default is that constant
                   (and (not (member hname names :test #'string=))
                        (= ch (if (string= hname "A") 1 0)))))
             (tf-channels guest) '("R" "G" "B" "A"))))

  (defun texfmt-assignments (candidates)
    "every injective choice of one host field per guest field: CANDIDATES is ((g (h . inexact) ...) ...);
     -> (((g . h) ...) . inexact-count) ..."
    (if (null candidates)
        (list (cons nil 0))
        (let ((out nil) (g (car (car candidates))))
          (dolist (rest (texfmt-assignments (cdr candidates)) out)
            (dolist (hc (cdr (car candidates)))
              (unless (rassoc (symbol-name (car hc)) (car rest) :key #'symbol-name :test #'string=)
                (push (cons (cons (cons g (car hc)) (car rest)) (+ (cdr rest) (if (cdr hc) 1 0))) out)))))))

  (defun texfmt-candidates (guest host gname transform)
    "the host fields that can hold guest field GNAME under TRANSFORM: ((h . inexact) ...)"
    (let ((g (texfmt-field guest gname)) (out nil))
      (dolist (h (texfmt-fields host) (nreverse out))
        (if (eq transform :repack)
            (let ((fit (texfmt-fits (second g) (third g) (second h) (third h))))
              (when fit (push (cons (first h) (eq fit :inexact)) out)))
            (when (and (= (second g) (second h))
                       (string= (texfmt-kind-name (third g)) (texfmt-kind-name (third h)))
                       (texfmt-same-bits-p guest gname host (first h) transform))
              (push (cons (first h) nil) out))))))

  (defun texfmt-plan-1 (guest host transform swizzle)
    "the plan of GUEST on HOST with TRANSFORM (:copy, (:swap n) or :repack), or nil"
    (let ((candidates (mapcar (lambda (g) (cons g (texfmt-candidates guest host g transform)))
                              (texfmt-used-fields guest)))
          (best nil))
      (unless (some (lambda (c) (null (cdr c))) candidates)
        (dolist (a (texfmt-assignments candidates))
          (when (and (or swizzle (texfmt-identity-ok guest host (car a)))
                     (or (null best) (< (cdr a) (cdr best))))
            (setq best a))))
      (and best (list :host host :transform transform :assignment (reverse (car best)) :inexact (cdr best)))))

  (defun texfmt-plan (guest host &key (swizzle t))
    "how GUEST becomes HOST: the cheapest of copy, swap and repack, or nil"
    (cond ((or (tf-codec guest) (tf-codec host))
           (and (tf-codec guest) (tf-codec host) (string= (tf-codec guest) (tf-codec host))
                (equal (tf-block guest) (tf-block host))
                (or swizzle (equal (mapcar #'princ-to-string (tf-channels guest))
                                   (mapcar #'princ-to-string (tf-channels host))))
                (list :host host :transform :copy :assignment :codec :inexact 0)))
          ((/= (texfmt-block-bytes guest) (texfmt-block-bytes host))
           (texfmt-plan-1 guest host :repack swizzle))
          (t (or (texfmt-plan-1 guest host :copy swizzle)
                 (loop for n in '(2 4 8 16)
                       when (= 0 (mod (texfmt-block-bytes guest) n))
                         do (let ((p (texfmt-plan-1 guest host (list :swap n) swizzle)))
                              (when p (return p))))
                 (texfmt-plan-1 guest host :repack swizzle)))))

  (defun texfmt-cost (plan)
    "the per-texel cost of PLAN (see the header)"
    (let* ((host (getf plan :host)) (tr (getf plan :transform))
           (texels (* (first (tf-block host)) (second (tf-block host)))))
      (+ (cond ((eq tr :copy) 0)
               ((consp tr) 16)
               (t (* 16 (+ 3 (length (getf plan :assignment))))))
         (floor (* 8 (texfmt-block-bytes host)) texels)
         (* 64 (getf plan :inexact)))))

  (defun texfmt-select (guest hosts &key (swizzle t))
    "the cheapest plan of GUEST over the formats HOSTS, or nil"
    (let ((best nil))
      (dolist (h hosts best)
        (let ((p (texfmt-plan guest h :swizzle swizzle)))
          (when (and p (or (null best) (< (texfmt-cost p) (texfmt-cost best))))
            (setq best p))))))

  (defun texfmt-swizzle (guest plan)
    "the host view's component mapping for PLAN: four of :r :g :b :a :zero :one"
    (let ((a (getf plan :assignment)) (host (getf plan :host)))
      (mapcar (lambda (ch)
                (cond ((eql ch 0) :zero)
                      ((eql ch 1) :one)
                      ((eq a :codec)          ; a codec's channels are its decoded r g b a
                       (nth (position (symbol-name ch) '("R" "G" "B" "A") :test #'string=) '(:r :g :b :a)))
                      (t (let* ((h (symbol-name (cdr (assoc (symbol-name ch) a :key #'symbol-name
                                                                                :test #'string=))))
                                (k (position h '("R" "G" "B" "A" "D" "S") :test #'string=)))
                           (or (nth k '(:r :g :b :a :r :g))
                               (error "host field ~A of ~A" h (tf-name host)))))))
              (tf-channels guest))))

  ;;; ---- generated conversions -----------------------------------------------------------------------

  (defun texfmt-word-offsets (f)
    "((offset width fields) ...) of F's words"
    (let ((o 0))
      (mapcar (lambda (w) (prog1 (list o (first w) (rest w)) (setq o (+ o (/ (first w) 8))))) (tf-words f))))

  (defun texfmt-field-value-form (f name words)
    "a form for the value of field NAME of F, given WORDS: a list of (offset . variable)"
    (dolist (w (texfmt-word-offsets f) (error "no field ~A" name))
      (let ((hi (second w)))
        (dolist (fl (third w))
          (setq hi (- hi (second fl)))
          (when (string= (symbol-name (first fl)) (symbol-name name))
            (return-from texfmt-field-value-form
              `(ldb (byte ,(second fl) ,hi) ,(cdr (assoc (first w) words)))))))))

  (defun texfmt-convert-form (value gbits gkind hbits hkind)
    "a form that converts VALUE, a guest field, to the host field's bits"
    (let ((g (texfmt-kind-name gkind)) (h (texfmt-kind-name hkind)))
      (cond ((and (string= g h) (= gbits hbits)) value)
            ((and (string= h "SFLOAT") (= hbits 32))
             (cond ((string= g "SFLOAT") `(texfmt-f16-f32-bits ,value))
                   ((string= g "UFLOAT") `(texfmt-f24-f32-bits ,value))
                   ((string= g "UNORM") `(f32-bits (/ (float ,value 1.0) ,(float (1- (ash 1 gbits)) 1.0))))
                   ((string= g "SNORM")
                    `(f32-bits (max -1.0 (/ (float (sext ,gbits ,value) 1.0) ,(float (1- (ash 1 (1- gbits))) 1.0)))))
                   ((string= g "USCALED") `(f32-bits (float ,value 1.0)))
                   (t `(f32-bits (float (sext ,gbits ,value) 1.0)))))
            ((member g '("UNORM" "SNORM") :test #'string=)
             `(texfmt-widen ,value ,gbits ,hbits))
            ((member g '("SINT" "SSCALED") :test #'string=)
             `(wrap ,hbits (sext ,gbits ,value)))
            (t value))))

  (defun texfmt-repack-form (guest plan read write)
    "a form that converts one block of GUEST by the :repack PLAN: (funcall READ bytes offset) is a
     form reading a guest word of BYTES at OFFSET (big-endian), (funcall WRITE bytes offset form)
     a form writing a host word (little-endian)"
    (let* ((host (getf plan :host)) (a (getf plan :assignment))
           (vars (mapcar (lambda (w) (cons (first w) (gensym "W"))) (texfmt-word-offsets guest))))
      `(let ,(mapcar (lambda (w v) `(,(cdr v) ,(funcall read (/ (second w) 8) (first w))))
                     (texfmt-word-offsets guest) vars)
         (declare (ignorable ,@(mapcar #'cdr vars)))
         ,@(mapcar (lambda (hw)
                     (let ((hi (second hw)) (parts nil))
                       (dolist (fl (third hw))
                         (setq hi (- hi (second fl)))
                         (let ((p (rassoc (symbol-name (first fl)) a :key #'symbol-name :test #'string=)))
                           (when p
                             (let ((g (texfmt-field guest (car p))))
                               (push `(ash ,(texfmt-convert-form (texfmt-field-value-form guest (car p) vars)
                                                                 (second g) (third g) (second fl) (third fl))
                                           ,hi)
                                     parts)))))
                       (funcall write (/ (second hw) 8) (first hw)
                                (cond ((null parts) 0) ((null (cdr parts)) (car parts)) (t `(logior ,@parts))))))
                   (texfmt-word-offsets host))))))

;;; ---- the forms ------------------------------------------------------------------------------------

;; (deftexfmt name (:code c [:usage (...)] [:channels (r g b a)] [:codec "BC1_RGBA" :block (w h bytes)]
;;                  [:props (...)])
;;   (width (field bits kind) ...) ...)
(defmacro deftexfmt (name options &rest words)
  "register a guest texel format (see the header)"
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (texfmt-register :name ',name :code ,(getf options :code) :words ',words
                      :codec ,(getf options :codec) :block ',(getf options :block)
                      :channels ',(getf options :channels) :usage ',(getf options :usage)
                      :props ',(getf options :props))
     ',name))

(defmacro texfmt-code (name)
  "the canonical code of the format NAME, a constant"
  (tf-code (texfmt-find name)))

;;; ---- run-time helpers -----------------------------------------------------------------------------

(defmacro texfmt-widen (value from to)
  "an unsigned FROM-bit field widened to TO bits by repeating its bits (0 -> 0, all ones -> all ones)"
  (let ((v (gensym "V")))
    `(let ((,v ,value))
       (logior ,@(loop for shift = (- to from) then (- shift from)
                       collect (if (>= shift 0) `(ash ,v ,shift) `(ash ,v ,shift))
                       while (> shift 0))))))

(defun texfmt-f16-f32-bits (h)
  "the single-float bits of the half float H, exactly"
  (declare (type (unsigned-byte 16) h))
  (let ((sign (ash (ldb (byte 1 15) h) 31)) (e (ldb (byte 5 10) h)) (m (ldb (byte 10 0) h)))
    (cond ((= e 31) (logior sign #x7F800000 (ash m 13)))
          ((/= e 0) (logior sign (ash (+ e 112) 23) (ash m 13)))
          ((= m 0) sign)
          (t (let ((shift (- 11 (integer-length m))))   ; a subnormal: normalise
               (logior sign (ash (- 113 shift) 23) (ash (ldb (byte 10 0) (ash m (+ shift 1))) 13)))))))

(defun texfmt-f24-f32-bits (u)
  "the single-float bits of an unsigned 24-bit float (8-bit exponent biased 127, 16-bit
   mantissa: the RSX's float depth, unverified)"
  (declare (type (unsigned-byte 24) u))
  (ash u 7))

(defun texfmt-morton-2d (x y lw lh)
  "the Z-order index of texel (X, Y) of a 2^LW x 2^LH level"
  (declare (type (unsigned-byte 16) x y) (type (unsigned-byte 5) lw lh))
  (let ((n (min lw lh)) (r 0))
    (declare (type (unsigned-byte 32) r))
    (dotimes (k n)
      (setq r (logior r (ash (ldb (byte 1 k) x) (* 2 k)) (ash (ldb (byte 1 k) y) (+ (* 2 k) 1)))))
    (wrap 32 (logior r (ash (if (> lw lh) (ash x (- n)) (ash y (- n))) (* 2 n))))))

(defun texfmt-morton-3d (x y z lw lh ld)
  "the Z-order index of texel (X, Y, Z) of a 2^LW x 2^LH x 2^LD level: x, y, z bits in turn while
   each dimension has bits left"
  (declare (type (unsigned-byte 16) x y z) (type (unsigned-byte 5) lw lh ld))
  (let ((r 0) (out 0) (k 0))
    (declare (type (unsigned-byte 32) r out) (type (unsigned-byte 6) k))
    (loop while (or (< k lw) (< k lh) (< k ld))
          do (when (< k lw) (setq r (logior r (ash (ldb (byte 1 k) x) out)) out (+ out 1)))
             (when (< k lh) (setq r (logior r (ash (ldb (byte 1 k) y) out)) out (+ out 1)))
             (when (< k ld) (setq r (logior r (ash (ldb (byte 1 k) z) out)) out (+ out 1)))
             (setq k (+ k 1)))
    r))
