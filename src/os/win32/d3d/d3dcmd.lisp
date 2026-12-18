;;;; d3dcmd.lisp - the command list's recorded commands, run at ExecuteCommandLists: copies, targets, depth clears and state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A command list records its commands in a stream: a block of the title's memory whose address is the list
;;;; object's fourth word (+24, d3dobj.lisp). The stream's first 64 bytes hold the record count (u32 at +0); the
;;;; records follow, each 64 bytes: op (u32 at +0), the number of continuation records after it (u32 at +4), and
;;;; seven words at +8..+63. A copy is a head and one continuation; a state call with data (a root constant, a
;;;; descriptor heap list) has one continuation per 56 bytes of data. Reset empties the stream (d3-l-reset-cmds);
;;;; ExecuteCommandLists runs each list's records in order on the CPU (d3-cmd-execute, called by d3ddev.lisp's
;;;; d3-q-execute), on the records' memory.
;;;;
;;;; Facts: the order and the effects are vkd3d's (libs/vkd3d/libs/vkd3d/command.c, [WINE1123]); the argument
;;;; layouts are Wine's include/d3d12.idl ([WINE1123]). As vkd3d does, a command reads its arguments when it is
;;;; recorded (the copy regions and the footprints), and the memory is read and written when it runs.
;;;; The UNORM rounding of a depth is *(unverified)*: round to nearest, clamp to 0..1.

(in-package :os.win32)

(defconstant +d3-cmd-rec+ 64)                ; a record: op, continuations, seven words
(defconstant +d3-cmd-max+ 1000)              ; the records of a stream after its count record
(defconstant +d3-cmd-bytes+ 64064)           ; the stream: the count record and +d3-cmd-max+ records
(defconstant +d3-cmd-data+ 56)               ; the payload bytes of a continuation record (seven words)
(defconstant +d3-c-copy+ 1)                  ; a strided copy: the head (destination) and one continuation (source)
(defconstant +d3-c-dsv+ 4)                   ; a depth-stencil clear of one rectangle
(defconstant +d3-c-state+ 6)                 ; a state call: its vtable slot in a0, its scalars, its data in continuations

;;; ---- the stream of a list ------------------------------------------------------------------------------------

; xspe's own: the stream of the list object THIS, made at its first record (its word at +24 is 0 until then)
(defun d3-cmd-stream (this)
  "the stream of the list object THIS (word 3, +24), made at its first use -> its address, 0 when THIS is no list or no
   memory is left"
  (declare (type u64 this))
  (if (/= (d3-kind-of this) +d3-k-list+)
      0
      (let ((s (mem-read 64 (+ this 24) :le)))
        (declare (type u64 s))
        (when (= s 0)
          (setq s (vm-alloc +d3-cmd-bytes+))
          (when (/= s 0)
            (mem-write 32 s 0 :le)
            (mem-write 64 (+ this 24) s :le)))
        s)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_Close and d3d12_command_list_reset: a list records only
; while it is open (the reference state's flag, defdx12.lisp, dx12-cmdlist-close-at and dx12-cmdlist-reset-at)
(defun d3-cmd-open (this)
  "1 when the list THIS is recording, else 0"
  (declare (type u64 this))
  (if (and (= (d3-kind-of this) +d3-k-list+)
           (/= (aref (isa.dx12::dx12-state-cmdlist-opens *d3-dx12*)
                     (isa.dx12::dx12-cmdlist-slot (d3-payload this)))
               0))
      1
      0))

; xspe's own: the record of the stream of THIS after its count, advanced over one head and EXTRA continuations
(defun d3-cmd-reserve (this extra)
  "the first record of a command with EXTRA continuation records, the stream's count advanced over them -> the address,
   0 when the list is not recording or the stream is full (named once, d3-refuse)"
  (declare (type u64 this extra))
  (let ((s (d3-cmd-stream this)))
    (declare (type u64 s))
    (cond ((= s 0) (d3-refuse +d3-i-cmdfull+ "d3d12: a command list has no memory for its recorded commands: the command is not recorded" 0))
          ((= (d3-cmd-open this) 0)
           (d3-refuse +d3-i-cmdclosed+ "d3d12: a command recorded into a command list that is not recording: the command is not recorded" 0))
          (t (let ((c (mem-read 32 s :le)))
               (declare (type u64 c))
               (if (> (+ c 1 extra) +d3-cmd-max+)
                   (d3-refuse +d3-i-cmdfull+ "d3d12: a command list's recorded commands are full (1000 records): the command is not recorded" 0)
                   (progn (mem-write 32 s (+ c 1 extra) :le)
                          (+ s (* +d3-cmd-rec+ (+ c 1))))))))))

; xspe's own: one record, its op, its continuations and its seven words
(defun d3-cmd-put (rec op n a0 a1 a2 a3 a4 a5 a6)
  "the record REC: OP, N continuations, and the words A0..A6 (+8..+63)"
  (declare (type u64 rec op n a0 a1 a2 a3 a4 a5 a6))
  (mem-write 32 rec op :le)
  (mem-write 32 (+ rec 4) n :le)
  (mem-write 64 (+ rec 8) a0 :le)
  (mem-write 64 (+ rec 16) a1 :le)
  (mem-write 64 (+ rec 24) a2 :le)
  (mem-write 64 (+ rec 32) a3 :le)
  (mem-write 64 (+ rec 40) a4 :le)
  (mem-write 64 (+ rec 48) a5 :le)
  (mem-write 64 (+ rec 56) a6 :le)
  nil)

; xspe's own: word K of a record (K 0..6)
(defun d3-cmd-arg (rec k)
  "the word K (0..6) of the record REC"
  (declare (type u64 rec) (type u32 k))
  (mem-read 64 (+ rec 8 (* 8 k)) :le))

; xspe's own: the end address (exclusive) of a strided region of D slices of H rows of N bytes at BASE
(defun d3-cmd-end (base sl st d h n)
  "the exclusive end of D slices (SL apart) of H rows (ST apart) of N bytes from BASE (D and H at least 1)"
  (declare (type u64 base sl st d h n))
  (+ base (* (- d 1) sl) (* (- h 1) st) n))

;;; ---- the layout of a texture (d3dres.lisp: the packed layout of the bridge) ----------------------------------

; xspe's own: the array slices of the texture REC (a 3D texture has one: its mips hold the depth)
(defun d3-cmd-slices (rec)
  "the array slices of the texture REC (d3-res-layout-bytes: 1 for a 3D texture)"
  (declare (type u64 rec))
  (if (= (d3-res-dim rec) 4) 1 (max 1 (mem-read 16 (+ rec #x1C) :le))))

; xspe's own: the mips of the texture REC (the record holds the full count, d3dres.lisp)
(defun d3-cmd-mips (rec)
  "the mip levels of the texture REC"
  (declare (type u64 rec))
  (max 1 (mem-read 16 (+ rec #x1E) :le)))

; xspe's own: the bytes of one texel of the texture REC (lib.surface:dxgi-element-bytes of its format; 0 for none)
(defun d3-cmd-el (rec)
  "the bytes of one texel of the resource REC (lib.surface, the format's element)"
  (declare (type u64 rec))
  (lib.surface:dxgi-element-bytes (mem-read 32 (+ rec #x20) :le)))

; xspe's own: the width, height and depth of mip M of the texture REC (D3D12 subresource extent, the mip shifted)
(defun d3-cmd-mw (rec m)
  "the width of mip M of the texture REC"
  (declare (type u64 rec) (type u32 m))
  (max 1 (ash (mem-read 64 (+ rec #x10) :le) (- m))))

(defun d3-cmd-mh (rec m)
  "the height of mip M of the texture REC"
  (declare (type u64 rec) (type u32 m))
  (max 1 (ash (mem-read 32 (+ rec #x18) :le) (- m))))

(defun d3-cmd-md (rec m)
  "the depth of mip M of the texture REC (1 unless it is a 3D texture)"
  (declare (type u64 rec) (type u32 m))
  (if (= (d3-res-dim rec) 4) (max 1 (ash (mem-read 16 (+ rec #x1C) :le) (- m))) 1))

; xspe's own: the subresource layout of d3dres.lisp, d3-res-layout-bytes: the slices one after the other, each the mips
(defun d3-cmd-mipbytes (rec m)
  "the packed bytes of mip M of the texture REC (one slice, its depth included)"
  (declare (type u64 rec) (type u32 m))
  (* (d3-cmd-mw rec m) (d3-cmd-mh rec m) (d3-cmd-md rec m) (d3-cmd-el rec)))

(defun d3-cmd-subofs (rec sub)
  "the offset in the memory of the texture REC of its subresource SUB (the mip is SUB mod the mips, the slice SUB / the mips)"
  (declare (type u64 rec) (type u32 sub))
  (let* ((mips (d3-cmd-mips rec))
         (mip (mod sub mips))
         (slice (floor sub mips))
         (pre 0)
         (all 0))
    (declare (type u32 mips mip slice) (type u64 pre all))
    (dotimes (k mips)
      (let ((b (d3-cmd-mipbytes rec k)))
        (declare (type u64 b))
        (when (< k mip) (setq pre (+ pre b)))
        (setq all (+ all b))))
    (+ (* slice all) pre)))

(defun d3-cmd-sub-ok (rec sub)
  "T when SUB is a subresource of the resource REC"
  (declare (type u64 rec) (type u32 sub))
  (< sub (* (d3-cmd-mips rec) (d3-cmd-slices rec))))

(defun d3-cmd-stride (rec m)
  "the bytes of a row of mip M of the texture REC"
  (declare (type u64 rec) (type u32 m))
  (* (d3-cmd-mw rec m) (d3-cmd-el rec)))

(defun d3-cmd-tslice (rec m)
  "the bytes of a slice of mip M of the texture REC"
  (declare (type u64 rec) (type u32 m))
  (* (d3-cmd-mw rec m) (d3-cmd-mh rec m) (d3-cmd-el rec)))

(defun d3-cmd-texbase (rec sub ox oy oz)
  "the offset of the texel (OX, OY, OZ) of subresource SUB of the texture REC in its memory"
  (declare (type u64 rec) (type u32 sub ox oy oz))
  (let ((m (mod sub (d3-cmd-mips rec))))
    (declare (type u32 m))
    (+ (d3-cmd-subofs rec sub) (* oz (d3-cmd-tslice rec m)) (* oy (d3-cmd-stride rec m)) (* ox (d3-cmd-el rec)))))

(defun d3-cmd-total (rec)
  "the bytes of the resource REC (its layout's total, d3dres.lisp)"
  (declare (type u64 rec))
  (mem-read 64 (+ rec +d3-res-bytes+) :le))

; xspe's own: two descriptions of a resource that a copy of the whole memory takes (CopyResource's requirement)
(defun d3-same-desc (a b)
  "T when the resources A and B have the same dimension, extent, mips, format and samples"
  (declare (type u64 a b))
  (and (= (d3-res-dim a) (d3-res-dim b))
       (= (mem-read 64 (+ a #x10) :le) (mem-read 64 (+ b #x10) :le))
       (= (mem-read 32 (+ a #x18) :le) (mem-read 32 (+ b #x18) :le))
       (= (mem-read 16 (+ a #x1C) :le) (mem-read 16 (+ b #x1C) :le))
       (= (mem-read 16 (+ a #x1E) :le) (mem-read 16 (+ b #x1E) :le))
       (= (mem-read 32 (+ a #x20) :le) (mem-read 32 (+ b #x20) :le))
       (= (mem-read 32 (+ a #x24) :le) (mem-read 32 (+ b #x24) :le))))

;;; ---- the copies -----------------------------------------------------------------------------------------------

; xspe's own: the strided copy record of a copy: W texels of EL bytes in each of H rows of D slices
(defun d3-put-copy (this drec dbase dstr dsl w h d srec sbase sstr ssl el)
  "records a copy of W texels of EL bytes in each of H rows of D slices, from the memory of SREC at SBASE (rows SSTR
   apart, slices SSL apart) to that of DREC at DBASE (DSTR, DSL); nothing is recorded for an empty copy; a copy in one
   resource whose ranges cross is refused (guest-move copies disjoint ranges, d3d12_command_list_CopyBufferRegion)"
  (declare (type u64 this drec dbase dstr dsl w h d srec sbase sstr ssl el))
  (cond ((or (= w 0) (= h 0) (= d 0)) 0)
        ((and (= drec srec)
              (< dbase (d3-cmd-end sbase ssl sstr d h (* w el)))
              (< sbase (d3-cmd-end dbase dsl dstr d h (* w el))))
         (d3-refuse +d3-i-cpyover+ "d3d12: a copy within one resource whose source and destination ranges overlap is not described (not copied)" 0))
        (t (let ((r (d3-cmd-reserve this 1)))
             (declare (type u64 r))
             (if (= r 0)
                 0
                 (progn (d3-cmd-put r +d3-c-copy+ 1 drec dbase dstr dsl w h d)
                        (d3-cmd-put (+ r +d3-cmd-rec+) 0 0 srec sbase sstr ssl el 0 0)
                        1))))))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_CopyBufferRegion: the bytes [SRCOFFSET, +COUNT) of the
; source buffer copied to [DSTOFFSET, +COUNT) of the destination (vkCmdCopyBuffer, the buffers asserted); the ranges must
; lie in the buffers (a range past the end is refused, named) and a zero count copies nothing
(defun d3-c-copy-buf (this dst doff src soff count)
  "ID3D12GraphicsCommandList::CopyBufferRegion: recorded, run at ExecuteCommandLists"
  (declare (type u64 this dst doff src soff count))
  (let ((drec (d3-res-of dst))
        (srec (d3-res-of src)))
    (declare (type u64 drec srec))
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: CopyBufferRegion on an object that is no command list (ignored)" nil))
          ((or (= drec 0) (= srec 0) (/= (d3-res-dim drec) 1) (/= (d3-res-dim srec) 1))
           (d3-refuse +d3-i-cpyres+ "d3d12: CopyBufferRegion of a parameter that is no buffer (ignored)" nil))
          ((or (> (+ doff count) (d3-cmd-total drec)) (> (+ soff count) (d3-cmd-total srec)))
           (d3-refuse +d3-i-cpyrange+ "d3d12: CopyBufferRegion of a range past the end of its buffer (not copied)" nil))
          (t (d3-put-copy this drec doff count count count 1 1 srec soff count count 1)))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_CopyResource: two buffers of the same width copy their
; bytes; two textures of the same description copy their whole layout (vkCmdCopyImage per subresource, the descriptions
; asserted equal in the mips and layers); a buffer with a texture is not described
(defun d3-c-copy-res (this dst src)
  "ID3D12GraphicsCommandList::CopyResource: recorded, run at ExecuteCommandLists"
  (declare (type u64 this dst src))
  (let ((drec (d3-res-of dst))
        (srec (d3-res-of src)))
    (declare (type u64 drec srec))
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: CopyResource on an object that is no command list (ignored)" nil))
          ((or (= drec 0) (= srec 0) (/= (d3-res-dim drec) (d3-res-dim srec)))
           (d3-refuse +d3-i-cpyres+ "d3d12: CopyResource of resources of different kinds (a buffer and a texture) is not described (ignored)" nil))
          ((= drec srec)
           (d3-refuse +d3-i-cpyover+ "d3d12: CopyResource of a resource onto itself is not described (not copied)" nil))
          ((not (d3-same-desc drec srec))
           (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyResource of resources of different descriptions is not described (ignored)" nil))
          (t (let ((n (d3-cmd-total drec)))
               (d3-put-copy this drec 0 n n n 1 1 srec 0 n n 1))))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_CopyTextureRegion, with vk_image_buffer_copy_from_d3d12,
; vk_buffer_image_copy_from_d3d12, vk_image_copy_from_d3d12 and validate_d3d12_box: the destination and the source are
; each a location of a buffer (PLACED_FOOTPRINT, type 1) or a texture (SUBRESOURCE_INDEX, type 0), the texture's format
; is the footprint's, and the box (when given) is the source's region. The buffer's offset of a texel is the footprint's
; Offset plus vkd3d_format_get_data_offset (libs/vkd3d/libs/vkd3d/vkd3d_private.h): z x slice pitch + y x row pitch +
; x x texel bytes, the slice pitch the row pitch times the footprint's Height. A texture-to-buffer copy writes the
; buffer from (dst_x, dst_y, dst_z) and takes its extent from the box or the mip; a buffer-to-texture copy reads the
; buffer from the box's origin (or the footprint's Offset) and clips its extent to the mip past (dst_x, dst_y, dst_z) and
; to the box or the footprint's Width, Height and Depth. An empty box is not copied (vkd3d's WARN).
(defun d3-c-tex-run (this drec srec dbuf sbuf pdst psrc pbox dx dy dz)
  "the texture copy of the arguments: the two resources DREC and SREC, which of them is a buffer (DBUF, SBUF)"
  (declare (type u64 this drec srec pdst psrc pbox) (type u32 dx dy dz dbuf sbuf))
  (let* ((hasbox (if (= pbox 0) 0 1))
         (bl (if (= hasbox 1) (mem-read 32 pbox :le) 0))
         (bt (if (= hasbox 1) (mem-read 32 (+ pbox 4) :le) 0))
         (bf (if (= hasbox 1) (mem-read 32 (+ pbox 8) :le) 0))
         (br (if (= hasbox 1) (mem-read 32 (+ pbox 12) :le) 0))
         (bb (if (= hasbox 1) (mem-read 32 (+ pbox 16) :le) 0))
         (bk (if (= hasbox 1) (mem-read 32 (+ pbox 20) :le) 0))
         (tex (if (= dbuf 1) srec drec))
         (floc (if (= dbuf 1) (+ pdst 16) (+ psrc 16)))
         (fmt (mem-read 32 (+ tex #x20) :le))
         (el (d3-cmd-el tex)))
    (declare (type u32 hasbox fmt el) (type u64 bl bt bf br bb bk tex floc))
    (cond ((or (= (d3-cmd-el tex) 0) (lib.surface:dxgi-compressed-p fmt))
           (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion of a block-compressed format is not described (not copied)" nil))
          ((/= (mem-read 32 (+ tex #x24) :le) 1)
           (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion of a multisampled texture is not described (not copied)" nil))
          ((and (= hasbox 1) (or (>= bl br) (>= bt bb) (>= bf bk)))
           (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion with an empty box is not copied (vkd3d's WARN)" nil))
          ((and (or (= dbuf 1) (= sbuf 1)) (/= (mem-read 32 (+ floc 8) :le) fmt))
           (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion between a footprint and a texture of another format is not described (not copied)" nil))
          ((= dbuf 1)
           ;; texture to buffer: the buffer at the footprint's offset, the texture from the box's origin
           (let* ((sub (mem-read 32 (+ psrc 16) :le))
                  (m (mod sub (d3-cmd-mips srec)))
                  (mw (d3-cmd-mw srec m))
                  (mh (d3-cmd-mh srec m))
                  (md (d3-cmd-md srec m))
                  (rw (if (= hasbox 1) (- br bl) mw))
                  (rh (if (= hasbox 1) (- bb bt) mh))
                  (rd (if (= hasbox 1) (- bk bf) md))
                  (foff (mem-read 64 floc :le))
                  (pitch (mem-read 32 (+ floc 24) :le))
                  (fh (mem-read 32 (+ floc 16) :le))
                  (slicep (* pitch fh))
                  (dbase (+ foff (* dz slicep) (* dy pitch) (* dx el)))
                  (sbase 0))
             (declare (type u64 sub m mw mh md rw rh rd foff pitch fh slicep dbase sbase))
             (cond ((or (and (= hasbox 1) (or (> br mw) (> bb mh) (> bk md))) (not (d3-cmd-sub-ok srec sub)))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion of a box past the subresource (not copied)" nil))
                   ((and (> rh 1) (< pitch (* rw el)))
                    (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion: the footprint's row pitch is below a row (not copied)" nil))
                   ((> (d3-cmd-end dbase slicep pitch rd rh (* rw el)) (d3-cmd-total drec))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion: the footprint's region is past the buffer (not copied)" nil))
                   (t (setq sbase (d3-cmd-texbase srec sub (if (= hasbox 1) bl 0) (if (= hasbox 1) bt 0) (if (= hasbox 1) bf 0)))
                      (d3-put-copy this drec dbase pitch slicep rw rh rd srec sbase (d3-cmd-stride srec m)
                                   (d3-cmd-tslice srec m) el)))
             nil))
          ((= sbuf 1)
           ;; buffer to texture: the buffer from the box's origin, the texture from (dst_x, dst_y, dst_z)
           (let* ((sub (mem-read 32 (+ pdst 16) :le))
                  (m (mod sub (d3-cmd-mips drec)))
                  (mw (d3-cmd-mw drec m))
                  (mh (d3-cmd-mh drec m))
                  (md (d3-cmd-md drec m))
                  (foff (mem-read 64 floc :le))
                  (fw (mem-read 32 (+ floc 12) :le))
                  (fh (mem-read 32 (+ floc 16) :le))
                  (fd (mem-read 32 (+ floc 20) :le))
                  (pitch (mem-read 32 (+ floc 24) :le))
                  (slicep (* pitch fh))
                  (bx (if (= hasbox 1) bl 0))
                  (by (if (= hasbox 1) bt 0))
                  (bz (if (= hasbox 1) bf 0))
                  (sbase (+ foff (* bz slicep) (* by pitch) (* bx el)))
                  (rw (min (- mw dx) (if (= hasbox 1) (- br bl) fw)))
                  (rh (min (- mh dy) (if (= hasbox 1) (- bb bt) fh)))
                  (rd (min (- md dz) (if (= hasbox 1) (- bk bf) fd))))
             (declare (type u64 sub m mw mh md foff fw fh fd pitch slicep bx by bz sbase rw rh rd))
             (cond ((or (not (d3-cmd-sub-ok drec sub)) (>= dx mw) (>= dy mh) (>= dz md))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion of a destination past its subresource (not copied)" nil))
                   ((or (= rw 0) (= rh 0) (= rd 0)) nil)
                   ((and (> rh 1) (< pitch (* rw el)))
                    (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion: the footprint's row pitch is below a row (not copied)" nil))
                   ((> (d3-cmd-end sbase slicep pitch rd rh (* rw el)) (d3-cmd-total srec))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion: the footprint's region is past the buffer (not copied)" nil))
                   (t (d3-put-copy this drec (d3-cmd-texbase drec sub dx dy dz) (d3-cmd-stride drec m) (d3-cmd-tslice drec m)
                                   rw rh rd srec sbase pitch slicep el)))
             nil))
          (t
           ;; texture to texture: the box's region from its origin into the destination from (dst_x, dst_y, dst_z)
           (let* ((ssub (mem-read 32 (+ psrc 16) :le))
                  (dsub (mem-read 32 (+ pdst 16) :le))
                  (sm (mod ssub (d3-cmd-mips srec)))
                  (dm (mod dsub (d3-cmd-mips drec)))
                  (smw (d3-cmd-mw srec sm))
                  (smh (d3-cmd-mh srec sm))
                  (smd (d3-cmd-md srec sm))
                  (dmw (d3-cmd-mw drec dm))
                  (dmh (d3-cmd-mh drec dm))
                  (dmd (d3-cmd-md drec dm))
                  (rw (if (= hasbox 1) (- br bl) smw))
                  (rh (if (= hasbox 1) (- bb bt) smh))
                  (rd (if (= hasbox 1) (- bk bf) smd)))
             (declare (type u64 ssub dsub sm dm smw smh smd dmw dmh dmd rw rh rd))
             (cond ((or (/= (mem-read 32 (+ srec #x20) :le) (mem-read 32 (+ drec #x20) :le))
                        (/= (mem-read 32 (+ srec #x24) :le) 1)
                        (/= (mem-read 32 (+ drec #x24) :le) 1))
                    (d3-refuse +d3-i-cpyfmt+ "d3d12: CopyTextureRegion between textures of other formats or samples is not described (not copied)" nil))
                   ((or (not (d3-cmd-sub-ok srec ssub)) (not (d3-cmd-sub-ok drec dsub)))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion of a subresource out of range (not copied)" nil))
                   ((or (and (= hasbox 1) (or (> br smw) (> bb smh) (> bk smd)))
                        (> (+ dx rw) dmw) (> (+ dy rh) dmh) (> (+ dz rd) dmd))
                    (d3-refuse +d3-i-cpyrange+ "d3d12: CopyTextureRegion past a subresource (not copied)" nil))
                   (t (d3-put-copy this drec (d3-cmd-texbase drec dsub dx dy dz) (d3-cmd-stride drec dm) (d3-cmd-tslice drec dm)
                                   rw rh rd srec
                                   (d3-cmd-texbase srec ssub (if (= hasbox 1) bl 0) (if (= hasbox 1) bt 0) (if (= hasbox 1) bf 0))
                                   (d3-cmd-stride srec sm) (d3-cmd-tslice srec sm) el)))
             nil)))))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_CopyTextureRegion: a location's kind must match its
; resource (a buffer takes PLACED_FOOTPRINT, type 1; a texture takes SUBRESOURCE_INDEX, type 0), and a copy of two buffers
; is not one (the buffers are copied with CopyBufferRegion)
(defun d3-c-copy-tex (this pdst dx dy dz psrc pbox)
  "ID3D12GraphicsCommandList::CopyTextureRegion: recorded, run at ExecuteCommandLists"
  (declare (type u64 this pdst psrc pbox) (type u32 dx dy dz))
  (let* ((drec (d3-res-of (mem-read 64 pdst :le)))
         (srec (d3-res-of (mem-read 64 psrc :le)))
         (dbuf (if (and (/= drec 0) (= (d3-res-dim drec) 1)) 1 0))
         (sbuf (if (and (/= srec 0) (= (d3-res-dim srec) 1)) 1 0))
         (dtype (mem-read 32 (+ pdst 8) :le))
         (stype (mem-read 32 (+ psrc 8) :le)))
    (declare (type u64 drec srec dtype stype) (type u32 dbuf sbuf))
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: CopyTextureRegion on an object that is no command list (ignored)" nil))
          ((or (= drec 0) (= srec 0))
           (d3-refuse +d3-i-cpyres+ "d3d12: CopyTextureRegion of a location with no resource (ignored)" nil))
          ((or (/= dbuf (if (= dtype 1) 1 0)) (/= sbuf (if (= stype 1) 1 0)) (and (= dbuf 1) (= sbuf 1)))
           (d3-refuse +d3-i-cpyres+ "d3d12: CopyTextureRegion: a location's kind does not match its resource (ignored)" nil))
          (t (d3-c-tex-run this drec srec dbuf sbuf pdst psrc pbox dx dy dz)))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ResolveSubresource: vkCmdResolveImage of a multisampled
; source into a one-sample destination with the same format and mip size. A one-sample source is copied here (the
; subresource, the bridge's choice); a multisampled one is not described (named). vkd3d names a depth-stencil resolve
; a FIXME, and the Vulkan resolve needs a multisampled source *(unverified: Vulkan spec, vkCmdResolveImage)*.
(defun d3-c-resolve (this dst dsub src ssub fmt)
  "ID3D12GraphicsCommandList::ResolveSubresource: recorded, run at ExecuteCommandLists"
  (declare (type u64 this dst src) (type u32 dsub ssub fmt))
  (let ((drec (d3-res-of dst))
        (srec (d3-res-of src)))
    (declare (type u64 drec srec))
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: ResolveSubresource on an object that is no command list (ignored)" nil))
          ((or (= drec 0) (= srec 0) (= (d3-res-dim drec) 1) (= (d3-res-dim srec) 1))
           (d3-refuse +d3-i-cpyres+ "d3d12: ResolveSubresource of a parameter that is no texture (ignored)" nil))
          ((or (/= (mem-read 32 (+ srec #x24) :le) 1) (/= (mem-read 32 (+ drec #x24) :le) 1))
           (d3-refuse +d3-i-resolve+ "d3d12: ResolveSubresource of a multisampled resource is not described (not resolved)" nil))
          ((or (/= fmt (mem-read 32 (+ srec #x20) :le)) (/= fmt (mem-read 32 (+ drec #x20) :le)))
           (d3-refuse +d3-i-resolve+ "d3d12: ResolveSubresource of another format is not described (not resolved)" nil))
          ((or (not (d3-cmd-sub-ok srec ssub)) (not (d3-cmd-sub-ok drec dsub)))
           (d3-refuse +d3-i-cpyrange+ "d3d12: ResolveSubresource of a subresource out of range (not resolved)" nil))
          (t (let* ((sm (mod ssub (d3-cmd-mips srec)))
                    (dm (mod dsub (d3-cmd-mips drec))))
               (declare (type u32 sm dm))
               (if (or (/= (d3-cmd-mw srec sm) (d3-cmd-mw drec dm))
                       (/= (d3-cmd-mh srec sm) (d3-cmd-mh drec dm))
                       (/= (d3-cmd-md srec sm) (d3-cmd-md drec dm)))
                   (d3-refuse +d3-i-resolve+ "d3d12: ResolveSubresource of subresources of other sizes is not described (not resolved)" nil)
                   (d3-put-copy this drec (d3-cmd-subofs drec dsub) (d3-cmd-stride drec dm) (d3-cmd-tslice drec dm)
                                (d3-cmd-mw drec dm) (d3-cmd-mh drec dm) (d3-cmd-md drec dm)
                                srec (d3-cmd-subofs srec ssub) (d3-cmd-stride srec sm) (d3-cmd-tslice srec sm)
                                (d3-cmd-el srec))))))
    nil))

;;; ---- the depth-stencil clear -----------------------------------------------------------------------------------

; xspe's own: the texel bytes of a depth-stencil format the bridge clears (0: none)
(defun d3-dsv-texel (fmt)
  "the texel bytes of the depth-stencil format FMT: D32_FLOAT (40) 4, D16_UNORM (55) 2, D24_UNORM_S8_UINT (45) 4,
   D32_FLOAT_S8X24_UINT (20) 8 ([WINE1123] include/dxgiformat.idl); 0 for another format"
  (declare (type u32 fmt))
  (cond ((= fmt 40) 4)
        ((= fmt 55) 2)
        ((= fmt 45) 4)
        ((= fmt 20) 8)
        (t 0)))

; xspe's own: the UNORM value of a depth clamped to 0..1, rounded to nearest (*(unverified)*: the rounding rule)
(defun d3-unorm (d scale)
  "the UNORM value of the depth D (clamped to 0..1, a NaN as 0) at SCALE (2^bits - 1), rounded to nearest"
  (declare (type single-float d scale))
  (let ((c (cond ((> d 1.0) 1.0) ((> d 0.0) d) (t 0.0))))
    (declare (type single-float c))
    (floor (+ (* c scale) 0.5))))

; xspe's own: the value a depth takes in its texel
(defun d3-depth-enc (fmt depth)
  "the value of the depth DEPTH in the texel of FMT: the single's bits for D32_FLOAT and D32_FLOAT_S8X24_UINT, the UNORM
   value for D16_UNORM (16 bits) and D24_UNORM_S8_UINT (24 bits)"
  (declare (type u32 fmt) (type single-float depth))
  (cond ((or (= fmt 40) (= fmt 20)) (f32-bits depth))
        ((= fmt 55) (d3-unorm depth 65535.0))
        (t (d3-unorm depth 16777215.0))))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ClearDepthStencilView: the depth and the stencil of the
; view's resource are cleared (vkCmdClearAttachments through a depth-stencil attachment with the rectangles; with no
; rectangle the view's whole extent). The view's mip and slice are not read here (named once: the first subresource).
(defun d3-cmd-clear-rect (this rec fmt fl enc sten l tp r b w h)
  "records the clear of one rectangle (L, TP, R, B; a signed value at or above 2^31 is negative) of the resource REC,
   clipped to its W x H; FL bit 0 is the depth, bit 1 the stencil"
  (declare (type u64 this rec enc l tp r b w h) (type u32 fmt fl sten))
  (let* ((x0 (if (>= l #x80000000) 0 (min l w)))
         (y0 (if (>= tp #x80000000) 0 (min tp h)))
         (x1 (if (>= r #x80000000) 0 (min r w)))
         (y1 (if (>= b #x80000000) 0 (min b h))))
    (declare (type u64 x0 y0 x1 y1))
    (when (and (> x1 x0) (> y1 y0))
      (let ((p (d3-cmd-reserve this 0)))
        (declare (type u64 p))
        (when (/= p 0)
          (d3-cmd-put p +d3-c-dsv+ 0 rec (logior fmt (ash fl 32)) (logior enc (ash sten 32)) x0 y0 x1 y1)))))
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ClearDepthStencilView: the view's format and flags; the
; flags' depth (1) and stencil (2) bits are the only ones read
(defun d3-c-clear-view (this dsv fl depth stencil num rects)
  "the view DSV's resource cleared on NUM rectangles at RECTS (the whole resource for none)"
  (declare (type u64 this dsv rects) (type u32 fl stencil num) (type single-float depth))
  (let* ((res (d3-desc-res dsv))
         (rec (d3-res-of res))
         (fmt (d3-desc-format dsv))
         (el (d3-dsv-texel fmt)))
    (declare (type u64 res rec) (type u32 fmt el))
    (cond ((or (= rec 0) (= (d3-res-dim rec) 1))
           (d3-refuse +d3-i-clearres+ "d3d12: ClearDepthStencilView of a view whose resource is no texture (ignored)" nil))
          ((= el 0)
           (say 2 "d3d12: ClearDepthStencilView of format " (udec fmt) ": not described")
           (d3-refuse +d3-i-cleardsv+ "d3d12: ClearDepthStencilView of a format not described (ignored): D32_FLOAT, D16_UNORM, D24_UNORM_S8_UINT, D32_FLOAT_S8X24_UINT only" nil))
          ((/= el (d3-cmd-el rec))
           (d3-refuse +d3-i-cleardsv+ "d3d12: ClearDepthStencilView: the view's format and its resource differ in texel size (ignored)" nil))
          ((/= (mem-read 32 (+ rec #x24) :le) 1)
           (d3-refuse +d3-i-cleardsv+ "d3d12: ClearDepthStencilView of a multisampled resource is not described (ignored)" nil))
          (t (d3-note +d3-i-dsvmip+ "d3d12: ClearDepthStencilView: the view's mip and array slice are not read; subresource 0 is cleared")
             (let ((enc (d3-depth-enc fmt depth))
                   (w (d3-cmd-mw rec 0))
                   (h (d3-cmd-mh rec 0)))
               (declare (type u64 enc w h))
               (if (= num 0)
                   (d3-cmd-clear-rect this rec fmt fl enc stencil 0 0 w h w h)
                   (dotimes (i num)
                     (let ((p (+ rects (* 16 i))))
                       (declare (type u64 p))
                       (d3-cmd-clear-rect this rec fmt fl enc stencil
                                          (mem-read 32 p :le) (mem-read 32 (+ p 4) :le)
                                          (mem-read 32 (+ p 8) :le) (mem-read 32 (+ p 12) :le) w h)))))))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_ClearDepthStencilView: the clear's flags, depth and
; stencil; a null rectangle list with a count is refused
(defun d3-c-clear-dsv (this dsv flags depth stencil num rects)
  "ID3D12GraphicsCommandList::ClearDepthStencilView: recorded, run at ExecuteCommandLists"
  (declare (type u64 this dsv rects) (type u32 flags stencil num) (type single-float depth))
  (let ((fl (logand flags 3)))
    (declare (type u32 fl))
    (cond ((/= (d3-kind-of this) +d3-k-list+)
           (d3-refuse +d3-i-badobj+ "d3d12: ClearDepthStencilView on an object that is no command list (ignored)" nil))
          ((= fl 0) nil)
          ((and (> num 0) (= rects 0))
           (d3-refuse +d3-i-cleardsv+ "d3d12: ClearDepthStencilView with a count and no rectangles (ignored)" nil))
          ((/= (d3-desc-type dsv) 6)
           (d3-refuse +d3-i-cleardsv+ "d3d12: ClearDepthStencilView of a handle that is no depth-stencil view (ignored)" nil))
          (t (d3-c-clear-view this dsv fl depth (logand stencil 255) num rects))))
  nil)

; xspe's own: the write of one texel of the view's format FMT at A (d3-cmd-clear-run), FL's bits and the encoded depth
(defun d3-cmd-texel (fmt a dflag sflag enc sten)
  "the texel at A of the format FMT: its depth (DFLAG set) and its stencil (SFLAG set) written, the others kept"
  (declare (type u32 fmt) (type u64 a dflag sflag enc sten))
  (cond ((= fmt 40)
         (when (/= dflag 0) (mem-write 32 a enc :le)))
        ((= fmt 55)
         (when (/= dflag 0) (mem-write 16 a enc :le)))
        ((= fmt 45)
         (let ((cur (mem-read 32 a :le)))
           (declare (type u64 cur))
           (when (/= dflag 0) (setq cur (logior (logand cur #xFF000000) enc)))
           (when (/= sflag 0) (setq cur (logior (logand cur #xFFFFFF) (ash sten 24))))
           (mem-write 32 a cur :le)))
        (t
         ;; D32_FLOAT_S8X24_UINT: the depth at +0, the stencil at +4, three bytes unused
         (when (/= dflag 0) (mem-write 32 a enc :le))
         (when (/= sflag 0) (mem-write 8 (+ a 4) sten))))
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_ExecuteCommandLists: the clear's record runs here, on the
; texels of the resource's memory
(defun d3-cmd-do-clear (rec)
  "the depth-stencil clear of the record REC: its rectangle (x0, y0, x1, y1) of the texels of the resource at its memory"
  (declare (type u64 rec))
  (let* ((res (d3-cmd-arg rec 0))              ; the resource's record (d3-cmd-clear-rect's a0), not the command's
         (a1 (d3-cmd-arg rec 1))
         (a2 (d3-cmd-arg rec 2))
         (fmt (logand a1 #xFFFFFFFF))
         (fl (ash a1 -32))
         (enc (logand a2 #xFFFFFFFF))
         (sten (logand (ash a2 -32) #xFF))
         (mem (d3-res-mem res))
         (w (mem-read 64 (+ res #x10) :le))
         (x0 (d3-cmd-arg rec 3))
         (y0 (d3-cmd-arg rec 4))
         (x1 (d3-cmd-arg rec 5))
         (y1 (d3-cmd-arg rec 6))
         (el (d3-dsv-texel fmt))
         (dflag (logand fl 1))
         (sflag (logand (ash fl -1) 1)))
    (declare (type u64 res a1 a2 fl enc sten mem w x0 y0 x1 y1 el dflag sflag) (type u32 fmt))
    (dotimes (j (- y1 y0))
      (dotimes (i (- x1 x0))
        (d3-cmd-texel fmt (+ mem (* el (+ (* (+ y0 j) w) x0 i))) dflag sflag enc sten)))
    nil))

;;; ---- the copy's run --------------------------------------------------------------------------------------------

; xspe's own: the copy record run: the rows of the destination from the source, on the memory of each resource
(defun d3-cmd-do-copy (rec)
  "the strided copy of the record REC: H rows of W texels of EL bytes in each of D slices, from the source (the
   continuation) to the destination (the head), each row by guest-move (the ranges are disjoint, d3-put-copy)"
  (declare (type u64 rec))
  (let* ((c (+ rec +d3-cmd-rec+))
         (dmem (d3-res-mem (d3-cmd-arg rec 0)))
         (dbase (d3-cmd-arg rec 1))
         (dstr (d3-cmd-arg rec 2))
         (dsl (d3-cmd-arg rec 3))
         (w (d3-cmd-arg rec 4))
         (h (d3-cmd-arg rec 5))
         (d (d3-cmd-arg rec 6))
         (smem (d3-res-mem (d3-cmd-arg c 0)))
         (sbase (d3-cmd-arg c 1))
         (sstr (d3-cmd-arg c 2))
         (ssl (d3-cmd-arg c 3))
         (el (d3-cmd-arg c 4)))
    (declare (type u64 c dmem dbase dstr dsl w h d smem sbase sstr ssl el))
    (dotimes (z d)
      (dotimes (y h)
        (guest-move (+ dmem dbase (* z dsl) (* y dstr))
                    (+ smem sbase (* z ssl) (* y sstr))
                    (* w el))))
    nil))

; xspe's own: the records of a list, in order, on the CPU (vkd3d's ExecuteCommandLists runs the list's buffer)
(defun d3-cmd-run (this)
  "the recorded commands of the list THIS, in order. A list still recording is not run (vkd3d marks the device removed:
   [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_queue_ExecuteCommandLists): it is named and skipped."
  (declare (type u64 this))
  (cond ((/= (d3-kind-of this) +d3-k-list+)
         (d3-refuse +d3-i-exec+ "d3d12: ExecuteCommandLists of an object that is no command list (skipped)" nil))
        ((= (d3-cmd-open this) 1)
         (d3-refuse +d3-i-exec+ "d3d12: ExecuteCommandLists of a command list still recording (skipped)" nil))
        (t (let ((s (mem-read 64 (+ this 24) :le)))
             (declare (type u64 s))
             (when (/= s 0)
               (let ((count (mem-read 32 s :le))
                     (i 0))
                 (declare (type u64 count i))
                 (loop while (< i count) do
                   (let* ((rec (+ s (* +d3-cmd-rec+ (+ i 1))))
                          (op (mem-read 32 rec :le))
                          (n (mem-read 32 (+ rec 4) :le)))
                     (declare (type u64 rec op n))
                     (cond ((= op +d3-c-copy+) (d3-cmd-do-copy rec))
                           ((= op +d3-c-dsv+) (d3-cmd-do-clear rec))
                           (t nil))
                     (setq i (+ i 1 n)))))))))
  nil)

; [WINESRC] include/d3d12.idl, ID3D12CommandQueue::ExecuteCommandLists (the lists in order); the calls of the array of
; list pointers are read here
(defun d3-cmd-execute (lists num)
  "runs the NUM lists whose object pointers are the array LISTS (ID3D12CommandList *)"
  (declare (type u64 lists) (type u32 num))
  (when (/= lists 0)
    (dotimes (i num)
      (d3-cmd-run (mem-read 64 (+ lists (* 8 i)) :le))))
  nil)

;;; ---- the copies' and clears' entry points ---------------------------------------------------------------------

;;; the state calls: recorded as list state (no effect until a draw or dispatch reads it, which the bridge does not
;;; yet); the vkd3d functions each one is ([WINE1123] libs/vkd3d/libs/vkd3d/command.c) are cited at its wrapper

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_* of the state calls: the slot in a0, the scalars in
; a1..a6, and DATA (LEN bytes) in continuation records of 56 bytes each
(defun d3-c-state (this slot a1 a2 a3 a4 a5 a6 data len)
  "a state call recorded as list state: its vtable SLOT, its scalars and its DATA"
  (declare (type u64 this slot a1 a2 a3 a4 a5 a6 data len))
  (let* ((extra (if (= len 0) 0 (floor (+ len 55) 56)))
         (r (if (= (d3-kind-of this) +d3-k-list+)
                (d3-cmd-reserve this extra)
                (d3-refuse +d3-i-badobj+ "d3d12: a state call on an object that is no command list (ignored)" 0))))
    (declare (type u64 extra r))
    (when (/= r 0)
      (d3-note +d3-i-state+ "d3d12: a state call is recorded as command list state: no draw or dispatch reads it yet (no effect)")
      (d3-cmd-put r +d3-c-state+ extra slot a1 a2 a3 a4 a5 a6)
      (dotimes (j extra)
        (let ((chunk (min 56 (- len (* 56 j)))))
          (declare (type u64 chunk))
          (guest-move (+ r (* +d3-cmd-rec+ (+ j 1)) 8) (+ data (* 56 j)) chunk))))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_IASetPrimitiveTopology: the topology (slot 20)
(defun d3-c-topology (this topo)
  "IASetPrimitiveTopology, recorded as list state"
  (declare (type u64 this) (type u32 topo))
  (d3-c-state this 20 topo 0 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_OMSetBlendFactor: the four factors' bits (slot 23)
(defun d3-c-blend (this pfac)
  "OMSetBlendFactor, recorded as list state: the four single-float factors' bits (none when PFAC is null)"
  (declare (type u64 this pfac))
  (let ((w0 (if (/= pfac 0) (mem-read 32 pfac :le) 0))
        (w1 (if (/= pfac 0) (mem-read 32 (+ pfac 4) :le) 0))
        (w2 (if (/= pfac 0) (mem-read 32 (+ pfac 8) :le) 0))
        (w3 (if (/= pfac 0) (mem-read 32 (+ pfac 12) :le) 0)))
    (declare (type u64 w0 w1 w2 w3))
    (d3-c-state this 23 (logior w0 (ash w1 32)) (logior w2 (ash w3 32)) 0 0 0 0 0 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_OMSetStencilRef: the reference (slot 24)
(defun d3-c-stencil (this ref)
  "OMSetStencilRef, recorded as list state"
  (declare (type u64 this) (type u32 ref))
  (d3-c-state this 24 ref 0 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetPipelineState: the state's object (slot 25)
(defun d3-c-pso (this pso)
  "SetPipelineState, recorded as list state: the object's address"
  (declare (type u64 this pso))
  (d3-c-state this 25 pso 0 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetDescriptorHeaps: the heap count and the array of heap
; objects (slot 28), the array kept as data
(defun d3-c-heaps (this num pheaps)
  "SetDescriptorHeaps, recorded as list state: the count and the heap objects"
  (declare (type u64 this pheaps) (type u32 num))
  (if (and (/= num 0) (/= pheaps 0))
      (d3-c-state this 28 num 0 0 0 0 0 pheaps (* 8 num))
      (d3-c-state this 28 num 0 0 0 0 0 0 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetComputeRootSignature and _SetGraphicsRootSignature:
; the signature's object (slots 29 and 30)
(defun d3-c-root-sig (this slot root)
  "SetComputeRootSignature (29) or SetGraphicsRootSignature (30), recorded as list state"
  (declare (type u64 this root) (type u32 slot))
  (d3-c-state this slot root 0 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetComputeRootDescriptorTable and the graphics one:
; the parameter index and the base handle (slots 31 and 32)
(defun d3-c-root-table (this slot index base)
  "SetComputeRootDescriptorTable (31) or SetGraphicsRootDescriptorTable (32), recorded as list state"
  (declare (type u64 this base) (type u32 slot index))
  (d3-c-state this slot index base 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetComputeRoot32BitConstant and the graphics one: the
; index, the value and the destination offset (slots 33 and 34)
(defun d3-c-root-value (this slot index value offset)
  "SetComputeRoot32BitConstant (33) or SetGraphicsRoot32BitConstant (34), recorded as list state"
  (declare (type u64 this value offset) (type u32 slot index))
  (d3-c-state this slot index value offset 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetComputeRoot32BitConstants and the graphics one: the
; index, the count, the offset, and the constants as data (slots 35 and 36)
(defun d3-c-root-values (this slot index num data offset)
  "SetComputeRoot32BitConstants (35) or SetGraphicsRoot32BitConstants (36), recorded as list state: NUM constants of 4 bytes"
  (declare (type u64 this data offset) (type u32 slot index num))
  (if (and (/= num 0) (/= data 0))
      (d3-c-state this slot index num offset 0 0 0 data (* 4 num))
      (d3-c-state this slot index num offset 0 0 0 0 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_SetComputeRootConstantBufferView and the root shader
; resource and unordered access ones: the index and the address (slots 37 to 42)
(defun d3-c-root-addr (this slot index addr)
  "the root CBV, SRV or UAV of the compute (odd slots from 37) or the graphics (even) list, recorded as list state"
  (declare (type u64 this addr) (type u32 slot index))
  (d3-c-state this slot index addr 0 0 0 0 0 0))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_IASetIndexBuffer: the view's location and its size and
; format (slot 43; the view is 24 bytes: BufferLocation, SizeInBytes, Format, include/d3d12.idl)
(defun d3-c-ib (this pview)
  "IASetIndexBuffer, recorded as list state: the location, the size and the format (none for a null view)"
  (declare (type u64 this pview))
  (if (/= pview 0)
      (d3-c-state this 43 (mem-read 64 pview :le) (logior (mem-read 32 (+ pview 8) :le) (ash (mem-read 32 (+ pview 12) :le) 32))
                  0 0 0 0 0 0)
      (d3-c-state this 43 0 0 0 0 0 0 0 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_IASetVertexBuffers: the first slot and the count, and the
; views as data (sixteen bytes each: BufferLocation, SizeInBytes, StrideInBytes; slot 44)
(defun d3-c-vb (this start num pviews)
  "IASetVertexBuffers, recorded as list state: the start slot, the count and the views"
  (declare (type u64 this pviews) (type u32 start num))
  (if (and (/= num 0) (/= pviews 0))
      (d3-c-state this 44 start num 0 0 0 0 pviews (* 16 num))
      (d3-c-state this 44 start num 0 0 0 0 0 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_OMSetRenderTargets: the count, the first handle (the
; whole array's handle when single), the single flag and the depth-stencil handle (slot 46)
(defun d3-c-rtargets (this num handles single dsv)
  "OMSetRenderTargets, recorded as list state"
  (declare (type u64 this handles dsv) (type u32 num single))
  (d3-c-state this 46
              num
              (if (and (/= num 0) (/= handles 0)) (mem-read 64 handles :le) 0)
              single
              (if (/= dsv 0) (mem-read 64 dsv :le) 0)
              0 0 0 0))

;;; ---- the copies and the clears (the entry points of dll/d3d12.lisp) -----------------------------------------

;;; ---- the Reset and the run ----------------------------------------------------------------------------------------

; [WINE1123] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_list_reset: a reset that succeeds allocates a new command
; buffer and resets the state, so the list records afresh; the stream is emptied here when the reset succeeds
(defun d3-l-reset-cmds (this palloc pinit)
  "ID3D12GraphicsCommandList::Reset: d3-l-reset (d3ddev.lisp), and on success the stream of the list is emptied"
  (declare (type u64 this palloc pinit))
  (let ((hr (d3-l-reset this palloc pinit)))
    (declare (type u64 hr))
    (when (and (= hr 0) (= (d3-kind-of this) +d3-k-list+))
      (let ((s (mem-read 64 (+ this 24) :le)))
        (declare (type u64 s))
        (when (/= s 0) (mem-write 32 s 0 :le))))
    hr))
