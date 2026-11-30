;;;; console.lisp - text output for diagnostics and tests.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defhost host-write-string ((s string)) nil
  (write-string s) nil)

(defhost host-write-dec ((x (signed-byte 64))) nil
  (format t "~D" x) nil)

(defhost host-write-udec ((x (unsigned-byte 64))) nil
  (format t "~D" x) nil)

;; x in upper-case hexadecimal, zero-padded to at least digits digits
(defhost host-write-hex ((x (unsigned-byte 64)) (digits (unsigned-byte 8))) nil
  (format t "~v,'0X" digits x) nil)

(defhost host-newline () nil
  (terpri) nil)
