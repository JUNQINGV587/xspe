;;;; sem.lisp - the USSE: the decoder, the encodings against Vita3K's patterns, each instruction on values (usse_sem).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every program here is ours, assembled from the encodings. Each expected
;;;; value is computed by hand from the semantics (the comment beside it),
;;;; not from a run.

(in-package :isa.usse)

;;; ---- the decoder: each instruction decodes to itself, or to a more specific one that also matches ----

(let ((n 0))
  (dolist (i (isa-insn-list 'usse))
    (dotimes (k 16)
      (let* ((fields (loop for (fn nil w) in (insn-fields i) append (list (intern (symbol-name fn) :keyword) (rnd w))))
             (word (logior (apply #'usse-assemble (insn-name i) fields)
                           ;; the bits no field and no fixed bit holds: random too
                           (logand (rnd 64) (lognot (logior (insn-mask i)
                                                            (loop for (nil pos w) in (insn-fields i)
                                                                  sum (ash (- (ash 1 w) 1) pos)))))))
             (best (first (sort (remove-if-not (lambda (j) (= (logand word (insn-mask j)) (insn-match j)))
                                               (copy-list (isa-insn-list 'usse)))
                                #'> :key (lambda (j) (logcount (insn-mask j)))))))
        (incf n)
        (check (list 'decode (insn-name i) word) (usse-decode word) (insn-index best)))))
  (format t "decoder: ~D instructions, ~D words decoded as the most specific encoding~%"
          (length (isa-insn-list 'usse)) n))

;; the groups of usse.decode: the earlier pattern wins where two match
(check "VPCK before VBW" (insn-name (nth (usse-decode (usse-assemble 'vpck)) (isa-insn-list 'usse))) 'vpck)
(check "VTSTMSK before VBW" (insn-name (nth (usse-decode (usse-assemble 'vtstmsk :wben 1)) (isa-insn-list 'usse))) 'vtstmsk)
(check "PHAS before SMLSI" (insn-name (nth (usse-decode (logior (usse-assemble 'phas) (ash 1 51))) (isa-insn-list 'usse))) 'phas)
(check "SMP before VLDST" (insn-name (nth (usse-decode (usse-assemble 'vldst :op 0)) (isa-insn-list 'usse))) 'smp)
(check "an unused opcode" (usse-decode (ash #b10110 59)) -1)

;;; ---- the encodings against Vita3K's patterns (usse_translator_entry.cpp at f68b6ee, [VITA3K]): the
;;; fixed bits of each, '0' and '1', must be ours ----

(defun pattern-bits (s)
  (let ((mask 0) (match 0))
    (loop for c across s for pos downfrom 63
          do (case c (#\0 (setq mask (logior mask (ash 1 pos))))
               (#\1 (setq mask (logior mask (ash 1 pos)) match (logior match (ash 1 pos))))))
    (values mask match)))

(dolist (p '((sop3 "10001ppcsnooderbmallfgghhhiiikttjjqquuuuuuuvvvvvvvwwwwwwwxxxxxxx")
             (i8mad "10011ppcsneedarbmtttuolfghijkqvvwwxxyyyyyyyzzzzzzzAAAAAAABBBBBBB")
             (vldst "111oopppsnmycrbakkkkddeetgffihjlqquuvvvvvvvwwwwwwwxxxxxxxzzzzzzz")
             (smp "11100pppsn-ymrceffaaddlltbbggkhhiijjoooooooqqqqqqquuuuuuuvvvvvvv")
             (phas "11111010s100eirc--matwwwppppppppbbnn--------xxxxxxoooooooddddddd")
             (nop "11111----000-----------101--------------------------------------")
             (br "11111ppps000e-----wynba00r----------------iloooooooooooooooooooo")
             (smlsi "11111010--01-n--ttttppppssssdrcieeeeeeeeaaaaaaaabbbbbbbbffffffff")
             (smbo "11111011--01-n--ddddddddddddssssssssssssrrrrrrrrrrrrcccccccccccc")
             (kill "11111001--11000000000pp0000001101111----------------------------")
             (limm "11111100sn10deiiiiiipppmmmmm--tt----uuuuuuuvvvvvvvvvvvvvvvvvvvvv")
             (depthf "11111011s-11recb----npp---tffa--kkddggggggghhhhhhhiiiiiiijjjjjjj")
             (spec "11111----scc----------------------------------------------------")))
  (destructuring-bind (name s) p
    (multiple-value-bind (mask match) (pattern-bits s)
      (let ((i (find-insn 'usse name)))
        (check (list 'vita3k name) (list (insn-mask i) (insn-match i)) (list mask match))))))
(format t "13 encodings' fixed bits as Vita3K's patterns~%")

;;; ---- the float instructions -------------------------------------------------------------------------

(defun pa-floats (&rest xs) (apply #'set-floats (usse-pa *cpu*) 0 xs))
(defun temps (from n) (bank-floats (usse-temp *cpu*) from n))

(defun nmad (op &rest fields)
  (apply #'usse-assemble op (append fields '(:mask 15 :src1-bank 2 :src1-n 0 :src2-bank 2 :src2-n 2 :src2-swiz 4)
                                    (nmad-swizzle "xyzw"))))

;; V32NMAD: src1 pa0-3, src2 pa4-7 (the numbers doubled: 2 is word 4)
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40)
(run-prog (list (nmad 'v32nmad-add)) :reset nil)
(check "v32nmad add" (temps 0 4) '(11.0 22.0 33.0 44.0))
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40)
(run-prog (list (apply #'usse-assemble 'v32nmad-mul :mask 15 :src1-bank 2 :src2-bank 2 :src2-n 2 :src2-swiz 4
                       :src1-mod 1 (nmad-swizzle "wzyx")))
          :reset nil)
(check "v32nmad mul, -src1.wzyx" (temps 0 4) '(-40.0 -60.0 -60.0 -40.0))
(usse-reset *cpu* 0) (pa-floats 1.5 2.5 -1.5 0.25 2.25 -0.5 3 0)
(run-prog (list (nmad 'v32nmad-frc)) :reset nil)
(check "v32nmad frc: a - floor(b)" (temps 0 4) '(-0.5 3.5 -4.5 0.25))
(usse-reset *cpu* 0) (pa-floats 0 5 0 0 1 3)
(setf (aref (usse-pa *cpu*) 0) #x7FC00000)
(run-prog (list (nmad 'v32nmad-min :mask 3)) :reset nil)
(check "v32nmad min: b < a ? b : a, a NaN kept" (list (aref (usse-temp *cpu*) 0) (bits-f32 (aref (usse-temp *cpu*) 1)))
       '(#x7FC00000 3.0))
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40)
(run-prog (list (nmad 'v32nmad-dot :mask 3)) :reset nil)
(check "v32nmad dot: 10 + 40 + 90 + 160 in x and y" (temps 0 4) '(300.0 300.0 0.0 0.0))
;; V16NMAD: halves, two a word
(usse-reset *cpu* 0)
(setf (aref (usse-pa *cpu*) 0) (halves 1 2) (aref (usse-pa *cpu*) 1) (halves 3 4)
      (aref (usse-pa *cpu*) 2) (halves 0.5 0.25) (aref (usse-pa *cpu*) 3) (halves -1 8))
(run-prog (list (nmad 'v16nmad-add :src2-n 1)) :reset nil)
(check "v16nmad add" (append (half-floats (aref (usse-temp *cpu*) 0)) (half-floats (aref (usse-temp *cpu*) 1)))
       '(1.5 2.25 2.0 12.0))
;; the guard: !P0 (pred field 4) with P0 clear runs, with P0 set does not
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40)
(run-prog (list (nmad 'v32nmad-add :pred 4)) :reset nil)
(check "!P0 with P0 clear" (temps 0 1) '(11.0))
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40) (setf (usse-pred *cpu*) 1)
(run-prog (list (nmad 'v32nmad-add :pred 4)) :reset nil)
(check "!P0 with P0 set" (temps 0 1) '(0.0))

;; VMAD2: src0 pa0 xy, src1 pa4, src2 pa8; an F32 destination takes x and y (decode_write_mask)
(usse-reset *cpu* 0) (pa-floats 2 3 0 0 5 7 0 0 1 -1)
(run-prog (list (usse-assemble 'vmad2 :mask 15 :src0-bank 1 :src0-n 0 :src0-swiz2 1 :src1-bank 2 :src1-n 2 :src1-swiz2 1
                               :src2-bank 2 :src2-n 4 :src2-swiz 4))
          :reset nil)
(check "vmad2: 2*5+1, 3*7-1, z w untouched" (temps 0 4) '(11.0 20.0 0.0 0.0))

;; VMAD: GPI0 (fpi 0-3) * src1 + GPI1 (fpi 4-7), vec4, then a repeat (external: +4 words)
(usse-reset *cpu* 0) (pa-floats 1 2 3 4 10 20 30 40)
(set-floats (usse-fpi *cpu*) 0 2 2 2 2 1 1 1 1)
(run-prog (list (usse-assemble 'vmad :opcode2 1 :mask 15 :src1-bank 2 :src1-swiz 4 :gpi0-n 0 :gpi0-swiz 4 :gpi1-n 1
                               :gpi1-swiz 4 :repeat-count 1))
          :reset nil)
(check "vmad: 2x+1 of pa0-3, then of pa4-7" (temps 0 8) '(3.0 5.0 7.0 9.0 21.0 41.0 61.0 81.0))

;; VCOMP: one component of src1, in each component of the mask
(usse-reset *cpu* 0) (pa-floats 1 2 4 8)
(run-prog (list (usse-assemble 'vcomp-rcp :mask 15 :src1-bank 2 :src-comp 2)) :reset nil)
(check "vcomp rcp of z" (temps 0 4) '(0.25 0.25 0.25 0.25))
(usse-reset *cpu* 0) (pa-floats 1 2 4 8)
(run-prog (list (usse-assemble 'vcomp-log :mask 1 :src1-bank 2 :src-comp 3)) :reset nil)
(check "vcomp log2 of w" (temps 0 2) '(3.0 0.0))
(usse-reset *cpu* 0) (setf (aref (usse-pa *cpu*) 0) #x7FC00000)
(run-prog (list (usse-assemble 'vcomp-exp :mask 1 :src1-bank 2 :src-comp 0)) :reset nil)
(check "vcomp exp of a NaN" (temps 0 1) '(1.0))
(usse-reset *cpu* 0) (pa-floats 4)
(run-prog (list (usse-assemble 'vcomp-rsq :mask 1 :src1-bank 2 :src-comp 0)) :reset nil)
(check "vcomp rsq of 4" (temps 0 1) '(0.5))

;; VDP: src1 (each channel named) . GPI0, vec3, into y
(usse-reset *cpu* 0) (pa-floats 1 2 3 99) (set-floats (usse-fpi *cpu*) 0 1 0.5 2 9)
(run-prog (list (usse-assemble 'vdp :mask 2 :src1-bank 2 :src1-swiz-x 0 :src1-swiz-y 1 :src1-swiz-z 2 :src1-swiz-w 3
                               :gpi0-swiz 4))
          :reset nil)
(check "vdp: 1 + 1 + 6 into y" (temps 0 2) '(0.0 8.0))

;; VDUAL: op1 GPI0 + GPI1 (vec4) into the unified store (temp, x y: an F32 vector store takes two), op2 the
;; reciprocal of the unified source pa0's x into GPI2 (the fixed mask 7 + 8)
(usse-reset *cpu* 0) (pa-floats 4)
(set-floats (usse-fpi *cpu*) 0 1 2 3 4 10 20 30 40)
(run-prog (list (usse-assemble 'vdual :comp-count-type 1 :op1 4 :op1-ext 1 :op2 7 :prim-ustore 1 :src-config 2
                               :gpi0-slot-num 0 :gpi0-swiz 4 :gpi1-slot-num 1 :gpi1-swiz 4 :unified-store-slot-bank 2
                               :unified-store-swiz 4 :prim-dest-num-gpi 2 :write-mask-non-gpi 7))
          :reset nil)
(check "vdual add | rcp" (list (temps 0 3) (bank-floats (usse-fpi *cpu*) 8 4))
       '((11.0 22.0 0.0) (0.25 0.25 0.25 0.25)))

;;; ---- moves ------------------------------------------------------------------------------------------

(run-prog (list (apply #'usse-assemble 'limm :dest-n 5 (limm-fields #xDEADBEEF))))
(check "limm" (aref (usse-temp *cpu*) 5) #xDEADBEEF)

(usse-reset *cpu* 0) (pa-floats 7 8)
(run-prog (list (usse-assemble 'vmov :data-type 5 :dest-n 1 :src1-bank 2 :src1-n 0 :src0-swiz 4 :mask 15)) :reset nil)
(check "vmov f32: x y into t2 t3" (temps 0 4) '(0.0 0.0 7.0 8.0))

;; a conditional move: where src0 < 0 src1, else src2
(usse-reset *cpu* 0) (pa-floats 7 8 0 0 -1 1) (set-floats (usse-temp *cpu*) 6 100 200)
(run-prog (list (usse-assemble 'vmovc :data-type 5 :move-type 1 :test2 1 :test1 0 :comp-sel 1 :src0-bank 1 :src0-n 2
                               :dest-n 0 :src1-bank 2 :src1-n 0 :src0-swiz 4 :src2-bank 0 :src2-n 3 :mask 15))
          :reset nil)
(check "vmov if src0 < 0" (temps 0 2) '(7.0 200.0))

;; VPCK F32 -> U8, scaled: round(clamp(x) * 255), ties to even
(usse-reset *cpu* 0) (pa-floats 0 0.5 1 2)
(run-prog (list (usse-assemble 'vpck :src-fmt 6 :dest-fmt 0 :scale 1 :mask 15 :src1-bank 2 :src2-bank 2 :sel1 1 :sel2 2
                               :sel3 3))
          :reset nil)
(check "vpck f32 -> u8" (aref (usse-temp *cpu*) 0) #xFFFF8000)

;;; ---- integers and colours ---------------------------------------------------------------------------

(defun vbw (op &rest fields) (apply #'usse-assemble op (append fields '(:src1-n 1 :dest-n 2 :src2-n 3))))
(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 1) #x12345678)
(run-prog (list (vbw 'vbw-and :src2-ext 1 :src2-bank 2 :src2-sel 30 :src2-n 15)) :reset nil)
(check "vbw and #x0F0F" (aref (usse-temp *cpu*) 2) #x00000608)
(setf (aref (usse-temp *cpu*) 3) 36)
(run-prog (list (vbw 'vbw-shl)) :reset nil)
(check "vbw shl by 36 & 31" (aref (usse-temp *cpu*) 2) #x23456780)
(setf (aref (usse-temp *cpu*) 3) 8)
(run-prog (list (vbw 'vbw-rol)) :reset nil)
(check "vbw rol 8" (aref (usse-temp *cpu*) 2) #x34567812)
(setf (aref (usse-temp *cpu*) 3) 4)
(run-prog (list (vbw 'vbw-rol16)) :reset nil)
(check "vbw rol16 4 (partial: the high half kept)" (aref (usse-temp *cpu*) 2) #x34566785)
(setf (aref (usse-temp *cpu*) 3) #xF)
(run-prog (list (vbw 'vbw-xor :rot 4 :invert 1)) :reset nil)
(check "vbw xor ~(src2 rol 4)" (aref (usse-temp *cpu*) 2) #xEDCBA977)
(setf (aref (usse-temp *cpu*) 1) #x80000000 (aref (usse-temp *cpu*) 3) 4)
(run-prog (list (vbw 'vbw-asr)) :reset nil)
(check "vbw asr" (aref (usse-temp *cpu*) 2) #xF8000000)

(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 0) 6 (aref (usse-temp *cpu*) 1) 7 (aref (usse-temp *cpu*) 2) 5)
(run-prog (list (usse-assemble 'i32mad2 :is-signed 1 :neg2 1 :src0-n 0 :src1-n 1 :src2-n 2 :dest-n 3)) :reset nil)
(check "i32mad2 6*7 - 5" (aref (usse-temp *cpu*) 3) 37)
(run-prog (list (usse-assemble 'i32mad2-sn :sn 1 :src0-n 0 :src1-n 1 :src2-n 2 :dest-n 4)) :reset nil)
(check "i32mad2 sn: src2" (aref (usse-temp *cpu*) 4) 5)
(setf (aref (usse-temp *cpu*) 0) #x00010003 (aref (usse-temp *cpu*) 1) 5 (aref (usse-temp *cpu*) 2) #xFFFF
      (aref (usse-temp *cpu*) 5) #xABCD0000)
(run-prog (list (usse-assemble 'i16mad :src0-n 0 :src1-n 1 :src2-n 2 :dest-n 5)) :reset nil)
(check "i16mad: 3*5 + 65535 in 16 bits" (aref (usse-temp *cpu*) 5) #xABCD000E)

;; SOP2: colour = c1 * (1 - 0) + c2 * c2 (csel2 2), alpha = a1 * 1 + 0
(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 0) #x80FF4080 (aref (usse-temp *cpu*) 1) #xFF302010)
(run-prog (list (usse-assemble 'sop2 :src1-n 0 :src2-n 1 :dest-n 2 :cmod1 1 :csel1 0 :csel2 2 :amod1 1 :asel1 0 :asel2 0))
          :reset nil)
;; x 128 + 16*16/255 = 129.004 -> 129; y 64 + 32*32/255 = 68.02 -> 68; z 255 + 9.04 -> 255 (clamped); a 128
(check "sop2" (aref (usse-temp *cpu*) 2) #x80FF4481)

;;; ---- tests, predicates and branches ----------------------------------------------------------------

;; t1 = 0; do { t1 += 10; t0 -= 1 } while (t0 > 0), with t0 = 3
(run-prog (list (apply #'usse-assemble 'limm :dest-n 0 (limm-fields 3))
                (apply #'usse-assemble 'limm :dest-n 1 (limm-fields 0))
                (usse-assemble 'i32mad2 :is-signed 1 :src0-n 1 :src1-ext 1 :src1-bank 2 :src1-n 1 :src2-ext 1 :src2-bank 2
                               :src2-n 10 :dest-n 1)
                (usse-assemble 'i32mad2 :is-signed 1 :neg2 1 :src0-n 0 :src1-ext 1 :src1-bank 2 :src1-n 1 :src2-ext 1
                               :src2-bank 2 :src2-n 1 :dest-n 0)
                (usse-assemble 'vtst :alu-sel 1 :alu-op 12 :src1-n 0 :src2-ext 1 :src2-bank 2 :src2-n 0 :sign-test 2
                               :pdst-n 0)
                (usse-assemble 'br :pred 1 :br-type 1 :offset (ldb (byte 20 0) -3))))
(check "a loop of three" (list (aref (usse-temp *cpu*) 0) (aref (usse-temp *cpu*) 1) (usse-steps *cpu*)) '(0 30 14))

;; VTSTMSK: src1 < src2 of four floats, as 1.0 or 0.0
(usse-reset *cpu* 0) (pa-floats 1 5 3 7 4 4 4 4)
(run-prog (list (usse-assemble 'vtstmsk :alu-sel 0 :alu-op 14 :prec 1 :mask-type 2 :sign-test 1 :wben 1 :src1-bank 2
                               :src1-n 0 :src2-bank 2 :src2-n 2))
          :reset nil)
(check "vtstmsk <" (temps 0 4) '(1.0 0.0 1.0 0.0))

;;; ---- repeats: SMLSI's increments ----------------------------------------------------------------------

(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 0) 1 (aref (usse-temp *cpu*) 2) 2 (aref (usse-temp *cpu*) 4) 4)
(run-prog (list (usse-assemble 'smlsi :src1-inc 2 :dest-inc 2)
                (usse-assemble 'vbw-or :repeat-count 2 :src1-n 0 :dest-n 10 :src2-ext 1 :src2-bank 2 :src2-n 1))
          :reset nil)
(check "smlsi: three ORs two registers apart" (loop for i from 10 to 14 collect (aref (usse-temp *cpu*) i)) '(1 0 3 0 5))
(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 1) 8 (aref (usse-temp *cpu*) 2) 16)
(run-prog (list (usse-assemble 'smbo :src1-offset 1)
                (usse-assemble 'vbw-or :repeat-count 1 :src1-n 0 :dest-n 20 :src2-ext 1 :src2-bank 2 :src2-n 1))
          :reset nil)
(check "smbo: src1 from one on" (list (aref (usse-temp *cpu*) 20) (aref (usse-temp *cpu*) 21)) '(9 17))

;;; ---- memory, KILL, DEPTHF -----------------------------------------------------------------------------

(dotimes (i 3) (mem-write 32 (+ #x20000 (* 4 i)) (* 11 (+ i 1)) :le))
(usse-reset *cpu* 0)
(setf (aref (usse-temp *cpu*) 0) (- #x20000 4) (aref (usse-temp *cpu*) 12) #xCAFE)
(run-prog (list (usse-assemble 'vldst :op 1 :mask-count 2 :src0-n 0 :src1-ext 1 :src1-bank 2 :src2-ext 1 :src2-bank 2
                               :dest-n 8))
          :reset nil)
(check "vldst: three words" (loop for i from 8 to 10 collect (aref (usse-temp *cpu*) i)) '(11 22 33))
(run-prog (list (usse-assemble 'vldst :op 2 :src0-n 0 :src1-ext 1 :src1-bank 2 :src2-n 12)) :reset nil)
(check "vldst store" (mem-read 32 #x20000 :le) #xCAFE)

;; KILL's guard is the short predicate's opposite (ScarletNX predicate()): field 3 is P0, 1 is !P0
(check "kill under a false guard" (progn (run-prog (list (usse-assemble 'kill :pred 3)) :fragment 1) (usse-killed *cpu*)) 0)
(check "kill" (progn (run-prog (list (usse-assemble 'kill)) :fragment 1) (usse-killed *cpu*)) 1)
(check "kill in a vertex program" (run-prog (list (usse-assemble 'kill))) +exc-unsupported+)
(usse-reset *cpu* 1) (pa-floats 0.75)
(run-prog (list (usse-assemble 'depthf :src0-bank 1)) :reset nil)
(check "depthf" (list (usse-depth-written *cpu*) (bits-f32 (usse-depth *cpu*))) '(1 0.75))

;;; ---- texture reads through the hooks ------------------------------------------------------------------

;; the harness's texture: (2x, 2y, the unit, the level kind) at a 2D read, (x y z, the dim code) at a cube's
(defun usse-sample (cpu unit dim coords lod-kind lod dx dy)
  (declare (ignore cpu lod dx dy))
  (if (= dim (gfx-code shade-dim dim-cube))
      (vec4-bits (lane 32 coords 0) (lane 32 coords 1) (lane 32 coords 2) (f dim))
      (vec4-bits (fmul :f32 :rne (lane 32 coords 0) (f 2)) (fmul :f32 :rne (lane 32 coords 1) (f 2)) (f unit) (f lod-kind))))
(defun usse-query (cpu unit coords) (declare (ignore cpu unit coords)) (vec4 0.5 0.25 1.0 3.0))

(defun smp (&rest fields) (apply #'usse-assemble 'smp (append fields '(:src0-bank 1 :src1-bank 3 :src1-n 2 :fconv 3))))
(usse-reset *cpu* 1) (pa-floats 0.25 0.5 0.125) (setf (aref (usse-dependent *cpu*) 4) 3)
(run-prog (list (smp :dim 1)) :reset nil)
(check "smp 2D, implicit, unit 2" (temps 0 4) '(0.5 1.0 2.0 0.0))
(run-prog (list (smp :dim 2)) :reset nil)
(check "smp cube" (temps 0 4) (list 0.25 0.5 0.125 (float (gfx-code shade-dim dim-cube))))
(run-prog (list (smp :dim 1 :lod-mode 2)) :reset nil)
(check "smp 2D, explicit level" (temps 0 4) (list 0.5 1.0 2.0 (float (gfx-code shade-lod explicit))))
(run-prog (list (smp :dim 1 :sb-mode 2)) :reset nil)
(check "smp query: u v fraction as bytes, the level" (aref (usse-temp *cpu*) 0) #x03FF4080)
(usse-reset *cpu* 1)
(run-prog (list (smp :dim 1)) :reset nil)
(check "smp of no dependent sampler" (usse-exc *cpu*) +exc-unsupported+)

;;; ---- what no source describes --------------------------------------------------------------------

(check "i8mad" (run-prog (list (usse-assemble 'i8mad))) +exc-unsupported+)
(check "an unused opcode" (run-prog (list (ash #b10110 59))) +exc-illegal+)

(format t "~D checks~%PASS~%" *checks*)
