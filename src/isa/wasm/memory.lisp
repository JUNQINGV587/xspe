;;;; memory.lisp - little-endian accesses, bulk memory and atomic effects [WASM3] [WASMTH].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.wasm)

(defun wasm-bulk (cpu dst src count kind)
  (declare (type wasm cpu) (type u32 dst src count) (type u8 kind))
  (with-isa (wasm)
    (let ((end (ash (wasm-pages cpu) 16)))
      (if (or (> (+ dst count) end)
              (and (= kind 1) (> (+ src count) end))
              (and (= kind 2) (> (+ src count) (wasm-data-size cpu))))
          (raise :bound)
          (dotimes (i count)
            (let ((j (if (and (= kind 1) (> dst src)) (- count 1 i) i)) (base (wasm-mem-base cpu)))
              (set-mem 8 (wrap 32 (+ base dst j))
                       (case kind
                         (0 (wrap 8 src))
                         (1 (mem 8 (wrap 32 (+ base src j))))
                         (t (mem 8 (wrap 32 (+ (wasm-data-base cpu) src j))))))))))))

(defun wasm-grow (cpu delta)
  (declare (type wasm cpu) (type u32 delta))
  (with-isa (wasm)
    (let* ((old (wasm-pages cpu)) (new (+ old delta)))
      (if (or (> new (wasm-limit cpu)) (> new 65536)) #xffffffff
          (progn
            (dotimes (i (ash delta 16)) (set-mem 8 (wrap 32 (+ (wasm-mem-base cpu) (ash old 16) i)) 0))
            (setf (wasm-pages cpu) (wrap 32 new))
            old)))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; The current instance has a single memory, at MEM-BASE in guest memory.
  ;; Check the full sum before truncating the address. Only atomics require
  ;; natural alignment (MEM-BASE is 64 KiB aligned).
  (defun wasm-access (bits atomic vars writep expr)
    (let ((size (floor bits 8)))
      `(effect ,vars ,@(when writep '(:void))
         (let* ((address (+ (wrap 32 a) (wrap 64 (reg imm)))) (p (wrap 32 (+ (wasm-mem-base cpu) address))))
           (cond ((/= (reg idx) 0) (trap-value :instance))
                 ((> (+ address ,size) (ash (wasm-pages cpu) 16)) (trap-value :bound))
                 ,@(when atomic `(((/= (logand p ,(1- size)) 0) (trap-value :alignment))))
                 (t ,expr))))))

  (defun wasm-atomic (key)
    (when (eq (third key) :fence)
      (return-from wasm-atomic '(setf (wasm-epoch cpu) (wrap 32 (1+ (wasm-epoch cpu))))))
    (let* ((op (fourth key)) (name (symbol-name op)) (start (position-if #'digit-char-p name))
           (w (cond (start (parse-integer name :start start :junk-allowed t))
                    ((eq op :notify) 32) (t (wasm-width (second key)))))
           (rmw (fifth key)) (cmp (member rmw '(:cmpxchg :cmpxchg_u)))
           (read `(mem ,w p)))
      (cond
        (rmw
         (wasm-access w t (if cmp '(a b c) '(a b)) nil
           `(let ((old ,read) (v (wrap ,w b)))
              ,(if cmp
                   `(when (= old v) (set-mem ,w p (wrap ,w c)))
                   `(set-mem ,w p (wrap ,w ,(ecase rmw
                                            ((:add :add_u) '(+ old v)) ((:sub :sub_u) '(- old v))
                                            ((:and :and_u) '(logand old v)) ((:or :or_u) '(logior old v))
                                            ((:xor :xor_u) '(logxor old v)) ((:xchg :xchg_u) 'v)))))
              old)))
        ((eq op :notify) (wasm-access w t '(a b) nil 0))
        ((member op '(:wait32 :wait64))
         (wasm-access w t '(a b c) nil
           `(cond ((/= ,read (wrap ,w b)) 1) ((= c 0) 2) (t (trap-value :wait)))))
        ((eql 0 (search "STORE" name)) (wasm-access w t '(a b) t `(set-mem ,w p (wrap ,w b))))
        ((eql 0 (search "LOAD" name)) (wasm-access w t '(a) nil read))
        (t (error "unknown atomic ~S" key)))))

  (defun wasm-memory (key)
    (let* ((op (first key)) (ty (second key)) (mode (third key))
           (width (wasm-width ty))
           (w (cond ((null mode) width) ((eq mode :shape) 64)
                    (t (parse-integer (symbol-name (if (member mode '(:splat :zero)) (fourth key) mode))))))
           (read (if (= w 128) '(logior (mem 64 p) (ash (mem 64 (+ p 8)) 64)) `(mem ,w p))))
      (ecase op
        ((:store :vstore :vstore_lane)
         (wasm-access w nil '(a b) t
           (cond ((= w 128) '(progn (set-mem 64 p (wrap 64 b)) (set-mem 64 (+ p 8) (wrap 64 (ash b -64)))))
                 ((eq op :vstore_lane) `(set-mem ,w p (lane-le ,w b (reg lane-id))))
                 (t `(set-mem ,w p (wrap ,w b))))))
        (:vload_lane (wasm-access w nil '(a b) nil `(set-lane-le ,w b (reg lane-id) ,read)))
        ((:load :vload)
         (wasm-access w nil '(a) nil
           (cond ((eq mode :splat) `(let ((v ,read)) (vlanes-le ,w ,(floor 128 w) (i) v)))
                 ((eq mode :shape)
                  (let ((sw (parse-integer (symbol-name (fourth key)))))
                    `(let ((v ,read))
                       (vlanes-le ,(* 2 sw) ,(floor 64 sw) (i)
                         ,(if (member :s key) `(sext ,sw (lane-le ,sw v i)) `(lane-le ,sw v i))))))
                 ((member :s key) `(wrap ,width (sext ,w ,read)))
                 (t read))))))))
