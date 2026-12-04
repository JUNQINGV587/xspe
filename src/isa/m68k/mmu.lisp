;;;; mmu.lisp - the 680x0 memory management units: the accesses of a model with an MMU (68851, 68030, 68040, 68060).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68851UM], [MC68030UM] 9, [MC68040UM] 3, [MC68060UM] 4. A model
;;;; with an MMU makes every access through (M-READn cpu a fc) and
;;;; (M-WRITEn cpu a v fc), which translate the logical address A in the
;;;; address space FC.
;;;;
;;;; Described here: the 68040's and 68060's MMU (below), and translation
;;;; disabled on the 68851 and 68030 (TC's enable bit clear, the reset
;;;; state: the logical address is the physical one). Not described yet:
;;;; the 68851's and 68030's table search; an access with their
;;;; translation enabled is refused (+refused-mmu+), never made
;;;; untranslated.

(in-package :isa.m68k)

;; is translation enabled? TC bit 31 (68851, 68030), bit 15 (68040, 68060)
(defmacro mmu-enabled-p (&environment env)
  (if (member (env-model-prop env :mmu) '(:68851 :68030))
      `(= (bit-at (m68k-tc cpu) 31) 1)
      `(= (bit-at (m68k-tc cpu) 15) 1)))

;;; ---- the 68040's and 68060's MMU ----------------------------------------------------
;;;
;;; [MC68040UM] 3, [MC68060UM] 4. TC: E (15) enables translation, P (14)
;;; selects 8K pages (else 4K). The transparent translation registers
;;; (ITT0 ITT1 for program accesses, DTT0 DTT1 for the others; FC 7 is not
;;; translated) work whether E is set or not: base (31-24) and mask
;;; (23-16) of the address's top byte, E (15), S (14-13: 00 user, 01
;;; supervisor, 1x both), W (2) write protect. A match is untranslated.
;;; Else, with E, a three-level search from URP or SRP (FC bit 2): the
;;; root index (bits 31-25) in a 128-entry table (512-aligned), the pointer
;;; index (24-18) in a 128-entry table (512-aligned), the page index
;;; (17-12 for 4K pages, 17-13 for 8K) in a table aligned to its size (256
;;; or 128 bytes). Root and pointer descriptors: UDT (1-0) resident when
;;; bit 1 is set, W (2), U (3). Page descriptors: PDT (1-0) 00 invalid, 10
;;; indirect (bits 31-2 the address of the page descriptor), else
;;; resident; W (2), U (3), M (4), CM (6-5), S (7), the page frame (31-12
;;; or 31-13). The search sets U in every descriptor it reads, and M in the
;;; page descriptor of a write (as a locked read-modify-write).
;;;
;;; A fault (invalid, a supervisor-only page from user mode, a write to a
;;; write-protected page or TT) is an access error, the instruction
;;; restarted: the 68040's SSW has ATC (bit 10) [LINUX-M68K-TRAPS]
;;; ATC_040; the 68060's FSLW has PF (9), SP (8) or WP (7), and IO (15)
;;; for an instruction fetch (MMU060_*). The fault's bits go through
;;; m68k-fssw to exc.lisp's frame.
;;;
;;; The address translation cache is not modelled: every access searches
;;; the tables (the visible difference: a program that changes a
;;; descriptor and does not PFLUSH sees the new one at once). PFLUSH is
;;; then nothing to do. A bus error during a table search is not
;;; described (the memory has no errors). An access that crosses a page
;;; is translated by its first address (the 68040 splits it: a gap). The
;;; 68030's and 68851's
;;; translation is not described yet: refused when TC's E is set.

;; does the transparent translation register TT match top byte A of FC?
(defmacro tt-match-p (tt a fc)
  `(let ((r ,tt))
     (and (= (bit-at r 15) 1)
          (= (logand (logxor (bit-field ,a 24 8) (bit-field r 24 8)) (lognot (bit-field r 16 8)) #xFF) 0)
          (or (= (bit-at r 14) 1) (= (bit-at r 13) (bit-at ,fc 2))))))

;; the MMU's status of A, FC: bit 32 a fault, else bits 31-0 the 68040's
;; MMUSR (the physical page, S CM M W from the page descriptor, T for a
;; TT match, R resident); the fault's cause in bits 40-33: 1 invalid,
;; 2 supervisor only, 4 write protected. WRITE 1 a write. UPDATE 1 for an
;; access: the protection checked, U and M set; 0 for PTEST: neither, the
;; protection reported in the MMUSR *(unverified)*
(defm68kfn (mmu040-search (unsigned-byte 48)) ((a (unsigned-byte 32)) (fc (unsigned-byte 3)) (write (unsigned-byte 1)) (update (unsigned-byte 1)))
  (let* ((pg (or (= fc 2) (= fc 6)))
         (t0 (if pg (m68k-itt0 cpu) (m68k-dtt0 cpu)))
         (t1 (if pg (m68k-itt1 cpu) (m68k-dtt1 cpu))))
    (cond
      ((= fc 7) (logior (logand a #xFFFFF000) 3))
      ((or (tt-match-p t0 a fc) (tt-match-p t1 a fc))
       (let ((w (if (tt-match-p t0 a fc) (bit-at t0 2) (bit-at t1 2))))
         (if (and (= update 1) (= write 1) (= w 1))
             (logior (ash 1 32) (ash 4 33))
             (logior (logand a #xFFFFF000) 3))))
      ((= (bit-at (m68k-tc cpu) 15) 0) (logior (logand a #xFFFFF000) 1))
      (t
       (let* ((big (= (bit-at (m68k-tc cpu) 14) 1))
              (root (if (= (bit-at fc 2) 1) (m68k-srp cpu) (m68k-urp cpu)))
              (ra (wrap 32 (+ (logand root #xFFFFFE00) (* 4 (bit-field a 25 7)))))
              (rd (bus-rd 32 ra)) (wp 0))
         (if (= (bit-at rd 1) 0)
             (logior (ash 1 32) (ash 1 33))
             (progn
               (when (and (= update 1) (= (bit-at rd 3) 0)) (bus-wr 32 ra (logior rd 8)))
               (setq wp (bit-at rd 2))
               (let* ((pa (wrap 32 (+ (logand rd #xFFFFFE00) (* 4 (bit-field a 18 7)))))
                      (pd (bus-rd 32 pa)))
                 (if (= (bit-at pd 1) 0)
                     (logior (ash 1 32) (ash 1 33))
                     (progn
                       (when (and (= update 1) (= (bit-at pd 3) 0)) (bus-wr 32 pa (logior pd 8)))
                       (setq wp (logior wp (bit-at pd 2)))
                       (let* ((ga (wrap 32 (if big
                                              (+ (logand pd #xFFFFFF80) (* 4 (bit-field a 13 5)))
                                              (+ (logand pd #xFFFFFF00) (* 4 (bit-field a 12 6))))))
                              (gd (bus-rd 32 ga)))
                         ;; an indirect descriptor: the page descriptor at its address
                         (when (= (bit-field gd 0 2) 2)
                           (setq ga (logand gd #xFFFFFFFC) gd (bus-rd 32 ga)))
                         (cond
                           ((or (= (bit-field gd 0 2) 0) (= (bit-field gd 0 2) 2)) (logior (ash 1 32) (ash 1 33)))
                           ((and (= update 1) (= (bit-at gd 7) 1) (= (bit-at fc 2) 0)) (logior (ash 1 32) (ash 2 33)))
                           ((and (= update 1) (= write 1) (= (logior wp (bit-at gd 2)) 1)) (logior (ash 1 32) (ash 4 33)))
                           (t
                            (when (= update 1)
                              (let ((nd (logior gd 8 (if (= write 1) #x10 0))))
                                (unless (= nd gd) (bus-wr 32 ga nd))))
                            (logior (logand gd (if big #xFFFFE000 #xFFFFF000))
                                    (logand gd #x7F4) (ash wp 2) (if (and (= update 1) (= write 1)) #x10 0)
                                    1))))))))))))))

;; A (FC) translated for an access (WRITE 1 a write), or the access error
(defm68kfn (mmu-translate (unsigned-byte 32)) ((a (unsigned-byte 32)) (fc (unsigned-byte 3)) (write (unsigned-byte 1)))
  (prop-case :mmu
    ((:68040 :68060)
     (let ((s (mcall mmu040-search a fc write 1)))
       (if (= (bit-at s 32) 1)
           (let ((cause (bit-field s 33 8)) (fetch (or (= fc 2) (= fc 6))))
             (setf (m68k-fssw cpu)
                   (prop-case :mmu
                     (:68040 #x400)
                     (t (logior (if fetch #x8000 0)
                                (if (= (bit-at cause 0) 1) #x200 0)
                                (if (= (bit-at cause 1) 1) #x100 0)
                                (if (= (bit-at cause 2) 1) #x80 0)))))
             (if fetch
                 (raise :page-fault :address a :access :fetch)
                 (if (= write 1)
                     (raise :page-fault :address a :access :store)
                     (raise :page-fault :address a :access :load)))
             0)
           (if (= (bit-at s 1) 1)
               a
               (logior (logand s (if (= (bit-at (m68k-tc cpu) 14) 1) #xFFFFE000 #xFFFFF000))
                       (logand a (if (= (bit-at (m68k-tc cpu) 14) 1) #x1FFF #xFFF)))))))
    (t (if (mmu-enabled-p) (progn (refuse +refused-mmu+) 0) a))))

(defmacro def-mmu-access (n)
  `(progn
     (defm68kfn (,(intern (format nil "READ~D" n) :isa.m68k) (unsigned-byte ,n)) ((a (unsigned-byte 32)) (fc (unsigned-byte 3)))
       (let ((pa (mcall mmu-translate a fc 0)))
         (exit-if-raised)
         (bus-rd ,n pa)))
     (defm68kfn ,(intern (format nil "WRITE~D" n) :isa.m68k) ((a (unsigned-byte 32)) (v (unsigned-byte ,n)) (fc (unsigned-byte 3)))
       (let ((pa (mcall mmu-translate a fc 1)))
         (exit-if-raised)
         (bus-wr ,n pa v))
       0)))

(def-mmu-access 8)
(def-mmu-access 16)
(def-mmu-access 32)

;;; ---- the 68040's and 68060's MMU instructions (privileged) ---------------------------

;; PFLUSH, PFLUSHN, PFLUSHA, PFLUSHAN: the ATC is not modelled (header)
(defm68k pflusha (:doc "PFLUSHA: the ATC is not modelled") (supervisor-only nil))
(defm68k pflushan (:doc "PFLUSHAN: the ATC is not modelled") (supervisor-only nil))
(defm68k pflush.ai (:doc "PFLUSH (An): the ATC is not modelled") (supervisor-only nil))
(defm68k pflushn.ai (:doc "PFLUSHN (An): the ATC is not modelled") (supervisor-only nil))

;; PTESTR, PTESTW (68040): the search of (An) in DFC's space; MMUSR the
;; result (0 for an invalid descriptor)
(defmacro ptest-body (write)
  `(supervisor-only
     (let ((s (mcall mmu040-search (reg a ay) (wrap 3 (reg dfc)) ,write 0)))
       (setf (m68k-mmusr cpu) (if (= (bit-at s 32) 1) 0 (wrap 32 s))))))
(defm68k ptestr.ai (:doc "PTESTR (An)") (ptest-body 0))
(defm68k ptestw.ai (:doc "PTESTW (An)") (ptest-body 1))

;; PLPAR, PLPAW (68060): An becomes its physical address (DFC's space); a
;; fault is an access error
(defmacro plpa-body (write)
  `(supervisor-only
     (let ((pa (mcall mmu-translate (reg a ay) (wrap 3 (reg dfc)) ,write)))
       (exit-if-raised)
       (set-reg a ay pa))))
(defm68k plpar.ai (:doc "PLPAR (An)") (plpa-body 0))
(defm68k plpaw.ai (:doc "PLPAW (An)") (plpa-body 1))
