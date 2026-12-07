;; A64 recompiled (src/rec/a64x86.lisp) against its interpreter: random
;; programs of straight code run by a64-run and by rec-run from the same
;; state must end in the same state, with the same instructions counted.
;; Lowered to C (tests/rec/tests.cmake) the blocks are real x86-64 code,
;; reading and writing the wide space at its base.
;;
;; The programs: the instructions with plans (REC-COVERED-NAMES), forward
;; branches of 1 to 4 words (B, B.cond, BL, CBZ, CBNZ, TBZ, TBNZ), and others
;; the blocks call the interpreter for; the loads and stores at X28 (unsigned
;; offsets) or X27 (post-indexed), which hold the data's address and which no
;; instruction writes but the post-indexed X27; random register fields (31,
;; the zero register or the SP, among them, and equal fields), random
;; immediates, random flags. Each program ends with a BRK, which stops both
;; runs with the pc on it. Each runs whole, again through the cells its
;; first run filled (linked blocks), and with a budget that cuts blocks.
(in-package :rec)

(defconstant +org+ #x8000000 "the code's address")
(defconstant +data+ #x9000000 "the data's address (X28, X27)")
(defconstant +nrandom+ 40)
(defconstant +rlen+ 48)
(defconstant +none+ #xFFFFFFFFFFFFFFFF "no stop address")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *seed* 20261207)
  (defun lcg (n)
    "a deterministic pseudo-random integer below N (the same in every Lisp)"
    (setq *seed* (ldb (byte 64 0) (+ (* *seed* 6364136223846793005) 1442695040888963407)))
    (mod (ash *seed* -24) n))
  (defun lcg64 () (logior (ash (lcg (ash 1 32)) 32) (lcg (ash 1 32))))

  ;; interpreted in the blocks (no plan yet): integer forms of each group, loads and stores
  (defparameter *other-names*
    '("ADD-ADDSUB-SHIFT-64" "SUB-ADDSUB-IMM-64" "SUBS-ADDSUB-IMM-64" "ADDS-ADDSUB-IMM-32" "EOR-LOG-SHIFT-64"
      "AND-LOG-SHIFT-32" "MADD-64" "UDIV-64" "LSLV-64" "UBFM-64" "SBFM-32" "CSINC-64" "CCMP-IMM-64" "MOVN-64"
      "CLZ-INT-64" "LDR-32-UIMM" "LDRH-UIMM" "STRH-UIMM" "STR-64-UNSCALED"))

  (defun a64-names ()
    "the instructions of straight code: those that branch or raise (A64-ENDS-BLOCK-P) only as the
     program's branches (RANDOM-BRANCH) and its end"
    (remove-if (lambda (n) (a64-ends-block-p (find-insn 'isa.a64::a64 (intern n :isa.a64))))
               (append (mapcar #'symbol-name (rec-covered-names)) *other-names*)))

  (defparameter *dest-regs* '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 29 30 31)
    "the registers an instruction may write: all but X27 and X28, the data's bases")

  (defun field-value (insn n w)
    "a random value of field N (W bits) of INSN"
    (let* ((name (symbol-name (insn-name insn)))
           (post (search "-POST" name))
           (mem (or post (search "-UIMM" name) (search "-UNSCALED" name))))
      (cond ((and mem (string= n "RN")) (if post 27 28))
            ((and mem (string= n "IMM12")) (lcg 64))
            ((and mem (string= n "IMM9")) (lcg 32))
            ((member n '("RD" "RT") :test #'string=) (nth (lcg (length *dest-regs*)) *dest-regs*))
            ((member n '("RN" "RM" "RA") :test #'string=) (if (= (lcg 6) 0) 31 (lcg 31)))
            ;; no encoding a decode makes undefined (int.lisp, move.lisp): no ROR of an arithmetic
            ;; shift, no shift of 32 or more in a 32-bit form, no bitfield of the other width, no
            ;; MOVZ/MOVN/MOVK of a halfword past a 32-bit form's
            ((string= n "SHIFT") (if (search "-LOG-" name) (lcg 4) (lcg 3)))
            ((member n '("IMM6" "IMMR" "IMMS") :test #'string=) (lcg (if (search "-64" name) 64 32)))
            ((string= n "N") (if (search "-64" name) 1 0))
            ((string= n "HW") (lcg (if (search "-64" name) 4 2)))
            (t (lcg (ash 1 w))))))

  (defun random-insn ()
    (let* ((names (a64-names))
           (insn (find-insn 'isa.a64::a64 (intern (nth (lcg (length names)) names) :isa.a64))))
      (apply #'isa-encode 'isa.a64::a64 (insn-name insn)
             (loop for (f nil w) in (insn-fields insn)
                   append (list (intern (symbol-name f) :keyword) (field-value insn (symbol-name f) w))))))

  (defparameter *branch-names* '("B-UNCOND" "B-COND" "BL" "CBZ-64" "CBNZ-64" "TBZ" "TBNZ"))

  (defun random-branch ()
    "a forward branch 1 to 4 words past the next one"
    (let* ((insn (find-insn 'isa.a64::a64 (intern (nth (lcg (length *branch-names*)) *branch-names*) :isa.a64)))
           (words (+ 2 (lcg 4))))
      (apply #'isa-encode 'isa.a64::a64 (insn-name insn)
             (loop for (f nil w) in (insn-fields insn)
                   for n = (symbol-name f)
                   append (list (intern n :keyword)
                                (if (member n '("IMM26" "IMM19" "IMM14") :test #'string=)
                                    words
                                    (field-value insn n w)))))))

  (defun all-programs ()
    "straight code with a branch at times, every target in the program or its BRK"
    (loop repeat +nrandom+
          collect (append (loop for i below +rlen+
                                collect (if (and (<= i (- +rlen+ 5)) (= (lcg 5) 0))
                                            (random-branch)
                                            (random-insn)))
                          (list (isa-encode 'isa.a64::a64 'isa.a64::brk :imm16 0))))))

(defmacro define-programs ()
  (let* ((progs (all-programs)) (words (apply #'append progs)))
    `(progn
       (defconstant +nprogs+ ,(length progs))
       (defconstant +plen+ ,(+ +rlen+ 1))
       (declaim (type (simple-array u32 (,(length words))) *words*)
                (type (simple-array u64 (,(* 33 (length progs)))) *init*))
       (defparameter *words* (make-array ,(length words) :element-type '(unsigned-byte 32)
                                                         :initial-contents ',words))
       ;; per program: X0-X31, then NZCV in the low 4 bits
       (defparameter *init*
         (make-array ,(* 33 (length progs)) :element-type '(unsigned-byte 64)
                     :initial-contents ',(loop repeat (* 33 (length progs))
                                               collect (let ((v (lcg64)))
                                                         (case (lcg 4)
                                                           (0 (logand v #xFFFFFFFF))
                                                           (1 (logand v #xFF))
                                                           (t v)))))))))

(define-programs)

(declaim (type isa.a64::a64 *a* *b*))
(defvar *a* (isa.a64::make-a64))
(defvar *b* (isa.a64::make-a64))

(defun load-program (k)
  (declare (type u32 k))
  (dotimes (i +plen+)
    (host-wmem-write32 (+ +org+ (* 4 i)) (aref *words* (+ (* k +plen+) i)))))

(defun init (cpu k)
  "the state program K starts from, and its data"
  (declare (type isa.a64::a64 cpu) (type u32 k))
  (dotimes (i 32) (setf (aref (isa.a64::a64-x cpu) i) (aref *init* (+ (* 33 k) i))))
  (setf (aref (isa.a64::a64-x cpu) 27) +data+ (aref (isa.a64::a64-x cpu) 28) +data+
        (isa.a64::a64-nzcv cpu) (logand (aref *init* (+ (* 33 k) 32)) 15)
        (isa.a64::a64-pc cpu) +org+ (isa.a64::a64-npc cpu) +org+ (isa.a64::a64-exc cpu) 0
        (isa.a64::a64-excl-on cpu) 0)
  (dotimes (i 1024) (host-wmem-write32 (+ +data+ (* 4 i)) (wrap 32 (* (+ i 1) #x9E3779B9)))))

(defun mix (h x)
  (declare (type u64 h x))
  (wrap 64 (+ (* h 31) (logxor x (ash h -17)))))

(defun state-hash (cpu)
  (declare (type isa.a64::a64 cpu))
  (let ((h 0))
    (declare (type u64 h))
    (dotimes (i 32) (setq h (mix h (aref (isa.a64::a64-x cpu) i))))
    (setq h (mix h (isa.a64::a64-nzcv cpu)))
    (setq h (mix h (isa.a64::a64-pc cpu)))
    (setq h (mix h (isa.a64::a64-npc cpu)))
    (setq h (mix h (isa.a64::a64-exc cpu)))
    (setq h (mix h (isa.a64::a64-excl-on cpu)))
    (dotimes (i 1024) (setq h (mix h (host-wmem-read32 (+ +data+ (* 4 i))))))
    h))

(defun same-p (a b)
  "A and B alike (the data is compared by its hash), each register that differs said"
  (declare (type isa.a64::a64 a b))
  (let ((ok t))
    (dotimes (i 32)
      (unless (= (aref (isa.a64::a64-x a) i) (aref (isa.a64::a64-x b) i))
        (setq ok nil)
        (host-write-string " x") (host-write-dec i) (host-write-string " ")
        (host-write-hex (aref (isa.a64::a64-x a) i) 16) (host-write-string "/")
        (host-write-hex (aref (isa.a64::a64-x b) i) 16)))
    (unless (= (isa.a64::a64-nzcv a) (isa.a64::a64-nzcv b))
      (setq ok nil)
      (host-write-string " nzcv ") (host-write-hex (isa.a64::a64-nzcv a) 1) (host-write-string "/")
      (host-write-hex (isa.a64::a64-nzcv b) 1))
    (unless (and (= (isa.a64::a64-pc a) (isa.a64::a64-pc b)) (= (isa.a64::a64-npc a) (isa.a64::a64-npc b)))
      (setq ok nil)
      (host-write-string " pc ") (host-write-hex (isa.a64::a64-pc a) 10) (host-write-string "/")
      (host-write-hex (isa.a64::a64-pc b) 10))
    (and ok (= (isa.a64::a64-exc a) (isa.a64::a64-exc b)) (= (isa.a64::a64-excl-on a) (isa.a64::a64-excl-on b)))))

(defun run-one (k budget)
  "program K interpreted, then recompiled in runs of at most BUDGET instructions"
  (declare (type u32 k budget))
  (let ((na 0) (nb 0) (ha 0) (hb 0) (ran (rec-ran)))
    (declare (type u32 na nb) (type u64 ha hb ran))
    (init *a* k)
    (setq na (a64-run *a* +none+ 10000))
    (setq ha (state-hash *a*))
    (init *b* k)
    (loop
      (when (or (/= (isa.a64::a64-exc *b*) 0) (>= nb 10000)) (return))
      (setq nb (+ nb (rec-run *b* +none+ budget))))
    (setq hb (state-hash *b*) ran (- (rec-ran) ran))
    (host-write-string "prog ") (host-write-dec k) (host-write-string " budget ") (host-write-dec budget)
    (host-write-string ": ") (host-write-dec na) (host-write-string " steps to word ")
    (host-write-dec (floor (- (isa.a64::a64-pc *a*) +org+) 4)) (host-write-string " exception ")
    (host-write-dec (isa.a64::a64-exc *a*)) (host-write-string ", state ") (host-write-hex ha 16)
    ;; a whole run's blocks hold every instruction it ran: none is stepped, as every block fits
    (if (and (= na nb) (= ha hb) (same-p *a* *b*) (or (< budget 10000) (= ran nb)))
        (host-write-string " same")
        (progn (host-write-string " DIFFER: rec ") (host-write-dec nb) (host-write-string " steps (")
               (host-write-dec ran) (host-write-string " counted in blocks), state ") (host-write-hex hb 16)))
    (host-newline)))

;; A thread's return to 0 (Horizon's OS-RUN, src/sys/horizon/kernel/thread.lisp): MOVZ X0, #5 and
;; RET with X30 0 run 2 instructions and stop with pc 0 and no exception, interpreted, recompiled
;; (OS-RUN redefined by the recompiler) and with the recompiler off (--interp, *REC-ENABLED* 0)
(defmacro a64-word (name &rest fields)
  "the word of A64 instruction NAME with FIELDS, made when the test is built"
  (apply #'isa-encode 'isa.a64::a64 name fields))

(defun ret0-one (on)
  (declare (type u8 on))
  (rec-reset)
  (host-wmem-write32 +org+ (a64-word isa.a64::movz-64 :rd 0 :imm16 5 :hw 0))
  (host-wmem-write32 (+ +org+ 4) (a64-word isa.a64::ret :rn 30))
  (init *b* 0)
  (setf (aref (isa.a64::a64-x *b*) 30) 0)
  (setq *rec-enabled* on)
  (let ((n (sys.horizon.kernel::os-run *b* 100)))
    (setq *rec-enabled* 1)
    (host-write-string "return to 0, recompiler ") (host-write-dec on) (host-write-string ": ")
    (host-write-dec n) (host-write-string " run, pc ") (host-write-hex (isa.a64::a64-pc *b*) 10)
    (host-write-string ", exception ") (host-write-dec (isa.a64::a64-exc *b*))
    (host-write-string ", x0 ") (host-write-dec (aref (isa.a64::a64-x *b*) 0))
    (host-newline)))

;; A block ends at a branch or at an instruction that always raises (A64-ENDS-BLOCK-P), not at one that
;; raises for some of its fields: eight ADD (shifted register, 32-bit, whose shift 3 and amounts of 32 or
;; more are undefined) and a BRK are one block of nine instructions
(defun one-block ()
  (let ((blocks *rec-blocks*) (entered (rec-entered)) (n 0))
    (declare (type u64 blocks entered) (type u32 n))
    (rec-reset)
    (dotimes (i 8)
      (host-wmem-write32 (+ +org+ (* 4 i)) (a64-word isa.a64::add-addsub-shift-32 :rd 1 :rn 1 :rm 2 :shift 0 :imm6 1)))
    (host-wmem-write32 (+ +org+ 32) (a64-word isa.a64::brk :imm16 0))
    (init *b* 0)
    (setq n (rec-run *b* +none+ 100))
    (host-write-string "eight shifted sums and a BRK: ") (host-write-dec n) (host-write-string " run in ")
    (host-write-udec (- *rec-blocks* blocks)) (host-write-string " block(s), entered ")
    (host-write-udec (- (rec-entered) entered)) (host-write-string " time(s)")
    (host-newline)))

(define-entry main "main" ()
  (host-wmem-reserve 39)
  (ret0-one 0)
  (ret0-one 1)
  (one-block)
  (dotimes (k +nprogs+)
    (rec-reset)
    (load-program k)
    (run-one k 10000)
    (run-one k 10000)
    (run-one k (+ 1 (mod k 7))))
  (host-write-string "blocks ") (host-write-udec *rec-blocks*)
  (host-write-string ", run ") (host-write-udec (rec-entered))
  (host-write-string ", went on through a link ") (host-write-udec (rec-linked))
  (host-write-string "; translated native ") (host-write-udec *rec-native*)
  (host-write-string ", interpreted ") (host-write-udec *rec-fallback*)
  (host-write-string "; run in blocks ") (host-write-udec (rec-ran))
  (host-write-string ", native ") (host-write-udec (rec-ran-native))
  (host-newline))

#-ctil (main)
