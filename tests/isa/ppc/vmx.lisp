;; PPU VMX: integer lanes, saturation, permutes, floats, loads/stores

(in-package :lps3.ppu)

(defun vinit (cpu)
  (setf (vr 1) (vlanes 8 (i) i)                                    ; 00 01 .. 0F
        (vr 2) (vlanes 8 (i) (+ #xF0 i))                           ; F0 F1 .. FF
        (vr 3) #x3F800000C020000000000001FF800001                  ; 1.0 -2.5 denorm -sNaN
        (vr 4) #x400000003F000000404000003F800000                  ; 2.0 0.5 3.0 1.0
        (vr 5) #x7FFF8000000100027FFFFFFF80000000                  ; halfwords/words at the limits
        (vr 6) (vsplat 32 #x7F800000)                              ; +inf
        (vr 7) #x40200000C02000003F400000BE800000))                ; 2.5 -2.5 0.75 -0.25

(defun show-vrs (cpu &rest regs)
  (dolist (r regs) (format t " v~D=~32,'0X~%" r (vr r))))

(format t "integer lanes~%")
(let ((cpu (run-prog '((vaddubm 10 1 2) (vaddubs 11 1 2) (mfvscr 12) (vsububs 13 1 2)
                       (vaddsbs 14 2 2) (vadduwm 15 5 5) (vaddcuw 16 5 5) (vsubcuw 17 1 2)
                       (vaddshs 18 5 5) (vaddsws 19 5 5)
                       (vmaxsb 20 1 2) (vmaxub 21 1 2) (vminsh 22 1 2) (vavgub 23 1 2) (vavgsb 24 1 2)
                       (vrlw 25 2 1) (vslb 26 2 1) (vsrab 27 2 1) (vsrw 28 2 1)
                       (vand 29 1 2) (vnor 30 1 2) (vandc 31 2 1))
                     #'vinit)))
  (show-vrs cpu 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31))

(format t "compare, permute, merge, splat, shifts~%")
(let ((cpu (run-prog '((vcmpequb. 10 1 1) (mfcr 3) (vcmpgtsb. 11 1 2) (mfcr 4) (vcmpgtub. 12 1 2) (mfcr 5)
                       (vperm 13 1 2 2) (vsel 14 1 2 5)
                       (vmrghb 15 1 2) (vmrglh 16 1 2) (vmrghw 17 1 2)
                       (vspltb 18 1 3) (vsplth 19 2 7) (vspltisb 20 -3) (vspltish 21 15) (vspltisw 22 -16)
                       (vsldoi 23 1 2 5) (vspltisb 24 3) (vsl 25 2 24) (vsr 26 2 24)
                       (vspltisb 27 8) (vslo 28 1 27) (vsro 29 1 27))
                     #'vinit)))
  (show-gprs cpu 3 4 5)
  (show-vrs cpu 10 11 12 13 14 15 16 17 18 19 20 21 22 23 25 26 28 29))

(format t "pack, unpack, multiply, sums~%")
(let ((cpu (run-prog '((vpkuhum 10 1 2) (vpkshss 11 5 2) (vpkswus 12 5 5) (vpkuhus 13 2 1)
                       (vupkhsb 14 2) (vupklsh 15 5) (vpkpx 16 2 1) (vupkhpx 17 5)
                       (vmuleub 18 1 2) (vmulosb 19 1 2) (vmulesh 20 5 5) (vmulouh 21 2 2)
                       (vmsumubm 22 1 2 4) (vmsumshs 23 5 5 5) (vmhaddshs 24 5 5 1) (vmladduhm 25 1 2 4)
                       (vsum4ubs 26 2 5) (vsum4shs 27 5 5) (vsum2sws 28 5 5) (vsumsws 29 1 5)
                       (mfvscr 30))
                     #'vinit)))
  (show-vrs cpu 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30))

(format t "float lanes, NJ = 0 then NJ = 1~%")
(let ((cpu (run-prog '((vaddfp 10 3 4) (vsubfp 11 4 3) (vmaddfp 12 3 4 4) (vnmsubfp 13 4 4 3)
                       (vmaxfp 14 3 4) (vminfp 15 3 4) (vaddfp 16 6 6) (vsubfp 17 6 6)
                       (vrefp 18 4) (vrsqrtefp 19 4) (vrfin 20 7) (vrfiz 21 7) (vrfip 22 7) (vrfim 23 7)
                       (vcfsx 24 5 1) (vcfux 25 1 4) (vctsxs 26 3 31) (vctuxs 27 4 1) (mfvscr 28)
                       (vcmpeqfp. 29 4 4) (mfcr 3) (vcmpgtfp 30 3 4) (vcmpbfp. 31 4 4) (mfcr 4)
                       (vspltisw 9 1) (mtvscr 9) (mfvscr 7))
                     #'vinit)))
  (show-gprs cpu 3 4)
  (show-vrs cpu 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 7))

(format t "NJ = 1 flushes denormals~%")
(let ((cpu (run-prog '((vaddfp 10 3 4) (vmaddfp 11 3 7 7) (vaddfp 12 3 3))
                     (lambda (cpu) (vinit cpu)
                       (setf (ppu-vscr cpu) #x10000 (vr 7) (vsplat 32 #x00400000))))))
  (show-vrs cpu 10 11 12))

(format t "vector loads and stores~%")
(let ((cpu (run-prog '((lis 9 2) (li 10 3) (stvx 1 0 9) (li 11 16) (stvx 2 9 11)
                       (lvx 12 9 10)                     ; ignores the low bits
                       (lvsl 13 0 10) (lvsr 14 0 10)
                       (lvlx 15 9 10) (lvrx 16 9 10) (lvebx 17 9 10) (lvewx 18 9 10)
                       (li 12 #x25) (stvlx 1 9 12) (li 13 #x45) (stvrx 2 9 13)
                       (stvebx 2 9 10) (li 14 #x38) (stvewx 2 9 14)
                       (lvx 19 9 11)                     ; 0x20010
                       (li 15 #x20) (lvx 20 9 15) (li 15 #x40) (lvx 21 9 15) (lvx 22 0 9))
                     #'vinit)))
  (show-vrs cpu 12 13 14 15 16 17 18 20 21 22)
  (format t " ~8,'0X~%" (mem-read 32 #x20038)))
