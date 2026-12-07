;; rview: a small ISA whose register files are views of others' bits (DEFREGS :alias, :join; docs/norm.md,
;; topic 1), for the tests of views (core_rview, isel_rview, lower_rview): MMX's registers on the x87's, the
;; vector registers of two widths over one storage

(in-package :core)

(defstruct (rvw (:conc-name rvw-))
  (gpr (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  ;; four 80-bit registers in 128-bit slots (the x87's R0-R3)
  (st (make-array 4 :element-type '(unsigned-byte 128) :initial-element 0)
   :type (simple-array (unsigned-byte 128) (4)))
  ;; two vector registers: the low 64 bits in VL, the high ones in VH
  (vl (make-array 2 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (2)))
  (vh (make-array 2 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (2)))
  (acc 0 :type (unsigned-byte 32)))

(defisa rvw :width 16 :endian :big :state rvw)

(defregs rvw
  (gpr :count 8 :width 32 :role :gpr)
  (st :count 4 :width 80 :storage 128)
  ;; the MMX registers: bits 63-0 of the x87's
  (mm :count 4 :width 64 :alias (st 0))
  ;; the exponent and sign of an x87 register, bits 79-64: what an MMX write sets to all ones
  (se :count 4 :width 16 :alias (st 64))
  (vl :count 2 :width 64)
  (vh :count 2 :width 64)
  ;; a 128-bit register of the two halves, and its middle 64 bits (half of each)
  (v :count 2 :width 128 :join (vl vh))
  (vmid :count 2 :width 64 :alias (v 32))
  (acc :width 32)
  ;; a view of one register: the accumulator's high half
  (acch :width 16 :alias (acc 16)))

;; an MMX move: MMn from two GPRs, the exponent bits all ones (as an MMX write sets them)
(definsn rvw mmw "0001 rd:2 ra:3 rb:3 ...."
  (set-reg mm rd (logior (ash (reg gpr ra) 32) (reg gpr rb)))
  (set-reg se rd #xFFFF))
;; an MMX register's halves to GPRs
(definsn rvw mmr "0010 rd:3 rb:2 ......."
  (set-reg gpr rd (wrap 32 (reg mm rb)))
  (set-reg gpr (wrap 3 (+ rd 1)) (bit-field (reg mm rb) 32 32)))
;; an x87 register's low word, read through the storage
(definsn rvw str "0011 rd:3 rb:2 ......." (set-reg gpr rd (wrap 32 (reg st rb))))
;; a GPR into an x87 register's low 64 bits, zero-extended: the rest of Rn
(definsn rvw stw "0100 rd:2 ra:3 ......." (set-reg st rd (reg gpr ra)))
;; a 128-bit register from four GPRs (ra .. ra+3), then its middle read back
(definsn rvw vw "0101 rd:1 ra:3 ........"
  (set-reg v rd (logior (ash (reg gpr (wrap 3 (+ ra 3))) 96) (ash (reg gpr (wrap 3 (+ ra 2))) 64)
                        (ash (reg gpr (wrap 3 (+ ra 1))) 32) (reg gpr ra))))
(definsn rvw vmr "0110 rd:3 rb:1 ........"
  (set-reg gpr rd (wrap 32 (reg vmid rb)))
  (set-reg gpr (wrap 3 (+ rd 1)) (bit-field (reg vmid rb) 32 32)))
;; the middle written alone: VL's high half and VH's low half
(definsn rvw vmw "0111 rd:1 ra:3 rb:3 ....."
  (set-reg vmid rd (logior (ash (reg gpr ra) 32) (reg gpr rb))))
;; the accumulator's high half: written, read, a narrower write kept below it
(definsn rvw ahw "1000 ra:3 ........." (set-reg acch (wrap 16 (reg gpr ra))))
(definsn rvw ahr "1001 rd:3 ........." (set-reg gpr rd (reg acch)))
(definsn rvw acw "1010 ra:3 ........." (set-reg acc (reg gpr ra)))
(definsn rvw ahx "1011 ra:3 ........." (set-reg-ext mm 0 32 (reg gpr ra) :keep))

(defun rvw-illegal (cpu insn)
  (declare (type rvw cpu) (type (unsigned-byte 16) insn) (ignore cpu insn))
  nil)
(define-executor rvw-execute rvw :illegal rvw-illegal)

(defun rvw-enc (name &rest fields) (apply #'isa-encode 'rvw name fields))

(defparameter *rvw-prog*
  (list (rvw-enc 'acw :ra 1)                        ; acc <- r1
        (rvw-enc 'ahw :ra 2)                        ; acc's high half <- r2's low 16 bits
        (rvw-enc 'ahr :rd 3)                        ; r3 <- acc's high half
        (rvw-enc 'stw :rd 1 :ra 4)                  ; R1 <- r4 (its exponent bits 0)
        (rvw-enc 'mmw :rd 1 :ra 5 :rb 6)            ; MM1 <- r5:r6, R1's bits 79-64 all ones
        (rvw-enc 'str :rd 0 :rb 1)                  ; r0 <- R1's low word: r6
        (rvw-enc 'mmr :rd 6 :rb 1)                  ; r6, r7 <- MM1's halves
        (rvw-enc 'ahx :ra 2)                        ; MM0's low word <- r2, its high word kept
        (rvw-enc 'vw :rd 1 :ra 0)                   ; V1 <- r3:r2:r1:r0
        (rvw-enc 'vmw :rd 0 :ra 3 :rb 4)            ; V0's bits 95-32 <- r3:r4
        (rvw-enc 'vmr :rd 4 :rb 1)))                ; r4, r5 <- V1's bits 95-32: r2, r1
