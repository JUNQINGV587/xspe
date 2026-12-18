;;;; state.lisp - WebAssembly value stack and instance storage [WASM3] [WASMTH].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.wasm)

;; The normalised instruction word is the leading byte and the decoded u32
;; suffix. The binary grammar, including the immediates, is in binary.lisp.
(defisa wasm :width 40 :endian :little :state wasm :doc "WebAssembly Core 3.0 with threads")

(defstruct wasm
  (pc 0 :type u32) (npc 0 :type u32) (exc 0 :type u8)
  (sp 0 :type u32)
  (stack (make-array 1024 :element-type 'v128 :initial-element 0) :type (simple-array v128 (1024)))
  (locals (make-array 256 :element-type 'v128 :initial-element 0) :type (simple-array v128 (256)))
  (globals (make-array 256 :element-type 'v128 :initial-element 0) :type (simple-array v128 (256)))
  ;; Immediate fields: constant, index or offset, second index or memory, lane.
  (imm 0 :type v128) (index 0 :type u32) (lane 0 :type u8)
  ;; the linear memory: its first byte in guest memory (64 KiB aligned), its pages and the most it may grow to
  (mem-base 0 :type u32) (pages 1 :type u32) (limit 1 :type u32)
  (epoch 0 :type u32)
  (data-base 0 :type u32) (data-size 0 :type u32)
  (elems (make-array 1024 :element-type 'u32 :initial-element 0) :type (simple-array u32 (1024)))
  (elem-size 0 :type u32)
  (table (make-array 1024 :element-type 'u32 :initial-element 0) :type (simple-array u32 (1024)))
  (size 0 :type u32)
  ;; A non-null heap reference is the index of its two-word header.
  (heap (make-array 8192 :element-type 'v128 :initial-element 0) :type (simple-array v128 (8192)))
  (free 1 :type u32)
  (fields (make-array 256 :element-type 'u32 :initial-element 0) :type (simple-array u32 (256)))
  (packed (make-array 256 :element-type 'u8 :initial-element 0) :type (simple-array u8 (256)))
  (target 0 :type u32) (taken 0 :type u8))

(defregs wasm
  (slot :count 1024 :width 128 :role :gpr :slot wasm-stack)
  (local :count 256 :width 128 :slot wasm-locals)
  (global :count 256 :width 128 :slot wasm-globals)
  (sp :width 32 :slot wasm-sp)
  (imm :width 128 :slot wasm-imm)
  (idx :width 32 :slot wasm-index)
  (lane-id :width 8 :slot wasm-lane))
(defmem wasm :addr-width 32 :order :le)
(defcontrol wasm :pc (wasm-pc cpu) :npc (wasm-npc cpu) :addr-width 32 :insn-bytes :variable :rel-base :pc)
(defexceptions wasm :place (wasm-exc cpu)
  :kinds ((:illegal 1) (:unreachable 2) (:divide-error 3) (:overflow 4) (:invalid-conversion 5)
          (:bound 6) (:alignment 7) (:stack 8) (:null 9) (:cast 10) (:heap 11)
          (:call 12) (:tail-call 13) (:throw 14) (:wait 15) (:instance 16) (:return 17)))

;; A fixed stack effect reads the deepest argument first. All guards run
;; before the stack is changed. A raising helper leaves the operands intact.
(defmacro effect ((&rest vars) &body body)
  (let* ((n (length vars)) (pushp (not (eq (car body) :void)))
         (value (if pushp body (cdr body))))
    `(if (or (< (reg sp) ,n) (> (reg sp) ,(if (and pushp (= n 0)) 1023 1024)))
         (raise :stack)
         (let* ((base (wrap 32 (- (reg sp) ,n)))
                ,@(loop for v in vars for i from 0 collect `(,v (reg slot (+ base ,i)))))
           ,(if pushp
                `(let ((result (progn ,@value)))
                   (when (= (wasm-exc cpu) 0)
                     (set-reg slot base (wrap 128 result))
                     (set-reg sp (wrap 32 (1+ base)))))
                `(progn ,@value (when (= (wasm-exc cpu) 0) (set-reg sp base))))))))

(defmacro trap-value (kind)
  `(progn (raise ,kind) 0))
