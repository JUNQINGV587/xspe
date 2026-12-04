;;;; int.lisp - the Alpha integer instructions: operate, memory, branches, jumps, the lock, the miscellaneous ones.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [AAH] 4.2-4.6 and 4.11 *(unverified: the handbook is not at hand; each
;;;; operation as the handbook's pseudo-code gives it, from memory)*.
;;;;
;;;; The operate format reads Ra and Rb, or Ra and an 8-bit literal
;;;; zero-extended (defopr), and writes Rc. A longword result is the low 32
;;;; bits sign-extended (core's set-reg-ext :sign). A /V instruction writes
;;;; its truncated result and then, on a signed overflow, takes an
;;;; arithmetic trap with IOV (state.lisp, "imprecise").
;;;;
;;;; A memory instruction's address is Rb + SEXT(disp). LDQ_U and STQ_U
;;;; clear the low 3 bits of the address; every other access of more than
;;;; a byte is an alignment fault at an address that is not a multiple of
;;;; its size. A load to R31 is done and its value dropped; the handbook
;;;; makes such a load a prefetch whose faults are not reported on some
;;;; implementations *(unverified)*: not described, a named gap
;;;; (README.md).
;;;;
;;;; LDx_L sets the lock flag and records the lock range of the address
;;;; (the model's :lock-range). STx_C stores and writes 1 to Ra when the
;;;; flag is set and the address is in the recorded range, else stores
;;;; nothing and writes 0; it clears the flag either way [AAH] 4.2.5 and
;;;; 5.5 *(unverified)*. Another processor's or a device's write to the
;;;; range clears the flag: that is the machine's (alpha-lock is a slot of
;;;; the state).
;;;;
;;;; Two cases between LDx_L and STx_C (decision I; [AAH] 4.2.5
;;;; *(unverified: from memory, the handbook not at hand)*):
;;;;
;;;;   - a store of this processor to the locked range: the handbook, as
;;;;     remembered, does not call it UNPREDICTABLE; it says that another
;;;;     memory access of the processor between the two "may always fail on
;;;;     some implementations", so the STx_C may fail. The description
;;;;     takes that outcome: such a store (st, state.lisp) clears the lock
;;;;     flag, and the STx_C fails. The maintainer chose (b) on this reading.
;;;;   - a STx_C to another range than the LDx_L's with the flag set: its
;;;;     outcome is UNPREDICTABLE in the handbook *(unverified)*: refused
;;;;     (+refused-unpredictable+), never a guessed success or failure.

(in-package :isa.alpha)

;;; ---- helpers ---------------------------------------------------------------------

;; the memory format's address: Rb + SEXT(disp)
(defmacro mem-va () `(wrap 64 (+ (reg r rb) (sext 16 disp))))

;; the branch format's target: the updated PC + 4 * SEXT(disp)
(defmacro br-target () `(pc-rel (* 4 (sext 21 disp))))

;; a longword result into Rc
(defmacro set-rc32 (v) `(set-reg-ext r rc 32 ,v :sign))

;; an integer overflow trap after Rc was written (header)
(defmacro iov-trap-when (test)
  `(when ,test (arith-trap :overflow +sum-iov+ rc)))

;; a byte-wise sum: (byte-terms i form) is the OR of FORM << i for i 0..7
(defmacro byte-terms (i form)
  `(logior ,@(loop for k below 8 collect `(ash (let ((,i ,k)) (declare (ignorable ,i)) ,form) ,k))))

;;; ---- arithmetic ------------------------------------------------------------------

(defopr addl (b) (:doc "Add Longword") (set-rc32 (+ (reg r ra) b)))
(defopr addq (b) (:doc "Add Quadword") (set-reg r rc (wrap 64 (+ (reg r ra) b))))
(defopr subl (b) (:doc "Subtract Longword") (set-rc32 (- (reg r ra) b)))
(defopr subq (b) (:doc "Subtract Quadword") (set-reg r rc (wrap 64 (- (reg r ra) b))))
(defopr s4addl (b) (:doc "Scaled Add Longword by 4") (set-rc32 (+ (ash (reg r ra) 2) b)))
(defopr s8addl (b) (:doc "Scaled Add Longword by 8") (set-rc32 (+ (ash (reg r ra) 3) b)))
(defopr s4subl (b) (:doc "Scaled Subtract Longword by 4") (set-rc32 (- (ash (reg r ra) 2) b)))
(defopr s8subl (b) (:doc "Scaled Subtract Longword by 8") (set-rc32 (- (ash (reg r ra) 3) b)))
(defopr s4addq (b) (:doc "Scaled Add Quadword by 4") (set-reg r rc (wrap 64 (+ (ash (reg r ra) 2) b))))
(defopr s8addq (b) (:doc "Scaled Add Quadword by 8") (set-reg r rc (wrap 64 (+ (ash (reg r ra) 3) b))))
(defopr s4subq (b) (:doc "Scaled Subtract Quadword by 4") (set-reg r rc (wrap 64 (- (ash (reg r ra) 2) b))))
(defopr s8subq (b) (:doc "Scaled Subtract Quadword by 8") (set-reg r rc (wrap 64 (- (ash (reg r ra) 3) b))))

(defopr addl/v (b) (:doc "Add Longword, integer overflow enabled")
  (let ((a (reg r ra)))
    (set-rc32 (+ a b))
    (iov-trap-when (= (add-overflow 32 a b) 1))))
(defopr addq/v (b) (:doc "Add Quadword, integer overflow enabled")
  (let ((a (reg r ra)))
    (set-reg r rc (wrap 64 (+ a b)))
    (iov-trap-when (= (add-overflow 64 a b) 1))))
(defopr subl/v (b) (:doc "Subtract Longword, integer overflow enabled")
  (let ((a (reg r ra)))
    (set-rc32 (- a b))
    (iov-trap-when (= (sub-overflow 32 a b) 1))))
(defopr subq/v (b) (:doc "Subtract Quadword, integer overflow enabled")
  (let ((a (reg r ra)))
    (set-reg r rc (wrap 64 (- a b)))
    (iov-trap-when (= (sub-overflow 64 a b) 1))))

;; MULL: the low 32 bits of the product, sign-extended; /V: the product
;; of the longword operands does not fit a signed longword *(unverified)*
(defopr mull (b) (:doc "Multiply Longword") (set-rc32 (* (reg r ra) b)))
(defopr mulq (b) (:doc "Multiply Quadword") (set-reg r rc (wrap 64 (* (reg r ra) b))))
(defopr umulh (b) (:doc "Unsigned Multiply Quadword High") (set-reg r rc (mulh 64 (reg r ra) b)))
(defopr mull/v (b) (:doc "Multiply Longword, integer overflow enabled")
  (let ((p (* (sext 32 (reg r ra)) (sext 32 b))))
    (set-rc32 p)
    (iov-trap-when (/= p (sext 32 p)))))
(defopr mulq/v (b) (:doc "Multiply Quadword, integer overflow enabled")
  (let* ((a (reg r ra)) (lo (wrap 64 (* a b))) (hi (mulh 64 a b :signed)))
    (set-reg r rc lo)
    (iov-trap-when (/= hi (if (= (bit-at lo 63) 1) (ones 64) 0)))))

;;; ---- compares ---------------------------------------------------------------------

(defopr cmpeq (b) (:doc "Compare Signed Quadword Equal") (set-reg r rc (b2i (= (reg r ra) b))))
(defopr cmplt (b) (:doc "Compare Signed Quadword Less Than")
  (set-reg r rc (b2i (< (sext 64 (reg r ra)) (sext 64 b)))))
(defopr cmple (b) (:doc "Compare Signed Quadword Less Than or Equal")
  (set-reg r rc (b2i (<= (sext 64 (reg r ra)) (sext 64 b)))))
(defopr cmpult (b) (:doc "Compare Unsigned Quadword Less Than") (set-reg r rc (b2i (< (reg r ra) b))))
(defopr cmpule (b) (:doc "Compare Unsigned Quadword Less Than or Equal") (set-reg r rc (b2i (<= (reg r ra) b))))
;; CMPBGE: bit i of Rc is 1 when byte i of Ra >= byte i of Rbv, unsigned
(defopr cmpbge (b) (:doc "Compare Byte")
  (let ((a (reg r ra)))
    (set-reg r rc (byte-terms i (b2i (>= (lane-le 8 a i) (lane-le 8 b i)))))))

;;; ---- logical and conditional moves --------------------------------------------------

(defopr and (b) (:doc "Logical Product") (set-reg r rc (logand (reg r ra) b)))
(defopr andnot (b) (:doc "Logical Product with Complement (BIC)") (set-reg r rc (logandc2 (reg r ra) b)))
(defopr or (b) (:doc "Logical Sum (BIS)") (set-reg r rc (logior (reg r ra) b)))
(defopr ornot (b) (:doc "Logical Sum with Complement") (set-reg r rc (wrap 64 (logorc2 (reg r ra) b))))
(defopr xor (b) (:doc "Logical Difference") (set-reg r rc (logxor (reg r ra) b)))
(defopr eqv (b) (:doc "Logical Equivalence") (set-reg r rc (wrap 64 (lognot (logxor (reg r ra) b)))))

;; CMOVxx: Rc <- Rbv when Ra satisfies the test, else Rc unchanged
(defmacro defcmov (name doc test)
  `(defopr ,name (b) (:doc ,doc)
     (let ((a (reg r ra)))
       (declare (ignorable a))
       (when ,test (set-reg r rc b)))))
(defcmov cmoveq "Conditional Move if Equal to Zero" (= a 0))
(defcmov cmovne "Conditional Move if Not Equal to Zero" (/= a 0))
(defcmov cmovlt "Conditional Move if Less Than Zero" (= (bit-at a 63) 1))
(defcmov cmovge "Conditional Move if Greater Than or Equal to Zero" (= (bit-at a 63) 0))
(defcmov cmovle "Conditional Move if Less Than or Equal to Zero" (or (= (bit-at a 63) 1) (= a 0)))
(defcmov cmovgt "Conditional Move if Greater Than Zero" (and (= (bit-at a 63) 0) (/= a 0)))
(defcmov cmovlbs "Conditional Move if Low Bit Set" (= (bit-at a 0) 1))
(defcmov cmovlbc "Conditional Move if Low Bit Clear" (= (bit-at a 0) 0))

;;; ---- shifts ------------------------------------------------------------------------
;;;
;;; The shift count is Rbv<5:0>.

(defopr sll (b) (:doc "Shift Left Logical") (set-reg r rc (wrap 64 (ash (reg r ra) (wrap 6 b)))))
(defopr srl (b) (:doc "Shift Right Logical") (set-reg r rc (ash (reg r ra) (- (wrap 6 b)))))
(defopr sra (b) (:doc "Shift Right Arithmetic")
  (set-reg r rc (wrap 64 (ash (sext 64 (reg r ra)) (- (wrap 6 b))))))

;;; ---- AMASK, IMPLVER ----------------------------------------------------------------
;;;
;;; AMASK: Rc <- Rbv with the bits of the extensions the model has
;;; cleared; IMPLVER: Rc <- the model's implementation version [AAH] 4.11.?
;;; *(unverified)*. binutils marks both "ev56 but": the 21064 and 21164
;;; give the same results (no extension, their family's version), which
;;; the models' properties give.

(defopr amask (b) (:doc "Architecture Mask") (set-reg r rc (logandc2 b (model-value :amask))))
(defalpha implver (:doc "Implementation Version") (set-reg r rc (model-value :implver)))

;;; ---- memory ------------------------------------------------------------------------

(defalpha lda (:doc "Load Address") (set-reg r ra (mem-va)))
(defalpha ldah (:doc "Load Address High")
  (set-reg r ra (wrap 64 (+ (reg r rb) (* 65536 (sext 16 disp))))))

(defalpha ldl (:doc "Load Sign-Extended Longword") (set-reg-ext r ra 32 (ld 32 (mem-va)) :sign))
(defalpha ldq (:doc "Load Quadword") (set-reg r ra (ld 64 (mem-va))))
(defalpha ldq_u (:doc "Load Unaligned Quadword") (set-reg r ra (mem 64 (logandc2 (mem-va) 7))))
(defalpha stl (:doc "Store Longword") (st 32 (mem-va) (reg r ra)))
(defalpha stq (:doc "Store Quadword") (st 64 (mem-va) (reg r ra)))
(defalpha stq_u (:doc "Store Unaligned Quadword") (st 64 (logandc2 (mem-va) 7) (reg r ra)))

;; BWX
(defalpha ldbu (:doc "Load Zero-Extended Byte") (set-reg r ra (ld 8 (mem-va))))
(defalpha ldwu (:doc "Load Zero-Extended Word") (set-reg r ra (ld 16 (mem-va))))
(defalpha stb (:doc "Store Byte") (st 8 (mem-va) (reg r ra)))
(defalpha stw (:doc "Store Word") (st 16 (mem-va) (reg r ra)))

(defmacro deflockld (name doc n)
  `(defalpha ,name (:doc ,doc)
     (let* ((va (mem-va)) (v (ld ,n va)))
       (set-reg lock 1)
       (set-reg lock-addr (logandc2 va (- (model-value :lock-range) 1)))
       ,(if (= n 32) `(set-reg-ext r ra 32 v :sign) `(set-reg r ra v)))))
(deflockld ldl_l "Load Sign-Extended Longword Locked" 32)
(deflockld ldq_l "Load Quadword Locked" 64)

(defmacro deflockst (name doc n)
  `(defalpha ,name (:doc ,doc)
     (let ((va (mem-va)))
       (aligned-check ,n va :store)
       (when (and (= (reg lock) 1) (/= (logandc2 va (- (model-value :lock-range) 1)) (reg lock-addr)))
         (refuse +refused-unpredictable+))
       (if (= (reg lock) 1)
           (progn (set-mem ,n va (wrap ,n (reg r ra)))
                  (set-reg r ra 1))
           (set-reg r ra 0))
       (set-reg lock 0))))
(deflockst stl_c "Store Longword Conditional" 32)
(deflockst stq_c "Store Quadword Conditional" 64)

;;; ---- branches and jumps --------------------------------------------------------------

(defmacro defbr (name doc test)
  `(defalpha ,name (:doc ,doc) (:shadow-end t)
     (let ((a (reg r ra)))
       (declare (ignorable a))
       (when ,test (branch-to (br-target))))))
(defbr beq "Branch if Register Equal to Zero" (= a 0))
(defbr bne "Branch if Register Not Equal to Zero" (/= a 0))
(defbr blt "Branch if Register Less Than Zero" (= (bit-at a 63) 1))
(defbr bge "Branch if Register Greater Than or Equal to Zero" (= (bit-at a 63) 0))
(defbr ble "Branch if Register Less Than or Equal to Zero" (or (= (bit-at a 63) 1) (= a 0)))
(defbr bgt "Branch if Register Greater Than Zero" (and (= (bit-at a 63) 0) (/= a 0)))
(defbr blbc "Branch if Low Bit Clear" (= (bit-at a 0) 0))
(defbr blbs "Branch if Low Bit Set" (= (bit-at a 0) 1))

;; BR and BSR differ only in their branch prediction hint
(defalpha br (:doc "Unconditional Branch") (:shadow-end t)
  (let ((tg (br-target)))
    (set-reg r ra (link-address))
    (branch-to tg)))
(defalpha bsr (:doc "Branch to Subroutine") (:shadow-end t)
  (let ((tg (br-target)))
    (set-reg r ra (link-address))
    (branch-to tg)))

;; JMP, JSR, RET and JSR_COROUTINE: tmp <- Rbv AND NOT 3; Ra <- PC + 4;
;; PC <- tmp (Rb is read before Ra is written); they differ only in their
;; hints to the return stack
(defmacro defjump (name doc)
  `(defalpha ,name (:doc ,doc) (:shadow-end t)
     (let ((tg (logandc2 (reg r rb) 3)))
       (set-reg r ra (link-address))
       (branch-to tg))))
(defjump jmp "Jump")
(defjump jsr "Jump to Subroutine")
(defjump ret "Return from Subroutine")
(defjump jcr "Jump to Subroutine Return (JSR_COROUTINE)")

;;; ---- miscellaneous ----------------------------------------------------------------
;;;
;;; The barriers MB and WMB order memory accesses between processors and
;;; devices: one processor on the core's memory sees its own accesses in
;;; order, so they do nothing here. TRAPB and EXCB wait until the
;;; arithmetic traps of the instructions before them are reported: the
;;; description reports a trap at its instruction (state.lisp), so they do
;;; nothing either. FETCH and FETCH_M are hints that never fault. ECB,
;;; WH64 and WH64EN are cache hints; after WH64 the contents of the
;;; aligned 64-byte block are UNPREDICTABLE until written [AAH] 4.11.?
;;; *(unverified)*: they keep their value here (model-choice). Each is
;;; still a block end of its own for a recompiler only where it writes a
;;; pc, so none is.

(defalpha mb (:doc "Memory Barrier") 0)
(defalpha wmb (:doc "Write Memory Barrier") 0)
(defalpha trapb (:doc "Trap Barrier") (:shadow-end t) 0)
(defalpha excb (:doc "Exception Barrier") (:shadow-end t) 0)
(defalpha fetch (:doc "Prefetch Data") 0)
(defalpha fetch_m (:doc "Prefetch Data, Modify Intent") 0)
(defalpha ecb (:doc "Evict Data Cache Block") 0)
(defalpha wh64 (:doc "Write Hint 64 Bytes") 0)
(defalpha wh64en (:doc "Write Hint 64 Bytes, Evict Next") 0)

;; RPCC: Ra <- the cycle counter (state.lisp)
(defalpha rpcc (:doc "Read Process Cycle Counter") (set-reg r ra (reg pcc)))

;; RC and RS: Ra <- the interrupt flag, then the flag <- 0 or 1 (VAX
;; compatibility); the PALcode's return from an interrupt sets it, the
;; machine's [AAH] 4.11.? *(unverified)*
(defalpha rc (:doc "Read and Clear") (set-reg r ra (reg intr)) (set-reg intr 0))
(defalpha rs (:doc "Read and Set") (set-reg r ra (reg intr)) (set-reg intr 1))
