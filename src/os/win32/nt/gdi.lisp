;;;; gdi.lisp - the GDI handle table, the DC, font and stock records, and the display's device caps
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GDI side of win32u, from Wine 27c3907d5438 (dlls/win32u/gdiobj.c, dc.c, font.c, dce.c, driver.c,
;;;; mapping.c; include/ntgdi.h, include/wingdi.h, include/winuser.h; facts only: the code is ours).
;;;;
;;;; The client (dlls/gdi32/objects.c, dlls/gdi32/dc.c) reads two tables in guest memory, so both are guest
;;;; tables here:
;;;;
;;;;   +GDI-TABLE-BASE+  the handle table: GDI_MAX_HANDLE_COUNT (65536) entries of 24 bytes, a GDI_SHARED_MEMORY
;;;;                     ([WINESRC] include/ntgdi.h). The PEB's GdiSharedHandleTable (x64 offset F8h, [WINESRC]
;;;;                     include/winternl.h, PEB64) points at it ([WINESRC] dlls/win32u/gdiobj.c, init_gdi_shared).
;;;;   +GDI-ATTR-BASE+   the DC_ATTR blocks, 192 bytes each ([WINESRC] include/ntgdi.h, DC_ATTR). The entry's
;;;;                     UserPointer is its block (set_gdi_client_ptr); gdi32's get_dc_attr reads it, and
;;;;                     GetDeviceCaps gives FALSE without it ([WINESRC] dlls/gdi32/dc.c, get_dc_attr).
;;;;
;;;; Both areas are placed by nt/layout.lisp: the lead reserves +GDI-AREA-SIZE+ bytes from +GDI-TABLE-BASE+
;;;; (the vm regions start above them). The entry and DC_ATTR offsets are computed by hand from the header
;;;; (*(unverified)*: not compiled, not run).
;;;;
;;;; Handles ([WINESRC] dlls/win32u/gdiobj.c, alloc_gdi_handle, entry_to_handle): the handle is the entry's index
;;;; plus (Unique << 16), Unique = ExtType (7 bits) | StockFlag << 7 | Generation << 8, the generation 1..7Fh.
;;;; The stock objects are the entries 32 + their number (wingdi.h STOCK_LAST 19; gdiobj.c, init_stock_objects).
;;;; The object records (1024 slots) are kept by xspe; an entry's Object field is the record's slot.
;;;;
;;;; Each gap is named once (GDI-GAP, said with say); a refused call gives Wine's failure value.

(in-package :os.win32)

;;; ---- the sizes, the areas and the constants -------------------------------------------------------------

(defconstant +gdi-handle-max+ #x10000)      ; GDI_MAX_HANDLE_COUNT ([WINESRC] include/ntgdi.h)
(defconstant +gdi-entry-size+ 24)           ; sizeof GDI_HANDLE_ENTRY (computed from include/ntgdi.h, *(unverified)*)
(defconstant +gdi-first-handle+ 32)         ; FIRST_GDI_HANDLE ([WINESRC] dlls/win32u/gdiobj.c)
(defconstant +gdi-attr-size+ #xC0)          ; sizeof DC_ATTR, x64 (computed from include/ntgdi.h, *(unverified)*)
(defconstant +gdi-attr-max+ 64)             ; the DC_ATTR pool: 64 blocks (xspe's cap, said when full)
(defconstant +gdi-attr-base+ (+ +gdi-table-base+ #x180000)) ; +gdi-table-base+: nt/layout.lisp
(defconstant +gdi-area-size+ (+ #x180000 (* 64 #xC0))) ; the bytes both tables take, from +GDI-TABLE-BASE+
(eval-when (:compile-toplevel :load-toplevel :execute)
  (assert (<= +gdi-area-size+ +gdi-area-max+) () "the GDI tables pass layout.lisp's +gdi-area-max+"))
(defconstant +gdi-obj-max+ 1024)            ; the object records (xspe's cap, said when full)
(defconstant +gdi-dce-max+ 64)              ; the DCEs: DCE_CACHE_SIZE ([WINESRC] dlls/win32u/dce.c)
(defconstant +gdi-lf-size+ 92)              ; sizeof LOGFONTW ([WINESRC] include/wingdi.h: 5 LONGs, 8 bytes, 32 WCHARs)
(defconstant +gdi-elf-size+ 348)            ; sizeof ENUMLOGFONTEXW (LOGFONTW + 64 + 32 + 32 WCHARs)
(defconstant +gdi-elfdv-size+ 420)          ; sizeof ENUMLOGFONTEXDVW (ENUMLOGFONTEXW + DESIGNVECTOR of 72 bytes)
(defconstant +gdi-err-invalid-handle+ 6)    ; ERROR_INVALID_HANDLE ([WINESRC] include/winerror.h)
(defconstant +gdi-err-invalid-parameter+ 87) ; ERROR_INVALID_PARAMETER ([WINESRC] include/winerror.h)
(defconstant +gdi-err-noaccess+ 998)        ; ERROR_NOACCESS ([WINESRC] include/winerror.h)
(defconstant +gdi-dce-cache-size+ 64)       ; DCE_CACHE_SIZE ([WINESRC] dlls/win32u/dce.c)

;; the handle table's entry fields (offsets; [WINESRC] include/ntgdi.h, GDI_HANDLE_ENTRY, computed)
(defconstant +gdi-e-object+ 0)              ; UINT64: the record's slot here
(defconstant +gdi-e-owner+ 8)               ; ULONG: ProcessId, Lock, Count (0 here)
(defconstant +gdi-e-unique+ 12)             ; USHORT: ExtType (bits 0-6), StockFlag (bit 7), Generation (high byte)
(defconstant +gdi-e-type+ 14)               ; UCHAR: ExtType & 1Fh; 0 for a free entry
(defconstant +gdi-e-flags+ 15)              ; UCHAR
(defconstant +gdi-e-user+ 16)               ; UINT64: the DC_ATTR block of a DC (set_gdi_client_ptr)

;; the DC_ATTR's fields (offsets; [WINESRC] include/ntgdi.h, DC_ATTR, computed with natural alignment)
(defconstant +gdi-a-hdc+ 0)
(defconstant +gdi-a-disabled+ 4)
(defconstant +gdi-a-save-level+ 8)
(defconstant +gdi-a-bk-color+ 12)
(defconstant +gdi-a-brush-color+ 16)
(defconstant +gdi-a-pen-color+ 20)
(defconstant +gdi-a-text-color+ 24)
(defconstant +gdi-a-cur-pos+ 28)
(defconstant +gdi-a-graphics-mode+ 36)
(defconstant +gdi-a-arc-direction+ 40)
(defconstant +gdi-a-layout+ 44)
(defconstant +gdi-a-text-align+ 48)
(defconstant +gdi-a-bk-mode+ 50)
(defconstant +gdi-a-poly-fill+ 52)
(defconstant +gdi-a-rop-mode+ 54)
(defconstant +gdi-a-rel-abs+ 56)
(defconstant +gdi-a-stretch+ 58)
(defconstant +gdi-a-map-mode+ 60)
(defconstant +gdi-a-char-extra+ 64)
(defconstant +gdi-a-mapper-flags+ 68)
(defconstant +gdi-a-vis-rect+ 72)           ; RECT: left, top, right, bottom
(defconstant +gdi-a-miter+ 88)              ; FLOAT
(defconstant +gdi-a-brush-org+ 92)
(defconstant +gdi-a-wnd-org+ 100)
(defconstant +gdi-a-wnd-ext+ 108)           ; SIZE: cx, cy
(defconstant +gdi-a-vport-org+ 116)
(defconstant +gdi-a-vport-ext+ 124)
(defconstant +gdi-a-virtual-res+ 132)
(defconstant +gdi-a-virtual-size+ 140)
(defconstant +gdi-a-font-cp+ 148)
(defconstant +gdi-a-emf-bounds+ 152)
(defconstant +gdi-a-emf+ 168)
(defconstant +gdi-a-abort-proc+ 176)
(defconstant +gdi-a-print+ 184)

;; the object types (NTGDI_OBJ_*, [WINESRC] include/ntgdi.h: the type in bits 16-22)
(defconstant +gdi-ot-dc+ #x010000)
(defconstant +gdi-ot-pal+ #x080000)
(defconstant +gdi-ot-bitmap+ #x090000)
(defconstant +gdi-ot-font+ #x0A0000)
(defconstant +gdi-ot-brush+ #x100000)
(defconstant +gdi-ot-pen+ #x300000)
(defconstant +gdi-ot-memdc+ #x410000)       ; NTGDI_OBJ_MEMDC, a Wine extension ([WINESRC] include/ntgdi.h)

;; the stock objects (their numbers: [WINESRC] include/wingdi.h; their entries: 32 + number)
(defconstant +gdi-s-white-brush+ 0)
(defconstant +gdi-s-black-brush+ 4)
(defconstant +gdi-s-white-pen+ 6)
(defconstant +gdi-s-black-pen+ 7)
(defconstant +gdi-s-system-font+ 13)
(defconstant +gdi-s-default-palette+ 15)
(defconstant +gdi-s-dc-brush+ 18)
(defconstant +gdi-s-dc-pen+ 19)
(defconstant +gdi-s-default-bitmap+ 20)    ; STOCK_LAST + 1 ([WINESRC] dlls/win32u/gdiobj.c, init_stock_objects)
(defconstant +gdi-s-count+ 24)              ; STOCK_LAST + 5: the entries made system and stock

;; the DCX_* flags ([WINESRC] include/winuser.h) and the class styles ([WINESRC] include/winuser.rh)
(defconstant +dcx-window+ #x00000001)
(defconstant +dcx-cache+ #x00000002)
(defconstant +dcx-norestattrs+ #x00000004)
(defconstant +dcx-clipchildren+ #x00000008)
(defconstant +dcx-clipsiblings+ #x00000010)
(defconstant +dcx-parentclip+ #x00000020)
(defconstant +dcx-usestyle+ #x00010000)
(defconstant +dcx-clip-flags+ #x39)         ; PARENTCLIP | CLIPSIBLINGS | CLIPCHILDREN | WINDOW (dce.c)
(defconstant +dcx-user-flags+ #x3D)         ; clip flags | NORESETATTRS (dce.c, NtUserGetDCEx)
(defconstant +gdi-cs-owndc+ #x00000020)
(defconstant +gdi-cs-classdc+ #x00000040)
(defconstant +gdi-cs-parentdc+ #x00000080)

;; the gaps, said once each (GDI-GAP)
(defconstant +gdi-gaps+ 16)
(defconstant +gdi-g-open+ 0)
(defconstant +gdi-g-open-args+ 1)
(defconstant +gdi-g-display-bmp+ 2)
(defconstant +gdi-g-stock+ 3)
(defconstant +gdi-g-handles+ 4)
(defconstant +gdi-g-dib+ 5)
(defconstant +gdi-g-vis+ 6)
(defconstant +gdi-g-owndc+ 7)
(defconstant +gdi-g-font+ 8)
(defconstant +gdi-g-name+ 9)
(defconstant +gdi-g-getobj+ 10)
(defconstant +gdi-g-drvcaps+ 11)
(defconstant +gdi-g-caps+ 12)
(defconstant +gdi-g-screen+ 13)
(defconstant +gdi-g-reset+ 15)

;;; ---- the state -----------------------------------------------------------------------------------------

;; the object records, by slot: in use (USED), the type (NTGDI_OBJ_*), the table entry, the selection count (SEL),
;; deleted while selected (DEL), system (SYS: a stock object, not deleted), the style and the width and colour of
;; a pen or brush (STYLE, WIDTH, COLOR), a bitmap's height (HEIGHT), a font's LOGFONTW bytes (FONT), a DC's
;; DC_ATTR block (ATTR), its display flag (DISP), its selected pen, brush, font and bitmap (handles), its DCE
;; (DCE + 1, 0 for none)
(declaim (type (simple-array u8 (#.+gdi-obj-max+)) *go-used* *go-del* *go-sys* *go-disp*)
         (type (simple-array u32 (#.+gdi-obj-max+)) *go-type* *go-entry* *go-sel* *go-style* *go-width*
               *go-height* *go-color* *go-pen* *go-brush* *go-hfont* *go-bmp* *go-pal* *go-dce*)
         (type (simple-array u64 (#.+gdi-obj-max+)) *go-attr*)
         (type (simple-array u8 (#.(* +gdi-obj-max+ +gdi-lf-size+))) *go-font*))
(defparameter *go-used* (make-array +gdi-obj-max+ :element-type 'u8 :initial-element 0))
(defparameter *go-del* (make-array +gdi-obj-max+ :element-type 'u8 :initial-element 0))
(defparameter *go-sys* (make-array +gdi-obj-max+ :element-type 'u8 :initial-element 0))
(defparameter *go-disp* (make-array +gdi-obj-max+ :element-type 'u8 :initial-element 0))
(defparameter *go-type* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-entry* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-sel* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-style* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-width* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-height* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-color* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-pen* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-brush* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-hfont* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-bmp* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-pal* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-dce* (make-array +gdi-obj-max+ :element-type 'u32 :initial-element 0))
(defparameter *go-attr* (make-array +gdi-obj-max+ :element-type 'u64 :initial-element 0))
(defparameter *go-font* (make-array (* +gdi-obj-max+ +gdi-lf-size+) :element-type 'u8 :initial-element 0))

;; the DC_ATTR pool (USED), the DCEs: in use (DCE-USED), the DC (DCE-HDC), the window (DCE-HWND), the flags
;; (DCE-FLAGS), the count (DCE-COUNT)
(declaim (type (simple-array u8 (#.+gdi-attr-max+)) *attr-used*)
         (type (simple-array u8 (#.+gdi-dce-max+)) *dce-used*)
         (type (simple-array u32 (#.+gdi-dce-max+)) *dce-hdc* *dce-flags* *dce-count*)
         (type (simple-array u64 (#.+gdi-dce-max+)) *dce-hwnd*))
(defparameter *attr-used* (make-array +gdi-attr-max+ :element-type 'u8 :initial-element 0))
(defparameter *dce-used* (make-array +gdi-dce-max+ :element-type 'u8 :initial-element 0))
(defparameter *dce-hdc* (make-array +gdi-dce-max+ :element-type 'u32 :initial-element 0))
(defparameter *dce-hwnd* (make-array +gdi-dce-max+ :element-type 'u64 :initial-element 0))
(defparameter *dce-flags* (make-array +gdi-dce-max+ :element-type 'u32 :initial-element 0))
(defparameter *dce-count* (make-array +gdi-dce-max+ :element-type 'u32 :initial-element 0))

;; the table's free list (FREE: the first free entry, 0 none; linked through each free entry's Object, as Wine's
;; next_free), the next unused entry (UNUSED), and the gaps said
(declaim (type u32 *gdi-free* *gdi-unused*)
         (type (simple-array u8 (#.+gdi-gaps+)) *gdi-said*))
(defparameter *gdi-free* 0)
(defparameter *gdi-unused* +gdi-first-handle+)
(defparameter *gdi-said* (make-array +gdi-gaps+ :element-type 'u8 :initial-element 0))

;; a gap: said the first time (K is its +GDI-G-...+ number); the call goes on as Wine's failure value
(defmacro gdi-gap (k what)
  `(when (= (aref *gdi-said* ,k) 0)
     (setf (aref *gdi-said* ,k) 1)
     (say 0 ,what)))

;; (gdi-put n ea v): N bytes (1, 2, 4 or 8) of V at guest address EA, little-endian (a byte has no order)
(defmacro gdi-put (n ea v)
  (if (= n 1)
      `(mem-write 8 ,ea ,v)
      `(mem-write ,(* 8 n) ,ea ,v :le)))

;;; ---- the LOGFONTW bytes of a font record ----------------------------------------------------------------

;; [WINESRC] include/wingdi.h, LOGFONTW (lfHeight 0, lfWidth 4, lfWeight 16, lfCharSet 23, lfQuality 26,
;; lfPitchAndFamily 27, lfFaceName 28: 32 WCHARs)
(defun gdi-lf-put (slot off n v)
  "N bytes of V, little-endian, at offset OFF of font record SLOT's LOGFONTW"
  (declare (type u32 slot) (type u32 off n) (type s64 v))
  (let ((base (+ (* slot +gdi-lf-size+) off)))
    (declare (type u32 base))
    (dotimes (i n)
      (setf (aref *go-font* (+ base i)) (ldb (byte 8 (* 8 i)) v)))
    nil))

(defun gdi-lf-get-s32 (slot off)
  "the signed 32-bit LONG at offset OFF of font record SLOT's LOGFONTW"
  (declare (type u32 slot) (type u32 off))
  (let ((base (+ (* slot +gdi-lf-size+) off)) (v 0))
    (declare (type u32 base) (type u32 v))
    (dotimes (i 4)
      (setf v (logior v (ash (aref *go-font* (+ base i)) (* 8 i)))))
    (sext 32 v)))

(defun gdi-lf-zero (slot)
  (declare (type u32 slot))
  (dotimes (i +gdi-lf-size+)
    (setf (aref *go-font* (+ (* slot +gdi-lf-size+) i)) 0))
  nil)

;; (gdi-name-font FORM "text"): FORM's font record gets the literal's UTF-16 units at lfFaceName (the rest zero); FORM
;; is evaluated once; the units are written at compile time. It gives FORM's handle.
(defmacro gdi-name-font (form str)
  (let ((h (gensym "H")) (s (gensym "S")))
    `(let* ((,h ,form) (,s (gdi-slot-of ,h)))
       ,@(loop for c across str for i from 0
               collect `(gdi-lf-put ,s ,(+ 28 (* 2 i)) 2 ,(char-code c)))
       ,h)))

;;; ---- the handle table in guest memory -------------------------------------------------------------------

(defun gdi-entry-addr (idx)
  "the guest address of table entry IDX (24 bytes each)"
  (declare (type u32 idx))
  (+ +gdi-table-base+ (* idx +gdi-entry-size+)))

;; [WINESRC] include/ntgdi.h, GDI_HANDLE_ENTRY (the entry's Type, Unique and Object fields: the offsets above)
(defun gdi-entry-type (idx)
  (declare (type u32 idx))
  (mem-read 8 (+ (gdi-entry-addr idx) +gdi-e-type+)))

(defun gdi-entry-unique (idx)
  (declare (type u32 idx))
  (mem-read 16 (+ (gdi-entry-addr idx) +gdi-e-unique+) :le))

(defun gdi-entry-object (idx)
  "the record slot of entry IDX (its Object field)"
  (declare (type u32 idx))
  (mem-read 64 (gdi-entry-addr idx) :le))

;; [WINESRC] dlls/win32u/gdiobj.c, handle_entry (the index of a handle; the high word must be 0 or the entry's Unique)
(defun gdi-lookup (h)
  "the table index of GDI handle H, +GDI-HANDLE-MAX+ when H names no object in use"
  (declare (type u64 h))
  (let ((idx (ldb (byte 16 0) h)) (r +gdi-handle-max+))
    (declare (type u32 idx r))
    (when (and (/= (gdi-entry-type idx) 0)
               (or (= (ldb (byte 16 16) h) 0) (= (ldb (byte 16 16) h) (gdi-entry-unique idx))))
      (setq r idx))
    r))

;; [WINESRC] dlls/win32u/gdiobj.c, entry_to_handle (the index with the entry's Unique in the high word)
(defun gdi-handle-of (idx)
  "the full handle of table entry IDX"
  (declare (type u32 idx))
  (logior idx (ash (gdi-entry-unique idx) 16)))

;; [WINESRC] dlls/win32u/gdiobj.c, alloc_gdi_handle (the free list first, then the next unused entry)
(defun gdi-entry-take ()
  "a free table entry's index, 0 when the table is full"
  (let ((idx 0))
    (declare (type u32 idx))
    (cond ((/= *gdi-free* 0)
           (setq idx *gdi-free*)
           (setq *gdi-free* (gdi-entry-object idx)))
          ((< *gdi-unused* +gdi-handle-max+)
           (setq idx *gdi-unused*)
           (incf *gdi-unused*)))
    idx))

;; [WINESRC] dlls/win32u/gdiobj.c, alloc_gdi_handle (Object = the record, ExtType = type >> 16, Type = ExtType & 1Fh,
;; Generation counts 1..7Fh: the next after 7Fh is 1; Owner, Flags, UserPointer cleared here)
(defun gdi-alloc-handle (slot ext)
  "the handle of record SLOT of type EXT (an NTGDI_OBJ_* value): its entry, 0 when the table is full (said)"
  (declare (type u32 slot ext))
  (let ((idx (gdi-entry-take)))
    (declare (type u32 idx))
    (if (= idx 0)
        (progn (gdi-gap +gdi-g-handles+ "win32: GDI: out of handles: the table's entries or the object records are all in use")
               0)
        (let* ((a (gdi-entry-addr idx))
               (ext7 (ldb (byte 7 0) (ash ext -16)))
               (gen (mem-read 8 (+ a (+ +gdi-e-unique+ 1))))
               (gen2 (if (= (+ gen 1) #x80) 1 (+ gen 1))))
          (declare (type u32 ext7 gen gen2))
          (gdi-put 8 (+ a +gdi-e-object+) slot)
          (gdi-put 4 (+ a +gdi-e-owner+) 0)
          (gdi-put 2 (+ a +gdi-e-unique+) (logior ext7 (ash gen2 8)))
          (gdi-put 1 (+ a +gdi-e-type+) (logand ext7 #x1F))
          (gdi-put 1 (+ a +gdi-e-flags+) 0)
          (gdi-put 8 (+ a +gdi-e-user+) 0)
          (gdi-handle-of idx)))))

;; [WINESRC] dlls/win32u/gdiobj.c, free_gdi_handle (Type 0, Object = the next free entry)
(defun gdi-free-entry (idx)
  (declare (type u32 idx))
  (let ((a (gdi-entry-addr idx)))
    (gdi-put 1 (+ a +gdi-e-type+) 0)
    (gdi-put 8 (+ a +gdi-e-object+) *gdi-free*)
    (setq *gdi-free* idx))
  nil)

;;; ---- the object records ---------------------------------------------------------------------------------

(defun gdi-obj-take ()
  "a free object record's slot, +GDI-OBJ-MAX+ when none is left"
  (let ((r +gdi-obj-max+))
    (declare (type u32 r))
    (dotimes (i +gdi-obj-max+)
      (when (and (= r +gdi-obj-max+) (= (aref *go-used* i) 0))
        (setq r i)))
    r))

;; [WINESRC] dlls/win32u/gdiobj.c, get_any_obj_ptr (the record of a handle, through its entry's Object)
(defun gdi-slot-of (h)
  "the record slot of handle H, +GDI-OBJ-MAX+ when H names no object"
  (declare (type u64 h))
  (let ((idx (gdi-lookup h)))
    (if (= idx +gdi-handle-max+) +gdi-obj-max+ (gdi-entry-object idx))))

(defun gdi-type-of (h)
  "the NTGDI_OBJ_* type of handle H, 0 when H names no object"
  (declare (type u64 h))
  (let ((s (gdi-slot-of h)))
    (if (= s +gdi-obj-max+) 0 (aref *go-type* s))))

(defun gdi-create (ext)
  "a new record of type EXT and its handle, cleared; 0 when the records or the table are full (said)"
  (declare (type u32 ext))
  (let ((slot (gdi-obj-take)))
    (declare (type u32 slot))
    (if (= slot +gdi-obj-max+)
        (progn (gdi-gap +gdi-g-handles+ "win32: GDI: out of handles: the table's entries or the object records are all in use")
               0)
        (let ((h (gdi-alloc-handle slot ext)))
          (when (/= h 0)
            (setf (aref *go-used* slot) 1
                  (aref *go-type* slot) ext
                  (aref *go-entry* slot) (ldb (byte 16 0) h)
                  (aref *go-sel* slot) 0
                  (aref *go-del* slot) 0
                  (aref *go-sys* slot) 0
                  (aref *go-disp* slot) 0
                  (aref *go-style* slot) 0
                  (aref *go-width* slot) 0
                  (aref *go-height* slot) 0
                  (aref *go-color* slot) 0
                  (aref *go-attr* slot) 0
                  (aref *go-pen* slot) 0
                  (aref *go-brush* slot) 0
                  (aref *go-hfont* slot) 0
                  (aref *go-bmp* slot) 0
                  (aref *go-pal* slot) 0
                  (aref *go-dce* slot) 0)
            (gdi-lf-zero slot))
          h))))

(defun gdi-free-object (slot)
  "the record SLOT and its entry gone"
  (declare (type u32 slot))
  (gdi-free-entry (aref *go-entry* slot))
  (setf (aref *go-used* slot) 0 (aref *go-sel* slot) 0 (aref *go-del* slot) 0 (aref *go-sys* slot) 0)
  nil)

;; [WINESRC] dlls/win32u/gdiobj.c, create_brush (LOGBRUSH: style, colour; BS_SOLID 0, BS_NULL 1)
(defun gdi-brush-new (style color)
  (declare (type u32 style color))
  (let ((h (gdi-create +gdi-ot-brush+)))
    (when (/= h 0)
      (let ((s (gdi-slot-of h)))
        (setf (aref *go-style* s) style (aref *go-color* s) color)))
    h))

;; [WINESRC] dlls/win32u/gdiobj.c, create_pen (LOGPEN: style, width, colour; PS_SOLID 0, PS_NULL 5)
(defun gdi-pen-new (style width color)
  (declare (type u32 style width color))
  (let ((h (gdi-create +gdi-ot-pen+)))
    (when (/= h 0)
      (let ((s (gdi-slot-of h)))
        (setf (aref *go-style* s) style (aref *go-width* s) width (aref *go-color* s) color)))
    h))

;; [WINESRC] dlls/win32u/bitmap.c, NtGdiCreateBitmap (the width and height kept; no bits)
(defun gdi-bitmap-new (width height)
  (declare (type u32 width height))
  (let ((h (gdi-create +gdi-ot-bitmap+)))
    (when (/= h 0)
      (let ((s (gdi-slot-of h)))
        (setf (aref *go-width* s) width (aref *go-height* s) height)))
    h))

;; [WINESRC] dlls/win32u/palette.c, PALETTE_Init (the default palette's record; its entries are not kept: a gap)
(defun gdi-pal-new ()
  (gdi-create +gdi-ot-pal+))

;; [WINESRC] dlls/win32u/gdiobj.c, create_font (the LOGFONTW fields given; the rest zero: quality DEFAULT_QUALITY 0,
;; the face name empty; the pitch and family in lfPitchAndFamily)
(defun gdi-font-make (height width weight charset pitch)
  "a font of these LOGFONTW fields, its handle (0 when none is left)"
  (declare (type s64 height width weight) (type u32 charset pitch))
  (let ((h (gdi-create +gdi-ot-font+)))
    (when (/= h 0)
      (let ((s (gdi-slot-of h)))
        (gdi-lf-put s 0 4 height)
        (gdi-lf-put s 4 4 width)
        (gdi-lf-put s 16 4 weight)
        (gdi-lf-put s 23 1 charset)
        (gdi-lf-put s 27 1 pitch)))
    h))

;; [WINESRC] dlls/win32u/gdiobj.c, create_scaled_font (lfHeight = muldiv(lfHeight, dpi, 96)), and its copy
(defun gdi-font-dup (src dpi)
  "a font of SRC's LOGFONTW with the height scaled from 96 to DPI, its handle (0 when none is left)"
  (declare (type u64 src) (type s64 dpi))
  (let* ((h (gdi-create +gdi-ot-font+)) (ss (gdi-slot-of src)))
    (declare (type u32 ss))
    (when (and (/= h 0) (/= ss +gdi-obj-max+))
      (let ((s (gdi-slot-of h)))
        (dotimes (i +gdi-lf-size+)
          (setf (aref *go-font* (+ (* s +gdi-lf-size+) i)) (aref *go-font* (+ (* ss +gdi-lf-size+) i))))
        (gdi-lf-put s 0 4 (gdi-muldiv (gdi-lf-get-s32 s 0) dpi 96))))
    h))

(defun gdi-font-scale (h dpi)
  "font H's height scaled from 96 to DPI ([WINESRC] dlls/win32u/gdiobj.c, create_scaled_font)"
  (declare (type u64 h) (type s64 dpi))
  (let ((s (gdi-slot-of h)))
    (when (/= s +gdi-obj-max+)
      (gdi-lf-put s 0 4 (gdi-muldiv (gdi-lf-get-s32 s 0) dpi 96))))
  h)

;;; ---- the selection counts and the deletion ------------------------------------------------------------

;; [WINESRC] dlls/win32u/gdiobj.c, GDI_inc_ref_count (the selection count up; 0 when H names no object)
(defun gdi-inc (h)
  (declare (type u64 h))
  (let ((idx (gdi-lookup h)))
    (if (= idx +gdi-handle-max+)
        0
        (progn (incf (aref *go-sel* (gdi-entry-object idx))) h))))

;; [WINESRC] dlls/win32u/gdiobj.c, GDI_dec_ref_count (the count down; a deletion waiting for it runs at 0)
(defun gdi-dec (h)
  (declare (type u64 h))
  (let ((idx (gdi-lookup h)))
    (if (= idx +gdi-handle-max+)
        0
        (let ((s (gdi-entry-object idx)))
          (declare (type u32 s))
          (when (> (aref *go-sel* s) 0) (decf (aref *go-sel* s)))
          (when (and (= (aref *go-sel* s) 0) (/= (aref *go-del* s) 0))
            (setf (aref *go-del* s) 0)
            (gdi-delete-object h))
          1))))

;; [WINESRC] dlls/win32u/gdiobj.c, NtGdiDeleteObjectApp (no object: FALSE; a system object: TRUE, kept; an object
;; in use: marked, deleted at its last deselection, TRUE; else its delete: TRUE)
(defun gdi-delete-object (h)
  (declare (type u64 h))
  (let ((idx (gdi-lookup h)))
    (if (= idx +gdi-handle-max+)
        0
        (let ((s (gdi-entry-object idx)))
          (declare (type u32 s))
          (cond ((/= (aref *go-sys* s) 0) 1)
                ((/= (aref *go-sel* s) 0) (setf (aref *go-del* s) 1) 1)
                (t (gdi-delete-now s)))))))

(defun gdi-delete-now (s)
  "the delete of record S by its type: a DC's (DC_DeleteObject), else the record freed"
  (declare (type u32 s))
  (let ((ext (aref *go-type* s)))
    (if (or (= ext +gdi-ot-dc+) (= ext +gdi-ot-memdc+))
        (gdi-dc-delete s)
        (progn (gdi-free-object s) 1))))

;; [WINESRC] dlls/win32u/dc.c, free_dc_ptr (the selections' counts down: pen, brush, font, and the bitmap of a
;; memory DC) and DC_DeleteObject (a cache DCE is deleted with its DC: delete_dce; an owned one is not deleted)
(defun gdi-dc-delete (s)
  (declare (type u32 s))
  (let ((d (aref *go-dce* s)))
    (declare (type u32 d))
    (if (and (/= d 0) (= (logand (aref *dce-flags* (1- d)) +dcx-cache+) 0))
        1
        (progn
          (when (/= d 0)
            (setf (aref *dce-used* (1- d)) 0 (aref *go-dce* s) 0))
          (gdi-dec (aref *go-pen* s))
          (gdi-dec (aref *go-brush* s))
          (gdi-dec (aref *go-hfont* s))
          (when (= (aref *go-disp* s) 0)
            (gdi-dec (aref *go-bmp* s)))
          (gdi-attr-free (aref *go-attr* s))
          (gdi-free-object s)
          1))))

;;; ---- the DC_ATTR blocks in guest memory -----------------------------------------------------------------

;; [WINESRC] dlls/win32u/dc.c, alloc_dc_attr (the DC_ATTR blocks of a pool shared with the client: here a fixed area)
(defun gdi-attr-addr (i)
  (declare (type u32 i))
  (+ +gdi-attr-base+ (* i +gdi-attr-size+)))

(defun gdi-attr-take ()
  "a free DC_ATTR block's index, +GDI-ATTR-MAX+ when none is left"
  (let ((r +gdi-attr-max+))
    (declare (type u32 r))
    (dotimes (i +gdi-attr-max+)
      (when (and (= r +gdi-attr-max+) (= (aref *attr-used* i) 0))
        (setq r i)))
    (when (/= r +gdi-attr-max+)
      (setf (aref *attr-used* r) 1))
    r))

(defun gdi-attr-free (a)
  (declare (type u64 a))
  (let ((i (floor (- a +gdi-attr-base+) +gdi-attr-size+)))
    (when (and (>= i 0) (< i +gdi-attr-max+))
      (setf (aref *attr-used* i) 0)))
  nil)

(defun gdi-attr-zero (a)
  (declare (type u64 a))
  (dotimes (i (floor +gdi-attr-size+ 8))
    (gdi-put 8 (+ a (* 8 i)) 0))
  nil)

;; [WINESRC] dlls/win32u/dc.c, set_initial_dc_state (the attributes of a new DC: origins and extents 0 and 1,
;; miter limit 10.0f (bits 41200000h), ROP R2_COPYPEN 13, ALTERNATE, BLACKONWHITE, ABSOLUTE, OPAQUE, white brush
;; and background, black pen and text, MM_TEXT 1, GM_COMPATIBLE 1, AD_COUNTERCLOCKWISE 1, CP_ACP 0)
(defun gdi-attr-defaults (a)
  (declare (type u64 a))
  (gdi-put 4 (+ a +gdi-a-save-level+) 0)
  (gdi-put 4 (+ a +gdi-a-bk-color+) #xFFFFFF)
  (gdi-put 4 (+ a +gdi-a-brush-color+) #xFFFFFF)
  (gdi-put 4 (+ a +gdi-a-pen-color+) 0)
  (gdi-put 4 (+ a +gdi-a-text-color+) 0)
  (gdi-put 8 (+ a +gdi-a-cur-pos+) 0)
  (gdi-put 4 (+ a +gdi-a-graphics-mode+) 1)
  (gdi-put 4 (+ a +gdi-a-arc-direction+) 1)
  (gdi-put 4 (+ a +gdi-a-layout+) 0)
  (gdi-put 2 (+ a +gdi-a-text-align+) 0)
  (gdi-put 2 (+ a +gdi-a-bk-mode+) 2)
  (gdi-put 2 (+ a +gdi-a-poly-fill+) 1)
  (gdi-put 2 (+ a +gdi-a-rop-mode+) 13)
  (gdi-put 2 (+ a +gdi-a-rel-abs+) 1)
  (gdi-put 2 (+ a +gdi-a-stretch+) 1)
  (gdi-put 4 (+ a +gdi-a-map-mode+) 1)
  (gdi-put 4 (+ a +gdi-a-char-extra+) 0)
  (gdi-put 4 (+ a +gdi-a-mapper-flags+) 0)
  (gdi-put 4 (+ a +gdi-a-miter+) #x41200000)
  (gdi-put 8 (+ a +gdi-a-brush-org+) 0)
  (gdi-put 8 (+ a +gdi-a-wnd-org+) 0)
  (gdi-put 4 (+ a +gdi-a-wnd-ext+) 1)
  (gdi-put 4 (+ a +gdi-a-wnd-ext+ 4) 1)
  (gdi-put 8 (+ a +gdi-a-vport-org+) 0)
  (gdi-put 4 (+ a +gdi-a-vport-ext+) 1)
  (gdi-put 4 (+ a +gdi-a-vport-ext+ 4) 1)
  (gdi-put 8 (+ a +gdi-a-virtual-res+) 0)
  (gdi-put 4 (+ a +gdi-a-font-cp+) 0)
  nil)

;; [WINESRC] dlls/win32u/dc.c, alloc_dc_ptr (the DC_ATTR block, the stock black pen, white brush, system font
;; and default palette selected with their counts up, the entry's UserPointer = the block: set_gdi_client_ptr;
;; the DC's bitmap is set by the caller). Returns the handle, 0 when none is left (said).
(defun gdi-dc-new (ext)
  (declare (type u32 ext))
  (let ((ai (gdi-attr-take)))
    (declare (type u32 ai))
    (if (= ai +gdi-attr-max+)
        (progn (gdi-gap +gdi-g-handles+ "win32: GDI: out of DC attribute blocks (64 DCs)") 0)
        (let ((h (gdi-create ext)))
          (if (= h 0)
              (progn (setf (aref *attr-used* ai) 0) 0)
              (let* ((s (gdi-slot-of h))
                     (a (gdi-attr-addr ai))
                     (idx (ldb (byte 16 0) h)))
                (declare (type u32 s idx) (type u64 a))
                (gdi-attr-zero a)
                (setf (aref *go-attr* s) a)
                (setf (aref *go-pen* s) (gdi-inc (gdi-stock +gdi-s-black-pen+))
                      (aref *go-brush* s) (gdi-inc (gdi-stock 0))
                      (aref *go-hfont* s) (gdi-inc (gdi-stock +gdi-s-system-font+))
                      (aref *go-pal* s) (gdi-stock +gdi-s-default-palette+))
                (gdi-put 8 (+ (gdi-entry-addr idx) +gdi-e-user+) a)
                (gdi-put 4 (+ a +gdi-a-hdc+) h)
                (gdi-attr-defaults a)
                h))))))

;; the handle of stock object N: its entry 32 + N, the client's GetStockObject index ([WINESRC] dlls/gdi32/objects.c,
;; GetStockObject: entry_to_handle(handle_entry(obj + FIRST_GDI_HANDLE)))
(defun gdi-stock (n)
  (declare (type u32 n))
  (gdi-handle-of (+ +gdi-first-handle+ n)))

;; [WINESRC] dlls/win32u/dc.c, reset_dc_state (the defaults again; the stock pen, brush and font selected)
(defun gdi-dc-reset (s)
  (declare (type u32 s))
  (let ((a (aref *go-attr* s)))
    (gdi-attr-defaults a)
    (gdi-put 4 (+ a +gdi-a-save-level+) 0))
  (gdi-select-pen s (gdi-stock +gdi-s-black-pen+))
  (gdi-select-brush s (gdi-stock 0))
  (gdi-select-font-slot s (gdi-stock +gdi-s-system-font+))
  (gdi-gap +gdi-g-reset+ "win32: ReleaseDC: a DC's state is reset at its release (Wine resets it at its next use)")
  nil)

;; [WINESRC] dlls/win32u/dc.c, reset_dc_state and DC_InitDC (the pen, brush and font selected: the new counted up, the
;; old counted down; NtGdiSelectPen and NtGdiSelectBrush themselves are not made: their stubs stay)
(defun gdi-select-pen (s h)
  (declare (type u32 s) (type u64 h))
  (let ((old (aref *go-pen* s)))
    (gdi-inc h)
    (setf (aref *go-pen* s) h)
    (gdi-dec old)
    old))

(defun gdi-select-brush (s h)
  (declare (type u32 s) (type u64 h))
  (let ((old (aref *go-brush* s)))
    (gdi-inc h)
    (setf (aref *go-brush* s) h)
    (gdi-dec old)
    old))

(defun gdi-select-font-slot (s h)
  (declare (type u32 s) (type u64 h))
  (let ((old (aref *go-hfont* s)))
    (gdi-inc h)
    (setf (aref *go-hfont* s) h)
    (gdi-dec old)
    old))

;;; ---- the DC handle, the DC state's enabled flag ----------------------------------------------------------

;; [WINESRC] dlls/win32u/dc.c, get_dc_obj (a DC or a memory DC: its slot; else ERROR_INVALID_HANDLE)
(defun gdi-dc-slot (h)
  "the record slot of DC handle H; +GDI-OBJ-MAX+ when H names no object (no error set), and with
   ERROR_INVALID_HANDLE set when the object is no DC"
  (declare (type u64 h))
  (let ((s (gdi-slot-of h)))
    (declare (type u32 s))
    (cond ((= s +gdi-obj-max+) +gdi-obj-max+)
          ((or (= (aref *go-type* s) +gdi-ot-dc+) (= (aref *go-type* s) +gdi-ot-memdc+)) s)
          (t (wnd-err +gdi-err-invalid-handle+) +gdi-obj-max+))))

;; [WINESRC] dlls/win32u/dc.c, get_dc_ptr (the DC's slot, +GDI-OBJ-MAX+ when H is no DC or the DC is disabled: its
;; DC_ATTR's disabled flag, DCHF_DISABLEDC; gdi32's get_dc_attr reads the same flag)
(defun gdi-dc-ptr (h)
  (declare (type u64 h))
  (let ((s (gdi-dc-slot h)))
    (declare (type u32 s))
    (if (or (= s +gdi-obj-max+)
            (/= (mem-read 32 (+ (aref *go-attr* s) +gdi-a-disabled+) :le) 0))
        +gdi-obj-max+
        s)))

;;; ---- the display's device caps --------------------------------------------------------------------------

;; [WINESRC] dlls/win32u/mapping.c, muldiv (a * b / c rounded half away from zero; -1 for c 0 or an overflow)
(defun gdi-muldiv (a b c)
  "Wine's muldiv of signed 64-bit integers, the result as a 32-bit value or -1"
  (declare (type s64 a b c))
  (if (= c 0)
      -1
      (let ((aa a) (cc c))
        (declare (type s64 aa cc))
        (when (< cc 0)
          (setq aa (- aa) cc (- cc)))
        (let ((ret (if (or (and (< aa 0) (< b 0)) (and (>= aa 0) (>= b 0)))
                       (values (truncate (+ (* aa b) (values (truncate cc 2))) cc))
                       (values (truncate (- (* aa b) (values (truncate cc 2))) cc)))))
          (declare (type s64 ret))
          (if (or (> ret 2147483647) (< ret -2147483647)) -1 ret)))))

;; [WINESRC] dlls/win32u/sysparams.c, NtUserGetSystemMetrics, and host window 0 (src/lib/window.lisp): the
;; screen's pixels; with no host window the width is 640 and the height 480 (driver.c, nulldrv_GetDeviceCaps:
;; SM_CXSCREEN, else 640; SM_CYSCREEN, else 480)
(defun gdi-horz ()
  (if (= *wnd-host* +wnd-max+)
      (progn (gdi-gap +gdi-g-screen+ "win32: device caps: no host window: the screen is 640 by 480 (Wine's fallback)") 640)
      (let ((w (ldb (byte 16 0) (host-win-get 0 win-pixels))))
        (if (= w 0) 640 w))))

(defun gdi-vert ()
  (if (= *wnd-host* +wnd-max+)
      480
      (let ((h (ldb (byte 16 16) (host-win-get 0 win-pixels))))
        (if (= h 0) 480 h))))

;; [WINESRC] dlls/win32u/driver.c, nulldrv_GetDeviceCaps (VREFRESH: the mode's frequency, else 1)
(defun gdi-refresh ()
  (if (= *wnd-host* +wnd-max+)
      1
      (let ((r (host-win-get 0 win-refresh)))
        (if (= r 0) 1 r))))

;; [WINESRC] dlls/win32u/driver.c, nulldrv_GetDeviceCaps (the caps of a raster display: the null driver's answers;
;; the screen's pixels, the system DPI, 32 bits a pixel, no palette, the capability bits as Wine's)
(defun gdi-caps (cap)
  "the display DC's capability CAP (wingdi.h numbers)"
  (declare (type s32 cap))
  (let ((horz (gdi-horz)) (vert (gdi-vert)) (dpi (wnd-dpi-host)))
    (declare (type s64 horz vert dpi))
    (case cap
      (0 #x4000)                                    ; DRIVERVERSION
      (2 1)                                         ; TECHNOLOGY: DT_RASDISPLAY
      (4 (gdi-muldiv horz 254 (* dpi 10)))          ; HORZSIZE
      (6 (gdi-muldiv vert 254 (* dpi 10)))          ; VERTSIZE
      (8 horz)                                      ; HORZRES
      (10 vert)                                     ; VERTRES
      (12 32)                                       ; BITSPIXEL
      (14 1)                                        ; PLANES
      (16 -1)                                       ; NUMBRUSHES
      (18 -1)                                       ; NUMPENS
      (20 0)                                        ; NUMMARKERS
      (22 0)                                        ; NUMFONTS
      (24 -1)                                       ; NUMCOLORS: 32 bits, above 4: -1
      (26 0)                                        ; PDEVICESIZE
      (28 (logior #x1 #x2 #x4 #x8 #x10 #x20 #x40 #x80 #x100))  ; CURVECAPS
      (30 (logior #x2 #x4 #x8 #x10 #x20 #x40 #x80))            ; LINECAPS
      (32 (logior #x1 #x2 #x4 #x8 #x10 #x20 #x40 #x80))        ; POLYGONALCAPS
      (34 (logior #x1 #x2 #x4 #x10 #x20 #x40 #x80 #x100 #x800 #x1000 #x2000 #x4000)) ; TEXTCAPS
      (36 1)                                        ; CLIPCAPS: CP_RECTANGLE
      (38 (logior #x1 #x8 #x10 #x80 #x200 #x400 #x800 #x1000 #x2000 #x8000)) ; RASTERCAPS, no RC_PALETTE
      (40 36)                                       ; ASPECTX
      (42 36)                                       ; ASPECTY
      (44 51)                                       ; ASPECTXY: (int)(hypot(36, 36) + 0.5), computed by hand *(unverified)*
      (88 dpi)                                      ; LOGPIXELSX
      (90 dpi)                                      ; LOGPIXELSY
      (94 0)                                        ; CAPS1
      (104 0)                                       ; SIZEPALETTE
      (106 20)                                      ; NUMRESERVED
      (108 24)                                      ; COLORRES: 32 bits: min(24, 32)
      ((110 111 112 113 114 115) 0)                 ; PHYSICAL*, SCALINGFACTOR*
      (116 (gdi-refresh))                           ; VREFRESH
      (117 vert)                                    ; DESKTOPVERTRES
      (118 horz)                                    ; DESKTOPHORZRES (the screen: no monitor model)
      ((119 120 121) 0)                             ; BLTALIGNMENT, SHADEBLENDCAPS, COLORMGMTCAPS
      (t (gdi-gap +gdi-g-caps+ "win32: NtGdiGetDeviceCaps: an unsupported capability: 0 (Wine's FIXME)")
         0))))

;;; ---- the DCs: open, memory, the calls' bodies -----------------------------------------------------------

;; [WINESRC] dlls/win32u/dc.c, NtGdiOpenDCW (the display: the window bitmap, the visible rectangle
;; (0, 0, DESKTOPHORZRES, DESKTOPVERTRES); the display DC's bitmap is not counted)
(defun gdi-open-display ()
  "the display's DC, 0 when none is left"
  (let ((h (gdi-dc-new +gdi-ot-dc+)))
    (when (/= h 0)
      (let* ((s (gdi-slot-of h))
             (a (aref *go-attr* s)))
        (setf (aref *go-disp* s) 1
              (aref *go-bmp* s) (gdi-stock +gdi-s-default-bitmap+))
        (gdi-gap +gdi-g-display-bmp+ "win32: a display DC's bitmap is the stock 1 by 1 bitmap: the screen surface is not made")
        (gdi-put 4 (+ a +gdi-a-vis-rect+) 0)
        (gdi-put 4 (+ a +gdi-a-vis-rect+ 4) 0)
        (gdi-put 4 (+ a +gdi-a-vis-rect+ 8) (gdi-caps 118))
        (gdi-put 4 (+ a +gdi-a-vis-rect+ 12) (gdi-caps 117))))
    h))

;; [WINESRC] dlls/win32u/dc.c, NtGdiOpenDCW (is_display selects the display's driver; a driver DC is the spool's:
;; not made here). Wine's own display opens pass is_display TRUE (dlls/win32u/dce.c, sysparams.c, opengl.c).
(defun gdi-open-dc (device devmode is-display)
  (declare (type u64 device devmode) (type s64 is-display))
  (cond ((= is-display 0)
         (gdi-gap +gdi-g-open+ "win32: NtGdiOpenDCW: a driver DC (not the display: the print spool) is not made")
         0)
        (t
         (when (or (/= device 0) (/= devmode 0))
           (gdi-gap +gdi-g-open-args+ "win32: NtGdiOpenDCW: the device name and the DEVMODE are not read: the display"))
         (gdi-open-display))))

;; [WINESRC] dlls/win32u/dc.c, NtGdiCreateCompatibleDC (a memory DC: the visible rectangle (0, 0, 1, 1), the
;; stock 1 by 1 bitmap selected with its count up; the DIB driver is not made: a gap)
(defun gdi-create-compatible-dc (hdc)
  (declare (type u64 hdc))
  (if (and (/= hdc 0) (= (gdi-dc-ptr hdc) +gdi-obj-max+))
      0
      (progn
        (gdi-gap +gdi-g-dib+ "win32: NtGdiCreateCompatibleDC: a memory DC has no bitmap and no drawing (the DIB driver is not made)")
        (let ((h (gdi-dc-new +gdi-ot-memdc+)))
          (when (/= h 0)
            (let* ((s (gdi-slot-of h))
                   (a (aref *go-attr* s)))
              (setf (aref *go-bmp* s) (gdi-inc (gdi-stock +gdi-s-default-bitmap+)))
              (gdi-put 4 (+ a +gdi-a-vis-rect+) 0)
              (gdi-put 4 (+ a +gdi-a-vis-rect+ 4) 0)
              (gdi-put 4 (+ a +gdi-a-vis-rect+ 8) 1)
              (gdi-put 4 (+ a +gdi-a-vis-rect+ 12) 1)))
          h))))

;; [WINESRC] dlls/win32u/dc.c, NtGdiGetDeviceCaps (the DC's device's caps: the display's, the null driver's; a
;; memory DC's are the DIB driver's, not made: a gap)
(defun gdi-get-device-caps (hdc cap)
  (declare (type u64 hdc) (type s32 cap))
  (let ((s (gdi-dc-ptr hdc)))
    (declare (type u32 s))
    (cond ((= s +gdi-obj-max+) 0)
          ((= (aref *go-disp* s) 0)
           (gdi-gap +gdi-g-drvcaps+ "win32: NtGdiGetDeviceCaps: a memory DC's caps (the DIB driver's) are not made")
           0)
          (t (gdi-caps cap)))))

;; [WINESRC] dlls/win32u/dc.c, NtGdiHfontCreate's size test and [WINESRC] dlls/win32u/font.c, NtGdiHfontCreate (a
;; LOGFONTW, or an ENUMLOGFONTEXW / ENUMLOGFONTEXDVW whose LOGFONTW is taken; the other sizes: ERROR_INVALID_PARAMETER)
(defun gdi-font-from (lf)
  (declare (type u64 lf))
  (let ((h (gdi-create +gdi-ot-font+)))
    (when (/= h 0)
      (let ((s (gdi-slot-of h)))
        (dotimes (i +gdi-lf-size+)
          (setf (aref *go-font* (+ (* s +gdi-lf-size+) i)) (mem-read 8 (+ lf i))))))
    h))

(defun gdi-hfont-create (lf size)
  (declare (type u64 lf) (type u32 size))
  (cond ((= lf 0) 0)
        ((or (= size +gdi-elf-size+) (= size +gdi-elfdv-size+))
         (when (or (/= (mem-read 16 (+ lf 92) :le) 0)
                   (/= (mem-read 16 (+ lf 220) :le) 0)
                   (/= (mem-read 16 (+ lf 284) :le) 0))
           (gdi-gap +gdi-g-name+ "win32: NtGdiHfontCreate: the full name, the style and the script of ENUMLOGFONTEX are not kept"))
         (gdi-font-from lf))
        ((= size +gdi-lf-size+) (gdi-font-from lf))
        (t (wnd-err +gdi-err-invalid-parameter+) 0)))

;; [WINESRC] dlls/win32u/font.c, FONT_GetObjectW (the LOGFONTW copied, at most its size; without a buffer, its size)
;; and NtGdiExtGetObjectW (a buffer whose address has no high bits is ERROR_NOACCESS)
(defun gdi-copy-lf (s buf n)
  (declare (type u32 s) (type u64 buf) (type u32 n))
  (dotimes (i n)
    (mem-write 8 (+ buf i) (aref *go-font* (+ (* s +gdi-lf-size+) i))))
  nil)

(defun gdi-ext-get-object (h count buf)
  (declare (type u64 h buf) (type s64 count))
  (let ((idx (gdi-lookup h)))
    (if (= idx +gdi-handle-max+)
        0
        (let ((s (gdi-entry-object idx)))
          (declare (type u32 s))
          (cond ((/= (aref *go-type* s) +gdi-ot-font+)
                 (gdi-gap +gdi-g-getobj+ "win32: NtGdiExtGetObjectW: only a font's LOGFONTW is given: a pen, a brush or a bitmap gives 0")
                 0)
                ((and (/= buf 0) (= (ash buf -16) 0))
                 (wnd-err +gdi-err-noaccess+)
                 0)
                ((= buf 0) +gdi-lf-size+)
                (t (let ((n (min count +gdi-lf-size+)))
                     ;; a count not above 0 copies nothing and gives 0 (Wine's memcpy of a negative size is undefined)
                     (if (<= n 0)
                         0
                         (progn (gdi-copy-lf s buf n) n)))))))))

;; [WINESRC] dlls/win32u/font.c, NtGdiSelectFont (the handle counted up, the DC's font replaced, the old one counted
;; down; the old handle is the result). The font is kept as its LOGFONTW: no rasterizer (said).
(defun gdi-select-font (hdc h)
  (declare (type u64 hdc h))
  (let ((s (gdi-dc-ptr hdc)))
    (declare (type u32 s))
    (cond ((= s +gdi-obj-max+) 0)
          ((= (gdi-inc h) 0) 0)
          ((/= (gdi-type-of h) +gdi-ot-font+)
           (gdi-dec h)
           0)
          (t (gdi-gap +gdi-g-font+ "win32: NtGdiSelectFont: the font is kept as its LOGFONTW: no rasterizer, so no glyphs")
             (gdi-select-font-slot s h)))))

;;; ---- the DCEs: the window's cache of display DCs --------------------------------------------------------

;; [WINESRC] dlls/win32u/dce.c, alloc_dce (a DCE: its display DC, its count 1, flags DCX_CACHE, no window)
(defun gdi-dce-alloc ()
  "a new cache DCE: its index, +GDI-DCE-MAX+ when none is left or its DC is not made"
  (let ((i +gdi-dce-max+))
    (declare (type u32 i))
    (dotimes (k +gdi-dce-max+)
      (when (and (= i +gdi-dce-max+) (= (aref *dce-used* k) 0))
        (setq i k)))
    (if (= i +gdi-dce-max+)
        (progn (gdi-gap +gdi-g-handles+ "win32: GDI: out of DCEs (64 cache DCs in use)") i)
        (let ((h (gdi-open-display)))
          (if (= h 0)
              +gdi-dce-max+
              (progn
                (setf (aref *dce-used* i) 1
                      (aref *dce-hdc* i) h
                      (aref *dce-hwnd* i) 0
                      (aref *dce-flags* i) +dcx-cache+
                      (aref *dce-count* i) 1)
                (setf (aref *go-dce* (gdi-slot-of h)) (+ i 1))
                i))))))

;; [WINESRC] dlls/win32u/dce.c, NtUserGetDCEx (the cache search: a DCE with the same window and clip flags is
;; reused; else an empty one (no window); else an unused one when the cache is full; else a new one. Its count
;; is 1 and its DC enabled.)
(defun gdi-dce-acquire (hw f)
  (declare (type u64 hw) (type u32 f))
  (let ((found +gdi-dce-max+) (empty +gdi-dce-max+) (unused +gdi-dce-max+) (count 0) (stop 0))
    (declare (type u32 found empty unused count stop))
    (dotimes (k +gdi-dce-max+)
      (when (and (= stop 0) (/= (aref *dce-used* k) 0))
        (incf count)
        (when (= (aref *dce-count* k) 0)
          (setq unused k)
          (if (= (aref *dce-hwnd* k) 0)
              (setq empty k)
              (when (and (= (aref *dce-hwnd* k) hw)
                         (= (logand (logxor (aref *dce-flags* k) f) +dcx-clip-flags+) 0))
                (setq found k stop 1))))))
    (when (= found +gdi-dce-max+) (setq found empty))
    (when (and (= found +gdi-dce-max+) (>= count +gdi-dce-cache-size+)) (setq found unused))
    (if (/= found +gdi-dce-max+)
        (let ((s (gdi-slot-of (aref *dce-hdc* found))))
          (declare (type u32 s))
          ;; DCHF_ENABLEDC: the DC's disabled flag down
          (setf (aref *dce-count* found) 1)
          (gdi-put 4 (+ (aref *go-attr* s) +gdi-a-disabled+) 0)
          found)
        (gdi-dce-alloc))))

;; [WINESRC] dlls/win32u/dce.c, NtUserGetDCEx (the window's DC for hwnd H with flags F: the DCE's window and flags
;; set; the visible and clip regions are not made: a gap). Returns the DC, 0 when refused.
(defun gdi-get-dcex (hwnd flags)
  (declare (type u64 hwnd) (type u32 flags))
  (let* ((style (if (= hwnd 0) 0 (wnd-get-long hwnd -16 4)))
         (hw (if (= hwnd 0) +wnd-desktop+ hwnd))
         (s (wnd-slot hw)))
    (declare (type u64 style hw) (type u32 s))
    (if (= s +wnd-max+)
        0
        (let ((f flags)
              (cls (aref *wc-style* (aref *wn-class* s))))
          (declare (type u32 f cls))
          (when (/= (logand f (logior +dcx-window+ +dcx-parentclip+)) 0)
            (setq f (logior f +dcx-cache+)))
          (when (/= (logand f +dcx-usestyle+) 0)
            (setq f (logand f (lognot (logior +dcx-clipchildren+ +dcx-clipsiblings+ +dcx-parentclip+))))
            (when (/= (logand style +wnd-ws-clipsiblings+) 0)
              (setq f (logior f +dcx-clipsiblings+)))
            (when (= (logand f +dcx-window+) 0)
              (when (/= (logand cls +gdi-cs-parentdc+) 0)
                (setq f (logior f +dcx-parentclip+)))
              (when (and (/= (logand style +wnd-ws-clipchildren+) 0) (= (logand style +wnd-ws-minimize+) 0))
                (setq f (logior f +dcx-clipchildren+)))))
          (when (/= (logand f +dcx-window+) 0)
            (setq f (logand f (lognot +dcx-clipchildren+))))
          (let ((parent (wnd-ancestor hw +wnd-ga-parent+)))
            (declare (type u64 parent))
            (when (or (= parent 0) (= parent +wnd-desktop+))
              (setq f (logior (logand f (lognot +dcx-parentclip+)) +dcx-clipsiblings+)))
            (when (/= (logand f (logior +dcx-clipsiblings+ +dcx-clipchildren+)) 0)
              (setq f (logand f (lognot +dcx-parentclip+))))
            (when (/= (logand f +dcx-parentclip+) 0)
              (let ((pstyle (wnd-get-long parent -16 4)))
                (declare (type u64 pstyle))
                (when (and (/= (logand style +wnd-ws-visible+) 0) (/= (logand pstyle +wnd-ws-visible+) 0))
                  (setq f (logand f (lognot +dcx-clipchildren+)))
                  (when (/= (logand pstyle +wnd-ws-clipsiblings+) 0)
                    (setq f (logior f +dcx-clipsiblings+)))))))
          (gdi-gap +gdi-g-vis+ "win32: NtUserGetDCEx: the visible region, the clip region and the RTL layout are not made")
          (if (and (= (logand f +dcx-cache+) 0) (/= (logand cls (logior +gdi-cs-classdc+ +gdi-cs-owndc+)) 0))
              (progn (gdi-gap +gdi-g-owndc+ "win32: NtUserGetDCEx: a window's own DC (CS_OWNDC, CS_CLASSDC) is not made: 0")
                     0)
              (let ((d (gdi-dce-acquire hw f)))
                (declare (type u32 d))
                (if (= d +gdi-dce-max+)
                    0
                    (progn
                      (setf (aref *dce-hwnd* d) hw)
                      (setf (aref *dce-flags* d)
                            (logior (logand (aref *dce-flags* d) (lognot +dcx-user-flags+))
                                    (logand f +dcx-user-flags+)))
                      (aref *dce-hdc* d)))))))))

;; [WINESRC] dlls/win32u/dce.c, release_dc (a DCE in use with a window: its state reset unless DCX_NORESETATTRS;
;; a cache DCE: its count 0 and its DC disabled, DCHF_DISABLEDC). TRUE for a release, FALSE otherwise.
(defun gdi-release-dc (hdc)
  (declare (type u64 hdc))
  (let ((s (gdi-dc-ptr hdc)))
    (declare (type u32 s))
    (if (= s +gdi-obj-max+)
        0
        (let ((d (aref *go-dce* s)))
          (declare (type u32 d))
          (if (or (= d 0) (= (aref *dce-count* (- d 1)) 0) (= (aref *dce-hwnd* (- d 1)) 0))
              0
              (let ((k (- d 1)))
                (declare (type u32 k))
                (when (= (logand (aref *dce-flags* k) +dcx-norestattrs+) 0)
                  (gdi-dc-reset s))
                (when (/= (logand (aref *dce-flags* k) +dcx-cache+) 0)
                  (setf (aref *dce-count* k) 0)
                  (gdi-put 4 (+ (aref *go-attr* s) +gdi-a-disabled+) 1))
                1))))))

;;; ---- the reset: the table, the stock objects --------------------------------------------------------------

;; [WINESRC] dlls/win32u/gdiobj.c, init_stock_objects (the brushes and pens 0-8, the scaled OEM font 9 (not a stock
;; number), the fonts 10-17, the DC brush 18, the DC pen 19, the 1 by 1 bitmap 20 (DEFAULT_BITMAP), the scaled
;; system, system fixed and GUI fonts 21-23; the ANSI set of default_fonts, the palette without entries)
(defun gdi-stock-init (dpi)
  (declare (type s64 dpi))
  (gdi-brush-new 0 #xFFFFFF)                                  ; 0 WHITE_BRUSH
  (gdi-brush-new 0 #xC0C0C0)                                  ; 1 LTGRAY_BRUSH
  (gdi-brush-new 0 #x808080)                                  ; 2 GRAY_BRUSH
  (gdi-brush-new 0 #x404040)                                  ; 3 DKGRAY_BRUSH
  (gdi-brush-new 0 #x000000)                                  ; 4 BLACK_BRUSH
  (gdi-brush-new 1 0)                                         ; 5 NULL_BRUSH (BS_NULL)
  (gdi-pen-new 0 0 #xFFFFFF)                                  ; 6 WHITE_PEN
  (gdi-pen-new 0 0 #x000000)                                  ; 7 BLACK_PEN
  (gdi-pen-new 5 0 #x000000)                                  ; 8 NULL_PEN (PS_NULL)
  (gdi-font-scale (gdi-font-make 12 0 400 255 #x31) dpi)      ; 9 the OEM font, scaled
  (gdi-font-make 12 0 400 255 #x31)                           ; 10 OEM_FIXED_FONT
  (gdi-name-font (gdi-font-make 12 0 400 0 #x31) "Courier")          ; 11 ANSI_FIXED_FONT
  (gdi-name-font (gdi-font-make 12 0 400 0 #x22) "MS Sans Serif")    ; 12 ANSI_VAR_FONT
  (gdi-name-font (gdi-font-make 16 7 700 0 #x22) "System")           ; 13 SYSTEM_FONT
  (gdi-name-font (gdi-font-make 16 0 700 0 #x22) "System")           ; 14 DEVICE_DEFAULT_FONT
  (gdi-pal-new)                                                      ; 15 DEFAULT_PALETTE
  (gdi-name-font (gdi-font-make 16 0 400 0 #x31) "Courier")          ; 16 SYSTEM_FIXED_FONT
  (gdi-name-font (gdi-font-make -11 0 400 0 #x22) "MS Shell Dlg")   ; 17 DEFAULT_GUI_FONT
  (gdi-brush-new 0 #xFFFFFF)                                  ; 18 DC_BRUSH
  (gdi-pen-new 0 0 #x000000)                                  ; 19 DC_PEN
  (gdi-bitmap-new 1 1)                                        ; 20 DEFAULT_BITMAP
  (gdi-font-dup (gdi-stock +gdi-s-system-font+) dpi)          ; 21 the system font, scaled
  (gdi-font-dup (gdi-stock 16) dpi)                           ; 22 the system fixed font, scaled
  (gdi-font-dup (gdi-stock 17) dpi)                           ; 23 the GUI font, scaled
  ;; the entries system and stock: their StockFlag (bit 7 of Unique) set ([WINESRC] gdiobj.c, init_stock_objects)
  (dotimes (i +gdi-s-count+)
    (let* ((idx (+ +gdi-first-handle+ i))
           (s (gdi-entry-object idx)))
      (declare (type u32 idx s))
      (setf (aref *go-sys* s) 1)
      (gdi-put 2 (+ (gdi-entry-addr idx) +gdi-e-unique+) (logior (gdi-entry-unique idx) #x80))))
  nil)

;; [WINESRC] dlls/win32u/gdiobj.c, init_gdi_shared and gdi_init (the table and the DC attributes cleared, the
;; table's first FIRST_GDI_HANDLE entries not used, the stock objects made, the PEB's GdiSharedHandleTable set:
;; x64 F8h, [WINESRC] include/winternl.h, PEB64). The stock fonts are made at the DPI of boot (the host window
;; is not open then: 96 unless set).
(defun gdi-reset ()
  "the GDI tables and records made empty, the stock objects made, the PEB's pointer set"
  (dotimes (idx +gdi-handle-max+)
    (let ((a (gdi-entry-addr idx)))
      (gdi-put 8 a 0)
      (gdi-put 8 (+ a 8) 0)
      (gdi-put 8 (+ a 16) 0)))
  (gdi-put 8 (+ +peb-base+ #xF8) +gdi-table-base+)
  (setq *gdi-free* 0 *gdi-unused* +gdi-first-handle+)
  (dotimes (s +gdi-obj-max+)
    (setf (aref *go-used* s) 0 (aref *go-del* s) 0 (aref *go-sys* s) 0 (aref *go-disp* s) 0
          (aref *go-sel* s) 0 (aref *go-attr* s) 0 (aref *go-dce* s) 0))
  (dotimes (i +gdi-attr-max+)
    (setf (aref *attr-used* i) 0)
    (gdi-attr-zero (gdi-attr-addr i)))
  (dotimes (k +gdi-dce-max+)
    (setf (aref *dce-used* k) 0 (aref *dce-hwnd* k) 0 (aref *dce-flags* k) 0 (aref *dce-count* k) 0))
  (dotimes (k +gdi-gaps+)
    (setf (aref *gdi-said* k) 0))
  (gdi-gap +gdi-g-stock+ "win32: GDI: the stock fonts are made at the boot DPI (the host window is not open then); the ANSI set; the default palette has no entries")
  (gdi-stock-init (wnd-dpi-host))
  nil)

;;; (end of nt/gdi.lisp)
