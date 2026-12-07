;;;; gcmsys.lisp - cellGcmSys: the RSX's driver: initialisation, IO map, labels, display, flips.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The HLE owns one RSX machine (*GCM-RSX*, src/isa/rsx) and drives it:
;;;;
;;;;   memory   RSX local memory is at #xC0000000. _cellGcmInitBody maps the
;;;;            game's IO region (ioAddress, ioSize) at IO offset 0; more main
;;;;            memory is mapped in 1 MiB pages (cellGcmMapMainMemory,
;;;;            cellGcmMapEaIoAddress). The RSX keeps IO page -> EA page
;;;;            (rsx-io-map); the HLE keeps EA page -> IO page (*GCM-EA-IO*)
;;;;            and mirrors both into the guest's offset table
;;;;            (cellGcmGetOffsetTable).
;;;;   FIFO     the default command buffer is the start of the IO region:
;;;;            segments of 32 KiB, the first 4 KiB reserved. The game writes
;;;;            commands at context->current and moves PUT in the control
;;;;            registers (put, get, ref). When a segment is full it calls
;;;;            context->callback, cellGcmCallback here: flush, jump to the
;;;;            next segment.
;;;;   service  the RSX runs synchronously when something calls GCM-SERVICE:
;;;;            the flip functions, cellGcmGetFlipStatus, the callback, and
;;;;            the PPU scheduler (when a thread yields, sleeps or the PPU is
;;;;            idle: see src/isa/rsx/README.md).
;;;;   LV2      the areas LV2's RSX context gives the driver are where LV2
;;;;            puts them (some programs use the addresses directly): the
;;;;            DMA control at #x40100000 (put, get, ref at +#x40), the
;;;;            driver info at #x40200000 (per-head flip flags), the reports
;;;;            at #x40300000: the label area (256 labels of 16 bytes, then
;;;;            the reports at +#x1400, 2048 of 16 bytes). A label holds
;;;;            LV2's four words until the program writes it, label 1
;;;;            (the flip's) 0: GCM-INITIAL-LABELS.
;;;;   display  up to 8 display buffers; a flip method (GCM_FLIP_COMMAND)
;;;;            marks the flip done and owes the flip handler a call, which
;;;;            the scheduler delivers (GCM-NEXT-HANDLER). In the VSYNC flip
;;;;            mode (cellGcmSetFlipMode, the default) a flip shows at the
;;;;            display's next vblank, as the mode's name says (lv1's
;;;;            display sync, L1GPU_DISPLAY_SYNC_VSYNC in Linux's ps3gpu.h;
;;;;            PSL1GHT's GCM_FLIP_VSYNC "flip on vertical sync"): the FIFO
;;;;            waits at the flip until GCM-VBLANK, and the flip's time
;;;;            (cellGcmGetLastFlipTime) is the vblank's. HSYNC flips show
;;;;            at once (an hsync is microseconds away).
;;;;   queue    cellGcmSetPrepareFlip shows nothing: it queues a display
;;;;            buffer under a flip index (8 indices in a ring) and puts the
;;;;            queue method in the FIFO; cellGcmSetFlipImmediate flips the
;;;;            buffer queued under an index, without the FIFO, as the
;;;;            system library does [PS3GCMSYS].
;;;;
;;;; *GCM-TRACE* 1 prints each call that configures the RSX, with its
;;;; arguments (through the console host interfaces).

(in-package :sys.ps3.lv2)

(defconstant cell_gcm_error_failure #x802100FF)
(defconstant cell_gcm_error_no_io_page_table #x80210001)
(defconstant cell_gcm_error_invalid_enum #x80210002)
(defconstant cell_gcm_error_invalid_value #x80210003)
(defconstant cell_gcm_error_invalid_alignment #x80210004)
(defconstant cell_gcm_error_address_overwrap #x80210005)

(defconstant cell_gcm_location_local 0)
(defconstant cell_gcm_location_main 1)
(defconstant cell_gcm_display_flip_status_done 0)
(defconstant cell_gcm_display_flip_status_waiting 1)
(defconstant cell_gcm_display_hsync 1)
(defconstant cell_gcm_display_vsync 2)
(defconstant cell_gcm_display_hsync_with_noise 3)
;; what drives the vblank interrupt, and so the vblank and second-V handlers'
;; calls (cellGcmSetVBlankFrequency, cellGcmSetSecondVFrequency): the
;; values of rpcs3/Emu/RSX/gcm_enums.h [RPCS3] (facts only)
(defconstant cell_gcm_display_frequency_59_94hz 1)
(defconstant cell_gcm_display_frequency_scanout 2)
(defconstant cell_gcm_display_frequency_disable 3)

(defconstant rsx-local-base #xC0000000)
(defconstant rsx-local-size #x0F900000)
(defconstant gcm-segment #x8000)          ; the default command buffer's segments: 32 KiB
(defconstant cell_gcm_system_mode_iomap_512mb 1)
(defconstant gcm-label-area #x9400)       ; 256 labels, then 2048 reports at +#x1400
(defconstant gcm-report-main #x0E000000)  ; IO offset of the main-memory reports
(defconstant lv2-rsx-control #x40100040)  ; put, get, ref in LV2's DMA control area
(defconstant lv2-rsx-driver-info #x40200000)
(defconstant lv2-rsx-driver-info-size #x4000)
(defconstant lv2-rsx-reports #x40300000)  ; the label area

(define-guest-struct cell-gcm-config
  (local-address u32) (io-address u32) (local-size u32) (io-size u32)
  (memory-frequency u32) (core-frequency u32))

(define-guest-struct cell-gcm-context-data
  (begin u32) (end u32) (current u32) (callback u32))

(define-guest-struct cell-gcm-control
  (put u32) (get u32) (ref u32))

(define-guest-struct cell-gcm-offset-table
  (io-address u32) (ea-address u32))

(define-guest-struct cell-gcm-display-info
  (offset u32) (pitch u32) (width u32) (height u32))

(define-guest-struct cell-gcm-tile-info
  (tile u32) (limit u32) (pitch u32) (format u32))

(define-guest-struct cell-gcm-zcull-info
  (region u32) (size u32) (start u32) (offset u32) (status0 u32) (status1 u32))

(declaim (type rsx *gcm-rsx*)
         (type (unsigned-byte 32) *gcm-io-address* *gcm-io-size* *gcm-context* *gcm-control*
               *gcm-context-pointer* *gcm-segments* *gcm-labels* *gcm-offset-table* *gcm-display-info*
               *gcm-tile-info* *gcm-zcull-info* *gcm-flip-handler* *gcm-vblank-handler* *gcm-second-v-handler* *gcm-user-handler*
               *gcm-queue-handler* *gcm-graphics-handler* *gcm-flip-mode* *gcm-vblank-count*
               *gcm-vblank-handlers* *gcm-second-v-handlers* *gcm-vblank-frequency*
               *gcm-second-v-frequency* *gcm-reserved* *gcm-command-size* *gcm-segment-size* *gcm-handler-arg*)
         (type (unsigned-byte 64) *gcm-last-flip-time* *gcm-last-vblank-time*)
         (type (unsigned-byte 8) *gcm-trace* *gcm-imm-flip-pending* *gcm-imm-flip-id* *gcm-flip-queue-read*
               *gcm-flip-queue-write*)
         (type (simple-array (unsigned-byte 8) (8)) *gcm-flip-queue*)
         (type (simple-array (unsigned-byte 16) (4096)) *gcm-ea-io*))
(defparameter *gcm-rsx* (make-rsx))
(defparameter *gcm-io-address* 0)
(defparameter *gcm-io-size* 0)
(defparameter *gcm-context* 0)          ; the default CellGcmContextData, 0 before init
(defparameter *gcm-context-pointer* 0)  ; where the game keeps its context pointer
(defparameter *gcm-control* 0)          ; the control registers (put, get, ref)
(defparameter *gcm-segments* 0)         ; 32 KiB segments in the default command buffer
(defparameter *gcm-labels* 0)           ; the label area
(defparameter *gcm-offset-table* 0)     ; u16 ioAddress[3072] then eaAddress[512], #xFFFF unmapped
(defparameter *gcm-display-info* 0)     ; CellGcmDisplayInfo[8]
(defparameter *gcm-tile-info* 0)        ; CellGcmTileInfo[15]
(defparameter *gcm-zcull-info* 0)       ; CellGcmZcullInfo[8]
(defparameter *gcm-ea-io* (make-array 4096 :element-type '(unsigned-byte 16) :initial-element #xFFFF))
(defparameter *gcm-flip-handler* 0)     ; OPDs of the handlers, 0 for none
(defparameter *gcm-vblank-handler* 0)
(defparameter *gcm-second-v-handler* 0)
(defparameter *gcm-user-handler* 0)
(defparameter *gcm-queue-handler* 0)
(defparameter *gcm-graphics-handler* 0)
(defparameter *gcm-flip-mode* cell_gcm_display_vsync)
(defparameter *gcm-vblank-count* 0)
(defparameter *gcm-vblank-handlers* 0)  ; vblank handler calls owed
(defparameter *gcm-second-v-handlers* 0)  ; second-V handler calls owed
(defparameter *gcm-vblank-frequency* cell_gcm_display_frequency_59_94hz)
(defparameter *gcm-second-v-frequency* cell_gcm_display_frequency_59_94hz)
(defparameter *gcm-handler-arg* 0)      ; the argument of the handler GCM-NEXT-HANDLER returned
(defparameter *gcm-reserved* 0)         ; IO space reserved by cellGcmReserveIoMapSize
(defparameter *gcm-command-size* #x400)
(defparameter *gcm-segment-size* #x100)
(defparameter *gcm-last-flip-time* 0)
(defparameter *gcm-last-vblank-time* 0)  ; the clock at the last vblank (cellGcmGetLastSecondVTime)
(defparameter *gcm-trace* 0)
(defparameter *gcm-imm-flip-pending* 0)  ; 1: a cellGcmSetFlipImmediate waits for the next vblank (VSYNC)
(defparameter *gcm-imm-flip-id* 0)       ; display buffer ID of that pending immediate flip
;; the flip queue: the display buffer cellGcmSetPrepareFlip queued under each flip index; the indices after the one
;; cellGcmSetFlipImmediate took last, up to the one cellGcmSetPrepareFlip gave last, are queued [PS3GCMSYS]
(defparameter *gcm-flip-queue* (make-array 8 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *gcm-flip-queue-read* 0)   ; the flip index taken last
(defparameter *gcm-flip-queue-write* 0)  ; the flip index given last

;; cellGcmInitSystemMode's mode, which a game sets before cellGcmInit and
;; which a new cellGcmInit keeps. RPCS3's Modules/cellGcmSys.cpp keeps it
;; and names the IO space it stands for: 256 MiB, or 512 MiB with
;; CELL_GCM_SYSTEM_MODE_IOMAP_512MB (rpcs3/Emu/RSX/gcm_enums.h) [RPCS3]
;; (facts only). Here it is the limit of every check of the IO space.
(declaim (type (unsigned-byte 64) *gcm-system-mode*))
(defparameter *gcm-system-mode* 0)

(defun gcm-io-pages ()
  "the IO space for main memory, in MiB"
  (if (logtest *gcm-system-mode* cell_gcm_system_mode_iomap_512mb) 512 256))

(defun gcm-reset ()
  (rsx-reset *gcm-rsx*)
  (setq *gcm-io-address* 0 *gcm-io-size* 0 *gcm-context* 0 *gcm-context-pointer* 0 *gcm-control* 0
        *gcm-segments* 0 *gcm-labels* 0 *gcm-offset-table* 0 *gcm-display-info* 0 *gcm-tile-info* 0
        *gcm-zcull-info* 0 *gcm-flip-handler* 0 *gcm-vblank-handler* 0 *gcm-second-v-handler* 0
        *gcm-user-handler* 0
        *gcm-queue-handler* 0 *gcm-graphics-handler* 0 *gcm-flip-mode* cell_gcm_display_vsync
        *gcm-vblank-count* 0 *gcm-vblank-handlers* 0 *gcm-second-v-handlers* 0
        *gcm-vblank-frequency* cell_gcm_display_frequency_59_94hz
        *gcm-second-v-frequency* cell_gcm_display_frequency_59_94hz *gcm-handler-arg* 0 *gcm-reserved* 0
        *gcm-command-size* #x400 *gcm-segment-size* #x100 *gcm-last-flip-time* 0
        *gcm-last-vblank-time* 0 *gcm-imm-flip-pending* 0 *gcm-imm-flip-id* 0
        *gcm-flip-queue-read* 0 *gcm-flip-queue-write* 0)
  (dotimes (i 8) (setf (aref *gcm-flip-queue* i) 0))
  (setf (rsx-flip-sync *gcm-rsx*) 1)    ; the VSYNC mode's
  (dotimes (i 4096) (setf (aref *gcm-ea-io* i) #xFFFF)))

;;; ---- tracing -------------------------------------------------------------------------------------

(defun gcm-trace-word (x)
  (declare (type (unsigned-byte 32) x))
  (host-write-string " ")
  (host-write-hex x 1))

;; (gcm-trace "name" a b ...): one line when *GCM-TRACE* is 1
(defmacro gcm-trace (name &rest values)
  `(when (= *gcm-trace* 1)
     (host-write-string "gcm: ")
     (host-write-string ,name)
     ,@(mapcar (lambda (v) `(gcm-trace-word (ldb (byte 32 0) ,v))) values)
     (host-newline)))

;;; ---- the IO map ----------------------------------------------------------------------------------

(defun gcm-map (ea io size)
  "map SIZE bytes at EA to IO offset IO (multiples of 1 MiB), in the RSX, the
   reverse table and the guest's offset table"
  (declare (type (unsigned-byte 32) ea io size))
  (rsx-map-io *gcm-rsx* ea io size)
  (dotimes (i (ash size -20))
    (let ((e (+ (ash ea -20) i)) (o (+ (ash io -20) i)))
      (setf (aref *gcm-ea-io* e) o)
      (unless (= *gcm-offset-table* 0)
        (when (< e 3072) (mem-write 16 (+ *gcm-offset-table* (* 2 e)) o))
        (when (< o 512) (mem-write 16 (+ *gcm-offset-table* 6144 (* 2 o)) e))))))

(defun gcm-unmap (io size)
  "unmap SIZE bytes of IO space at IO"
  (declare (type (unsigned-byte 32) io size))
  (dotimes (i (ash size -20))
    (let ((o (+ (ash io -20) i)))
      (when (< o 512)
        (let ((ea (aref (rsx-io-map *gcm-rsx*) o)))
          (unless (= ea #xFFFF)
            (setf (aref *gcm-ea-io* ea) #xFFFF)
            (unless (= *gcm-offset-table* 0)
              (when (< ea 3072) (mem-write 16 (+ *gcm-offset-table* (* 2 ea)) #xFFFF))
              (mem-write 16 (+ *gcm-offset-table* 6144 (* 2 o)) #xFFFF)))))))
  (rsx-unmap-io *gcm-rsx* io size))

(defun gcm-io-offset (ea)
  "the IO offset of main memory at EA, or #xFFFFFFFF when it is not mapped"
  (declare (type (unsigned-byte 32) ea))
  (let ((o (aref *gcm-ea-io* (ash ea -20))))
    (if (= o #xFFFF) #xFFFFFFFF (logior (ash o 20) (ldb (byte 20 0) ea)))))

(defun gcm-io-free-p (io pages)
  "are PAGES IO pages from page IO all unmapped?"
  (declare (type (unsigned-byte 32) io pages))
  (dotimes (i pages t)
    (unless (= (aref (rsx-io-map *gcm-rsx*) (+ io i)) #xFFFF)
      (return nil))))

;;; ---- the service: run the RSX --------------------------------------------------------------------

(defconstant gcm-service-budget #x100000)  ; commands per call

(defun gcm-service ()
  "Run the RSX's FIFO from GET towards PUT -> its status (+RSX-IDLE+ when it
   caught up). Cheap when there is nothing to do. The PPU scheduler calls it
   whenever a thread yields, sleeps or waits and when every thread waits;
   the GCM functions that wait for the RSX call it themselves."
  (if (= *gcm-control* 0)
      +rsx-idle+
      (let ((flips (rsx-flips *gcm-rsx*)))
        (rsx-run *gcm-rsx* gcm-service-budget)
        (unless (= flips (rsx-flips *gcm-rsx*))
          (setq *gcm-last-flip-time* (clock-now)))
        (rsx-status *gcm-rsx*))))

(defun gcm-vblank (at)
  "A vertical blank at virtual time AT (60 times a second, from the
   platform's timer): count it, owe the vblank handler a call, and show the
   flip the FIFO waits at (VSYNC), at AT"
  (declare (type (unsigned-byte 64) at))
  (setq *gcm-vblank-count* (wrap 32 (+ *gcm-vblank-count* 1))
        *gcm-last-vblank-time* at)
  ;; one call per vblank, the late ones too: the system library's interrupt thread takes the RSX's events one
  ;; sys_event_queue_receive at a time and calls the handler for each event with the vblank bit [PS3GCMSYS]
  (unless (or (= *gcm-vblank-handler* 0) (= *gcm-vblank-frequency* cell_gcm_display_frequency_disable))
    (setq *gcm-vblank-handlers* (wrap 32 (+ *gcm-vblank-handlers* 1))))
  ;; a progressive output has one field: its second V is this vblank
  (unless (or (= *gcm-second-v-handler* 0) (= *gcm-second-v-frequency* cell_gcm_display_frequency_disable))
    (setq *gcm-second-v-handlers* (wrap 32 (+ *gcm-second-v-handlers* 1))))
  (when (= *gcm-imm-flip-pending* 1)
    (setq *gcm-imm-flip-pending* 0)
    (rsx-flip *gcm-rsx* *gcm-imm-flip-id*)
    (setq *gcm-last-flip-time* at))
  (when (and (= (rsx-vblank *gcm-rsx*) 1) (/= *gcm-control* 0))
    (let ((flips (rsx-flips *gcm-rsx*)))
      (gcm-service)
      (unless (= flips (rsx-flips *gcm-rsx*))
        (setq *gcm-last-flip-time* at))
      (hle-retry-wake *gcm-control*)))   ; a full command buffer waits for the FIFO
  nil)

(defun gcm-flip-waits-p ()
  "does a VSYNC flip (FIFO or immediate) wait for the next vblank?"
  (or (= (rsx-flip-wait *gcm-rsx*) 1) (= *gcm-imm-flip-pending* 1)))

(defun gcm-next-handler ()
  "The next handler call the RSX owes the PPU -> the OPD of the handler (0
   for none); its argument is then *GCM-HANDLER-ARG*. Queue handlers first
   (a queue method comes before its flip; the argument is the head), flip
   handlers, then user handlers (the cause of each user command, in order),
   then vblank handlers. The scheduler runs it as an interrupt thread would:
   handler(arg), on a stack of its own."
  (let ((r *gcm-rsx*) (q (rsx-queue-handlers *gcm-rsx*)))
    (when (and (> (rsx-user-count r) 0) (= *gcm-user-handler* 0))
      (loop while (> (rsx-user-count r) 0) do (rsx-take-user-cause r)))   ; nobody to tell
    (when (= *gcm-queue-handler* 0)
      (setf (aref q 0) 0 (aref q 1) 0))                                     ; nobody to tell
    (cond ((> (aref q 0) 0)
           (setf (aref q 0) (- (aref q 0) 1))
           (setq *gcm-handler-arg* 0)
           *gcm-queue-handler*)
          ((> (aref q 1) 0)
           (setf (aref q 1) (- (aref q 1) 1))
           (setq *gcm-handler-arg* 1)
           *gcm-queue-handler*)
          ((and (> (rsx-flip-handlers r) 0) (/= *gcm-flip-handler* 0))
           (setf (rsx-flip-handlers r) (- (rsx-flip-handlers r) 1))
           (setq *gcm-handler-arg* 1)            ; the head
           *gcm-flip-handler*)
          ((> (rsx-user-count r) 0)
           (setq *gcm-handler-arg* (rsx-take-user-cause r))
           *gcm-user-handler*)
          ((> *gcm-vblank-handlers* 0)
           (setq *gcm-vblank-handlers* (- *gcm-vblank-handlers* 1) *gcm-handler-arg* 1)
           *gcm-vblank-handler*)
          ((> *gcm-second-v-handlers* 0)
           (setq *gcm-second-v-handlers* (- *gcm-second-v-handlers* 1) *gcm-handler-arg* 1)
           *gcm-second-v-handler*)
          (t
           (setf (rsx-flip-handlers r) 0)        ; nobody to tell
           0))))

;;; ---- the command buffer --------------------------------------------------------------------------

(defun gcm-next-segment (current)
  "the begin of the default command buffer's segment after the one CURRENT is in"
  (declare (type (unsigned-byte 32) current))
  (let ((k (floor (- current *gcm-io-address*) gcm-segment)))
    (if (>= (+ k 1) *gcm-segments*)
        (+ *gcm-io-address* #x1000)
        (+ *gcm-io-address* (* (+ k 1) gcm-segment)))))

(defun gcm-flush (context)
  "PUT to CONTEXT's current position (when it is the default context), then run the RSX"
  (declare (type (unsigned-byte 32) context))
  (when (= context *gcm-context*)
    (let ((o (gcm-io-offset (guest-ref cell-gcm-context-data current context))))
      (unless (= o #xFFFFFFFF)
        (guest-set cell-gcm-control put *gcm-control* o))))
  (gcm-service))

(defun gcm-wrap (context)
  "the default context's segment is full: flush it, end it with a jump to the
   next segment and continue there once the RSX has left it"
  (declare (type (unsigned-byte 32) context))
  (let* ((current (guest-ref cell-gcm-context-data current context))
         (next (gcm-next-segment current)))
    (gcm-flush context)
    (mem-write 32 current (logior #x20000000 (gcm-io-offset next)))    ; the old jump
    (guest-set cell-gcm-context-data begin context next)
    (guest-set cell-gcm-context-data current context next)
    (guest-set cell-gcm-context-data end context (- (+ (logand next (lognot (- gcm-segment 1))) gcm-segment) 4))
    (gcm-trace "wrap" current next (rsx-status *gcm-rsx*))
    cell_ok))

(defun gcm-next-free-p (context)
  "has the RSX left the segment after the default context's current one? It
   may not have when the FIFO waits (a semaphore, a VSYNC flip): the next
   segment then still holds commands it has to run"
  (declare (type (unsigned-byte 32) context))
  (gcm-flush context)
  (let* ((next (gcm-next-segment (guest-ref cell-gcm-context-data current context)))
         (from (gcm-io-offset next))
         (to (gcm-io-offset (+ (logand next (lognot (- gcm-segment 1))) gcm-segment)))
         (get (guest-ref cell-gcm-control get *gcm-control*)))
    (not (and (/= (rsx-status *gcm-rsx*) +rsx-idle+) (>= get from) (< get to)))))

(defhle "cellGcmSys" "cellGcmCallback" ((context u32) (count u32))
  ;; context->callback of the default context: the next segment once the RSX
  ;; has left it; until then the game waits, as the console's callback does
  (if (gcm-next-free-p context)
      (gcm-wrap context)
      (hle-retry cpu *gcm-control*)))

(defun gcm-room-p (context words)
  "is there room for WORDS words at CONTEXT's current position, wrapping the
   default context into its next segment when the RSX has left it? NIL: the
   caller waits (HLE-RETRY) before it writes anything"
  (declare (type (unsigned-byte 32) context words))
  (cond ((or (/= context *gcm-context*)
             (<= (+ (guest-ref cell-gcm-context-data current context) (* 4 words))
                 (guest-ref cell-gcm-context-data end context)))
         t)
        ((gcm-next-free-p context) (gcm-wrap context) t)
        (t nil)))

(defun gcm-command (context method count a b)
  "write a command of COUNT (1 or 2) arguments A, B to METHOD at CONTEXT's
   current position, which GCM-ROOM-P made room at"
  (declare (type (unsigned-byte 32) context method count a b))
  (let ((at (guest-ref cell-gcm-context-data current context)))
    (mem-write 32 at (logior (ash count 18) method))
    (mem-write 32 (+ at 4) a)
    (when (= count 2) (mem-write 32 (+ at 8) b))
    (guest-set cell-gcm-context-data current context (+ at 4 (* 4 count)))))

;; method addresses by name, at expansion time
(defmacro gcm-method (name) (rmi-base (rsx-find-method name)))

;;; ---- initialisation ------------------------------------------------------------------------------

;; the registers the real cellGcmInit leaves set: DMA objects and default surfaces
(defmacro gcm-initial-registers ()
  `(progn
     ,@(mapcar (lambda (p)
                 `(rsx-method *gcm-rsx* ,(rmi-base (rsx-find-method (first p))) ,(second p)))
               '((NV406E_SET_CONTEXT_DMA_SEMAPHORE #x66616661)
                 (NV4097_SET_CONTEXT_DMA_SEMAPHORE #x66606660)
                 (NV4097_SET_CONTEXT_DMA_REPORT #x66626660)
                 (NV4097_SET_CONTEXT_DMA_COLOR_A #xFEED0000) (NV4097_SET_CONTEXT_DMA_COLOR_B #xFEED0000)
                 (NV4097_SET_CONTEXT_DMA_COLOR_C #xFEED0000) (NV4097_SET_CONTEXT_DMA_COLOR_D #xFEED0000)
                 (NV4097_SET_CONTEXT_DMA_ZETA #xFEED0000)
                 (NV4097_SET_SURFACE_FORMAT #x121) (NV4097_SET_SURFACE_COLOR_TARGET 1)
                 (NV4097_SET_SURFACE_PITCH_A #x40) (NV4097_SET_SURFACE_PITCH_B #x40)
                 (NV4097_SET_SURFACE_PITCH_C #x40) (NV4097_SET_SURFACE_PITCH_D #x40)
                 (NV4097_SET_SURFACE_PITCH_Z #x40) (NV4097_SET_CONTROL0 #x100000)))))

(defhle "cellGcmSys" "_cellGcmInitBody" ((context u32) (cmd-size u32) (io-size u32) (io-address u32))
  (gcm-trace "_cellGcmInitBody" context cmd-size io-size io-address)
  (cond ((or (= context 0) (= io-address 0)) cell_gcm_error_failure)
        ((or (/= (logand io-address #xFFFFF) 0) (/= (logand io-size #xFFFFF) 0) (< cmd-size gcm-segment))
         cell_gcm_error_invalid_alignment)
        ((> io-size (ash (gcm-io-pages) 20)) cell_gcm_error_invalid_value)
        (t
         (gcm-reset)
         (let ((r *gcm-rsx*))
           (setq *gcm-io-address* io-address *gcm-io-size* io-size
                 *gcm-segments* (floor cmd-size gcm-segment)
                 *gcm-context* (hle-alloc (guest-sizeof cell-gcm-context-data) 16)
                 *gcm-context-pointer* context
                 *gcm-control* lv2-rsx-control
                 *gcm-labels* lv2-rsx-reports
                 *gcm-offset-table* (hle-alloc (* 2 (+ 3072 512)) 16)
                 *gcm-display-info* (hle-alloc (* 8 (guest-sizeof cell-gcm-display-info)) 16)
                 *gcm-tile-info* (hle-alloc (* 15 (guest-sizeof cell-gcm-tile-info)) 16)
                 *gcm-zcull-info* (hle-alloc (* 8 (guest-sizeof cell-gcm-zcull-info)) 16))
           (when (or (= *gcm-context* 0) (= *gcm-control* 0) (= *gcm-labels* 0) (= *gcm-offset-table* 0)
                     (= *gcm-display-info* 0) (= *gcm-tile-info* 0) (= *gcm-zcull-info* 0))
             (return-from hle cell_gcm_error_failure))
           (guest-fill *gcm-labels* gcm-label-area 0)
           (gcm-initial-labels)
           (guest-fill lv2-rsx-driver-info lv2-rsx-driver-info-size 0)
           (guest-fill *gcm-offset-table* (* 2 (+ 3072 512)) #xFF)
           (guest-fill *gcm-display-info* (* 8 (guest-sizeof cell-gcm-display-info)) 0)
           (guest-fill *gcm-tile-info* (* 15 (guest-sizeof cell-gcm-tile-info)) 0)
           (guest-fill *gcm-zcull-info* (* 8 (guest-sizeof cell-gcm-zcull-info)) 0)
           ;; the RSX: its windows, the IO region at IO offset 0, the FIFO at the first segment
           (setf (rsx-io-base r) io-address (rsx-io-size r) io-size (rsx-control r) *gcm-control*
                 (rsx-label-base r) *gcm-labels* (rsx-driver-info r) lv2-rsx-driver-info (rsx-flip-status r) cell_gcm_display_flip_status_done)
           (gcm-map io-address 0 io-size)
           (gcm-initial-registers)
           (guest-set cell-gcm-control put *gcm-control* #x1000)
           (guest-set cell-gcm-control get *gcm-control* #x1000)
           (guest-set cell-gcm-control ref *gcm-control* #xFFFFFFFF)
           ;; the default context: the first segment after the 4 KiB reserved at the start
           (guest-set cell-gcm-context-data begin *gcm-context* (+ io-address #x1000))
           (guest-set cell-gcm-context-data end *gcm-context* (- (+ io-address gcm-segment) 4))
           (guest-set cell-gcm-context-data current *gcm-context* (+ io-address #x1000))
           (guest-set cell-gcm-context-data callback *gcm-context*
                      (hle-opd-address (hle-index "cellGcmSys" "cellGcmCallback")))
           (mem-write 32 context *gcm-context*)
           cell_ok))))

(defhle "cellGcmSys" "cellGcmGetConfiguration" ((config u32))
  (:returns void)
  (guest-set cell-gcm-config local-address config rsx-local-base)
  (guest-set cell-gcm-config io-address config *gcm-io-address*)
  (guest-set cell-gcm-config local-size config rsx-local-size)
  (guest-set cell-gcm-config io-size config *gcm-io-size*)
  (guest-set cell-gcm-config memory-frequency config 650000000)
  (guest-set cell-gcm-config core-frequency config 500000000))

(defhle "cellGcmSys" "cellGcmGetControlRegister" ()
  (:returns u32)
  *gcm-control*)

(defhle "cellGcmSys" "cellGcmGetDefaultCommandWordSize" ()
  (:returns u32)
  *gcm-command-size*)

(defhle "cellGcmSys" "cellGcmGetDefaultSegmentWordSize" ()
  (:returns u32)
  *gcm-segment-size*)

(defhle "cellGcmSys" "cellGcmInitDefaultFifoMode" ((mode s32)) cell_ok)
(defhle "cellGcmSys" "cellGcmSetDefaultFifoSize" ((buffer-size u32) (segment-size u32)) cell_ok)

(defhle "cellGcmSys" "cellGcmSetDefaultCommandBuffer" ()
  (:returns void)
  (unless (= *gcm-context-pointer* 0)
    (mem-write 32 *gcm-context-pointer* *gcm-context*)))

(defhle "cellGcmSys" "cellGcmSetDefaultCommandBufferAndSegmentWordSize" ((buffer-size u32) (segment-size u32))
  (if (or (/= (guest-ref cell-gcm-control put *gcm-control*) #x1000)
          (/= (guest-ref cell-gcm-control get *gcm-control*) #x1000)
          (< buffer-size (* 2 segment-size)) (>= segment-size #x80000000))
      cell_gcm_error_failure
      (progn (setq *gcm-command-size* buffer-size *gcm-segment-size* segment-size)
             cell_ok)))

;;; ---- labels and reports --------------------------------------------------------------------------

;; what LV2's RSX context leaves in each label's four words (rpcs3/Emu/Cell/lv2/sys_rsx.cpp, sys_rsx_context_allocate
;; [RPCS3], facts only): no label reads 0 before the program writes it, and a program that waits for a label to
;; pass a count before its first write there goes on at once
(defconstant gcm-label-word-0 #x1337C0D3)
(defconstant gcm-label-word-1 #x1337BABE)
(defconstant gcm-label-word-2 #x1337BEEF)
(defconstant gcm-label-word-3 #x1337F001)

(defun gcm-initial-labels ()
  "the label area as the program first finds it: every label LV2's four words, but label 1, the flip's, which
   holds 0 while no flip is owed (rsx-flip clears its 16 bytes; cellGcmSetWaitFlip waits for that 0)"
  (dotimes (i 256)
    (unless (= i 1)
      (let ((a (+ *gcm-labels* (* 16 i))))
        (mem-write 32 a gcm-label-word-0)
        (mem-write 32 (+ a 4) gcm-label-word-1)
        (mem-write 32 (+ a 8) gcm-label-word-2)
        (mem-write 32 (+ a 12) gcm-label-word-3)))))

(defhle "cellGcmSys" "cellGcmGetLabelAddress" ((index u8))
  (:returns u32)
  (+ *gcm-labels* (* 16 index)))

(defun gcm-report-address (index location)
  (declare (type (unsigned-byte 32) index location))
  (if (= location cell_gcm_location_main)
      (rsx-io *gcm-rsx* (wrap 32 (+ gcm-report-main (* 16 (ldb (byte 20 0) index)))))
      (+ *gcm-labels* #x1400 (* 16 (ldb (byte 11 0) index)))))

(defhle "cellGcmSys" "cellGcmGetReportDataAddressLocation" ((index u32) (location u32))
  (:returns u32)
  (gcm-report-address index location))

(defhle "cellGcmSys" "cellGcmGetReportDataAddress" ((index u32))
  (:returns u32)
  (gcm-report-address index cell_gcm_location_local))

(defhle "cellGcmSys" "cellGcmGetReportDataLocation" ((index u32) (location u32))
  (:returns u32)
  (gcm-service)
  (mem-read 32 (+ (gcm-report-address index location) 8)))

(defhle "cellGcmSys" "cellGcmGetReport" ((type u32) (index u32))
  (:returns u32)
  (gcm-service)
  (if (or (< type 1) (> type 5))
      #xFFFFFFFF
      (mem-read 32 (+ (gcm-report-address index cell_gcm_location_local) 8))))

(defhle "cellGcmSys" "cellGcmGetTimeStamp" ((index u32))
  (:returns u64)
  (gcm-service)
  (mem-read 64 (gcm-report-address index cell_gcm_location_local)))

(defhle "cellGcmSys" "cellGcmGetTimeStampLocation" ((index u32) (location u32))
  (:returns u64)
  (gcm-service)
  (mem-read 64 (gcm-report-address index location)))

;;; ---- the IO map ----------------------------------------------------------------------------------

(defhle "cellGcmSys" "cellGcmAddressToOffset" ((address u32) (offset u32))
  (cond ((= offset 0) cell_gcm_error_failure)
        ((and (>= address rsx-local-base) (< (- address rsx-local-base) rsx-local-size))
         (mem-write 32 offset (- address rsx-local-base))
         cell_ok)
        ((= (gcm-io-offset address) #xFFFFFFFF) cell_gcm_error_failure)
        (t (mem-write 32 offset (gcm-io-offset address))
           cell_ok)))

(defhle "cellGcmSys" "cellGcmIoOffsetToAddress" ((io u32) (address u32))
  (let ((ea (rsx-io *gcm-rsx* io)))
    (if (or (= ea 0) (= address 0))
        cell_gcm_error_failure
        (progn (mem-write 32 address ea) cell_ok))))

(defhle "cellGcmSys" "cellGcmGetOffsetTable" ((table u32))
  (:returns void)
  (guest-set cell-gcm-offset-table io-address table *gcm-offset-table*)
  (guest-set cell-gcm-offset-table ea-address table (+ *gcm-offset-table* 6144)))

(defhle "cellGcmSys" "cellGcmGetMaxIoMapSize" ()
  (:returns u32)
  (- (ash (gcm-io-pages) 20) *gcm-reserved*))

(defhle "cellGcmSys" "cellGcmReserveIoMapSize" ((size u32))
  (cond ((/= (logand size #xFFFFF) 0) cell_gcm_error_invalid_alignment)
        ((> (+ size *gcm-reserved*) (ash (gcm-io-pages) 20)) cell_gcm_error_invalid_value)
        (t (setq *gcm-reserved* (+ *gcm-reserved* size)) cell_ok)))

(defhle "cellGcmSys" "cellGcmUnreserveIoMapSize" ((size u32))
  (cond ((/= (logand size #xFFFFF) 0) cell_gcm_error_invalid_alignment)
        ((> size *gcm-reserved*) cell_gcm_error_invalid_value)
        (t (setq *gcm-reserved* (- *gcm-reserved* size)) cell_ok)))

(defun gcm-map-checked (ea io size)
  (declare (type (unsigned-byte 32) ea io size))
  (cond ((or (= size 0) (/= (logand ea #xFFFFF) 0) (/= (logand io #xFFFFF) 0) (/= (logand size #xFFFFF) 0))
         cell_gcm_error_failure)
        ((or (= *gcm-control* 0) (> (+ (ash io -20) (ash size -20)) (gcm-io-pages))) cell_gcm_error_failure)
        (t (gcm-map ea io size) cell_ok)))

(defhle "cellGcmSys" "cellGcmMapEaIoAddress" ((ea u32) (io u32) (size u32))
  (gcm-trace "cellGcmMapEaIoAddress" ea io size)
  (gcm-map-checked ea io size))

(defhle "cellGcmSys" "cellGcmMapEaIoAddressWithFlags" ((ea u32) (io u32) (size u32) (flags u32))
  (gcm-trace "cellGcmMapEaIoAddressWithFlags" ea io size flags)
  (gcm-map-checked ea io size))

(defhle "cellGcmSys" "cellGcmMapMainMemory" ((ea u32) (size u32) (offset u32))
  (gcm-trace "cellGcmMapMainMemory" ea size)
  (if (or (= size 0) (/= (logand ea #xFFFFF) 0) (/= (logand size #xFFFFF) 0) (= *gcm-control* 0))
      cell_gcm_error_failure
      (let ((pages (ash size -20)) (limit (- (gcm-io-pages) (ash *gcm-reserved* -20))))
        (dotimes (io limit cell_gcm_error_no_io_page_table)
          (when (and (<= (+ io pages) limit) (gcm-io-free-p io pages))
            (gcm-map ea (ash io 20) size)
            (mem-write 32 offset (ash io 20))
            (gcm-trace "  -> io" (ash io 20))
            (return cell_ok))))))

(defhle "cellGcmSys" "cellGcmMapLocalMemory" ((address u32) (size u32))
  (mem-write 32 address rsx-local-base)
  (mem-write 32 size rsx-local-size)
  cell_ok)

(defhle "cellGcmSys" "cellGcmUnmapIoAddress" ((io u32))
  ;; unmaps the run of pages mapped together from IO
  (if (or (/= (logand io #xFFFFF) 0) (>= (ash io -20) 512)
          (= (aref (rsx-io-map *gcm-rsx*) (ash io -20)) #xFFFF))
      cell_gcm_error_failure
      (let ((n 0) (first-ea (aref (rsx-io-map *gcm-rsx*) (ash io -20))))
        (loop while (and (< (+ (ash io -20) n) 512)
                         (= (aref (rsx-io-map *gcm-rsx*) (+ (ash io -20) n)) (+ first-ea n)))
              do (setq n (+ n 1)))
        (gcm-unmap io (ash n 20))
        cell_ok)))

(defhle "cellGcmSys" "cellGcmUnmapEaIoAddress" ((ea u32))
  (let ((io (gcm-io-offset ea)))
    (if (= io #xFFFFFFFF)
        cell_gcm_error_failure
        (call-hle "cellGcmSys" "cellGcmUnmapIoAddress" cpu (logand io #xFFF00000)))))

;;; ---- display buffers and flips -------------------------------------------------------------------

(defun time-flip-check ()
  "the flip log's line (timeline.lisp) when the RSX flipped since the last one"
  (unless (= (rsx-flips *gcm-rsx*) *time-flips*)
    (time-flip-line *gcm-rsx* (sched-usec) (clock-now))))

(defhle "cellGcmSys" "cellGcmSetDisplayBuffer"
    ((id u8) (offset u32) (pitch u32) (width u32) (height u32))
  (gcm-trace "cellGcmSetDisplayBuffer" id offset pitch width height)
  (if (> id 7)
      cell_gcm_error_failure
      (let ((r *gcm-rsx*) (info (+ *gcm-display-info* (* id (guest-sizeof cell-gcm-display-info)))))
        (setf (aref (rsx-display-offset r) id) offset (aref (rsx-display-pitch r) id) pitch
              (aref (rsx-display-width r) id) width (aref (rsx-display-height r) id) height)
        (when (> (+ id 1) (rsx-display-count r)) (setf (rsx-display-count r) (+ id 1)))
        (unless (= *gcm-display-info* 0)
          (guest-set cell-gcm-display-info offset info offset)
          (guest-set cell-gcm-display-info pitch info pitch)
          (guest-set cell-gcm-display-info width info width)
          (guest-set cell-gcm-display-info height info height))
        cell_ok)))

(defhle "cellGcmSys" "cellGcmGetDisplayInfo" ()
  (:returns u32)
  *gcm-display-info*)

(defhle "cellGcmSys" "cellGcmGetCurrentDisplayBufferId" ((id u32))
  (mem-write 8 id (rsx-flip-buffer *gcm-rsx*))
  cell_ok)

(defhle "cellGcmSys" "cellGcmGetFlipStatus" ()
  (:returns u32)
  (gcm-service)
  (rsx-flip-status *gcm-rsx*))

(defhle "cellGcmSys" "cellGcmResetFlipStatus" ()
  (:returns void)
  (setf (rsx-flip-status *gcm-rsx*) cell_gcm_display_flip_status_waiting))

(defhle "cellGcmSys" "cellGcmSetFlipStatus" ()
  (:returns void)
  (setf (rsx-flip-status *gcm-rsx*) cell_gcm_display_flip_status_done))

(defhle "cellGcmSys" "cellGcmSetFlipMode" ((mode u32))
  (:returns void)
  (gcm-trace "cellGcmSetFlipMode" mode)
  (unless (or (= mode cell_gcm_display_hsync) (= mode cell_gcm_display_vsync)
              (= mode cell_gcm_display_hsync_with_noise))
    (lib:say 0 "gcm: cellGcmSetFlipMode: mode " (udec mode) " is none of 1 (HSYNC), 2 (VSYNC) and 3"
             " (HSYNC_WITH_NOISE); flips show at once, as in HSYNC"))
  (setq *gcm-flip-mode* mode)
  (setf (rsx-flip-sync *gcm-rsx*) (if (= mode cell_gcm_display_vsync) 1 0)))

(defhle "cellGcmSys" "cellGcmSetFlipHandler" ((handler u32))
  (:returns void)
  (gcm-trace "cellGcmSetFlipHandler" handler)
  (setq *gcm-flip-handler* handler))

(defhle "cellGcmSys" "cellGcmSetVBlankHandler" ((handler u32))
  (:returns void)
  (gcm-trace "cellGcmSetVBlankHandler" handler)
  (setq *gcm-vblank-handler* handler))

(defhle "cellGcmSys" "cellGcmSetSecondVHandler" ((handler u32))
  (:returns void)
  (gcm-trace "cellGcmSetSecondVHandler" handler)
  (setq *gcm-second-v-handler* handler))

(defhle "cellGcmSys" "cellGcmSetUserHandler" ((handler u32))
  (:returns void)
  (gcm-trace "cellGcmSetUserHandler" handler)
  (setq *gcm-user-handler* handler))

(defhle "cellGcmSys" "cellGcmSetQueueHandler" ((handler u32))
  (:returns void)
  (gcm-trace "cellGcmSetQueueHandler" handler)
  (setq *gcm-queue-handler* handler))

(defhle "cellGcmSys" "cellGcmSetGraphicsHandler" ((handler u32))
  (:returns void)
  (setq *gcm-graphics-handler* handler))

(defun gcm-flip-command (context id)
  "write the flip of display buffer ID at CONTEXT's current position, where
   GCM-ROOM-P made room for 2 words -> ID, or an error"
  (declare (type (unsigned-byte 32) context id))
  (gcm-trace "flip" context id)
  (if (> id 7)
      cell_gcm_error_failure
      (progn (gcm-command context (gcm-method GCM_FLIP_COMMAND) 1 id 0)
             id)))

;; the head the system library queues and flips in each of these calls
(defconstant gcm-flip-head 1)

(defun gcm-flip-queue-find (index take)
  "the display buffer queued under flip INDEX, looked for from the index taken
   last to the one given last as the system library does -> the buffer, or
   #xFF when INDEX is not queued; with TAKE 1 the queue is taken up to INDEX"
  (declare (type (unsigned-byte 32) index) (type (unsigned-byte 8) take))
  (let ((i *gcm-flip-queue-read*) (buffer #xFF))
    (declare (type (unsigned-byte 32) i buffer))
    (loop while (and (= buffer #xFF) (/= i *gcm-flip-queue-write*)) do
      (setq i (logand (+ i 1) 7))
      (when (= i index) (setq buffer (aref *gcm-flip-queue* i))))
    (when (and (/= buffer #xFF) (= take 1)) (setq *gcm-flip-queue-read* (logand index 7)))
    buffer))

(defhle "cellGcmSys" "cellGcmSetPrepareFlip" ((context u32) (id u32))
  ;; the console's: display buffer ID is queued under the flip index after the last given, the FIFO gets the
  ;; queue method and no flip (cellGcmSetFlipImmediate flips it), and the result is that index [PS3GCMSYS]. The
  ;; commands the library adds after the queue method by its mode are not modelled
  (let ((index (logand (+ *gcm-flip-queue-write* 1) 7)))
    (gcm-trace "prepare flip" context id index)
    (cond ((> id 7)
           (lib:say 0 "gcm: cellGcmSetPrepareFlip: display buffer " (udec id) " is none of 0 to 7:"
                    " CELL_GCM_ERROR_FAILURE")
           cell_gcm_error_failure)
          ((= index *gcm-flip-queue-read*)
           (lib:say 0 "gcm: cellGcmSetPrepareFlip: the flip queue is full (7 buffers not flipped yet, under the"
                    " flip indices after " (udec *gcm-flip-queue-read*) " up to " (udec *gcm-flip-queue-write*)
                    "): display buffer " (udec id) " is not queued: CELL_GCM_ERROR_FAILURE")
           cell_gcm_error_failure)
          ((not (gcm-room-p context 2)) (hle-retry cpu *gcm-control*))
          (t (setf (aref *gcm-flip-queue* index) id)
             (setq *gcm-flip-queue-write* index)
             (gcm-command context (+ (gcm-method GCM_DRIVER_QUEUE) (* 4 gcm-flip-head)) 1 id 0)
             index))))

(defhle "cellGcmSys" "cellGcmSetFlip" ((context u32) (id u32))
  ;; the flip and the commands before it go to the RSX now; the flip's time is
  ;; when it shows (gcm-service, gcm-vblank)
  (cond ((not (gcm-room-p context 2)) (hle-retry cpu *gcm-control*))
        ((= (gcm-flip-command context id) cell_gcm_error_failure) cell_gcm_error_failure)
        (t (gcm-flush context) cell_ok)))

(defhle "cellGcmSys" "_cellGcmSetFlipCommand" ((context u32) (id u32))
  (:returns void)
  (if (gcm-room-p context 2) (gcm-flip-command context id) (hle-retry cpu *gcm-control*)))

(defhle "cellGcmSys" "_cellGcmSetFlipCommandWithWaitLabel" ((context u32) (id u32) (label u32) (value u32))
  (:returns void)
  ;; wait for the label to hold VALUE, then flip: both in one segment
  (if (gcm-room-p context 5)
      (progn (gcm-command context (gcm-method NV406E_SEMAPHORE_OFFSET) 2 (* 16 (ldb (byte 8 0) label)) value)
             (gcm-flip-command context id))
      (hle-retry cpu *gcm-control*)))

(defhle "cellGcmSys" "cellGcmSetFlipImmediate" ((index u8))
  ;; the flip of the display buffer cellGcmSetPrepareFlip queued under flip INDEX, the queue taken up to it, without
  ;; the FIFO [PS3GCMSYS]: at once in HSYNC, or held until the next vblank in VSYNC mode (RPCS3's
  ;; RSXDisplayEngine.cpp [RPCS3], facts only); an index not queued is CELL_GCM_ERROR_FAILURE
  (gcm-trace "flip immediate" index)
  (let ((id (gcm-flip-queue-find index 1)))
    (cond ((= id #xFF)
           (if (= *gcm-flip-queue-read* *gcm-flip-queue-write*)
               (lib:say 0 "gcm: cellGcmSetFlipImmediate: flip index " (udec index) " is not queued (the queue is"
                        " empty: flip index " (udec *gcm-flip-queue-read*) " was given and taken last):"
                        " CELL_GCM_ERROR_FAILURE")
               (lib:say 0 "gcm: cellGcmSetFlipImmediate: flip index " (udec index) " is not queued (the queued"
                        " ones are the flip indices after " (udec *gcm-flip-queue-read*) " up to "
                        (udec *gcm-flip-queue-write*) "): CELL_GCM_ERROR_FAILURE"))
           cell_gcm_error_failure)
          ((= *gcm-flip-mode* cell_gcm_display_vsync)
           (setq *gcm-imm-flip-pending* 1 *gcm-imm-flip-id* id)
           cell_ok)
          (t (rsx-flip *gcm-rsx* id)
             (setq *gcm-last-flip-time* (clock-now))
             cell_ok))))

(defhle "cellGcmSys" "cellGcmGetDisplayBufferByFlipIndex" ((index u32))
  ;; the display buffer queued under flip INDEX, the queue left as it is; -1 when the index is not queued
  ;; [PS3GCMSYS]
  (let ((id (gcm-flip-queue-find index 0)))
    (if (= id #xFF) #xFFFFFFFF id)))

(defhle "cellGcmSys" "cellGcmSetWaitFlip" ((context u32))
  (:returns void)
  ;; the FIFO waits until the last flip is done: label 1 is 0 (rsx-flip clears it)
  (if (gcm-room-p context 3)
      (gcm-command context (gcm-method NV406E_SEMAPHORE_OFFSET) 2 #x10 0)
      (hle-retry cpu *gcm-control*)))

(defhle "cellGcmSys" "cellGcmSetUserCommand" ((context u32) (cause u32))
  (:returns void)
  (if (gcm-room-p context 2)
      (gcm-command context (gcm-method GCM_SET_USER_COMMAND) 1 cause 0)
      (hle-retry cpu *gcm-control*)))

(defhle "cellGcmSys" "cellGcmGetLastFlipTime" ()
  (:returns u64)
  *gcm-last-flip-time*)

;; the time (system time, microseconds) of the last vblank of the second
;; field; the output is progressive, so of the last vblank
(defhle "cellGcmSys" "cellGcmGetLastSecondVTime" ()
  (:returns u64)
  *gcm-last-vblank-time*)

(defhle "cellGcmSys" "cellGcmGetVBlankCount" ()
  (:returns u64)
  *gcm-vblank-count*)

(defhle "cellGcmSys" "cellGcmGetCurrentField" ()
  (:returns u32)
  0)

(defun gcm-frequency-name (second)
  "say which call: cellGcmSetSecondVFrequency when SECOND is 1, else cellGcmSetVBlankFrequency"
  (declare (type (unsigned-byte 8) second))
  (if (= second 1)
      (lib:say-on 0 "gcm: cellGcmSetSecondVFrequency")
      (lib:say-on 0 "gcm: cellGcmSetVBlankFrequency")))

(defun gcm-frequency (second frequency current)
  "FREQUENCY when it is one of the three CELL_GCM_DISPLAY_FREQUENCY_ values,
   else CURRENT, after saying both; at 59.94 Hz with a 50 Hz output, the
   handler follows the output's vblank, which is said (SECOND: 1 for the
   second-V call, 0 for the vblank one)"
  (declare (type (unsigned-byte 8) second) (type (unsigned-byte 32) frequency current))
  (cond ((not (<= cell_gcm_display_frequency_59_94hz frequency cell_gcm_display_frequency_disable))
         (gcm-frequency-name second)
         (lib:say 0 ": frequency " (udec frequency) " is none of 1 (59.94 Hz), 2 (the scanout's) and 3"
                  " (disabled): it keeps " (udec current))
         current)
        (t
         (when (and (= frequency cell_gcm_display_frequency_59_94hz)
                    (= (video-refresh-rate) cell_video_out_refresh_rate_50hz))
           (gcm-frequency-name second)
           (lib:say 0 ": frequency 1 (59.94 Hz) with a 50 Hz output: its handler is called at the output's"
                    " 50 Hz vblank"))
         frequency)))

(defhle "cellGcmSys" "cellGcmSetVBlankFrequency" ((frequency u32))
  (:returns void)
  (gcm-trace "cellGcmSetVBlankFrequency" frequency)
  (setq *gcm-vblank-frequency* (gcm-frequency 0 frequency *gcm-vblank-frequency*)))

(defhle "cellGcmSys" "cellGcmSetSecondVFrequency" ((frequency u32))
  (:returns void)
  (gcm-trace "cellGcmSetSecondVFrequency" frequency)
  (setq *gcm-second-v-frequency* (gcm-frequency 1 frequency *gcm-second-v-frequency*)))
(defhle "cellGcmSys" "cellGcmSetDebugOutputLevel" ((level s32)) (:returns void) nil)

;;; ---- tiles and z-cull ----------------------------------------------------------------------------

(defun gcm-set-tile (index location offset size pitch comp base bank)
  "check a tile region and record it in the guest's tile info -> CELL_OK or an error"
  (declare (type (unsigned-byte 32) index location offset size pitch comp base bank))
  (cond ((or (>= index 15) (>= base 2048) (>= bank 4)) cell_gcm_error_invalid_value)
        ((or (/= (logand offset #xFFFF) 0) (/= (logand size #xFFFF) 0) (/= (logand pitch #xFF) 0))
         cell_gcm_error_invalid_alignment)
        ((or (>= location 2) (and (/= comp 0) (or (< comp 7) (> comp 12)))) cell_gcm_error_invalid_enum)
        (t
         ;; TODO: the RSX does not untile; the tile region is recorded for the game
         (let ((t0 (+ *gcm-tile-info* (* index (guest-sizeof cell-gcm-tile-info))))
               (last (if (= size 0) 0 (- size 1))))
           (guest-set cell-gcm-tile-info tile t0
                      (logior (+ location 1) (ash bank 4) (ash (ash offset -16) 16) (ash location 31)))
           (guest-set cell-gcm-tile-info limit t0
                      (logior (ash (ash (wrap 32 (+ offset last)) -16) 16) (ash location 31)))
           (guest-set cell-gcm-tile-info pitch t0 (ash (ash pitch -8) 8))
           (guest-set cell-gcm-tile-info format t0
                      (wrap 32 (logior base (ash (+ base (ash last -16)) 13) (ash comp 26) (ash 1 30)))))
         cell_ok)))

(defhle "cellGcmSys" "cellGcmSetTile"
    ((index u8) (location u8) (offset u32) (size u32) (pitch u32) (comp u8) (base u16) (bank u8))
  (gcm-trace "cellGcmSetTile" index location offset size pitch comp base bank)
  (gcm-set-tile index location offset size pitch comp base bank))

;; the same region without binding it (RPCS3's cellGcmSys.cpp [RPCS3]): the
;; tile is in effect from cellGcmBindTile on
(defhle "cellGcmSys" "cellGcmSetTileInfo"
    ((index u8) (location u8) (offset u32) (size u32) (pitch u32) (comp u8) (base u16) (bank u8))
  (gcm-trace "cellGcmSetTileInfo" index location offset size pitch comp base bank)
  (gcm-set-tile index location offset size pitch comp base bank))

(defhle "cellGcmSys" "cellGcmBindTile" ((index u8))
  (if (>= index 15) cell_gcm_error_invalid_value cell_ok))

(defhle "cellGcmSys" "cellGcmUnbindTile" ((index u8))
  (if (>= index 15) cell_gcm_error_invalid_value cell_ok))

(defhle "cellGcmSys" "cellGcmSetInvalidateTile" ((index u8)) (:returns void) nil)

(defhle "cellGcmSys" "cellGcmGetTileInfo" ()
  (:returns u32)
  *gcm-tile-info*)

(defun gcm-zcull (index offset width height start z-format aa-format direction format s-func s-ref s-mask)
  (declare (type (unsigned-byte 32) index offset width height start z-format aa-format direction format
                 s-func s-ref s-mask))
  (if (>= index 8)
      cell_gcm_error_invalid_value
      (let ((z (+ *gcm-zcull-info* (* index (guest-sizeof cell-gcm-zcull-info)))))
        (guest-set cell-gcm-zcull-info region z
                   (logior 1 (ash (ldb (byte 4 0) z-format) 4) (ash (ldb (byte 4 0) aa-format) 8)))
        (guest-set cell-gcm-zcull-info size z
                   (wrap 32 (logior (ash (ash width -6) 22) (ash (ash height -6) 6))))
        (guest-set cell-gcm-zcull-info start z (logand start (lognot #xFFF)))
        (guest-set cell-gcm-zcull-info offset z offset)
        (guest-set cell-gcm-zcull-info status0 z
                   (wrap 32 (logior (ash (ldb (byte 1 0) direction) 1) (ash (ldb (byte 1 0) format) 2)
                                    (ash (ldb (byte 4 0) s-func) 12) (ash (ldb (byte 8 0) s-ref) 16)
                                    (ash (ldb (byte 8 0) s-mask) 24))))
        (guest-set cell-gcm-zcull-info status1 z (logior #x2000 (ash #x20 16)))
        cell_ok)))

(defhle "cellGcmSys" "cellGcmBindZcull"
    ((index u8) (offset u32) (width u32) (height u32) (start u32) (z-format u32) (aa-format u32)
     (direction u32) (format u32) (s-func u32) (s-ref u32) (s-mask u32))
  (gcm-trace "cellGcmBindZcull" index offset width height)
  (gcm-zcull index offset width height start z-format aa-format direction format s-func s-ref s-mask))

(defhle "cellGcmSys" "cellGcmSetZcull"
    ((index u8) (offset u32) (width u32) (height u32) (start u32) (z-format u32) (aa-format u32)
     (direction u32) (format u32) (s-func u32) (s-ref u32) (s-mask u32))
  (:returns void)
  (gcm-zcull index offset width height start z-format aa-format direction format s-func s-ref s-mask))

(defhle "cellGcmSys" "cellGcmUnbindZcull" ((index u8))
  (if (>= index 8) cell_gcm_error_invalid_value cell_ok))

(defhle "cellGcmSys" "cellGcmGetZcullInfo" ()
  (:returns u32)
  *gcm-zcull-info*)

;; the pitches a tile takes
(declaim (type (simple-array (unsigned-byte 32) (33)) *gcm-tiled-pitches*))
(defparameter *gcm-tiled-pitches*
  (make-array 33 :element-type '(unsigned-byte 32)
                 :initial-contents '(#x0000 #x0200 #x0300 #x0400 #x0500 #x0600 #x0700 #x0800
                                     #x0A00 #x0C00 #x0D00 #x0E00 #x1000 #x1400 #x1800 #x1A00
                                     #x1C00 #x2000 #x2800 #x3000 #x3400 #x3800 #x4000 #x5000
                                     #x6000 #x6800 #x7000 #x8000 #xA000 #xC000 #xD000 #xE000
                                     #x10000)))

(defun gcm-tiled-pitch (size)
  "the smallest tile pitch that holds SIZE bytes (0 for 0 or above #x10000)"
  (declare (type (unsigned-byte 32) size))
  (dotimes (i 32 0)
    (when (and (< (aref *gcm-tiled-pitches* i) size) (<= size (aref *gcm-tiled-pitches* (+ i 1))))
      (return (aref *gcm-tiled-pitches* (+ i 1))))))

(defhle "cellGcmSys" "cellGcmGetTiledPitchSize" ((size u32))
  (:returns u32)
  (gcm-tiled-pitch size))

;; the bits past CELL_GCM_SYSTEM_MODE_MASK (1) have no meaning here: said
(defhle "cellGcmSys" "cellGcmInitSystemMode" ((mode u64))
  (gcm-trace "cellGcmInitSystemMode" mode)
  (setq *gcm-system-mode* mode)
  (when (/= (logand mode #xFFFFFFFFFFFFFFFE) 0)
    (lib:say 0 "gcm: cellGcmInitSystemMode: mode " (hex mode 16) " has bits past CELL_GCM_SYSTEM_MODE_IOMAP_512MB"
             " (1), which are not modelled; the IO space is " (udec (gcm-io-pages)) " MiB"))
  cell_ok)

(defhle-todo "cellGcmSys"
  "cellGcmTerminate" "cellGcmGetNotifyDataAddress"
  "cellGcmDumpGraphicsError" "cellGcmSortRemapEaIoAddress" "cellGcmInitCursor"
  "cellGcmSetCursorPosition" "cellGcmSetCursorDisable" "cellGcmSetCursorEnable" "cellGcmUpdateCursor"
  "cellGcmSetCursorImageOffset")

(defun gcm-report ()
  "a line on the RSX's FIFO: GET, PUT, why it stopped, and the words around GET"
  (let* ((rsx *gcm-rsx*) (control (rsx-control rsx)))
    (unless (= control 0)
      (let* ((get (mem-read 32 (+ control 4))) (ea (rsx-io rsx (wrap 32 (- get 8)))))
        (lib:say 0 "  rsx get " (hex get 8) " put " (hex (mem-read 32 control) 8) " status " (udec (rsx-status rsx))
                 " commands " (udec (rsx-commands rsx)) " words from get-8 " (hex (mem-read 32 ea) 8) " "
                 (hex (mem-read 32 (+ ea 4)) 8) " " (hex (mem-read 32 (+ ea 8)) 8) " " (hex (mem-read 32 (+ ea 12)) 8) " "
                 (hex (mem-read 32 (+ ea 16)) 8) " " (hex (mem-read 32 (+ ea 20)) 8))))))
