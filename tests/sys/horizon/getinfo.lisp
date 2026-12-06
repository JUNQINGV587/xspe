;; svcGetInfo (src/sys/horizon/kernel/info.lisp) on thread 0's registers, as the A64 code calls it, with the
;; machine's parameters: horizon_getinfo the Switch's (src/sys/horizon/params.lisp, the answers of
;; infonx.lisp), ounce_getinfo the Switch 2's (src/sys/ounce/params.lisp, tests/sys/ounce/info.lisp). The
;; NPDM says 16 MiB of system resource and a program id. Then the refusals in ScarletNX's order (svc_mem.c,
;; svc_get_info): a subtype, then a handle other than the process's; and an id with no answer here, which
;; stops the run as an SVC with no body does. Each line: the call, its result and its value.
(in-package :sys.horizon.kernel)

(defvar *fails* 0)
(defun cpu0 () (aref *k-cpu* 0))
(defun x (i) (aref (a64-x (cpu0)) i))
(defun get-info (id handle subtype)
  "GetInfo ID of HANDLE with SUBTYPE: X1 the id, X2 the handle, X3 the subtype -> (result value)"
  (setf (aref (a64-x (cpu0)) 1) id (aref (a64-x (cpu0)) 2) handle (aref (a64-x (cpu0)) 3) subtype)
  (svc-get-info (cpu0))
  (list (x 0) (x 1)))

(kernel-reset)
(setq *thr-current* 0)
(setq *npdm-sysres* #x1000000 *npdm-title* #x0100000000010000)

(dolist (w *info-want*)
  (destructuring-bind (id want) w
    (destructuring-bind (r v) (get-info id #xFFFF8001 0)
      (format t "GetInfo ~2D: ~X ~16,'0X~:[  WRONG, want 0 ~16,'0X~;~]~%" id r v (and (= r 0) (= v want)) want)
      (unless (and (= r 0) (= v want)) (incf *fails*)))))

(format t "a subtype: ~X~%" (first (get-info 5 #xFFFF8001 1)))
(format t "a thread's pseudo-handle: ~X~%" (first (get-info 5 #xFFFF8000 0)))
(format t "a subtype and a handle: ~X~%" (first (get-info 5 #xFFFF8000 1)))
(setq *k-todo* 0)
(format t "~&the used memory: ~X, the run stops: ~D~%" (first (get-info 7 #xFFFF8001 0)) *k-todo*)
(format t "~D wrong~%" *fails*)
