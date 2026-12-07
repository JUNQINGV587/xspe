;;;; mmx.lisp - MMX: the eight 64-bit registers on the x87's, and the MMX and SSE forms on them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MMn is the low 64 bits of the x87's physical register Rn, not of ST(n)
;;;; ([SDM] Vol. 1, 9.5.1 *(unverified: Vol. 1 is not pinned)*; the host's
;;;; x87 agrees). An MMX instruction (all but EMMS) first raises #MF when an
;;;; x87 exception is pending (Vol. 1, 9.5.2, Table 9-2: the waiting x87
;;;; instructions' check), then sets TOP to 0 and every tag to valid (00B); a
;;;; write of MMn also sets the exponent bits (79-64) of Rn to all ones
;;;; (9.5.1). EMMS sets every tag to empty (11B), and TOP to 0. The tag word
;;;; here is the full one (x87.lisp), so 'valid' is each register's class.
;;;;
;;;; The forms are the rows of the SDM's pages (Vol. 2) of the MMX
;;;; instructions and of SSE's on MMX registers (the Pentium III's: PAVGB,
;;;; PEXTRW, PINSRW, PMAXSW, PMAXUB, PMINSW, PMINUB, PMOVMSKB, PMULHUW,
;;;; PSADBW, PSHUFW, MASKMOVQ, MOVNTQ), with each page's 64-bit Operation.
;;;; sdmgen does not read these rows yet (its 'MMX and x87 are not
;;;; modelled'); a form of a name gen/gp.lisp has (EMMS; PSHUFW's and
;;;; MASKMOVQ's rows, which the extraction lost: rmi, rm~6) takes its
;;;; place. PADDQ, PSUBQ and PMULUDQ on MMX registers are SSE2's (absent on
;;;; the Pentium III). CVTPI2PS, CVTPS2PI and CVTTPS2PI are not described
;;;; yet (gen/gp.lisp's unread rows). The forms were written by a script
;;;; from the table of instructions; the bodies are the pages' Operations
;;;; in the helpers below. i386_x87diff runs them on the host's MMX unit.

(in-package :isa.i386)

;; MMn: Rn's low 64 bits (the mm operand class of defx86.lisp; state.lisp's view MM)
(defun x86-mmreg (cpu n)
  (declare (type i386 cpu) (type u8 n))
  (with-isa (i386) (reg mm n)))

(defun x86-set-mmreg (cpu n v)
  "MMn := V; Rn's exponent bits (79-64) all ones"
  (declare (type i386 cpu) (type u8 n) (type u64 v))
  (with-isa (i386)
    (set-reg mm n (wrap 64 v))
    (set-reg st n (dpb #xFFFF (byte 16 64) (reg st n)))
    (x87-set-tag cpu n (x87-tag (reg st n))))
  nil)

;; an MMX instruction's start: #MF for a pending x87 exception, then TOP := 0 and the tags valid. The
;; tag word kept here is the full one FNSTENV and FNSAVE write (x87.lisp): 'valid' is each register's
;; class (valid, zero or special) from its value, as those instructions report it
(defun mmx-tags (cpu)
  (declare (type i386 cpu))
  (dotimes (n 8) (x87-set-tag cpu n (x87-tag (with-isa (i386) (wrap 80 (reg st n))))))
  nil)
(defmacro mmx-enter ()
  `(progn (x87-wait) (x87-set-top cpu 0) (mmx-tags cpu)))

;; EMMS: the same check, then every tag empty and TOP 0 (the page's Operation says the tags only; the
;; host's x87 sets TOP to 0 too, i386_x87diff)
(defmacro mmx-empty (cpu)
  `(progn (x87-wait) (x87-set-top ,cpu 0) (with-isa (i386) (set-reg ftw #xFFFF))))

;; bits POS .. POS+W-1 of X, and V at bit POS: spelled as isel's normal forms are (a lane at 0 a WRAP, no
;; shift by 0), so the cover matches a guest's lane with an MMX form's
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mmx-bits (x pos w) (if (= pos 0) `(wrap ,w ,x) `(wrap ,w (ash ,x ,(- pos)))))
  (defun mmx-at (v pos) (if (= pos 0) v `(ash ,v ,pos)))
  (defun mmx-or (parts) (if (cdr parts) `(logior ,@parts) (car parts))))

;; the lanes of W bits of 64: EXPR for each lane I, its variables (VAR SOURCE ...) bound to the lane of
;; their source (sign extended when SIGNED), the result the lanes' low W bits
(defmacro mmx-lanes (w signed pairs expr)
  (mmx-or (loop for i below (floor 64 w)
                collect (mmx-at `(wrap ,w (let ((i ,i)
                                                ,@(loop for (v s) on pairs by #'cddr
                                                        collect `(,v ,(if signed
                                                                          `(sext ,w ,(mmx-bits s (* i w) w))
                                                                          (mmx-bits s (* i w) w)))))
                                            (declare (ignorable i))
                                            ,expr))
                                (* i w)))))

;; V saturated to W bits, signed or not (Vol. 1, 4.6.1, Table 4-6)
(defmacro mmx-sat (w signed v)
  (let ((hi (if signed (1- (ash 1 (1- w))) (1- (ash 1 w)))) (lo (if signed (- (ash 1 (1- w))) 0)))
    `(let ((x ,v)) (cond ((> x ,hi) ,hi) ((< x ,lo) ,lo) (t x)))))

;; PACKSSWB, PACKSSDW (SIGNED t), PACKUSWB: DEST's then SRC's signed lanes of W bits, saturated to W/2
(defmacro mmx-pack (w signed dest src)
  (let ((n (floor 64 w)) (h (floor w 2)))
    (mmx-or (loop for k below (* 2 n)
                  collect (mmx-at `(wrap ,h (mmx-sat ,h ,signed
                                                     (sext ,w ,(mmx-bits (if (< k n) dest src) (* (mod k n) w) w))))
                                  (* k h))))))

;; PUNPCKL* (HI 0) and PUNPCKH* (HI 1): DEST's and SRC's low (high) lanes of W bits, interleaved
(defmacro mmx-unpack (w hi dest src)
  (let* ((n (floor 64 w)) (base (* hi (floor n 2))))
    (mmx-or (loop for k below (floor n 2)
                  collect (mmx-at (mmx-bits dest (* (+ base k) w) w) (* 2 k w))
                  collect (mmx-at (mmx-bits src (* (+ base k) w) w) (* (1+ (* 2 k)) w))))))

;; PSRL* (KIND 0), PSRA* (1), PSLL* (2) of the lanes of W bits by COUNT (64 bits): a count past W - 1
;; clears the lane, or fills it with its sign
(defmacro mmx-shift (w kind x count)
  `(let ((c ,count))
     ,(ecase kind
        (0 `(if (> c ,(1- w)) 0 (mmx-lanes ,w nil (l ,x) (ash l (- c)))))
        (1 `(let ((c (min c ,(1- w)))) (mmx-lanes ,w t (l ,x) (ash l (- c)))))
        (2 `(if (> c ,(1- w)) 0 (mmx-lanes ,w nil (l ,x) (ash l c)))))))

;; PSADBW: the sum of the bytes' absolute differences, in the low word
(defmacro mmx-sad (d s)
  `(+ ,@(loop for i below 8
              collect `(abs (- (bit-field ,d ,(* 8 i) 8) (bit-field ,s ,(* 8 i) 8))))))

;; PMOVMSKB: each byte's top bit
(defmacro mmx-msb (s)
  `(logior ,@(loop for i below 8 collect `(ash (bit-at ,s ,(+ (* 8 i) 7)) ,i))))

;; MASKMOVQ: SRC's bytes whose MASK byte has its top bit set, to memory at EDI (DS:EDI)
(defmacro mmx-maskmov (src mask edi)
  `(progn ,@(loop for i below 8
                  collect `(when (= (bit-at ,mask ,(+ (* 8 i) 7)) 1)
                             (set-mem 8 (wrap 32 (+ ,edi ,i)) (bit-field ,src ,(* 8 i) 8))))))

(defx86 paddb.mm.mm/m64 "NP 0F FC /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDB mm, mm/m64") (:page "PADDB/PADDW/PADDD/PADDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (+ d s))))

(defx86 paddw.mm.mm/m64 "NP 0F FD /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDW mm, mm/m64") (:page "PADDB/PADDW/PADDD/PADDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (+ d s))))

(defx86 paddd.mm.mm/m64 "NP 0F FE /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDD mm, mm/m64") (:page "PADDB/PADDW/PADDD/PADDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 32 nil (d dest s src) (+ d s))))

(defx86 psubb.mm.mm/m64 "NP 0F F8 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBB mm, mm/m64") (:page "PSUBB/PSUBW/PSUBD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (- d s))))

(defx86 psubw.mm.mm/m64 "NP 0F F9 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBW mm, mm/m64") (:page "PSUBB/PSUBW/PSUBD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (- d s))))

(defx86 psubd.mm.mm/m64 "NP 0F FA /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBD mm, mm/m64") (:page "PSUBB/PSUBW/PSUBD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 32 nil (d dest s src) (- d s))))

(defx86 paddq.mm.mm/m64 "NP 0F D4 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDQ mm, mm/m64") (:page "PADDB/PADDW/PADDD/PADDQ") (:opsize 32) (:cpuid :sse2)
  (mmx-enter)
  (setq dest (wrap 64 (+ dest src))))

(defx86 psubq.mm.mm/m64 "NP 0F FB /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBQ mm, mm/m64") (:page "PSUBQ") (:opsize 32) (:cpuid :sse2)
  (mmx-enter)
  (setq dest (wrap 64 (- dest src))))

(defx86 paddsb.mm.mm/m64 "NP 0F EC /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDSB mm, mm/m64") (:page "PADDSB/PADDSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 t (d dest s src) (mmx-sat 8 t (+ d s)))))

(defx86 paddsw.mm.mm/m64 "NP 0F ED /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDSW mm, mm/m64") (:page "PADDSB/PADDSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (mmx-sat 16 t (+ d s)))))

(defx86 paddusb.mm.mm/m64 "NP 0F DC /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDUSB mm, mm/m64") (:page "PADDUSB/PADDUSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (mmx-sat 8 nil (+ d s)))))

(defx86 paddusw.mm.mm/m64 "NP 0F DD /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PADDUSW mm, mm/m64") (:page "PADDUSB/PADDUSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (mmx-sat 16 nil (+ d s)))))

(defx86 psubsb.mm.mm/m64 "NP 0F E8 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBSB mm, mm/m64") (:page "PSUBSB/PSUBSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 t (d dest s src) (mmx-sat 8 t (- d s)))))

(defx86 psubsw.mm.mm/m64 "NP 0F E9 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBSW mm, mm/m64") (:page "PSUBSB/PSUBSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (mmx-sat 16 t (- d s)))))

(defx86 psubusb.mm.mm/m64 "NP 0F D8 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBUSB mm, mm/m64") (:page "PSUBUSB/PSUBUSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (mmx-sat 8 nil (- d s)))))

(defx86 psubusw.mm.mm/m64 "NP 0F D9 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSUBUSW mm, mm/m64") (:page "PSUBUSB/PSUBUSW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (mmx-sat 16 nil (- d s)))))

(defx86 pmullw.mm.mm/m64 "NP 0F D5 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMULLW mm, mm/m64") (:page "PMULLW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (* d s))))

(defx86 pmulhw.mm.mm/m64 "NP 0F E5 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMULHW mm, mm/m64") (:page "PMULHW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (ash (* d s) -16))))

(defx86 pmulhuw.mm.mm/m64 "NP 0F E4 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMULHUW mm, mm/m64") (:page "PMULHUW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (ash (* d s) -16))))

(defx86 pmaddwd.mm.mm/m64 "NP 0F F5 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMADDWD mm, mm/m64") (:page "PMADDWD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 32 nil (d dest s src)
                 (+ (* (sext 16 (wrap 16 d)) (sext 16 (wrap 16 s)))
                    (* (sext 16 (bit-field d 16 16)) (sext 16 (bit-field s 16 16)))))))

(defx86 pmuludq.mm.mm/m64 "NP 0F F4 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMULUDQ mm, mm/m64") (:page "PMULUDQ") (:opsize 32) (:cpuid :sse2)
  (mmx-enter)
  (setq dest (* (wrap 32 dest) (wrap 32 src))))

(defx86 pand.mm.mm/m64 "NP 0F DB /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PAND mm, mm/m64") (:page "PAND") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (logand dest src)))

(defx86 pandn.mm.mm/m64 "NP 0F DF /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PANDN mm, mm/m64") (:page "PANDN") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (logand (wrap 64 (lognot dest)) src)))

(defx86 por.mm.mm/m64 "NP 0F EB /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "POR mm, mm/m64") (:page "POR") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (logior dest src)))

(defx86 pxor.mm.mm/m64 "NP 0F EF /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PXOR mm, mm/m64") (:page "PXOR") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (logxor dest src)))

(defx86 pcmpeqb.mm.mm/m64 "NP 0F 74 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPEQB mm, mm/m64") (:page "PCMPEQB/PCMPEQW/PCMPEQD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (if (= d s) -1 0))))

(defx86 pcmpeqw.mm.mm/m64 "NP 0F 75 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPEQW mm, mm/m64") (:page "PCMPEQB/PCMPEQW/PCMPEQD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (if (= d s) -1 0))))

(defx86 pcmpeqd.mm.mm/m64 "NP 0F 76 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPEQD mm, mm/m64") (:page "PCMPEQB/PCMPEQW/PCMPEQD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 32 nil (d dest s src) (if (= d s) -1 0))))

(defx86 pcmpgtb.mm.mm/m64 "NP 0F 64 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPGTB mm, mm/m64") (:page "PCMPGTB/PCMPGTW/PCMPGTD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 8 t (d dest s src) (if (> d s) -1 0))))

(defx86 pcmpgtw.mm.mm/m64 "NP 0F 65 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPGTW mm, mm/m64") (:page "PCMPGTB/PCMPGTW/PCMPGTD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (if (> d s) -1 0))))

(defx86 pcmpgtd.mm.mm/m64 "NP 0F 66 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PCMPGTD mm, mm/m64") (:page "PCMPGTB/PCMPGTW/PCMPGTD") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-lanes 32 t (d dest s src) (if (> d s) -1 0))))

(defx86 packsswb.mm.mm/m64 "NP 0F 63 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PACKSSWB mm, mm/m64") (:page "PACKSSWB/PACKSSDW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-pack 16 t dest src)))

(defx86 packssdw.mm.mm/m64 "NP 0F 6B /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PACKSSDW mm, mm/m64") (:page "PACKSSWB/PACKSSDW") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-pack 32 t dest src)))

(defx86 packuswb.mm.mm/m64 "NP 0F 67 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PACKUSWB mm, mm/m64") (:page "PACKUSWB") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-pack 16 nil dest src)))

(defx86 punpcklbw.mm.mm/m32 "NP 0F 60 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 32))
  (:asm "PUNPCKLBW mm, mm/m32") (:page "PUNPCKLBW/PUNPCKLWD/PUNPCKLDQ/PUNPCKLQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 8 0 dest src)))

(defx86 punpcklwd.mm.mm/m32 "NP 0F 61 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 32))
  (:asm "PUNPCKLWD mm, mm/m32") (:page "PUNPCKLBW/PUNPCKLWD/PUNPCKLDQ/PUNPCKLQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 16 0 dest src)))

(defx86 punpckldq.mm.mm/m32 "NP 0F 62 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 32))
  (:asm "PUNPCKLDQ mm, mm/m32") (:page "PUNPCKLBW/PUNPCKLWD/PUNPCKLDQ/PUNPCKLQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 32 0 dest src)))

(defx86 punpckhbw.mm.mm/m64 "NP 0F 68 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PUNPCKHBW mm, mm/m64") (:page "PUNPCKHBW/PUNPCKHWD/PUNPCKHDQ/PUNPCKHQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 8 1 dest src)))

(defx86 punpckhwd.mm.mm/m64 "NP 0F 69 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PUNPCKHWD mm, mm/m64") (:page "PUNPCKHBW/PUNPCKHWD/PUNPCKHDQ/PUNPCKHQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 16 1 dest src)))

(defx86 punpckhdq.mm.mm/m64 "NP 0F 6A /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PUNPCKHDQ mm, mm/m64") (:page "PUNPCKHBW/PUNPCKHWD/PUNPCKHDQ/PUNPCKHQDQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-unpack 32 1 dest src)))

(defx86 psrlw.mm.mm/m64 "NP 0F D1 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSRLW mm, mm/m64") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 0 dest src)))

(defx86 psrlw.mm.imm8 "NP 0F 71 /2 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSRLW mm, imm8") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 0 dest count)))

(defx86 psrld.mm.mm/m64 "NP 0F D2 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSRLD mm, mm/m64") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 0 dest src)))

(defx86 psrld.mm.imm8 "NP 0F 72 /2 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSRLD mm, imm8") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 0 dest count)))

(defx86 psrlq.mm.mm/m64 "NP 0F D3 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSRLQ mm, mm/m64") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 64 0 dest src)))

(defx86 psrlq.mm.imm8 "NP 0F 73 /2 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSRLQ mm, imm8") (:page "PSRLW/PSRLD/PSRLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 64 0 dest count)))

(defx86 psraw.mm.mm/m64 "NP 0F E1 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSRAW mm, mm/m64") (:page "PSRAW/PSRAD/PSRAQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 1 dest src)))

(defx86 psraw.mm.imm8 "NP 0F 71 /4 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSRAW mm, imm8") (:page "PSRAW/PSRAD/PSRAQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 1 dest count)))

(defx86 psrad.mm.mm/m64 "NP 0F E2 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSRAD mm, mm/m64") (:page "PSRAW/PSRAD/PSRAQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 1 dest src)))

(defx86 psrad.mm.imm8 "NP 0F 72 /4 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSRAD mm, imm8") (:page "PSRAW/PSRAD/PSRAQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 1 dest count)))

(defx86 psllw.mm.mm/m64 "NP 0F F1 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSLLW mm, mm/m64") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 2 dest src)))

(defx86 psllw.mm.imm8 "NP 0F 71 /6 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSLLW mm, imm8") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 16 2 dest count)))

(defx86 pslld.mm.mm/m64 "NP 0F F2 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSLLD mm, mm/m64") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 2 dest src)))

(defx86 pslld.mm.imm8 "NP 0F 72 /6 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSLLD mm, imm8") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 32 2 dest count)))

(defx86 psllq.mm.mm/m64 "NP 0F F3 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSLLQ mm, mm/m64") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 64 2 dest src)))

(defx86 psllq.mm.imm8 "NP 0F 73 /6 ib"
  ((dest :rm mm 64 :rw) (count :imm imm 8 :r))
  (:asm "PSLLQ mm, imm8") (:page "PSLLW/PSLLD/PSLLQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (mmx-shift 64 2 dest count)))

(defx86 pavgb.mm1.mm2/m64 "NP 0F E0 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PAVGB mm, mm/m64") (:page "PAVGB/PAVGW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (ash (+ d s 1) -1))))

(defx86 pavgw.mm1.mm2/m64 "NP 0F E3 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PAVGW mm, mm/m64") (:page "PAVGB/PAVGW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d dest s src) (ash (+ d s 1) -1))))

(defx86 pmaxsw.mm1.mm2/m64 "NP 0F EE /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMAXSW mm, mm/m64") (:page "PMAXSB/PMAXSW/PMAXSD/PMAXSQ") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (max d s))))

(defx86 pmaxub.mm1.mm2/m64 "NP 0F DE /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMAXUB mm, mm/m64") (:page "PMAXUB/PMAXUW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (max d s))))

(defx86 pminsw.mm1.mm2/m64 "NP 0F EA /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMINSW mm, mm/m64") (:page "PMINSB/PMINSW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 16 t (d dest s src) (min d s))))

(defx86 pminub.mm1.mm2/m64 "NP 0F DA /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PMINUB mm, mm/m64") (:page "PMINUB/PMINUW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 8 nil (d dest s src) (min d s))))

(defx86 psadbw.mm1.mm2/m64 "NP 0F F6 /r"
  ((dest :reg mm 64 :rw) (src :rm mm 64 :r :mem 64))
  (:asm "PSADBW mm, mm/m64") (:page "PSADBW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-sad dest src)))

(defx86 rmi "NP 0F 70 /r ib"
  ((dest :reg mm 64 :w) (src :rm mm 64 :r :mem 64) (order :imm imm 8 :r))
  (:asm "PSHUFW mm1, mm2/m64, imm8") (:page "PSHUFW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-lanes 16 nil (d src) (bit-field src (* 16 (bit-field order (* 2 i) 2)) 16))))

(defx86 pextrw.r32.mm.imm8 "NP 0F C5 /r ib"
  ((dest :reg gpr 32 :w) (src :rm mm 64 :r) (sel :imm imm 8 :r))
  (:asm "PEXTRW reg, mm, imm8") (:page "PEXTRW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (bit-field src (* 16 (logand sel 3)) 16)))

(defx86 pinsrw.mm.r32/m16.imm8 "NP 0F C4 /r ib"
  ((dest :reg mm 64 :rw) (src :rm gpr 32 :r :mem 16) (sel :imm imm 8 :r))
  (:asm "PINSRW mm, r32/m16, imm8") (:page "PINSRW") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (dpb (wrap 16 src) (byte 16 (* 16 (logand sel 3))) dest)))

(defx86 pmovmskb.r32.mm "NP 0F D7 /r"
  ((dest :reg gpr 32 :w) (src :rm mm 64 :r))
  (:asm "PMOVMSKB reg, mm") (:page "PMOVMSKB") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest (mmx-msb src)))

(defx86 movntq.m64.mm "NP 0F E7 /r"
  ((dest :rm mem 64 :w) (src :reg mm 64 :r))
  (:asm "MOVNTQ m64, mm") (:page "MOVNTQ") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (setq dest src))

(defx86 rm~6 "NP 0F F7 /r"
  ((src :reg mm 64 :r) (mask :rm mm 64 :r))
  (:asm "MASKMOVQ mm1, mm2") (:page "MASKMOVQ") (:opsize 32) (:cpuid :sse)
  (mmx-enter)
  (mmx-maskmov src mask edi))

(defx86 movd.mm.r/m32 "NP 0F 6E /r"
  ((dest :reg mm 64 :w) (src :rm gpr 32 :r :mem 32))
  (:asm "MOVD mm, r/m32") (:page "MOVD/MOVQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (wrap 32 src)))

(defx86 movd.r/m32.mm "NP 0F 7E /r"
  ((dest :rm gpr 32 :w :mem 32) (src :reg mm 64 :r))
  (:asm "MOVD r/m32, mm") (:page "MOVD/MOVQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest (wrap 32 src)))

(defx86 movq.mm.mm/m64 "NP 0F 6F /r"
  ((dest :reg mm 64 :w) (src :rm mm 64 :r :mem 64))
  (:asm "MOVQ mm, mm/m64") (:page "MOVQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest src))

(defx86 movq.mm/m64.mm "NP 0F 7F /r"
  ((dest :rm mm 64 :w :mem 64) (src :reg mm 64 :r))
  (:asm "MOVQ mm/m64, mm") (:page "MOVQ") (:opsize 32) (:cpuid :mmx)
  (mmx-enter)
  (setq dest src))

(defx86 emms "NP 0F 77"
  ()
  (:asm "EMMS") (:page "EMMS") (:opsize 32) (:cpuid :mmx)
  (mmx-empty cpu))

