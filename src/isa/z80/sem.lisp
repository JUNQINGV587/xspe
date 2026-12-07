;;;; sem.lisp - the Z80's register helpers, flag computation, ALU, shifts, bit ops and block instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [Z80UM] "Z80 CPU Instructions": 8-bit and 16-bit loads, arithmetic,
;;;; logical, rotate/shift, bit set/reset/test, DAA, block transfer/search/IO.

(in-package :isa.z80)

(defun z80-add-cycles (cpu n)
  (declare (type z80 cpu) (type u32 n))
  (setf (z80-cycles cpu) (wrap 64 (+ (z80-cycles cpu) n)))
  nil)

(defun z80-inc-r (cpu)
  "increment the 7-bit memory refresh counter R, preserving bit 7"
  (declare (type z80 cpu))
  (let ((r (z80-r cpu)))
    (declare (type u8 r))
    (setf (z80-r cpu) (logior (logand r #x80) (logand (+ r 1) #x7F))))
  nil)

(defun z80-rd8 (a)
  (declare (type u16 a))
  (z80-bus-read8 a))

(defun z80-wr8 (a v)
  (declare (type u16 a) (type u8 v))
  (z80-bus-write8 a v)
  nil)

(defun z80-rd16 (a)
  (declare (type u16 a))
  (let ((lo (z80-rd8 a)) (hi (z80-rd8 (wrap 16 (+ a 1)))))
    (declare (type u8 lo hi))
    (logior lo (ash hi 8))))

(defun z80-wr16 (a v)
  (declare (type u16 a) (type u16 v))
  (z80-wr8 a (logand v #xFF))
  (z80-wr8 (wrap 16 (+ a 1)) (ash v -8))
  nil)

(defun z80-fetch8 (cpu)
  (declare (type z80 cpu))
  (let ((pc (z80-pc cpu)))
    (declare (type u16 pc))
    (setf (z80-pc cpu) (wrap 16 (+ pc 1)))
    (z80-rd8 pc)))

(defun z80-fetch16 (cpu)
  (declare (type z80 cpu))
  (let ((lo (z80-fetch8 cpu)) (hi (z80-fetch8 cpu)))
    (declare (type u8 lo hi))
    (logior lo (ash hi 8))))

(defun z80-push16 (cpu v)
  (declare (type z80 cpu) (type u16 v))
  (let ((sp (wrap 16 (- (z80-sp cpu) 2))))
    (declare (type u16 sp))
    (setf (z80-sp cpu) sp)
    (z80-wr16 sp v))
  nil)

(defun z80-pop16 (cpu)
  (declare (type z80 cpu))
  (let* ((sp (z80-sp cpu)) (v (z80-rd16 sp)))
    (declare (type u16 sp v))
    (setf (z80-sp cpu) (wrap 16 (+ sp 2)))
    v))

(defun z80-s8 (b)
  "unsigned byte B as signed 8-bit integer"
  (declare (type u8 b))
  (if (logbitp 7 b) (- b 256) b))

;;; ---- register pairs and indexed HL/IX/IY ----------------------------------------------------------

(defun z80-hl-get (cpu idx)
  "HL (idx 0), IX (1) or IY (2)"
  (declare (type z80 cpu) (type u8 idx))
  (case idx
    (1 (z80-ix cpu))
    (2 (z80-iy cpu))
    (t (logior (ash (z80-h cpu) 8) (z80-l cpu)))))

(defun z80-hl-set (cpu idx v)
  (declare (type z80 cpu) (type u8 idx) (type u16 v))
  (case idx
    (1 (setf (z80-ix cpu) v))
    (2 (setf (z80-iy cpu) v))
    (t (setf (z80-h cpu) (ash v -8) (z80-l cpu) (logand v #xFF))))
  nil)

(defun z80-rp-get (cpu p idx)
  "register pair P (0 BC, 1 DE, 2 HL/IX/IY, 3 SP)"
  (declare (type z80 cpu) (type u8 p idx))
  (case p
    (0 (logior (ash (z80-b cpu) 8) (z80-c cpu)))
    (1 (logior (ash (z80-d cpu) 8) (z80-e cpu)))
    (2 (z80-hl-get cpu idx))
    (t (z80-sp cpu))))

(defun z80-rp-set (cpu p idx v)
  (declare (type z80 cpu) (type u8 p idx) (type u16 v))
  (case p
    (0 (setf (z80-b cpu) (ash v -8) (z80-c cpu) (logand v #xFF)))
    (1 (setf (z80-d cpu) (ash v -8) (z80-e cpu) (logand v #xFF)))
    (2 (z80-hl-set cpu idx v))
    (t (setf (z80-sp cpu) v)))
  nil)

(defun z80-rp2-get (cpu p idx)
  "register pair P for PUSH/POP (0 BC, 1 DE, 2 HL/IX/IY, 3 AF)"
  (declare (type z80 cpu) (type u8 p idx))
  (if (= p 3)
      (logior (ash (z80-a cpu) 8) (z80-f cpu))
      (z80-rp-get cpu p idx)))

(defun z80-rp2-set (cpu p idx v)
  (declare (type z80 cpu) (type u8 p idx) (type u16 v))
  (if (= p 3)
      (setf (z80-a cpu) (ash v -8) (z80-f cpu) (logand v #xFF))
      (z80-rp-set cpu p idx v))
  nil)

(defun z80-r8-get (cpu r idx)
  "8-bit register R (0-5 B C D E H L, 7 A), with H/L replaced by IXH/IXL or IYH/IYL when IDX > 0"
  (declare (type z80 cpu) (type u8 r idx))
  (case r
    (0 (z80-b cpu))
    (1 (z80-c cpu))
    (2 (z80-d cpu))
    (3 (z80-e cpu))
    (4 (case idx (1 (ash (z80-ix cpu) -8)) (2 (ash (z80-iy cpu) -8)) (t (z80-h cpu))))
    (5 (case idx (1 (logand (z80-ix cpu) #xFF)) (2 (logand (z80-iy cpu) #xFF)) (t (z80-l cpu))))
    (t (z80-a cpu))))

(defun z80-r8-set (cpu r idx v)
  (declare (type z80 cpu) (type u8 r idx v))
  (case r
    (0 (setf (z80-b cpu) v))
    (1 (setf (z80-c cpu) v))
    (2 (setf (z80-d cpu) v))
    (3 (setf (z80-e cpu) v))
    (4 (case idx
         (1 (setf (z80-ix cpu) (logior (ash v 8) (logand (z80-ix cpu) #xFF))))
         (2 (setf (z80-iy cpu) (logior (ash v 8) (logand (z80-iy cpu) #xFF))))
         (t (setf (z80-h cpu) v))))
    (5 (case idx
         (1 (setf (z80-ix cpu) (logior (logand (z80-ix cpu) #xFF00) v)))
         (2 (setf (z80-iy cpu) (logior (logand (z80-iy cpu) #xFF00) v)))
         (t (setf (z80-l cpu) v))))
    (t (setf (z80-a cpu) v)))
  nil)

(defun z80-ea (cpu idx)
  "address for (HL), (IX+d) or (IY+d); adds 8 T-states when indexed"
  (declare (type z80 cpu) (type u8 idx))
  (if (= idx 0)
      (logior (ash (z80-h cpu) 8) (z80-l cpu))
      (let ((d (z80-s8 (z80-fetch8 cpu))))
        (declare (type s32 d))
        (z80-add-cycles cpu 8)
        (wrap 16 (+ (z80-hl-get cpu idx) d)))))

;;; ---- flags ----------------------------------------------------------------------------------------

(defun z80-parity (v)
  "even parity flag bit (+FLAG-PV+ when V has an even number of 1-bits)"
  (declare (type u8 v))
  (let ((x (logxor v (ash v -4))))
    (declare (type u8 x))
    (setq x (logxor x (ash x -2)))
    (setq x (logxor x (ash x -1)))
    (if (= (logand x 1) 0) +flag-pv+ 0)))

(defun z80-szxy (v)
  "S, Z, Y, X flags from byte V"
  (declare (type u8 v))
  (logior (logand v (logior +flag-s+ +flag-xy+))
          (if (= v 0) +flag-z+ 0)))

(defun z80-szxyp (v)
  "S, Z, Y, X and even parity flags from byte V"
  (declare (type u8 v))
  (logior (z80-szxy v) (z80-parity v)))

(defun z80-cc (cpu cc)
  "condition CC (0 NZ, 1 Z, 2 NC, 3 C, 4 PO, 5 PE, 6 P, 7 M) -> 1 or 0"
  (declare (type z80 cpu) (type u8 cc))
  (let ((f (z80-f cpu)))
    (declare (type u8 f))
    (case cc
      (0 (if (logbitp 6 f) 0 1))
      (1 (if (logbitp 6 f) 1 0))
      (2 (if (logbitp 0 f) 0 1))
      (3 (if (logbitp 0 f) 1 0))
      (4 (if (logbitp 2 f) 0 1))
      (5 (if (logbitp 2 f) 1 0))
      (6 (if (logbitp 7 f) 0 1))
      (t (if (logbitp 7 f) 1 0)))))

;;; ---- 8-bit ALU ------------------------------------------------------------------------------------

(defun z80-add8 (cpu v cy)
  (declare (type z80 cpu) (type u8 v cy))
  (let* ((a (z80-a cpu))
         (sum (+ a v cy))
         (res (logand sum #xFF))
         (hc (if (> (+ (logand a #xF) (logand v #xF) cy) #xF) +flag-h+ 0))
         (ov (if (= (logand (lognot (logxor a v)) (logxor a res) #x80) #x80) +flag-pv+ 0))
         (cf (if (> sum #xFF) +flag-c+ 0)))
    (declare (type u8 a res hc ov cf) (type u16 sum))
    (setf (z80-a cpu) res
          (z80-f cpu) (logior (z80-szxy res) hc ov cf)))
  nil)

(defun z80-sub8 (cpu v cy keep-a)
  "SUB/SBC (keep-a 0) or CP (keep-a 1)"
  (declare (type z80 cpu) (type u8 v cy keep-a))
  (let* ((a (z80-a cpu))
         (diff (- a v cy))
         (res (logand diff #xFF))
         (hc (if (< (- (logand a #xF) (logand v #xF) cy) 0) +flag-h+ 0))
         (ov (if (= (logand (logxor a v) (logxor a res) #x80) #x80) +flag-pv+ 0))
         (cf (if (< diff 0) +flag-c+ 0))
         (xy (if (= keep-a 1) (logand v +flag-xy+) (logand res +flag-xy+))))
    (declare (type u8 a res hc ov cf xy) (type s32 diff))
    (when (= keep-a 0) (setf (z80-a cpu) res))
    (setf (z80-f cpu) (logior (logand res +flag-s+) (if (= res 0) +flag-z+ 0) xy hc ov +flag-n+ cf)))
  nil)

(defun z80-alu (cpu op v)
  "8-bit ALU OP (0 ADD, 1 ADC, 2 SUB, 3 SBC, 4 AND, 5 XOR, 6 OR, 7 CP)"
  (declare (type z80 cpu) (type u8 op v))
  (case op
    (0 (z80-add8 cpu v 0))
    (1 (z80-add8 cpu v (logand (z80-f cpu) 1)))
    (2 (z80-sub8 cpu v 0 0))
    (3 (z80-sub8 cpu v (logand (z80-f cpu) 1) 0))
    (4 (let ((r (logand (z80-a cpu) v)))
         (declare (type u8 r))
         (setf (z80-a cpu) r (z80-f cpu) (logior (z80-szxyp r) +flag-h+))))
    (5 (let ((r (logxor (z80-a cpu) v)))
         (declare (type u8 r))
         (setf (z80-a cpu) r (z80-f cpu) (z80-szxyp r))))
    (6 (let ((r (logior (z80-a cpu) v)))
         (declare (type u8 r))
         (setf (z80-a cpu) r (z80-f cpu) (z80-szxyp r))))
    (t (z80-sub8 cpu v 0 1)))
  nil)

(defun z80-inc8 (cpu v)
  (declare (type z80 cpu) (type u8 v))
  (let* ((res (wrap 8 (+ v 1)))
         (hc (if (= (logand v #xF) #xF) +flag-h+ 0))
         (ov (if (= v #x7F) +flag-pv+ 0)))
    (declare (type u8 res hc ov))
    (setf (z80-f cpu) (logior (z80-szxy res) hc ov (logand (z80-f cpu) +flag-c+)))
    res))

(defun z80-dec8 (cpu v)
  (declare (type z80 cpu) (type u8 v))
  (let* ((res (wrap 8 (- v 1)))
         (hc (if (= (logand v #xF) 0) +flag-h+ 0))
         (ov (if (= v #x80) +flag-pv+ 0)))
    (declare (type u8 res hc ov))
    (setf (z80-f cpu) (logior (z80-szxy res) hc ov +flag-n+ (logand (z80-f cpu) +flag-c+)))
    res))

(defun z80-daa (cpu)
  (declare (type z80 cpu))
  (let* ((a (z80-a cpu)) (f (z80-f cpu))
         (c (logand f +flag-c+)) (h (logand f +flag-h+)) (n (logand f +flag-n+))
         (corr 0) (new-c c))
    (declare (type u8 a f c h n corr new-c))
    (when (or (/= h 0) (> (logand a #xF) 9)) (setq corr (logior corr #x06)))
    (when (or (/= c 0) (> a #x99)) (setq corr (logior corr #x60) new-c +flag-c+))
    (let* ((res (wrap 8 (if (/= n 0) (- a corr) (+ a corr))))
           (new-h (logand (logxor a res) #x10)))
      (declare (type u8 res new-h))
      (setf (z80-a cpu) res
            (z80-f cpu) (logior (z80-szxyp res) new-h n new-c))))
  nil)

;;; ---- 16-bit ALU -----------------------------------------------------------------------------------

(defun z80-add16 (cpu a b)
  "ADD HL/IX/IY, rp: preserves S, Z, P/V; updates H, N=0, C, X/Y from high byte"
  (declare (type z80 cpu) (type u16 a b))
  (let* ((sum (+ a b))
         (res (logand sum #xFFFF))
         (hc (if (> (+ (logand a #xFFF) (logand b #xFFF)) #xFFF) +flag-h+ 0))
         (cf (if (> sum #xFFFF) +flag-c+ 0)))
    (declare (type u32 sum) (type u16 res) (type u8 hc cf))
    (setf (z80-f cpu) (logior (logand (z80-f cpu) (logior +flag-s+ +flag-z+ +flag-pv+))
                              (logand (ash res -8) +flag-xy+) hc cf))
    res))

(defun z80-adc16 (cpu a b)
  (declare (type z80 cpu) (type u16 a b))
  (let* ((cy (logand (z80-f cpu) 1))
         (sum (+ a b cy))
         (res (logand sum #xFFFF))
         (hc (if (> (+ (logand a #xFFF) (logand b #xFFF) cy) #xFFF) +flag-h+ 0))
         (ov (if (= (logand (lognot (logxor a b)) (logxor a res) #x8000) #x8000) +flag-pv+ 0))
         (cf (if (> sum #xFFFF) +flag-c+ 0)))
    (declare (type u32 sum) (type u16 res) (type u8 cy hc ov cf))
    (setf (z80-f cpu) (logior (if (logbitp 15 res) +flag-s+ 0)
                              (if (= res 0) +flag-z+ 0)
                              (logand (ash res -8) +flag-xy+) hc ov cf))
    res))

(defun z80-sbc16 (cpu a b)
  (declare (type z80 cpu) (type u16 a b))
  (let* ((cy (logand (z80-f cpu) 1))
         (diff (- a b cy))
         (res (logand diff #xFFFF))
         (hc (if (< (- (logand a #xFFF) (logand b #xFFF) cy) 0) +flag-h+ 0))
         (ov (if (= (logand (logxor a b) (logxor a res) #x8000) #x8000) +flag-pv+ 0))
         (cf (if (< diff 0) +flag-c+ 0)))
    (declare (type s32 diff) (type u16 res) (type u8 cy hc ov cf))
    (setf (z80-f cpu) (logior (if (logbitp 15 res) +flag-s+ 0)
                              (if (= res 0) +flag-z+ 0)
                              (logand (ash res -8) +flag-xy+) hc ov +flag-n+ cf))
    res))

;;; ---- rotates, shifts, CB ops ----------------------------------------------------------------------

(defun z80-rot (cpu op v)
  "CB rotate/shift OP (0 RLC, 1 RRC, 2 RL, 3 RR, 4 SLA, 5 SRA, 6 SLL, 7 SRL)"
  (declare (type z80 cpu) (type u8 op v))
  (let ((c (logand (z80-f cpu) 1)) (res 0) (nc 0))
    (declare (type u8 c res nc))
    (case op
      (0 (setq nc (ash v -7) res (logior (wrap 8 (ash v 1)) nc)))
      (1 (setq nc (logand v 1) res (logior (ash v -1) (ash nc 7))))
      (2 (setq nc (ash v -7) res (logior (wrap 8 (ash v 1)) c)))
      (3 (setq nc (logand v 1) res (logior (ash v -1) (ash c 7))))
      (4 (setq nc (ash v -7) res (wrap 8 (ash v 1))))
      (5 (setq nc (logand v 1) res (logior (ash v -1) (logand v #x80))))
      (6 (setq nc (ash v -7) res (logior (wrap 8 (ash v 1)) 1)))
      (t (setq nc (logand v 1) res (ash v -1))))
    (setf (z80-f cpu) (logior (z80-szxyp res) nc))
    res))

(defun z80-bit (cpu b v)
  (declare (type z80 cpu) (type u8 b v))
  (let ((m (logand v (ash 1 b))))
    (declare (type u8 m))
    (setf (z80-f cpu)
          (logior (logand (z80-f cpu) +flag-c+)
                  +flag-h+
                  (if (= m 0) (logior +flag-z+ +flag-pv+) 0)
                  (if (and (= b 7) (/= m 0)) +flag-s+ 0)
                  (logand v +flag-xy+))))
  nil)

;;; ---- block instructions (ED A0..BB) ---------------------------------------------------------------

(defun z80-block-ld (cpu step repeat)
  "LDI/LDD/LDIR/LDDR: STEP is +1 or -1"
  (declare (type z80 cpu) (type s32 step) (type u8 repeat))
  (let* ((hl (z80-hl-get cpu 0)) (de (z80-rp-get cpu 1 0)) (bc (z80-rp-get cpu 0 0))
         (v (z80-rd8 hl))
         (n (wrap 8 (+ (z80-a cpu) v))))
    (declare (type u16 hl de bc) (type u8 v n))
    (z80-wr8 de v)
    (z80-hl-set cpu 0 (wrap 16 (+ hl step)))
    (z80-rp-set cpu 1 0 (wrap 16 (+ de step)))
    (setq bc (wrap 16 (- bc 1)))
    (z80-rp-set cpu 0 0 bc)
    (setf (z80-f cpu)
          (logior (logand (z80-f cpu) (logior +flag-s+ +flag-z+ +flag-c+))
                  (if (/= bc 0) +flag-pv+ 0)
                  (logand n +flag-x+)
                  (if (logbitp 1 n) +flag-y+ 0)))
    (if (and (= repeat 1) (/= bc 0))
        (progn (setf (z80-pc cpu) (wrap 16 (- (z80-pc cpu) 2))) (z80-add-cycles cpu 21))
        (z80-add-cycles cpu 16)))
  nil)

(defun z80-block-cp (cpu step repeat)
  "CPI/CPD/CPIR/CPDR"
  (declare (type z80 cpu) (type s32 step) (type u8 repeat))
  (let* ((hl (z80-hl-get cpu 0)) (bc (z80-rp-get cpu 0 0))
         (a (z80-a cpu)) (v (z80-rd8 hl))
         (res (wrap 8 (- a v)))
         (hc (if (< (- (logand a #xF) (logand v #xF)) 0) +flag-h+ 0))
         (n (wrap 8 (- res (if (/= hc 0) 1 0)))))
    (declare (type u16 hl bc) (type u8 a v res hc n))
    (z80-hl-set cpu 0 (wrap 16 (+ hl step)))
    (setq bc (wrap 16 (- bc 1)))
    (z80-rp-set cpu 0 0 bc)
    (setf (z80-f cpu)
          (logior (logand (z80-f cpu) +flag-c+)
                  (logand res +flag-s+)
                  (if (= res 0) +flag-z+ 0)
                  hc +flag-n+
                  (if (/= bc 0) +flag-pv+ 0)
                  (logand n +flag-x+)
                  (if (logbitp 1 n) +flag-y+ 0)))
    (if (and (= repeat 1) (/= bc 0) (/= res 0))
        (progn (setf (z80-pc cpu) (wrap 16 (- (z80-pc cpu) 2))) (z80-add-cycles cpu 21))
        (z80-add-cycles cpu 16)))
  nil)

(defun z80-block-in (cpu step repeat)
  "INI/IND/INIR/INDR"
  (declare (type z80 cpu) (type s32 step) (type u8 repeat))
  (let* ((bc (z80-rp-get cpu 0 0)) (hl (z80-hl-get cpu 0))
         (v (z80-io-read8 bc))
         (b (wrap 8 (- (z80-b cpu) 1)))
         (k (+ v (logand (+ (z80-c cpu) step) #xFF)))
         (hc (if (> k #xFF) (logior +flag-h+ +flag-c+) 0)))
    (declare (type u16 bc hl k) (type u8 v b hc))
    (z80-wr8 hl v)
    (setf (z80-b cpu) b)
    (z80-hl-set cpu 0 (wrap 16 (+ hl step)))
    (setf (z80-f cpu) (logior (z80-szxy b) hc (z80-parity (logxor (logand k 7) b))
                              (if (logbitp 7 v) +flag-n+ 0)))
    (if (and (= repeat 1) (/= b 0))
        (progn (setf (z80-pc cpu) (wrap 16 (- (z80-pc cpu) 2))) (z80-add-cycles cpu 21))
        (z80-add-cycles cpu 16)))
  nil)

(defun z80-block-out (cpu step repeat)
  "OUTI/OUTD/OTIR/OTDR"
  (declare (type z80 cpu) (type s32 step) (type u8 repeat))
  (let* ((hl (z80-hl-get cpu 0))
         (v (z80-rd8 hl))
         (b (wrap 8 (- (z80-b cpu) 1)))
         (nhl (wrap 16 (+ hl step)))
         (k (+ v (logand nhl #xFF)))
         (hc (if (> k #xFF) (logior +flag-h+ +flag-c+) 0)))
    (declare (type u16 hl nhl k) (type u8 v b hc))
    (setf (z80-b cpu) b)
    (z80-io-write8 (logior (ash b 8) (z80-c cpu)) v)
    (z80-hl-set cpu 0 nhl)
    (setf (z80-f cpu) (logior (z80-szxy b) hc (z80-parity (logxor (logand k 7) b))
                              (if (logbitp 7 v) +flag-n+ 0)))
    (if (and (= repeat 1) (/= b 0))
        (progn (setf (z80-pc cpu) (wrap 16 (- (z80-pc cpu) 2))) (z80-add-cycles cpu 21))
        (z80-add-cycles cpu 16)))
  nil)
