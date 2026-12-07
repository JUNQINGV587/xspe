;;;; netbld.lisp - a build model with the host's network, for lib_net_ref.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after core, as <build>/gen/build.lisp is: the net-host switch is on (cmake/switch.cmake), so
;;;; the network state's host backend (src/lib/nethost.lisp) is in the program, on the reference bodies of its
;;;; HOST-NET- functions.
(in-package :core)
(defmodel build :family build :role :build :machine :test :mode :mle :features (:net-host))
