;; The PSP's Allegrex recompiled (src/rec/mips.lisp, psp.lisp: blocks of x86-64 code from the isel's plans,
;; src/isel/mipsx86.lisp) against its interpreter, on the PSP machine itself (src/sys/psp): the same programs run by
;; the machine's CPU-STEPS with the recompiler off (ALLEGREX-RUN, as an interpreted build) and on, from the same
;; state, for the same count of instructions, must end in the same state: the CPU (its registers, HI and LO, the
;; delay slot's marks and the Allegrex's own, slotk slota fcch, FPR 0 and 1, the exception), the instructions run
;; and the data the programs wrote.
;;
;; The programs: straight code at 08900000h (and at 88900000h, the kernel's segment, every third), ending in a
;; jump back to its start, run for a fixed count of instructions or to their first exception (a misaligned
;; access, an overflow: the PSP stops its run there): the instructions with plans (REC-COVERED-NAMES), loads with
;; a native way at r29 (RAM, 08A00000h, aligned and at times not), at r28 (VRAM, 04000000h) and at r27 (the
;; scratchpad, 00010000h), stores at r29 and r27, LWL and LWR, the multiplier (MADD too), CLZ, SEB, SEH, MTC1
;; and C.EQ.S (its hazard, fcch), ADD and ADDI (an overflow at times), forward branches and jumps of 1 to 4 words,
;; likely ones too (never in a delay slot), random register fields (r0 among them, and equal fields) of r1 to
;; r25, random immediates. The registers start as random 32-bit values. Then a program that rewrites an
;; instruction of its own loop each time round (a store into translated code: the block leaves, its line's blocks
;; are dropped and made again from the new word), and one whose loop rewrites a block that a block of another
;; line goes on into (the blocks link: the cell that names the dropped block is emptied, or the old code runs).
;; Each line says how many times blocks were entered from the run loop and how many of those runs went on into
;; another block through a link.
(in-package :rec)

(defconstant +org+ #x08900000 "the code's physical address")
(defconstant +data+ #x08A00000 "the data's physical address (r29)")
(defconstant +nrandom+ 24)
(defconstant +rlen+ 48)
(defconstant +steps+ 6000 "instructions each program runs, at the most")

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *seed* 20261208)
  (defun lcg (n)
    "a deterministic pseudo-random integer below N (the same in every Lisp)"
    (setq *seed* (ldb (byte 64 0) (+ (* *seed* 6364136223846793005) 1442695040888963407)))
    (mod (ash *seed* -24) n))

  (defparameter *mem-names* '("LW" "LB" "LBU" "LH" "LHU" "LWL" "LWR" "SW" "SB" "SH"))
  (defparameter *other-names* '("MULT" "MULTU" "DIV" "DIVU" "MFHI" "MFLO" "MTHI" "MTLO" "MADD" "ADD" "ADDI" "SRAV"
                                "CLZ" "SEB" "SEH" "MTC1" "C.EQ.S"))

  (defun r3k-names ()
    (append (mapcar #'symbol-name (rec-covered-names)) *mem-names* *mem-names* *other-names*))

  (defun mem-size (n)
    (cond ((member n '("LW" "SW" "LWL" "LWR") :test #'string=) 4)
          ((member n '("LH" "LHU" "SH") :test #'string=) 2)
          (t 1)))

  (defun random-insn ()
    (let* ((names (r3k-names))
           (insn (find-insn 'isa.mips::allegrex (intern (nth (lcg (length names)) names) :isa.mips)))
           (name (symbol-name (insn-name insn)))
           (mem (member name *mem-names* :test #'string=))
           ;; the base: RAM mostly, the scratchpad or VRAM at times
           (base (cond ((not mem) 0)
                       ((= (lcg 6) 0) 27)
                       ((and (= (lcg 6) 0) (char= (char name 0) #\L)) 28)
                       (t 29))))
      (apply #'isa-encode 'isa.mips::allegrex (insn-name insn)
             (loop for (f nil w) in (insn-fields insn)
                   for n = (symbol-name f)
                   append (list (intern n :keyword)
                                (cond ((and mem (string= n "RS")) base)
                                      ((and mem (string= n "IMM"))
                                       (+ (* (mem-size name) (lcg 64)) (if (= (lcg 16) 0) 1 0)))
                                      ((member n '("RS" "RT" "RD") :test #'string=)
                                       (if (= (lcg 6) 0) 0 (1+ (lcg 25))))
                                      ((member n '("FS" "FT") :test #'string=) (lcg 2))
                                      (t (lcg (ash 1 w)))))))))

  (defparameter *branch-names* '("BEQ" "BNE" "BLEZ" "BGTZ" "BLTZ" "BGEZ" "BLTZAL" "BGEZAL" "J" "JAL"
                                 "BEQL" "BNEL" "BLEZL" "BGTZL" "BLTZL" "BGEZL"))

  (defun random-branch (org i)
    "a forward branch or jump at the program's I-th word (the program at ORG), 1 to 4 words past its slot"
    (let* ((insn (find-insn 'isa.mips::allegrex (intern (nth (lcg (length *branch-names*)) *branch-names*) :isa.mips)))
           (off (1+ (lcg 4))))
      (apply #'isa-encode 'isa.mips::allegrex (insn-name insn)
             (loop for (f nil w) in (insn-fields insn)
                   for n = (symbol-name f)
                   append (list (intern n :keyword)
                                (cond ((string= n "OFFSET") off)
                                      ((string= n "TARGET") (ldb (byte 26 0) (ash (+ org (* 4 (+ i 1 off))) -2)))
                                      ((member n '("RS" "RT") :test #'string=)
                                       (if (= (lcg 4) 0) 0 (1+ (lcg 25))))
                                      (t (lcg (ash 1 w)))))))))

  (defun program-org (k)
    "the virtual address of program K: the kernel's segment for every third, else the user's"
    (+ (if (= (mod k 3) 2) #x80000000 0) +org+))

  (defun all-programs ()
    "straight code with a branch at times (never in a delay slot), then J back to its start and a NOP"
    (loop for k below +nrandom+
          collect (let ((prev nil) (org (program-org k)))
                    (append
                     (loop for i below (- +rlen+ 2)
                           collect (if (and (not prev) (< i (- +rlen+ 5)) (= (lcg 5) 0))
                                       (progn (setq prev t) (random-branch org i))
                                       (progn (setq prev nil) (random-insn))))
                     (isa.mips::mips-assemble :allegrex (list (list 'j org) '(sll 0 0 0)) (+ org (* 4 (- +rlen+ 2))))))))

  ;; r1 counts the rounds: the word at LOOP is ADDIU r1, r0, n, rewritten each round with n the round's number
  (defparameter *selfmod*
    (isa.mips::mips-assemble
     :allegrex
     '(start (lui 20 #x0890) (ori 20 20 #x2000) (lui 4 #x2401) (addu 3 0 0)
       loop (addiu 1 0 0) (addiu 3 3 1) (addu 5 4 3) (sw 5 #x10 20) (addu 6 6 1) (j loop) (sll 0 0 0))
     #x08902000))

  ;; the same rewrite, made by a block of the next line, FAR (08904100h, which a drop of LOOP's line keeps), whose
  ;; second block goes on into LOOP through its cell
  (defparameter *selfmod-far*
    (isa.mips::mips-assemble
     :allegrex
     (append '(start (lui 20 #x0890) (ori 20 20 #x4000) (lui 4 #x2401) (addu 3 0 0)
               loop (addiu 1 0 0) (addu 6 6 1) (j far) (sll 0 0 0))
             (loop repeat 56 collect 0)
             '(far (addiu 3 3 1) (addu 5 4 3) (sw 5 #x10 20) (addu 7 7 6) (j loop) (sll 0 0 0)))
     #x08904000)))

(defmacro define-programs ()
  (let* ((progs (all-programs)) (words (append (apply #'append progs) *selfmod* *selfmod-far*)))
    `(progn
       (defconstant +nprogs+ ,(length progs))
       (defconstant +selfmod-at+ ,(* +rlen+ (length progs)) "where the self-modifying loop's words are in *WORDS*")
       (defconstant +selfmod-len+ ,(length *selfmod*))
       (defconstant +selfmod-far-at+ ,(+ (* +rlen+ (length progs)) (length *selfmod*)) "and the far one's")
       (defconstant +selfmod-far-len+ ,(length *selfmod-far*))
       (declaim (type (simple-array u32 (,(length words))) *words*)
                (type (simple-array u32 (,(* 32 (length progs)))) *init*))
       (defparameter *words* (make-array ,(length words) :element-type '(unsigned-byte 32) :initial-contents ',words))
       (defparameter *init*
         (make-array ,(* 32 (length progs)) :element-type '(unsigned-byte 32)
                     :initial-contents ',(loop repeat (* 32 (length progs)) collect (lcg (ash 1 32))))))))

(define-programs)

(defun put-program (at from n)
  "the N words of *WORDS* from FROM at AT"
  (declare (type u32 at from n))
  (dotimes (i n) (isa.mips::mips-bus-write32 (+ at (* 4 i)) (aref *words* (+ from i)))))

(defun machine-start (pc k)
  "the data, VRAM's and the scratchpad's words written, the CPU at PC with program K's registers (K -1: zero),
   the bases r27 r28 r29, no exception, no FPU hazard"
  (declare (type u32 pc) (type s32 k))
  (let ((cpu sys.psp:*cpu*))
    (rec-reset)
    (dotimes (i 256) (isa.mips::mips-bus-write32 (+ +data+ (* 4 i)) (wrap 32 (* (+ i 1) #x9E3779B9))))
    (dotimes (i 256) (isa.mips::mips-bus-write32 (+ #x04000000 (* 4 i)) (wrap 32 (* (+ i 3) #x6C8E9CF5))))
    (dotimes (i 256) (isa.mips::mips-bus-write32 (+ #x00010000 (* 4 i)) (wrap 32 (* (+ i 7) #x7F4A7C15))))
    (isa.mips::mips-reset cpu pc)
    (setf (isa.mips::mips-slotk cpu) 0 (isa.mips::mips-slota cpu) 0 (isa.mips::mips-fcch cpu) 0
          (isa.mips::mips-hi cpu) 0 (isa.mips::mips-lo cpu) 0 (isa.mips::mips-fcr31 cpu) 0)
    (dotimes (i 32)
      (setf (aref (isa.mips::mips-gpr cpu) i) (if (< k 0) 0 (aref *init* (+ (* 32 k) i)))
            (aref (isa.mips::mips-fpr cpu) i) 0))
    (setf (aref (isa.mips::mips-gpr cpu) 0) 0
          (aref (isa.mips::mips-gpr cpu) 27) #x00010000
          (aref (isa.mips::mips-gpr cpu) 28) #x04000000
          (aref (isa.mips::mips-gpr cpu) 29) +data+)
    nil))

(declaim (type u64 *ran*))
(defparameter *ran* 0 "the instructions the last arm ran")

(defun machine-run (n)
  "the machine's CPU-STEPS (cpu.lisp), as its run loop calls it, until N instructions ran or an exception"
  (declare (type u32 n))
  (setq *ran* 0)
  (loop
    (when (or (>= *ran* n) (/= (isa.mips::mips-exc sys.psp:*cpu*) 0)) (return))
    (setq *ran* (+ *ran* (sys.psp::cpu-steps sys.psp:*cpu* (min 1000 (- n *ran*))))))
  nil)

(defun mix (h x)
  (declare (type u64 h x))
  (wrap 64 (+ (* h 31) (logxor x (ash h -17)))))

;; the state compared, a part a value: the CPU's registers, its other slots, the data
(defconstant +parts+ 55)
(declaim (type (simple-array u64 (55)) *got* *was*))
(defparameter *got* (make-array 55 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *was* (make-array 55 :element-type '(unsigned-byte 64) :initial-element 0))

(defun state-parts ()
  "*GOT* = the state, a part a value: 0-31 the GPRs, then hi lo pc npc nnpc bd jmp exc slotk slota fcch llbit
   fpr0 fpr1 fcr31 fcco, the instructions run, the data, VRAM, the scratchpad"
  (let ((cpu sys.psp:*cpu*) (h 0))
    (declare (type u64 h))
    (dotimes (i 32) (setf (aref *got* i) (aref (isa.mips::mips-gpr cpu) i)))
    (setf (aref *got* 32) (isa.mips::mips-hi cpu) (aref *got* 33) (isa.mips::mips-lo cpu)
          (aref *got* 34) (isa.mips::mips-pc cpu) (aref *got* 35) (isa.mips::mips-npc cpu)
          (aref *got* 36) (isa.mips::mips-nnpc cpu) (aref *got* 37) (isa.mips::mips-bd cpu)
          (aref *got* 38) (isa.mips::mips-jmp cpu) (aref *got* 39) (isa.mips::mips-exc cpu)
          (aref *got* 40) (isa.mips::mips-slotk cpu) (aref *got* 41) (isa.mips::mips-slota cpu)
          (aref *got* 42) (isa.mips::mips-fcch cpu) (aref *got* 43) (isa.mips::mips-llbit cpu)
          (aref *got* 44) (aref (isa.mips::mips-fpr cpu) 0) (aref *got* 45) (aref (isa.mips::mips-fpr cpu) 1)
          (aref *got* 46) (isa.mips::mips-fcr31 cpu) (aref *got* 47) (isa.mips::mips-fcco cpu)
          (aref *got* 48) *ran*)
    (dotimes (i 256) (setq h (mix h (isa.mips::mips-bus-read32 (+ +data+ (* 4 i))))))
    (setf (aref *got* 49) h h 0)
    (dotimes (i 256) (setq h (mix h (isa.mips::mips-bus-read32 (+ #x04000000 (* 4 i))))))
    (setf (aref *got* 50) h h 0)
    (dotimes (i 256) (setq h (mix h (isa.mips::mips-bus-read32 (+ #x00010000 (* 4 i))))))
    (setf (aref *got* 51) h)
    (setf (aref *got* 52) (isa.mips::mips-lfr cpu) (aref *got* 53) (isa.mips::mips-ldr cpu)
          (aref *got* 54) (isa.mips::mips-bt cpu)))
  nil)

(defun parts-hash (a)
  (declare (type (simple-array u64 (55)) a))
  (let ((h 0))
    (declare (type u64 h))
    (dotimes (i +parts+) (setq h (mix h (aref a i))))
    h))

(defun say-part (i)
  "the name of part I (STATE-PARTS)"
  (declare (type u32 i))
  (cond ((< i 32) (host-write-string "r") (host-write-dec i))
        ((= i 32) (host-write-string "hi")) ((= i 33) (host-write-string "lo")) ((= i 34) (host-write-string "pc"))
        ((= i 35) (host-write-string "npc")) ((= i 36) (host-write-string "nnpc")) ((= i 37) (host-write-string "bd"))
        ((= i 38) (host-write-string "jmp")) ((= i 39) (host-write-string "exc")) ((= i 40) (host-write-string "slotk"))
        ((= i 41) (host-write-string "slota")) ((= i 42) (host-write-string "fcch")) ((= i 43) (host-write-string "llbit"))
        ((= i 44) (host-write-string "fpr0")) ((= i 45) (host-write-string "fpr1")) ((= i 46) (host-write-string "fcr31"))
        ((= i 47) (host-write-string "fcco")) ((= i 48) (host-write-string "ran")) ((= i 49) (host-write-string "data"))
        ((= i 50) (host-write-string "vram")) ((= i 51) (host-write-string "scratchpad")) ((= i 52) (host-write-string "lfr"))
        ((= i 53) (host-write-string "ldr")) (t (host-write-string "bt")))
  nil)

(defun arm (pc from n k on)
  "the program of the N words of *WORDS* from FROM at PC, with program K's registers, run with the recompiler ON
   or off: its state in *GOT*"
  (declare (type u32 pc from n on) (type s32 k))
  (machine-start pc k)
  (put-program (logand pc #x1FFFFFFF) from n)
  (setq *rec-enabled* on)
  (machine-run +steps+)
  (setq *rec-enabled* 1)
  (state-parts))

(defun compare (pc from n k)
  "the program (ARM's) interpreted, then recompiled: the state's hash, and whether they agree, else each part that
   differs, interpreted then recompiled"
  (declare (type u32 pc from n) (type s32 k))
  (arm pc from n k 0)
  (dotimes (i +parts+) (setf (aref *was* i) (aref *got* i)))
  (let ((e0 (rec-entered)) (l0 (rec-linked)) (same t))
    (declare (type u64 e0 l0))
    (arm pc from n k 1)
    (dotimes (i +parts+) (unless (= (aref *was* i) (aref *got* i)) (setq same nil)))
    (host-write-string ": state ") (host-write-hex (parts-hash *was*) 16)
    (host-write-string ", pc ") (host-write-hex (aref *was* 34) 8)
    (host-write-string ", ran ") (host-write-udec (aref *was* 48))
    (host-write-string ", exc ") (host-write-udec (aref *was* 39))
    (if same
        (progn (host-write-string ": same, entered ") (host-write-udec (- (rec-entered) e0))
               (host-write-string " times, ") (host-write-udec (- (rec-linked) l0)) (host-write-string " through links"))
        (progn
          (host-write-string ": DIFFER")
          (dotimes (i +parts+)
            (unless (= (aref *was* i) (aref *got* i))
              (host-write-string " ") (say-part i) (host-write-string " ")
              (host-write-hex (aref *was* i) 8) (host-write-string "/") (host-write-hex (aref *got* i) 8)))))
    (host-newline)))

(define-entry main "main" ()
  (dotimes (k +nprogs+)
    (host-write-string "prog ") (host-write-dec k)
    (compare (+ (if (= (mod k 3) 2) #x80000000 0) +org+) (* k +rlen+) +rlen+ k))
  (host-write-string "self-modifying loop")
  (compare #x08902000 +selfmod-at+ +selfmod-len+ -1)
  (host-write-string "a loop rewritten from another line")
  (compare #x08904000 +selfmod-far-at+ +selfmod-far-len+ -1)
  (host-write-string "blocks ") (host-write-udec *rec-blocks*)
  (host-write-string "; instructions native ") (host-write-udec *rec-native*)
  (host-write-string ", interpreted ") (host-write-udec *rec-fallback*)
  (host-write-string "; branches ") (host-write-udec *rec-branches*)
  (host-write-string " (native slots ") (host-write-udec *rec-slots-native*) (host-write-string ")")
  (host-write-string ", lines dropped ") (host-write-udec *rec-dropped*)
  (host-write-string ", cells emptied for a dropped block ") (host-write-udec *rec-unlinked*)
  (host-newline))

#-ctil (main)
