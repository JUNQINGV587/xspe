;;;; limits.lisp - Metal Feature Set Tables limits, features, and family as build-time constants.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Values come from src/isa/mtl/gen/limits.lisp ([MTLFST]) and the build's
;;;; <build>/gen/mtllimits.lisp (cmake/mtldevice.cmake, XSPE_MTL_LIMITS=device|spec):
;;;;
;;;;   (mtl-limit max-vertex-attributes)      ; -> 31
;;;;   (mtl-limit max-tile-size-4x 1)         ; -> 16
;;;;   (mtl-feature programmable-blending)    ; -> t
;;;;   (mtl-family)                           ; -> :apple10 (or :apple7 in spec mode)
;;;;   (mtl-family-at-least :apple9)          ; -> t or nil
;;;;
;;;; Every macro expands at compile time to a constant so ctil folds all
;;;; limit and feature checks away with zero run-time tables.

(in-package :isa.mtl)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defstruct (mtl-limit-entry (:conc-name mtll-))
    name
    kind       ; :min :max :feature
    prop
    type
    (count 1)
    reqs       ; ("apple7" value ...)
    (device nil)
    (device-p nil))

  (defvar *mtl-limits* (make-hash-table :test 'eq) "name -> mtl-limit-entry")
  (defvar *mtl-limits-source* :spec ":spec or :device")
  (defvar *mtl-limits-family* "apple7" "effective Apple GPU family")
  (defvar *mtl-limits-info* nil "build metadata from mtl-limits-build")

  (defun mtl-family-number (family)
    (let* ((s (string-downcase (if (symbolp family) (symbol-name family) family)))
           (n (and (>= (length s) 6) (string= "apple" s :end2 5)
                   (parse-integer s :start 5 :junk-allowed nil))))
      (unless (and n (>= n 7))
        (error "unknown Metal GPU family ~S (expected apple7..apple11)" family))
      n))

  (defun mtl-limit-find (name)
    (or (gethash name *mtl-limits*)
        (error "no Metal limit or feature ~S (src/isa/mtl/gen/limits.lisp)" name)))

  (defun mtl-spec-requirement (entry)
    (let ((fnum (mtl-family-number *mtl-limits-family*))
          (val nil)
          (found nil))
      (do ((r (mtll-reqs entry) (cddr r)))
          ((null r))
        (when (<= (mtl-family-number (car r)) fnum)
          (setq val (cadr r) found t)))
      (cond (found val)
            ((eq (mtll-kind entry) :feature) nil)
            ((eq (mtll-kind entry) :min)
             (if (> (mtll-count entry) 1)
                 (make-list (mtll-count entry) :initial-element 0)
                 0))
            (t nil))))

  (defun mtl-limit-value (name &optional index)
    (let* ((e (mtl-limit-find name))
           (v (if (and (eq *mtl-limits-source* :device) (mtll-device-p e))
                  (mtll-device e)
                  (mtl-spec-requirement e))))
      (cond ((null index) v)
            ((listp v) (nth index v))
            (t (error "~S is not an array limit" name))))))

;; ---- gen/limits.lisp ----

(defmacro defmtllimit (name kind prop type count reqs)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setf (gethash ',name *mtl-limits*)
           (make-mtl-limit-entry :name ',name :kind ',kind :prop ,prop
                                 :type ,type :count ,count :reqs ',reqs))
     ',name))

(defmacro defmtlfeature (name prop reqs)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setf (gethash ',name *mtl-limits*)
           (make-mtl-limit-entry :name ',name :kind :feature :prop ,prop
                                 :type "BOOL" :reqs ',reqs))
     ',name))

;; ---- <build>/gen/mtllimits.lisp ----

(defmacro mtl-limits-build (&rest info &key source family &allow-other-keys)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *mtl-limits-source* ,source *mtl-limits-family* ,family *mtl-limits-info* ',info)
     nil))

(defmacro mtl-device (name value)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (let ((e (mtl-limit-find ',name)))
       (setf (mtll-device e) ',value (mtll-device-p e) t))
     nil))

;; ---- constant macros ----

(defmacro mtl-limit (name &optional index)
  "build's Metal limit NAME (element INDEX for array limits), a constant"
  (when (eq (mtll-kind (mtl-limit-find name)) :feature)
    (error "~S is a Metal feature, not a limit (mtl-feature)" name))
  (let ((v (mtl-limit-value name index)))
    (if (consp v) `',v v)))

(defmacro mtl-feature (name)
  "t if the build's Metal target has feature NAME, a constant"
  (let ((e (mtl-limit-find name)))
    (unless (eq (mtll-kind e) :feature)
      (error "~S is a Metal limit, not a feature (mtl-limit)" name))
    (and (mtl-limit-value name) t)))

(defmacro mtl-family ()
  "effective Metal Apple GPU family keyword (:apple7 .. :apple11)"
  (intern (string-upcase *mtl-limits-family*) :keyword))

(defmacro mtl-family-at-least (family)
  "t if the build's Metal family is at least FAMILY (e.g. :apple9)"
  (>= (mtl-family-number *mtl-limits-family*) (mtl-family-number family)))
