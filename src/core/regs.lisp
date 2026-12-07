;;;; regs.lisp - register files: one declaration, the accessors every semantics body uses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; docs/norm.md, topic 1. An ISA declares its register files once,
;;;;
;;;;   (defregs rv64 (gpr :count 32 :width 64 :zero 0 :role :gpr :slot rv64-x))
;;;;
;;;; under its state type, and its bodies read and write them with
;;;;
;;;;   (reg gpr n) (reg lr)                 a register's value
;;;;   (reg0 gpr ra)                        PowerPC's (RA|0): 0 for register 0
;;;;   (set-reg gpr n v) (set-reg lr v)     a write (V already of the file's width)
;;;;   (set-reg-ext gpr n 32 v :sign)       a 32-bit result into the file's width:
;;;;                                        :zero, :sign or :keep (the high bits)
;;;;
;;;; which expand, for the ISA in scope (isa.lisp, WITH-ISA), into the
;;;; state's accessors: (reg gpr n) is (aref (rv64-x cpu) n), and set-reg of
;;;; a file with a hard-wired zero register (:zero) drops a write to it (the
;;;; value is still computed: a load into it still makes its access). The
;;;; table (FIND-REGS) is what isel, the verifier and a recompiler's register
;;;; map read. A file's width may be a model form ((model-value :xlen)),
;;;; resolved for the model in scope.
;;;;
;;;; A file may be a view of others' bits, with no storage of its own:
;;;;
;;;;   (mm :count 8 :width 64 :alias (st 0))      MMn is bits 63-0 of the x87's Rn
;;;;   (ymm :count 16 :width 256 :join (xmm ymmh)) YMMn is XMMn below YMMHn
;;;;
;;;; (reg mm n) reads st's bits, (set-reg mm n v) writes them and keeps the
;;;; rest of Rn; (set-reg ymm n v) writes both parts. A view is one place
;;;; with what it names: isel reads it as those bits (CANON), so a write
;;;; through one name and a read through another are one value. FIND-REGS
;;;; gives the files with storage, REGS-VIEWS the views, REGS-FILE either.

(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defstruct (regfile (:conc-name rf-))
    name           ; the file's name (a symbol; compared by name)
    count          ; the number of registers, or nil for one register
    width          ; bits: an integer or a model form
    storage        ; the slot's element width when wider than WIDTH, or nil
    zero           ; the hard-wired zero register (writes dropped), or nil
    zero-reads     ; the register that reads as 0 whatever its slot holds, or nil
    slot           ; the state accessor of the file (a function of the state)
    role           ; :gpr, :flags, :end or nil. :end: a one-bit register
                   ; whose 1 says that the program has ended (SM53's DONE,
                   ; set by EXIT): a translator stops where it is set
    scratch        ; t: holds nothing between instructions (written and read
                   ; within one), so a write of it is no instruction's result
    fields         ; ((name lsb width count stride) ...), topic 2
    uniform        ; t: one file for a group of states that run together (a
                   ; warp's uniform registers): each state reads the same
                   ; values, and a write is the group's
    alias          ; (base lsb): a view, register n is bits lsb .. lsb + width - 1 of
                   ; BASE's register n; no storage of its own
    join           ; (part ...): a view, register n is the parts' registers n, the
                   ; first in the low bits; no storage of its own
    doc)

  (defvar *regs* (make-hash-table :test 'eq) "state type -> its register files, in order")
  (defvar *reg-views* (make-hash-table :test 'eq) "state type -> its views (:alias, :join), in order")

  (defun rf-view-p (f)
    "is file F a view of other files' bits (:alias, :join), with no storage of its own?"
    (and (or (rf-alias f) (rf-join f)) t))

  (defun same-name-p (a b)
    (and (symbolp a) (symbolp b) (string= (symbol-name a) (symbol-name b))))

  (defun find-regs (key &optional (errorp t))
    "the register files of KEY (a state type, or an ISA: its state's)"
    (or (gethash (isa-key key) *regs*)
        (and errorp (error "no register files are declared for ~S (DEFREGS)" key))))

  (defun regs-views (key)
    "the views (:alias, :join) of KEY's registers, in order"
    (gethash (isa-key key) *reg-views*))

  (defun regs-file (key name &optional (errorp t))
    "the file NAME (any package) of KEY's registers: one with storage, or a view"
    (or (find name (find-regs key errorp) :key #'rf-name :test #'same-name-p)
        (find name (regs-views key) :key #'rf-name :test #'same-name-p)
        (and errorp (error "~S has no register file ~S" key name))))

  (defun rf-storage-bits (key f)
    "-> ((storage-file lsb width at) ...): the bits of storage register n that register n of file F
     (of KEY) is, its bit AT (from 0) being the storage's bit LSB; a file with storage is all its own"
    (cond ((rf-alias f)
           (destructuring-bind (base lsb) (rf-alias f)
             (let ((w (rf-width f)))
               (loop for (sf slsb sw sat) in (rf-storage-bits key (regs-file key base))
                     ;; the base's bits AT .. AT + SW - 1 that fall in LSB .. LSB + W - 1
                     for lo = (max sat lsb) for hi = (min (+ sat sw) (+ lsb w))
                     when (< lo hi)
                       collect (list sf (+ slsb (- lo sat)) (- hi lo) (- lo lsb))))))
          ((rf-join f)
           (let ((at 0))
             (loop for p in (rf-join f)
                   for pf = (regs-file key p)
                   append (prog1 (loop for (sf slsb sw sat) in (rf-storage-bits key pf)
                                       collect (list sf slsb sw (+ at sat)))
                            (incf at (rf-width pf))))))
          (t (list (list f 0 (rf-width f) 0)))))

  (defun regs-files (key)
    "the names of KEY's register files, in order"
    (mapcar #'rf-name (find-regs key)))

  (defun parse-reg-field (spec)
    "(name lsb &optional (width 1) &key count stride) -> (name lsb width count stride)"
    (destructuring-bind (name lsb &optional (width 1) &key count stride) spec
      (list name lsb width count (or stride width))))

  (defun make-regs-file (state spec)
    (destructuring-bind (name &key count width storage zero zero-reads slot role scratch fields uniform
                              alias join doc)
        spec
      (unless width (error "register file ~S of ~S has no :width" name state))
      (when (or alias join)
        (loop for (key v) on (cdr spec) by #'cddr
              unless (member key '(:count :width :alias :join :doc))
                do (error "register file ~S of ~S is a view (~S): it has no storage, so no ~S ~S"
                          name state (if alias :alias :join) key v))
        (when (and alias join)
          (error "register file ~S of ~S: :alias ~S and :join ~S, a view is one or the other" name state alias join))
        (unless (or (null alias) (and (consp alias) (= (length alias) 2) (symbolp (first alias))
                                      (integerp (second alias)) (>= (second alias) 0)))
          (error "register file ~S of ~S: :alias ~S is not (base-file lsb)" name state alias))
        (unless (or (null join) (and (consp join) (cdr join) (every #'symbolp join)))
          (error "register file ~S of ~S: :join ~S is not two files or more" name state join)))
      (make-regfile :name name :count count :width width :storage storage :zero zero
                    :zero-reads zero-reads :role role :scratch scratch :uniform uniform :doc doc
                    :alias alias :join join
                    :slot (unless (or alias join)
                            (or slot (intern (concatenate 'string (symbol-name state) "-" (symbol-name name))
                                             (symbol-package state))))
                    :fields (mapcar #'parse-reg-field fields))))

  (defun check-regs-view (state f files)
    "view F of STATE against FILES, the files declared before it: what it names exists, has its count,
     and holds its bits"
    (flet ((base (name)
             (or (find name files :key #'rf-name :test #'same-name-p)
                 (error "the view ~S of ~S names ~S, no register file declared before it (before it: ~A)"
                        (rf-name f) state name (if files (format nil "~S" (mapcar #'rf-name files)) "none")))))
      (let ((parts (if (rf-alias f) (list (base (first (rf-alias f)))) (mapcar #'base (rf-join f)))))
        (dolist (p parts)
          (unless (eql (rf-count p) (rf-count f))
            (error "the view ~S of ~S has ~S registers, ~S has ~S: a view's register n is its file's register n"
                   (rf-name f) state (rf-count f) (rf-name p) (rf-count p))))
        (let ((w (rf-width f)) (ws (mapcar #'rf-width parts)))
          (when (and (integerp w) (every #'integerp ws))
            (if (rf-alias f)
                (unless (<= (+ (second (rf-alias f)) w) (first ws))
                  (error "the view ~S of ~S is ~D bits at bit ~D of ~S, which has ~D"
                         (rf-name f) state w (second (rf-alias f)) (rf-name (first parts)) (first ws)))
                (unless (= w (reduce #'+ ws))
                  (error "the view ~S of ~S is ~D bits wide, its parts ~S are ~S: ~D"
                         (rf-name f) state w (rf-join f) ws (reduce #'+ ws)))))))))

  (defun install-regs (state specs)
    "STATE's files of SPECS: those with storage into *REGS*, the views (checked) into *REG-VIEWS*"
    (let ((all nil))
      (dolist (spec specs)
        (let ((f (make-regs-file state spec)))
          (when (rf-view-p f) (check-regs-view state f (reverse all)))
          (push f all)))
      (setq all (nreverse all))
      (setf (gethash state *regs*) (remove-if #'rf-view-p all)
            (gethash state *reg-views*) (remove-if-not #'rf-view-p all))
      state))

  (defun env-file (env file form)
    "the register file FILE of the ISA in scope"
    (regs-file (isa-in-scope env form) file))

  (defun rf-static-width (f env)
    (static-value (rf-width f) env)))

(defmacro defregs (state &rest files)
  "declare the register files of the state type STATE (docs/norm.md, topic 1):
   each (name &key count width storage zero zero-reads slot role scratch fields uniform doc), or a view
   of others' bits (name &key count width alias join doc)"
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (install-regs ',state ',files)
     ',state))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun view-reg (file n)
    "the read of register N of FILE (nil: its one register)"
    (if n `(reg ,file ,n) `(reg ,file)))

  (defun view-read (f n env)
    "register N (nil: the one) of view F, a form over the files it names"
    (if (rf-alias f)
        (destructuring-bind (base lsb) (rf-alias f)
          (let ((w (rf-static-width f env)))
            (if (= lsb 0) `(wrap ,w ,(view-reg base n)) `(bit-field ,(view-reg base n) ,lsb ,w))))
        (let ((at 0) (acc nil))
          (dolist (p (rf-join f) acc)
            (let ((pw (rf-static-width (env-file env p `(reg ,(rf-name f))) env)))
              (setq acc (if acc `(dpb ,(view-reg p n) (byte ,pw ,at) ,acc) (view-reg p n)))
              (incf at pw))))))

  (defun view-write (f n v env)
    "the write of V to register N (nil: the one) of view F: an alias's base keeps its other bits, a
     join's parts take theirs"
    (let* ((g (if (atom n) n (gensym "N"))) (x (if (atom v) v (gensym "V")))
           (binds (append (unless (atom n) `((,g ,n))) (unless (atom v) `((,x ,v)))))
           (set (lambda (file val) (if g `(set-reg ,file ,g ,val) `(set-reg ,file ,val))))
           (w (if (rf-alias f)
                  (destructuring-bind (base lsb) (rf-alias f)
                    (funcall set base `(dpb ,x (byte ,(rf-static-width f env) ,lsb) ,(view-reg base g))))
                  (let ((at 0))
                    `(progn ,@(loop for p in (rf-join f)
                                    for pw = (rf-static-width (env-file env p `(set-reg ,(rf-name f))) env)
                                    collect (funcall set p (if (= at 0) `(wrap ,pw ,x) `(bit-field ,x ,at ,pw)))
                                    do (incf at pw))
                            nil)))))
      (if binds `(let ,binds ,w) w))))

;; (reg file n) / (reg file): a register's value
(defmacro reg (file &optional (n nil n-p) &environment env)
  (let ((f (env-file env file `(reg ,file))))
    (cond ((and (rf-view-p f) (eq (and (rf-count f) t) n-p)) (view-read f (and n-p n) env))
          ((not (rf-count f))
           (when n-p (error "~S is one register: (reg ~S) takes no number" file file))
           `(,(rf-slot f) cpu))
          ((not n-p) (error "(reg ~S) needs a register number" file))
          ((rf-zero-reads f)
           (if (atom n)
               `(if (= ,n ,(rf-zero-reads f)) 0 (aref (,(rf-slot f) cpu) ,n))
               (let ((g (gensym "N")))
                 `(let ((,g ,n)) (if (= ,g ,(rf-zero-reads f)) 0 (aref (,(rf-slot f) cpu) ,g))))))
          (t `(aref (,(rf-slot f) cpu) ,n)))))

;; (reg0 file n): (RA|0), 0 when n is 0, else register n
(defmacro reg0 (file n)
  (let ((g (gensym "N")))
    `(let ((,g ,n)) (if (= ,g 0) 0 (reg ,file ,g)))))

;; (set-reg file n v) / (set-reg file v): write a value of the file's width;
;; a write to a :zero register is dropped; its value is computed all the
;; same, before the test, so what computing it does (a load's access of
;; memory or of a device) happens for the zero register too
(defmacro set-reg (file n-or-v &optional (v nil v-p) &environment env)
  (let ((f (env-file env file `(set-reg ,file))))
    (cond ((and (rf-view-p f) (eq (and (rf-count f) t) v-p))
           (if v-p (view-write f n-or-v v env) (view-write f nil n-or-v env)))
          ((not (rf-count f))
           (when v-p (error "~S is one register: (set-reg ~S v)" file file))
           `(progn (setf (,(rf-slot f) cpu) ,n-or-v) nil))
          ((not v-p) (error "(set-reg ~S n v) needs a register number and a value" file))
          ((rf-zero f)
           (let* ((g (if (atom n-or-v) n-or-v (gensym "N")))
                  (x (if (atom v) v (gensym "V")))
                  (binds (append (unless (atom n-or-v) `((,g ,n-or-v))) (unless (atom v) `((,x ,v)))))
                  (w `(unless (= ,g ,(rf-zero f)) (setf (aref (,(rf-slot f) cpu) ,g) ,x))))
             (if binds `(let ,binds ,w) w)))
          (t `(progn (setf (aref (,(rf-slot f) cpu) ,n-or-v) ,v) nil)))))

;; (set-reg-ext file n w v how) / (set-reg-ext file w v how): a W-bit result
;; into the file's width WF; HOW :zero zero-extends, :sign sign-extends, :keep
;; keeps the register's bits above W. When W = WF all three are (wrap w v).
(defmacro set-reg-ext (file &rest args &environment env)
  (let* ((f (env-file env file `(set-reg-ext ,file)))
         (one (not (rf-count f))))
    (destructuring-bind (n w v how) (if one (cons nil args) args)
      (let* ((wf (rf-static-width f env))
             (val (cond ((>= w wf) `(wrap ,wf ,v))
                        (t (ecase how
                             (:zero `(wrap ,w ,v))
                             (:sign `(wrap ,wf (sext ,w ,v)))
                             (:keep `(dpb ,v (byte ,w 0) ,(if one `(reg ,file) `(reg ,file ,n)))))))))
        (if one `(set-reg ,file ,val) `(set-reg ,file ,n ,val))))))

;;; ---- topic 2: flags as registers ------------------------------------------------
;;;
;;; A flags register is an ordinary register whose fields are declared at
;;; their architectural positions (LSB-0):
;;;
;;;   (rflags :width 64 :role :flags :fields ((cf 0) (pf 2) (af 4) (zf 6) (sf 7) (of 11)))
;;;   (cr :width 32 :fields ((crf 28 4 :count 8 :stride -4) (lt 31) (gt 30) (eq 29) (so 28)))
;;;
;;; A field is (name lsb &optional (width 1) &key count stride); one with a
;;; :count is an array of fields, element i at lsb + i * stride. A reader
;;; names the register and the field, a writer writes fields of the old
;;; value: there is no implicit condition code, a field not written keeps
;;; its value, and an undefined one is written (undefined w) (GCC's cc0
;;; lesson, docs/norm.md topic 2).
;;;
;;;   (reg-field rflags zf)            (reg-field cr crf 3)
;;;   (set-reg-field rflags cf v)      (set-reg-field cr (crf 0) v)
;;;   (set-reg-fields rflags cf c zf z sf s)   one write, every value read before it

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rf-field (f name)
    "the field NAME (any package) of register file F: (name lsb width count stride)"
    (or (find name (rf-fields f) :key #'first :test #'same-name-p)
        (error "register ~S has no field ~S" (rf-name f) name)))

  (defun field-pos (field i)
    "the position of FIELD (element I of an arrayed one): a number or a form"
    (destructuring-bind (name lsb width count stride) field
      (declare (ignore width))
      (cond ((null count)
             (when i (error "field ~S is not an array: no index ~S" name i))
             lsb)
            ((null i) (error "field ~S is an array of ~D: give an index" name count))
            ((integerp i)
             (unless (< -1 i count) (error "field ~S has no element ~D" name i))
             (+ lsb (* i stride)))
            (t `(+ ,lsb (* ,i ,stride))))))

  (defun field-spec (f spec)
    "SPEC (a field name, or (name i)) -> width, position"
    (multiple-value-bind (name i) (if (consp spec) (values (first spec) (second spec)) (values spec nil))
      (let ((field (rf-field f name)))
        (values (third field) (field-pos field i)))))

  (defun single-file (env file form)
    (let ((f (env-file env file form)))
      (when (rf-count f)
        (error "~S: fields are fields of one register, not of the file ~S" form file))
      f)))

(defmacro reg-field (file field &optional i &environment env)
  (let ((f (single-file env file `(reg-field ,file ,field))))
    (multiple-value-bind (w pos) (field-spec f (if i (list field i) field))
      `(bit-field (reg ,file) ,pos ,w))))

(defmacro set-reg-fields (file &rest field-values &environment env)
  (let ((f (single-file env file `(set-reg-fields ,file)))
        (old (gensym "OLD"))
        (vars nil) (writes nil))
    (loop for (spec v) on field-values by #'cddr
          do (multiple-value-bind (w pos) (field-spec f spec)
               (let ((g (gensym "V")))
                 (push (list g v) vars)
                 (push (list g w pos) writes))))
    ;; every value is computed before the register is written (psetq)
    `(let* (,@(reverse vars) (,old (reg ,file)))
       (set-reg ,file ,(reduce (lambda (acc wr) `(dpb ,(first wr) (byte ,(second wr) ,(third wr)) ,acc))
                               (reverse writes) :initial-value old)))))

(defmacro set-reg-field (file field v)
  `(set-reg-fields ,file ,field ,v))
