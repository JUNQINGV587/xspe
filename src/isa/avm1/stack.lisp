;;;; stack.lisp - AVM1 stack, constant pool, push and register operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm1)

(defavm1 action-end
  (let ((d (avm1-depth cpu)))
    (if (> d 0)
        ;; returning past end of a function body returns undefined
        (let ((nd (- d 1)))
          (setf (avm1-depth cpu) nd
                (avm1-cend cpu) (aref (avm1-fcend cpu) nd)
                (avm1-cp cpu) (aref (avm1-fcp cpu) nd)
                (avm1-cplen cpu) (aref (avm1-fcplen cpu) nd))
          (push-tv +t-undef+ 0)
          (branch-to (aref (avm1-fpc cpu) nd)))
        (setf (avm1-halt cpu) +halt-end+))))

(defavm1 action-pop
  (move-sp -1))

(defavm1 action-push-duplicate
  (let ((t0 (stack-tag -1))
        (v0 (stack-val -1)))
    (push-tv t0 v0)))

(defavm1 action-stack-swap
  (let ((t0 (stack-tag -1)) (v0 (stack-val -1))
        (t1 (stack-tag -2)) (v1 (stack-val -2)))
    (setf (stack-tag -1) t1 (stack-val -1) v1
          (stack-tag -2) t0 (stack-val -2) v0)))

(defavm1 action-store-register
  (let ((r (mem 8 (payload-ea))))
    (setf (aref (avm1-rtags cpu) r) (stack-tag -1)
          (aref (avm1-rvals cpu) r) (stack-val -1))))

(defavm1 action-constant-pool
  (let* ((p (payload-ea))
         (cnt (mem 16 p))
         (tab (avm1-alloc cpu (wrap 32 (* 4 (if (= cnt 0) 1 cnt))))))
    (if (= tab 0)
        (raise :refused :address 1)
        (let ((cur (+ p 2))
              (end (+ p (payload-len)))
              (i 0))
          (declare (type (unsigned-byte 32) cur end i))
          (loop (when (or (>= i cnt) (>= cur end)) (return))
                (let ((slen 0))
                  (declare (type (unsigned-byte 32) slen))
                  (loop (when (or (>= (+ cur slen) end) (= (mem 8 (+ cur slen)) 0)) (return))
                        (setq slen (+ slen 1)))
                  (let ((sr (avm1-make-str cpu cur slen)))
                    (when (= sr 0) (raise :refused :address 1) (return-from avm1/action-constant-pool nil))
                    (set-mem 32 (+ tab (* 4 i)) sr))
                  (setq cur (+ cur slen 1) i (+ i 1))))
          (setf (avm1-cp cpu) tab (avm1-cplen cpu) i)))))

(defavm1 action-push
  (let* ((p (payload-ea))
         (end (+ p (payload-len))))
    (declare (type (unsigned-byte 32) p end))
    (loop (when (>= p end) (return))
          (let ((kind (mem 8 p)))
            (declare (type (unsigned-byte 8) kind))
            (setq p (+ p 1))
            (cond ((= kind 0)                           ; string literal
                   (let ((slen 0))
                     (declare (type (unsigned-byte 32) slen))
                     (loop (when (or (>= (+ p slen) end) (= (mem 8 (+ p slen)) 0)) (return))
                           (setq slen (+ slen 1)))
                     (let ((sr (avm1-make-str cpu p slen)))
                       (when (= sr 0) (raise :refused :address 1) (return-from avm1/action-push nil))
                       (push-tv +t-str+ sr))
                     (setq p (+ p slen 1))))
                  ((= kind 1)                           ; float32 -> binary64
                   (let ((f32 (mem 32 p)))
                     (push-tv +t-num+ (fcvt :f64 :f32 :rne f32))
                     (setq p (+ p 4))))
                  ((= kind 2) (push-tv +t-null+ 0))
                  ((= kind 3) (push-tv +t-undef+ 0))
                  ((= kind 4)                           ; register
                   (let ((r (mem 8 p)))
                     (push-tv (aref (avm1-rtags cpu) r) (aref (avm1-rvals cpu) r))
                     (setq p (+ p 1))))
                  ((= kind 5)                           ; boolean
                   (push-tv +t-bool+ (if (/= (mem 8 p) 0) 1 0))
                   (setq p (+ p 1)))
                  ((= kind 6)                           ; double64: high 32 LE first, low 32 LE second [SWF19]
                   (let ((hi (mem 32 p))
                         (lo (mem 32 (+ p 4))))
                     (push-tv +t-num+ (logior (ash hi 32) lo))
                     (setq p (+ p 8))))
                  ((= kind 7)                           ; int32
                   (push-tv +t-int+ (mem 32 p))
                   (setq p (+ p 4)))
                  ((= kind 8)                           ; constant8
                   (let ((idx (mem 8 p)))
                     (if (< idx (avm1-cplen cpu))
                         (push-tv +t-str+ (mem 32 (+ (avm1-cp cpu) (* 4 idx))))
                         (push-tv +t-undef+ 0))
                     (setq p (+ p 1))))
                  ((= kind 9)                           ; constant16
                   (let ((idx (mem 16 p)))
                     (if (< idx (avm1-cplen cpu))
                         (push-tv +t-str+ (mem 32 (+ (avm1-cp cpu) (* 4 idx))))
                         (push-tv +t-undef+ 0))
                     (setq p (+ p 2))))
                  (t (raise :refused :address (logior #x9600 kind))
                     (return)))))))
