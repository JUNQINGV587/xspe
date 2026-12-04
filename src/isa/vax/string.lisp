;;;; string.lisp - the VAX character string instructions: MOVC3 MOVC5 CMPC3 CMPC5 LOCC SKPC SCANC SPANC MATCHC MOVTC MOVTUC, and CRC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Character String Instructions" and "CRC" *(unverified:
;;;; every fact of this file, the registers each instruction leaves most of
;;;; all, is from memory)*. A length is an unsigned word (0-65535).
;;;;
;;;; A string instruction on a VAX can stop in the middle: a fault on a
;;;; byte of its strings leaves PSL<FPD> set and R0-R5 saying where it
;;;; was, and after the fault's handler returns (REI to the instruction)
;;;; it goes on from there instead of from its operands. The maintainer
;;;; chose, by the build's mode (build-case, a constant):
;;;;
;;;;   - LLE builds: partial execution. Each instruction keeps its state
;;;;     in R0-R5 as it goes, byte by byte; a faulting access keeps them
;;;;     and sets PSL<FPD> in the state the fault restores (fpd-keep), so
;;;;     the exception's frame has FPD set; begun with FPD set, the
;;;;     instruction takes its state from R0-R5 (the operand specifiers are
;;;;     evaluated again, their values unused). The layout of R0-R5 while
;;;;     FPD is set is an implementation's [VAXARM] *(unverified)*; this
;;;;     one is the description's own, given with each instruction. An
;;;;     interrupt is taken between instructions only, not in the middle.
;;;;   - HLE builds: the instruction runs whole. Before it moves a byte it
;;;;     translates every page of its strings (probe-range), so that a
;;;;     fault comes before anything is written and the instruction runs
;;;;     again from its start. Begun with FPD set (an interrupted
;;;;     instruction of an LLE run or another implementation) it is
;;;;     refused (+refused-fpd+).
;;;;
;;;; Both give the same final registers and codes.
;;;;
;;;; MOVC3 and MOVC5 move as if the source were read before the
;;;; destination is written (overlapping strings are allowed). MOVTC and
;;;; MOVTUC with overlapping source and destination are UNPREDICTABLE.

(in-package :isa.vax)

(defconstant +refused-fpd+ 9)              ; an instruction begun with PSL<FPD> set

;; translate the pages of the LEN bytes at VA for an access (WRT 1 a write)
;; of the current mode: the fault of the first page that has one
(defvaxfn probe-range ((va (unsigned-byte 32)) (len (unsigned-byte 32)) (wrt (unsigned-byte 1)))
  (when (and (/= len 0) (= (vax-mapen cpu) 1))
    (let ((a va) (end (+ va len)))
      (loop while (< a end)
            do (mcall translate (wrap 32 a) (reg-field psl cur) wrt)
               (exit-if-raised)
               (setq a (+ (logand a (lognot 511)) 512)))))
  0)

(defmacro probed (&rest ranges)
  "each (va len wrt) of RANGES translated, then nothing more can fault"
  `(progn ,@(loop for (va len wrt) in ranges
                  collect `(progn (mcall probe-range ,va ,len ,wrt) (exit-if-raised)))))

(defmacro no-fpd (&body body)
  `(if (= (reg-field psl fpd) 1) (refuse +refused-fpd+) (progn ,@body)))

(defmacro byte-at (a) `(rd 8 (wrap 32 ,a)))

;;; ---- partial execution (LLE) ----------------------------------------------------------

;; after a faulting access: R0-R5 and PSL<FPD> kept in the state the fault
;; restores (exec.lisp's step), then the body is left
(defmacro fpd-keep ()
  `(progn (dotimes (i 6) (setf (aref (vax-sr cpu) i) (reg r i)))
          (setf (vax-spsl cpu) (logior (vax-spsl cpu) ,(ash 1 27)))
          (return-from vax-sem 0)))

;; an N-bit read and a byte write of the current mode that keep the state
;; when they fault
(defmacro sget (n a)
  (let ((v (gensym "V")))
    `(let ((,v (mcall ,(vax-fn-of "READ" n) (wrap 32 ,a) (reg-field psl cur))))
       (when (/= (vax-exc cpu) 0) (fpd-keep))
       ,v)))
(defmacro sput (a v)
  `(progn (mcall ,(vax-fn-of "WRITE" 8) (wrap 32 ,a) (wrap 8 ,v) (reg-field psl cur))
          (when (/= (vax-exc cpu) 0) (fpd-keep))))

(defmacro rr (k) `(reg r ,k))
(defmacro setr (k v) `(set-reg r ,k (wrap 32 ,v)))

;; the LLE body: INIT (R0-R5 from the operands) unless begun with PSL<FPD>,
;; then BODY on the registers, then FPD cleared
(defmacro partial ((&rest init) &body body)
  `(progn (when (= (reg-field psl fpd) 0) ,@init (set-reg-field psl fpd 1))
          ,@body
          (set-reg-field psl fpd 0)))

;; the build's choice (header)
(defmacro by-mode (&key whole partial)
  `(build-case (:hle (no-fpd ,whole)) (t ,partial)))

;; the codes N Z V C as bits 3-0, and back
(defmacro codes-now () `(logand (reg psl) 15))
(defmacro codes-set (c)
  `(set-reg-fields psl n (bit-at ,c 3) z (bit-at ,c 2) v (bit-at ,c 1) c (bit-at ,c 0)))

;; move LEN bytes from SRC to DST as if read first: forward, or backward
;; when the destination begins inside the source
(defmacro move-bytes (len src dst)
  `(if (and (> ,dst ,src) (< ,dst (+ ,src ,len)))
       (let ((i ,len))
         (loop while (> i 0)
               do (setq i (- i 1))
                  (wr 8 (wrap 32 (+ ,dst i)) (byte-at (+ ,src i)))))
       (dotimes (i ,len)
         (wr 8 (wrap 32 (+ ,dst i)) (byte-at (+ ,src i))))))

;; MOVC3 and MOVC5 partly: R0 the source bytes the move leaves (constant),
;; R1 R3 the source and destination addresses (moving forward; fixed at the
;; move's end when it goes backward), R2 the fill (7-0), the codes (11-8),
;; backward (12) and the move's length K (31-16), R4 the fill bytes left,
;; R5 the move's bytes left
(defmacro movc-partial (srclen srcaddr fill dstlen dstaddr)
  `(partial ((let* ((k (min ,srclen ,dstlen))
                    (back (b2i (and (> ,dstaddr ,srcaddr) (< ,dstaddr (+ ,srcaddr k))))))
               (cc-cmp 16 ,srclen ,dstlen)
               (setr 0 (- ,srclen k))
               (setr 1 (if (= back 1) (+ ,srcaddr k) ,srcaddr))
               (setr 2 (logior (wrap 8 ,fill) (ash (codes-now) 8) (ash back 12) (ash k 16)))
               (setr 3 (if (= back 1) (+ ,dstaddr k) ,dstaddr))
               (setr 4 (- ,dstlen k))
               (setr 5 k)))
     (let ((k (bit-field (rr 2) 16 16)))
       (loop while (> (rr 5) 0)
             do (if (= (bit-at (rr 2) 12) 1)
                    (let ((i (- (rr 5) 1)))
                      (sput (+ (- (rr 3) k) i) (sget 8 (+ (- (rr 1) k) i)))
                      (setr 5 i))
                    (progn
                      (sput (rr 3) (sget 8 (rr 1)))
                      (setr 1 (+ (rr 1) 1)) (setr 3 (+ (rr 3) 1)) (setr 5 (- (rr 5) 1))))))
     (loop while (> (rr 4) 0)
           do (sput (rr 3) (bit-field (rr 2) 0 8))
              (setr 3 (+ (rr 3) 1)) (setr 4 (- (rr 4) 1)))
     (codes-set (bit-field (rr 2) 8 4))
     (setr 2 0)))

(defvax movc3 (len srcaddr dstaddr)
  (:doc "MOVC3 len.rw, srcaddr.ab, dstaddr.ab")
  (by-mode
   :whole (progn
            (probed (srcaddr len 0) (dstaddr len 1))
            (move-bytes len srcaddr dstaddr)
            (set-reg r 0 0) (set-reg r 1 (wrap 32 (+ srcaddr len))) (set-reg r 2 0)
            (set-reg r 3 (wrap 32 (+ dstaddr len))) (set-reg r 4 0) (set-reg r 5 0)
            (set-reg-fields psl n 0 z 1 v 0 c 0))
   :partial (movc-partial len srcaddr 0 len dstaddr)))

(defvax movc5 (srclen srcaddr fill dstlen dstaddr)
  (:doc "MOVC5 srclen.rw, srcaddr.ab, fill.rb, dstlen.rw, dstaddr.ab")
  (by-mode
   :whole (let ((k (min srclen dstlen)))
            (probed (srcaddr k 0) (dstaddr dstlen 1))
            (move-bytes k srcaddr dstaddr)
            (loop for i from k below dstlen do (wr 8 (wrap 32 (+ dstaddr i)) fill))
            (set-reg r 0 (- srclen k)) (set-reg r 1 (wrap 32 (+ srcaddr k))) (set-reg r 2 0)
            (set-reg r 3 (wrap 32 (+ dstaddr dstlen))) (set-reg r 4 0) (set-reg r 5 0)
            (cc-cmp 16 srclen dstlen))
   :partial (movc-partial srclen srcaddr fill dstlen dstaddr)))

;; the codes of a byte comparison: A against B
(defmacro cc-bytes (a b) `(cc-cmp 8 ,a ,b))

(defvax cmpc3 (len src1addr src2addr)
  (:doc "CMPC3 len.rw, src1addr.ab, src2addr.ab")
  (by-mode
   :whole (progn
            (probed (src1addr len 0) (src2addr len 0))
            (let ((i 0) (a 0) (b 0))
              (loop while (and (< i len) (= a b))
                    do (setq a (byte-at (+ src1addr i)) b (byte-at (+ src2addr i)))
                       (when (= a b) (setq i (+ i 1))))
              (cc-bytes a b)
              (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ src1addr i)))
              (set-reg r 2 (- len i)) (set-reg r 3 (wrap 32 (+ src2addr i)))))
   ;; partly: R0 R2 the bytes left, R1 R3 the addresses
   :partial (partial ((setr 0 len) (setr 1 src1addr) (setr 2 len) (setr 3 src2addr))
              (let ((a 0) (b 0))
                (loop while (and (> (rr 0) 0) (= a b))
                      do (setq a (sget 8 (rr 1)) b (sget 8 (rr 3)))
                         (when (= a b)
                           (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1))
                           (setr 2 (- (rr 2) 1)) (setr 3 (+ (rr 3) 1))))
                (cc-bytes a b)))))

(defvax cmpc5 (src1len src1addr fill src2len src2addr)
  (:doc "CMPC5 src1len.rw, src1addr.ab, fill.rb, src2len.rw, src2addr.ab: the shorter string filled")
  (by-mode
   :whole (progn
            (probed (src1addr src1len 0) (src2addr src2len 0))
            (let ((i 0) (a 0) (b 0) (n (max src1len src2len)))
              (loop while (and (< i n) (= a b))
                    do (setq a (if (< i src1len) (byte-at (+ src1addr i)) fill)
                             b (if (< i src2len) (byte-at (+ src2addr i)) fill))
                       (when (= a b) (setq i (+ i 1))))
              (cc-bytes a b)
              (set-reg r 0 (- src1len (min i src1len))) (set-reg r 1 (wrap 32 (+ src1addr (min i src1len))))
              (set-reg r 2 (- src2len (min i src2len))) (set-reg r 3 (wrap 32 (+ src2addr (min i src2len))))))
   ;; partly: R0 the first string's bytes left, R1 its address, R2 the
   ;; second's bytes left (15-0) and the fill (23-16), R3 its address
   :partial (partial ((setr 0 src1len) (setr 1 src1addr) (setr 2 (logior src2len (ash fill 16)))
                      (setr 3 src2addr))
              (let ((a 0) (b 0) (f (bit-field (rr 2) 16 8)))
                (loop while (and (or (> (rr 0) 0) (> (bit-field (rr 2) 0 16) 0)) (= a b))
                      do (setq a (if (> (rr 0) 0) (sget 8 (rr 1)) f)
                               b (if (> (bit-field (rr 2) 0 16) 0) (sget 8 (rr 3)) f))
                         (when (= a b)
                           (when (> (rr 0) 0) (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1)))
                           (when (> (bit-field (rr 2) 0 16) 0) (setr 2 (- (rr 2) 1)) (setr 3 (+ (rr 3) 1)))))
                (setr 2 (bit-field (rr 2) 0 16))
                (cc-bytes a b)))))

;; LOCC and SKPC: the first byte equal (not equal) to CHAR; R0 the bytes
;; left with it (0: none), R1 its address; Z when there is none
(defmacro def-locate (name test)
  `(defvax ,name (char len addr)
     (:doc ,(format nil "~A char.rb, len.rw, addr.ab" name))
     (by-mode
      :whole (progn
               (probed (addr len 0))
               (let ((i 0))
                 (loop while (and (< i len) (not (let ((b (byte-at (+ addr i)))) ,test)))
                       do (setq i (+ i 1)))
                 (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ addr i)))
                 (set-reg-fields psl n 0 z (b2i (= i len)) v 0 c 0)))
      ;; partly: R0 the bytes left (15-0) and the character (23-16), R1 the address
      :partial (partial ((setr 0 (logior len (ash char 16))) (setr 1 addr))
                 (let ((char (bit-field (rr 0) 16 8)) (going 1))
                   (loop while (and (= going 1) (> (bit-field (rr 0) 0 16) 0))
                         do (if (let ((b (sget 8 (rr 1)))) ,test)
                                (setq going 0)
                                (progn (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1)))))
                   (setr 0 (bit-field (rr 0) 0 16))
                   (set-reg-fields psl n 0 z (b2i (= (rr 0) 0)) v 0 c 0))))))

(def-locate locc (= b char))
(def-locate skpc (/= b char))

;; SCANC and SPANC: the first byte whose table entry AND MASK is nonzero (zero)
(defmacro def-scan (name test)
  `(defvax ,name (len addr tbladdr mask)
     (:doc ,(format nil "~A len.rw, addr.ab, tbladdr.ab, mask.rb" name))
     (by-mode
      :whole (progn
               (probed (addr len 0) (tbladdr 256 0))
               (let ((i 0))
                 (loop while (and (< i len) (not (let ((m (logand (byte-at (+ tbladdr (byte-at (+ addr i)))) mask))) ,test)))
                       do (setq i (+ i 1)))
                 (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ addr i)))
                 (set-reg r 2 0) (set-reg r 3 tbladdr)
                 (set-reg-fields psl n 0 z (b2i (= i len)) v 0 c 0)))
      ;; partly: R0 the bytes left, R1 the address, R2 the mask, R3 the table
      :partial (partial ((setr 0 len) (setr 1 addr) (setr 2 mask) (setr 3 tbladdr))
                 (let ((going 1))
                   (loop while (and (= going 1) (> (rr 0) 0))
                         do (if (let ((m (logand (sget 8 (+ (rr 3) (sget 8 (rr 1)))) (rr 2)))) ,test)
                                (setq going 0)
                                (progn (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1)))))
                   (setr 2 0)
                   (set-reg-fields psl n 0 z (b2i (= (rr 0) 0)) v 0 c 0))))))

(def-scan scanc (/= m 0))
(def-scan spanc (= m 0))

(defvax matchc (objlen objaddr srclen srcaddr)
  (:doc "MATCHC objlen.rw, objaddr.ab, srclen.rw, srcaddr.ab: the object in the source")
  (by-mode
   :whole (progn
            (probed (objaddr objlen 0) (srcaddr srclen 0))
            (let ((at 0) (found (if (= objlen 0) 1 0)))
              (loop while (and (= found 0) (<= (+ at objlen) srclen))
                    do (let ((k 0))
                         (loop while (and (< k objlen) (= (byte-at (+ objaddr k)) (byte-at (+ srcaddr at k))))
                               do (setq k (+ k 1)))
                         (if (= k objlen) (setq found 1) (setq at (+ at 1)))))
              (if (= found 1)
                  (progn (set-reg r 0 0) (set-reg r 1 (wrap 32 (+ objaddr objlen)))
                         (set-reg r 2 (- srclen at objlen)) (set-reg r 3 (wrap 32 (+ srcaddr at objlen))))
                  (progn (set-reg r 0 objlen) (set-reg r 1 objaddr)
                         (set-reg r 2 0) (set-reg r 3 (wrap 32 (+ srcaddr srclen)))))
              (set-reg-fields psl n 0 z found v 0 c 0)))
   ;; partly: R0 R1 the object, R2 the source bytes left from the place
   ;; tried, R3 that place (a fault while comparing tries it again)
   :partial (partial ((setr 0 objlen) (setr 1 objaddr) (setr 2 srclen) (setr 3 srcaddr))
              (let ((found (if (= (rr 0) 0) 1 0)))
                (loop while (and (= found 0) (<= (rr 0) (rr 2)))
                      do (let ((k 0))
                           (loop while (and (< k (rr 0)) (= (sget 8 (+ (rr 1) k)) (sget 8 (+ (rr 3) k))))
                                 do (setq k (+ k 1)))
                           (if (= k (rr 0))
                               (setq found 1)
                               (progn (setr 2 (- (rr 2) 1)) (setr 3 (+ (rr 3) 1))))))
                (if (= found 1)
                    (progn (setr 2 (- (rr 2) (rr 0))) (setr 3 (+ (rr 3) (rr 0)))
                           (setr 1 (+ (rr 1) (rr 0))) (setr 0 0))
                    (progn (setr 3 (+ (rr 3) (rr 2))) (setr 2 0)))
                (set-reg-fields psl n 0 z found v 0 c 0)))))

;; do the strings at A (LA bytes) and B (LB bytes) overlap?
(defmacro overlap (a la b lb) `(and (> ,la 0) (> ,lb 0) (< ,a (+ ,b ,lb)) (< ,b (+ ,a ,la))))

(defvax movtc (srclen srcaddr fill tbladdr dstlen dstaddr)
  (:doc "MOVTC srclen.rw, srcaddr.ab, fill.rb, tbladdr.ab, dstlen.rw, dstaddr.ab")
  (by-mode
   :whole (let ((k (min srclen dstlen)))
            (if (overlap srcaddr k dstaddr dstlen)
                (unpredictable +unpred-string-overlap+)
                (progn
                  (probed (srcaddr k 0) (tbladdr 256 0) (dstaddr dstlen 1))
                  (dotimes (i k)
                    (wr 8 (wrap 32 (+ dstaddr i)) (byte-at (+ tbladdr (byte-at (+ srcaddr i))))))
                  (loop for i from k below dstlen do (wr 8 (wrap 32 (+ dstaddr i)) fill))
                  (set-reg r 0 (- srclen k)) (set-reg r 1 (wrap 32 (+ srcaddr k))) (set-reg r 2 0)
                  (set-reg r 3 tbladdr) (set-reg r 4 0) (set-reg r 5 (wrap 32 (+ dstaddr dstlen)))
                  (cc-cmp 16 srclen dstlen))))
   ;; partly: R0 R1 the source's bytes left and address, R2 the fill (7-0)
   ;; and the codes (11-8), R3 the table, R4 R5 the destination's
   :partial (partial ((if (overlap srcaddr (min srclen dstlen) dstaddr dstlen)
                          (unpredictable +unpred-string-overlap+)
                          (progn
                            (cc-cmp 16 srclen dstlen)
                            (setr 0 srclen) (setr 1 srcaddr) (setr 2 (logior fill (ash (codes-now) 8)))
                            (setr 3 tbladdr) (setr 4 dstlen) (setr 5 dstaddr))))
              (loop while (and (> (rr 0) 0) (> (rr 4) 0))
                    do (sput (rr 5) (sget 8 (+ (rr 3) (sget 8 (rr 1)))))
                       (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1))
                       (setr 4 (- (rr 4) 1)) (setr 5 (+ (rr 5) 1)))
              (loop while (> (rr 4) 0)
                    do (sput (rr 5) (bit-field (rr 2) 0 8))
                       (setr 4 (- (rr 4) 1)) (setr 5 (+ (rr 5) 1)))
              (codes-set (bit-field (rr 2) 8 4))
              (setr 2 0))))

(defvax movtuc (srclen srcaddr esc tbladdr dstlen dstaddr)
  (:doc "MOVTUC srclen.rw, srcaddr.ab, esc.rb, tbladdr.ab, dstlen.rw, dstaddr.ab: until the escape")
  (by-mode
   :whole (let ((k (min srclen dstlen)))
            (if (overlap srcaddr k dstaddr k)
                (unpredictable +unpred-string-overlap+)
                (progn
                  (probed (srcaddr k 0) (tbladdr 256 0) (dstaddr k 1))
                  (let ((i 0) (escaped 0))
                    (loop while (and (< i k) (= escaped 0))
                          do (let ((tb (byte-at (+ tbladdr (byte-at (+ srcaddr i))))))
                               (if (= tb esc)
                                   (setq escaped 1)
                                   (progn (wr 8 (wrap 32 (+ dstaddr i)) tb) (setq i (+ i 1))))))
                    (set-reg r 0 (- srclen i)) (set-reg r 1 (wrap 32 (+ srcaddr i))) (set-reg r 2 0)
                    (set-reg r 3 tbladdr) (set-reg r 4 (- dstlen i)) (set-reg r 5 (wrap 32 (+ dstaddr i)))
                    (cc-cmp 16 srclen dstlen)
                    (set-reg-field psl v escaped)))))
   ;; partly: as MOVTC's, the escape in R2 (7-0)
   :partial (partial ((let ((k (min srclen dstlen)))
                        (if (overlap srcaddr k dstaddr k)
                            (unpredictable +unpred-string-overlap+)
                            (progn
                              (cc-cmp 16 srclen dstlen)
                              (setr 0 srclen) (setr 1 srcaddr) (setr 2 (logior esc (ash (codes-now) 8)))
                              (setr 3 tbladdr) (setr 4 dstlen) (setr 5 dstaddr)))))
              (let ((escaped 0))
                (loop while (and (= escaped 0) (> (rr 0) 0) (> (rr 4) 0))
                      do (let ((tb (sget 8 (+ (rr 3) (sget 8 (rr 1))))))
                           (if (= tb (bit-field (rr 2) 0 8))
                               (setq escaped 1)
                               (progn (sput (rr 5) tb)
                                      (setr 0 (- (rr 0) 1)) (setr 1 (+ (rr 1) 1))
                                      (setr 4 (- (rr 4) 1)) (setr 5 (+ (rr 5) 1))))))
                (codes-set (bit-field (rr 2) 8 4))
                (setr 2 0)
                (set-reg-field psl v escaped)))))

;; CRC: the table's 16 longwords, a nibble at a time, the low one first
(defvax crc (tbl inicrc strlen stream)
  (:doc "CRC tbl.ab, inicrc.rl, strlen.rw, stream.ab")
  (by-mode
   :whole (progn
            (probed (tbl 64 0) (stream strlen 0))
            (let ((c inicrc))
              (dotimes (i strlen)
                (setq c (logxor c (byte-at (+ stream i))))
                (setq c (logxor (ash c -4) (rd 32 (wrap 32 (+ tbl (* 4 (wrap 4 c)))))))
                (setq c (logxor (ash c -4) (rd 32 (wrap 32 (+ tbl (* 4 (wrap 4 c))))))))
              (set-reg r 0 c) (set-reg r 1 0) (set-reg r 2 0) (set-reg r 3 (wrap 32 (+ stream strlen)))
              (set-reg-fields psl n (msb 32 c) z (zbit c) v 0 c 0)))
   ;; partly: R0 the CRC so far, R1 the table, R2 the bytes left, R3 the
   ;; stream's address (a byte is done whole or not at all)
   :partial (partial ((setr 0 inicrc) (setr 1 tbl) (setr 2 strlen) (setr 3 stream))
              (loop while (> (rr 2) 0)
                    do (let* ((c (logxor (rr 0) (sget 8 (rr 3))))
                              (c1 (logxor (ash c -4) (sget 32 (+ (rr 1) (* 4 (wrap 4 c))))))
                              (c2 (logxor (ash c1 -4) (sget 32 (+ (rr 1) (* 4 (wrap 4 c1)))))))
                         (setr 0 c2) (setr 2 (- (rr 2) 1)) (setr 3 (+ (rr 3) 1))))
              (setr 1 0)
              (let ((c (rr 0)))
                (set-reg-fields psl n (msb 32 c) z (zbit c) v 0 c 0)))))
