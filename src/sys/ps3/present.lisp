;;;; present.lisp - the PS3's RSX events to the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RSX (src/isa/rsx/state.lisp) calls (rsx-event rsx kind) after each
;;;; clear, draw and flip; on the PS3 the presenter (src/present) is its
;;;; consumer, so this defines that function again over the presenter's
;;;; entry points.

(in-package :present)

(defun rsx-event (rsx kind)
  "the RSX's events while the presenter is open: clears and draws are
   recorded into the frame, a flip shows it"
  (declare (type rsx rsx) (type u8 kind))
  (let ((p *present*))
    (when (= (pr-open p) 1)
      (cond ((= kind +rsx-event-clear+) (present-clear p rsx))
            ((= kind +rsx-event-draw+) (present-draw p rsx))
            ((= kind +rsx-event-flip+) (present-flip p rsx)))))
  nil)
