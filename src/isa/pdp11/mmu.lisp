;;;; mmu.lisp - the PDP-11's memory management (KT11-D, KT11-C, the 11/70's and the J-11's) and the processor's registers in the I/O page.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 9 *(unverified: the chapter's numbers)*, [SIMH] pdp11_cpu.c
;;;; (relocR, relocW, relocR_test, relocW_test, PLF_test, reloc_abort,
;;;; APR_rd, APR_wr, MMR012_*, MMR3_*).
;;;;
;;;; A virtual address has 16 bits: the page (bits 15-13, the APF), the
;;;; block in the page (12-6) and the byte in the block (5-0). An address
;;;; space (state.lisp) chooses 8 of the 64 page address registers (PAR)
;;;; and page descriptor registers (PDR): mode (kernel 0, supervisor 1,
;;;; user 3) * 16 + D * 8 + page. With MMR0 bit 0 (enable) clear the
;;;; physical address is the virtual one, the top 8 KB the I/O page. Else:
;;;;
;;;;   PA = PAR * 64 + (VA & 17777), in 18 bits, or in 22 with MMR3 bit 4
;;;;        (a 22-bit model); in 18 bits, from 760000 the I/O page
;;;;
;;;; after the PDR's checks: the access control field (bits 2-0: the
;;;; 11/45's and 11/70's eight codes with their trap modes, :mmu-traps;
;;;; the others' bits 2-1, 0 non-resident 2 read-only 6 read/write) and the
;;;; page length (bits 14-8, the blocks of the page; bit 3, ED, an
;;;; expansion downward): a failed check is an abort through 250, with
;;;; MMR0's error bits (15 non-resident, 14 page length, 13 read-only) and
;;;; the page (bits 6-1: the APR index); a check of the trap modes sets
;;;; MMR0's trap bit (12) and, with traps enabled (bit 9), requests the
;;;; trap through 250 after the instruction. A write sets the PDR's W bit
;;;; (6), a trap mode's access the A bit (7). With MMR0's error bits set the
;;;; registers are frozen: MMR0's page, MMR1 and MMR2 are not updated.
;;;;
;;;; MMR1 records the register changes of the instruction's addressing
;;;; modes (two, a byte each: the register in bits 2-0, the change in
;;;; bits 7-3), MMR2 the instruction's address; the step clears MMR1 and
;;;; loads MMR2 before each instruction (exec.lisp). MMR3 (the 11/45, 11/70,
;;;; J-11) enables D space per mode (bit 2 kernel, 1 supervisor, 0 user),
;;;; CSM (3, the J-11), 22-bit addresses (4) and the Unibus map (5).
;;;;
;;;; The processor's own registers sit in the I/O page; an access there
;;;; reaches them: PSW 777776, stack limit 777774 (:register), PIRQ
;;;; 777772 (:pirq), MMR0-2 777572-777576, MMR3 772516, the PARs and PDRs
;;;; (772200-772376 supervisor and kernel, 777600-777676 user: per block
;;;; the I PDRs, the D PDRs, the I PARs, the D PARs), each at the top of the
;;;; model's physical space [SIMH] pdp11_io.c, pdp11_cpumod.c. A write of a
;;;; PAR or PDR clears its A and W bits. Every other address of the I/O
;;;; page (the devices, the general registers at 777700, the CPU error
;;;; register, the 11/70's memory system registers; on the LSI-11 the
;;;; whole page, its PSW having no address) is refused
;;;; (+refused-iopage+): the machine's bus is not described, and the
;;;; maintainer chose to wait for it rather than take the page as memory.
;;;; So no address is nonexistent yet (no bus time-out trap).

(in-package :isa.pdp11)

;; the top of the physical space: the bits of a physical address (header)
(defmacro phys-bits (&environment env)
  (ecase (env-model-prop env :mmu)
    ((nil) 16)
    ((:kt11d :kt11c) 18)
    ((:kt11c22 :kdj11) 22)))

;; the physical address of the I/O page's word at 17xxxxx (the offset in
;; the top 8 KB, octal 160000 + x in 16 bits)
(defmacro io-addr (a16) `(logior (- (ash 1 (phys-bits)) #o20000) (logand ,a16 #o17777)))

;; the APR index of VA in space SP
(defmacro apr-index (va sp) `(logior ,sp (bit-field ,va 13 3)))

;; does MMR3 enable D space for MODE? -> the space's D bit
(defpdpfn (dspace (unsigned-byte 8)) ((mode (unsigned-byte 2)))
  (let ((bit (case mode (0 2) (1 1) (t 0))))
    (logior (ash mode 4) (ash (bit-at (reg mmr3) bit) 3))))

;; MMR0 not frozen: no error bit set
(defmacro mm-update-p () `(= (bit-field (reg mmr0) 13 3) 0))

;; record an abort of page IDX with error bits ERR and raise it
(defmacro mmu-abort (err idx va access)
  `(progn
     (when (mm-update-p)
       (set-reg mmr0 (logior (logand (reg mmr0) (lognot #o176)) (ash ,idx 1) ,err)))
     (raise :page-fault :address ,va :access ,access)))

;; a page length error: the block of VA against the PDR's length and direction
(defmacro plf-error-p (va pdr)
  `(let ((blk (bit-field ,va 6 7)) (plf (bit-field ,pdr 8 7)))
     (if (= (bit-at ,pdr 3) 1) (< blk plf) (> blk plf))))

;; a trap mode's access (:mmu-traps): A set, MMR0's trap bit, the trap
;; requested when enabled and not already pending
(defmacro mmu-trap (idx)
  `(let ((old (reg mmr0)))
     (set-reg pdr ,idx (logior (reg pdr ,idx) #o200))
     (set-reg mmr0 (logior old #o10000))
     (when (= (bit-at old 9) 1)
       (when (mm-update-p)
         (set-reg mmr0 (logior (logand (reg mmr0) (lognot #o176)) (ash ,idx 1))))
       (when (= (bit-at old 12) 0)
         (request-trap +exc-mme+)))))

;; the physical address of VA in space SP for a read (WRITE 0) or a write
;; (1): the checks above, or an abort
(defpdpfn (reloc (unsigned-byte 32)) ((va (unsigned-byte 16)) (sp (unsigned-byte 8)) (write (unsigned-byte 1)))
  (prop-case :mmu
    ((nil) va)
    (t
     (if (= (bit-at (reg mmr0) 0) 0)
         (if (>= va #o160000) (io-addr va) va)
         (let* ((idx (apr-index va sp)) (pdr (reg pdr idx)) (acf (bit-field pdr 0 3)))
           ;; the access control field
           (if (= write 0)
               (if (model-has :mmu-traps)
                   (case acf
                     ((1 4) (mmu-trap idx))
                     ((2 5 6) nil)
                     (t (mmu-abort (logior #o100000 (if (plf-error-p va pdr) #o40000 0)) idx va :load)))
                   (unless (or (= acf 2) (= acf 6))
                     (mmu-abort (logior #o100000 (if (plf-error-p va pdr) #o40000 0)) idx va :load)))
               (if (model-has :mmu-traps)
                   (case acf
                     ((4 5) (mmu-trap idx))
                     (6 nil)
                     ((1 2) (mmu-abort (logior #o20000 (if (plf-error-p va pdr) #o40000 0)) idx va :store))
                     (t (mmu-abort (logior #o100000 (if (plf-error-p va pdr) #o40000 0)) idx va :store)))
                   (case acf
                     (6 nil)
                     (2 (mmu-abort (logior #o20000 (if (plf-error-p va pdr) #o40000 0)) idx va :store))
                     (t (mmu-abort (logior #o100000 (if (plf-error-p va pdr) #o40000 0)) idx va :store)))))
           ;; the page length
           (when (plf-error-p va pdr)
             (if (= write 1) (mmu-abort #o40000 idx va :store) (mmu-abort #o40000 idx va :load)))
           (when (= write 1)
             (set-reg pdr idx (logior (reg pdr idx) #o100)))
           (let ((pa (+ (ash (reg par idx) 6) (logand va #o17777))))
             (prop-case :mmu
               ((:kt11c22 :kdj11)
                (if (= (bit-at (reg mmr3) 4) 1)
                    (wrap 22 pa)
                    (let ((p (wrap 18 pa))) (if (>= p #o760000) (logior p #o17000000) p))))
               (t (wrap 18 pa)))))))))

;;; ---- the processor's registers in the I/O page ----------------------------------

;; is PA (a word's even address) one of the processor's registers?
;; -> its number: 1 PSW, 2 STKLIM, 3 PIRQ, 4 MMR0, 5 MMR1, 6 MMR2, 7 MMR3,
;; #x40 + i PDR i, #x80 + i PAR i; 0 none
(defpdpfn (cpu-reg (unsigned-byte 8)) ((pa (unsigned-byte 32)))
  (prop-case :mmu
    ((nil) 0)
    (t
     (let ((top (- (ash 1 (phys-bits)) #o20000)))
       (if (< pa top)
           0
           (let ((a (logand pa #o17777)))
             (cond
               ((= a #o17776) 1)
               ((and (= a #o17774) (= (prop-case :stack-limit (:register 1) (t 0)) 1)) 2)
               ((and (= a #o17772) (model-has :pirq)) 3)
               ((= a #o17572) 4) ((= a #o17574) 5) ((= a #o17576) 6)
               ((and (= a #o12516) (/= (model-value :mmr3-mask) 0)) 7)
               ;; the APRs: 172200-172376 (supervisor, kernel), 177600-177676 (user)
               ((or (and (>= a #o12200) (< a #o12400)) (and (>= a #o17600) (< a #o17700)))
                (let* ((sub (bit-field a 1 4))           ; D * 8 + page
                       (mode (if (>= a #o17600) 3 (if (= (bit-at a 6) 0) 1 0)))
                       (idx (logior (ash mode 4) sub)))
                  (if (and (= mode 1) (= (prop-case :modes (:ksu 0) (t 1)) 1))
                      0
                      (logior (if (= (bit-at a 5) 1) #x80 #x40) idx))))
               (t 0))))))))

(defpdpfn (cpu-reg-read (unsigned-byte 16)) ((n (unsigned-byte 8)))
  (cond
    ((>= n #x80) (logand (reg par (- n #x80)) (model-value :par-mask)))
    ((>= n #x40) (logand (reg pdr (- n #x40)) (model-value :pdr-mask)))
    (t (case n
         (1 (reg psw))
         (2 (reg stklim))
         (3 (reg pirq))
         (4 (logand (reg mmr0) (model-value :mmr0-mask)))
         (5 (reg mmr1))
         (6 (reg mmr2))
         (t (logand (reg mmr3) (model-value :mmr3-mask)))))))

;; the PIRQ register's write: the requests (bits 15-9) and the priority of
;; the highest in bits 7-5 and 3-1 [SIMH] put_PIRQ
(defmacro pirq-value (v)
  `(let* ((req (logand ,v #o177000)) (lvl (if (= req 0) 0 (- (integer-length req) 9))))
     (logior req (ash lvl 5) (ash lvl 1))))

(defpdpfn cpu-reg-write ((n (unsigned-byte 8)) (v (unsigned-byte 16)))
  (cond
    ((>= n #x80) (let ((i (- n #x80)))
                   (set-reg par i (logand v (model-value :par-mask)))
                   (set-reg pdr i (logand (reg pdr i) (lognot #o300)))))
    ((>= n #x40) (let ((i (- n #x40)))
                   (set-reg pdr i (logand v (model-value :pdr-mask) (lognot #o300)))))
    (t (case n
         ;; an explicit PSW write keeps T [SIMH] PSW_wr (HAS_EXPT: none of these models)
         (1 (mcall set-psw (logior (logand v (lognot #o20)) (logand (reg psw) #o20))))
         (2 (set-reg stklim (logand v #o177400)))
         (3 (set-reg pirq (pirq-value v)))
         (4 (set-reg mmr0 (logior (logand (reg mmr0) (lognot #o171401))
                                  (logand v (model-value :mmr0-mask) #o171401))))
         (7 (set-reg mmr3 (logand v (model-value :mmr3-mask))))
         (t nil))))
  0)

;;; ---- the accesses ---------------------------------------------------------------

;; the physical address PA is in the I/O page (the top 8 KB)
(defmacro io-page-p (pa) `(>= ,pa (- (ash 1 (phys-bits)) #o20000)))

;; N, the processor register at PA (cpu-reg), or a refusal when PA is
;; another address of the I/O page (header)
(defmacro io-check (pa n) `(when (and (= ,n 0) (io-page-p ,pa)) (refuse +refused-iopage+)))

(defmacro odd-check (va access &environment env)
  (if (env-model-has env :odd-trap)
      `(when (= (bit-at ,va 0) 1) (raise :address-error :address ,va :access ,access))
      nil))

(defpdpfn (read16 (unsigned-byte 16)) ((va (unsigned-byte 16)) (sp (unsigned-byte 8)))
  (odd-check va :load)
  (let* ((pa (logandc2 (mcall reloc va sp 0) 1)) (n (mcall cpu-reg pa)))
    (exit-if-raised)
    (io-check pa n)
    (if (= n 0) (mem 16 pa) (mcall cpu-reg-read n))))

(defpdpfn (read8 (unsigned-byte 8)) ((va (unsigned-byte 16)) (sp (unsigned-byte 8)))
  (let* ((pa (mcall reloc va sp 0)) (n (mcall cpu-reg (logandc2 pa 1))))
    (exit-if-raised)
    (io-check pa n)
    (if (= n 0) (mem 8 pa) (bit-field (mcall cpu-reg-read n) (* 8 (bit-at pa 0)) 8))))

(defpdpfn write16 ((va (unsigned-byte 16)) (sp (unsigned-byte 8)) (v (unsigned-byte 16)))
  (odd-check va :store)
  (let* ((pa (logandc2 (mcall reloc va sp 1) 1)))
    (exit-if-raised)
    (let ((n (mcall cpu-reg pa)))
      (io-check pa n)
      (if (= n 0) (set-mem 16 pa v) (mcall cpu-reg-write n v))))
  0)

(defpdpfn write8 ((va (unsigned-byte 16)) (sp (unsigned-byte 8)) (v (unsigned-byte 8)))
  (let ((pa (mcall reloc va sp 1)))
    (exit-if-raised)
    (let ((n (mcall cpu-reg (logandc2 pa 1))))
      (io-check pa n)
      (if (= n 0)
          (set-mem 8 pa v)
          (let ((old (mcall cpu-reg-read n)))
            (mcall cpu-reg-write n (if (= (bit-at pa 0) 1)
                                       (logior (logand old #xFF) (ash v 8))
                                       (logior (logand old #xFF00) v)))))))
  0)

;;; ---- MMR1 -----------------------------------------------------------------------

;; record that register R changed by DELTA: in undo on every model (the
;; step backs it out at an abort, exec.lisp), in MMR1 on a model with an
;; MMU while it is not frozen (the first change in the low byte, a second
;; in the high byte); R7 not recorded [SIMH] calc_MMR1
(defmacro note-reg-change (r delta &environment env)
  `(let ((rr ,r))
     (unless (= rr 7)
       (let ((b (logior (ash (wrap 5 ,delta) 3) rr)))
         (let ((u (pdp11-undo cpu)))
           (setf (pdp11-undo cpu) (if (= u 0) b (logior (logand u #xFF) (ash b 8)))))
         ,@(when (env-model-prop env :mmu)
             '((when (mm-update-p)
                 (let ((m (reg mmr1)))
                   (set-reg mmr1 (if (= m 0) b (logior (logand m #xFF) (ash b 8))))))))))))
