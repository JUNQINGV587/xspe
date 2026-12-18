;;;; tlsblk.lisp - win32_tlsblk: a thread's TLS blocks larger than its block get a region of their own.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; THREAD-ENV (nt/process.lisp) copies each module's TLS template after the thread's TEB, in the D000h bytes
;;;; from +TLS-BLOCKS+ to the end of the thread's block. A Unity player's modules need DC70h: the last C70h
;;;; bytes ran into the next thread's TEB, and that TEB was zeroed when the next thread started. Blocks that do
;;;; not fit now go to a region of their own (nt/vm.lisp).

(in-package :os.win32)

(defvar *tb-fail* 0)
(defun tb-check (what got want)
  (unless (eql got want)
    (incf *tb-fail*)
    (format t "FAIL: ~A: ~X, not ~X~%" what got want)))

(vm-reset)
;; two modules with TLS: a template of 16 bytes (11h..20h) and D000h zero bytes, then 8 bytes (A1h..A8h)
(defconstant +tb-tpl+ #x300000)
(dotimes (i 16) (mem-write 8 (+ +tb-tpl+ i) (+ #x11 i)))
(dotimes (i 8) (mem-write 8 (+ +tb-tpl+ #x100 i) (+ #xA1 i)))
(setq *mod-count* 2)
(setf (aref *mod-tls-index* 0) 0 (aref *mod-tls-start* 0) +tb-tpl+ (aref *mod-tls-end* 0) (+ +tb-tpl+ 16)
      (aref *mod-tls-zero* 0) #xD000
      (aref *mod-tls-index* 1) 1 (aref *mod-tls-start* 1) (+ +tb-tpl+ #x100) (aref *mod-tls-end* 1) (+ +tb-tpl+ #x108)
      (aref *mod-tls-zero* 1) 0)

(tb-check "the bytes they need" (tls-need) (+ #xD020 #x20))
;; thread 1's block, and a mark at the start of thread 2's TEB
(let* ((teb (thread-teb 1)) (next (thread-teb 2)))
  (mem-write 64 next #x5A5A5A5A :le)
  (thread-env teb #x13000000 #x100000 #x18)
  (let ((b0 (mem-read 64 (+ teb +tls-slots+) :le)) (b1 (mem-read 64 (+ teb +tls-slots+ 8) :le)))
    (tb-check "the next thread's TEB is untouched" (mem-read 64 next :le) #x5A5A5A5A)
    (tb-check "module 0's block is outside the thread's block"
              (if (and (>= b0 teb) (< b0 (+ teb +teb-block+))) 1 0) 0)
    (tb-check "module 0's template" (mem-read 8 (+ b0 15) :le) #x20)
    (tb-check "module 0's zero bytes" (mem-read 64 (+ b0 #xCFF8 16) :le) 0)
    (tb-check "module 1's template" (mem-read 8 (+ b1 7) :le) #xA8)))

;; blocks that fit stay after the TEB
(setf (aref *mod-tls-zero* 0) #x100)
(let ((teb (thread-teb 3)))
  (thread-env teb #x12000000 #x100000 #x1C)
  (tb-check "a small block after the TEB" (mem-read 64 (+ teb +tls-slots+) :le) (+ teb +tls-blocks+))
  ;; Wine's init_teb ([WINE1123] dlls/ntdll/unix/virtual.c): the activation context stack is the TEB's own, its frame
  ;; list empty (ntdll read address 0 through a null pointer before); RealClientId; the static string's buffer
  (tb-check "ActivationContextStackPointer" (mem-read 64 (+ teb #x2C8) :le) (+ teb #x290))
  (tb-check "the frame list cache's Flink" (mem-read 64 (+ teb #x298) :le) (+ teb #x298))
  (tb-check "the frame list cache's Blink" (mem-read 64 (+ teb #x2A0) :le) (+ teb #x298))
  (tb-check "RealClientId's thread" (mem-read 64 (+ teb #x7E0) :le) #x1C)
  (tb-check "StaticUnicodeString's buffer" (mem-read 64 (+ teb #x1260) :le) (+ teb #x1268)))

(if (= *tb-fail* 0) (format t "PASS: TLS blocks~%") (format t "~D failed~%" *tb-fail*))
