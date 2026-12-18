;;;; fetch.lisp - WASM-FETCH against WASM-READ and WASM-BIND on every production [WASM3] [WASMTH].
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each production is assembled with sample immediates, written into guest memory and fetched: the word, the
;;;; address after it and the bound fields (imm, index, lane, exc) must be those of the reference reader and
;;;; binder. Then a few malformed instructions must set *WASM-BAD*.

(in-package :isa.wasm)

(defun fetch-sample (k)
  (ecase k
    (:i32 -5) (:i64 -7) (:f32 #x3f800000) (:f64 #x3ff0000000000000) (:bytes #x0102030405060708090A0B0C0D0E0F10)
    (:memarg '(2 300)) (:lanes (loop for i below 16 collect (- 31 i))) (:laneidx 1)
    (:blocktype -1) (:valtype -1) (:heaptype -16) (:castop 3) (:reserved 0)
    (:labels '(1 2 3)) (:types '(-1 -2)) (:catches '((0 1 2) (2 3)))
    ((:labelidx :funcidx :typeidx :localidx :globalidx :tagidx :fieldidx :u32) 129)
    ((:memidx :tableidx :dataidx :elemidx) 1)))

(defun fetch-check (name args at)
  (let* ((bytes (apply #'wasm-assemble name args)) (ref (make-wasm)) (cpu (make-wasm)))
    (dotimes (i (length bytes)) (mem-write 8 (+ at i) (aref bytes i)))
    (multiple-value-bind (n rargs next word) (wasm-read bytes)
      (declare (ignore n))
      (wasm-bind ref (gethash word *by-code*) rargs)
      (let ((got (wasm-fetch cpu at)))
        (unless (and (= got word) (= *wasm-bad* 0) (= (wasm-npc cpu) (+ at next))
                     (= (wasm-imm cpu) (wasm-imm ref)) (= (wasm-index cpu) (wasm-index ref))
                     (= (wasm-lane cpu) (wasm-lane ref)) (= (wasm-exc cpu) (wasm-exc ref)))
          (error "fetch ~A ~S: word ~X/~X next ~D/~D imm ~X/~X index ~D/~D lane ~D/~D exc ~D/~D bad ~D"
                 name args got word (- (wasm-npc cpu) at) next (wasm-imm cpu) (wasm-imm ref)
                 (wasm-index cpu) (wasm-index ref) (wasm-lane cpu) (wasm-lane ref) (wasm-exc cpu) (wasm-exc ref)
                 *wasm-bad*))))))

(defun fetch-bad (bytes)
  (dotimes (i (length bytes)) (mem-write 8 (+ #x1000 i) (nth i bytes)))
  (wasm-fetch (make-wasm) #x1000)
  *wasm-bad*)

(let ((n 0))
  (dolist (row (reverse *productions*))
    (destructuring-bind (name byte sub fields key) row
      (declare (ignore byte sub key))
      (fetch-check name (mapcar #'fetch-sample fields) #x1000)
      ;; a memory argument with a memory index, a block type that is a type index, a zero index
      (when (eq (first fields) :memarg)
        (fetch-check name (cons '(3 7 2) (mapcar #'fetch-sample (rest fields))) #x2000))
      (when (eq (first fields) :blocktype)
        (fetch-check name (cons 5 (mapcar #'fetch-sample (rest fields))) #x2000))
      (when (member (first fields) '(:memidx :tableidx :dataidx :elemidx :typeidx))
        (fetch-check name (cons 0 (mapcar #'fetch-sample (rest fields))) #x2000))
      (incf n)))
  (format t "fetched as read and bound: ~D productions~%" n))

(format t "bad: reserved ~D, long LEB ~D, lane ~D, reserved byte ~D, cast flags ~D~%"
        (fetch-bad '(#x06)) (fetch-bad '(#x41 #x80 #x80 #x80 #x80 #x80 #x01))
        (fetch-bad '(#xFD #x15 16)) (fetch-bad '(#xFE #x03 1)) (fetch-bad '(#xFB #x18 4 0 0 0)))
