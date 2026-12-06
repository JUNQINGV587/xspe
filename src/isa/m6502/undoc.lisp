;;;; undoc.lisp - the NMOS 6502's undocumented opcodes: the combined operations, the NOPs, JAM, and the unstable ones named as such.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The opcodes [MCS6500] does not list do something on every NMOS part, and
;;;; C64 and NES software uses them (the C64's demos and copy protections,
;;;; NES games that use SLO, LAX, the NOPs). [NMOS-NMS] describes each; the
;;;; cycles are their modes' (DEFOP) as for the documented ones [64DOC].
;;;; Every model with :undoc (the NMOS ones) has them, in both modes of a
;;;; build (they are no LLE-only detail).
;;;;
;;;; The unstable ones depend on the part, its temperature, or what the bus
;;;; carries at that cycle [NMOS-NMS] "Unstable opcodes":
;;;;   ANE ($8B), LXA ($AB)  A ORed with a "magic" constant first: the
;;;;                         constant differs between parts ($00, $EE, $EF,
;;;;                         $FE, $FF are reported); this description takes
;;;;                         $EE, a MODEL-CHOICE ([SST65X02]'s value)
;;;;   SHA ($93 $9F), SHX ($9E), SHY ($9C), TAS ($9B)  the value stored is
;;;;                         ANDed with the high byte of the base address
;;;;                         plus 1, and on a page crossing that value
;;;;                         becomes the high byte of the address; the AND
;;;;                         drops out when RDY stops the CPU in that cycle
;;;;                         (a C64's badline): that case is not described
;;;;                         (the machine's DMA is not seen here) and is
;;;;                         named a gap in README.md

(in-package :isa.m6502)

;;; ---- combined read-modify-write operations -----------------------------------------------

;; SLO: M <- M << 1, A <- A OR M
(defop (slo :undoc) "Shift Left then OR (ASO)" :rmw
    ((:zp #x07) (:zpx #x17) (:abs #x0F) (:absx #x1F) (:absy #x1B) (:indx #x03) (:indy #x13))
  (let ((r (shift-op :asl v))) (load-r +ra+ (logior (wrap 8 (reg-a)) r)) r))

;; RLA: M <- M rotated left, A <- A AND M
(defop (rla :undoc) "Rotate Left then AND" :rmw
    ((:zp #x27) (:zpx #x37) (:abs #x2F) (:absx #x3F) (:absy #x3B) (:indx #x23) (:indy #x33))
  (let ((r (shift-op :rol v))) (load-r +ra+ (logand (reg-a) r)) r))

;; SRE: M <- M >> 1, A <- A XOR M
(defop (sre :undoc) "Shift Right then EOR (LSE)" :rmw
    ((:zp #x47) (:zpx #x57) (:abs #x4F) (:absx #x5F) (:absy #x5B) (:indx #x43) (:indy #x53))
  (let ((r (shift-op :lsr v))) (load-r +ra+ (logxor (wrap 8 (reg-a)) r)) r))

;; RRA: M <- M rotated right, A <- A + M + C (ADC, the decimal mode's included)
(defop (rra :undoc) "Rotate Right then ADC" :rmw
    ((:zp #x67) (:zpx #x77) (:abs #x6F) (:absx #x7F) (:absy #x7B) (:indx #x63) (:indy #x73))
  (let ((r (shift-op :ror v))) (adc-op r) r))

;; DCP: M <- M - 1, compare A with M
(defop (dcp :undoc) "Decrement then Compare (DCM)" :rmw
    ((:zp #xC7) (:zpx #xD7) (:abs #xCF) (:absx #xDF) (:absy #xDB) (:indx #xC3) (:indy #xD3))
  (let ((r (wrap 8 (- v 1)))) (compare (reg-a) r) r))

;; ISC: M <- M + 1, A <- A - M - (1 - C) (SBC, the decimal mode's included)
(defop (isc :undoc) "Increment then SBC (ISB, INS)" :rmw
    ((:zp #xE7) (:zpx #xF7) (:abs #xEF) (:absx #xFF) (:absy #xFB) (:indx #xE3) (:indy #xF3))
  (let ((r (wrap 8 (+ v 1)))) (sbc-op r) r))

;;; ---- loads and stores of A AND X -----------------------------------------------------------

(defop (lax :undoc) "Load A and X" :read
    ((:zp #xA7) (:zpy #xB7) (:abs #xAF) (:absy #xBF) (:indx #xA3) (:indy #xB3))
  (load-r +ra+ v)
  (set-r8 +rx+ v))

(defop (sax :undoc) "Store A AND X (AXS, AAX)" :write
    ((:zp #x87) (:zpy #x97) (:abs #x8F) (:indx #x83))
  (logand (reg-a) (reg-x)))

;;; ---- immediate operations ------------------------------------------------------------------

;; ANC: A <- A AND imm, C <- N
(defop (anc :undoc) "AND then copy N to C" :read ((:imm #x0B) (:imm #x2B))
  (let ((r (logand (reg-a) v))) (load-r +ra+ r) (set-reg-field p c (bit-at r 7))))

;; ALR: A <- (A AND imm) >> 1
(defop (alr :undoc) "AND then LSR (ASR)" :read ((:imm #x4B))
  (load-r +ra+ (shift-op :lsr (logand (reg-a) v))))

;; ARR: A <- (A AND imm) rotated right, with its own flags; in decimal mode
;; the result is adjusted digit by digit [NMOS-NMS] "ARR"
(defop (arr :undoc) "AND then ROR" :read ((:imm #x6B))
  (let* ((tv (logand (reg-a) v))
         (r (logior (ash tv -1) (ash (flag c) 7))))
    (if (decimal-on)
        (let* ((lo (if (> (+ (logand tv #xF) (logand tv 1)) 5)
                       (logior (logand r #xF0) (logand (+ r 6) #xF))
                       r))
               (carry (b2i (> (+ (logand tv #xF0) (logand tv #x10)) #x50))))
          (set-reg-fields p n (flag c) z (b2i (= r 0)) v (bit-at (logxor tv r) 6) c carry)
          (set-r8 +ra+ (if (= carry 1) (wrap 8 (+ lo #x60)) lo)))
        (progn
          (load-r +ra+ r)
          (set-reg-fields p c (bit-at r 6) v (logxor (bit-at r 6) (bit-at r 5)))))))

;; SBX: X <- (A AND X) - imm, the flags as CMP's (no decimal mode, no V)
(defop (sbx :undoc) "A AND X minus Immediate to X (AXS)" :read ((:imm #xCB))
  (let ((ax (logand (reg-a) (reg-x))))
    (compare ax v)
    (set-r8 +rx+ (wrap 8 (- ax v)))))

;; USBC: the SBC immediate's twin
(defop (sbc :undoc) "Subtract with Borrow (USBC)" :read ((:imm #xEB))
  (sbc-op v))

;; ANE and LXA: unstable (the header); the constant is a model choice
(defop (ane :undoc) "OR Constant, AND X, AND Immediate (XAA): unstable" :read ((:imm #x8B))
  (load-r +ra+ (logand (logior (wrap 8 (reg-a)) (model-choice #xEE "[SST65X02]: ANE's constant")) (reg-x) v)))

(defop (lxa :undoc) "OR Constant, AND Immediate, to A and X (LAX #): unstable" :read ((:imm #xAB))
  (let ((r (logand (logior (wrap 8 (reg-a)) (model-choice #xEE "[SST65X02]: LXA's constant")) v)))
    (load-r +ra+ r)
    (set-r8 +rx+ r)))

;; LAS: A, X, S <- M AND S
(defop (las :undoc) "AND Memory with S to A, X, S (LAR)" :read ((:absy #xBB))
  (let ((r (logand v (wrap 8 (reg s)))))
    (load-r +ra+ r)
    (set-r8 +rx+ r)
    (set-reg s r)))

;;; ---- the stores ANDed with the address's high byte (unstable: the header) -------------------

;; the value VALUE ANDed with the base address's high byte plus 1, stored at
;; BASE + INDEX; on a page crossing that value is the address's high byte
(defmacro sh-store (base index value last)
  "a DMA's halt on the address's fix read, the cycle before the write (RDY low two cycles before the write, in
   AccuracyCoin's words: the halt is the read after RDY falls) takes the high byte out: a plain store of VALUE at
   BASE + INDEX [ACCURACYCOIN \"SHA, SHX, SHY, SHS\", error 7]"
  `(let* ((base ,base) (ea (wrap 16 (+ base ,index))))
     (index-fix base ea ,last)
     (let* ((held (m6502-held cpu))
            (val (if (= held 1) ,value (logand ,value (wrap 8 (+ (ash base -8) 1))))))
       (bus-wr (if (and (= held 0) (crossed base ea)) (logior (ash val 8) (logand ea #xFF)) ea) val))))

(defop (sha :undoc) "Store A AND X AND (H + 1) (AHX): unstable" :none ((:absy #x9F))
  (fetch 1) (fetch 2)
  (sh-store addr (reg-y) (logand (reg-a) (reg-x)) 2))

(defop (sha :undoc) "Store A AND X AND (H + 1) (AHX): unstable" :none ((:indy #x93))
  (fetch 1)
  (sh-store (zp-word zp) (reg-y) (logand (reg-a) (reg-x)) 1))

(defop (shx :undoc) "Store X AND (H + 1) (SXA): unstable" :none ((:absy #x9E))
  (fetch 1) (fetch 2)
  (sh-store addr (reg-y) (wrap 8 (reg-x)) 2))

(defop (shy :undoc) "Store Y AND (H + 1) (SYA): unstable" :none ((:absx #x9C))
  (fetch 1) (fetch 2)
  (sh-store addr (reg-x) (wrap 8 (reg-y)) 2))

(defop (tas :undoc) "S <- A AND X, store S AND (H + 1) (SHS): unstable" :none ((:absy #x9B))
  (fetch 1) (fetch 2)
  (set-reg s (logand (reg-a) (reg-x)))
  (sh-store addr (reg-y) (wrap 8 (reg s)) 2))

;;; ---- the NOPs: they spend their mode's cycles, the reads included ---------------------------

(defop (nop :undoc) "No Operation" :imp
    ((:imp #x1A) (:imp #x3A) (:imp #x5A) (:imp #x7A) (:imp #xDA) (:imp #xFA))
  nil)

(defop (nop :undoc) "No Operation (reads its operand)" :read
    ((:imm #x80) (:imm #x82) (:imm #x89) (:imm #xC2) (:imm #xE2)
     (:zp #x04) (:zp #x44) (:zp #x64)
     (:zpx #x14) (:zpx #x34) (:zpx #x54) (:zpx #x74) (:zpx #xD4) (:zpx #xF4)
     (:abs #x0C)
     (:absx #x1C) (:absx #x3C) (:absx #x5C) (:absx #x7C) (:absx #xDC) (:absx #xFC))
  nil)

;;; ---- JAM: the CPU stops until RESET ------------------------------------------------------
;;;
;;; After the opcode and the next byte, the bus shows reads of $FFFF and
;;; $FFFE, then $FFFF on every cycle [SST65X02]; the step makes that cycle
;;; while the CPU is jammed (exec.lisp). The pc stays past the opcode.

(defop (jam :undoc) "Halt the CPU (KIL)" :none
    ((:imp #x02) (:imp #x12) (:imp #x22) (:imp #x32) (:imp #x42) (:imp #x52) (:imp #x62)
     (:imp #x72) (:imp #x92) (:imp #xB2) (:imp #xD2) (:imp #xF2))
  (fetch 1)
  (bus-rd #xFFFF)
  (bus-rd #xFFFE)
  (bus-rd #xFFFE)
  (setf (m6502-halt cpu) +halt-jam+))
