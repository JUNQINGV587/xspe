;;;; host.lisp - the a6xx as a graphics host (src/isa/adreno/host.lisp): a command stream run, plans found and run back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. A command stream written with the packet headers (pm4.lisp) and the registers' values
;;;;    (ADRENO-REG-VALUE): cull, depth, stencil and scissor 0 set, colour target 0's format (BGRA8),
;;;;    attribute 3 (two 16-bit floats at 8 in binding 2, instanced, a divisor of 3), attribute 4 naming
;;;;    binding 20 (past the 16 the state has: counted), a triangle-list draw of 3 indices, a packet this
;;;;    description does not run, then a header with its parity wrong. The reference command processor
;;;;    leaves the abstract state the writes describe, and stops at the bad header.
;;;; 2. Isel's search, the other way (src/isel/adreno.lisp): for states a recompiled guest would want, the
;;;;    values of every register of the state group, found together by SAT, the same values
;;;;    ADRENO-REG-VALUE writes by hand, run back through the command processor to that state. The
;;;;    scissor's corner and extent are two registers one search solves; a state no values give is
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
    (format t "colour target 0 format ~X; attribute 3: binding ~D offset ~D format ~X; binding 2: rate ~D divisor ~D~%"
            (gs color-target 0 format) (gs vertex-attribute 3 binding) (gs vertex-attribute 3 offset)
            (gs vertex-attribute 3 format) (gs vertex-binding 2 input-rate) (gs vertex-binding 2 divisor))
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
                     (adreno-pkt4 (adreno-reg "RB_MRT" 0 "BUF_INFO") 1)
                     (adreno-reg-value ("RB_MRT" "BUF_INFO") :color_format "FMT6_8_8_8_8_UNORM" :color_swap "WXYZ")
                     (adreno-pkt4 (adreno-reg "VFD_FETCH_INSTR" 3 "INSTR") 4)
                     (adreno-reg-value ("VFD_FETCH_INSTR" "INSTR") :idx 2 :offset 8 :instanced 1
                                       :format "FMT6_16_16_FLOAT" :swap "WZYX" :float 1)
                     3
                     (adreno-reg-value ("VFD_FETCH_INSTR" "INSTR") :idx 20 :instanced 1 :format "FMT6_8_UNORM" :float 1)
                     1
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

;; the group search (src/isel/adreno.lisp): every register of a group solved at once, then run back
;; through the command processor; the search checks its own answer through A6XX-APPLY too
(defun solve (group targets)
  (let* ((all (isel::a6xx-solve-group group targets))
         ;; the registers that write a named place, and those whose value chooses the element they write
         ;; that hold a value (the group's others are free, and left at 0 here)
         (values (remove-if-not (lambda (v)
                                  (let ((places (mapcar #'first (fourth (find (second v) (a6xx-sems) :key #'first)))))
                                    (some (lambda (tg)
                                            (or (member (car tg) places :test #'isel::a6xx-place-equal)
                                                (and (/= (third v) 0)
                                                     (some (lambda (p) (and (a6xx-dynamic-place-p p)
                                                                            (eq (first p) (first (car tg)))
                                                                            (eq (third p) (car (last (car tg))))))
                                                           places))))
                                          targets)))
                                all))
         (code (apply #'stream (loop for (name off v width) in values
                                     append (if (= width 64)
                                                (list (adreno-pkt4 off 2) (ldb (byte 32 0) v) (ldb (byte 32 32) v))
                                                (list (adreno-pkt4 off 1) v)))))
         (m (make-a6xx)))
    (a6xx-cp-run m code (length code))
    (format t "~(~A~) for ~{~S~^, ~}:~{ ~{~A = ~8,'0X~}~}; run back: ~:[differs~;the same state~]~%" group targets
            (mapcar (lambda (v) (list (first v) (third v))) values)
            (every (lambda (tg) (eql (a6xx-state-value (a6xx-gfx m) (car tg)) (cdr tg))) targets))
    values))

(solve 'raster (list (cons '(raster cull-mode) (gfx-code cull-mode back))
                     (cons '(raster front-face) (gfx-code front-face clockwise))))
(format t "  by hand: GRAS_SU_CNTL = ~8,'0X~%" (adreno-reg-value "GRAS_SU_CNTL" :cull_back 1 :front_cw 1))
(solve 'depth (list (cons '(depth test) 1) (cons '(depth write) 0) (cons '(depth compare) (gfx-code compare-op greater))))
(format t "  by hand: RB_DEPTH_CNTL = ~8,'0X~%" (adreno-reg-value "RB_DEPTH_CNTL" :z_test_enable 1 :zfunc "FUNC_GREATER"))
;; the scissor's extent reads its corner: TL and BR are found together
(solve 'scissor (list (cons '(scissor 0 x) 16) (cons '(scissor 0 y) 8) (cons '(scissor 0 width) 240)
                      (cons '(scissor 0 height) 120)))
(format t "  by hand: TL = ~8,'0X, BR = ~8,'0X~%" (adreno-reg-value ("GRAS_SC_SCREEN_SCISSOR" "TL") :x 16 :y 8)
        (adreno-reg-value ("GRAS_SC_SCREEN_SCISSOR" "BR") :x 255 :y 127))
;; a back face of its own: STENCIL_ENABLE_BF found, as no other value gives different faces
(solve 'stencil-face (list (cons '(stencil-face 0 compare) (gfx-code compare-op always))
                           (cons '(stencil-face 1 compare) (gfx-code compare-op never))
                           (cons '(stencil-face 0 pass-op) (gfx-code stencil-op replace))
                           (cons '(stencil-face 1 pass-op) (gfx-code stencil-op invert))))

;; colour target 1 blending "src alpha, one minus src alpha", alpha "one, zero", red and alpha written
(solve 'blend (list (cons '(blend 1 enable) 1)
                    (cons '(blend 1 src-color) (gfx-code blend-factor src-alpha))
                    (cons '(blend 1 dst-color) (gfx-code blend-factor one-minus-src-alpha))
                    (cons '(blend 1 color-op) (gfx-code blend-op add))
                    (cons '(blend 1 src-alpha) (gfx-code blend-factor one))
                    (cons '(blend 1 dst-alpha) (gfx-code blend-factor zero))
                    (cons '(blend 1 alpha-op) (gfx-code blend-op reverse-subtract))
                    (cons '(blend 1 write-mask) 9)))
;; colour target 0 at 1000:2000, 4096 bytes a row, tiled (TILE6_3)
(solve 'attachment (list (cons '(attachment 0 address) #x100002000) (cons '(attachment 0 pitch) 4096)
                         (cons '(attachment 0 tile-mode) 3)))
;; buffer 2 at 2:00000040, 3 KiB, 24 bytes a vertex; attribute 5 from it at 12
(solve 'vertex-buffer (list (cons '(vertex-buffer 2 address) #x200000040) (cons '(vertex-buffer 2 size) 3072)))
(solve 'vertex-binding (list (cons '(vertex-binding 2 stride) 24)))
(solve 'vertex-attribute (list (cons '(vertex-attribute 5 binding) 2) (cons '(vertex-attribute 5 offset) 12)))

;; colour target 2 as RGB10A2 under BGRA's swap, the code format.lisp gives it
(solve 'color-target (list (cons '(color-target 2 format)
                                 (+ #x1A000 (* 256 (adreno-enum-value-of "a3xx_color_swap" "WXYZ"))
                                    (adreno-enum-value-of "a6xx_format" "FMT6_10_10_10_2_UNORM")))))
;; attribute 5 as four bytes read as floats (USCALED: 8_8_8_8_UINT with FLOAT set)
(solve 'vertex-attribute (list (cons '(vertex-attribute 5 format)
                                     (+ #x1A400 (adreno-enum-value-of "a6xx_format" "FMT6_8_8_8_8_UINT")))))
;; binding 2 instanced, a divisor of 3: an attribute must name it with INSTANCED set, and each that does
;; carries the rate; its STEP_RATE the divisor. Binding 4 per vertex (a fresh state's rate): no writer needed
(solve 'vertex-binding (list (cons '(vertex-binding 2 input-rate) (gfx-code input-rate instance))
                             (cons '(vertex-binding 2 divisor) 3)
                             (cons '(vertex-binding 4 input-rate) (gfx-code input-rate vertex))))
