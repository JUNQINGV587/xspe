;;;; nid.lisp - NIDs, library names and the ids of an imported symbol's name.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An Orbis module names its exported and imported symbols "NID#L#M": the
;;;; NID, eleven characters, is the first 8 bytes of SHA-1(name ++ salt)
;;;; read as a little-endian 64-bit number and written in a base-64
;;;; alphabet (A-Z a-z 0-9 + -), six bits a character from bit 63 down, the
;;;; last character holding the low four bits times four; L and M are the
;;;; library's and the module's ids in the same alphabet (one to three
;;;; characters, the most significant first), resolved through the
;;;; module's import or export tables. The salt and the encoding are as
;;;; shadPS4's src/core/module.cpp (StringToNid, EncodeId) has them
;;;; [SHADPS4]; SHA-1 is [FIPS180] (src/lib/sha1.lisp).
;;;;
;;;; Here a NID is that 64-bit number. (orbis-nid "sceKernelUsleep") is it
;;;; at compile time; (nid-decode ea) reads one from the eleven characters at
;;;; EA. A library is known by the 64-bit FNV-1a hash of its name
;;;; ((lib-hash "libkernel") at compile time, (name-hash ea len) at run time).

(in-package :sys.orbis)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *nid-salt*
    '(#x51 #x8D #x64 #xA6 #x35 #xDE #xD8 #xC1 #xE6 #xB0 #x39 #xB1 #xC3 #xE5 #x52 #x30)
    "the 16 octets appended to a symbol's name before hashing it")

  (defun compute-orbis-nid (name)
    "the NID of NAME (a string), as a 64-bit number"
    (let ((d (sha1-bytes (append (string-octets name) *nid-salt*))) (v 0))
      (dotimes (i 8 v) (setq v (logior v (ash (nth i d) (* 8 i)))))))

  (defparameter *nid-alphabet* "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-")

  (defun nid-string (nid)
    "the eleven characters of NID (for tables and tests)"
    (let ((s (make-string 11)))
      (dotimes (i 10) (setf (char s i) (char *nid-alphabet* (ldb (byte 6 (- 58 (* 6 i))) nid))))
      (setf (char s 10) (char *nid-alphabet* (* 4 (ldb (byte 4 0) nid))))
      s))

  (defun compute-lib-hash (name)
    (let ((h #xCBF29CE484222325))
      (loop for c across name
            do (setq h (ldb (byte 64 0) (* (logxor h (char-code c)) #x100000001B3))))
      h)))

(defmacro orbis-nid (name) (compute-orbis-nid name))
(defmacro lib-hash (name) (compute-lib-hash name))

(defun nid-char (c)
  "the value of the alphabet's character C, or 64 for another byte"
  (declare (type u8 c))
  (cond ((and (>= c 65) (<= c 90)) (- c 65))
        ((and (>= c 97) (<= c 122)) (+ 26 (- c 97)))
        ((and (>= c 48) (<= c 57)) (+ 52 (- c 48)))
        ((= c 43) 62)
        ((= c 45) 63)
        (t 64)))

(defun nid-decode (ea)
  "the NID written in the eleven characters at EA"
  (declare (type u64 ea))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (i 10)
      (setq v (logior v (ash (wrap 6 (nid-char (mem-read 8 (+ ea i)))) (- 58 (* 6 i))))))
    (logior v (wrap 4 (ash (nid-char (mem-read 8 (+ ea 10))) -2)))))

(defun id-decode (ea len)
  "a library or module id written in the LEN (1-3) characters at EA"
  (declare (type u64 ea) (type u32 len))
  (let ((v 0))
    (declare (type u32 v))
    (dotimes (i len v)
      (setq v (logior (ash v 6) (wrap 6 (nid-char (mem-read 8 (+ ea i)))))))))

(defun name-hash (ea len)
  "the FNV-1a hash of the LEN bytes at EA (a library's name)"
  (declare (type u64 ea) (type u32 len))
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (dotimes (i len h)
      (setq h (wrap 64 (* (logxor h (mem-read 8 (+ ea i))) #x100000001B3))))))
