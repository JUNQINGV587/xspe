;;;; memwmode.lisp - the build model of a test of the wide guest memory (the switch mem-wide).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; cmake/switch.cmake's mem-wide (XSPE_MEM_WIDE): the flat 4 GiB is the first 4 GiB of a 39-bit space, and
;;;; core's MEM-READ, MEM-WRITE and MEM-CAS take an address modulo 2^39. A test loads it right after core, as a build
;;;; loads <build>/gen/build.lisp (tests/core/casmode.lisp's way).
(in-package :core)

(defmodel build :family build :role :build :machine :test :mode :hle
  :features (:mem-wide))
