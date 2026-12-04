;;;; mmu.lisp - SuperH level 3 and 4 memory: P0-P4, the control registers, the UTLB and its exceptions, the store queues, the operand cache RAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Hand-worked from src/isa/sh/mmu.lisp's header ([SH4SM] 3, 4). The
;;;; programs run privileged (MD 1) at #x8C001000 (P1, physical
;;;; #x0C001000) with VBR #x8C004000.

(in-package :isa.sh)

(defconstant +org+ #x8C001000)

(defmacro with-mmu ((m forms &key (steps 1)) setup &body checks)
  `(let ((cpu (setup ,m (sh-assemble ,m ',forms +org+) :pc +org+ :sp #x8C008000)))
     (declare (ignorable cpu))
     ;; the words went to the logical address; the CPU fetches the physical
     (poke-words ,m #x0C001000 (sh-assemble ,m ',forms +org+))
     (setf (sh-vbr cpu) #x8C004000)
     ,@setup
     (steps ,m cpu ,steps)
     ,@checks))

;; a UTLB entry: VPN, PPN, size code (0 1K, 1 4K, 2 64K, 3 1M), PR, D, SH, ASID
(defun utlb-set (cpu i vpn ppn &key (sz 1) (pr 3) (d 1) (sh 1) (asid 0))
  (setf (aref (sh-utlbh cpu) i) (logior (logand vpn #xFFFFFC00) asid)
        (aref (sh-utlbl cpu) i) (logior (logand ppn #x1FFFFC00) #x100 (ash (ldb (byte 1 1) sz) 7)
                                        (ash pr 5) (ash (ldb (byte 1 0) sz) 4) (ash d 2) (ash sh 1))))

(defun mmu-sh4 (m)
  ;; P1 and P2 are the physical address
  (with-mmu (m ((mov.l.atm.n 2 1) (mov.l.atm.n 3 4)))
      ((poke32 m #x0C002000 #x11223344) (set-rr cpu 1 #x8C002000) (set-rr cpu 4 #xAC002000))
    (want m "p1 read" (rr cpu 2) #x11223344))
  (with-mmu (m ((mov.l.atm.n 2 1) (mov.l.atm.n 3 4)) :steps 2)
      ((poke32 m #x0C002000 #x11223344) (set-rr cpu 1 #x8C002000) (set-rr cpu 4 #xAC002000))
    (want m "p2 read" (rr cpu 3) #x11223344))
  ;; AT = 0: P0 is the physical address too
  (with-mmu (m ((mov.l.atm.n 2 1))) ((poke32 m #x0C002000 #x55) (set-rr cpu 1 #x0C002000))
    (want m "p0 at=0" (rr cpu 2) #x55))
  ;; the control registers: MMUCR, PTEH; TI clears the entries and reads 0
  (with-mmu (m ((mov.l.m.atn 1 2) (mov.l.atm.n 3 1)) :steps 2)
      ((set-rr cpu 1 #xFF000010) (set-rr cpu 2 #x105) (utlb-set cpu 3 #x400000 #x0C002000))
    (want m "mmucr at, ti reads 0" (sh-mmucr cpu) #x101)
    (want m "mmucr read" (rr cpu 3) #x101)
    (want m "ti invalidates" (logand (aref (sh-utlbl cpu) 3) #x100) 0))
  ;; LDTLB, then a read through the entry (4 KiB page)
  (with-mmu (m ((ldtlb) (mov.l.atm.n 2 1)) :steps 2)
      ((setf (sh-pteh cpu) #x00400000 (sh-ptel cpu) (logior #x0C002000 #x100 #x10 #x60 #x4 #x2)
             (sh-mmucr cpu) (logior 1 (ash 5 10)))
       (poke32 m #x0C002010 #xCAFE) (set-rr cpu 1 #x00400010))
    (want m "ldtlb entry urc 5" (aref (sh-utlbh cpu) 5) #x00400000)
    (want m "translated read" (rr cpu 2) #xCAFE))
  ;; a 1 KiB page: the bits 11-10 come from the PPN
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((utlb-set cpu 0 #x00400400 #x0C002C00 :sz 0) (setf (sh-mmucr cpu) 1)
       (poke32 m #x0C002C08 #x77) (set-rr cpu 1 #x00400408))
    (want m "1k page" (rr cpu 2) #x77))
  ;; a miss: VBR + #x400, EXPEVT #x040 (read), TEA, PTEH.VPN, SPC
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((setf (sh-mmucr cpu) 1 (sh-pteh cpu) #x12) (set-rr cpu 1 #x00500004))
    (want m "miss pc" (sh-pc cpu) #x8C004400)
    (want m "miss expevt" (sh-expevt cpu) #x040)
    (want m "miss tea" (sh-tea cpu) #x00500004)
    (want m "miss pteh keeps asid" (sh-pteh cpu) #x00500012)
    (want m "miss spc" (sh-spc cpu) +org+))
  (with-mmu (m ((mov.l.m.atn 1 2)))
      ((setf (sh-mmucr cpu) 1) (set-rr cpu 1 #x00500004))
    (want m "write miss expevt" (sh-expevt cpu) #x060))
  ;; a write to a clean page (D 0): initial page write, VBR + #x100
  (with-mmu (m ((mov.l.m.atn 1 2)))
      ((utlb-set cpu 0 #x00400000 #x0C002000 :d 0) (setf (sh-mmucr cpu) 1) (set-rr cpu 1 #x00400000))
    (want m "initial write expevt" (sh-expevt cpu) #x080)
    (want m "initial write pc" (sh-pc cpu) #x8C004100))
  ;; a write to a read-only page (PR 0, privileged): protection
  (with-mmu (m ((mov.l.m.atn 1 2)))
      ((utlb-set cpu 0 #x00400000 #x0C002000 :pr 0) (setf (sh-mmucr cpu) 1) (set-rr cpu 1 #x00400000))
    (want m "protection write expevt" (sh-expevt cpu) #x0C0))
  ;; the ASID: an entry of another ASID without SH misses
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((utlb-set cpu 0 #x00400000 #x0C002000 :sh 0 :asid 3) (setf (sh-mmucr cpu) 1 (sh-pteh cpu) 4)
       (set-rr cpu 1 #x00400000))
    (want m "asid miss" (sh-expevt cpu) #x040))
  ;; user mode: P1 is an address error (#x0E0); a privileged page a
  ;; protection violation (#x0A0)
  ;; (user mode fetches through the UTLB: the program's page mapped, PR 3)
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((utlb-set cpu 0 #x00001000 #x0C001000)
       (setf (sh-mmucr cpu) 1) (funcall (mfn m "START") cpu #x1000 #x8000) (setf (sh-vbr cpu) #x8C004000)
       (setf (sh-sr cpu) 0) (set-rr cpu 1 #x8C002000))
    (want m "user p1 address error" (sh-expevt cpu) #x0E0)
    (want m "user p1 tea" (sh-tea cpu) #x8C002000))
  (with-mmu (m ((nop)))
      ((setf (sh-sr cpu) 0))
    (want m "user fetch in p1 address error" (sh-expevt cpu) #x0E0)
    (want m "user fetch tea" (sh-tea cpu) +org+))
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((utlb-set cpu 0 #x00001000 #x0C001000) (utlb-set cpu 1 #x00400000 #x0C002000 :pr 1)
       (setf (sh-mmucr cpu) 1) (funcall (mfn m "START") cpu #x1000 #x8000) (setf (sh-vbr cpu) #x8C004000)
       (setf (sh-sr cpu) 0) (set-rr cpu 1 #x00400000))
    (want m "user privileged page expevt" (sh-expevt cpu) #x0A0)
    (want m "user privileged page spc" (sh-spc cpu) #x1000))
  ;; the store queues: two longwords into SQ0, PREF to #x0C000000 (QACR0 = 3 << 2)
  (with-mmu (m ((mov.l.m.atn 1 2) (mov.l.m.dispn 1 3 7) (pref.atn 1)) :steps 3)
      ((set-rr cpu 1 #xE0000000) (set-rr cpu 2 #xAAAA0001) (set-rr cpu 3 #xBBBB0002)
       (setf (sh-qacr0 cpu) #x0C)
       (poke32 m #x0C000000 0) (poke32 m #x0C00001C 0))
    (want m "sq flush word 0" (peek32 m #x0C000000) #xAAAA0001)
    (want m "sq flush word 7" (peek32 m #x0C00001C) #xBBBB0002))
  ;; the operand cache RAM: CCR.ORA, A[13] chooses the half
  (with-mmu (m ((mov.l.m.atn 1 2) (mov.l.atm.n 3 4)) :steps 2)
      ((setf (sh-ccr cpu) #x21) (set-rr cpu 1 #x7C000010) (set-rr cpu 4 #x7C010010) (set-rr cpu 2 #x5A5A)
       (poke32 m #x1C000010 0))
    (want m "oc ram read back (a[16] ignored)" (rr cpu 3) #x5A5A)
    (want m "oc ram not memory" (peek32 m #x1C000010) 0))
  ;; the UTLB address array: write entry 9, read it back
  (with-mmu (m ((mov.l.m.atn 1 2) (mov.l.atm.n 3 1)) :steps 2)
      ((set-rr cpu 1 #xF6000900) (set-rr cpu 2 #x00ABC305))
    (want m "utlb address array" (rr cpu 3) #x00ABC305)
    (want m "utlb address array sets d v" (logand (aref (sh-utlbl cpu) 9) #x104) #x104)))

(defun mmu-sh3 (m)
  ;; the SH-3's CCN addresses; AT = 1 refused
  (with-mmu (m ((mov.l.m.atn 1 2) (mov.l.atm.n 3 1)) :steps 2)
      ((set-rr cpu 1 #xFFFFFFF0) (set-rr cpu 2 #x12345678))
    (want m "sh3 pteh" (sh-pteh cpu) #x12345678) (want m "sh3 pteh read" (rr cpu 3) #x12345678))
  (with-mmu (m ((mov.l.atm.n 2 1)))
      ((setf (sh-mmucr cpu) 1) (set-rr cpu 1 #x00400000))
    (want m "sh3 at=1 refused" (sh-refused cpu) +refused-sh3-mmu+)
    (want m "sh3 at=1 stops" (sh-stop cpu) 3)))

(dolist (m (sh-models))
  (case (model-prop (sh-model-isa m) :mmu)
    (:sh4 (mmu-sh4 m))
    (:sh3 (mmu-sh3 m))))
(summary)
