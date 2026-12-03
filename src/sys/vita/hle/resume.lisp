;;;; resume.lisp - the HLE's kit thunks: guest code the HLE called returns, and the HLE goes on.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; cpu.lisp's hook hle-kit-thunk, defined again once every continuation is
;;;; (guest.lisp: the kinds and hle-tail-call). The resume thunk pops the
;;;; thread's top continuation: its kind's function gets the callback's R0
;;;; and returns the value for the HLE function's caller, or calls the guest
;;;; again itself (the pc then set). The fiber thunk ends a fiber (fiber.lisp).

(in-package :sys.vita)

(defun cont-resume ()
  "the resume thunk: the thread's top continuation goes on"
  (let* ((i *cur-thread*) (top (aref *cont-top* i)))
    (if (= top 0)
        (progn (say 0 "vita: guest code returned to the HLE's resume thunk with nothing to resume")
               (setq *cpu-stopped* 1 *cpu-faulted* 1))
        (let* ((s (+ (* i +cont-depth+) (- top 1))) (kind (aref *cont-kind* s)) (ret (aref *cont-ret* s))
               (a (aref *cont-a* s)) (b (aref *cont-b* s)) (r (gr 0)))
          (setf (aref *cont-top* i) (- top 1))
          (setq *cpu-pc-set* 0)
          (let ((v (case kind
                     (1 (module-started ret a b r))          ; +cont-module-start+
                     (2 (module-stopped ret a b r))          ; +cont-module-stop+
                     (3 (netctl-next ret a))                 ; +cont-netctl+
                     (4 (ngs-callback-returned ret))         ; +cont-ngs+
                     (t (progn a b r)))))
            (when (= *cpu-pc-set* 0)
              (setf (gr 0) (wrap 32 v))
              (cpu-jump ret)))
          (setq *cpu-pc-set* 0))))
  nil)

(defun hle-kit-thunk (k)
  (declare (type u32 k))
  (case k
    (4 (cont-resume))                                     ; +k-resume+
    (5 (fiber-ended))                                     ; +k-fiber-end+
    (t (say 0 "vita: kit thunk " (udec k) "?") (setq *cpu-stopped* 1)))
  nil)
