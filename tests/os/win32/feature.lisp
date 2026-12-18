;;;; feature.lisp - win32_feature: ID3D12Device::CheckFeatureSupport's OPTIONS and OPTIONS5 on fl12_0.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; D3D12_FEATURE_D3D12_OPTIONS (0) is 60 bytes and D3D12_FEATURE_D3D12_OPTIONS5 (27) 12 ([WINE1123]
;;;; include/d3d12.idl); another size is E_INVALIDARG (vkd3d's d3d12_device_CheckFeatureSupport). The answers are
;;;; the fl12_0 model's (src/isa/dx12/model/fl12_0.lisp, [MSD3D12OPT], [MSD3D12FL]): before the change these
;;;; features were refused with E_NOTIMPL, and Unity's player stopped at its device.

(in-package :os.win32)

(defvar *ft-fail* 0)
(defun ft-check (what got want)
  (unless (eql got want)
    (incf *ft-fail*)
    (format t "FAIL: ~A: ~S, not ~S~%" what got want)))

(defun ft-word (base i) (gethash (+ base (* 4 i)) *ft-mem* :none))

;; OPTIONS: the fifteen words, every one written
(dotimes (i 15) (setf (gethash (+ #x1000 (* 4 i)) *ft-mem*) #xEEEEEEEE))
(ft-check "options hr" (d3-feature-options #x1000 60) 0)
(ft-check "DoublePrecisionFloatShaderOps" (ft-word #x1000 0) 0)
(ft-check "OutputMergerLogicOp (12_0 >= 11_1)" (ft-word #x1000 1) 1)
(ft-check "MinPrecisionSupport" (ft-word #x1000 2) 0)
(ft-check "TiledResourcesTier" (ft-word #x1000 3) 2)
(ft-check "ResourceBindingTier" (ft-word #x1000 4) 2)
(ft-check "PSSpecifiedStencilRefSupported" (ft-word #x1000 5) 0)
(ft-check "TypedUAVLoadAdditionalFormats" (ft-word #x1000 6) 1)
(ft-check "ROVsSupported" (ft-word #x1000 7) 0)
(ft-check "ConservativeRasterizationTier" (ft-word #x1000 8) 0)
(ft-check "MaxGPUVirtualAddressBitsPerResource" (ft-word #x1000 9) 40)
(ft-check "StandardSwizzle64KBSupported" (ft-word #x1000 10) 0)
(ft-check "CrossNodeSharingTier" (ft-word #x1000 11) 0)
(ft-check "CrossAdapterRowMajorTextureSupported" (ft-word #x1000 12) 0)
(ft-check "VPAndRTArrayIndex..." (ft-word #x1000 13) 0)
(ft-check "ResourceHeapTier" (ft-word #x1000 14) 1)
(ft-check "options size 59" (d3-feature-options #x1000 59) +hr-e-invalidarg+)
(ft-check "options null" (d3-feature-options 0 60) +hr-e-invalidarg+)

;; OPTIONS5: no raytracing on fl12_0
(dotimes (i 3) (setf (gethash (+ #x2000 (* 4 i)) *ft-mem*) #xEEEEEEEE))
(ft-check "options5 hr" (d3-feature-options5 #x2000 12) 0)
(ft-check "SRVOnlyTiledResourceTier3" (ft-word #x2000 0) 0)
(ft-check "RenderPassesTier" (ft-word #x2000 1) 0)
(ft-check "RaytracingTier" (ft-word #x2000 2) 0)
(ft-check "options5 size 16" (d3-feature-options5 #x2000 16) +hr-e-invalidarg+)

(if (= *ft-fail* 0) (format t "PASS: feature support~%") (format t "~D failed~%" *ft-fail*))
