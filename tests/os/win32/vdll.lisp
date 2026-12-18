;;;; vdll.lisp - win32_vdll: the virtual DLLs' image tables (src/os/win32/nt/vdll.lisp) (tests.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For every DLL: its names in byte order (the loader's binary search, [WINE1123] find_named_export),
;;;; each entry's thunk the dispatch's index of its function (hle-resolve's key), its ordinal in the span;
;;;; d3d12.dll's D3D12CreateDevice at ordinal 101.

(in-package :os.win32)

(multiple-value-bind (funcs targets ordered index) (w32-function-order)
  (declare (ignore ordered))
  (let ((rows (vd-dll-tables)) (bad 0) (checked 0)
        (by-name (make-hash-table :test #'equal)))
    (loop for e in funcs for tg in targets
          do (setf (gethash (format nil "~(~A~)!~A" (getf e :dll) (getf e :name)) by-name) (gethash tg index)))
    (dolist (d *win32-dlls*)
      (let* ((dll (first d)) (row (find (dll-key-of dll) rows :key #'first)))
        (when row
          (destructuring-bind (key named all base span data entries bytes) row
            (declare (ignore key data))
            (let ((names (let ((out nil) (cur nil))
                           (dolist (b bytes (nreverse out))
                             (if (= b 0)
                                 (progn (push (coerce (nreverse cur) 'string) out) (setq cur nil))
                                 (push (code-char b) cur))))))
              (unless (= (length names) named) (incf bad) (format t "FAIL: ~A: ~D names, ~D named~%" dll (length names) named))
              (loop for (a b) on names when (and b (not (string< a b)))
                    do (incf bad) (format t "FAIL: ~A: ~A before ~A~%" dll a b))
              (unless (= (length entries) all) (incf bad) (format t "FAIL: ~A: ~D entries~%" dll (length entries)))
              (loop for ent in entries for j from 0
                    do (let ((ord (ash ent -32)) (ix (logand ent #xFFFFFFFF)))
                         (unless (< -1 (- ord base) span) (incf bad) (format t "FAIL: ~A: ordinal ~D~%" dll ord))
                         (when (< j named)
                           (incf checked)
                           (let ((want (gethash (format nil "~(~A~)!~A" dll (nth j names)) by-name)))
                             (unless (eql want ix)
                               (incf bad) (format t "FAIL: ~A!~A: thunk ~D, the dispatch's ~A~%" dll (nth j names) ix want))))
                         (when (and (string-equal dll "d3d12.dll") (< j named) (string= (nth j names) "D3D12CreateDevice")
                                    (/= ord 101))
                           (incf bad) (format t "FAIL: d3d12.dll!D3D12CreateDevice ordinal ~D~%" ord)))))))))
    (if (= bad 0)
        (format t "PASS: virtual DLL images, ~D DLLs, ~D named exports~%" (length rows) checked)
        (format t "FAIL: ~D~%" bad))))
