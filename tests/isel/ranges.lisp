;; What the cover knows of an exact integer expression's width (src/isel/match.lisp's UWIDTH,
;; tile.lisp's CONST-RANGE), and the widths a choice's test gives to what its branches read
;; (TEST-RANGES, RANGE-ASSUME): a cover reads one expression at a time, so a difference that is
;; never negative on its path is written with its width, and the value is the same for every
;; input. The PPU's lfs and stfs are covered through these (isel_ppu).
(in-package :isel)

(let ((*print-pretty* nil)
      (e '(bit-field d 52 11)))
  ;; 1. widths with no path: a bit field, a sum of one, a count of leading zeros, a choice, a
  ;; shift down by a count that is never negative; a difference that may be negative has none
  (dolist (x (list e `(+ ,e 896) `(- 897 ,e) '(clz 64 (bit-field s 0 23)) '(- (clz 64 (bit-field s 0 23)) 11)
                   `(if (= ,e 0) 0 2047) `(ash (bit-field d 0 52) (- (wrap 5 n))) '(fsign :f64 d)
                   ;; a flush of a denormal is as wide as its operand: of a known one, and of one of no width
                   '(fdaz :f64 (wrap 64 d)) '(fftz :f32 (wrap 32 d)) '(fdaz :f64 d)))
    (format t "width of ~(~S~): ~S, range ~S~%" x (uwidth x) (multiple-value-list (const-range x))))
  ;; 2. what a test says of what it compares, true and false, through and/or as symexec writes them
  (dolist (c (list (list `(> ,e 896) nil) (list `(> (- 897 ,e) 24) nil) (list `(< ,e 255) t) (list `(= ,e 0) t)
                   (list `(= ,e 0) nil) (list `(if (> ,e 896) (> ,e 896) (fzero-p :f64 d)) nil)
                   (list `(if (> ,e 0) (< ,e 255) nil) t) (list `(if (> ,e 0) (< ,e 255) nil) nil) (list `(< 24 ,e) t)))
    (format t "~(~S~) ~:[false~;true~]: ~(~S~)~%" (first c) (second c) (test-ranges (first c) (second c))))
  ;; 3. the widths on a path: stfs's denormalization, its shift count a difference that is at least
  ;; 1 where the exponent is at most 896 and at most 24 inside the inner choice
  (let* ((expr `(if (or (> ,e 896) (fzero-p :f64 d))
                    (logior (ash (bit-field d 62 2) 30) (bit-field d 29 30))
                    (logior (ash (fsign :f64 d) 31)
                            (if (> (- 897 ,e) 24) 0
                                (bit-field (ash (logior ,(ash 1 52) (bit-field d 0 52)) (- (- 897 ,e))) 29 23)))))
         (assumed (range-assume expr)))
    (format t "on its path:~%  ~(~S~)~%" assumed)
    (format t "the same again (no second wrap): ~A~%" (if (equal (range-assume assumed) assumed) "T" "NIL"))
    ;; the same value for every input: every exponent with 6 fractions, both signs
    (let ((fa (eval `(function (lambda (d) ,expr)))) (fb (eval `(function (lambda (d) ,assumed)))) (n 0) (bad 0))
      (dotimes (x 2048)
        (dolist (f (list 0 1 (1- (ash 1 52)) (ash 1 51) #x5555555555555 #x8000020000000))
          (dotimes (s 2)
            (let ((d (logior (ash s 63) (ash x 52) f)))
              (incf n)
              (unless (eql (funcall fa d) (funcall fb d)) (incf bad))))))
      (format t "as written against on its path: ~D doubles, ~D differ~%" n bad))
    ;; outside a choice nothing is assumed
    (format t "the difference alone: ~(~S~)~%" (range-assume `(- 897 ,e)))))

;; UNIFY's identities of a word read through a sign extension or a wrap: a constant in the range where
;; (sext w v) or (wrap w v) changes nothing is v itself (out of range: no match), and (sext w v) against
;; (sext w e) for a sum, difference or product binds v to e wrapped (the normalisation removes that wrap)
(let ((*print-pretty* nil))
  (format t "unify (sext 32 b) 0: ~S~%" (unify '(sext 32 b) 0 '(b) nil))
  (format t "unify (sext 32 b) 2^31: ~S~%" (unify '(sext 32 b) (ash 1 31) '(b) nil))
  (format t "unify (wrap 8 b) 255: ~S~%" (unify '(wrap 8 b) 255 '(b) nil))
  (format t "unify (wrap 8 b) 256: ~S~%" (unify '(wrap 8 b) 256 '(b) nil))
  (format t "unify (sext 32 a) (sext 32 (+ x y)): ~S~%" (unify '(sext 32 a) '(sext 32 (+ x y)) '(a) nil))
  (format t "unify (sext 32 a) (sext 32 x): ~S~%" (unify '(sext 32 a) '(sext 32 x) '(a) nil)))

;; a symbol leaf's width bounds CONST-RANGE only where *RANGE-LEAF* gives it (a lane cover's lane
;; variables and the scalars it lifts): a front-end's *UWIDTH-LEAF* alone leaves the range unknown,
;; so no other cover reads a range it never had
(let ((*print-pretty* nil) (six (lambda (x) (and (eq x 'v) 6))))
  (let ((*uwidth-leaf* six))
    (format t "v under *uwidth-leaf* alone: ~S~%" (multiple-value-list (const-range 'v))))
  (let ((*range-leaf* six))
    (format t "v under *range-leaf*: ~S~%" (multiple-value-list (const-range 'v)))
    (format t "(ash 1 v) under *range-leaf*: ~S~%" (multiple-value-list (const-range '(ash 1 v))))))

;; UNIFY's identity of a value read to its low bits: (ldb (byte w 0) v) against a value whose range is
;; within w bits is v itself: a constant, and an expression that the test of the static choice around it
;; bounds (*RANGE-FACTS*, as tile.lisp's COVER-BRANCH binds them: a host's shift reads its count to five
;; bits, the guest's count is below 32 in that branch). Out of range, in the other branch or with no
;; fact: no match
(let ((*print-pretty* nil) (k '(bit-field word 20 6)))
  (format t "unify (ldb (byte 5 0) c) 31: ~S~%" (unify '(ldb (byte 5 0) c) 31 '(c) nil))
  (format t "unify (ldb (byte 5 0) c) 32: ~S~%" (unify '(ldb (byte 5 0) c) 32 '(c) nil))
  (format t "unify (ldb (byte 5 0) c) ~(~S~), no fact: ~S~%" k (unify '(ldb (byte 5 0) c) k '(c) nil))
  (let ((*range-facts* (test-ranges `(< ,k 32) t)))
    (format t "the same where (< k 32) holds: ~S~%" (unify '(ldb (byte 5 0) c) k '(c) nil))
    (format t "(ldb (byte 4 0) c) there: ~S~%" (unify '(ldb (byte 4 0) c) k '(c) nil)))
  (let ((*range-facts* (test-ranges `(< ,k 32) nil)))
    (format t "the same where it does not: ~S~%" (unify '(ldb (byte 5 0) c) k '(c) nil)))
  (format t "an (ldb (byte 5 0) x) is matched as written: ~S~%"
          (unify '(ldb (byte 5 0) c) '(ldb (byte 5 0) x) '(c) nil)))
;; one less than a power of two by a field (a mask of the field's width: the PowerPC's srawi carry): 0 to 2^31 - 1
(let ((*print-pretty* nil) (*field-widths* '((sh . 5))))
  (format t "range of (1- (ash 1 sh)), sh a 5-bit field: ~S~%" (multiple-value-list (const-range '(1- (ash 1 sh))))))
;; a complement of a constant (a vector's alignment mask, (lognot 15)): -16
(let ((*print-pretty* nil))
  (format t "range of (lognot 15): ~S~%" (multiple-value-list (const-range '(lognot 15)))))
