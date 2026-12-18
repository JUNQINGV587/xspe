;;;; d3droot.lisp - root signatures and their DXBC blobs, heaps and placed resources, query heaps and command signatures.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each object's record is in the bridge's guest memory (the maintainer's choice of 2026-12-18; d3dres.lisp keeps a
;;;; resource's the same way). The object is 32 bytes (d3dobj.lisp) and its payload is the address of the record below.
;;;; The facts are Wine 11.23's vkd3d, cited above each form as [WINE1123]: the DXBC container with its RTS0 chunk and
;;;; checksum (libs/vkd3d/libs/vkd3d-shader/dxbc.c, checksum.c), the public serializers (libs/vkd3d/libs/vkd3d/vkd3d_main.c),
;;;; the root signature create (libs/vkd3d/libs/vkd3d/state.c), the heaps, placed resources and allocation info
;;;; (libs/vkd3d/libs/vkd3d/device.c, resource.c), the query heap (resource.c) and the command signature (command.c).
;;;;
;;;; Records (offsets in bytes):
;;;;   blob (ID3DBlob, 16 bytes): 0 the data's address, 8 its size
;;;;   root signature: a header of 40 bytes: 0 version (1 or 2), 4 flags, 8 parameter count, 12 static sampler count,
;;;;       16 cost (vkd3d's d3d12_root_signature_info_from_desc: a table 1, constants their count, a descriptor 2), 24 the
;;;;       parameters' address, 32 the samplers' address. Then the parameters (32 bytes each: 0 type, 4 visibility, and
;;;;       the payload at 8: a table's range count (8) and ranges' address (16); constants' register (8), space (12),
;;;;       count (16); a descriptor's register (8), space (12), flags (16)), the static samplers (52 bytes each, in the
;;;;       DXBC order), then the ranges (24 bytes each: 0 type, 4 count, 8 base register, 12 space, 16 flags, 20 offset).
;;;;   heap (ID3D12Heap, 64 bytes): 0 SizeInBytes, 8 Properties.Type, 12 CPUPageProperty, 16 MemoryPoolPreference,
;;;;       20 CreationNodeMask, 24 VisibleNodeMask, 32 Alignment, 40 Flags (the desc as vkd3d keeps it, the defaults
;;;;       filled in), 48 the memory's address (vm-alloc).
;;;;   placed resource: a d3dres.lisp record (+d3-res-size+) whose memory is the heap's memory plus the offset.
;;;;   query heap (16 bytes): 0 Type, 4 Count, 8 NodeMask.
;;;;   command signature (24 bytes): 0 ByteStride, 4 NumArgumentDescs, 8 NodeMask, 16 the arguments' address (16 bytes each).
;;;;
;;;; The blob's layout is vkd3d's (shader_write_root_signature and its helpers): its offsets are from the RTS0 data, which
;;;; starts at byte 44 of the container. The checksum is vkd3d's DXBC variant of MD5 (checksum.c, md5_final with
;;;; VKD3D_MD5_DXBC). On a little-endian host vkd3d's byte_reverse is the identity, so no byte is reversed here.
;;;;
;;;; Not served here (refused and named once, as the other bridge objects): the root signature deserializers (d3d12.dll
;;;; forms 126 and 127), GetCustomHeapProperties (vkd3d reads the adapter's memory model), reserved and shared resources,
;;;; and the error text of a serializer (its error blob is null: index 583).

(in-package :os.win32)

(defconstant +d3-blob-rec+ 16)               ; a blob's record: the data's address and its size
(defconstant +d3-rs-hdr+ 40)                 ; a root signature's header (the record above)
(defconstant +d3-rs-par+ 32)                 ; a parameter's entry in the record
(defconstant +d3-rs-smp+ 52)                 ; a static sampler's entry (13 DWORDs)
(defconstant +d3-rs-rng+ 24)                 ; a range's entry in the record
(defconstant +d3-heap-rec+ 64)               ; a heap's record
(defconstant +d3-heap-mem+ 48)               ; the heap's memory in its record
(defconstant +d3-qh-rec+ 16)                 ; a query heap's record
(defconstant +d3-cs-rec+ 24)                 ; a command signature's record
(defconstant +d3-cs-arg+ 16)                 ; an argument description (D3D12_INDIRECT_ARGUMENT_DESC, 16 bytes)
(defconstant +d3-place-align+ 65536)         ; D3D12_DEFAULT_RESOURCE_PLACEMENT_ALIGNMENT ([WINE1123] include/d3d12.idl:140)
(defconstant +d3-msaa-align+ 4194304)        ; D3D12_DEFAULT_MSAA_RESOURCE_PLACEMENT_ALIGNMENT ([WINE1123] include/d3d12.idl:138)
(defconstant +d3-root-cost+ 64)              ; D3D12_MAX_ROOT_COST ([WINE1123] include/d3d12.idl:280)
(defconstant +d3-dxbc-hdr+ 44)               ; the container before the RTS0 data ([WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_write_root_signature_header)
(defconstant +d3-dxbc-tag+ #x43425844)       ; 'DXBC' ([WINE1123] libs/vkd3d/include/private/vkd3d_common.h:78, TAG_DXBC)
(defconstant +d3-rts0-tag+ #x30535452)       ; 'RTS0' (dxbc.c, shader_write_root_signature_header: TAG_RTS0; the macro itself not read *(unverified)*)

;; the MD5 state of the DXBC checksum and the scalars the parser and the writer pass on
(defparameter *d3-md5-v* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *d3-md5-bits* (make-array 2 :element-type 'u32 :initial-element 0))
(defparameter *d3-md5-in* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *d3-md5-w* (make-array 16 :element-type 'u32 :initial-element 0))
(declaim (type (simple-array u32 (4)) *d3-md5-v*) (type (simple-array u32 (2)) *d3-md5-bits*)
         (type (simple-array u8 (64)) *d3-md5-in*) (type (simple-array u32 (16)) *d3-md5-w*))
(defparameter *d3-rs-ranges* 0)              ; the ranges of the parsed description, its cost, the RTS0 chunk and its size
(defparameter *d3-rs-cost* 0)
(defparameter *d3-rs-chunk* 0)
(defparameter *d3-rs-csize* 0)
(defparameter *d3-rs-hr* 0)                  ; why a parse made no record (an HRESULT)
(declaim (type u64 *d3-rs-ranges* *d3-rs-cost* *d3-rs-chunk* *d3-rs-csize*) (type u32 *d3-rs-hr*))

;;; ---- the DXBC checksum: vkd3d's MD5 variant -----------------------------------------------------------------------

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_transform: the constant of step I (the MD5STEP calls, RFC 1321's)
(defun d3-md5-k (i)
  "the MD5 constant of step I (0 to 63)"
  (declare (type u32 i))
  (case i
    (0 #xd76aa478) (1 #xe8c7b756) (2 #x242070db) (3 #xc1bdceee) (4 #xf57c0faf) (5 #x4787c62a) (6 #xa8304613) (7 #xfd469501)
    (8 #x698098d8) (9 #x8b44f7af) (10 #xffff5bb1) (11 #x895cd7be) (12 #x6b901122) (13 #xfd987193) (14 #xa679438e) (15 #x49b40821)
    (16 #xf61e2562) (17 #xc040b340) (18 #x265e5a51) (19 #xe9b6c7aa) (20 #xd62f105d) (21 #x02441453) (22 #xd8a1e681) (23 #xe7d3fbc8)
    (24 #x21e1cde6) (25 #xc33707d6) (26 #xf4d50d87) (27 #x455a14ed) (28 #xa9e3e905) (29 #xfcefa3f8) (30 #x676f02d9) (31 #x8d2a4c8a)
    (32 #xfffa3942) (33 #x8771f681) (34 #x6d9d6122) (35 #xfde5380c) (36 #xa4beea44) (37 #x4bdecfa9) (38 #xf6bb4b60) (39 #xbebfbc70)
    (40 #x289b7ec6) (41 #xeaa127fa) (42 #xd4ef3085) (43 #x04881d05) (44 #xd9d4d039) (45 #xe6db99e5) (46 #x1fa27cf8) (47 #xc4ac5665)
    (48 #xf4292244) (49 #x432aff97) (50 #xab9423a7) (51 #xfc93a039) (52 #x655b59c3) (53 #x8f0ccc92) (54 #xffeff47d) (55 #x85845dd1)
    (56 #x6fa87e4f) (57 #xfe2ce6e0) (58 #xa3014314) (59 #x4e0811a1) (60 #xf7537e82) (61 #xbd3af235) (62 #x2ad7d2bb) (63 #xeb86d391)
    (t 0)))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_transform: the rotation of step I (7 12 17 22, 5 9 14 20, 4 11 16 23, 6 10 15 21)
(defun d3-md5-s (i)
  "the rotation of step I"
  (declare (type u32 i))
  (let ((r (floor i 16)) (m (mod i 4)))
    (declare (type u32 r m))
    (cond ((= r 0) (case m (0 7) (1 12) (2 17) (t 22)))
          ((= r 1) (case m (0 5) (1 9) (2 14) (t 20)))
          ((= r 2) (case m (0 4) (1 11) (2 16) (t 23)))
          (t (case m (0 6) (1 10) (2 15) (t 21))))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_transform: the word of the block that step I adds (in[1], in[6], ...)
(defun d3-md5-g (i)
  "the index of the block's word that step I adds"
  (declare (type u32 i))
  (let ((r (floor i 16)) (j (mod i 16)))
    (declare (type u32 r j))
    (cond ((= r 0) j)
          ((= r 1) (mod (+ (* 5 j) 1) 16))
          ((= r 2) (mod (+ (* 3 j) 5) 16))
          (t (mod (* 7 j) 16)))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, the macros F1 to F4 (F2 is F1 of z, x, y; F4 is y ^ (x | ~z))
(defun d3-md5-f (i x y z)
  "the round function of step I on X, Y and Z"
  (declare (type u32 i x y z))
  (let ((r (floor i 16)))
    (declare (type u32 r))
    (cond ((= r 0) (logxor z (logand x (logxor y z))))
          ((= r 1) (logxor y (logand z (logxor x y))))
          ((= r 2) (logxor x (logxor y z)))
          (t (logxor y (logior x (logxor z #xFFFFFFFF)))))))

; xspe's own: the 32-bit rotation of MD5STEP (checksum.c), the right part by 32 - S
(defun d3-rotl (x s)
  "X rotated left by S bits, 0 < S < 32"
  (declare (type u32 x s))
  (let ((r (- 32 s)))
    (declare (type u32 r))
    (wrap 32 (logior (ash x s) (ash x (- r))))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_transform: the sixteen words of the block, read little-endian
(defun d3-md5-word (k)
  "the little-endian word of *D3-MD5-IN* at K"
  (declare (type u32 k))
  (let ((b0 (wrap 32 (aref *d3-md5-in* k)))
        (b1 (wrap 32 (aref *d3-md5-in* (+ k 1))))
        (b2 (wrap 32 (aref *d3-md5-in* (+ k 2))))
        (b3 (wrap 32 (aref *d3-md5-in* (+ k 3)))))
    (declare (type u32 b0 b1 b2 b3))
    (logior (logior b0 (ash b1 8)) (logior (ash b2 16) (ash b3 24)))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_transform: the sixty-four steps on the block *D3-MD5-W*
(defun d3-md5-block ()
  "one block into the state *D3-MD5-V*: the words of *D3-MD5-IN*, then the rounds and the sums"
  (let ((s0 (aref *d3-md5-v* 0)) (s1 (aref *d3-md5-v* 1)) (s2 (aref *d3-md5-v* 2)) (s3 (aref *d3-md5-v* 3)))
    (declare (type u32 s0 s1 s2 s3))
    (dotimes (j 16)
      (setf (aref *d3-md5-w* j) (d3-md5-word (* 4 j))))
    (dotimes (i 64)
      (let* ((wi (mod (- 4 (mod i 4)) 4))
             (xi (mod (+ wi 1) 4))
             (yi (mod (+ wi 2) 4))
             (zi (mod (+ wi 3) 4))
             (g (d3-md5-g i))
             (f (d3-md5-f i (aref *d3-md5-v* xi) (aref *d3-md5-v* yi) (aref *d3-md5-v* zi)))
             (tt (wrap 32 (+ (aref *d3-md5-v* wi) f (aref *d3-md5-w* g) (d3-md5-k i)))))
        (declare (type u32 wi xi yi zi g f tt))
        (setf (aref *d3-md5-v* wi) (wrap 32 (+ (d3-rotl tt (d3-md5-s i)) (aref *d3-md5-v* xi))))))
    (setf (aref *d3-md5-v* 0) (wrap 32 (+ (aref *d3-md5-v* 0) s0))
          (aref *d3-md5-v* 1) (wrap 32 (+ (aref *d3-md5-v* 1) s1))
          (aref *d3-md5-v* 2) (wrap 32 (+ (aref *d3-md5-v* 2) s2))
          (aref *d3-md5-v* 3) (wrap 32 (+ (aref *d3-md5-v* 3) s3)))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_init
(defun d3-md5-init ()
  "the state and the bit count of a new checksum"
  (setf (aref *d3-md5-v* 0) #x67452301
        (aref *d3-md5-v* 1) #xefcdab89
        (aref *d3-md5-v* 2) #x98badcfe
        (aref *d3-md5-v* 3) #x10325476
        (aref *d3-md5-bits* 0) 0
        (aref *d3-md5-bits* 1) 0)
  nil)

; xspe's own: N bytes of the guest at SRC + POS into *D3-MD5-IN* from DST
(defun d3-md5-copy (src pos dst n)
  "N bytes of the guest memory at SRC + POS copied into *D3-MD5-IN* from DST"
  (declare (type u64 src pos) (type u32 dst n))
  (dotimes (i n)
    (setf (aref *d3-md5-in* (+ dst i)) (mem-read 8 (+ src pos i)))))

; xspe's own: the bytes of *D3-MD5-IN* from FROM to TO set to zero
(defun d3-md5-zero (from to)
  "the bytes of *D3-MD5-IN* from FROM below TO set to zero"
  (declare (type u32 from to))
  (dotimes (i (- to from))
    (setf (aref *d3-md5-in* (+ from i)) 0))
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_update (the byte reversals are the identity here)
(defun d3-md5-update (src len)
  "N bytes of the guest memory at SRC added to the checksum"
  (declare (type u64 src) (type u32 len))
  (let* ((t0 (aref *d3-md5-bits* 0))
         (tt (logand (ash t0 -3) 63))
         (pos 0)
         (rem len)
         (stop 0))
    (declare (type u32 t0 tt rem stop) (type u64 pos))
    (setf (aref *d3-md5-bits* 0) (wrap 32 (+ t0 (ash len 3))))
    (when (< (aref *d3-md5-bits* 0) t0)
      (setf (aref *d3-md5-bits* 1) (wrap 32 (+ (aref *d3-md5-bits* 1) 1))))
    (setf (aref *d3-md5-bits* 1) (wrap 32 (+ (aref *d3-md5-bits* 1) (ash len -29))))
    (when (/= tt 0)
      (let ((need (- 64 tt)))
        (declare (type u32 need))
        (if (< rem need)
            (progn (d3-md5-copy src 0 tt rem)
                   (setq stop 1))
            (progn (d3-md5-copy src 0 tt need)
                   (d3-md5-block)
                   (setq pos need)
                   (setq rem (- rem need))))))
    (when (= stop 0)
      (loop while (>= rem 64) do
        (d3-md5-copy src pos 0 64)
        (d3-md5-block)
        (setq pos (+ pos 64))
        (setq rem (- rem 64)))
      (d3-md5-copy src pos 0 rem))
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/checksum.c, md5_final with VKD3D_MD5_DXBC: the padding of the last block, its
; length in bits (the low word) and its last word (the bit count shifted by 2, or 1)
(defun d3-md5-final ()
  "the last block of the checksum and the state: the DXBC variant of the padding"
  (let ((count (logand (ash (aref *d3-md5-bits* 0) -3) 63)))
    (declare (type u32 count))
    (setf (aref *d3-md5-in* count) #x80)
    (setq count (+ count 1))
    (let ((padding (- 64 count)))
      (declare (type u32 padding))
      (if (< padding 8)
          (progn (d3-md5-zero count 64)
                 (d3-md5-block)
                 (d3-md5-zero 0 64))
          (progn (dotimes (k count)
                   (setf (aref *d3-md5-in* (+ (- (- count 1) k) 4))
                         (aref *d3-md5-in* (- (- count 1) k))))
                 (d3-md5-zero (+ count 4) 64))))
    (let* ((len0 (aref *d3-md5-bits* 0))
           (len1 (wrap 32 (logior (ash len0 -2) 1))))
      (declare (type u32 len0 len1))
      (setf (aref *d3-md5-in* 0) (logand len0 255)
            (aref *d3-md5-in* 1) (logand (ash len0 -8) 255)
            (aref *d3-md5-in* 2) (logand (ash len0 -16) 255)
            (aref *d3-md5-in* 3) (logand (ash len0 -24) 255)
            (aref *d3-md5-in* 60) (logand len1 255)
            (aref *d3-md5-in* 61) (logand (ash len1 -8) 255)
            (aref *d3-md5-in* 62) (logand (ash len1 -16) 255)
            (aref *d3-md5-in* 63) (logand (ash len1 -24) 255)))
    (d3-md5-block)
    nil))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, compute_dxbc_checksum: the bytes from 20 on (DXBC_CHECKSUM_SKIP_BYTE_COUNT)
(defun d3-dxbc-sum (addr size)
  "the checksum of the container at ADDR of SIZE bytes, its words left in *D3-MD5-V*"
  (declare (type u64 addr size))
  (d3-md5-init)
  (d3-md5-update (+ addr 20) (wrap 32 (- size 20)))
  (d3-md5-final)
  nil)

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, parse_dxbc: the stored checksum (bytes 4 to 19) must equal the computed one
(defun d3-dxbc-sum-ok (addr size)
  "T when the stored checksum of the container at ADDR of SIZE bytes is the computed one"
  (declare (type u64 addr size))
  (d3-dxbc-sum addr size)
  (let ((ok 1))
    (declare (type u32 ok))
    (dotimes (i 4)
      (when (/= (mem-read 32 (+ addr 4 (* 4 i)) :le) (aref *d3-md5-v* i))
        (setq ok 0)))
    (= ok 1)))

;;; ---- the blob: ID3DBlob ---------------------------------------------------------------------------------------

; xspe's own: a blob's record (the data and the size) and its object, the references 1 (the caller's)
(defun d3-blob-data (this)
  "the data's address of the blob THIS (ID3DBlob::GetBufferPointer), 0 when THIS is no blob"
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-blob+) (mem-read 64 (d3-payload this) :le) 0))

; [WINESRC] include/d3dcommon.idl, ID3D10Blob::GetBufferSize (SIZE_T)
(defun d3-blob-size (this)
  "the size of the blob THIS (ID3DBlob::GetBufferSize), 0 when THIS is no blob"
  (declare (type u64 this))
  (if (= (d3-kind-of this) +d3-k-blob+) (mem-read 64 (+ (d3-payload this) 8) :le) 0))

; xspe's own: the memory of a record or a blob's data: the chunk's bump when it fits, else a region of its own
(defun d3-rs-mem (n)
  "N bytes of zeroed guest memory -> the address, 0 when there is none"
  (declare (type u64 n))
  (if (<= n +d3-chunk+) (d3-alloc n) (vm-alloc n)))

;;; ---- root signatures: the parser ---------------------------------------------------------------------------------

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, require_space: COUNT items of SIZE bytes at OFFSET fit in DSIZE bytes
; (the test is written without the wrap of the C version when OFFSET is past the end)
(defun d3-rs-room (offset count size dsize)
  "T when COUNT items of SIZE bytes at OFFSET lie inside DSIZE bytes"
  (declare (type u64 offset count size dsize))
  (or (= count 0)
      (and (<= offset dsize) (>= (- dsize offset) (* count size)))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, parse_dxbc and for_each_dxbc_section: each chunk's offset and size lie in
; the data; the first RTS0 chunk is the root signature (the others are not read)
(defun d3-rs-chunks (dx size)
  "the RTS0 chunk of the container at DX of SIZE bytes into *D3-RS-CHUNK* and *D3-RS-CSIZE*; 0, else E_INVALIDARG"
  (declare (type u64 dx size))
  (let ((count (mem-read 32 (+ dx 28) :le))
        (hr 0))
    (declare (type u32 count hr))
    (dotimes (i count)
      (when (= hr 0)
        (let ((off (wrap 64 (mem-read 32 (+ dx 32 (* 4 i)) :le))))
          (declare (type u64 off))
          (if (or (>= off size) (not (d3-rs-room off 2 4 size)))
              (setq hr +hr-e-invalidarg+)
              (let ((tag (mem-read 32 (+ dx off) :le))
                    (csz (wrap 64 (mem-read 32 (+ dx off 4) :le))))
                (declare (type u32 tag) (type u64 csz))
                (cond ((not (d3-rs-room (+ off 8) 1 csz size)) (setq hr +hr-e-invalidarg+))
                      ((and (= tag +d3-rts0-tag+) (= *d3-rs-chunk* 0))
                       (setq *d3-rs-chunk* (+ dx off 8))
                       (setq *d3-rs-csize* csz))
                      (t nil)))))))
    (cond ((/= hr 0) hr)
          ((= *d3-rs-chunk* 0) +hr-e-invalidarg+)
          (t 0))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, parse_dxbc: the header of 32 bytes, the tag, the checksum, the version 1
(defun d3-rs-dxbc (dx size)
  "the RTS0 chunk of the container at DX of SIZE bytes (its header, checksum and chunks checked); 0, else E_INVALIDARG"
  (declare (type u64 dx size))
  (setq *d3-rs-chunk* 0)
  (setq *d3-rs-csize* 0)
  (cond ((< size 32) +hr-e-invalidarg+)
        ((/= (mem-read 32 dx :le) +d3-dxbc-tag+) +hr-e-invalidarg+)
        ((not (d3-dxbc-sum-ok dx size)) +hr-e-invalidarg+)
        ((/= (mem-read 32 (+ dx 20) :le) 1) +hr-e-invalidarg+)
        (t (d3-rs-chunks dx size))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_parse_root_parameters and the readers of each parameter: the
; payload of parameter E (the entry in the RTS0 data at C) checked, its ranges and its cost added to the totals
(defun d3-rs-scan-param (c dsize ver e)
  "one parameter of the RTS0 data at C checked (its entry at E): the totals *D3-RS-RANGES* and *D3-RS-COST* grow; 0, else E_INVALIDARG"
  (declare (type u64 c dsize e) (type u32 ver))
  (let* ((ty (mem-read 32 e :le))
         (off (wrap 64 (mem-read 32 (+ e 8) :le))))
    (declare (type u32 ty) (type u64 off))
    (cond ((= ty 0)
           (cond ((not (d3-rs-room off 2 4 dsize)) +hr-e-invalidarg+)
                 (t (let ((rc (wrap 64 (mem-read 32 (+ c off) :le)))
                          (roff (wrap 64 (mem-read 32 (+ c off 4) :le))))
                      (declare (type u64 rc roff))
                      (cond ((not (d3-rs-room roff rc (if (= ver 1) 20 24) dsize)) +hr-e-invalidarg+)
                            (t (setq *d3-rs-ranges* (+ *d3-rs-ranges* rc))
                               (setq *d3-rs-cost* (+ *d3-rs-cost* 1))
                               0))))))
          ((= ty 1)
           (cond ((not (d3-rs-room off 3 4 dsize)) +hr-e-invalidarg+)
                 (t (setq *d3-rs-cost* (+ *d3-rs-cost* (wrap 64 (mem-read 32 (+ c off 8) :le))))
                    0)))
          ((or (= ty 2) (= ty 3) (= ty 4))
           (cond ((not (d3-rs-room off (if (= ver 1) 2 3) 4 dsize)) +hr-e-invalidarg+)
                 (t (setq *d3-rs-cost* (+ *d3-rs-cost* 2))
                    0)))
          (t +hr-e-invalidarg+))))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_parse_root_signature: the version, the parameter count and offset
; (require 6 DWORDs), the static samplers (13 DWORDs each); the totals for the record
(defun d3-rs-scan (c dsize)
  "the RTS0 data at C of DSIZE bytes checked as vkd3d's parser does; the totals into *D3-RS-RANGES* and *D3-RS-COST*; 0, else E_INVALIDARG"
  (declare (type u64 c dsize))
  (setq *d3-rs-ranges* 0)
  (setq *d3-rs-cost* 0)
  (if (not (d3-rs-room 0 6 4 dsize))
      +hr-e-invalidarg+
      (let ((ver (mem-read 32 c :le)))
        (declare (type u32 ver))
        (if (and (/= ver 1) (/= ver 2))
            +hr-e-invalidarg+
            (let* ((np (mem-read 32 (+ c 4) :le))
                   (poff (wrap 64 (mem-read 32 (+ c 8) :le)))
                   (ns (mem-read 32 (+ c 12) :le))
                   (soff (wrap 64 (mem-read 32 (+ c 16) :le)))
                   (hr 0))
              (declare (type u32 np ns hr) (type u64 poff soff))
              (cond ((not (d3-rs-room poff (* 3 (wrap 64 np)) 4 dsize)) (setq hr +hr-e-invalidarg+))
                    ((not (d3-rs-room soff (* 13 (wrap 64 ns)) 4 dsize)) (setq hr +hr-e-invalidarg+))
                    (t (dotimes (i np)
                         (when (= hr 0)
                           (setq hr (d3-rs-scan-param c dsize ver (+ c poff (* 12 i))))))))
              hr)))))

; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_root_signature_info_from_desc: the parameter payload's fields in turn
(defun d3-rs-fill (rec c)
  "the record REC filled from the RTS0 data at C, checked by D3-RS-SCAN: the header, the parameters, the samplers and the
   ranges (a table's ranges copied in turn, in the order of the record)"
  (declare (type u64 rec c))
  (let* ((ver (mem-read 32 c :le))
         (np (mem-read 32 (+ c 4) :le))
         (poff (wrap 64 (mem-read 32 (+ c 8) :le)))
         (ns (mem-read 32 (+ c 12) :le))
         (soff (wrap 64 (mem-read 32 (+ c 16) :le)))
         (ptab (+ rec +d3-rs-hdr+))
         (stab (+ ptab (* +d3-rs-par+ (wrap 64 np))))
         (rtab (+ stab (* +d3-rs-smp+ (wrap 64 ns))))
         (rcur 0))
    (declare (type u32 ver np ns) (type u64 poff soff ptab stab rtab rcur))
    (mem-write 32 rec ver :le)
    (mem-write 32 (+ rec 4) (mem-read 32 (+ c 20) :le) :le)
    (mem-write 32 (+ rec 8) np :le)
    (mem-write 32 (+ rec 12) ns :le)
    (mem-write 32 (+ rec 16) (wrap 32 *d3-rs-cost*) :le)
    (mem-write 64 (+ rec 24) ptab :le)
    (mem-write 64 (+ rec 32) stab :le)
    (dotimes (i np)
      (let* ((e (+ c poff (* 12 i)))
             (d (+ ptab (* +d3-rs-par+ i)))
             (ty (mem-read 32 e :le))
             (off (wrap 64 (mem-read 32 (+ e 8) :le))))
        (declare (type u32 ty) (type u64 e d off))
        (mem-write 32 d ty :le)
        (mem-write 32 (+ d 4) (mem-read 32 (+ e 4) :le) :le)
        (cond ((= ty 0)
               (let ((rc (mem-read 32 (+ c off) :le))
                     (roff (wrap 64 (mem-read 32 (+ c off 4) :le))))
                 (declare (type u32 rc) (type u64 roff))
                 (mem-write 32 (+ d 8) rc :le)
                 (mem-write 64 (+ d 16) (+ rtab (* +d3-rs-rng+ rcur)) :le)
                 (dotimes (j rc)
                   (let* ((r (+ c roff (* (if (= ver 1) 20 24) j)))
                          (dst (+ rtab (* +d3-rs-rng+ (+ rcur j)))))
                     (declare (type u64 r dst))
                     (mem-write 32 dst (mem-read 32 r :le) :le)
                     (mem-write 32 (+ dst 4) (mem-read 32 (+ r 4) :le) :le)
                     (mem-write 32 (+ dst 8) (mem-read 32 (+ r 8) :le) :le)
                     (mem-write 32 (+ dst 12) (mem-read 32 (+ r 12) :le) :le)
                     (mem-write 32 (+ dst 16) (if (= ver 1) 0 (mem-read 32 (+ r 16) :le)) :le)
                     (mem-write 32 (+ dst 20) (mem-read 32 (+ r (if (= ver 1) 16 20)) :le) :le)))
                 (setq rcur (+ rcur rc))))
              ((= ty 1)
               (mem-write 32 (+ d 8) (mem-read 32 (+ c off) :le) :le)
               (mem-write 32 (+ d 12) (mem-read 32 (+ c off 4) :le) :le)
               (mem-write 32 (+ d 16) (mem-read 32 (+ c off 8) :le) :le))
              (t
               (mem-write 32 (+ d 8) (mem-read 32 (+ c off) :le) :le)
               (mem-write 32 (+ d 12) (mem-read 32 (+ c off 4) :le) :le)
               (mem-write 32 (+ d 16) (if (= ver 1) 0 (mem-read 32 (+ c off 8) :le)) :le)))))
    (dotimes (k ns)
      (let ((src (+ c soff (* 52 k)))
            (dst (+ stab (* 52 k))))
        (declare (type u64 src dst))
        (dotimes (w 13)
          (mem-write 32 (+ dst (* 4 w)) (mem-read 32 (+ src (* 4 w)) :le) :le))))
    nil))

; xspe's own: the record of a parsed description, its memory exact (the header, the parameters, the samplers, the ranges)
; [WINE1123] libs/vkd3d/libs/vkd3d/state.c, d3d12_root_signature_create: vkd3d_parse_root_signature_v_1_0, then the init
(defun d3-rs-parse (dx size)
  "the root signature record of the container at DX of SIZE bytes -> the record; 0 with *D3-RS-HR* set when it is none"
  (declare (type u64 dx size))
  (let ((hr (d3-rs-dxbc dx size)))
    (declare (type u32 hr))
    (if (/= hr 0)
        (progn (setq *d3-rs-hr* hr) 0)
        (let ((sc (d3-rs-scan *d3-rs-chunk* *d3-rs-csize*)))
          (declare (type u32 sc))
          (if (/= sc 0)
              (progn (setq *d3-rs-hr* sc) 0)
              (let* ((np (mem-read 32 (+ *d3-rs-chunk* 4) :le))
                     (ns (mem-read 32 (+ *d3-rs-chunk* 12) :le))
                     (bytes (+ +d3-rs-hdr+ (* +d3-rs-par+ (wrap 64 np)) (* +d3-rs-smp+ (wrap 64 ns))
                               (* +d3-rs-rng+ *d3-rs-ranges*)))
                     (rec (d3-rs-mem bytes)))
                (declare (type u32 np ns) (type u64 bytes rec))
                (if (= rec 0)
                    (progn (setq *d3-rs-hr* +hr-e-outofmemory+) 0)
                    (progn (d3-rs-fill rec *d3-rs-chunk*)
                           (setq *d3-rs-hr* 0)
                           rec))))))))

;;; ---- root signatures: the writer (the serializers) -----------------------------------------------------------

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, validate_root_signature_desc, validate_descriptor_table_v_1_0 and _1_1,
; and the writer's default of shader_write_root_parameters: a table's ranges are SRV, UAV, CBV or SAMPLER, not both
; kinds in one table; a parameter's type is one of the five
(defun d3-rs-check (d ver)
  "the checks of the description D of version VER before it is written: 0, else E_INVALIDARG"
  (declare (type u64 d) (type u32 ver))
  (let* ((np (mem-read 32 d :le))
         (pars (mem-read 64 (+ d 8) :le))
         (hr 0))
    (declare (type u32 np) (type u64 pars) (type u32 hr))
    (dotimes (i np)
      (when (= hr 0)
        (let* ((p (+ pars (* 32 i)))
               (pt (mem-read 32 p :le)))
          (declare (type u64 p) (type u32 pt))
          (cond ((= pt 0)
                 (let ((rc (mem-read 32 (+ p 8) :le))
                       (rs (mem-read 64 (+ p 16) :le))
                       (sr 0)
                       (sm 0))
                   (declare (type u32 rc sr sm) (type u64 rs))
                   (dotimes (j rc)
                     (let ((rt (mem-read 32 (+ rs (* (if (= ver 1) 20 24) j)) :le)))
                       (declare (type u32 rt))
                       (cond ((> rt 3) (setq hr +hr-e-invalidarg+))
                             ((= rt 3) (setq sm 1))
                             (t (setq sr 1)))))
                   (when (and (= sr 1) (= sm 1))
                     (setq hr +hr-e-invalidarg+))))
                ((> pt 4) (setq hr +hr-e-invalidarg+))
                (t nil)))))
    hr))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_write_root_signature and its helpers: the chunk's size
(defun d3-rs-size (d ver)
  "the size of the RTS0 data (the chunk) of the description D of version VER"
  (declare (type u64 d) (type u32 ver))
  (let* ((np (mem-read 32 d :le))
         (pars (mem-read 64 (+ d 8) :le))
         (ns (mem-read 32 (+ d 16) :le))
         (total (+ 24 (* 12 (wrap 64 np)) (* 52 (wrap 64 ns)))))
    (declare (type u32 np ns) (type u64 pars total))
    (dotimes (i np)
      (let* ((p (+ pars (* 32 i)))
             (pt (mem-read 32 p :le)))
        (declare (type u64 p) (type u32 pt))
        (cond ((= pt 0)
               (setq total (+ total 8 (* (if (= ver 1) 20 24) (wrap 64 (mem-read 32 (+ p 8) :le))))))
              ((= pt 1) (setq total (+ total 12)))
              (t (setq total (+ total (if (= ver 1) 8 12)))))))
    total))

; [WINE1123] libs/vkd3d/libs/vkd3d-shader/dxbc.c, shader_write_root_signature_header, shader_write_root_signature,
; shader_write_root_parameters, shader_write_descriptor_table(1), shader_write_root_constants, shader_write_root_descriptor(1),
; shader_write_static_samplers: the container and the RTS0 data, offsets from the data's start
(defun d3-rs-write (d ver out chunk)
  "the container at OUT for the description D of version VER, its RTS0 data CHUNK bytes long (the checksum is not written here)"
  (declare (type u64 d out chunk) (type u32 ver))
  (let* ((np (mem-read 32 d :le))
         (pars (mem-read 64 (+ d 8) :le))
         (ns (mem-read 32 (+ d 16) :le))
         (samps (mem-read 64 (+ d 24) :le))
         (flags (mem-read 32 (+ d 32) :le))
         (base (+ out +d3-dxbc-hdr+))
         (pay (+ base 24 (* 12 (wrap 64 np)))))
    (declare (type u32 np ns flags) (type u64 pars samps base pay))
    (mem-write 32 out +d3-dxbc-tag+ :le)
    (mem-write 32 (+ out 20) 1 :le)
    (mem-write 32 (+ out 24) (+ chunk +d3-dxbc-hdr+) :le)
    (mem-write 32 (+ out 28) 1 :le)
    (mem-write 32 (+ out 32) 36 :le)
    (mem-write 32 (+ out 36) +d3-rts0-tag+ :le)
    (mem-write 32 (+ out 40) chunk :le)
    (mem-write 32 base ver :le)
    (mem-write 32 (+ base 4) np :le)
    (mem-write 32 (+ base 8) 24 :le)
    (mem-write 32 (+ base 12) ns :le)
    (mem-write 32 (+ base 20) flags :le)
    (dotimes (i np)
      (let* ((p (+ pars (* 32 i)))
             (e (+ base 24 (* 12 i)))
             (pt (mem-read 32 p :le)))
        (declare (type u64 p e) (type u32 pt))
        (mem-write 32 e pt :le)
        (mem-write 32 (+ e 4) (mem-read 32 (+ p 24) :le) :le)
        (mem-write 32 (+ e 8) (wrap 32 (- pay base)) :le)
        (cond ((= pt 0)
               (let ((rc (wrap 64 (mem-read 32 (+ p 8) :le)))
                     (rs (mem-read 64 (+ p 16) :le)))
                 (declare (type u64 rc rs))
                 (mem-write 32 pay rc :le)
                 (mem-write 32 (+ pay 4) (wrap 32 (+ (- pay base) 8)) :le)
                 (dotimes (j (wrap 32 rc))
                   (let* ((r (+ rs (* (if (= ver 1) 20 24) j)))
                          (w (+ pay 8 (* (if (= ver 1) 20 24) j))))
                     (declare (type u64 r w))
                     (mem-write 32 w (mem-read 32 r :le) :le)
                     (mem-write 32 (+ w 4) (mem-read 32 (+ r 4) :le) :le)
                     (mem-write 32 (+ w 8) (mem-read 32 (+ r 8) :le) :le)
                     (mem-write 32 (+ w 12) (mem-read 32 (+ r 12) :le) :le)
                     (if (= ver 1)
                         (mem-write 32 (+ w 16) (mem-read 32 (+ r 16) :le) :le)
                         (progn (mem-write 32 (+ w 16) (mem-read 32 (+ r 16) :le) :le)
                                (mem-write 32 (+ w 20) (mem-read 32 (+ r 20) :le) :le)))))
                 (setq pay (+ pay 8 (* (if (= ver 1) 20 24) rc)))))
              ((= pt 1)
               (mem-write 32 pay (mem-read 32 (+ p 8) :le) :le)
               (mem-write 32 (+ pay 4) (mem-read 32 (+ p 12) :le) :le)
               (mem-write 32 (+ pay 8) (mem-read 32 (+ p 16) :le) :le)
               (setq pay (+ pay 12)))
              (t
               (mem-write 32 pay (mem-read 32 (+ p 8) :le) :le)
               (mem-write 32 (+ pay 4) (mem-read 32 (+ p 12) :le) :le)
               (when (/= ver 1) (mem-write 32 (+ pay 8) (mem-read 32 (+ p 16) :le) :le))
               (setq pay (+ pay (if (= ver 1) 8 12)))))))
    (mem-write 32 (+ base 16) (wrap 32 (- pay base)) :le)
    (dotimes (k ns)
      (let ((src (+ samps (* 52 k)))
            (dst (+ pay (* 52 k))))
        (declare (type u64 src dst))
        (dotimes (w 13)
          (mem-write 32 (+ dst (* 4 w)) (mem-read 32 (+ src (* 4 w)) :le) :le))))
    nil))

; xspe's own: a serializer's error: the error blob is not written (no message text is made), refused once when one was asked
(defun d3-rs-fail (err hr)
  "the HRESULT HR of a failed serialize: when an error blob was asked for, its text is refused (index 583) and not written"
  (declare (type u64 err) (type u32 hr))
  (if (/= err 0)
      (d3-refuse +d3-i-sererr+ "d3d12: D3D12SerializeRootSignature failed: the error blob is null (vkd3d writes the message text; not made here)" hr)
      hr))

; [WINE1123] libs/vkd3d/libs/vkd3d/vkd3d_main.c, vkd3d_serialize_root_signature and vkd3d_serialize_versioned_root_signature:
; the blob holds the container; the checksum is written last (dxbc.c, vkd3d_shader_serialize_root_signature)
(defun d3-rs-serialize (d ver blob err)
  "the description D of version VER into a blob (references 1) written to BLOB; E_INVALIDARG on a version or a check, else S_OK"
  (declare (type u64 d blob err) (type u32 ver))
  (let ((hr (if (and (/= ver 1) (/= ver 2)) +hr-e-invalidarg+ (d3-rs-check d ver))))
    (declare (type u32 hr))
    (if (/= hr 0)
        (d3-rs-fail err hr)
        (let* ((chunk (d3-rs-size d ver))
               (total (+ chunk +d3-dxbc-hdr+))
               (dx (d3-rs-mem total))
               (rec (d3-alloc +d3-blob-rec+)))
          (declare (type u64 chunk total dx rec))
          (if (or (= dx 0) (= rec 0))
              (d3-rs-fail err +hr-e-outofmemory+)
              (progn
                (d3-rs-write d ver dx chunk)
                (d3-dxbc-sum dx total)
                (dotimes (i 4)
                  (mem-write 32 (+ dx 4 (* 4 i)) (aref *d3-md5-v* i) :le))
                (mem-write 64 rec dx :le)
                (mem-write 64 (+ rec 8) total :le)
                (let ((o (d3-new +d3-k-blob+ rec 1)))
                  (declare (type u64 o))
                  (if (= o 0)
                      (d3-rs-fail err +hr-e-outofmemory+)
                      (progn (d3-put blob o) 0)))))))))

; [WINESRC] dlls/d3d12/d3d12_main.c, D3D12SerializeRootSignature (forwards to vkd3d_serialize_root_signature): the version
; must be 1.0, the blob is not null (E_INVALIDARG); the error blob is set to null first
(defun d3-serialize-root-signature (desc version blob err)
  "D3D12SerializeRootSignature: the version 1.0 description DESC into the blob BLOB (error blob ERR)"
  (declare (type u64 desc blob err) (type u32 version))
  (cond ((= desc 0) +hr-e-invalidarg+)
        ((/= version 1) +hr-e-invalidarg+)
        ((= blob 0) +hr-e-invalidarg+)
        (t (d3-put err 0)
           (d3-rs-serialize desc 1 blob err))))

; [WINESRC] dlls/d3d12/d3d12_main.c, D3D12SerializeVersionedRootSignature: the versioned description holds its version at 0 and
; the 1.0 or 1.1 description at 8 (the union); the blob is not null
(defun d3-serialize-versioned (desc blob err)
  "D3D12SerializeVersionedRootSignature: the versioned description DESC into the blob BLOB (error blob ERR)"
  (declare (type u64 desc blob err))
  (cond ((= desc 0) +hr-e-invalidarg+)
        ((= blob 0) +hr-e-invalidarg+)
        (t (d3-put err 0)
           (d3-rs-serialize (+ desc 8) (mem-read 32 desc :le) blob err))))

;;; ---- root signature objects ---------------------------------------------------------------------------------

; [WINESRC] dlls/d3d12/d3d12_main.c and libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreateRootSignature: the blob is parsed,
; a root signature over the cost limit (D3D12_MAX_ROOT_COST, state.c) is E_INVALIDARG; the object's references come from QI
(defun d3-dev-create-rootsig (this dx size riid pp)
  "ID3D12Device::CreateRootSignature (the node mask is ignored, as vkd3d does): the object for the blob at DX of SIZE bytes"
  (declare (type u64 this dx size riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateRootSignature on an object that is no device (refused)" +hr-e-invalidarg+))
        ((or (= dx 0) (= size 0)) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let ((rec (d3-rs-parse dx size)))
             (declare (type u64 rec))
             (cond ((= rec 0) (d3-put pp 0) *d3-rs-hr*)
                   ((> (mem-read 32 (+ rec 16) :le) +d3-root-cost+) (d3-put pp 0) +hr-e-invalidarg+)
                   (t (let ((o (d3-new +d3-k-rootsig+ rec 0)))
                        (declare (type u64 o))
                        (if (= o 0)
                            (progn (d3-put pp 0) +hr-e-outofmemory+)
                            (d3-qi o riid pp)))))))))

;;; ---- heaps -----------------------------------------------------------------------------------------------------

; [WINE1123] libs/vkd3d/libs/vkd3d/resource.c, d3d12_heap_init and validate_heap_desc: a default of 1 for the node masks, the
; default placement alignment (64 KiB) for a zero alignment; a zero size, an alignment other than 64 KiB or 4 MiB, and
; ALLOW_DISPLAY (08h, a committed resource's only) are E_INVALIDARG
(defun d3-dev-create-memheap (this pdesc riid pp)
  "ID3D12Device::CreateHeap: a heap of its own memory (vm-alloc), its desc kept as vkd3d keeps it"
  (declare (type u64 this pdesc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateHeap on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= pdesc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let* ((size (mem-read 64 pdesc :le))
                  (htype (mem-read 32 (+ pdesc 8) :le))
                  (cpu (mem-read 32 (+ pdesc 12) :le))
                  (pool (mem-read 32 (+ pdesc 16) :le))
                  (cnm0 (mem-read 32 (+ pdesc 20) :le))
                  (vnm0 (mem-read 32 (+ pdesc 24) :le))
                  (align0 (mem-read 64 (+ pdesc 32) :le))
                  (flags (mem-read 32 (+ pdesc 40) :le))
                  (cnm (if (= cnm0 0) 1 cnm0))
                  (vnm (if (= vnm0 0) 1 vnm0))
                  (align (if (= align0 0) +d3-place-align+ align0))
                  (rec (d3-alloc +d3-heap-rec+)))
             (declare (type u64 size align0 align rec) (type u32 htype cpu pool cnm0 vnm0 cnm vnm flags))
             (cond ((or (= size 0)
                        (and (/= align +d3-place-align+) (/= align +d3-msaa-align+))
                        (/= (logand flags 8) 0))
                    (d3-put pp 0)
                    +hr-e-invalidarg+)
                   ((= rec 0) (d3-put pp 0) +hr-e-outofmemory+)
                   (t (let ((mem (vm-alloc size)))
                        (declare (type u64 mem))
                        (if (= mem 0)
                            (progn (d3-put pp 0) +hr-e-outofmemory+)
                            (progn
                              (mem-write 64 rec size :le)
                              (mem-write 32 (+ rec 8) htype :le)
                              (mem-write 32 (+ rec 12) cpu :le)
                              (mem-write 32 (+ rec 16) pool :le)
                              (mem-write 32 (+ rec 20) cnm :le)
                              (mem-write 32 (+ rec 24) vnm :le)
                              (mem-write 64 (+ rec 32) align :le)
                              (mem-write 32 (+ rec 40) flags :le)
                              (mem-write 64 (+ rec +d3-heap-mem+) mem :le)
                              (let ((o (d3-new +d3-k-memheap+ rec 0)))
                                (declare (type u64 o))
                                (if (= o 0)
                                    (progn (d3-put pp 0) +hr-e-outofmemory+)
                                    (d3-qi o riid pp))))))))))))

; [WINESRC] libs/vkd3d/libs/vkd3d/resource.c, d3d12_heap_GetDesc: a copy of the desc (the C return of a struct: the caller's place
; OUT first, the object second)
(defun d3-heap-get-desc (out this)
  "ID3D12Heap::GetDesc: the desc of the heap THIS written to OUT; OUT returned"
  (declare (type u64 out this))
  (when (and (/= out 0) (= (d3-kind-of this) +d3-k-memheap+))
    (let ((rec (d3-payload this)))
      (declare (type u64 rec))
      (mem-write 64 out (mem-read 64 rec :le) :le)
      (mem-write 32 (+ out 8) (mem-read 32 (+ rec 8) :le) :le)
      (mem-write 32 (+ out 12) (mem-read 32 (+ rec 12) :le) :le)
      (mem-write 32 (+ out 16) (mem-read 32 (+ rec 16) :le) :le)
      (mem-write 32 (+ out 20) (mem-read 32 (+ rec 20) :le) :le)
      (mem-write 32 (+ out 24) (mem-read 32 (+ rec 24) :le) :le)
      (mem-write 64 (+ out 32) (mem-read 64 (+ rec 32) :le) :le)
      (mem-write 32 (+ out 40) (mem-read 32 (+ rec 40) :le) :le)))
  out)

;;; ---- placed resources ----------------------------------------------------------------------------------------

; xspe's own: a resource record over a heap's memory (d3dres.lisp's layout; d3-res-make allocates its own memory, this does not).
; The description is copied as d3-dev-create-resource copies it (the title's), its MipLevels 0 made the full chain.
(defun d3-res-placed (pdesc state mem htype hflags bytes)
  "a resource record for the description PDESC whose memory is MEM (BYTES long) -> the record, 0 when there is no room"
  (declare (type u64 pdesc mem bytes) (type u32 state htype hflags))
  (let* ((dim (mem-read 32 pdesc :le))
         (w (mem-read 64 (+ pdesc #x10) :le))
         (h (mem-read 32 (+ pdesc #x18) :le))
         (dd (mem-read 16 (+ pdesc #x1C) :le))
         (mips0 (mem-read 16 (+ pdesc #x1E) :le))
         (mips (if (and (/= dim 1) (= mips0 0)) (d3-res-full-mips w h (if (= dim 4) dd 1)) mips0))
         (rec (d3-alloc +d3-res-size+)))
    (declare (type u32 dim h dd mips0 mips) (type u64 w rec))
    (if (= rec 0)
        0
        (progn
          (dotimes (i 7)
            (mem-write 64 (+ rec (* 8 i)) (mem-read 64 (+ pdesc (* 8 i)) :le) :le))
          (mem-write 16 (+ rec #x1E) mips :le)
          (mem-write 32 (+ rec +d3-res-heap+) htype :le)
          (mem-write 32 (+ rec +d3-res-hflags+) hflags :le)
          (mem-write 32 (+ rec +d3-res-state+) state :le)
          (mem-write 64 (+ rec +d3-res-mem+) mem :le)
          (mem-write 64 (+ rec +d3-res-bytes+) bytes :le)
          rec))))

; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreatePlacedResource; libs/vkd3d/libs/vkd3d/resource.c,
; d3d12_placed_resource_create and vkd3d_bind_heap_memory: the description is checked (d3-res-check), the heap is big enough
; (E_INVALIDARG, "Heap too small"), the offset is aligned to the placement alignment (a buffer 64 KiB, a texture the desc's
; Alignment or 64 KiB); vkd3d's FIXMEs for an unaligned offset are refused here (index 580)
(defun d3-dev-place-checked (heap offset pdesc state riid pp)
  "the placed resource of PDESC at OFFSET in the heap HEAP, once the description is checked"
  (declare (type u64 heap offset pdesc riid pp) (type u32 state))
  (let* ((hrec (d3-payload heap))
         (hsize (mem-read 64 hrec :le))
         (htype (mem-read 32 (+ hrec 8) :le))
         (hflags (mem-read 32 (+ hrec 40) :le))
         (hmem (mem-read 64 (+ hrec +d3-heap-mem+) :le))
         (dim (mem-read 32 pdesc :le))
         (w (mem-read 64 (+ pdesc #x10) :le))
         (h (mem-read 32 (+ pdesc #x18) :le))
         (dd (mem-read 16 (+ pdesc #x1C) :le))
         (mips0 (mem-read 16 (+ pdesc #x1E) :le))
         (fmt (mem-read 32 (+ pdesc #x20) :le))
         (samples (mem-read 32 (+ pdesc #x24) :le))
         (alignment (mem-read 64 (+ pdesc 8) :le))
         (mips (if (and (/= dim 1) (= mips0 0)) (d3-res-full-mips w h (if (= dim 4) dd 1)) mips0))
         (bytes (if (= dim 1) w (d3-res-layout-bytes dim w h dd mips fmt samples)))
         (al (if (or (= dim 1) (= alignment 0)) +d3-place-align+ alignment)))
    (declare (type u64 hsize hmem w alignment bytes al) (type u32 htype hflags dim h dd mips0 fmt samples mips))
    (cond ((and (/= dim 1) (= bytes 0))
           (d3-put pp 0)
           (d3-refuse +d3-i-tex+ "d3d12: ID3D12Device::CreatePlacedResource refused (E_NOTIMPL): a texture format with no element size here (lib.surface:dxgi-element-bytes)" +hr-e-notimpl+))
          ((/= (logand offset (- al 1)) 0)
           (d3-put pp 0)
           (d3-refuse +d3-i-placed+ "d3d12: ID3D12Device::CreatePlacedResource refused (E_NOTIMPL): the offset is not aligned to the placement alignment; vkd3d binds other memory here (FIXME), not this bridge" +hr-e-notimpl+))
          ((or (> offset hsize) (> bytes (- hsize offset)))
           (d3-put pp 0)
           +hr-e-invalidarg+)
          (t (let ((rec (d3-res-placed pdesc state (+ hmem offset) htype hflags bytes)))
               (declare (type u64 rec))
               (if (= rec 0)
                   (progn (d3-put pp 0) +hr-e-outofmemory+)
                   (let ((o (d3-new +d3-k-resource+ rec 0)))
                     (declare (type u64 o))
                     (if (= o 0)
                         (progn (d3-put pp 0) +hr-e-outofmemory+)
                         (d3-qi o riid pp)))))))))

; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_CreatePlacedResource: the heap and the description are checked first
(defun d3-dev-create-placed (this heap offset pdesc state pclear riid pp)
  "ID3D12Device::CreatePlacedResource: a resource whose memory is the heap HEAP's from OFFSET"
  (declare (type u64 this heap offset pdesc pclear riid pp) (type u32 state))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreatePlacedResource on an object that is no device (refused)" +hr-e-invalidarg+))
        ((or (= heap 0) (/= (d3-kind-of heap) +d3-k-memheap+) (= pdesc 0))
         (d3-put pp 0)
         +hr-e-invalidarg+)
        ((/= (d3-res-check pdesc state pclear) 0)
         (d3-put pp 0)
         +hr-e-invalidarg+)
        (t (d3-dev-place-checked heap offset pdesc state riid pp))))

; [WINESRC] libs/vkd3d/libs/vkd3d/device.c, d3d12_device_GetResourceAllocationInfo, d3d12_device_get_resource1_allocation_info,
; the buffer and texture rules; resource.c, vkd3d_get_image_allocation_info is not read: a texture's size is the bridge's own
; layout (d3-res-layout-bytes, d3dres.lisp), its alignment the desc's Alignment or 64 KiB. An invalid description (and a texture
; format with no element size here, refused: index 581) gives UINT64_MAX and the alignment 4 MiB for a multisampled one, else 64 KiB.
(defun d3-dev-alloc-info (out this mask count descs)
  "ID3D12Device::GetResourceAllocationInfo: the size and the alignment of the COUNT descriptions at DESCS, one after the other,
   written to OUT (the C return of the struct: OUT is the first argument) -> OUT"
  (declare (type u64 out this descs) (type u32 mask count) (ignore this mask))
  (let ((off 0)
        (align 0)
        (bad 0)
        (bal 0))
    (declare (type u64 off align bal) (type u32 bad))
    (dotimes (i count)
      (when (= bad 0)
        (let* ((desc (+ descs (* 56 i)))
               (dim (mem-read 32 desc :le))
               (w (mem-read 64 (+ desc #x10) :le))
               (h (mem-read 32 (+ desc #x18) :le))
               (dd (mem-read 16 (+ desc #x1C) :le))
               (mips0 (mem-read 16 (+ desc #x1E) :le))
               (fmt (mem-read 32 (+ desc #x20) :le))
               (samples (mem-read 32 (+ desc #x24) :le))
               (alignment (mem-read 64 (+ desc 8) :le))
               (mips (if (and (/= dim 1) (= mips0 0)) (d3-res-full-mips w h (if (= dim 4) dd 1)) mips0))
               (inv (if (/= samples 1) +d3-msaa-align+ +d3-place-align+))
               (bytes (if (= dim 1) w (d3-res-layout-bytes dim w h dd mips fmt samples))))
          (declare (type u64 desc w alignment bytes inv) (type u32 dim h dd mips0 fmt samples mips))
          (cond ((/= (d3-res-check desc 0 0) 0)
                 (setq bad 1)
                 (setq bal inv))
                ((= dim 1)
                 (setq off (+ (align-up off +d3-place-align+) (align-up w +d3-place-align+)))
                 (setq align (max align +d3-place-align+)))
                ((= bytes 0)
                 (d3-refuse +d3-i-alloc-fmt+ "d3d12: ID3D12Device::GetResourceAllocationInfo refused (UINT64_MAX): a texture format with no element size here (lib.surface:dxgi-element-bytes)" 0)
                 (setq bad 1)
                 (setq bal inv))
                (t (let ((r (if (= alignment 0) +d3-place-align+ alignment)))
                     (declare (type u64 r))
                     (setq off (+ (align-up off r) (align-up bytes r)))
                     (setq align (max align r))))))))
    (when (/= out 0)
      (mem-write 64 out (if (= bad 0) off #xFFFFFFFFFFFFFFFF) :le)
      (mem-write 64 (+ out 8) (if (= bad 0) align bal) :le))
    out))

;;; ---- query heaps and command signatures ----------------------------------------------------------------------

; [WINESRC] libs/vkd3d/libs/vkd3d/resource.c, d3d12_query_heap_create: OCCLUSION (0), TIMESTAMP (1) and PIPELINE_STATISTICS (2)
; are created; SO_STATISTICS needs transform feedback (vkd3d: E_NOTIMPL, refused here, index 582); any other type is E_INVALIDARG.
; The count is not checked (vkd3d hands it to Vulkan; what Vulkan answers for 0 is not read *(unverified)*).
(defun d3-dev-create-queryheap (this pdesc riid pp)
  "ID3D12Device::CreateQueryHeap: a record of the type, the count and the node mask"
  (declare (type u64 this pdesc riid pp))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateQueryHeap on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= pdesc 0) (d3-put pp 0) +hr-e-invalidarg+)
        ((= (mem-read 32 pdesc :le) 3)
         (d3-put pp 0)
         (d3-refuse +d3-i-qso+ "d3d12: ID3D12Device::CreateQueryHeap refused (E_NOTIMPL): SO statistics need transform feedback (not served here)" +hr-e-notimpl+))
        ((> (mem-read 32 pdesc :le) 2) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let* ((rec (d3-alloc +d3-qh-rec+))
                  (o 0))
             (declare (type u64 rec o))
             (if (= rec 0)
                 (progn (d3-put pp 0) +hr-e-outofmemory+)
                 (progn
                   (mem-write 32 rec (mem-read 32 pdesc :le) :le)
                   (mem-write 32 (+ rec 4) (mem-read 32 (+ pdesc 4) :le) :le)
                   (mem-write 32 (+ rec 8) (mem-read 32 (+ pdesc 8) :le) :le)
                   (setq o (d3-new +d3-k-queryheap+ rec 0))
                   (if (= o 0)
                       (progn (d3-put pp 0) +hr-e-outofmemory+)
                       (d3-qi o riid pp))))))))

; [WINESRC] libs/vkd3d/libs/vkd3d/command.c, d3d12_command_signature_create: a draw, an indexed draw or a dispatch is the last
; argument (E_INVALIDARG); the arguments are copied. The root signature is not read (vkd3d does not read it either).
(defun d3-dev-create-cmdsig (this pdesc prs riid pp)
  "ID3D12Device::CreateCommandSignature: a record of the stride, the arguments and the node mask"
  (declare (type u64 this pdesc prs riid pp) (ignore prs))
  (cond ((/= (d3-kind-of this) +d3-k-device+)
         (d3-put pp 0)
         (d3-refuse +d3-i-badobj+ "d3d12: ID3D12Device::CreateCommandSignature on an object that is no device (refused)" +hr-e-invalidarg+))
        ((= pdesc 0) (d3-put pp 0) +hr-e-invalidarg+)
        (t (let* ((n (mem-read 32 (+ pdesc 4) :le))
                  (args (mem-read 64 (+ pdesc 8) :le))
                  (bad 0)
                  (rec (d3-alloc +d3-cs-rec+)))
             (declare (type u32 n bad) (type u64 args rec))
             (dotimes (i n)
               (let ((ty (mem-read 32 (+ args (* +d3-cs-arg+ i)) :le)))
                 (declare (type u32 ty))
                 (when (and (/= bad 1) (< i (- n 1)) (<= ty 2))
                   (setq bad 1))))
             (cond ((or (= rec 0) (and (> n 0) (= args 0))) (d3-put pp 0) +hr-e-outofmemory+)
                   ((= bad 1) (d3-put pp 0) +hr-e-invalidarg+)
                   (t (let ((arr (d3-rs-mem (* +d3-cs-arg+ (wrap 64 n)))))
                        (declare (type u64 arr))
                        (if (= arr 0)
                            (progn (d3-put pp 0) +hr-e-outofmemory+)
                            (progn
                              (dotimes (i n)
                                (dotimes (k 4)
                                  (mem-write 32 (+ arr (* +d3-cs-arg+ i) (* 4 k))
                                             (mem-read 32 (+ args (* +d3-cs-arg+ i) (* 4 k)) :le) :le)))
                              (mem-write 32 rec (mem-read 32 pdesc :le) :le)
                              (mem-write 32 (+ rec 4) n :le)
                              (mem-write 32 (+ rec 8) (mem-read 32 (+ pdesc 16) :le) :le)
                              (mem-write 64 (+ rec 16) arr :le)
                              (let ((o (d3-new +d3-k-cmdsig+ rec 0)))
                                (declare (type u64 o))
                                (if (= o 0)
                                    (progn (d3-put pp 0) +hr-e-outofmemory+)
                                    (d3-qi o riid pp))))))))))))
