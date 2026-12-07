;;;; stack.lisp - AVM2 stack, constants, locals and debug operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(defavm2 nop nil)
(defavm2 label nil)
(defavm2 bkpt (raise :refused :address #x01))
(defavm2 debug nil)
(defavm2 debugline nil)
(defavm2 debugfile nil)
(defavm2 bkptline nil)
(defavm2 timestamp (raise :native :address #xF3))

(defavm2 pushnull (push-tv +t-null+ 0))
(defavm2 pushundefined (push-tv +t-undef+ 0))
(defavm2 pushtrue (push-tv +t-bool+ 1))
(defavm2 pushfalse (push-tv +t-bool+ 0))
(defavm2 pushnan (push-tv +t-num+ #x7FF8000000000000))
(defavm2 pushbyte (push-tv +t-int+ (wrap 32 (op-s8))))
(defavm2 pushshort (push-tv +t-int+ (wrap 32 (sext 30 (op-u30)))))

(defavm2 pushint
  (let ((idx (op-u30)))
    (if (and (/= (avm2-abc cpu) 0) (< idx (abc-word abc-ix-nint)))
        (push-tv +t-int+ (mem-read 32 (+ (abc-word abc-ix-ints) (* 4 idx))))
        (push-tv +t-int+ 0))))

(defavm2 pushuint
  (let ((idx (op-u30)))
    (if (and (/= (avm2-abc cpu) 0) (< idx (abc-word abc-ix-nuint)))
        (push-tv +t-uint+ (mem-read 32 (+ (abc-word abc-ix-uints) (* 4 idx))))
        (push-tv +t-uint+ 0))))

(defavm2 pushdouble
  (let ((idx (op-u30)))
    (if (and (/= (avm2-abc cpu) 0) (< idx (abc-word abc-ix-ndbl)))
        (push-tv +t-num+ (mem-read 64 (+ (abc-word abc-ix-dbls) (* 8 idx))))
        (push-tv +t-num+ #x7FF8000000000000))))

(defavm2 pushstring
  (let ((idx (op-u30)))
    (if (and (/= (avm2-abc cpu) 0) (< idx (abc-word abc-ix-nstr)))
        (let* ((e (+ (abc-word abc-ix-strs) (* abc-str-size idx)))
               (ea (mem-read 32 (+ e abc-s-ea)))
               (len (mem-read 32 (+ e abc-s-len)))
               (sr (avm2-make-str cpu ea len)))
          (if (= sr 0)
              (raise :refused :address 1)
              (push-tv +t-str+ sr)))
        (push-tv +t-null+ 0))))

(defavm2 pushnamespace
  (let ((idx (op-u30)))
    (push-tv +t-ns+ idx)))

(defavm2 pop (move-sp -1))

(defavm2 dup
  (let ((tg (stack-tag -1)) (vl (stack-val -1)))
    (push-tv tg vl)))

(defavm2 swap
  (let ((t0 (stack-tag -1)) (v0 (stack-val -1))
        (t1 (stack-tag -2)) (v1 (stack-val -2)))
    (setf (stack-tag -1) t1 (stack-val -1) v1
          (stack-tag -2) t0 (stack-val -2) v0)))

(defavm2 kill
  (let ((idx (op-u30)))
    (setf (local-tag idx) +t-undef+ (local-val idx) 0)))

(defavm2 getlocal
  (let ((idx (op-u30)))
    (push-tv (local-tag idx) (local-val idx))))

(defavm2 setlocal
  (let ((idx (op-u30)))
    (setf (local-tag idx) (stack-tag -1) (local-val idx) (stack-val -1))
    (move-sp -1)))

(defavm2 getlocal_0 (push-tv (local-tag 0) (local-val 0)))
(defavm2 getlocal_1 (push-tv (local-tag 1) (local-val 1)))
(defavm2 getlocal_2 (push-tv (local-tag 2) (local-val 2)))
(defavm2 getlocal_3 (push-tv (local-tag 3) (local-val 3)))

(defavm2 setlocal_0 (setf (local-tag 0) (stack-tag -1) (local-val 0) (stack-val -1)) (move-sp -1))
(defavm2 setlocal_1 (setf (local-tag 1) (stack-tag -1) (local-val 1) (stack-val -1)) (move-sp -1))
(defavm2 setlocal_2 (setf (local-tag 2) (stack-tag -1) (local-val 2) (stack-val -1)) (move-sp -1))
(defavm2 setlocal_3 (setf (local-tag 3) (stack-tag -1) (local-val 3) (stack-val -1)) (move-sp -1))
