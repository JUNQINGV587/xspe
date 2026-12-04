;;;; string.lisp - the VAX character string instructions: MOVC3 MOVC5 CMPC3 CMPC5 LOCC SKPC SCANC SPANC MATCHC MOVTC MOVTUC, and CRC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Character String Instructions" and "CRC" *(unverified:
;;;; every fact of this file, the registers each instruction leaves most of
;;;; all, is from memory)*. A length is an unsigned word (0-65535).
;;;;
;;;; A string instruction on a VAX can be interrupted in the middle, with
;;;; PSL<FPD> and its registers saying where it was. Here it runs to its
;;;; end in one step: before it moves a byte it translates every page of
;;;; its strings (probe-range), so that a fault comes before anything is
;;;; written and the instruction runs again from its start. With
;;;; PSL<FPD> set at its start (an interrupted instruction of another
;;;; implementation) it is refused (+refused-fpd+).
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

(defvax movc3 (len srcaddr dstaddr)
  (:doc "MOVC3 len.rw, srcaddr.ab, dstaddr.ab")
  (no-fpd
    (probed (srcaddr len 0) (dstaddr len 1))
    (move-bytes len srcaddr dstaddr)
    (set-reg r 0 0) (set-reg r 1 (wrap 32 (+ srcaddr len))) (set-reg r 2 0)
    (set-reg r 3 (wrap 32 (+ dstaddr len))) (set-reg r 4 0) (set-reg r 5 0)
    (set-reg-fields psl n 0 z 1 v 0 c 0)))

(defvax movc5 (srclen srcaddr fill dstlen dstaddr)
  (:doc "MOVC5 srclen.rw, srcaddr.ab, fill.rb, dstlen.rw, dstaddr.ab")
  (no-fpd
    (let ((k (min srclen dstlen)))
      (probed (srcaddr k 0) (dstaddr dstlen 1))
      (move-bytes k srcaddr dstaddr)
      (loop for i from k below dstlen do (wr 8 (wrap 32 (+ dstaddr i)) fill))
      (set-reg r 0 (- srclen k)) (set-reg r 1 (wrap 32 (+ srcaddr k))) (set-reg r 2 0)
      (set-reg r 3 (wrap 32 (+ dstaddr dstlen))) (set-reg r 4 0) (set-reg r 5 0)
      (cc-cmp 16 srclen dstlen))))

;; the codes of a byte comparison: A against B
(defmacro cc-bytes (a b) `(cc-cmp 8 ,a ,b))

(defvax cmpc3 (len src1addr src2addr)
  (:doc "CMPC3 len.rw, src1addr.ab, src2addr.ab")
  (no-fpd
    (probed (src1addr len 0) (src2addr len 0))
    (let ((i 0) (a 0) (b 0))
      (loop while (and (< i len) (= a b))
            do (setq a (byte-at (+ src1addr i)) b (byte-at (+ src2addr i)))
               (when (= a b) (setq i (+ i 1))))
      (cc-bytes a b)
      (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ src1addr i)))
      (set-reg r 2 (- len i)) (set-reg r 3 (wrap 32 (+ src2addr i))))))

(defvax cmpc5 (src1len src1addr fill src2len src2addr)
  (:doc "CMPC5 src1len.rw, src1addr.ab, fill.rb, src2len.rw, src2addr.ab: the shorter string filled")
  (no-fpd
    (probed (src1addr src1len 0) (src2addr src2len 0))
    (let ((i 0) (a 0) (b 0) (n (max src1len src2len)))
      (loop while (and (< i n) (= a b))
            do (setq a (if (< i src1len) (byte-at (+ src1addr i)) fill)
                     b (if (< i src2len) (byte-at (+ src2addr i)) fill))
               (when (= a b) (setq i (+ i 1))))
      (cc-bytes a b)
      (set-reg r 0 (- src1len (min i src1len))) (set-reg r 1 (wrap 32 (+ src1addr (min i src1len))))
      (set-reg r 2 (- src2len (min i src2len))) (set-reg r 3 (wrap 32 (+ src2addr (min i src2len)))))))

;; LOCC and SKPC: the first byte equal (not equal) to CHAR; R0 the bytes
;; left with it (0: none), R1 its address; Z when there is none
(defmacro def-locate (name test)
  `(defvax ,name (char len addr)
     (:doc ,(format nil "~A char.rb, len.rw, addr.ab" name))
     (no-fpd
       (probed (addr len 0))
       (let ((i 0))
         (loop while (and (< i len) (not (let ((b (byte-at (+ addr i)))) ,test)))
               do (setq i (+ i 1)))
         (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ addr i)))
         (set-reg-fields psl n 0 z (b2i (= i len)) v 0 c 0)))))

(def-locate locc (= b char))
(def-locate skpc (/= b char))

;; SCANC and SPANC: the first byte whose table entry AND MASK is nonzero (zero)
(defmacro def-scan (name test)
  `(defvax ,name (len addr tbladdr mask)
     (:doc ,(format nil "~A len.rw, addr.ab, tbladdr.ab, mask.rb" name))
     (no-fpd
       (probed (addr len 0) (tbladdr 256 0))
       (let ((i 0))
         (loop while (and (< i len) (not (let ((m (logand (byte-at (+ tbladdr (byte-at (+ addr i)))) mask))) ,test)))
               do (setq i (+ i 1)))
         (set-reg r 0 (- len i)) (set-reg r 1 (wrap 32 (+ addr i)))
         (set-reg r 2 0) (set-reg r 3 tbladdr)
         (set-reg-fields psl n 0 z (b2i (= i len)) v 0 c 0)))))

(def-scan scanc (/= m 0))
(def-scan spanc (= m 0))

(defvax matchc (objlen objaddr srclen srcaddr)
  (:doc "MATCHC objlen.rw, objaddr.ab, srclen.rw, srcaddr.ab: the object in the source")
  (no-fpd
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
      (set-reg-fields psl n 0 z found v 0 c 0))))

;; do the strings at A (LA bytes) and B (LB bytes) overlap?
(defmacro overlap (a la b lb) `(and (> ,la 0) (> ,lb 0) (< ,a (+ ,b ,lb)) (< ,b (+ ,a ,la))))

(defvax movtc (srclen srcaddr fill tbladdr dstlen dstaddr)
  (:doc "MOVTC srclen.rw, srcaddr.ab, fill.rb, tbladdr.ab, dstlen.rw, dstaddr.ab")
  (no-fpd
    (let ((k (min srclen dstlen)))
      (if (overlap srcaddr k dstaddr dstlen)
          (unpredictable +unpred-string-overlap+)
          (progn
            (probed (srcaddr k 0) (tbladdr 256 0) (dstaddr dstlen 1))
            (dotimes (i k)
              (wr 8 (wrap 32 (+ dstaddr i)) (byte-at (+ tbladdr (byte-at (+ srcaddr i))))))
            (loop for i from k below dstlen do (wr 8 (wrap 32 (+ dstaddr i)) fill))
            (set-reg r 0 (- srclen k)) (set-reg r 1 (wrap 32 (+ srcaddr k))) (set-reg r 2 0)
            (set-reg r 3 tbladdr) (set-reg r 4 0) (set-reg r 5 (wrap 32 (+ dstaddr dstlen)))
            (cc-cmp 16 srclen dstlen))))))

(defvax movtuc (srclen srcaddr esc tbladdr dstlen dstaddr)
  (:doc "MOVTUC srclen.rw, srcaddr.ab, esc.rb, tbladdr.ab, dstlen.rw, dstaddr.ab: until the escape")
  (no-fpd
    (let ((k (min srclen dstlen)))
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
              (set-reg-field psl v escaped)))))))

;; CRC: the table's 16 longwords, a nibble at a time, the low one first
(defvax crc (tbl inicrc strlen stream)
  (:doc "CRC tbl.ab, inicrc.rl, strlen.rw, stream.ab")
  (no-fpd
    (probed (tbl 64 0) (stream strlen 0))
    (let ((c inicrc))
      (dotimes (i strlen)
        (setq c (logxor c (byte-at (+ stream i))))
        (setq c (logxor (ash c -4) (rd 32 (wrap 32 (+ tbl (* 4 (wrap 4 c)))))))
        (setq c (logxor (ash c -4) (rd 32 (wrap 32 (+ tbl (* 4 (wrap 4 c))))))))
      (set-reg r 0 c) (set-reg r 1 0) (set-reg r 2 0) (set-reg r 3 (wrap 32 (+ stream strlen)))
      (set-reg-fields psl n (msb 32 c) z (zbit c) v 0 c 0))))
