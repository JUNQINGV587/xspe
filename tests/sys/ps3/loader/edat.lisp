;; NPDRM data files made here with the format's keys and opened as LV2 opens them (ARG the u64 2,
;; EDATA, or #x18000000010, SDATA): the plain bytes come back read whole, across a block's end and
;; after a seek; a klicensee that does not fit, a file without the NPD header (read as it is); libfs's
;; cellFsSdataOpen, which asks for SDATA itself
(in-package :sys.ps3.loader)

(defconstant w #x58000000)             ; work: the file is built here
(defconstant g #x59000000)             ; the guest's buffers

(defun octs (hex) (let ((l (hex-octets hex))) (make-array 16 :element-type '(unsigned-byte 8) :initial-contents l)))
(defparameter *klic* (octs "00112233445566778899AABBCCDDEEFF"))
(defparameter *other* (octs "FFEEDDCCBBAA99887766554433221100"))
(defparameter *k* (make-array 20 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *h* (make-array 20 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *sdat-made* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))

(defun plain-byte (i) (mod (+ (* i 7) 3) 251))

(defun make-edat (at key version license flags bs plain)
  "an NPDRM data file at AT (its header, then each block, encrypted with KEY) -> its size"
  (let* ((total (ceiling plain bs)) (inline (logtest flags #x20)) (twice (logtest flags #x10))
         (enc (logtest flags 8)) (meta (if inline 0 (* 16 total))) (p (+ at #x100 meta)))
    (sys.ps3.lv2::guest-fill at #x100 0)
    (mem-write 32 at #x4E504400) (mem-write 32 (+ at 4) version) (mem-write 32 (+ at 8) license)
    (poke-string (+ at #x10) "UP0000-TEST00000_00-0000000000000001")
    (dotimes (i 16) (mem-write 8 (+ at #x40 i) (+ #x40 i)) (mem-write 8 (+ at #x60 i) (+ #x90 i)))
    (mem-write 32 (+ at #x80) flags) (mem-write 32 (+ at #x84) bs) (mem-write 64 (+ at #x88) plain)
    (dotimes (b total)
      (let* ((len (if (and (= b (- total 1)) (/= (mod plain bs) 0)) (mod plain bs) bs))
             (padded (* 16 (ceiling len 16))) (wk (+ g #x100)) (hk (+ g #x110))
             (data (if inline (+ p #x20) p)))
        ;; keys: the block key encrypted with KEY, again for the hash key; with flag 8 both decrypted
        (dotimes (j 12) (mem-write 8 (+ wk j) (if (> version 1) (+ #x90 j) 0)))
        (dotimes (j 4) (mem-write 8 (+ wk 12 j) (ldb (byte 8 (* 8 (- 3 j))) b)))
        (aes-set-key-table key 0 128) (aes-ecb-encrypt wk 16)
        (dotimes (j 16) (mem-write 8 (+ hk j) (mem-read 8 (+ wk j))))
        (when twice (aes-ecb-encrypt hk 16))
        (when enc
          (aes-set-key-table (if (= version 4) *edat-key-1* *edat-key-0*) 0 128)
          (aes-ecb-decrypt wk 16) (aes-ecb-decrypt hk 16))
        (sys.ps3.lv2::guest-fill data padded 0)
        (dotimes (j len) (mem-write 8 (+ data j) (plain-byte (+ (* b bs) j))))
        (aes-set-key wk 128)
        (if (> version 1) (aes-set-iv (+ at #x40)) (aes-set-iv-zero))
        (aes-cbc-encrypt data padded)
        (dotimes (j 20) (setf (aref *k* j) (if (< j 16) (mem-read 8 (+ hk j)) 0)))
        (cond ((not twice) (aes-cmac *k* data padded *h*))
              ((not inline) (hmac-sha1 *k* 16 data padded *h*))
              (t (hmac-sha1 *k* 20 data padded *h*)))
        (if inline
            (progn (dotimes (j 16) (mem-write 8 (+ p 16 j) (+ #xA0 j)))
                   (dotimes (j 16) (mem-write 8 (+ p j) (logxor (aref *h* j) (+ #xA0 j))))
                   (dotimes (j 4) (mem-write 8 (+ p 16 j) (aref *h* (+ 16 j))))
                   ;; the bytes 16..19 are both a hash byte and the xor mask of bytes 0..3
                   (dotimes (j 4) (mem-write 8 (+ p j) (logxor (aref *h* j) (aref *h* (+ 16 j)))))
                   (setq p (+ p #x20 bs)))
            (progn (dotimes (j 16) (mem-write 8 (+ at #x100 (* 16 b) j) (aref *h* j)))
                   (setq p (+ p bs))))))
    (- (if inline p (+ at #x100 meta (* total bs))) at)))

(defun poke-cstring (ea s) (mem-write 8 (+ ea (poke-string ea s)) 0) ea)  ; check.lisp's writes no NUL
(defun put-file (path at n) (setf (gethash path sys.ps3.lv2::*ref-fs-files*) (peek-vector at n)))
(defun lv2 (cpu number &rest args)
  (loop for a in args for r from 3 do (setf (aref (isa.ppc:ppu-gpr cpu) r) (ldb (byte 64 0) a)))
  (setf (aref (isa.ppc:ppu-gpr cpu) 11) number)
  (lv2-syscall cpu)
  (ldb (byte 32 0) (aref (isa.ppc:ppu-gpr cpu) 3)))
(defun give-klic (cpu key)
  (dotimes (i 16) (mem-write 8 (+ g #x200 i) (aref key i)))
  (poke-cstring (+ g #x220) "/dev_hdd0/x.edat")
  (loop for a in (list (+ g #x200) (+ g #x220)) for r from 3 do (setf (aref (isa.ppc:ppu-gpr cpu) r) a))
  (hle-call cpu (hle-module "sceNp") (sys.ps3.lv2::compute-nid "sceNpDrmIsAvailable"))
  (ldb (byte 32 0) (aref (isa.ppc:ppu-gpr cpu) 3)))
(defun open-data (cpu path kind)
  "-> (result fd)"
  (poke-cstring (+ g #x300) path)
  (mem-write 64 (+ g #x340) (if (eq kind :sdata) #x18000000010 2))
  (let ((r (lv2 cpu 801 (+ g #x300) 0 (+ g #x348) 0 (+ g #x340) 8)))
    (list r (mem-read 32 (+ g #x348)))))
(defun sdata-open (cpu path flags)
  "cellFsSdataOpen of PATH with FLAGS and no option of the caller's -> (result fd)"
  (poke-cstring (+ g #x300) path)
  (loop for a in (list (+ g #x300) flags (+ g #x348) 0 0) for r from 3
        do (setf (aref (isa.ppc:ppu-gpr cpu) r) a))
  (hle-call cpu (hle-module "sys_fs") (sys.ps3.lv2::compute-nid "cellFsSdataOpen"))
  (list (ldb (byte 32 0) (aref (isa.ppc:ppu-gpr cpu) 3)) (mem-read 32 (+ g #x348))))
(defun read-back (cpu fd n)
  "N bytes read at the position -> (result bytes-read mismatches-against-the-plain-pattern-from-pos)"
  (lv2 cpu 818 fd 0 1 (+ g #x350))
  (let* ((pos (mem-read 64 (+ g #x350))) (r (lv2 cpu 802 fd (+ g #x1000) n (+ g #x358)))
         (got (mem-read 64 (+ g #x358))))
    (list r got (loop for i below got count (/= (mem-read 8 (+ g #x1000 i)) (plain-byte (+ pos i)))))))

(sys.ps3.lv2::hle-reset)
(let ((cpu (isa.ppc:make-ppu)))
  (setf (isa.ppc:ppu-lr cpu) #x10000)
  ;; licence 3, flags #x3C (metadata before each block, hash key encrypted twice, keys encrypted)
  (put-file "/dev_hdd0/a.edat" w (make-edat w *klic* 3 3 #x3C #x40 #x50))
  (check "sceNpDrmIsAvailable keeps the klicensee" (give-klic cpu *klic*) 0)
  (let* ((o (open-data cpu "/dev_hdd0/a.edat" :edata)) (fd (second o)))
    (check "licence 3, flags 3C: opened" (first o) 0)
    (check "read whole: 80 plain bytes" (read-back cpu fd 200) '(0 80 0))
    (lv2 cpu 818 fd 60 0 (+ g #x350))
    (check "8 bytes across the block's end" (read-back cpu fd 8) '(0 8 0))
    (lv2 cpu 809 fd (+ g #x400))
    (check "fstat: the plain size" (mem-read 64 (+ g #x400 (guest-offset sys.ps3.lv2::cell-fs-stat size))) 80)
    (check "close" (lv2 cpu 804 fd) 0))
  ;; version 2, no flags: the hashes first, AES-CMAC
  (put-file "/dev_hdd0/b.edat" w (make-edat w *klic* 2 3 0 #x20 #x30))
  (let* ((o (open-data cpu "/dev_hdd0/b.edat" :edata)) (fd (second o)))
    (check "flags 0, hashes first: opened" (first o) 0)
    (check "read whole: 48 plain bytes" (read-back cpu fd 100) '(0 48 0)))
  ;; SDATA: the key from the header's dev hash
  (dotimes (i 16) (setf (aref *sdat-made* i) (logxor (+ #x90 i) (aref *sdat-key* i))))
  (put-file "/dev_hdd0/c.sdat" w (make-edat w *sdat-made* 3 3 (logior #x01000000 #x3C) #x40 #x41))
  (let* ((o (open-data cpu "/dev_hdd0/c.sdat" :sdata)) (fd (second o)))
    (check "SDATA: opened" (first o) 0)
    (check "read whole: 65 plain bytes" (read-back cpu fd 100) '(0 65 0)))
  (let* ((o (sdata-open cpu "/dev_hdd0/c.sdat" 0)) (fd (second o)))
    (check "cellFsSdataOpen: opened" (first o) 0)
    (check "cellFsSdataOpen: read whole, 65 plain bytes" (read-back cpu fd 100) '(0 65 0)))
  (check "cellFsSdataOpen for writing: CELL_EINVAL" (first (sdata-open cpu "/dev_hdd0/c.sdat" 1))
         sys.ps3.lv2::cell_einval)
  ;; a file without the NPD header, opened as EDATA: read as it is
  (dotimes (i 32) (mem-write 8 (+ w i) (plain-byte i)))
  (put-file "/dev_hdd0/d.dat" w 32)
  (let* ((o (open-data cpu "/dev_hdd0/d.dat" :edata)) (fd (second o)))
    (check "no NPD header: opened" (first o) 0)
    (check "read as it is" (read-back cpu fd 32) '(0 32 0)))
  ;; a klicensee that does not fit: the hash of block 0 differs, the open fails, said
  (sys.ps3.lv2::hle-reset)
  (put-file "/dev_hdd0/a.edat" w (make-edat w *klic* 3 3 #x3C #x40 #x50))
  (give-klic cpu *other*)
  (check "a klicensee that does not fit" (first (open-data cpu "/dev_hdd0/a.edat" :edata)) sys.ps3.lv2::cell_efsspecific))
