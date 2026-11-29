;; SPU branches, calls, loops, stores, halts, stop and the decoder
;; sum 1..10 in a loop; a call through brsl / bi; stores and loads

(in-package :lps3.spu)

(let ((cpu (run-spu
            '((il 3 10) (il 4 0)
              loop (a 4 4 3) (ai 3 3 -1) (brnz 3 loop)
              (brsl 0 double)                 ; r4 = 2 * r4
              (ila 5 table) (stqd 4 16 5)     ; table+16 = r4
              (lqa 6 table)                   ; table: the quad below
              (lqd 7 16 5)
              (il 8 0) (brz 8 skip) (il 9 99)
              skip (ilh 10 #x0100) (brhz 10 bad) (brhnz 10 good)
              bad (stop 1)
              good (ila 11 tail) (bi 11)
              double (a 4 4 4) (bi 0)
              tail (stop #x3FF)
              (:align 16)
              table (:quad #x0123456789ABCDEFFEDCBA9876543210)))))
  (show-regs cpu 0 3 4 6 7 9 10))
;; halts and an invalid instruction
(run-spu '((il 1 5) (heqi 1 5) (stop 1)))
(run-spu '((il 1 5) (hgti 1 5) (stop 2)))
(run-spu '((:word 0) (stop 3)))                      ; word 0 is stop 0
(run-spu '((:word #x00800000) (stop 4)))             ; not an instruction
;; stopd and the decoder
(run-spu '((stopd 0 0 0)))
(dolist (p '((il 3 10) (ai 3 3 -1) (shufb 5 6 7 8) (lqd 1 32 2) (brnz 3 0) (stop #x2000)
             (cflts 3 4 0) (rdch 3 29) (wrch 28 3)))
  (let ((w (car (spu-assemble (list p)))))
    (format t "~A ~8,'0X ~A~%" (car p) w (spu-decode w))))
