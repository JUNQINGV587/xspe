;;;; vp.lisp - the RSX vertex program: encodings, decoders, listings, the interpreter (rsx_vp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.rsx)

(defvar *seed* 12345)
(defun rnd (bits)
  "a deterministic pseudo-random integer of BITS bits"
  (let ((r 0))
    (loop for i below (ceiling bits 31)
          do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 31) *seed*)))
    (ldb (byte bits 0) r)))

(defun check (what ok)
  (unless ok (error "FAILED: ~A" what)))

;; every operation of each slot decodes to itself, whatever its fields
(progn
  (dolist (isa '(rsx-vpv rsx-vps))
    (dolist (i (isa-insn-list isa))
      (dotimes (k 8)
        (let* ((fields (loop for (f nil w) in (insn-fields i)
                             append (list (intern (symbol-name f) :keyword) (rnd w))))
               (word (apply #'isa-encode isa (insn-name i) fields)))
          (check (list isa (insn-name i))
                 (= (if (eq isa 'rsx-vpv) (vp-decode-vec word) (vp-decode-sca word)) (insn-index i)))))))
  (format t "decoders: ~D vector and ~D scalar operations decode to themselves~%"
          (length (isa-insn-list 'rsx-vpv)) (length (isa-insn-list 'rsx-vps))))

;; known encodings: the assembler's words, the listing
(dolist (i (list (vp-assemble :vec 'vmul :dtmp 1 :src0 (vp-src-bits :input 0) :isrc 3
                              :src1 (vp-src-bits :const 0 :swz "wzyx") :csrc 10)
                 (vp-assemble :vec 'vmad :vres t :dst 0 :src0 (vp-src-bits :temp 1) :src1 (vp-src-bits :const 0)
                              :csrc 11 :src2 (vp-src-bits :temp 1 :neg t) :sca 'srcp :stmp 2 :smask "x" :end t)
                 (vp-assemble :vec 'vdp4 :vres t :dst 7 :vmask "xy" :src0 (vp-src-bits :input 0) :isrc 8
                              :src1 (vp-src-bits :const 0) :csrc 4 :icst t :ars 1 :aswz 2 :abs0 t)
                 (vp-assemble :sca 'sbri :target 300 :cct t :cond 6 :ccs 1 :csw "x")))
  (format t "~32,'0X ~A~%" i (vp-disassemble i)))

;; GTA SA's vertex programs
(dolist (p *gta-vps*)
  (destructuring-bind (name start &rest words) p
    (format t "~A (start ~D)~%" name start)
    (loop for w on words by #'cddddr
          for k from 0 by 4
          do (let ((insn (logior (ash (first w) 96) (ash (second w) 64) (ash (third w) 32) (fourth w))))
               (format t "  ~A~%" (vp-disassemble insn))))))

;; the interpreter: GTA's first program (o[0] = c[0..3] transform of v[0], o[3]/o[7] copies)
(defun load-program (words start)
  (let ((prog (make-array 2176 :element-type '(unsigned-byte 32) :initial-element 0)))
    (loop for w in words for i from (* 4 start) do (setf (aref prog i) w))
    prog))

(defun show (sh label bank n)
  (dotimes (r n)
    (let ((v (ecase bank (:out (shade-out sh r)) (:temp (shade-temp sh r)))))
      (unless (or (= v 0) (= v (vec4 0.0 0.0 0.0 1.0)))
        (format t "  ~A~D ~{~A~^ ~}~%" label r (loop for k below 4 collect (vec4-float v k)))))))

(dolist (p *gta-vps*)
  (destructuring-bind (name start &rest words) p
    (let ((sh (make-shade)) (prog (load-program words start)))
      (shade-reset sh)
      (dotimes (i 16) (shade-set-in sh i (vec4 (+ 1.0 i) (* 0.5 i) -2.0 1.0)))
      (dotimes (c 468)
        (shade-set-const sh c (vec4 (/ (float (mod c 7) 1.0) 4.0) (- 1.0 (/ (float (mod c 5) 1.0) 2.0)) 0.25
                                    (if (= (mod c 4) 3) 1.0 0.0))))
      (format t "~A: ~D instructions~%" name (vp-run sh prog start 1000))
      (show sh "o" :out 16))))

;; branches and calls: a loop counting down through a condition register, a subroutine
(let* ((prog (load-program
              (loop for i in (list
                              ;; 0: R0 = c[0] (3 0 0 0); CAL 5
                              (vp-assemble :vec 'vmov :dtmp 0 :src0 (vp-src-bits :const 0) :csrc 0 :sca 'scal :target 5)
                              ;; 1: R0 = R0 - c[1], CC0 = R0 too; 2: BRI 1 while CC0.x > 0
                              (vp-assemble :vec 'vadd :dtmp 0 :src0 (vp-src-bits :temp 0)
                                           :src2 (vp-src-bits :const 0 :neg t) :csrc 1)
                              (vp-assemble :vec 'vmov :src0 (vp-src-bits :temp 0) :sca 'sbri :target 1
                                           :cond 4 :csw "x")
                              ;; 3: o[0] = R0 + R1; end
                              (vp-assemble :vec 'vadd :vres t :dst 0 :src0 (vp-src-bits :temp 0)
                                           :src2 (vp-src-bits :temp 1) :end t)
                              (vp-assemble :end t)
                              ;; 5: R1 = 10; RET
                              (vp-assemble :vec 'vmov :dtmp 1 :src0 (vp-src-bits :const 0) :csrc 2 :sca 'sret))
                    append (loop for k below 4 collect (ldb (byte 32 (* 32 (- 3 k))) i)))
              0))
       (sh (make-shade)))
  (shade-reset sh)
  (shade-set-const sh 0 (vec4 3.0 0.0 0.0 0.0))
  (shade-set-const sh 1 (vec4 1.0 1.0 1.0 1.0))
  (shade-set-const sh 2 (vec4 10.0 10.0 10.0 10.0))
  (format t "branches: ~D instructions~%" (vp-run sh prog 0 1000))
  (show sh "o" :out 1))
