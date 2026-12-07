;;;; ppci386.lisp - the PPU (PowerPC, the Cell's) on IA-32: its coverings with a register as two halves, proved.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair of the PowerPC guest (src/isa/ppc) with the IA-32 host
;;;; (i386.lisp), for the recompiler of src/rec/ppci386*.lisp. The guest
;;;; side is the generic DEFINSN front (front.lisp, GUEST-FRONT: what each
;;;; instruction writes under each of its variants' assumptions, its
;;;; accesses in the host's memory model), as the x86-64 pair
;;;; (ppcx86.lisp) takes it. What is this pair's own is the 32-bit host:
;;;;
;;;;  - a PPU GPR is 64 bits, a host register 32: guest register g is two
;;;;    places, (:reg g) its low half and (:reg (+ 32 g)) its high half (the
;;;;    recompiler's GPR numbers 0-63, the two words of the state's slot),
;;;;    as the VR4300's (mipsi386.lisp, "The VR4300: 64-bit registers in two
;;;;    halves"). What an instruction writes to a GPR, V, is two writes, the
;;;;    low half (wrap 32 V) and the high half (wrap 32 (ash V -32)), each
;;;;    covered on its own; where the prover shows the high half is the low
;;;;    one's sign, it is a (:gpr-then (+ 32 rt)) write, one SAR of the new
;;;;    low half (gen.lisp);
;;;;  - a state slot of 64 bits (XER, LR, CTR, npc) is read as its low word
;;;;    (a leaf (:slot s) is 32 bits here); a write of one is native only
;;;;    where its high word stays what it was (XER's bits are in its low
;;;;    word), else the instruction runs in the interpreter (not described
;;;;    yet: a write of a slot's high word);
;;;;  - memory: the front's accesses, (le-mem n a) and (le-store n a v), at
;;;;    the 32-bit offset a (the PS3's flat map); the recompiler adds guest
;;;;    memory's host address as the displacement (src/rec/emit.lisp,
;;;;    REC-X86-MEM on IA-32).
;;;;
;;;; PPU-I386-SPLIT gives the two halves of a 64-bit expression by exact
;;;; identities of two's complement arithmetic on (hi * 2^32 + lo) [HD13]
;;;; (the carry of a sum is the unsigned compare of the low sum with an
;;;; addend, 2-16); a comparison of 64-bit values is one of their halves
;;;; (the high halves, then the low ones unsigned when they are equal). It
;;;; extends VR4300-SPLIT (mipsi386.lisp) with what the PPU's semantics hold
;;;; (bit fields, DPB, rotates of 32 bits, byte swaps, loads, boolean IFs);
;;;; a form it does not split leaves the instruction to the interpreter. The
;;;; prover checks every plan against the guest's own expression with its
;;;; registers as halves (PROVE-PPU-I386), so a wrong identity here is
;;;; refuted, not emitted.
;;;;
;;;; Covered: the branches (b, bc with CTR's decrement, bclr, bcctr, the
;;;; link forms: npc, LR and CTR are 32-bit, below), the record forms (CR0
;;;; from the result and XER[SO]), the carries of 32-bit sums (XER[CA]:
;;;; addc, adde, addic, addic., subfc, subfe, subfic, addze, addme, subfze,
;;;; subfme) and srawi's, mullw, mulhw and mulhwu (IMUL's and MUL's EDX:
;;;; i386.lisp's (:out form EDX)), slw and srw (a count of 0 to 63 in CL),
;;;; mfspr and mtspr of LR and CTR.
;;;;
;;;; Not covered (the interpreter runs them, called from the block): the
;;;; FPU and VMX (no FPR or VR file in the pair); 64-bit products,
;;;; quotients and shifts (mulld, mulhd, divw, sld, srd, srad, sradi), whose
;;;; high half no plan describes yet; sraw (its count and carry); mfspr and
;;;; mtspr of XER (XER's high word is no plan's); mfcr and mtcrf (mfocrf,
;;;; mtocrf: no variant splits); addic. needs 7 temporaries, the map has 6.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(ppu-i386-tilings dump-ppu-i386-tilings print-ppu-i386 prove-ppu-i386 ppu-i386-split))

  (defparameter *ppu-i386-slots*
    (guest-slots 'isa.ppc::ppu :exclude '(fpscr vscr))
    "the PPU state slots the pair's plans read and write: its DEFREGS and DEFCONTROL's (as the x86-64
     pair's, ppcx86.lisp), each a 32-bit word on this host")

  (defun ppu-i386-slot-width (s)
    (or (cdr (find s *ppu-i386-slots* :key #'car :test #'core::same-name-p)) 64))

  ;; THE PS3'S CODE ADDRESSES ARE 32 BITS. The PS3's effective addresses (its HLE's: lv2 maps a
  ;; process's memory below 4 GiB, src/sys/ps3) are 32 bits, so the slots that hold a code address,
  ;; npc, LR and CTR (a branch's target, bcctr's), have a high word of 0 on this pair: their plans write
  ;; and read the low word only, and the proofs take the high word as 0. A fact of the PS3 pair, not of
  ;; the recompiler (the x86-64 pair, ppcx86.lisp, keeps the 64 bits). CTR as a loop count (bc's
  ;; decrement) is the low word's: a count below 2^32, as the PS3's 32-bit code keeps it.
  (defparameter *ppu-i386-addr-slots* '("NPC" "LR" "CTR")
    "the 64-bit slots whose high word this pair takes as 0 (above)")

  (defun ppu-i386-addr-slot-p (s)
    (member (symbol-name s) *ppu-i386-addr-slots* :test #'string=))

  (defun ppu-i386-hi-slot (s)
    "the leaf of the high word of the 64-bit slot S: a place no emitter loads (the plans may not read it)"
    (list :slot-hi s))

  (defun ppu-i386-uwidth (insn)
    "the leaves' widths in the host's terms: a register half or a slot's word 32 bits, a field its own"
    (lambda (x)
      (cond ((and (consp x) (member (car x) '(:reg :slot))) 32)
            ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
            (t nil))))

  (defun ppu-i386-bits (x)
    "X with the bit forms of core (bits.lisp: BIT-AT, BIT-FIELD, LDB, DPB of a static field) written as
     the shifts and masks they are, and each sum of more than two terms as sums of two: the forms the
     i386 tiles cover"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((keywordp (car x)) x)
          (t (let ((x (cons (car x) (mapcar #'ppu-i386-bits (cdr x)))))
               (cond
                 ((and (eq (car x) 'bit-at) (static-p (third x)))
                  `(logand (ash ,(second x) (- ,(third x))) 1))
                 ((and (eq (car x) 'bit-field) (static-p (third x)) (static-p (fourth x)))
                  `(logand (ash ,(second x) (- ,(third x))) (- (ash 1 ,(fourth x)) 1)))
                 ((and (eq (car x) 'ldb) (consp (second x)) (eq (car (second x)) 'byte) (static-p (second x)))
                  `(logand (ash ,(third x) (- ,(third (second x)))) (- (ash 1 ,(second (second x))) 1)))
                 ((and (eq (car x) 'dpb) (consp (third x)) (eq (car (third x)) 'byte) (static-p (third x)))
                  (let ((n (second (third x))) (p (third (third x))))
                    `(logior (logand ,(fourth x) (- #xFFFFFFFF (ash (- (ash 1 ,n) 1) ,p)))
                             (ash (logand ,(second x) (- (ash 1 ,n) 1)) ,p))))
                 ((and (eq (car x) '+) (> (length x) 3))
                  (ppu-i386-bits `(+ (+ ,(second x) ,(third x)) ,@(cdddr x))))
                 ((and (eq (car x) '-) (> (length x) 3))
                  (ppu-i386-bits `(- (- ,(second x) ,(third x)) ,@(cdddr x))))
                 ;; a halfword's bytes swapped, of a 32-bit half: the word's, shifted down (BSWAP, SHR
                 ;; 16): its high halfword is the low one's bytes swapped
                 ((and (eq (car x) 'bswap) (eql (second x) 16)
                       (not (let ((w (uwidth (third x)))) (and w (<= w 16)))))
                  `(ash (bswap 32 (wrap 32 ,(third x))) -16))
                 (t x))))))

  (defun ppu-i386-normal (x insn)
    "X with the wraps and sign extensions that cannot change it dropped (WIDTH-NORMAL's normal form,
     under the host's leaf widths), its bit forms as shifts and masks (PPU-I386-BITS)"
    (let ((*uwidth-leaf* (ppu-i386-uwidth insn)))
      (let ((y (simp (width-tidy (simp (ppu-i386-bits x))))))
        (loop for z = (simp (width-tidy y)) until (equal z y) do (setq y z))
        ;; and once more after SIMP, which spells some of them back (a halfword's swap)
        (ppu-i386-wraps (ppu-i386-bits y)))))

  (defun ppu-i386-wraps (x &optional outer)
    "X with the low 32 bits a logical operation keeps (OUTER, or an explicit (wrap 32 ...)) taken into
     each of its operands that is wider than 32 bits: the operands of the i386 tiles of AND, OR, XOR and
     NOT are registers of 32 bits, and a wider operand (a shift left) is its own form's (wrap 32 ...)"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((keywordp (car x)) x)
          ((and (eq (car x) 'wrap) (eql (second x) 32) (consp (third x))
                (member (car (third x)) '(logand logior logxor lognot)))
           `(wrap 32 ,(ppu-i386-wraps (third x) t)))
          ((and outer (member (car x) '(logand logior logxor lognot)))
           (cons (car x) (mapcar (lambda (a)
                                   (let ((y (ppu-i386-wraps a t)))
                                     (if (or (static-p y) (let ((w (uwidth y))) (and w (<= w 32)))) y `(wrap 32 ,y))))
                                 (cdr x))))
          ;; a shift left of a value that stays below 2^32 (a CR field's bit into its place): SHL's
          ;; (wrap 32 ...), which does not change it
          ((and (eq (car x) 'ash) (static-p (third x)) (not (static-p (second x)))
                (multiple-value-bind (lo) (const-range (third x)) (and lo (>= lo 0)))
                (let ((w (uwidth x))) (and w (<= w 32))))
           `(wrap 32 (ash ,(ppu-i386-wraps (second x)) ,(third x))))
          (t (cons (car x) (mapcar #'ppu-i386-wraps (cdr x))))))

  (defun ppu-i386-none-p (x)
    "does X need a half no plan can give (a 64-bit product's high half, a slot's high word)?"
    (cond ((atom x) nil)
          ((eq (car x) 'quote) nil)
          ((member (car x) '(:none :slot-hi)) t)
          (t (some #'ppu-i386-none-p x))))

  (defun ppu-i386-split (x)
    "-> the low and high halves (expressions of 32-bit values, not wrapped) of X, a value of the PPU's
     terms (at most 64 bits) whose registers are (:reg f) and slots (:slot s), or nil when X has a form
     this does not split. A half no plan can give is (:none) (header)"
    (labels ((w (e) (zero `(wrap 32 ,e)))
             (zero (e)
               ;; E with the zeros the identities leave dropped: x | 0, x ^ 0 and x + 0 are x, x & 0
               ;; and a shift of 0 are 0
               (cond ((atom e) e)
                     ((eq (car e) 'quote) e)
                     ((keywordp (car e)) e)
                     (t (let ((e (cons (car e) (mapcar #'zero (cdr e)))))
                          (cond ((and (member (car e) '(logior logxor +)) (member 0 (cdr e)))
                                 (let ((rest (remove 0 (cdr e))))
                                   (cond ((null rest) 0) ((null (cdr rest)) (car rest)) (t (cons (car e) rest)))))
                                ((and (eq (car e) 'logand) (member 0 (cdr e))) 0)
                                ((and (eq (car e) 'ash) (eql (second e) 0)) 0)
                                ((and (eq (car e) 'wrap) (eql (third e) 0)) 0)
                                (t e))))))
             (narrow (x)
               ;; :sext when X is a sign-extended value of 32 bits or fewer, :zext when it is below
               ;; 2^32, nil else
               (cond ((static-p x)
                      (multiple-value-bind (lo hi) (const-range x)
                        (cond ((null lo) nil)
                              ((and (>= lo 0) (< hi (ash 1 31))) :both)
                              ((and (>= lo (- (ash 1 31))) (< hi (ash 1 31))) :sext)
                              ((and (>= lo 0) (< hi (ash 1 32))) :zext))))
                     ((atom x) nil)
                     ((and (eq (car x) 'sext) (integerp (second x)) (<= (second x) 32)) :sext)
                     ((and (eq (car x) 'wrap) (integerp (second x)) (< (second x) 32)) :both)
                     ((and (eq (car x) 'wrap) (eql (second x) 32)) :zext)
                     ((member (car x) '(b2i bit-at)) :both)
                     ((and (eq (car x) 'sext) (eql (second x) 64)) (narrow (third x)))
                     (t nil)))
             (signed-p (x)
               (or (and (consp x) (eq (car x) 'sext))
                   (and (static-p x) (multiple-value-bind (lo) (const-range x) (and lo (< lo 0))))))
             (bool (c)
               ;; a test as a 32-bit value, 0 or 1; nil when it has a form this does not split
               (cond
                 ((eq c t) 1)
                 ((null c) 0)
                 ((static-p c) `(b2i ,c))
                 ((atom c) nil)
                 ((eq (car c) 'not) (let ((a (bool (second c)))) (and a `(logxor ,a 1))))
                 ((and (eq (car c) 'if) (= (length c) 4))
                  (destructuring-bind (p q r) (cdr c)
                    (if (static-p p)
                        (let ((a (bool q)) (b (bool r))) (and a b `(if ,p ,a ,b)))
                        (let ((a (bool p)) (b (bool q)) (d (bool r)))
                          (and a b d
                               (cond ((or (eq q t) (equal q p)) `(logior ,a ,d))
                                     ((null r) `(logand ,a ,b))
                                     (t `(logior (logand ,a ,b) (logand (logxor ,a 1) ,d)))))))))
                 ;; a comparison of a static choice of values (CMP's L: 64 or 32 bits): the choice of
                 ;; comparisons, each of values of one width
                 ((and (member (car c) '(< > <= >= = /=)) (= (length c) 3)
                       (some (lambda (a) (and (consp a) (eq (car a) 'if) (= (length a) 4) (static-p (second a))))
                             (cdr c)))
                  (let* ((k (if (and (consp (second c)) (eq (car (second c)) 'if) (static-p (second (second c)))) 1 2))
                         (a (nth k c)))
                    (flet ((with (v) (let ((d (copy-list c))) (setf (nth k d) v) d)))
                      (bool `(if ,(second a) ,(with (third a)) ,(with (fourth a)))))))
                 ((eq (car c) 'and) (let ((xs (mapcar #'bool (cdr c)))) (and (every #'identity xs) `(logand ,@xs))))
                 ((eq (car c) 'or) (let ((xs (mapcar #'bool (cdr c)))) (and (every #'identity xs) `(logior ,@xs))))
                 ((and (member (car c) '(= /=)) (= (length c) 3))
                  (let ((sa (split (second c))) (sb (split (third c))))
                    (when (and sa sb (not (ppu-i386-none-p (list sa sb))))
                      (if (and (narrow (second c)) (narrow (third c))
                               (or (eq (narrow (second c)) (narrow (third c)))
                                   (member :both (list (narrow (second c)) (narrow (third c))))))
                          `(b2i (,(car c) ,(w (first sa)) ,(w (first sb))))
                          (if (eq (car c) '=)
                              `(logand (b2i (= ,(w (first sa)) ,(w (first sb)))) (b2i (= ,(w (second sa)) ,(w (second sb)))))
                              `(logior (b2i (/= ,(w (first sa)) ,(w (first sb)))) (b2i (/= ,(w (second sa)) ,(w (second sb))))))))))
                 ((and (eq (car c) '>) (= (length c) 3)) (bool `(< ,(third c) ,(second c))))
                 ((and (eq (car c) '<=) (= (length c) 3)) (let ((x (bool `(< ,(third c) ,(second c))))) (and x `(logxor ,x 1))))
                 ((and (eq (car c) '>=) (= (length c) 3)) (let ((x (bool `(< ,(second c) ,(third c))))) (and x `(logxor ,x 1))))
                 ((and (eq (car c) '<) (= (length c) 3)) (lt (second c) (third c)))
                 (t nil)))
             (lt (a b)
               (let* ((na (narrow a)) (nb (narrow b))
                      (signed (or (signed-p a) (signed-p b)))
                      (sa (split a)) (sb (split b)))
                 (when (and sa sb (not (ppu-i386-none-p (list sa sb))))
                   (cond
                     ;; both of 32 bits, signed or not: one compare of the low halves
                     ((and na nb (member na '(:sext :both)) (member nb '(:sext :both)) signed)
                      `(b2i (< (sext 32 ,(w (first sa))) (sext 32 ,(w (first sb))))))
                     ((and na nb (member na '(:zext :both)) (member nb '(:zext :both)))
                      `(b2i (< ,(w (first sa)) ,(w (first sb)))))
                     ;; a signed compare of a value that may pass 2^63 is no compare of halves
                     ((and signed (or (and (not (signed-p a)) (not na)) (and (not (signed-p b)) (not nb)))) nil)
                     (t
                      (destructuring-bind (al ah bl bh) (list (w (first sa)) (w (second sa)) (w (first sb)) (w (second sb)))
                        `(logior (b2i ,(if signed `(< (sext 32 ,ah) (sext 32 ,bh)) `(< ,ah ,bh)))
                                 (logand (b2i (= ,ah ,bh)) ,(if (eql bl 0) 0 `(b2i (< ,al ,bl)))))))))))
             (range-in (k lo-ok hi-ok)
               ;; is static K's range within [LO-OK, HI-OK]?
               (multiple-value-bind (lo hi) (const-range k)
                 (and lo (>= lo lo-ok) (<= hi hi-ok))))
             (split (x)
               (cond
                 ((and (consp x) (eq (car x) :reg))
                  (list `(wrap 32 ,x) `(wrap 32 (:reg (+ 32 ,(second x))))))
                 ((and (consp x) (eq (car x) :slot))
                  (if (or (<= (ppu-i386-slot-width (second x)) 32) (ppu-i386-addr-slot-p (second x)))
                      (list x 0)
                      (list `(wrap 32 ,x) (ppu-i386-hi-slot (second x)))))
                 ((static-p x)
                  (multiple-value-bind (lo hi) (const-range x)
                    (list (w x) (cond ((and lo (>= lo 0) (< hi (ash 1 32))) 0)
                                      ((and lo (>= lo (- (ash 1 31))) (< hi 0)) #xFFFFFFFF)
                                      ((and lo (>= lo (- (ash 1 31))) (< hi (ash 1 31)))
                                       (w `(ash (sext 32 ,(w x)) -31)))
                                      (t (w `(ash ,x -32)))))))
                 ((atom x) nil)
                 ((and (eq (car x) 'wrap) (eql (second x) 64)) (split (third x)))
                 ((and (eq (car x) 'sext) (eql (second x) 64)) (split (third x)))
                 ((and (eq (car x) 'wrap) (integerp (second x)) (<= (second x) 32))
                  (let ((a (split (third x)))) (and a (list (zero `(wrap ,(second x) ,(first a))) 0))))
                 ((and (eq (car x) 'sext) (integerp (second x)) (< (second x) 32))
                  (let ((a (split (third x))))
                    (and a (let ((lo (w `(sext ,(second x) ,(first a)))))
                             (list lo (w `(ash (sext 32 ,lo) -31)))))))
                 ((and (eq (car x) 'sext) (eql (second x) 32))
                  (let ((a (split (third x))))
                    (and a (list (w (first a)) (w `(ash (sext 32 ,(w (first a))) -32))))))
                 ((member (car x) '(logand logior logxor))
                  (let ((parts (mapcar #'split (cdr x))))
                    (and (every #'identity parts)
                         (list (cons (car x) (mapcar #'first parts)) (cons (car x) (mapcar #'second parts))))))
                 ((eq (car x) 'lognot)
                  (let ((a (split (second x)))) (and a (list (w `(lognot ,(first a))) (w `(lognot ,(second a)))))))
                 ((and (eq (car x) '+) (> (length x) 3))
                  (split `(+ (+ ,(second x) ,(third x)) ,@(cdddr x))))
                 ((and (eq (car x) '+) (= (length x) 3))
                  (let ((a (split (second x))) (b (split (third x))))
                    (when (and a b)
                      (let ((lo (w `(+ ,(w (first a)) ,(w (first b))))))
                        (list lo (w `(+ ,(w (second a)) ,(w (second b)) (b2i (< ,lo ,(w (first a)))))))))))
                 ((and (eq (car x) '-) (= (length x) 2)) (split `(- 0 ,(second x))))
                 ((and (eq (car x) '-) (= (length x) 3))
                  (let ((a (split (second x))) (b (split (third x))))
                    (when (and a b)
                      (list (w `(- ,(w (first a)) ,(w (first b))))
                            (w `(- ,(w (second a)) ,(w (second b)) (b2i (< ,(w (first a)) ,(w (first b))))))))))
                 ;; a product: its low half is the halves' low product; of two values of 32 bits both
                 ;; signed or both unsigned, its high half is the high half of the 32 x 32 product
                 ;; (IMUL's or MUL's EDX: i386.lisp's (:out form EDX)); else no plan's
                 ((and (eq (car x) '*) (= (length x) 3))
                  (let ((a (split (second x))) (b (split (third x)))
                        (na (narrow (second x))) (nb (narrow (third x))))
                    (and a b
                         (let ((lo (w `(* ,(w (first a)) ,(w (first b))))))
                           (list lo
                                 (cond ((and (member na '(:sext :both)) (member nb '(:sext :both))
                                             (or (eq na :sext) (eq nb :sext)))
                                        (w `(ash (wrap 64 (* (sext 32 ,(w (first a))) (sext 32 ,(w (first b))))) -32)))
                                       ((and (member na '(:zext :both)) (member nb '(:zext :both)))
                                        (w `(ash (* ,(w (first a)) ,(w (first b))) -32)))
                                       (t '(:none))))))))
                 ;; a 32-bit value shifted by a count in a register (SLW, SRW: 0 to 63): SHL or SHR by
                 ;; CL, which takes the count's low 5 bits, and 0 for a count of 32 or more (the mask of
                 ;; the count's bit 5); its high half is no plan's (the guests' writes take the low)
                 ((and (eq (car x) 'ash) (not (static-p (third x)))
                       (let ((wy (uwidth (second x)))) (and wy (<= wy 32)))
                       (let ((n (if (and (consp (third x)) (eq (car (third x)) '-) (= (length (third x)) 2))
                                    (second (third x)) (third x))))
                         (multiple-value-bind (lo hi) (const-range n) (and lo (>= lo 0) (< hi 64)))))
                  (let* ((right (and (consp (third x)) (eq (car (third x)) '-) (= (length (third x)) 2)))
                         (n (if right (second (third x)) (third x)))
                         (a (split (second x))) (c (split n)))
                    (when (and a c)
                      (let ((cnt `(logand ,(w (first c)) 31)))
                        (list (w `(logand ,(w `(ash ,(w (first a)) ,(if right `(- ,cnt) cnt)))
                                          ,(w `(- 0 (b2i (< ,(w (first c)) 32))))))
                              (if right 0 '(:none)))))))
                 ;; a 32-bit signed value shifted right by 0 to 31: SAR of its low half, the high half
                 ;; its sign (SRAWI)
                 ((and (eq (car x) 'ash) (static-p (third x)) (consp (second x)) (eq (car (second x)) 'sext)
                       (integerp (second (second x))) (<= (second (second x)) 32)
                       (multiple-value-bind (lo hi) (const-range (third x)) (and lo (>= lo -31) (<= hi 0))))
                  (let ((a (split (second x))))
                    (when a
                      (let ((lo (w `(ash (sext 32 ,(w (first a))) ,(third x)))))
                        (list lo (w `(ash (sext 32 ,lo) -31)))))))
                 ((and (eq (car x) 'ash) (static-p (third x)))
                  (let* ((k (third x)) (y (second x))
                         (signed (and (consp y) (eq (car y) 'sext)))
                         (a (split y)))
                    (when a
                      (destructuring-bind (al ah) (list (w (first a)) (w (second a)))
                        (let ((h (if signed `(sext 32 ,ah) ah)))
                          (flet ((case4 (left-lt left-ge right-gt right-le)
                                   (multiple-value-bind (lo hi)
                                       (if (and (consp k) (eq (car k) '-) (= (length k) 2))
                                           (multiple-value-bind (l h) (const-range (second k))
                                             (and l (values (- h) (- l))))
                                           (const-range k))
                                     (cond ((and lo (>= lo 0) (< hi 32)) left-lt)
                                           ((and lo (>= lo 32)) left-ge)
                                           ((and lo (> lo -32) (<= hi 0)) right-gt)
                                           ((and lo (<= hi -32)) right-le)
                                           (t `(if (>= ,k 0)
                                                   (if (< ,k 32) ,left-lt ,left-ge)
                                                   (if (> ,k -32) ,right-gt ,right-le)))))))
                            (list (case4 (w `(ash ,al ,k)) 0
                                         (w `(logior (ash ,al ,k) (ash ,ah (+ 32 ,k)))) (w `(ash ,h (+ 32 ,k))))
                                  (case4 (w `(logior (ash ,ah ,k) (ash ,al (- ,k 32)))) (w `(ash ,al (- ,k 32)))
                                         (w `(ash ,h ,k)) (w `(ash ,h -32))))))))))
                 ;; a carry out of an n-bit sum (XER[CA]): the unsigned compare of the sum with an
                 ;; addend [HD13] 2-16, and with a carry in (0 or 1) the carry of either of the two
                 ;; sums (they cannot both carry); a signed overflow: the sign of (a ^ s) & (b ^ s)
                 ;; [HD13] 2-13
                 ((and (eq (car x) 'carry-out) (member (second x) '(32 64)))
                  (destructuring-bind (n a b &optional (c 0)) (cdr x)
                    (let* ((a1 `(wrap ,n ,a)) (s1 `(wrap ,n (+ ,a1 (wrap ,n ,b)))))
                      (split (if (eql c 0)
                                 `(b2i (< ,s1 ,a1))
                                 `(logior (b2i (< ,s1 ,a1)) (b2i (< (wrap ,n (+ ,s1 ,c)) ,s1))))))))
                 ((and (eq (car x) 'add-overflow) (member (second x) '(32 64)))
                  (destructuring-bind (n a b &optional (c 0)) (cdr x)
                    (let ((s `(wrap ,n (+ ,a ,b ,c))))
                      (split `(bit-at (logand (logxor (wrap ,n ,a) ,s) (logxor (wrap ,n ,b) ,s)) ,(- n 1))))))
                 ((eq (car x) 'b2i)
                  (let ((c (bool (second x)))) (and c (list c 0))))
                 ((and (eq (car x) 'if) (= (length x) 4))
                  (let ((a (split (third x))) (b (split (fourth x))))
                    (when (and a b)
                      (if (static-p (second x))
                          (list `(if ,(second x) ,(first a) ,(first b)) `(if ,(second x) ,(second a) ,(second b)))
                          (let ((c (bool (second x))))
                            (and c (list `(if (/= ,c 0) ,(first a) ,(first b))
                                         `(if (/= ,c 0) ,(second a) ,(second b)))))))))
                 ;; a bit or field within one half
                 ((and (member (car x) '(bit-at)) (static-p (third x)))
                  (let ((a (split (second x))) (k (third x)))
                    (when a
                      (cond ((range-in k 0 31) (list `(bit-at ,(w (first a)) ,k) 0))
                            ((range-in k 32 63) (list `(bit-at ,(w (second a)) (- ,k 32)) 0))))))
                 ((and (eq (car x) 'bit-field) (static-p (third x)) (static-p (fourth x)))
                  (let ((a (split (second x))) (p (third x)) (n (fourth x)))
                    (when a
                      (cond ((range-in `(+ ,p ,n) 0 32) (list `(bit-field ,(w (first a)) ,p ,n) 0))
                            ((range-in p 32 63) (list `(bit-field ,(w (second a)) (- ,p 32) ,n) 0))))))
                 ((and (eq (car x) 'ldb) (consp (second x)) (eq (car (second x)) 'byte))
                  (split `(bit-field ,(third x) ,(third (second x)) ,(second (second x)))))
                 ((and (eq (car x) 'dpb) (consp (third x)) (eq (car (third x)) 'byte)
                       (static-p (second (third x))) (static-p (third (third x))))
                  (let ((v (split (second x))) (y (split (fourth x)))
                        (n (second (third x))) (p (third (third x))))
                    (when (and v y)
                      (cond ((range-in `(+ ,p ,n) 0 32)
                             (list `(dpb ,(w (first v)) (byte ,n ,p) ,(w (first y))) (second y)))
                            ((range-in p 32 63)
                             (list (first y) `(dpb ,(w (first v)) (byte ,n (- ,p 32)) ,(w (second y)))))))))
                 ;; a rotate of 32 bits reads the low half
                 ((and (eq (car x) 'rotl) (eql (second x) 32))
                  (let ((a (split (third x)))) (and a (list `(rotl 32 ,(w (first a)) ,(fourth x)) 0))))
                 ((and (eq (car x) 'bswap) (member (second x) '(16 32)))
                  (let ((a (split (third x)))) (and a (list `(bswap ,(second x) ,(zero `(wrap ,(second x) ,(first a)))) 0))))
                 ((and (eq (car x) 'bswap) (eql (second x) 64))
                  (let ((a (split (third x))))
                    (and a (list `(bswap 32 ,(w (second a))) `(bswap 32 ,(w (first a)))))))
                 ;; a load at a 32-bit offset: a doubleword is two words, the lower address the low
                 ;; half (little-endian, as the host reads it; the guest's swap is BSWAP 64 above)
                 ((and (eq (car x) 'le-mem) (member (second x) '(8 16 32)))
                  (let ((a (split (third x)))) (and a (list `(le-mem ,(second x) ,(w (first a))) 0))))
                 ((and (eq (car x) 'le-mem) (eql (second x) 64))
                  (let ((a (split (third x))))
                    (and a (list `(le-mem 32 ,(w (first a))) `(le-mem 32 ,(w `(+ ,(w (first a)) 4)))))))
                 (t nil))))
      (let ((h (split x))) (and h (mapcar #'zero h)))))

  (defun ppu-i386-sext-p (insn e)
    "is the high half of E, a value PPU instruction INSN writes, its low half's sign, for every value of
     the registers and fields (proved)?"
    (eq (car (prove-same `(wrap 32 (ash (wrap 64 ,e) -32)) `(wrap 32 (ash (sext 32 (wrap 32 ,e)) -32))
                         :fields (guest-field-widths 'isa.ppc::ppu insn)
                         :slots *ppu-i386-slots* :isa 'isa.ppc::ppu))
        :proved))

  (defun ppu-i386-writes (insn effects)
    "-> EFFECTS ((target . expr) ..., the front's, in the host's memory model) of PPU instruction INSN as
     this host's writes, each register a pair of halves (header); nil when one does not split"
    (let ((out nil))
      (dolist (e effects (nreverse out))
        (let* ((target (car e)) (v (cdr e)) (halves nil))
          (case (car target)
            (:gpr
             (setq halves (ppu-i386-split v))
             (unless (and halves (not (ppu-i386-none-p halves))) (return nil))
             (let ((f (second target)))
               (push (cons target (ppu-i386-normal `(wrap 32 ,(first halves)) insn)) out)
               (push (if (ppu-i386-sext-p insn v)
                         (cons (list :gpr-then `(+ 32 ,f))
                               (ppu-i386-normal `(wrap 32 (ash (sext 32 (wrap 32 (:reg ,f))) -31)) insn))
                         (cons (list :gpr `(+ 32 ,f)) (ppu-i386-normal `(wrap 32 ,(second halves)) insn)))
                     out)))
            (:slot
             (setq halves (ppu-i386-split v))
             (unless (and halves (not (ppu-i386-none-p (first halves)))) (return nil))
             ;; a slot of 64 bits: native where its high word is what it was
             ;; (a code address's slot: its low word only, the PS3's 32-bit addresses, above)
             (unless (or (<= (third target) 32) (ppu-i386-addr-slot-p (second target))
                         (equal (second halves) (ppu-i386-hi-slot (second target))))
               (return nil))
             (push (cons target (ppu-i386-normal `(wrap 32 ,(first halves)) insn)) out))
            (:store
             (unless (and (consp v) (eq (car v) 'le-store) (member (second v) '(8 16 32))) (return nil))
             (let ((a (ppu-i386-split (third v))) (d (ppu-i386-split (fourth v))))
               (unless (and a d (not (ppu-i386-none-p (list (first a) (first d))))) (return nil))
               (push (cons target (list 'le-store (second v) (ppu-i386-normal `(wrap 32 ,(first a)) insn)
                                        (ppu-i386-normal `(wrap ,(second v) ,(first d)) insn)))
                     out)))
            (t (return nil)))))))

  (defun ppu-i386-front ()
    "the front for SEARCH-VARIANTS: GUEST-FRONT's items (no FPR or VR file: the FPU and VMX are not this
     pair's), each write split into halves; an item with a write that does not split is left out"
    (let ((front (guest-front 'isa.ppc::ppu (isel-host :i386) :slots *ppu-i386-slots* :files nil
                              :extra-readers *ppu-extra-readers* :fpr-compat t)))
      (lambda (insn)
        (loop for (assume effects guards) in (ppu-i386-choices insn (funcall front insn))
              for writes = (ppu-i386-writes insn effects)
              when writes collect (list assume writes guards)))))

  (defun ppu-i386-fold (x)
    "X with its tests of constants decided and the choices they make taken"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((and (member (car x) '(1- 1+)) (= (length x) 2))
           (ppu-i386-fold `(,(if (eq (car x) '1-) '- '+) ,(second x) 1)))
          ;; a nonnegative static value shifted right past its bits: 0 (SRAWI's mask of the high word)
          ((and (eq (car x) 'ash) (integerp (third x)) (< (third x) 0) (static-p (second x))
                (multiple-value-bind (lo hi) (const-range (ppu-i386-fold (second x)))
                  (and lo (>= lo 0) (< hi (ash 1 (- (third x)))))))
           0)
          ;; a static value its range gives exactly
          ((and (static-p x) (not (eq (car x) 'quote))
                (multiple-value-bind (lo hi) (const-range x) (and lo (= lo hi))))
           (const-range x))
          (t (let ((x (cons (car x) (mapcar #'ppu-i386-fold (cdr x)))))
               (cond ((and (eq (car x) '=) (= (length x) 3) (integerp (second x)) (integerp (third x)))
                      (= (second x) (third x)))
                     ;; a comparison of a field with a constant its range decides (SRAWI's SH >= 64)
                     ((and (member (car x) '(< <= > >=)) (= (length x) 3) (static-p (second x)) (static-p (third x))
                           (const-range (second x)) (const-range (third x)))
                      (multiple-value-bind (l1 h1) (const-range (second x))
                        (multiple-value-bind (l2 h2) (const-range (third x))
                          (cond ((and (funcall (car x) l1 l2) (funcall (car x) l1 h2)
                                      (funcall (car x) h1 l2) (funcall (car x) h1 h2))
                                 t)
                                ((not (or (funcall (car x) l1 l2) (funcall (car x) l1 h2)
                                          (funcall (car x) h1 l2) (funcall (car x) h1 h2)))
                                 nil)
                                (t x)))))
                     ((and (eq (car x) 'if) (= (length x) 4) (member (second x) '(t nil)))
                      (if (second x) (third x) (fourth x)))
                     (t x))))))

  (defun ppu-i386-choices (insn items)
    "ITEMS (the front's: (assume effects guards) ...) with each one-bit field that a write tests and
     the assumption does not give (CMP's L: a 64-bit or a 32-bit compare) given, 0 and 1: an item each,
     its writes of one width (the pair's tiles have no choice of a field's value inside a write), the
     value in the assumption (the proof's) and in a guard (the emitter's test); and
     each bit of a wider field a write tests (BC's BO: decrement CTR, test it, test a CR bit) the same
     way, as a guard of the variant (its assumption is of whole fields)"
    (let ((widths (guest-field-widths 'isa.ppc::ppu insn)))
      (labels ((tested (x acc)
                 (cond ((atom x) acc)
                       ((and (eq (car x) '=) (= (length x) 3) (symbolp (second x))
                             (eql (cdr (assoc (second x) widths)) 1) (integerp (third x)))
                        (adjoin (second x) acc))
                       (t (tested (cdr x) (tested (car x) acc)))))
               (bit-tested (x)
                 ;; a (bit-at F k) of a field F wider than a bit, K a constant
                 (cond ((atom x) nil)
                       ((and (eq (car x) 'bit-at) (symbolp (second x))
                             (let ((w (cdr (assoc (second x) widths)))) (and w (> w 1)))
                             (integerp (simp (third x))))
                        x)
                       (t (or (bit-tested (car x)) (bit-tested (cdr x))))))
               (if-tested (x)
                 ;; the test of a static choice that names a field (MFSPR's SPR), not the pc
                 (cond ((atom x) nil)
                       ((and (eq (car x) 'if) (= (length x) 4) (consp (second x)) (static-p (second x))
                             (not (member 'pc (flatten-leaves (second x)) :test #'core::same-name-p))
                             (intersection (flatten-leaves (second x)) (mapcar #'car widths)))
                        (second x))
                       (t (or (if-tested (car x)) (if-tested (cdr x))))))
               (flatten-leaves (x)
                 (cond ((symbolp x) (list x)) ((atom x) nil)
                       (t (append (flatten-leaves (car x)) (flatten-leaves (cdr x))))))
               (given (effects test v)
                 (mapcar (lambda (e) (cons (car e) (ppu-i386-fold (subst v test (cdr e) :test #'equal))))
                         effects)))
        (loop for item0 in items
              for item = (list* (first item0)
                                (mapcar (lambda (e) (cons (car e) (ppu-i386-fold (cdr e)))) (second item0))
                                (cddr item0))
              append (destructuring-bind (assume effects &optional guards &rest more) item
                       (let* ((f (find-if-not (lambda (f) (assoc f assume)) (tested effects nil)))
                              (b (and (null f) (bit-tested effects)))
                              (q (and (null f) (null b) (if-tested effects))))
                         (cond
                           (f (ppu-i386-choices
                               insn
                               (loop for v in '(0 1)
                                     ;; the assumption is the proof's, the guard the emitter's test
                                     collect (let ((g `(= ,f ,v)) (old guards))
                                               (list* (cons (cons f v) assume) (given effects f v)
                                                      (if (functionp old)
                                                          (lambda () (append (funcall old) (list g)))
                                                          (append old (list g)))
                                                      more)))))
                           (b (ppu-i386-choices
                               insn
                               (loop for v in '(0 1)
                                     collect (let ((g `(= (logand (ash ,(second b) ,(- (simp (third b)))) 1) ,v))
                                                   (old guards))
                                               (list* assume (given effects b v)
                                                      (if (functionp old)
                                                          (lambda () (append (funcall old) (list g)))
                                                          (append old (list g)))
                                                      more)))))
                           (q (ppu-i386-choices
                               insn
                               (loop for v in '(t nil)
                                     collect (let ((g (if v q `(not ,q))) (old guards))
                                               (list* assume (given effects q v)
                                                      (if (functionp old)
                                                          (lambda () (append (funcall old) (list g)))
                                                          (append old (list g)))
                                                      more)))))
                           (t (list item)))))))))

  (defun ppu-i386-search (&optional names)
    "(name variant ...) of each PPU instruction (of NAMES, or all) with a variant the build model's
     tiles cover; the instructions searched in WORKER-COUNT workers at once"
    (let ((host (isel-host :i386)))
      (with-isel-host (host)
        (let* ((all (funcall (host-entry host :tiles)))
               (*tile-source* (lambda () (remove-if (lambda (tl) (getf tl :traps)) all)))
               (*static-p* #'static-p)
               (*pure-fns* (ppu-readers))
               (front (ppu-i386-front))
               (todo (remove-if-not (lambda (i) (or (null names) (member (insn-name i) names)))
                                    (isa-insn-list 'isa.ppc::ppu))))
          (remove-if-not
           #'cdr
           (worker-map (lambda (insn)
                         (let* ((*field-widths* (guest-field-widths 'isa.ppc::ppu insn))
                                (*uwidth-leaf* (ppu-i386-uwidth insn)))
                           (cons (insn-name insn)
                                 (search-variants insn front (normal-cover-strategy *field-widths*)))))
                       todo
                       :what "the ppu -> i386 plan search"
                       :name #'insn-name))))))

  (defvar *ppu-i386-tilings* nil
    "the plans, when a build computed them before (<build>/gen/ppci386pl.lisp, cmake/isplans.cmake:
     the kit's emitters do not search again)")

  (defun ppu-i386-tilings ()
    "PPU-I386-SEARCH's result, from the build's file when there is one; without the instructions the
     environment's KIT_PPU_I386_SKIP names (lower case, spaces between: a bisect of the recompiled
     instructions; remove kit.c first, ninja does not see the environment)"
    (let ((ts (or *ppu-i386-tilings* (pair-search "PPU -> i386" #'ppu-i386-search)))
          (skip (%getenv-safe "KIT_PPU_I386_SKIP")))
      (if (and skip (> (length skip) 0))
          (remove-if (lambda (e) (search (concatenate 'string " " (string-downcase (symbol-name (car e))) " ")
                                         (concatenate 'string " " skip " ")))
                     ts)
          ts)))

  (defun dump-ppu-i386-tilings ()
    "print the plans as a file that sets *ppu-i386-tilings* (every symbol with its package)"
    (let ((ts (ppu-i386-search)) (*print-pretty* nil))
      (format t ";;;; ppci386pl.lisp - the PPU -> i386 plans of this build (cmake/isplans.cmake). GENERATED.~%")
      (format t "(in-package :isel)~%")
      (let ((*package* (find-package :keyword)))
        (format t "(setq isel::*ppu-i386-tilings* '")
        (prin1 ts)
        (format t ")~%"))))

  ;; ---- the proof --------------------------------------------------------------------

  (defun ppu-i386-halves (insn)
    "((guest leaf) . its value from its halves) for each register field of INSN and each 64-bit slot:
     the proof's view of the guest's state. A slot's high word is the slot (:slot S-HI)"
    (append
     (loop for f in (insn-fields insn)
           collect (cons (list :reg (first f))
                         `(logior (wrap 32 (:reg ,(first f))) (ash (wrap 32 (:reg (+ 32 ,(first f)))) 32))))
     (loop for (s . width) in *ppu-i386-slots*
           when (> width 32)
             collect (cons (list :slot s)
                           (if (ppu-i386-addr-slot-p s)
                               `(wrap 32 (:slot ,s)) ; its high word 0: the PS3's 32-bit addresses
                               `(logior (wrap 32 (:slot ,s)) (ash (wrap 32 (:slot ,(ppu-i386-hi-name s))) 32)))))))

  (defun ppu-i386-hi-name (s) (intern (format nil "~A-HI" (symbol-name s)) :isel))

  (defun ppu-i386-proof-slots ()
    (append *ppu-i386-slots*
            (loop for (s . width) in *ppu-i386-slots* when (> width 32) collect (cons (ppu-i386-hi-name s) 32))))

  (defun prove-ppu-i386-variant (name variant)
    "-> (:proved) or the status of the first write of VARIANT (cost guards writes assume) of PPU
     instruction NAME not proved equal to its half of what the instruction writes (the front's
     expression, in the host's memory model, under the variant's assumptions), the registers and 64-bit
     slots as halves"
    (destructuring-bind (cost guards writes assume) variant
      (declare (ignore cost))
      (let* ((host (isel-host :i386))
             (insn (find-insn 'isa.ppc::ppu name))
             (fields (guest-field-widths 'isa.ppc::ppu insn))
             (*field-widths* fields)
             (*pure-fns* (ppu-readers))
             (slots (ppu-i386-proof-slots))
             (effects (guest-effects 'isa.ppc::ppu insn assume :host host :slots *ppu-i386-slots* :files nil
                                     :extra-readers *ppu-extra-readers* :fpr-compat t))
             ;; the variant's guards too: a bit of a field it was searched for (PPU-I386-CHOICES)
             (pin `(and ,@(mapcar (lambda (a) `(= ,(car a) ,(cdr a))) assume) ,@guards))
             (halves (ppu-i386-halves insn)))
        (if (eq effects :fail)
            (list :unsupported "symexec gives no writes")
            (or (loop for (target . plan) in writes
                      for e = (cdr (find-if (lambda (x)
                                               (let ((tg (car x)))
                                                 (or (equal tg target)
                                                     (and (eq (car tg) :gpr) (member (car target) '(:gpr :gpr-then))
                                                          (equal `(+ 32 ,(second tg)) (second target))))))
                                             effects))
                      for v = (sublis halves e :test #'equal)
                      for p = (catch 'unprovable (host-plan-expr plan host))
                      for r = (cond
                                ((null e) (list :unsupported (format nil "no write of ~S" target)))
                                ((and (consp p) (eq (car p) :unsupported)) p)
                                ((eq (car target) :store)
                                 (prove-store-same v (funcall (host-entry host :operand) :effect p)
                                                   :fields fields :slots slots :assume pin :isa 'isa.ppc::ppu
                                                   :reg-width 32))
                                (t
                                 (let* ((x (funcall (host-entry host :operand) :i64 p))
                                        (got (if (eq (car target) :gpr-then)
                                                 (subst `(wrap 32 ,v) (list :reg (second (car (find :gpr effects :key #'caar))))
                                                        x :test #'equal)
                                                 x))
                                        (high (and (member (car target) '(:gpr :gpr-then)) (consp (second target))))
                                        (want (if high `(wrap 32 (ash (wrap 64 ,v) -32)) `(wrap 32 ,v))))
                                   (prove-same want `(wrap 32 ,got) :fields fields :slots slots :assume pin
                                                                    :isa 'isa.ppc::ppu))))
                      unless (eq (car r) :proved) return (append r (list target)))
                ;; a 64-bit slot written: its high word stays
                (loop for (target) in writes
                      when (and (eq (car target) :slot) (> (third target) 32)
                                 (not (ppu-i386-addr-slot-p (second target))))
                        do (let* ((e (cdr (assoc target effects :test #'equal)))
                                  (s (second target))
                                  (r (prove-same `(wrap 32 (ash (wrap 64 ,(sublis halves e :test #'equal)) -32))
                                                 `(wrap 32 (:slot ,(ppu-i386-hi-name s)))
                                                 :fields fields :slots slots :assume pin :isa 'isa.ppc::ppu)))
                             (unless (eq (car r) :proved) (return (append r (list target :high))))))
                (list :proved))))))

  (defun prove-ppu-i386 (&optional (tilings (ppu-i386-tilings)))
    "((name status) ...): every variant of TILINGS proved (PROVE-PPU-I386-VARIANT)"
    (with-isel-host ((isel-host :i386))
      (loop for (name . variants) in tilings
            append (loop for v in variants
                         collect (list name (prove-ppu-i386-variant name v))))))

  (defun print-ppu-i386 (&optional names)
    "the cheapest variant of every PPU instruction (of NAMES) the build model's tiles cover, its writes'
     plans, each variant proved; the counts"
    (let* ((ts (if names (ppu-i386-search names) (ppu-i386-tilings))) (*print-pretty* nil)
           (proved 0) (failed 0))
      (format t "ppu -> i386 (~(~A~), cost model ~(~A~)), registers as 32-bit halves~%"
              (isa.i386::i386-model) *cost-cpu*)
      (dolist (x ts)
        (let ((v (second x)))
          (format t "~(~A~) [~D] ~D variants~@[ when~{ ~(~A~)~}~]~%" (first x) (first v) (length (cdr x)) (second v))
          (dolist (w (third v))
            (format t "  ~(~S~):~{ ~(~A~)~}~%" (car w) (plan-ssa (cdr w))))))
      (dolist (r (prove-ppu-i386 ts))
        (if (eq (car (second r)) :proved)
            (incf proved)
            (progn (incf failed) (format t "not proved: ~(~A~) ~S~%" (first r) (second r)))))
      (format t "ppu -> i386: ~D instructions covered, ~D variants proved, ~D not~%" (length ts) proved failed))))
