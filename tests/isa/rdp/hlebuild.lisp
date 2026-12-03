;;;; hlebuild.lisp - a build model with :hle, loaded before src/isa/rdp for the rdp_hle test.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What cmake/switch.cmake writes for an hle build; the RDP's LLE parts
;;;; (src/isa/rdp/README.md) are then not compiled in.

(in-package :core)

(defmodel build :family build :role :build :mode :hle :features (:hle))
