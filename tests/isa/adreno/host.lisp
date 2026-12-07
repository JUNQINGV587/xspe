;;;; host.lisp - the a6xx as a graphics host (src/isa/adreno/host.lisp): a command stream run, plans found and run back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. A command stream written with the packet headers (pm4.lisp) and the registers' values
;;;;    (ADRENO-REG-VALUE): cull, depth, stencil and scissor 0 set, a triangle-list draw of 3 indices, a
;;;;    packet this description does not run, then a header with its parity wrong. The reference command
;;;;    processor leaves the abstract state the writes describe, and stops at the bad header.
;;;; 2. The planner, the other way: for states a recompiled guest would want, the register value whose
;;;;    effects give them (found by search over the fields), the same value ADRENO-REG-VALUE writes by
;;;;    hand, and run back through the command processor to that state. A state no value gives is
;;;;    refused (adreno_refuse_plan).

(in-package :isa.adreno)

(defun stream (&rest words)
  (make-array (length words) :element-type '(unsigned-byte 32) :initial-contents words))

(defun show (m)
  (let ((gfx (a6xx-gfx m)))
    (format t "cull-mode ~D, front-face ~D; depth test ~D write ~D compare ~D; stencil test ~D, front compare ~D ~
               fail ~D pass ~D depth-fail ~D, back compare ~D fail ~D pass ~D depth-fail ~D; scissor 0: ~D ~D ~D x ~D; ~
               topology ~D~%"
            (gs raster cull-mode) (gs raster front-face) (gs depth test) (gs depth write) (gs depth compare)
            (gs stencil test) (gs stencil-face 0 compare) (gs stencil-face 0 fail-op) (gs stencil-face 0 pass-op)
            (gs stencil-face 0 depth-fail-op) (gs stencil-face 1 compare) (gs stencil-face 1 fail-op)
            (gs stencil-face 1 pass-op) (gs stencil-face 1 depth-fail-op) (gs scissor 0 x) (gs scissor 0 y)
            (gs scissor 0 width) (gs scissor 0 height) (gs primitive topology))
    (format t "draws ~D (last ~D indices), packets not run ~D, bad ~D, values with no name ~D~%" (a6xx-draws m)
            (a6xx-indices m) (a6xx-unknown m) (a6xx-bad m) *a6xx-unknown-values*)))

(format t "model ~(~A~): ~D registers described~%" (adreno-model) (length *a6xx-sems*))
(format t "codes: back ~D, clockwise ~D, less-or-equal ~D, greater ~D, always ~D, replace ~D, invert ~D, ~
           triangle-list ~D~%"
        (gfx-code cull-mode back) (gfx-code front-face clockwise) (gfx-code compare-op less-or-equal)
        (gfx-code compare-op greater) (gfx-code compare-op always) (gfx-code stencil-op replace)
        (gfx-code stencil-op invert) (gfx-code topology triangle-list))

(let* ((tl (adreno-reg "GRAS_SC_SCREEN_SCISSOR" 0 "TL"))
       (code (stream (adreno-pkt4 (adreno-reg "GRAS_SU_CNTL") 1)
                     (adreno-reg-value "GRAS_SU_CNTL" :cull_back 1 :front_cw 1)
                     (adreno-pkt4 (adreno-reg "RB_DEPTH_CNTL") 1)
                     (adreno-reg-value "RB_DEPTH_CNTL" :z_test_enable 1 :z_write_enable 1 :zfunc "FUNC_LEQUAL")
                     (adreno-pkt4 (adreno-reg "RB_STENCIL_CNTL") 1)
                     (adreno-reg-value "RB_STENCIL_CNTL" :stencil_enable 1 :func "FUNC_ALWAYS" :fail "STENCIL_KEEP"
                                       :zpass "STENCIL_REPLACE" :zfail "STENCIL_INVERT")
                     (adreno-pkt4 tl 2)
                     (adreno-reg-value ("GRAS_SC_SCREEN_SCISSOR" "TL") :x 16 :y 8)
                     (adreno-reg-value ("GRAS_SC_SCREEN_SCISSOR" "BR") :x 255 :y 127)
                     (adreno-pkt7 (adreno-op "CP_WAIT_FOR_IDLE") 0)
                     (adreno-pkt7 (adreno-op "CP_DRAW_INDX_OFFSET") 3)
                     (adreno-reg-value (:packet "CP_DRAW_INDX_OFFSET" "0") :prim_type "DI_PT_TRILIST")
                     1 3
                     (adreno-pkt7 (adreno-op "CP_NOP") 1) #xDEADBEEF
                     (logxor (adreno-pkt7 (adreno-op "CP_NOP") 0) #x8000)
                     (adreno-pkt7 (adreno-op "CP_NOP") 0)))
       (m (make-a6xx)))
  (format t "~D dwords~%" (length code))
  (a6xx-cp-run m code (length code))
  (show m))

(defun plan (reg targets)
  (let ((v (a6xx-plan reg targets)) (m (make-a6xx)))
    (a6xx-cp-run m (stream (adreno-pkt4 (first (find reg *a6xx-sems* :key #'second :test #'string=)) 1) v) 2)
    (format t "plan ~A for ~{~S~^, ~}: ~8,'0X; run back: ~:[differs~;the same state~]~%" reg targets v
            (every (lambda (tg) (eql (a6xx-state-value (a6xx-gfx m) (car tg)) (cdr tg))) targets))
    v))

(let ((v (plan "GRAS_SU_CNTL" (list (cons '(raster cull-mode) (gfx-code cull-mode back))
                                    (cons '(raster front-face) (gfx-code front-face clockwise))))))
  (format t "  by hand: ~8,'0X~%" (adreno-reg-value "GRAS_SU_CNTL" :cull_back 1 :front_cw 1))
  v)
(let ((v (plan "RB_DEPTH_CNTL" (list (cons '(depth test) 1) (cons '(depth write) 0)
                                     (cons '(depth compare) (gfx-code compare-op greater))))))
  (format t "  by hand: ~8,'0X~%" (adreno-reg-value "RB_DEPTH_CNTL" :z_test_enable 1 :zfunc "FUNC_GREATER"))
  v)
