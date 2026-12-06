;; The GameCube DSP's semantics on sample values: each case a few opcodes assembled into IRAM and
;; stepped, the registers checked against what Duddie's manual [GCDSPUM] and Dolphin's facts
;; [DOLPHINDSP] give (src/isa/gcdsp, each value's reason beside it).
(in-package :isa.gcdsp)

(defvar *fails* 0)
(defvar *cpu* (make-gcdsp))

(defun want (what got expected)
  (format t "~44A ~12,'0X~:[  WRONG, want ~12,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun fresh () (setq *cpu* (make-gcdsp)))
(defun ac (d) (aref (gcdsp-ac *cpu*) d))
(defun setac (d v) (setf (aref (gcdsp-ac *cpu*) d) (ldb (byte 40 0) v)))
(defun setax (s h l) (setf (aref (gcdsp-ax *cpu*) s) (logior (ash h 16) l)))
(defun ax (s) (aref (gcdsp-ax *cpu*) s))
(defun ar (r) (aref (gcdsp-ar *cpu*) r))
(defun sr () (gcdsp-sr *cpu*))
(defun prodv () (list (gcdsp-prodh *cpu*) (gcdsp-prodm1 *cpu*) (gcdsp-prodl *cpu*) (gcdsp-prodm2 *cpu*)))
(defun prod-word () (destructuring-bind (h m1 l m2) (prodv) (logior (ash h 48) (ash m1 32) (ash l 16) m2)))

;; PROGRAM assembled at #x100 and STEPS steps run
(defun run (program &optional (steps 1))
  (let ((words (gcdsp-assemble program #x100)))
    (loop for w in words for a from #x100 do (setf (aref (gcdsp-iram *cpu*) a) w))
    (setf (gcdsp-pc *cpu*) #x100)
    (dotimes (i steps) (gcdsp-step *cpu*))))

;;; ---- additions, subtractions and their flags ([GCDSPUM] 4.6; sr: C 1 O 2 Z 4 S 8 AS 10 TB 20 OS 80)

(fresh) (setac 0 #x10000) (setac 1 #x20000) (run '((add :d 0)))
(want "add 1.0 + 2.0" (ac 0) #x30000)
(want "add: TB only" (sr) #x20)

(fresh) (setac 0 #x7FFFFFFFFF) (setac 1 1) (run '((add :d 0)))
(want "add wraps to -2^39" (ac 0) #x8000000000)
(want "add: O S AS TB OS" (sr) #xBA)

(fresh) (setac 0 #x50000) (setac 1 #x30000) (run '((sub :d 0)))
(want "sub 5.0 - 3.0" (ac 0) #x20000)
(want "sub: carry, not borrow; TB" (sr) #x21)

(fresh) (run '((neg :d 1)))
(want "neg 0: C Z TB" (sr) #x25)

(fresh) (setac 1 #x123456789A) (setf (gcdsp-sr *cpu*) #xFF) (run '((clr :r 1)))
(want "clr" (ac 1) 0)
(want "clr: Z TB, OS and LZ kept" (sr) #xE4)

(fresh) (setac 0 (- 5)) (run '((abs :d 0)))
(want "abs -5" (ac 0) 5)

(fresh) (run '((decm :d 0)))
(want "decm 0" (ac 0) #xFFFFFF0000)
(want "decm: S TB" (sr) #x28)

(fresh) (run '((addi :d 0 :i #x8000)))
(want "addi #x8000: -1.0 in the middle word" (ac 0) #xFF80000000)
(want "addi: S" (sr) #x08)

(fresh) (setac 1 #x10000) (run '((addis :d 1 :i #xFF)))
(want "addis -1: 1.0 - 1.0" (ac 1) 0)

(fresh) (setac 0 (- #x10000)) (setax 1 #x0000 #x8000) (run '((addaxl :d 0 :s 1)))
(want "addaxl: the low half unsigned" (ac 0) #xFFFFFF8000)

;;; ---- shifts --------------------------------------------------------------------------

(fresh) (setac 0 #x1234) (run '((lsl :r 0 :i 16)))
(want "lsl 16" (ac 0) #x12340000)
(fresh) (setac 0 #x10) (run '((lsr :r 0 :i 60)))
(want "lsr 4 (64 - 60)" (ac 0) 1)
(fresh) (setac 1 (- #x100)) (run '((asr :r 1 :i 60)))
(want "asr 4 of -#x100" (ac 1) (ldb (byte 40 0) (- #x10)))
(fresh) (setac 0 #x8000000000) (setac 1 #x40000) (run '((lsrn)))
(want "lsrn by $ac1.m = 4: logical" (ac 0) #x0800000000)
(fresh) (setac 0 #x8000000000) (setac 1 #x40000) (run '((asrn)))
(want "asrn by 4: arithmetic" (ac 0) #xF800000000)
(fresh) (setac 0 #x1) (setax 0 #x0004 0) (run '((lsrnrx :d 0 :s 0)))
(want "lsrnrx: a positive count shifts left" (ac 0) #x10)
(fresh) (setac 0 #x100) (setax 0 #x007C 0) (run '((asrnrx :d 0 :s 0)))
(want "asrnrx: count -4 (#x7C) shifts right" (ac 0) #x10)

;;; ---- logic on the middle word --------------------------------------------------------

(fresh) (setac 0 #x00FFFF1234) (run '((andi :d 0 :i #x0F0F)))
(want "andi on $ac0.m" (ac 0) #x000F0F1234)
(want "andi: TB of the word" (sr) #x20)
(fresh) (setac 1 #x00F0F00000) (run '((andcf :d 1 :i #x00F0)))
(want "andcf: all bits set, LZ" (sr) #x40)
(fresh) (setac 1 #x00F0F00000) (run '((andf :d 1 :i #x00F0)))
(want "andf: a bit set, LZ clear" (sr) 0)
(fresh) (setac 0 #x0012340000) (run '((not :d 0)))
(want "not $ac0.m" (ac 0) #x00EDCB0000)

;;; ---- multiplies (AM 0: times 2; M0 sets AM) -------------------------------------------

(fresh) (setax 0 3 2) (run '((mul :s 0)))
(want "mul 3 x 2, times 2 (AM 0)" (prod-word) #x0000000C0000)
(fresh) (setax 0 3 2) (run '((m0) (mul :s 0)) 2)
(want "mul 3 x 2 after M0" (prod-word) #x000000060000)
(fresh) (setax 0 0 #xFFFF) (setax 1 0 #xFFFF) (run '((m0) (set15) (mulx :s 0 :tt 0)) 3)
(want "mulx low x low, SU: unsigned" (prod-word) #x0000FFFE00010000)
(fresh) (setax 0 0 #xFFFF) (setax 1 #xFFFF 0) (run '((m0) (set15) (mulx :s 0 :tt 1)) 3)
(want "mulx low x high, SU: unsigned x signed" (prod-word) #x00FFFFFF00010000)
(fresh) (setax 0 0 #xFFFF) (setax 1 0 #xFFFF) (run '((m0) (mulx :s 0 :tt 0)) 2)
(want "mulx low x low, SU clear: signed" (prod-word) #x0000000000010000)
(fresh) (setax 1 #x0004 #x0005) (setac 0 #x100)
(setf (gcdsp-prodl *cpu*) 7)
(run '((m0) (mulac :s 1 :r 0)) 2)
(want "mulac: $ac0 + the old product" (ac 0) #x107)
(want "mulac: the new product 4 x 5" (prod-word) #x000000140000)
(fresh) (setf (gcdsp-prodm1 *cpu*) 1 (gcdsp-prodm2 *cpu*) 1 (gcdsp-prodl *cpu*) 2) (run '((movp :d 0)))
(want "movp: m1 + m2 added" (ac 0) #x20002)
(fresh) (setf (gcdsp-prodm1 *cpu*) 1 (gcdsp-prodl *cpu*) #x8000) (run '((movpz :d 1)))
(want "movpz #x18000: ties to even, up" (ac 1) #x20000)
(fresh) (setf (gcdsp-prodl *cpu*) #x8000) (run '((movpz :d 1)))
(want "movpz #x8000: ties to even, down" (ac 1) 0)
(fresh) (run '((clrp) (movp :d 0)) 2)
(want "clrp: the parts add up to 0" (ac 0) 0)
(want "clrp's parts: h ff m1 fff0 l 0 m2 10" (prod-word) #x00FFFFF000000010)

;;; ---- loads, stores and moves ---------------------------------------------------------

(fresh) (run '((set40) (lri :d 30 :i #x8000)) 2)
(want "lri $ac0.m in 40-bit mode: the whole $ac0" (ac 0) #xFF80000000)
(fresh) (setac 0 #x1200005678) (run '((lri :d 30 :i #x8000)))
(want "lri $ac0.m in 16-bit mode: the word alone" (ac 0) #x1280005678)
(fresh) (setac 0 #x0100000000) (run '((set40) (sr :s 30 :m #x0040)) 2)
(want "sr $ac0.m, 40-bit mode: saturated" (aref (gcdsp-dram *cpu*) #x40) #x7FFF)
(fresh) (setf (aref (gcdsp-ar *cpu*) 0) #x10 (aref (gcdsp-dram *cpu*) #x10) #xBEEF) (run '((lrri :s 0 :d 24)))
(want "lrri $ax0.l, @$ar0" (ax 0) #xBEEF)
(want "lrri: $ar0 + 1" (ar 0) #x11)
(fresh) (setf (aref (gcdsp-ar *cpu*) 1) #x20 (aref (gcdsp-ix *cpu*) 1) 3) (setac 1 #x0000420000)
(run '((srrn :d 1 :s 31)))
(want "srrn @$ar1, $ac1.m" (aref (gcdsp-dram *cpu*) #x20) #x42)
(want "srrn: $ar1 + $ix1" (ar 1) #x23)
(fresh) (run '((si :m #x05 :i #x1111)))
(want "si @5" (aref (gcdsp-dram *cpu*) 5) #x1111)
(fresh) (setf (aref (gcdsp-dram *cpu*) #x40) #xCAFE) (run '((lri :d 18 :i 0) (lrs :d 2 :m #x40)) 2)
(want "lrs $ax0.h, @config:40" (ax 0) #xCAFE0000)
(fresh) (setf (aref (gcdsp-ar *cpu*) 1) #x77) (run '((mrr :d 4 :s 1)))
(want "mrr $ix0, $ar1" (aref (gcdsp-ix *cpu*) 0) #x77)
(fresh) (setf (aref (gcdsp-iram *cpu*) #x300) #x4321 (aref (gcdsp-ar *cpu*) 2) #x300) (run '((ilrri :d 1 :s 2)))
(want "ilrri $ac1.m, @$ar2 (IRAM)" (ac 1) #x43210000)
(want "ilrri: $ar2 + 1" (ar 2) #x301)

;;; ---- address registers wrapping (wr0 = #xF: a 16-word buffer) -------------------------

(fresh) (setf (aref (gcdsp-wr *cpu*) 0) #xF (aref (gcdsp-ar *cpu*) 0) #x1F) (run '((iar :d 0)))
(want "iar #x1F, wr #xF: back to #x10" (ar 0) #x10)
(fresh) (setf (aref (gcdsp-wr *cpu*) 0) #xF (aref (gcdsp-ar *cpu*) 0) #x10) (run '((dar :d 0)))
(want "dar #x10, wr #xF: round to #x1F" (ar 0) #x1F)
(fresh) (setf (aref (gcdsp-wr *cpu*) 0) #xF (aref (gcdsp-ar *cpu*) 0) #x15) (run '((dar :d 0)))
(want "dar #x15, wr #xF: #x14" (ar 0) #x14)
(fresh) (setf (aref (gcdsp-ar *cpu*) 3) #xFFFF) (run '((iar :d 3)))
(want "iar #xFFFF, no wrapping: 0" (ar 3) 0)
(fresh) (setf (aref (gcdsp-wr *cpu*) 1) #xF (aref (gcdsp-ar *cpu*) 1) #x12 (aref (gcdsp-ix *cpu*) 2) #xFFFD)
(run '((addarn :d 1 :s 2)))
(want "addarn #x12 + -3, wr #xF: #x1F" (ar 1) #x1F)

;;; ---- flow, stacks, conditions --------------------------------------------------------

(fresh) (run '((call :a sub) (nop) sub (ret)) 2)
(want "call then ret: back after the call" (gcdsp-pc *cpu*) #x102)
(want "call/ret: the call stack empty again" (aref (gcdsp-sn *cpu*) 0) 0)
(fresh) (run '((jcc :cc 5 :a far) (nop) far (nop)))
(want "jz with Z clear: not taken" (gcdsp-pc *cpu*) #x102)
(fresh) (setf (gcdsp-sr *cpu*) 4) (run '((jcc :cc 5 :a far) (nop) far (nop)))
(want "jz with Z set: taken" (gcdsp-pc *cpu*) #x103)
(fresh) (run '((ifcc :cc 5) (lri :d 0 :i 9) (nop)))
(want "ifz false skips a two-word opcode" (gcdsp-pc *cpu*) #x103)
(fresh) (run '((bloopi :i 3 :a last) (inc :d 0) last (inc :d 1) (nop)) 7)
(want "bloopi 3: the block 3 times" (ac 1) 3)
(want "bloopi: then past the block" (gcdsp-pc *cpu*) #x104)
(want "bloopi: the loop stacks empty" (+ (aref (gcdsp-sn *cpu*) 2) (aref (gcdsp-sn *cpu*) 3) (aref (gcdsp-sn *cpu*) 0)) 0)
(fresh) (run '((loopi :i 4) (inc :d 0) (nop)) 5)
(want "loopi 4 over the next opcode" (ac 0) 4)
(fresh) (run '((loopi :i 0) (inc :d 0) (nop)) 2)
(want "loopi 0 skips it" (ac 0) 0)
(fresh) (run '((bloopi :i 0 :a last) (inc :d 0) last (inc :d 1) (inc :d 0)) 2)
(want "bloopi 0 skips the block" (ac 0) 1)
(want "bloopi 0: nothing of the block" (ac 1) 0)

;;; ---- extended opcodes ------------------------------------------------------------------

;; [GCDSPUM] 4.9: MOVR'MV $ac1, $ax0.l : $ax0.l, $ac1.m (#x6113) swaps $ac1.m and $ax0.l
(fresh) (setax 0 0 #x1234) (setac 1 #x0056780000)
(run '((movr :d 1 :s 0 :x (mv :d 0 :s 3))))
(want "movr'mv: $ac1 from $ax0.l" (ac 1) #x12340000)
(want "movr'mv: $ax0.l from $ac1.m before" (ax 0) #x5678)
;; INC'L $ac0 : $ac0.l, @$ar0 (#x7660): both write $ac0.l, the two values or'd
(fresh) (setac 0 #xE) (setf (aref (gcdsp-dram *cpu*) 0) #xF0) (run '((inc :d 0 :x (l :d 4 :s 0))))
(want "inc'l: (#xE + 1) or #xF0" (ac 0) #xFF)
(want "inc'l: $ar0 + 1" (ar 0) 1)
;; 'LD with $ar0 and $ar3 in one 1024-word area: the second load reads $ar0's word too
(fresh) (setf (aref (gcdsp-ar *cpu*) 0) #x10 (aref (gcdsp-ar *cpu*) 3) #x20
              (aref (gcdsp-dram *cpu*) #x10) #xAAAA (aref (gcdsp-dram *cpu*) #x20) #xBBBB)
(run '((nx :x (ld :d 0 :r 0 :s 0))))
(want "'ld: $ax0.l <- MEM[$ar0]" (ax 0) #xAAAA)
(want "'ld: $ax1.l <- MEM[$ar0], one area" (ax 1) #xAAAA)
(want "'ld: $ar3 + 1" (ar 3) #x21)
(fresh) (setf (aref (gcdsp-ar *cpu*) 0) #x10 (aref (gcdsp-ar *cpu*) 3) #x410
              (aref (gcdsp-dram *cpu*) #x10) #xAAAA (aref (gcdsp-dram *cpu*) #x410) #xBBBB)
(run '((nx :x (ld :d 0 :r 0 :s 0))))
(want "'ld: $ax1.l <- MEM[$ar3], two areas" (ax 1) #xBBBB)
(fresh) (setac 0 #x0077770000) (setf (aref (gcdsp-ar *cpu*) 0) #x8 (aref (gcdsp-ar *cpu*) 3) #x9
                                      (aref (gcdsp-dram *cpu*) #x9) #x5555)
(run '((nx :x (sl :d 1 :s 0))))
(want "'sl: MEM[$ar0] <- $ac0.m" (aref (gcdsp-dram *cpu*) 8) #x7777)
(want "'sl: $ax1.l <- MEM[$ar3]" (ax 1) #x5555)

;;; ---- requests ---------------------------------------------------------------------------

(fresh) (run '((sbset :i 3) (nop) (nop)) 1)
(gcdsp-request *cpu* 5) (gcdsp-step *cpu*)
(want "level 5 with IE: its vector #xA run" (gcdsp-pc *cpu*) #xB)
(want "level 5: IE cleared" (logand (sr) #x200) 0)
(want "level 5: pc pushed" (aref (gcdsp-st *cpu*) 0) #x101)
(fresh) (gcdsp-request *cpu* 7)
(want "level 7 without EIE: not recorded" (gcdsp-ints *cpu*) 0)
(fresh) (run '((sbset :i 5) (nop)) 1) (gcdsp-request *cpu* 7) (gcdsp-step *cpu*)
(want "level 7 with EIE, IE clear: its vector run" (gcdsp-pc *cpu*) #xF)

;;; ---- HALT and refusals ------------------------------------------------------------------

(fresh) (run '((halt) (nop)) 3)
(want "halt: stopped" (gcdsp-halt *cpu*) 1)
(want "halt: pc at itself" (gcdsp-pc *cpu*) #x100)
(fresh) (setf (aref (gcdsp-iram *cpu*) #x100) 1 (gcdsp-pc *cpu*) #x100) (gcdsp-step *cpu*)
(want "word 1, no opcode: refused" (gcdsp-refused *cpu*) +refused-undescribed+)
(want "its word named" (gcdsp-faddr *cpu*) 1)
(fresh) (setf (gcdsp-pc *cpu*) #x4000) (gcdsp-step *cpu*)
(want "a fetch at #x4000: refused" (gcdsp-refused *cpu*) +refused-unmapped-fetch+)
(fresh) (run '((si :m #x00 :i 1) (lri :d 0 :i #x1000) (srr :d 0 :s 24)) 3)
(want "a write to the coefficients: refused" (gcdsp-refused *cpu*) +refused-unmapped-write+)
(want "its address named" (gcdsp-faddr *cpu*) #x1000)
(fresh) (run '((lr :d 24 :m #xFFFE)))
(want "a hardware register, no machine: refused" (gcdsp-refused *cpu*) +refused-ifx+)
(want "its address named" (gcdsp-faddr *cpu*) #xFFFE)
(fresh) (run '((lri :d 12 :i 1) (lri :d 12 :i 2) (lri :d 12 :i 3) (lri :d 12 :i 4) (lri :d 12 :i 5)
               (lri :d 12 :i 6) (lri :d 12 :i 7) (lri :d 12 :i 8) (lri :d 12 :i 9)) 9)
(want "a ninth call stack push: refused" (gcdsp-refused *cpu*) +refused-stack+)
(want "the call stack named ($st0, 12)" (gcdsp-faddr *cpu*) 12)
(want "the eight pushed kept" (aref (gcdsp-sn *cpu*) 0) 8)
(fresh) (run '((mrr :d 24 :s 13)))
(want "a pop of the empty data stack: refused" (gcdsp-refused *cpu*) +refused-stack+)

(format t "~D wrong~%" *fails*)
(unless (= *fails* 0) (error "the GameCube DSP's semantics differ from the manual's"))
