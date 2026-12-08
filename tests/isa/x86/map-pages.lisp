;;;; map-pages.lisp - a test's build whose x86 memory has a page that is not mapped: the machine's own map
;;;; (DEFMEM-HOST-MAP, src/core/mem.lisp) stops on any access to the page at #x30000 (tests/isa/x86/maskmov.lisp).
;;;; Loaded after the ISA's package, before its other files.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defmodel build :family build :role :build :machine :test :mode :hle :host-map :r4o28 :features ())

(defun test-page-unmapped (ea)
  (error "guest address ~X is on the page at 30000, which is not mapped" ea))

(defmacro test-page-map (a)
  "the guest address A as its low 32 bits; an access to the page at #x30000 stops the program"
  (let ((ea (gensym "EA")))
    `(let ((,ea ,a))
       (when (= (ldb (byte 52 12) ,ea) #x30) (test-page-unmapped ,ea))
       (ldb (byte 32 0) ,ea))))
(defmem-host-map isa.x86::x86 test-page-map)
