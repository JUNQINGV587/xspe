;;;; queue.lisp - the VAX queue instructions: INSQUE REMQUE (absolute), INSQHI INSQTI REMQHI REMQTI (self-relative, interlocked).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Queue Instructions" *(unverified: every fact of this file,
;;;; the condition codes most of all, is from memory)*.
;;;;
;;;; An absolute queue: each entry begins with its forward link (flink) and
;;;; its backward link (blink), addresses; the header is an entry. INSQUE
;;;; entry, pred inserts entry after pred; REMQUE entry, addr unlinks entry
;;;; and writes its address. The codes: N and C compare entry's flink with
;;;; its blink after the operation (signed, unsigned), Z is 1 when they are
;;;; equal (the queue had one entry, or has none left), and V (REMQUE) is 1
;;;; when the entry removed was the header of an empty queue.
;;;;
;;;; A self-relative queue: the links are displacements from the entry,
;;;; entries and header are quadword aligned (else a reserved operand
;;;; fault), and bit 0 of the header's flink is the secondary interlock:
;;;; when it is set the instruction does nothing and sets C. INSQHI and
;;;; INSQTI insert at the head and the tail, Z 1 when the queue was empty;
;;;; REMQHI and REMQTI remove there, V 1 when the queue was empty (nothing
;;;; removed: addr <- the header), Z 1 when it is empty after.

(in-package :isa.vax)

(defvax insque (entry pred)
  (:doc "INSQUE entry.ab, pred.ab")
  (let ((succ (rd 32 pred)))
    (wr 32 entry succ)
    (wr 32 (wrap 32 (+ entry 4)) pred)
    (wr 32 (wrap 32 (+ succ 4)) entry)
    (wr 32 pred entry)
    (set-reg-fields psl n (b2i (< (sext 32 succ) (sext 32 pred))) z (b2i (= succ pred)) v 0
                    c (b2i (< succ pred)))))

(defvax remque (entry addr)
  (:doc "REMQUE entry.ab, addr.wl")
  (let ((f (rd 32 entry)) (b (rd 32 (wrap 32 (+ entry 4)))))
    (wr 32 b f)
    (wr 32 (wrap 32 (+ f 4)) b)
    (put addr entry)
    (set-reg-fields psl n (b2i (< (sext 32 f) (sext 32 b))) z (b2i (= f b)) v (b2i (= entry b))
                    c (b2i (< f b)))))

;;; self-relative: links are displacements; A+D the address a link points to
(defmacro rel (a d) `(wrap 32 (+ ,a ,d)))
(defmacro disp (to from) `(wrap 32 (- ,to ,from)))
(defmacro quad-misaligned (&rest as) `(or ,@(mapcar (lambda (a) `(/= (bit-field ,a 0 3) 0)) as)))

(defvax insqhi (entry header)
  (:doc "INSQHI entry.ab, header.aq")
  (if (quad-misaligned entry header)
      (raise :reserved-operand)
      (let ((hf (rd 32 header)))
        (if (= (bit-at hf 0) 1)
            (set-reg-fields psl n 0 z 0 v 0 c 1)
            (let ((hd (rel header hf)))
              (wr 32 entry (disp hd entry))
              (wr 32 (wrap 32 (+ entry 4)) (disp header entry))
              (wr 32 (wrap 32 (+ hd 4)) (disp entry hd))
              (wr 32 header (disp entry header))
              (set-reg-fields psl n 0 z (zbit hf) v 0 c 0))))))

(defvax insqti (entry header)
  (:doc "INSQTI entry.ab, header.aq")
  (if (quad-misaligned entry header)
      (raise :reserved-operand)
      (let ((hf (rd 32 header)))
        (if (= (bit-at hf 0) 1)
            (set-reg-fields psl n 0 z 0 v 0 c 1)
            (let ((tl (rel header (rd 32 (wrap 32 (+ header 4))))))
              (wr 32 entry (disp header entry))
              (wr 32 (wrap 32 (+ entry 4)) (disp tl entry))
              (wr 32 tl (disp entry tl))
              (wr 32 (wrap 32 (+ header 4)) (disp entry header))
              (set-reg-fields psl n 0 z (zbit hf) v 0 c 0))))))

(defvax remqhi (header addr)
  (:doc "REMQHI header.aq, addr.wl")
  (if (quad-misaligned header)
      (raise :reserved-operand)
      (let ((hf (rd 32 header)))
        (cond ((= (bit-at hf 0) 1) (set-reg-fields psl n 0 z 0 v 1 c 1))
              ((= hf 0) (put addr header) (set-reg-fields psl n 0 z 1 v 1 c 0))
              (t
               (let* ((entry (rel header hf)) (next (rel entry (rd 32 entry))))
                 (wr 32 header (disp next header))
                 (wr 32 (wrap 32 (+ next 4)) (disp header next))
                 (put addr entry)
                 (set-reg-fields psl n 0 z (b2i (= next header)) v 0 c 0)))))))

(defvax remqti (header addr)
  (:doc "REMQTI header.aq, addr.wl")
  (if (quad-misaligned header)
      (raise :reserved-operand)
      (let ((hf (rd 32 header)))
        (cond ((= (bit-at hf 0) 1) (set-reg-fields psl n 0 z 0 v 1 c 1))
              ((= hf 0) (put addr header) (set-reg-fields psl n 0 z 1 v 1 c 0))
              (t
               (let* ((entry (rel header (rd 32 (wrap 32 (+ header 4)))))
                      (prev (rel entry (rd 32 (wrap 32 (+ entry 4))))))
                 (wr 32 (wrap 32 (+ header 4)) (disp prev header))
                 (wr 32 prev (disp header prev))
                 (put addr entry)
                 (set-reg-fields psl n 0 z (b2i (= prev header)) v 0 c 0)))))))
