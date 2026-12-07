;;;; flow.lisp - AVM2 control flow, branches, lookupswitch, returns and exceptions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(defavm2 jump (branch-to (pc-rel (op-s24))))

(defavm2 iftrue
  (let ((b (avm2-to-bool (stack-tag -1) (stack-val -1)))
        (off (op-s24)))
    (move-sp -1)
    (when (/= b 0) (branch-to (pc-rel off)))))

(defavm2 iffalse
  (let ((b (avm2-to-bool (stack-tag -1) (stack-val -1)))
        (off (op-s24)))
    (move-sp -1)
    (when (= b 0) (branch-to (pc-rel off)))))

(defmacro def-avm2-if2 (name test)
  `(defavm2 ,name
     (let ((tb (stack-tag -1)) (vb (stack-val -1))
           (ta (stack-tag -2)) (va (stack-val -2))
           (off (op-s24)))
       (move-sp -2)
       (when ,test (branch-to (pc-rel off))))))

(def-avm2-if2 ifeq (= (avm2-eq ta va tb vb) 1))
(def-avm2-if2 ifne (= (avm2-eq ta va tb vb) 0))
(def-avm2-if2 iflt (= (avm2-lt ta va tb vb) 1))
(def-avm2-if2 ifle (= (avm2-le ta va tb vb) 1))
(def-avm2-if2 ifgt (= (avm2-lt tb vb ta va) 1))
(def-avm2-if2 ifge (= (avm2-le tb vb ta va) 1))
(def-avm2-if2 ifstricteq (= (avm2-strict-eq ta va tb vb) 1))
(def-avm2-if2 ifstrictne (= (avm2-strict-eq ta va tb vb) 0))
(def-avm2-if2 ifnlt (= (avm2-lt ta va tb vb) 0))
(def-avm2-if2 ifnle (= (avm2-le ta va tb vb) 0))
(def-avm2-if2 ifngt (= (avm2-lt tb vb ta va) 0))
(def-avm2-if2 ifnge (= (avm2-le tb vb ta va) 0))

(defavm2 lookupswitch
  (let* ((idx (avm2-to-i32 (stack-tag -1) (stack-val -1)))
         (si (sext 32 idx))
         (p (+ (insn-pc) 1))
         (def-off (abc-s24 p))
         (cnt (op-u30-at (+ p 3)))
         (tab *abc-pos*))
    (move-sp -1)
    (if (and (>= si 0) (<= si cnt))
        (branch-to (+ (insn-pc) (abc-s24 (wrap 32 (+ tab (* 3 si))))))
        (branch-to (+ (insn-pc) def-off)))))

(defun avm2-leave-frame (cpu rv-tag rv-val)
  (declare (type avm2 cpu) (type (unsigned-byte 8) rv-tag) (type (unsigned-byte 64) rv-val))
  (let ((d (avm2-depth cpu)))
    (if (= d 0)
        (progn
          (setf (aref (avm2-tags cpu) (avm2-lp cpu)) rv-tag
                (aref (avm2-vals cpu) (avm2-lp cpu)) rv-val
                (avm2-halt cpu) +halt-return+))
        (let ((fl (avm2-fl cpu)))
          (setf (avm2-depth cpu) (- d 1)
                (avm2-lp cpu) (wrap 16 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-lp+))))
                (avm2-sp cpu) (wrap 16 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-sp+))))
                (avm2-sc cpu) (wrap 16 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-sc+))))
                (avm2-cb cpu) (wrap 32 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-cb+))))
                (avm2-cend cpu) (wrap 32 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-cend+))))
                (avm2-mth cpu) (wrap 32 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-mth+))))
                (avm2-fl cpu) (wrap 16 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-fl+)))))
          (push-tv rv-tag rv-val)
          (with-isa (avm2)
            (branch-to (wrap 32 (aref (avm2-vals cpu) (wrap 16 (+ fl +link-pc+))))))))))

(defavm2 returnvoid
  (avm2-leave-frame cpu +t-undef+ 0))

(defavm2 returnvalue
  (let ((tg (stack-tag -1)) (vl (stack-val -1)))
    (move-sp -1)
    (avm2-leave-frame cpu tg vl)))

(defavm2 throw
  (setf (avm2-xtag cpu) (stack-tag -1)
        (avm2-xval cpu) (stack-val -1))
  (move-sp -1)
  (raise :throw :address 0))

(defun avm2-deliver (cpu)
  "deliver exception on CPU by searching current method exception_info, else leave pending/uncaught"
  (declare (type avm2 cpu))
  (let ((x (avm2-exc cpu)))
    (when (or (= x +exc-unresolved+) (= x +exc-native+) (= x +exc-refused+) (= x +exc-illegal+))
      (return-from avm2-deliver nil))
    (setf (avm2-halt cpu) +halt-uncaught+)))
