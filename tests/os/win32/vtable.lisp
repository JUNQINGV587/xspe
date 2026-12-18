;;;; vtable.lisp - win32_vtable: the DXGI factory's and adapter's vtables in Wine's order (tests.cmake).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The slots of d3-vt-factory and d3-vt-adapter (src/os/win32/d3d/d3dvt.lisp), against the method order of
;;;; IDXGIFactory7 and IDXGIAdapter4 ([WINE1123] dlls/dxgi/factory.c, dxgi_factory_vtbl; dlls/dxgi/adapter.c,
;;;; dxgi_adapter_vtbl; the IWine* methods after them are Wine's own): each slot once, the vtable's size 8 bytes a
;;;; slot, and each slot's function a dxgi.dll export.

(in-package :os.win32)

(defun vt-check (what builder want)
  (setq *vt-slots* nil)
  (let* ((size (funcall builder)) (slots (sort (copy-list *vt-slots*) #'< :key #'car)) (bad 0))
    (unless (= size (* 8 (length want)))
      (incf bad) (format t "FAIL: ~A: ~D bytes, ~D slots in Wine's~%" what size (length want)))
    (unless (equal (mapcar #'car slots) (loop for i below (length want) collect i))
      (incf bad) (format t "FAIL: ~A: the slots ~A~%" what (mapcar #'car slots)))
    (loop for (i . name) in slots for w in want
          do (unless (string= name (format nil "$dxgi$~A" w))
               (incf bad) (format t "FAIL: ~A slot ~D: ~A, Wine's ~A~%" what i name w))
             (unless (win32-find-export "dxgi.dll" name)
               (incf bad) (format t "FAIL: ~A slot ~D: ~A is no dxgi.dll export~%" what i name)))
    bad))

(let* ((object '("QueryInterface" "AddRef" "Release" "Object$SetPrivateData" "Object$SetPrivateDataInterface"
                 "Object$GetPrivateData" "Object$GetParent"))
       (factory (append object
                        (mapcar (lambda (m) (concatenate 'string "Factory$" m))
                                '("EnumAdapters" "MakeWindowAssociation" "GetWindowAssociation" "CreateSwapChain"
                                  "CreateSoftwareAdapter" "EnumAdapters1" "IsCurrent" "IsWindowedStereoEnabled"
                                  "CreateSwapChainForHwnd" "CreateSwapChainForCoreWindow" "GetSharedResourceAdapterLuid"
                                  "RegisterStereoStatusWindow" "RegisterStereoStatusEvent" "UnregisterStereoStatus"
                                  "RegisterOcclusionStatusWindow" "RegisterOcclusionStatusEvent"
                                  "UnregisterOcclusionStatus" "CreateSwapChainForComposition" "GetCreationFlags"
                                  "EnumAdapterByLuid" "EnumWarpAdapter" "CheckFeatureSupport"
                                  "EnumAdapterByGpuPreference" "RegisterAdaptersChangedEvent"
                                  "UnregisterAdaptersChangedEvent"))))
       (adapter (append object
                        (mapcar (lambda (m) (concatenate 'string "Adapter$" m))
                                '("EnumOutputs" "GetDesc" "CheckInterfaceSupport" "GetDesc1" "GetDesc2"
                                  "RegisterHardwareContentProtectionTeardownStatusEvent"
                                  "UnregisterHardwareContentProtectionTeardownStatus" "QueryVideoMemoryInfo"
                                  "SetVideoMemoryReservation" "RegisterVideoMemoryBudgetChangeNotificationEvent"
                                  "UnregisterVideoMemoryBudgetChangeNotification" "GetDesc3")))))
  (let ((bad (+ (vt-check "IDXGIFactory7" #'d3-vt-factory factory)
                (vt-check "IDXGIAdapter4" #'d3-vt-adapter adapter))))
    (if (= bad 0)
        (format t "PASS: DXGI vtables, ~D and ~D slots~%" (length factory) (length adapter))
        (format t "FAIL: ~D~%" bad))))
