;;;; package.lisp - the ISA.MTL package: Metal 4 GPU host described as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.mtl
  (:use :cl :core)
  (:export
    ;; registry, descriptors, commands, and layouts (registry.lisp)
    #:mtl-value #:mtl-sizeof #:mtl-offsetof
    #:mtl-find-type #:mtl-find-value #:mtl-find-member
    #:mtl-find-descriptor #:mtl-find-command #:mtl-find-format
    #:mtl-format-feature-p
    #:*mtl-types* #:*mtl-type-list* #:*mtl-descriptors* #:*mtl-descriptor-list*
    #:*mtl-commands* #:*mtl-command-list* #:*mtl-formats* #:*mtl-format-support*
    ;; build-time limits, features, and family constants (limits.lisp)
    #:mtl-limit #:mtl-feature #:mtl-family #:mtl-family-at-least
    #:mtl-limit-value #:*mtl-limits* #:*mtl-limits-source* #:*mtl-limits-family*
    #:*mtl-limits-info*))
