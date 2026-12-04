;;;; mmu.lisp - SuperH level 3 and 4 memory accesses: the address spaces P0-P4, the MMU (UTLB), the control registers in P4, the store queues, the operand cache RAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Level 1 and 2 have no MMU: an access goes to the bus (state.lisp's
;;;; rd and wr inline it). On level 3 and 4 each data access calls
;;;; M-READn or M-WRITEn and each fetch M-IFETCH, which give it its
;;;; address space [SH4SM] 3, [SH3SM] 3 *(unverified)*, [MAME] sh4comn.cpp:
;;;;
;;;;   U0/P0  #x00000000-#x7FFFFFFF  translated when MMUCR.AT = 1
;;;;   P1     #x80000000-#x9FFFFFFF  not translated: the address and #x1FFFFFFF
;;;;   P2     #xA0000000-#xBFFFFFFF  the same (the cache not described)
;;;;   P3     #xC0000000-#xDFFFFFFF  as P0
;;;;   P4     #xE0000000-#xFFFFFFFF  the store queues, the cache and TLB
;;;;                                 arrays, the control registers; the
;;;;                                 rest goes to the bus at its full address
;;;;
;;;; The bus sees the 29-bit physical address (#x00000000-#x1FFFFFFF) and
;;;; P4's full addresses: the machine maps both (README.md, "The
;;;; boundary"). In user mode (SR.MD = 0) an address of #x80000000 or more
;;;; is an address error, except the store queue area #xE0000000-#xE3FFFFFF
;;;; when MMUCR.SQMD = 0 (the SH-4).
;;;;
;;;; The UTLB (the SH-4): 64 entries. Entry i is utlbh (VPN 31-10, ASID
;;;; 7-0), utlbl (PTEL's format: PPN 28-10, V 8, SZ1 7, PR 6-5, SZ0 4, C 3,
;;;; D 2, SH 1, WT 0) and utlba (PTEA's: SA 2-0, TC 3). An entry matches
;;;; when V = 1, the VPN equals the address in the page's bits (SZ: 1 KiB,
;;;; 4 KiB, 64 KiB, 1 MiB), and SH = 1, or MMUCR.SV = 1 in privileged mode,
;;;; or its ASID is PTEH's. No match: a TLB miss; two: a TLB multiple hit.
;;;; PR: 0 privileged read, 1 privileged read and write, 2 read for both
;;;; modes and write privileged, 3 read and write for both; a violation is a
;;;; protection exception. A write to a page with D = 0 is an initial
;;;; page write exception. A fetch is checked as a read.
;;;;
;;;; Not described (named, README.md): the ITLB as its own table (a fetch
;;;; translates through the UTLB, so a program that keeps the ITLB apart
;;;; from the UTLB sees the UTLB's entries); MMUCR.URC's advance on each
;;;; UTLB access (LDTLB writes the entry URC names, which software sets);
;;;; the caches (their arrays at #xF0-#xF5 read 0, writes are dropped);
;;;; an associative write of the UTLB address array (refused); the SH-3's
;;;; MMU (refused when AT = 1).

(in-package :isa.sh)

;;; MMUCR's bits [SH4SM] 3.? *(unverified)*, [MAME] sh4comn.cpp
(defconstant +mmucr-at+ 1)
(defconstant +mmucr-ti+ 4)
(defconstant +mmucr-sv+ #x100)
(defconstant +mmucr-sqmd+ #x200)

;; the store queue area that user mode may use (header)
(defmacro sq-user-ok (a)
  `(feature-case (:sq (and (>= ,a #xE0000000) (< ,a #xE4000000)
                           (= (logand (sh-mmucr cpu) +mmucr-sqmd+) 0)))
                 (t nil)))

;; an address error of user mode (header); ACC a keyword
(defmacro user-check (a acc)
  `(when (and (= (reg-field sr md) 0) (>= ,a #x80000000) (not (sq-user-ok ,a)))
     (raise :address-error :address ,a :access ,acc)))

;; a raise of KIND with the access code ACC (0 read, 1 write, 2 fetch)
(defmacro raise-acc (kind acc a)
  `(case ,acc
     (0 (raise ,kind :address ,a :access :load))
     (1 (raise ,kind :address ,a :access :store))
     (t (raise ,kind :address ,a :access :fetch))))

;; the mask of a UTLB entry's page, from SZ1 (bit 7) and SZ0 (bit 4)
(defmacro page-mask (l)
  `(case (logior (ash (bit-field ,l 7 1) 1) (bit-field ,l 4 1))
     (0 #xFFFFFC00) (1 #xFFFFF000) (2 #xFFFF0000) (t #xFFF00000)))

;; the UTLB entry that matches A: its index, 64 none, 65 more than one
(defshfn (utlb-find (unsigned-byte 8)) (a)
  (let ((hit 64)
        (asid (logand (sh-pteh cpu) #xFF))
        (any (and (= (reg-field sr md) 1) (/= (logand (sh-mmucr cpu) +mmucr-sv+) 0))))
    (declare (type (unsigned-byte 8) hit))
    (dotimes (i 64)
      (let ((l (aref (sh-utlbl cpu) i)) (h (aref (sh-utlbh cpu) i)))
        (when (and (= (bit-field l 8 1) 1)
                   (= (logand a (page-mask l)) (logand h (page-mask l)))
                   (or (= (bit-field l 1 1) 1) any (= (logand h #xFF) asid)))
          (setq hit (if (= hit 64) i 65)))))
    hit))

;; A through the UTLB for an access ACC (0 read, 1 write, 2 fetch): the
;; physical address, or an exception (header)
(defshfn utlb-xlate (a (acc (unsigned-byte 8)))
  (let ((i (mcall utlb-find a)))
    (cond
      ((= i 64) (raise-acc :page-fault acc a) 0)
      ((= i 65) (raise :tlb-multi :address a) 0)
      (t
       (let* ((l (aref (sh-utlbl cpu) i)) (pr (bit-field l 5 2)) (user (= (reg-field sr md) 0)))
         (when (if user
                   (or (< pr 2) (and (= acc 1) (= pr 2)))
                   (and (= acc 1) (= (logand pr 1) 0)))
           (raise-acc :protection acc a))
         (when (and (= acc 1) (= (bit-field l 2 1) 0))
           (raise :initial-write :address a))
         (let ((mask (page-mask l)))
           (logior (logand l #x1FFFFC00 mask) (logand a (wrap 32 (lognot mask))))))))))

;; a logical address below P4: its physical address (header)
(defshfn xlate (a (acc (unsigned-byte 8)))
  (if (or (and (>= a #x80000000) (< a #xC0000000))
          (= (logand (sh-mmucr cpu) +mmucr-at+) 0))
      (logand a #x1FFFFFFF)
      (prop-case :mmu
        (:sh4 (mcall utlb-xlate a acc))
        (t (refuse +refused-sh3-mmu+) 0))))

;;; ---- the operand cache RAM (the SH-4) ----------------------------------------------
;;;
;;; CCR.ORA = 1: half the operand cache, 8 KiB, is RAM at
;;; #x7C000000-#x7FFFFFFF [SH4SM] 4.? *(unverified)*: the byte at offset
;;; A[11:0], in the half that A[25] (CCR.OIX = 1) or A[13] chooses.

(defmacro ocram-p (a)
  `(feature-case (:sq (and (>= ,a #x7C000000) (< ,a #x80000000) (/= (logand (sh-ccr cpu) #x20) 0)))
                 (t nil)))

(defmacro ocram-index (a)
  `(logior (logand ,a #xFFF)
           (ash (if (/= (logand (sh-ccr cpu) #x80) 0) (bit-field ,a 25 1) (bit-field ,a 13 1)) 12)))

;; N bits of the RAM at A, in the model's byte order
(defmacro ocram-read (n a)
  (let ((bytes (/ n 8)))
    `(let ((i (ocram-index ,a)) (v 0))
       (declare (type (unsigned-byte 32) v))
       (dotimes (k ,bytes)
         (let ((b (aref (sh-ocram cpu) (logand (+ i k) #x1FFF))))
           (setq v (prop-case :endian
                     (:little (logior v (ash b (* 8 k))))
                     (t (logior (ash v 8) b))))))
       v)))

(defmacro ocram-write (n a val)
  (let ((bytes (/ n 8)))
    `(let ((i (ocram-index ,a)) (v ,val))
       (declare (type (unsigned-byte 32) v))
       (dotimes (k ,bytes)
         (setf (aref (sh-ocram cpu) (logand (+ i k) #x1FFF))
               (prop-case :endian
                 (:little (bit-field v (* 8 k) 8))
                 (t (bit-field v (* 8 (- ,(1- bytes) k)) 8))))))))

;;; ---- P4: the control registers -----------------------------------------------------
;;;
;;; The CCN's registers, [MAME] sh4comn.cpp ccn_map and sh3comn.cpp: on
;;; the SH-4 at #xFF000000 + PTEH 00, PTEL 04, TTB 08, TEA 0C, MMUCR 10,
;;; CCR 1C, TRA 20, EXPEVT 24, INTEVT 28, PTEA 34, QACR0 38, QACR1 3C; on
;;; the SH-3 TRA #xFFFFFFD0, EXPEVT D4, INTEVT D8, MMUCR E0, CCR EC, PTEH
;;; F0, PTEL F4, TTB F8, TEA FC. BASRA and BASRB (the user break
;;; controller's) are the machine's: they go to the bus.

;; the register at A: a code, 0 none
(defmacro ccn-reg (a)
  `(prop-case :ccn
     (:sh4 (if (= (logand ,a #xFFFFFF00) #xFF000000)
               (case (logand ,a #xFF)
                 (#x00 1) (#x04 2) (#x08 3) (#x0C 4) (#x10 5) (#x1C 6) (#x20 7) (#x24 8)
                 (#x28 9) (#x34 10) (#x38 11) (#x3C 12) (t 0))
               0))
     (t (case ,a
          (#xFFFFFFD0 7) (#xFFFFFFD4 8) (#xFFFFFFD8 9) (#xFFFFFFE0 5) (#xFFFFFFEC 6)
          (#xFFFFFFF0 1) (#xFFFFFFF4 2) (#xFFFFFFF8 3) (#xFFFFFFFC 4) (t 0)))))

(defshfn ccn-read ((k (unsigned-byte 8)))
  (case k
    (1 (sh-pteh cpu)) (2 (sh-ptel cpu)) (3 (sh-ttb cpu)) (4 (sh-tea cpu)) (5 (sh-mmucr cpu))
    (6 (sh-ccr cpu)) (7 (sh-tra cpu)) (8 (sh-expevt cpu)) (9 (sh-intevt cpu)) (10 (sh-ptea cpu))
    (11 (sh-qacr0 cpu)) (t (sh-qacr1 cpu))))

;; a write of MMUCR with TI = 1 invalidates every TLB entry; TI reads 0
(defshfn ccn-write ((k (unsigned-byte 8)) v)
  (case k
    (1 (setf (sh-pteh cpu) v)) (2 (setf (sh-ptel cpu) v)) (3 (setf (sh-ttb cpu) v))
    (4 (setf (sh-tea cpu) v))
    (5 (when (/= (logand v +mmucr-ti+) 0)
         (dotimes (i 64) (setf (aref (sh-utlbl cpu) i) (logandc2 (aref (sh-utlbl cpu) i) #x100))))
       (setf (sh-mmucr cpu) (logandc2 v +mmucr-ti+)))
    (6 (setf (sh-ccr cpu) v)) (7 (setf (sh-tra cpu) v)) (8 (setf (sh-expevt cpu) v))
    (9 (setf (sh-intevt cpu) v)) (10 (setf (sh-ptea cpu) v))
    (11 (setf (sh-qacr0 cpu) v)) (t (setf (sh-qacr1 cpu) v)))
  0)

;;; ---- P4: the UTLB arrays and the store queues (the SH-4) ---------------------------
;;;
;;; The UTLB address array at #xF6000000: entry A[13:8]; it reads VPN, D,
;;; V, ASID; a write (A[7] = 0) sets them. The data array 1 at #xF7000000
;;; (A[23] = 0) reads and writes utlbl; the data array 2 (A[23] = 1)
;;; utlba [SH4SM] 3.? *(unverified)*. The store queues at
;;; #xE0000000-#xE3FFFFFF: SQ0 (A[5] = 0) and SQ1, eight longwords each,
;;; longword A[4:2]; a read gives 0 (the manual leaves it undefined).

(defmacro utlb-entry (a) `(bit-field ,a 8 6))

(defshfn p4-array-read (a)
  (cond
    ((= (logand a #xFF000000) #xF6000000)
     (let* ((i (utlb-entry a)) (l (aref (sh-utlbl cpu) i)))
       (logior (aref (sh-utlbh cpu) i) (ash (bit-field l 2 1) 9) (ash (bit-field l 8 1) 8))))
    ((= (logand a #xFF000000) #xF7000000)
     (if (= (bit-field a 23 1) 0)
         (aref (sh-utlbl cpu) (utlb-entry a))
         (aref (sh-utlba cpu) (utlb-entry a))))
    (t 0)))

(defshfn p4-array-write (a v)
  (cond
    ((= (logand a #xFF000000) #xF6000000)
     (if (= (bit-field a 7 1) 1)
         (refuse +refused-utlb-assoc+)
         (let ((i (utlb-entry a)))
           (setf (aref (sh-utlbh cpu) i) (logand v #xFFFFFCFF)
                 (aref (sh-utlbl cpu) i) (logior (logand (aref (sh-utlbl cpu) i) (lognot #x104))
                                                 (ash (bit-field v 9 1) 2) (ash (bit-field v 8 1) 8))))))
    ((= (logand a #xFF000000) #xF7000000)
     (if (= (bit-field a 23 1) 0)
         (setf (aref (sh-utlbl cpu) (utlb-entry a)) v)
         (setf (aref (sh-utlba cpu) (utlb-entry a)) (logand v 15))))
    (t nil))
  0)

(defmacro sq-index (a) `(logior (ash (bit-field ,a 5 1) 3) (bit-field ,a 2 3)))

;;; ---- the accesses ------------------------------------------------------------------

(defmacro p4-read (n a)
  `(let ((k (ccn-reg ,a)))
     (cond
       ((/= k 0) (wrap ,n (mcall ccn-read k)))
       ((feature-case (:sq (< ,a #xE4000000)) (t nil)) (wrap ,n (aref (sh-sq cpu) (sq-index ,a))))
       ((feature-case (:sq (< ,a #xF8000000)) (t nil)) (wrap ,n (mcall p4-array-read ,a)))
       (t (mem ,n ,a)))))

(defmacro p4-write (n a v)
  `(let ((k (ccn-reg ,a)))
     (cond
       ((/= k 0) (mcall ccn-write k ,v))
       ((feature-case (:sq (< ,a #xE4000000)) (t nil)) (setf (aref (sh-sq cpu) (sq-index ,a)) ,v))
       ((feature-case (:sq (< ,a #xF8000000)) (t nil)) (mcall p4-array-write ,a ,v))
       (t (set-mem ,n ,a ,v)))))

(defmacro define-access (n)
  (let ((rd (intern (format nil "READ~D" n) :isa.sh))
        (wr (intern (format nil "WRITE~D" n) :isa.sh)))
    `(progn
       (defshfn (,rd (unsigned-byte ,n)) (a)
         (prop-case :level
           ((1 2) (mem ,n (bus-address a)))
           (t
            (align-check ,n a :load)
            (user-check a :load)
            (cond
              ((>= a #xE0000000) (p4-read ,n a))
              ((ocram-p a) (ocram-read ,n a))
              (t (let ((p (mcall xlate a 0)))
                   (exit-if-raised)
                   (mem ,n p)))))))
       (defshfn ,wr (a (v (unsigned-byte ,n)))
         (prop-case :level
           ((1 2) (set-mem ,n (bus-address a) v))
           (t
            (align-check ,n a :store)
            (user-check a :store)
            (cond
              ((>= a #xE0000000) (p4-write ,n a v))
              ((ocram-p a) (ocram-write ,n a v))
              (t (let ((p (mcall xlate a 1)))
                   (exit-if-raised)
                   (set-mem ,n p v))))))
         0))))

(define-access 8)
(define-access 16)
(define-access 32)

;; the instruction word at PC (level 3 and 4): an odd PC (LLE), a PC in
;; P4, or of #x80000000 or more in user mode is an address error
(defshfn (ifetch (unsigned-byte 16)) (pc)
  (prop-case :level
    ((1 2) (mem 16 (bus-address pc)))
    (t
     (align-check 16 pc :fetch)
     (when (or (>= pc #xE0000000) (and (= (reg-field sr md) 0) (>= pc #x80000000)))
       (raise :address-error :address pc :access :fetch))
     (let ((p (mcall xlate pc 2)))
       (exit-if-raised)
       (mem 16 p)))))

;;; ---- the instructions of the MMU and the store queues ------------------------------

(defsh ldtlb (:doc "LDTLB: PTEH, PTEL, PTEA into the UTLB entry MMUCR.URC names") (:privileged)
  (prop-case :mmu
    (:sh4 (let ((i (bit-field (sh-mmucr cpu) 10 6)))
            (setf (aref (sh-utlbh cpu) i) (logand (sh-pteh cpu) #xFFFFFCFF)
                  (aref (sh-utlbl cpu) i) (sh-ptel cpu)
                  (aref (sh-utlba cpu) i) (logand (sh-ptea cpu) 15))))
    (t (refuse +refused-sh3-mmu+))))

;; PREF @Rn: on the store queue area (the SH-4) the queue of A[5] goes to
;; memory, its 32 bytes at the physical address: with AT = 0 A[25:5] and
;; QACRn's bits 4-2 as A[28:26] [MAME] sh4comn.cpp (sh4_movca/PREFM);
;; with AT = 1 the UTLB's. Elsewhere PREF only fetches into the cache,
;; which is not described: nothing.
(defsh pref.atn (:doc "PREF @Rn: a prefetch; on the store queue area, the queue's flush")
  (let ((a (reg r n)))
    (feature-case
     (:sq
      (when (and (>= a #xE0000000) (< a #xE4000000))
        (user-check a :store)
        (let* ((q (bit-field a 5 1))
               (ext (if (= (logand (sh-mmucr cpu) +mmucr-at+) 0)
                        (logior (logand a #x03FFFFE0)
                                (ash (bit-field (if (= q 0) (sh-qacr0 cpu) (sh-qacr1 cpu)) 2 3) 26))
                        (mcall utlb-xlate (logand a #xFFFFFFE0) 1))))
          (exit-if-raised)
          (dotimes (k 8)
            (set-mem 32 (wrap 32 (+ (logand ext #xFFFFFFE0) (* 4 k))) (aref (sh-sq cpu) (+ (* q 8) k)))))))
     (t nil))))
