;;;; d3dpso.lisp - pipeline state objects: records of their descriptions and shader bytecode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A pipeline state (ID3D12PipelineState) is an object of kind +d3-k-pso+ (d3dobj.lisp) whose payload is its record: a
;;;; block of the title's memory that the bridge owns (d3-alloc), +pso-size+ bytes, laid out by the constants below. The
;;;; record holds the root signature object with a reference held, a copy of each shader's bytecode, a copy of the input
;;;; elements with their semantic names, and the blend, rasterizer and depth-stencil states as the guest structs. Nothing
;;;; in the record points into the title's memory, which the title may free after the call.
;;;;
;;;; Facts: vkd3d's rules (libs/vkd3d/libs/vkd3d/state.c and device.c, [WINE1123]) and the struct layouts of
;;;; include/d3d12.idl ([WINE1123]); each is cited above its form. The shader bytecode is NOT translated here: no DXBC is
;;;; parsed and no shader is compiled, so a draw or a dispatch that needs the state stays refused where it is called.
;;;;
;;;; Refusals (counted and named once, d3dobj.lisp 600..613): a StreamOutput with entries; no root signature (the RTS0 of
;;;; the shader is not parsed here); a sample count above one; a render target, DSV or input format with no element size
;;;; in lib.surface; a depth bounds test; a view instancing subobject; a bytecode above one chunk; a semantic name of 256
;;;; bytes or more. The cached blob is copied by vkd3d and not read in state.c: it is noted and not used.

(in-package :os.win32)

;; the kinds of a pipeline state (the record's word +pso-kind+)
(defconstant +pso-graphics+ 0)
(defconstant +pso-compute+ 1)

;; the record: 64-bit words unless a width is given; the 32-bit fields are copied into zeroed words. The offsets are
;; xspe's own; the guest structs are copied whole (the sizes are the x64 layout of [WINE1123] include/d3d12.idl,
;; computed from its field order *(unverified: computed by hand, not read from a compiler)*)
(defconstant +pso-kind+ 0)
(defconstant +pso-root+ 8)        ; the root signature object, a reference held (0: none)
(defconstant +pso-node+ 16)       ; NodeMask (32 bits)
(defconstant +pso-flags+ 24)      ; Flags (32 bits)
(defconstant +pso-smask+ 32)      ; SampleMask (32 bits)
(defconstant +pso-topo+ 40)       ; PrimitiveTopologyType (32 bits)
(defconstant +pso-strip+ 48)      ; IBStripCutValue (32 bits)
(defconstant +pso-nrt+ 56)        ; NumRenderTargets (32 bits)
(defconstant +pso-rtv+ 64)        ; RTVFormats: 8 DXGI formats of 32 bits, 32 bytes
(defconstant +pso-dsv+ 96)        ; DSVFormat (32 bits)
(defconstant +pso-sc+ 104)        ; SampleDesc: Count, then Quality (32 bits each)
(defconstant +pso-nelem+ 112)     ; the input elements kept: at most 32 (32 bits)
(defconstant +pso-elems+ 120)     ; the input elements: a copy of 32 bytes each, the semantic names copied
(defconstant +pso-soent+ 128)     ; StreamOutput NumEntries (32 bits)
(defconstant +pso-stage+ 136)     ; the shaders, 16 bytes each (pointer, length): VS PS DS HS GS CS
(defconstant +pso-blend+ 232)     ; D3D12_BLEND_DESC: 328 bytes (the guest struct)
(defconstant +pso-raster+ 560)    ; D3D12_RASTERIZER_DESC: 44 bytes (the guest struct)
(defconstant +pso-ds+ 608)        ; D3D12_DEPTH_STENCIL_DESC1: 56 bytes; a DEPTH_STENCIL desc leaves its last word 0
(defconstant +pso-size+ 672)

;; [WINE1123] include/d3d12.idl, ID3D12PipelineState: the IID 765a30f3-f624-4c6f-a828-ace948622445 (the QueryInterface
;; of a pipeline state gives it; the other interfaces are IUnknown's, as d3dobj.lisp's d3-accepts)

; xspe's own: the checks run in order, the first HRESULT that is not 0 stops them (the rest are not run)
(defmacro pso-seq (&rest forms)
  "the checks FORMS in order: the first HRESULT that is not 0 is the value, else 0"
  (if (null (cdr forms))
      (car forms)
      `(let ((pso-h ,(car forms)))
         (declare (type u64 pso-h))
         (if (/= pso-h 0) pso-h (pso-seq ,@(cdr forms))))))

; xspe's own: a 64-bit word of the record R at OFF (little-endian)
(defun pso-word (r off)
  "the 64-bit word at R + OFF"
  (declare (type u64 r off))
  (mem-read 64 (+ r off) :le))

; xspe's own: the 32-bit colour format of render target I of the record R (the 8 formats at +pso-rtv+)
(defun pso-rtv (r i)
  "the DXGI format of render target I (0..7) of the record R"
  (declare (type u64 r i))
  (mem-read 32 (+ r +pso-rtv+ (* 4 i)) :le))

; xspe's own: the bytes before the NUL at P, LIMIT when there is none before LIMIT
(defun pso-strlen (p limit)
  "the bytes before the NUL at P, LIMIT when none comes before LIMIT bytes"
  (declare (type u64 p limit))
  (let ((n 0))
    (declare (type u64 n))
    (loop while (and (< n limit) (/= (mem-read 8 (+ p n)) 0)) do
      (setq n (+ n 1)))
    n))

;;; ---- the record: made zeroed, filled from a graphics, compute or stream description -----------------------------

; xspe's own: a zeroed record of the bridge's memory (d3-alloc: 16-byte aligned, a chunk at most) -> its address, 0 if none
(defun pso-record ()
  "a zeroed record of +pso-size+ bytes -> its address, 0 when the bridge has no room"
  (let ((r (d3-alloc +pso-size+)))
    (declare (type u64 r))
    (when (/= r 0) (guest-zero r +pso-size+))
    r))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_graphics_desc: the desc's fields are copied
; (the record is zeroed first, as the memset of vkd3d); the offsets are those of D3D12_GRAPHICS_PIPELINE_STATE_DESC in
; [WINE1123] include/d3d12.idl: pRootSignature 0, VS 8, PS 24, DS 40, HS 56, GS 72, StreamOutput 88 (NumEntries 96),
; BlendState 120, SampleMask 448, RasterizerState 452, DepthStencilState 496 (52 bytes), InputLayout 552 (NumElements
; 560), IBStripCutValue 568, PrimitiveTopologyType 572, NumRenderTargets 576, RTVFormats 580, DSVFormat 612, SampleDesc
; 616, NodeMask 624, CachedPSO 632, Flags 648 *(unverified: computed by hand, see the layout above)*
(defun pso-fill-graphics (r desc)
  "the record R from the graphics description DESC (the title's memory)"
  (declare (type u64 r desc))
  (mem-write 64 (+ r +pso-kind+) +pso-graphics+ :le)
  (guest-move (+ r +pso-root+) desc 8)
  (guest-move (+ r +pso-stage+) (+ desc 8) 80)
  (guest-move (+ r +pso-soent+) (+ desc 96) 4)
  (guest-move (+ r +pso-blend+) (+ desc 120) 328)
  (guest-move (+ r +pso-smask+) (+ desc 448) 4)
  (guest-move (+ r +pso-raster+) (+ desc 452) 44)
  (guest-move (+ r +pso-ds+) (+ desc 496) 52)
  (guest-move (+ r +pso-elems+) (+ desc 552) 8)
  (guest-move (+ r +pso-nelem+) (+ desc 560) 4)
  (guest-move (+ r +pso-strip+) (+ desc 568) 4)
  (guest-move (+ r +pso-topo+) (+ desc 572) 4)
  (guest-move (+ r +pso-nrt+) (+ desc 576) 4)
  (guest-move (+ r +pso-rtv+) (+ desc 580) 32)
  (guest-move (+ r +pso-dsv+) (+ desc 612) 4)
  (guest-move (+ r +pso-sc+) (+ desc 616) 8)
  (guest-move (+ r +pso-node+) (+ desc 624) 4)
  (guest-move (+ r +pso-flags+) (+ desc 648) 4)
  (pso-cached (pso-word desc 632))
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_compute_desc: the fields copied; the offsets of
; D3D12_COMPUTE_PIPELINE_STATE_DESC in [WINE1123] include/d3d12.idl: pRootSignature 0, CS 8, NodeMask 24, CachedPSO 32,
; Flags 48 *(unverified: computed by hand)*
(defun pso-fill-compute (r desc)
  "the record R from the compute description DESC (the title's memory)"
  (declare (type u64 r desc))
  (mem-write 64 (+ r +pso-kind+) +pso-compute+ :le)
  (guest-move (+ r +pso-root+) desc 8)
  (guest-move (+ r +pso-stage+ 80) (+ desc 8) 16)
  (guest-move (+ r +pso-node+) (+ desc 24) 4)
  (pso-cached (pso-word desc 32))
  (guest-move (+ r +pso-flags+) (+ desc 48) 4)
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_stream_desc: a cached blob is copied into the
; desc and not read in state.c (the three uses of cached_pso there are copies); the record does not keep it
(defun pso-cached (p)
  "a cached pipeline state blob at P (0: none): vkd3d copies it and does not read it, so it is noted and not used"
  (declare (type u64 p))
  (when (/= p 0)
    (d3-note +d3-i-pso-cache+ "d3d12: a pipeline state's cached blob is noted and not read (vkd3d copies it, state.c, and does not read it)"))
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_init_pipeline_state_desc: the defaults of a stream (the states it leaves
; out): DepthEnable TRUE, DepthWriteMask ALL, DepthFunc LESS, both stencil masks 0FFh, the stencil operations KEEP and
; the function ALWAYS, FillMode SOLID, CullMode BACK, DepthClipEnable TRUE, the write mask ALL (0Fh), Count 1, the mask
; 0FFFFFFFFh. The offsets of the depth-stencil fields are those of D3D12_DEPTH_STENCIL_DESC1 ([WINE1123] include/d3d12.idl)
(defun pso-stream-defaults (r)
  "the defaults of vkd3d's stream description in the zeroed record R"
  (declare (type u64 r))
  (let ((ds (+ r +pso-ds+)))
    (declare (type u64 ds))
    (mem-write 32 ds 1 :le)
    (mem-write 32 (+ ds 4) 1 :le)
    (mem-write 32 (+ ds 8) 2 :le)
    (mem-write 8 (+ ds 16) 255)
    (mem-write 8 (+ ds 17) 255)
    (mem-write 32 (+ ds 20) 1 :le)
    (mem-write 32 (+ ds 24) 1 :le)
    (mem-write 32 (+ ds 28) 1 :le)
    (mem-write 32 (+ ds 32) 8 :le)
    (mem-write 32 (+ ds 36) 1 :le)
    (mem-write 32 (+ ds 40) 1 :le)
    (mem-write 32 (+ ds 44) 1 :le)
    (mem-write 32 (+ ds 48) 8 :le)
    (mem-write 32 (+ ds 52) 0 :le))
  (mem-write 32 (+ r +pso-raster+) 3 :le)
  (mem-write 32 (+ r +pso-raster+ 4) 3 :le)
  (mem-write 32 (+ r +pso-raster+ 24) 1 :le)
  (mem-write 8 (+ r +pso-blend+ 44) 15)
  (mem-write 64 (+ r +pso-smask+) #xFFFFFFFF :le)
  (mem-write 32 (+ r +pso-sc+) 1 :le)
  nil)

; xspe's own: the size of stream subobject TY (vkd3d's subobject_info, [WINE1123] libs/vkd3d/libs/vkd3d/state.c, the
; sizes of the d3d12.idl structs); 0 for a type the bridge does not decode (the view instancing, refused)
(defun pso-sub-size (ty)
  "the size in bytes of the stream subobject TY (0: not decoded here)"
  (declare (type u64 ty))
  (cond ((= ty 0) 8)
        ((<= 1 ty 6) 16)
        ((= ty 7) 32)
        ((= ty 8) 328)
        ((= ty 9) 4)
        ((= ty 10) 44)
        ((= ty 11) 52)
        ((= ty 12) 16)
        ((= ty 13) 4)
        ((= ty 14) 4)
        ((= ty 15) 36)
        ((= ty 16) 4)
        ((= ty 17) 8)
        ((= ty 18) 4)
        ((= ty 19) 16)
        ((= ty 20) 4)
        ((= ty 21) 56)
        ((or (= ty 24) (= ty 25)) 16)
        (t 0)))

; xspe's own: the alignment of stream subobject TY (the pointer-holding ones are 8, the rest 4, as their C types)
(defun pso-sub-align (ty)
  "the alignment of the stream subobject TY: 8 for a pointer, else 4"
  (declare (type u64 ty))
  (if (or (= ty 0) (<= 1 ty 7) (= ty 12) (= ty 19) (= ty 22) (= ty 24) (= ty 25)) 8 4))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_stream_desc: the subobject TY copied to its
; field of the desc (the same offsets as the record); the view instancing is refused (its size is not described here),
; and an amplification or mesh shader with a length is E_INVALIDARG (vkd3d: "not supported")
(defun pso-sub-store (r ty src)
  "the subobject of type TY at SRC copied into the record R -> the HRESULT (0 when stored)"
  (declare (type u64 r ty src))
  (cond ((= ty 0) (guest-move (+ r +pso-root+) src 8) 0)
        ((<= 1 ty 6) (guest-move (+ r +pso-stage+ (* 16 (- ty 1))) src 16) 0)
        ((= ty 7) (guest-move (+ r +pso-soent+) (+ src 8) 4) 0)
        ((= ty 8) (guest-move (+ r +pso-blend+) src 328) 0)
        ((= ty 9) (guest-move (+ r +pso-smask+) src 4) 0)
        ((= ty 10) (guest-move (+ r +pso-raster+) src 44) 0)
        ((= ty 11) (guest-move (+ r +pso-ds+) src 52) 0)
        ((= ty 12) (guest-move (+ r +pso-elems+) src 8) (guest-move (+ r +pso-nelem+) (+ src 8) 4) 0)
        ((= ty 13) (guest-move (+ r +pso-strip+) src 4) 0)
        ((= ty 14) (guest-move (+ r +pso-topo+) src 4) 0)
        ((= ty 15) (guest-move (+ r +pso-nrt+) src 4) (guest-move (+ r +pso-rtv+) (+ src 4) 32) 0)
        ((= ty 16) (guest-move (+ r +pso-dsv+) src 4) 0)
        ((= ty 17) (guest-move (+ r +pso-sc+) src 8) 0)
        ((= ty 18) (guest-move (+ r +pso-node+) src 4) 0)
        ((= ty 19) (pso-cached (pso-word src 0)) 0)
        ((= ty 20) (guest-move (+ r +pso-flags+) src 4) 0)
        ((= ty 21) (guest-move (+ r +pso-ds+) src 56) 0)
        ((= ty 22) (d3-refuse +d3-i-pso-view+ "d3d12: a pipeline state stream with a view instancing subobject is refused (E_NOTIMPL): the view instancing is not described" +hr-e-notimpl+))
        ((or (= ty 24) (= ty 25))
         (if (/= (pso-word src 8) 0) +hr-e-invalidarg+ 0))
        (t +hr-e-invalidarg+)))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_stream_desc: the subobjects of the stream, each
; aligned to its type, the type a 32-bit enum at the start of each packet; an unknown type (0x17 and from 0x1A on), a
; duplicate, or a subobject past the end is E_INVALIDARG; the packets are aligned to the size of a pointer (align 8)
(defun pso-decode (r size stream)
  "the subobjects of the stream (SIZE bytes at STREAM) into the record R -> the HRESULT"
  (declare (type u64 r size stream))
  (let ((i 0) (seen 0) (h 0))
    (declare (type u64 i seen h))
    (loop while (and (= h 0) (< i size)) do
      (let ((ty (if (< (- size i) 4) 26 (mem-read 32 (+ stream i) :le))))
        (declare (type u64 ty))
        (if (or (>= ty 26) (= ty 23))
            (setq h +hr-e-invalidarg+)
            (let* ((start (align-up 4 (pso-sub-align ty)))
                   (sz (pso-sub-size ty))
                   (bit (ash 1 ty)))
              (declare (type u64 start sz bit))
              (cond ((/= (logand seen bit) 0) (setq h +hr-e-invalidarg+))
                    ((> (+ start sz) (- size i)) (setq h +hr-e-invalidarg+))
                    (t (setq seen (logior seen bit))
                       (setq h (pso-sub-store r ty (+ stream i start)))
                       (setq i (+ i (align-up (+ start sz) 8)))))))))
    h))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, pipeline_state_desc_from_d3d12_stream_desc: the bind point is graphics when the
; VS has a bytecode and a length, compute when the CS has them; both, or neither, is E_INVALIDARG; a stage with no length
; is not a stage (the bridge drops its pointer here, a choice that vkd3d's deduction makes in the same cases)
(defun pso-deduce (r)
  "the kind of a stream's record R from its VS and CS, the stages without a pointer and a length cleared -> the HRESULT"
  (declare (type u64 r))
  (let* ((vs (and (/= (pso-word r +pso-stage+) 0) (/= (pso-word r (+ +pso-stage+ 8)) 0)))
         (cs (and (/= (pso-word r +pso-stage+) 0) (/= (pso-word r (+ +pso-stage+ 80)) 0))))
    (cond ((and (not vs) (not cs)) +hr-e-invalidarg+)
          ((and vs cs) +hr-e-invalidarg+)
          (t (dotimes (s 6)
               (let ((slot (+ r +pso-stage+ (* 16 s))))
                 (declare (type u64 slot))
                 (when (or (= (mem-read 64 slot :le) 0) (= (mem-read 64 (+ slot 8) :le) 0))
                   (mem-write 64 slot 0 :le)
                   (mem-write 64 (+ slot 8) 0 :le))))
             (mem-write 64 (+ r +pso-kind+) (if vs +pso-graphics+ +pso-compute+) :le)
             0))))

;;; ---- the checks: vkd3d's validation, and the refusals of what the bridge does not describe ---------------------

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_graphics: an inactive render target (index from
; NumRenderTargets to 8) must have DXGI_FORMAT_UNKNOWN, else E_INVALIDARG; a count above 8 is FIXME and clamped (the
; extra formats ignored)
(defun pso-check-inactive (r)
  "the inactive render targets' formats are UNKNOWN (0); a count above 8 is noted and clamped -> the HRESULT"
  (declare (type u64 r))
  (let* ((nrt (pso-word r +pso-nrt+))
         (i (if (> nrt 8) 8 nrt))
         (h 0))
    (declare (type u64 nrt i h))
    (when (> nrt 8)
      (d3-note +d3-i-pso-rts+ "d3d12: a pipeline state with more than 8 render targets: the extra formats are ignored (vkd3d FIXME)"))
    (loop while (and (= h 0) (< i 8)) do
      (when (/= (pso-rtv r i) 0) (setq h +hr-e-invalidarg+))
      (setq i (+ i 1)))
    h))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_graphics: the root signature of the desc is used;
; a null one falls to the shader's embedded RTS0, which this bridge does not parse (refused, E_NOTIMPL); an object that is
; no root signature is E_INVALIDARG (a choice: vkd3d's unsafe_impl_from_ID3D12RootSignature takes it as it is)
(defun pso-check-root (r)
  "the root signature: null is refused, and an object of another kind is E_INVALIDARG"
  (declare (type u64 r))
  (let ((root (pso-word r +pso-root+)))
    (declare (type u64 root))
    (cond ((= root 0)
           (d3-refuse +d3-i-pso-root+ "d3d12: a pipeline state without a root signature is refused (E_NOTIMPL): the root signature embedded in the shader (RTS0) is not parsed here" +hr-e-notimpl+))
          ((/= (d3-kind-of root) +d3-k-rootsig+)
           (d3-refuse +d3-i-badobj+ "d3d12: a pipeline state's root signature is no root signature object (refused)" +hr-e-invalidarg+))
          (t 0))))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_graphics: the blend checks per render target: a
; format with no element size here is refused (the format table of lib.surface); IndependentBlendEnable with LogicOpEnable
; of the target, and BlendEnable with LogicOpEnable, are E_INVALIDARG. The blend's offsets: BOOL AlphaToCoverageEnable 0,
; IndependentBlendEnable 4, RenderTarget 8 (40 bytes each: BlendEnable 0, LogicOpEnable 4) [WINE1123] include/d3d12.idl
(defun pso-check-targets (r)
  "the render targets' formats and blend states -> the HRESULT"
  (declare (type u64 r))
  (let* ((nrt (pso-word r +pso-nrt+))
         (rtc (if (> nrt 8) 8 nrt))
         (ind (mem-read 32 (+ r +pso-blend+ 4) :le))
         (i 0)
         (h 0))
    (declare (type u64 nrt rtc ind i h))
    (loop while (and (= h 0) (< i rtc)) do
      (let* ((f (pso-rtv r i))
             (j (if (/= ind 0) i 0))
             (rtd (+ r +pso-blend+ 8 (* 40 j)))
             (be (mem-read 32 rtd :le))
             (lo (mem-read 32 (+ rtd 4) :le)))
        (declare (type u64 f j rtd be lo))
        (cond ((and (/= f 0) (= (lib.surface:dxgi-element-bytes f) 0))
               (setq h (d3-refuse +d3-i-pso-rtfmt+ "d3d12: a pipeline state's render target format has no element size in the bridge's table (refused)" +hr-e-notimpl+)))
              ((and (/= ind 0) (/= lo 0)) (setq h +hr-e-invalidarg+))
              ((and (/= be 0) (/= lo 0)) (setq h +hr-e-invalidarg+))
              (t nil)))
      (setq i (+ i 1)))
    h))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_graphics: a DSV format with no element size here is
; refused; a sample count above one is refused (no multisample pipeline is described); a depth bounds test is refused
; (its device feature is not reported here); a StreamOutput with entries is refused (its declaration is not copied)
(defun pso-check-desc (r)
  "the DSV format, the sample count, the depth bounds and the stream output of the record R -> the HRESULT"
  (declare (type u64 r))
  (let ((dsv (mem-read 32 (+ r +pso-dsv+) :le)))
    (declare (type u64 dsv))
    (cond ((and (/= dsv 0) (= (lib.surface:dxgi-element-bytes dsv) 0))
           (d3-refuse +d3-i-pso-dsvfmt+ "d3d12: a pipeline state's DSV format has no element size in the bridge's table (refused)" +hr-e-notimpl+))
          ((/= (mem-read 32 (+ r +pso-sc+) :le) 1)
           (d3-refuse +d3-i-pso-msaa+ "d3d12: a pipeline state with a sample count above one is refused (E_NOTIMPL): no multisample pipeline is described" +hr-e-notimpl+))
          ((/= (mem-read 32 (+ r +pso-ds+ 52) :le) 0)
           (d3-refuse +d3-i-pso-bounds+ "d3d12: a pipeline state with a depth bounds test is refused (E_NOTIMPL): the device feature is not described" +hr-e-notimpl+))
          ((/= (pso-word r +pso-soent+) 0)
           (d3-refuse +d3-i-pso-so+ "d3d12: a pipeline state with a StreamOutput is refused (E_NOTIMPL): the declaration is not copied here" +hr-e-notimpl+))
          (t 0))))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, compute_input_layout_offsets: more than 32 elements is FIXME (the extras are
; ignored, kept here to 32, noted); a slot of 32 or more, or a format vkd3d does not know, is E_INVALIDARG; a format with
; no element size here is refused. The element's offsets (32 bytes): SemanticName 0, SemanticIndex 8, Format 12,
; InputSlot 16, AlignedByteOffset 20, InputSlotClass 24, InstanceDataStepRate 28 [WINE1123] include/d3d12.idl
(defun pso-check-elem (e)
  "one input element at E (the title's memory): its name, its slot and its format -> the HRESULT"
  (declare (type u64 e))
  (let ((name (mem-read 64 e :le))
        (slot (mem-read 32 (+ e 16) :le))
        (fmt (mem-read 32 (+ e 12) :le)))
    (declare (type u64 name slot fmt))
    (cond ((= name 0) +hr-e-invalidarg+)
          ((>= (pso-strlen name 256) 256)
           (d3-refuse +d3-i-pso-name+ "d3d12: an input element's semantic name of 256 bytes or more is refused (E_NOTIMPL)" +hr-e-notimpl+))
          ((>= slot 32) +hr-e-invalidarg+)
          ((= (lib.surface:dxgi-element-bytes fmt) 0)
           (d3-refuse +d3-i-pso-ilfmt+ "d3d12: an input element's format has no element size in the bridge's table (refused)" +hr-e-notimpl+))
          (t 0))))

(defun pso-check-layout (r)
  "the input layout of the record R: clamped to 32 elements (noted), each element checked -> the HRESULT"
  (declare (type u64 r))
  (let* ((n (pso-word r +pso-nelem+))
         (elems (pso-word r +pso-elems+))
         (i 0)
         (h 0))
    (declare (type u64 n elems i h))
    (when (> n 32)
      (d3-note +d3-i-pso-elems+ "d3d12: a pipeline state with more than 32 input elements: the extra elements are ignored (vkd3d FIXME)")
      (setq n 32)
      (mem-write 64 (+ r +pso-nelem+) 32 :le))
    (cond ((and (> n 0) (= elems 0)) (setq h +hr-e-invalidarg+))
          (t (loop while (and (= h 0) (< i n)) do
               (setq h (pso-check-elem (+ elems (* 32 i))))
               (setq i (+ i 1)))))
    h))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_graphics: a graphics state's root and attachments
; are checked in vkd3d's order; the depth-stencil and the stream output last (xspe's order of the refusals)
(defun pso-check-graphics (r)
  "the checks of a graphics record R, in order -> the HRESULT"
  (declare (type u64 r))
  (pso-seq (pso-check-inactive r) (pso-check-root r) (pso-check-targets r) (pso-check-desc r) (pso-check-layout r)))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_init_compute: the root, then the CS; a null CS (or a CS of
; length 0) is refused as vkd3d refuses it: E_INVALIDARG *(unverified: vkd3d_scan_dxbc's result for a null code is not in
; the tree, the HRESULT is the one its parser error maps to in libs/vkd3d-common/error.c)*
(defun pso-check-cs (r)
  "the compute shader of the record R has a bytecode and a length -> the HRESULT"
  (declare (type u64 r))
  (if (or (= (pso-word r (+ +pso-stage+ 80)) 0) (= (pso-word r (+ +pso-stage+ 88)) 0))
      +hr-e-invalidarg+
      0))

(defun pso-check-compute (r)
  "the checks of a compute record R: the root signature, then the CS -> the HRESULT"
  (declare (type u64 r))
  (pso-seq (pso-check-root r) (pso-check-cs r)))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_pipeline_state_scan_shader and create_shader_stage: a stage with a
; pointer is scanned, so a length of 0 is an error there *(unverified: the HRESULT is E_INVALIDARG here, a choice of
; this bridge, as the scan's code is not in the tree)*; a bytecode above one chunk (64 KiB) is refused, its copy has no room
(defun pso-check-shaders (r)
  "the shaders of the record R: a pointer with a length, and a length of at most one chunk -> the HRESULT"
  (declare (type u64 r))
  (let ((s 0) (h 0))
    (declare (type u64 s h))
    (loop while (and (= h 0) (< s 6)) do
      (let ((p (pso-word r (+ +pso-stage+ (* 16 s))))
            (n (pso-word r (+ +pso-stage+ (* 16 s) 8))))
        (declare (type u64 p n))
        (cond ((= p 0) nil)
              ((= n 0) (setq h +hr-e-invalidarg+))
              ((> n +d3-chunk+)
               (setq h (d3-refuse +d3-i-pso-bytes+ "d3d12: a pipeline state's shader bytecode of more than 64 KiB is not copied here (refused)" +hr-e-outofmemory+)))
              (t nil)))
      (setq s (+ s 1)))
    h))

; xspe's own: the checks of a record: its kind's checks, then the shaders
(defun pso-check (r)
  "the checks of the record R (its kind, then its shaders) -> the HRESULT (0 when it is a state the bridge can keep)"
  (declare (type u64 r))
  (if (= (pso-word r +pso-kind+) +pso-graphics+)
      (pso-seq (pso-check-graphics r) (pso-check-shaders r))
      (pso-seq (pso-check-compute r) (pso-check-shaders r))))

;;; ---- the copies the record owns: each shader's bytecode, the input elements and their names -----------------

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_root_signature_create and d3d12_pipeline_state_init_graphics: the
; root signature is referenced by the state (vkd3d holds it and releases it with the state): one AddRef here
; xspe's own: each shader's bytecode is copied into its own block (d3-alloc), its pointer and length replaced
(defun pso-own-stages (r)
  "each present shader's bytecode copied into a block the record owns -> the HRESULT"
  (declare (type u64 r))
  (let ((s 0) (h 0))
    (declare (type u64 s h))
    (loop while (and (= h 0) (< s 6)) do
      (let* ((slot (+ r +pso-stage+ (* 16 s)))
             (p (mem-read 64 slot :le))
             (n (mem-read 64 (+ slot 8) :le)))
        (declare (type u64 slot p n))
        (when (/= p 0)
          (let ((b (d3-alloc n)))
            (declare (type u64 b))
            (if (= b 0)
                (setq h +hr-e-outofmemory+)
                (progn (guest-move b p n)
                       (mem-write 64 slot b :le))))))
      (setq s (+ s 1)))
    h))

; xspe's own: the input elements copied (32 bytes each, the first 32) and each semantic name copied into a block of its own
(defun pso-own-layout (r)
  "the input elements of the record R copied, their names copied, the element pointers replaced -> the HRESULT"
  (declare (type u64 r))
  (let* ((n (pso-word r +pso-nelem+))
         (src (pso-word r +pso-elems+))
         (blk 0)
         (i 0)
         (h 0))
    (declare (type u64 n src blk i h))
    (when (> n 0)
      (setq blk (d3-alloc (* 32 n)))
      (if (= blk 0)
          (setq h +hr-e-outofmemory+)
          (progn
            (guest-move blk src (* 32 n))
            (loop while (and (= h 0) (< i n)) do
              (let* ((e (+ blk (* 32 i)))
                     (name (mem-read 64 e :le))
                     (len (pso-strlen name 256))
                     (nb (d3-alloc (+ len 1))))
                (declare (type u64 e name len nb))
                (if (= nb 0)
                    (setq h +hr-e-outofmemory+)
                    (progn (guest-move nb name (+ len 1))
                           (mem-write 64 e nb :le))))
              (setq i (+ i 1)))
            (mem-write 64 (+ r +pso-elems+) blk :le))))
    h))

; xspe's own: the copies the record owns, and the reference to its root signature (AddRef, d3dobj.lisp d3-addref)
(defun pso-own (r)
  "the record R's copies (shaders, input layout) and its root signature's reference -> the HRESULT"
  (declare (type u64 r))
  (pso-seq (pso-own-stages r) (pso-own-layout r)
           (progn (d3-addref (pso-word r +pso-root+)) 0)))

;;; ---- the objects: the record made into an object, its QueryInterface, the three device calls -------------------

; xspe's own: the QueryInterface of a pipeline state O: its own IID (the uuid of ID3D12PipelineState, [WINE1123]
; include/d3d12.idl) or IUnknown (d3-qi, d3dobj.lisp); d3-qi alone does not accept the IID (d3-accepts has no pipeline kind)
(defun pso-out (o riid pp)
  "the pipeline state O written to PP for RIID (a reference counted), else the refusal of d3-qi"
  (declare (type u64 o riid pp))
  (cond ((= riid 0) (d3-qi o riid pp))
        ((d3-guid-is riid "765a30f3-f624-4c6f-a828-ace948622445")
         (d3-put pp o)
         (d3-addref o)
         0)
        (t (d3-qi o riid pp))))

; xspe's own: the record R made into an object of the pipeline kind (its payload is the record) and QueryInterface'd
(defun pso-make (r riid pp)
  "the checks and the copies of the record R, then the object for RIID -> the HRESULT (PP written when it is S_OK)"
  (declare (type u64 r riid pp))
  (let ((hr (pso-seq (pso-check r) (pso-own r))))
    (declare (type u64 hr))
    (if (/= hr 0)
        (progn (d3-put pp 0) hr)
        (let ((o (d3-new +d3-k-pso+ r 0)))
          (declare (type u64 o))
          (if (= o 0)
              (progn (d3-put pp 0) +hr-e-outofmemory+)
              (pso-out o riid pp))))))

; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateGraphicsPipelineState: the description is read, the state
; made by d3d12_pipeline_state_create_graphics and returned for RIID; a null description is E_INVALIDARG (a choice: vkd3d
; reads it). The shader bytecode is not translated here: a draw with this state stays refused where it is called.
(defun d3-pso-graphics (this desc riid pp)
  "ID3D12Device::CreateGraphicsPipelineState (vtable slot 10): a graphics state from DESC -> the HRESULT"
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateGraphicsPipelineState on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let ((r (pso-record)))
             (declare (type u64 r))
             (if (= r 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (progn (pso-fill-graphics r desc)
                        (pso-make r riid pp)))))))

; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateComputePipelineState: as the graphics state, from the compute
; description (d3d12_pipeline_state_create_compute, state.c). The bytecode is not translated here.
(defun d3-pso-compute (this desc riid pp)
  "ID3D12Device::CreateComputePipelineState (vtable slot 11): a compute state from DESC -> the HRESULT"
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateComputePipelineState on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let ((r (pso-record)))
             (declare (type u64 r))
             (if (= r 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (progn (pso-fill-compute r desc)
                        (pso-make r riid pp)))))))

; [WINE1123] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreatePipelineState (ID3D12Device2, not in the device vtable of
; d3dvt.lisp: this function has no slot yet): the stream of subobjects (d3d12_pipeline_state_create, state.c)
(defun d3-pso-stream (this desc riid pp)
  "ID3D12Device2::CreatePipelineState: a state from the stream DESC (SizeInBytes, then the subobjects) -> the HRESULT"
  (declare (type u64 this desc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device2::CreatePipelineState on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= desc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let ((r (pso-record)))
             (declare (type u64 r))
             (if (= r 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (progn (pso-stream-defaults r)
                        (let ((hr (pso-decode r (pso-word desc 0) (pso-word desc 8))))
                          (declare (type u64 hr))
                          (if (/= hr 0)
                              (progn (d3-put pp 0) hr)
                              (let ((hd (pso-deduce r)))
                                (declare (type u64 hd))
                                (if (/= hd 0)
                                    (progn (d3-put pp 0) hd)
                                    (pso-make r riid pp)))))))))))
