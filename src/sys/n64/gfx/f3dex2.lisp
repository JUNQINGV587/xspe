;;;; f3dex2.lisp - the F3DEX2 microcode family's start, display list loop, commands and end, for the HLE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The microcode as its assembly says it ([F3DEX2] f3dex2.s): each
;;;; routine here is the routine of that name there, instruction by
;;;; instruction in its order (a delay slot's instruction where it runs:
;;;; before the jump, after the branch's condition). The scalar registers
;;;; are a register file (*R*, $N at index N), so that a value one routine
;;;; leaves for another stays where the microcode keeps it. DMEM is the
;;;; machine's DMEM: the microcode's tables, matrices, vertices and RDP
;;;; command buffers are where the microcode has them. The SP and DP
;;;; registers are the machine's, through RSP-COP0-READ and RSP-COP0-WRITE,
;;;; so a DMA is the SP's DMA and DPC_END starts the RDP on the list.
;;;;
;;;; The variants of the family differ in a few places; *UC* holds the
;;;; options of the running microcode (+UC-...+, the names of [F3DEX2]
;;;; ucodes_database.mk) and the code tests them where the assembly has
;;;; #if.
;;;;
;;;; What is not described: the IMEM addresses of the code. A command byte
;;;; selects its routine here by its number, not by the jump table in DMEM
;;;; (the table of the identified microcode has them); a jump to an address
;;;; outside the microcode's commands gives the task to the RSP there
;;;; (GFX-HANDOFF). The scalar registers a routine keeps an IMEM address in
;;;; ($11 in the jump to a command, $ra) do not hold it here.
;;;;
;;;; LLE only: nothing (an HLE area).

(in-package :sys.n64.gfx)

;;; ---- the options of a microcode ([F3DEX2] ucodes_database.mk) ---------------------------

(defconstant +uc-point-lighting+ #x1)      ; CFG_POINT_LIGHTING
(defconstant +uc-old-tri-write+ #x2)       ; CFG_OLD_TRI_WRITE
(defconstant +uc-special-1-mvp+ #x4)       ; CFG_G_SPECIAL_1_IS_RECALC_MVP
(defconstant +uc-clip-descending+ #x8)     ; CFG_CLIPPING_SUBDIVIDE_DESCENDING
(defconstant +uc-dont-skip-first+ #x10)    ; CFG_DONT_SKIP_FIRST_INSTR_NEW_UCODE
(defconstant +uc-bug-clip-sum-zero+ #x20)  ; BUG_CLIPPING_FAIL_WHEN_SUM_ZERO
(defconstant +uc-bug-no-clamp-z+ #x40)     ; BUG_NO_CLAMP_SCREEN_Z_POSITIVE
(defconstant +uc-bug-texgen-st+ #x80)      ; BUG_TEXGEN_LINEAR_CLOBBER_S_T
(defconstant +uc-bug-carry-init+ #x100)    ; BUG_FAIL_IF_CARRY_SET_AT_INIT
(defconstant +uc-branch-w+ #x200)          ; CFG_G_BRANCH_W
(defconstant +uc-bug-vzero-init+ #x400)    ; BUG_WRONG_INIT_VZERO
(defconstant +uc-non+ #x800)               ; CFG_NoN: no near clipping (CLIP_NEAR is -w, not -z)

;; CLIP_ALL ([F3DEX2] gbi_internal.h): NX NY PX PY, FAR (PZ), and NEAR:
;; NW (0x80) with CFG_NoN, else NZ (0x40)
(defmacro clip-all () `(if (uc +uc-non+) #x70B0 #x7070))

(declaim (type u32 *uc*))
(defparameter *uc* 0)
(defmacro uc (flag) `(/= (logand *uc* ,flag) 0))

;;; ---- the scalar registers ------------------------------------------------------------------

(declaim (type (simple-array (unsigned-byte 32) (32)) *r*))
(defvar *r* (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0))
(defmacro r (n) `(aref *r* ,n))
(defmacro rs (n) `(sext 32 (aref *r* ,n)))
(defmacro setr (n x) `(setf (aref *r* ,n) (wrap 32 ,x)))

;; the global ones ([F3DEX2] "Register Use Map")
(defconstant rdpcmdbufend 22)
(defconstant rdpcmdbufptr 23)
(defconstant cmdw1 24)
(defconstant cmdw0 25)
(defconstant taskdataptr 26)
(defconstant inputbufferpos 27)
(defconstant savedra 30)

;;; ---- DMEM ([F3DEX2] f3dex2.s, the DATA_FILE) ---------------------------------------------

(defconstant dm-mvmatrix #x000)
(defconstant dm-pmatrix #x040)
(defconstant dm-mvpmatrix #x080)
(defconstant dm-scissor #x0C0)
(defconstant dm-othermode0 #x0C8)
(defconstant dm-othermode1 #x0CC)
(defconstant dm-texrectword1 #x0D0)
(defconstant dm-rdphalf1val #x0D8)
(defconstant dm-perspnorm #x0DC)
(defconstant dm-dlstacklength #x0DE)
(defconstant dm-viewport #x0E0)
(defconstant dm-rdpfifopos #x0F0)
(defconstant dm-matrixstackptr #x0F4)
(defconstant dm-segmenttable #x0F8)
(defconstant dm-dlstack #x138)
(defconstant dm-spfxbase #x180)
(defconstant dm-clipratio #x180)
(defconstant dm-v31value #x1B0)
(defconstant dm-v30value #x1C0)
(defconstant dm-lingencoeffs #x1D0)
(defconstant dm-mvpvalid #x1D9)
(defconstant dm-lightsvalid #x1DC)
(defconstant dm-numlightsx18 #x1DD)
(defconstant dm-fogfactor #x1E0)
(defconstant dm-texsettings1 #x1E4)
(defconstant dm-texsettings2 #x1E8)
(defconstant dm-geometrymode #x1EC)
(defconstant ltbufofs #x0A0)               ; lightBufferMain (0x220) - spFxBase
(defconstant lightsize #x18)
(defconstant dm-overlayinfo0 #x2E0)
(defconstant dm-overlayinfo1 #x2E8)
(defconstant dm-movememtable #x2F0)
(defconstant dm-movewordtable #x2FE)
(defconstant dm-cmdjumptable #x36E)
(defconstant dm-vertextable #x380)
(defconstant dm-cullmagic #x3C2)
(defconstant dm-activeclipplanes #x3CC)
(defconstant dm-clippoly #x3D0)
(defconstant dm-clipmasklist #x3F8)
(defconstant dm-overlayinfo2 #x410)
(defconstant dm-overlayinfo3 #x418)
(defconstant dm-inputbuffer #x920)
(defconstant dm-inputbufferend #x9C8)
(defconstant inputbufferlength #xA8)
(defconstant dm-cliptempverts #x9C8)
(defconstant dm-rdpcmdbuffer1 #xBA8)
(defconstant dm-rdpcmdbuffer1end #xD00)
(defconstant dm-rdpcmdbuffer2end #xF08)
(defconstant rdp-cmd-bufsize #x158)
(defconstant dm-ostask #xFC0)
(defconstant os-yield-data-size #xC00)

;; the vertex in DMEM ([F3DEX2] gbi_internal.h)
(defconstant vtxsize #x28)
(defconstant inputvtxsize #x10)
(defconstant vtx-int-vec #x00)
(defconstant vtx-w-int #x06)
(defconstant vtx-frac-vec #x08)
(defconstant vtx-z-int #x04)
(defconstant vtx-z-frac #x0C)
(defconstant vtx-color-vec #x10)
(defconstant vtx-color-a #x13)
(defconstant vtx-tc-vec #x14)
(defconstant vtx-scr-vec #x18)
(defconstant vtx-scr-x #x18)
(defconstant vtx-scr-z #x1C)
(defconstant vtx-scr-z-frac #x1E)
(defconstant vtx-inv-w-vec #x20)
(defconstant vtx-inv-w-int #x20)
(defconstant vtx-inv-w-frac #x22)
(defconstant vtx-clip #x24)
(defconstant vtx-clip-scal #x24)
(defconstant vtx-clip-scrn #x26)

;; the SP and DP registers as the RSP's COP0 numbers them
(defconstant c0-sp-mem-addr 0)
(defconstant c0-sp-dram-addr 1)
(defconstant c0-sp-rd-len 2)
(defconstant c0-sp-wr-len 3)
(defconstant c0-sp-status 4)
(defconstant c0-sp-dma-full 5)
(defconstant c0-sp-dma-busy 6)
(defconstant c0-dpc-start 8)
(defconstant c0-dpc-end 9)
(defconstant c0-dpc-current 10)
(defconstant c0-dpc-status 11)

(defconstant dpc-status-start-valid #x400)

;;; ---- counts ------------------------------------------------------------------------------

(declaim (type u64 *gfx-tasks* *gfx-lle-tasks* *gfx-cmds* *gfx-waits* *gfx-handoffs*))
(defparameter *gfx-tasks* 0)               ; tasks the HLE did
(defparameter *gfx-lle-tasks* 0)           ; graphics tasks it left to the RSP (an unknown microcode)
(defparameter *gfx-cmds* 0)                ; display list commands
(defparameter *gfx-waits* 0)               ; a wait for the RDP that would not end (named, then passed)
(defparameter *gfx-handoffs* 0)            ; tasks given to the RSP part way

;; how a command ends: the label the microcode goes to next
(defconstant go-next 0)                    ; run_next_DL_command
(defconstant go-dma 1)                     ; displaylist_dma
(defconstant go-ovl0 2)                    ; load_overlay_0_and_enter ($1: <0 end, 0 G_LOAD_UCODE, >0 yield)
(defconstant go-rsp 3)                     ; the rest of the task on the RSP from *HANDOFF-PC*

;; the work of the task, for its time on the RSP (task.lisp GFX-TASK-TIME):
;; vertices, vertices times lights (lighting on), triangles, clipped
;; vertices made, matrices
(declaim (type u32 *t-vtx* *t-vtxl* *t-tri* *t-clip* *t-mtx*))
(defparameter *t-vtx* 0)
(defparameter *t-vtxl* 0)
(defparameter *t-tri* 0)
(defparameter *t-clip* 0)
(defparameter *t-mtx* 0)

(declaim (type u32 *handoff-pc*) (type u8 *ovl23*))
(defparameter *handoff-pc* 0)
(defparameter *ovl23* 3)                   ; the overlay at ovl23_start in IMEM: 2 lighting, 3 clipping

;;; ---- the SP's DMA, the overlays ---------------------------------------------------------

(defmacro c0r (n) `(rsp-cop0-read ,n))
(defmacro c0w (n x) `(rsp-cop0-write ,n (wrap 32 ,x)))

;; while_wait_dma_busy: the SP's DMA is done when it starts (sp-dma), so SP_DMA_BUSY reads 0
(defun while-wait-dma-busy ()
  (setr 11 (c0r c0-sp-dma-busy))
  (loop repeat 4 while (/= (r 11) 0) do (setr 11 (c0r c0-sp-dma-busy)))
  nil)

;; dma_read_write: dmaLen $19, dmemAddr $20 (negative: DMEM to DRAM), DRAM cmd_w1_dram
(defun dma-read-write ()
  (setr 11 (c0r c0-sp-dma-full))
  (loop repeat 4 while (/= (r 11) 0) do (setr 11 (c0r c0-sp-dma-full)))
  (c0w c0-sp-mem-addr (r 20))
  (c0w c0-sp-dram-addr (r cmdw1))
  (if (< (rs 20) 0)
      (c0w c0-sp-wr-len (r 19))
      (c0w c0-sp-rd-len (r 19)))
  nil)

;; load_overlay_and_enter without the enter: the overlay of table entry ENTRY into IMEM
(defun load-overlay (entry)
  (declare (type u32 entry))
  (setr 11 entry)
  (setr cmdw1 (dmem32 entry))
  (setr 19 (dmem16 (+ entry 4)))
  (setr 20 (dmem16 (+ entry 6)))
  (dma-read-write)
  (while-wait-dma-busy)
  (cond ((= entry dm-overlayinfo2) (setq *ovl23* 2))
        ((= entry dm-overlayinfo3) (setq *ovl23* 3)))
  nil)

;; segmented_to_physical: cmd_w1_dram through the segment table
(defun segmented-to-physical ()
  (setr 11 (logand (ash (r cmdw1) -22) #x3C))
  (setr 11 (dmem32 (+ dm-segmenttable (r 11))))
  (setr cmdw1 (+ (logand (r cmdw1) #xFFFFFF) (r 11)))
  nil)

;;; ---- the RDP command buffers (the FIFO version) -------------------------------------------

;; a wait for the RDP: the RDP here is done with a list when DPC_END is
;; written, so a wait that would not end is counted and passed (it would
;; not end on the RSP either)
(defmacro rdp-wait (cond &body reread)
  `(loop for k of-type u32 from 0
         while ,cond
         do (if (< k 4) (progn ,@reread) (progn (setq *gfx-waits* (+ *gfx-waits* 1)) (return)))))

;; flush_rdp_buffer: $11 = rdpCmdBufPtr - rdpCmdBufEnd on entry
(defun flush-rdp-buffer ()
  (setr 12 (c0r c0-sp-dma-busy))
  (setr cmdw1 (dmem32 dm-rdpfifopos))
  (setr 19 (+ (r 11) rdp-cmd-bufsize))
  (setr 12 (dmem32 (+ dm-ostask #x2C)))            ; output_buff_size: the buffer's end
  (c0w c0-dpc-end (r cmdw1))
  (setr 11 (+ (r cmdw1) (r 19)))
  (setr 12 (- (r 12) (r 11)))
  (let ((wrap (< (rs 12) 0)))
    (setr 11 (c0r c0-dpc-status))                  ; the delay slot
    (when wrap
      ;; @@await_start_valid
      (setr 11 (logand (r 11) dpc-status-start-valid))
      (setr cmdw1 (dmem32 (+ dm-ostask #x28)))      ; output_buff
      (rdp-wait (/= (r 11) 0)
        (setr 11 (logand (c0r c0-dpc-status) dpc-status-start-valid)))
      ;; f3dzex_00001298
      (setr 11 (c0r c0-dpc-current))
      (rdp-wait (= (r 11) (r cmdw1)) (setr 11 (c0r c0-dpc-current)))
      (c0w c0-dpc-start (r cmdw1))))
  ;; f3dzex_000012A8
  (loop for k of-type u32 from 0 do
    (setr 11 (- (c0r c0-dpc-current) (r cmdw1)))
    (when (<= (rs 11) 0) (return))
    (setr 11 (- (r 11) (r 19)))
    (when (> (rs 11) 0) (return))
    (when (>= k 4) (setq *gfx-waits* (+ *gfx-waits* 1)) (return)))
  ;; f3dzex_000012BC
  (setr 11 (+ (r cmdw1) (r 19)))
  (set-dmem32 dm-rdpfifopos (r 11))
  (setr 19 (- (r 19) 1))
  (setr 20 (- (r rdpcmdbufend) (logior #x2000 rdp-cmd-bufsize)))
  (setr rdpcmdbufend (logxor (r rdpcmdbufend) (logxor dm-rdpcmdbuffer1end dm-rdpcmdbuffer2end)))
  (setr rdpcmdbufptr (- (r rdpcmdbufend) rdp-cmd-bufsize))
  (dma-read-write)
  nil)

;; check_rdp_buffer_full
(defun check-rdp-buffer-full ()
  (setr 11 (- (r rdpcmdbufptr) (r rdpcmdbufend)))
  (when (> (rs 11) 0) (flush-rdp-buffer))
  nil)

;;; ---- the start ----------------------------------------------------------------------------

;; start: from the top (FIRST 1) or, after G_LOAD_UCODE of a microcode that
;; skips it, from its second instruction
(defun gfx-start (first)
  (declare (type u8 first))
  (when (= first 1)
    (if (uc +uc-bug-vzero-init+) (vor v0 v16 v16) (vclr v0)))
  (lqv (v31 0) dm-v31value)
  (lqv (v30 0) dm-v30value)
  (setr rdpcmdbufptr dm-rdpcmdbuffer1)
  (unless (uc +uc-bug-carry-init+) (vadd vone vzero vzero))
  (setr rdpcmdbufend dm-rdpcmdbuffer1end)
  (vsub vone vzero (v31 0))
  (setr 11 (dmem32 dm-rdpfifopos))
  (setr 12 (dmem32 (+ dm-ostask 4)))
  (setr 1 #x2800)                                  ; SP_CLR_SIG2 | SP_CLR_SIG1
  (c0w c0-sp-status (r 1))
  (tagbody
     (when (= (r 11) 0) (go task-init))
     (setr 12 (logand (r 12) 1))                   ; OS_TASK_YIELDED
     (set-dmem32 (+ dm-ostask 4) 0)
     (when (= (r 12) 0) (go calculate-overlay-addrs))
     (setr taskdataptr (dmem32 (- os-yield-data-size 8)))
     (go load-overlay1-init)
   task-init
     (setr 11 (logand (c0r c0-dpc-status) 1))       ; DPC_STATUS_XBUS_DMEM_DMA
     (setr 2 (c0r c0-dpc-end))
     (when (/= (r 11) 0) (go wait-dpc-start-valid))
     (setr 3 (dmem32 (+ dm-ostask #x28)))
     (setr 11 (- (r 3) (r 2)))
     (setr 1 (c0r c0-dpc-current))
     (when (> (rs 11) 0) (go wait-dpc-start-valid))
     (setr 4 (dmem32 (+ dm-ostask #x2C)))
     (setr 11 (- (r 1) (r 4)))
     (when (= (r 1) 0) (go wait-dpc-start-valid))
     (when (>= (rs 11) 0) (go wait-dpc-start-valid))
     (let ((ne (/= (r 1) (r 2))))
       (setr 11 (c0r c0-dpc-status))              ; the delay slot
       (when ne (go f3dzex-0000111c)))
     (go wait-check)
   wait-dpc-start-valid
     (setr 11 (c0r c0-dpc-status))
   wait-check
     (setr 11 (logand (r 11) dpc-status-start-valid))
     (rdp-wait (/= (r 11) 0) (setr 11 (logand (c0r c0-dpc-status) dpc-status-start-valid)))
     (setr 11 1)                                   ; DPC_CLR_XBUS_DMEM_DMA
     (c0w c0-dpc-status (r 11))
     (setr 2 (dmem32 (+ dm-ostask #x2C)))
     (c0w c0-dpc-start (r 2))
     (c0w c0-dpc-end (r 2))
   f3dzex-0000111c
     (set-dmem32 dm-rdpfifopos (r 2))
     (setr 11 (dmem32 dm-matrixstackptr))
     (let ((nz (/= (r 11) 0)))
       (setr 11 (dmem32 (+ dm-ostask #x20)))       ; dram_stack
       (when nz (go calculate-overlay-addrs)))
     (set-dmem32 dm-matrixstackptr (r 11))
   calculate-overlay-addrs
     (setr 1 (dmem32 (+ dm-ostask #x10)))           ; ucode
     (setr 2 (+ (dmem32 dm-overlayinfo0) (r 1)))
     (setr 3 (+ (dmem32 dm-overlayinfo1) (r 1)))
     (setr 4 (+ (dmem32 dm-overlayinfo2) (r 1)))
     (setr 5 (+ (dmem32 dm-overlayinfo3) (r 1)))
     (set-dmem32 dm-overlayinfo0 (r 2))
     (set-dmem32 dm-overlayinfo1 (r 3))
     (set-dmem32 dm-overlayinfo2 (r 4))
     (set-dmem32 dm-overlayinfo3 (r 5))
     (setr taskdataptr (dmem32 (+ dm-ostask #x30)))  ; data_ptr
   load-overlay1-init
     (load-overlay dm-overlayinfo1))
  nil)

;;; ---- the display list ---------------------------------------------------------------------

;; displaylist_dma, then wait_for_dma_and_run_next_command's wait
(defun displaylist-dma ()
  (setr 19 (- inputbufferlength 1))
  (setr cmdw1 (r taskdataptr))
  (setr 20 dm-inputbuffer)
  (dma-read-write)
  (setr taskdataptr (+ (r taskdataptr) inputbufferlength))
  (setr inputbufferpos (- inputbufferlength))
  (while-wait-dma-busy)
  nil)

;; the byte of the current command at OFFSET (inputBufferPos already past it)
(defmacro dl8 (offset) `(dmem8 (+ dm-inputbufferend (r inputbufferpos) ,offset)))
(defmacro dl16 (offset) `(dmem16 (+ dm-inputbufferend (r inputbufferpos) ,offset)))

;; G_RDP_handler, G_SYNC_handler: w1 (unless SYNC) and w0 to the RDP buffer
(defun rdp-cmd (with-w1)
  (declare (type u8 with-w1))
  (when (= with-w1 1) (set-dmem32 (+ (r rdpcmdbufptr) 4) (r cmdw1)))
  (set-dmem32 (r rdpcmdbufptr) (r cmdw0))
  (setr rdpcmdbufptr (+ (r rdpcmdbufptr) 8))
  (check-rdp-buffer-full)
  go-next)

(defun g-dma-io ()
  (setr 20 (sext 16 (dl16 -7)))
  (segmented-to-physical)
  (setr 19 (logand (r cmdw0) #xFF8))
  (setr 20 (ash (rs 20) -2))
  (dma-read-write)
  (while-wait-dma-busy)
  go-next)

(defun g-geometrymode ()
  (setr 11 (logior (logand (dmem32 dm-geometrymode) (r cmdw0)) (r cmdw1)))
  (set-dmem32 dm-geometrymode (r 11))
  go-next)

(defun g-enddl ()
  (setr 1 (dmem8 dm-dlstacklength))
  (let ((z (= (r 1) 0)))
    (setr 1 (- (r 1) 4))
    (if z
        go-ovl0
        (progn
          (setr taskdataptr (dmem32 (+ dm-dlstack (r 1))))
          (set-dmem8 dm-dlstacklength (r 1))
          go-dma))))

(defun g-rdphalf-2 ()
  (ldv (v29 0) dm-texrectword1)
  (setr cmdw0 (dmem32 dm-rdphalf1val))
  (setr rdpcmdbufptr (+ (r rdpcmdbufptr) 8))
  (sdv (v29 0) (- (r rdpcmdbufptr) 8))
  (rdp-cmd 1))

;; branch_dl: $2 < 0 a branch, else a call ($1 the stack's length)
(defun branch-dl ()
  (setr 3 (+ (r taskdataptr) (r inputbufferpos)))
  (segmented-to-physical)
  (let ((nopush (< (rs 2) 0)))
    (setr taskdataptr (r cmdw1))
    (unless nopush
      (set-dmem32 (+ dm-dlstack (r 1)) (r 3))
      (setr 1 (+ (r 1) 4))
      (set-dmem8 dm-dlstacklength (r 1))))
  go-dma)

(defun g-dl ()
  (setr 1 (dmem8 dm-dlstacklength))
  (setr 2 (ash (r cmdw0) 15))
  (branch-dl))

(defun g-culldl ()
  (setr cmdw0 (dmem16 (+ dm-vertextable (r cmdw0))))
  (setr cmdw1 (dmem16 (+ dm-vertextable (r cmdw1))))
  (setr 1 (clip-all))
  (setr 11 (dmem32 (+ (r cmdw0) vtx-clip)))
  (loop
    (setr 1 (logand (r 1) (r 11)))
    (let ((z (= (r 1) 0)))
      (setr 11 (dmem32 (+ (r cmdw0) vtxsize vtx-clip)))
      (when z (return-from g-culldl go-next)))
    (let ((ne (/= (r cmdw0) (r cmdw1))))
      (setr cmdw0 (+ (r cmdw0) vtxsize))
      (unless ne (return))))
  ;; every vertex is past one plane: the rest of this list is skipped
  (setr cmdw0 (dmem16 (+ dm-vertextable (r cmdw0))))
  (g-enddl))

(defun g-branch-wz ()
  (setr cmdw0 (dmem16 (+ dm-vertextable (r cmdw0))))
  (if (uc +uc-branch-w+)
      (setr cmdw0 (sext 16 (dmem16 (+ (r cmdw0) vtx-w-int))))
      (setr cmdw0 (dmem32 (+ (r cmdw0) vtx-scr-z))))
  (setr 2 (- (r cmdw0) (r cmdw1)))
  (let ((ge (>= (rs 2) 0)))
    (setr cmdw1 (dmem32 dm-rdphalf1val))
    (if ge
        go-next
        (progn
          (setr 1 (dl8 -7))
          (branch-dl)))))

;; do_moveword: the word w1 to DMEM $1 + w0
(defun do-moveword ()
  (setr 1 (+ (r 1) (r cmdw0)))
  (set-dmem32 (r 1) (r cmdw1))
  go-next)

(defun g-modifyvtx ()
  (setr 1 (dl8 -7))
  (setr cmdw0 (dmem16 (+ dm-vertextable (r cmdw0))))
  (do-moveword))

(defun g-moveword ()
  (setr 2 (ash (r cmdw0) -16))
  (setr 1 (dmem16 (- (+ dm-movewordtable (r 2)) #xDB00)))
  (do-moveword))

;; G_TEXTURE, G_TEXRECT(FLIP), G_RDPHALF_1: the words saved at W0 (when not 0) and W1
(defun save-words (w0 w1)
  (declare (type u32 w0 w1))
  (when (/= w0 0) (set-dmem32 w0 (r cmdw0)))
  (set-dmem32 w1 (r cmdw1))
  go-next)

(defun g-setothermode (h)
  (declare (type u8 h))
  (let ((at (if (= h 1) dm-othermode0 dm-othermode1)))
    (when (= h 1) (setr 20 (+ (r 20) (r 2))))      ; the delay slot of the movemem jump before it
    (setr 3 (dmem32 at))
    (setr 2 #x80000000)
    (setr 2 (ash (rs 2) (- (logand (r cmdw0) 31))))
    (setr 1 (ash (r cmdw0) -8))
    (setr 2 (ash (r 2) (- (logand (r 1) 31))))
    (setr 2 (lognot (r 2)))
    (setr 3 (logior (logand (r 3) (r 2)) (r cmdw1)))
    (set-dmem32 at (r 3))
    (setr cmdw0 (dmem32 dm-othermode0))
    (setr cmdw1 (dmem32 dm-othermode1))
    (rdp-cmd 1)))

;;; ---- the matrices ---------------------------------------------------------------------------

;; mtx_multiply: output_mtx $19 = input_mtx_0 $21 times input_mtx_1 $20
(defun mtx-multiply ()
  (setr 12 (+ (r 20) #x18))
  (loop
    (vmadn v9 vzero (vzero 0))
    (setr 11 (+ (r 20) 8))
    (vmadh v8 vzero (vzero 0))
    (setr 21 (- (r 21) #x20))
    (vmudh v29 vzero (vzero 0))
    (loop
      (ldv (v5 0) (+ (r 21) #x40))
      (ldv (v5 8) (+ (r 21) #x40))
      (lqv (v3 0) (+ (r 20) #x20))
      (ldv (v4 0) (+ (r 21) #x20))
      (ldv (v4 8) (+ (r 21) #x20))
      (lqv (v2 0) (r 20))
      (vmadl v29 v5 (v3 :h0))
      (setr 20 (+ (r 20) 2))
      (vmadm v29 v4 (v3 :h0))
      (setr 21 (+ (r 21) 8))
      (vmadn v7 v5 (v2 :h0))
      (vmadh v6 v4 (v2 :h0))
      (when (= (r 20) (r 11)) (return)))
    (let ((ne (/= (r 20) (r 12))))
      (setr 20 (+ (r 20) 8))
      (unless ne (return))))
  (sqv (v9 0) (+ (r 19) #x20))
  (sqv (v8 0) (r 19))
  (sqv (v7 0) (+ (r 19) #x30))
  (sqv (v6 0) (+ (r 19) #x10))
  nil)

;; do_movemem: the DMA of the command; then the routine movememHandlerTable names
(defun do-movemem ()
  (setr 19 (dl8 -7))
  (setr 20 (dmem16 (+ dm-movememtable (r 1))))
  (setr 2 (ash (r cmdw0) -5))
  (let ((k (wrap 32 (- (r 12) #xFFFFFFD8))))
    (setr 20 (+ (r 20) (r 2)))
    (dma-read-write)
    (if (= k 2)
        ;; G_MTX_end: multiply the loaded matrix into the model view or projection matrix
        (progn
          (setr 19 (dmem16 (+ dm-movememtable 2 (r 1))))
          (while-wait-dma-busy)
          (setr 21 (dmem16 (+ dm-movememtable 2 (r 1))))
          (mtx-multiply))
        (while-wait-dma-busy)))
  go-next)

(defun g-popmtx ()
  (setr 11 (dmem32 dm-matrixstackptr))
  (setr 2 (dmem32 (+ dm-ostask #x20)))
  (setr cmdw1 (- (r 11) (r cmdw1)))
  (setr 1 (- (r cmdw1) (r 2)))
  (when (< (rs 1) 0) (setr cmdw1 (r 2)))
  (let ((same (= (r cmdw1) (r 11))))
    (set-dmem32 dm-matrixstackptr (r cmdw1))
    (if same
        go-next
        (progn
          (set-dmem32 dm-mvpvalid 0)
          (setr 1 (logand (r cmdw0) #xFE))
          (do-movemem)))))

(defun g-movemem ()
  (segmented-to-physical)
  (setr 1 (logand (r cmdw0) #xFE))
  (do-movemem))

(defun g-mtx ()
  (setq *t-mtx* (+ *t-mtx* 1))
  (setr 11 (logand (r cmdw0) 5))                  ; G_MTX_MV_P | G_MTX_NOPUSH_PUSH
  (setr 2 (logand (r cmdw0) 2))                   ; G_MTX_MUL_LOAD
  (when (= (r 11) 0)
    ;; push the model view matrix to the stack in DRAM
    (setr cmdw1 (dmem32 dm-matrixstackptr))
    (setr 20 (wrap 32 -8192))
    (setr 19 #x3F)
    (dma-read-write)
    (setr cmdw1 (+ (r cmdw1) #x40))
    (set-dmem32 dm-matrixstackptr (r cmdw1))
    (setr cmdw1 (dmem32 (+ dm-inputbufferend (r inputbufferpos) -4))))
  (setr 12 (+ (r 12) (r 2)))
  (set-dmem32 dm-mvpvalid 0)
  (g-movemem))

(defun g-special-1 ()
  (setr 21 dm-pmatrix)
  (setr 20 dm-mvmatrix)
  (setr 19 dm-mvpmatrix)
  (set-dmem8 dm-mvpvalid (r cmdw0))
  (mtx-multiply)
  go-next)

;;; ---- the end: overlay 0 ---------------------------------------------------------------------

;; ovl0 for $1 < 0 (the end) and $1 > 0 (a yield): the buffer out, then the status and BREAK.
;; For $1 = 0 (G_LOAD_UCODE) it returns the address the RSP goes on at ($ra).
(defun gfx-ovl0 ()
  (load-overlay dm-overlayinfo0)
  (setr 11 (- (r rdpcmdbufptr) (r rdpcmdbufend)))
  (setr 12 (+ (r 11) (- rdp-cmd-bufsize 1)))
  (when (>= (rs 12) 0) (flush-rdp-buffer))
  (setr 24 (dmem32 dm-rdpfifopos))
  (while-wait-dma-busy)
  (c0w c0-dpc-end (r 24))
  (cond
    ((< (rs 1) 0)
     (setr 12 #x4000)                              ; SP_SET_SIG2: task done
     (c0w c0-sp-status (r 12))
     0)
    ((> (rs 1) 0)
     (setr taskdataptr (+ (r taskdataptr) (r inputbufferpos)))
     ;; task_yield: DMEM to the yield buffer, the DL and the microcode at its end
     (setr 11 (dmem32 (+ dm-ostask #x10)))
     (set-dmem32 (- os-yield-data-size 8) (r taskdataptr))
     (set-dmem32 (- os-yield-data-size 4) (r 11))
     (setr 12 #x5000)                              ; SP_SET_SIG1 | SP_SET_SIG2
     (setr cmdw1 (dmem32 (+ dm-ostask #x38)))       ; yield_data_ptr
     (setr 20 #xFFFF8000)                           ; li 0x8000: addi, sign-extended (negative: a write)
     (setr 19 (- os-yield-data-size 1))
     (dma-read-write)
     (c0w c0-sp-status (r 12))
     0)
    (t
     (setr taskdataptr (+ (r taskdataptr) (r inputbufferpos)))
     (setr cmdw1 (dmem32 (+ dm-inputbufferend (r inputbufferpos) -4)))
     (set-dmem32 (+ dm-ostask #x30) (r taskdataptr))
     (set-dmem32 (+ dm-ostask #x10) (r cmdw1))
     (setr 20 #x1080)                              ; start
     (setr 19 #xF47)                               ; to while_wait_dma_busy (0x1FC8), less one
     (dma-read-write)
     (setr cmdw1 (dmem32 dm-rdphalf1val))
     (setr 20 dm-spfxbase)
     (setr 19 (logand (r cmdw0) #xFFF))
     (setr cmdw1 (+ (r cmdw1) (r 20)))
     (setr 19 (- (r 19) (r 20)))
     (dma-read-write)
     (while-wait-dma-busy)
     (if (uc +uc-dont-skip-first+) #x1080 #x1084))))
