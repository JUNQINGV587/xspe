;; svcGetInfo (src/sys/horizon/kernel/info.lisp) on thread 0's registers, as the A64 code calls it, with the
;; machine's parameters: horizon_getinfo the Switch's (src/sys/horizon/params.lisp, the answers of
;; infonx.lisp), ounce_getinfo the Switch 2's (src/sys/ounce/params.lisp, tests/sys/ounce/info.lisp). The
;; NPDM says 16 MiB of system resource and a program id. Then the refusals in ScarletNX's order (svc_mem.c,
;; svc_get_info): a subtype, then a handle other than the process's; and an id with no answer here, which
;; stops the run as an SVC with no body does. Then RandomEntropy (11) and its refusals. Each line: the call,
;; its result and its value.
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
(format t "~&the core mask: ~X, the run stops: ~D~%" (first (get-info 0 #xFFFF8001 0)) *k-todo*)
;; RandomEntropy (11): no handle, subtypes 0 to 3. The virtual clock is 0 after the reset, so the words are
;; SplitMix64's first four from the state 0 [SPLITMIX], each with its low bit set:
;; E220A8397B1DCDAF 6E789E6AA1B965F5 06C45D188009454F F88BB8A8724C81ED (worked out apart from xspe)
(dolist (w '((0 #xE220A8397B1DCDAF) (1 #x6E789E6AA1B965F5) (2 #x06C45D188009454F) (3 #xF88BB8A8724C81ED)))
  (destructuring-bind (sub want) w
    (destructuring-bind (r v) (get-info 11 0 sub)
      (format t "~&GetInfo 11, subtype ~D: ~X ~16,'0X~:[  WRONG, want 0 ~16,'0X~;~]~%" sub r v
              (and (= r 0) (= v want)) want)
      (unless (and (= r 0) (= v want)) (incf *fails*)))))
(format t "~&GetInfo 11, subtype 4: ~X~%" (first (get-info 11 0 4)))
(format t "~&GetInfo 11, the process's handle: ~X~%" (first (get-info 11 #xFFFF8001 0)))
(format t "~D wrong~%" *fails*)
