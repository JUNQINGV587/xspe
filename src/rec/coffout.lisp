;;;; coffout.lisp - a PE/COFF relocatable object (.obj) for x86-64 or AArch64, written from elfout's tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Another object format writer beside elfout.lisp (and elfexe.lisp), reading
;;;; the exact same section, symbol, string and relocation tables populated via
;;;; elf-reset / elf-text-byte / elf-data-byte / elf-bss / elf-symbol / elf-reloc:
;;;;
;;;;   (coff-write ea room)   write a PE/COFF relocatable object at guest address
;;;;                          EA in ROOM bytes -> its size, or 0 on overflow/refusal
;;;;
;;;; Supports IMAGE_FILE_MACHINE_AMD64 (0x8664) and IMAGE_FILE_MACHINE_ARM64
;;;; (0xAA64), including LNK_NRELOC_OVFL when a section exceeds 65534 relocations
;;;; and in-place REL addend encoding (COFF uses REL, not RELA).

(in-package :elfout)

(defconstant +coff-machine-amd64+ #x8664)
(defconstant +coff-machine-arm64+ #xAA64)

;; IMAGE_REL_AMD64_*
(defconstant +coff-rel-amd64-addr64+ 1)
(defconstant +coff-rel-amd64-rel32+ 4)

;; IMAGE_REL_ARM64_*
(defconstant +coff-rel-arm64-addr64+ 1)
(defconstant +coff-rel-arm64-branch26+ 3)
(defconstant +coff-rel-arm64-pagebase-rel21+ 4)
(defconstant +coff-rel-arm64-pageoffset-12a+ 6)

;; Section flags (IMAGE_SCN_*)
(defconstant +coff-scn-cnt-code+ #x00000020)
(defconstant +coff-scn-cnt-init+ #x00000040)
(defconstant +coff-scn-cnt-uninit+ #x00000080)
(defconstant +coff-scn-lnk-nreloc-ovfl+ #x01000000)
(defconstant +coff-scn-mem-exec+ #x20000000)
(defconstant +coff-scn-mem-read+ #x40000000)
(defconstant +coff-scn-mem-write+ #x80000000)

(defun coff-get (n ea)
  "the N-byte little-endian value at guest address EA"
  (declare (type u32 n) (type u64 ea))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (i n) (setq v (logior v (ash (mem-read 8 (+ ea i)) (* 8 i)))))
    v))

(defun coff-sym-len (k)
  "length in bytes of symbol K's name in *elf-strtab*"
  (declare (type u32 k))
  (let ((base (+ *elf-strtab* (aref *elf-sym-name* k))) (n 0))
    (declare (type u64 base) (type u32 n))
    (loop (when (or (= (mem-read 8 (+ base n)) 0) (>= n 4096)) (return n))
          (setq n (+ n 1)))))

(defun coff-align-flag (align)
  "IMAGE_SCN_ALIGN_*BYTES flag for power-of-two alignment ALIGN (clamped to 8192)"
  (declare (type u32 align))
  (let ((a (min (max align 1) 8192)) (k 1))
    (declare (type u32 a k))
    (loop while (> a 1) do (setq a (ash a -1) k (+ k 1)))
    (ash k 20)))

(defun coff-machine ()
  "PE/COFF machine code matching *elf-machine*, or 0 if unsupported"
  (cond ((= *elf-machine* +em-x86-64+) +coff-machine-amd64+)
        ((= *elf-machine* +em-aarch64+) +coff-machine-arm64+)
        (t 0)))

(defun coff-reloc-type (etype)
  "PE/COFF relocation type matching ELF relocation ETYPE, or #xFFFF if unsupported"
  (declare (type u16 etype))
  (cond ((= *elf-machine* +em-x86-64+)
         (cond ((= etype +r-x86-64-64+) +coff-rel-amd64-addr64+)
               ((or (= etype +r-x86-64-pc32+) (= etype +r-x86-64-plt32+)) +coff-rel-amd64-rel32+)
               (t #xFFFF)))
        ((= *elf-machine* +em-aarch64+)
         (cond ((= etype +r-aarch64-abs64+) +coff-rel-arm64-addr64+)
               ((or (= etype +r-aarch64-call26+) (= etype +r-aarch64-jump26+)) +coff-rel-arm64-branch26+)
               ((= etype +r-aarch64-adr-prel-pg-hi21+) +coff-rel-arm64-pagebase-rel21+)
               ((= etype +r-aarch64-add-abs-lo12-nc+) +coff-rel-arm64-pageoffset-12a+)
               (t #xFFFF)))
        (t #xFFFF)))

(defun coff-patch-addend (dst etype addend)
  "encode ELF explicit ADDEND in-place at guest address DST for COFF REL relocation"
  (declare (type u64 dst addend) (type u16 etype))
  (cond ((or (= etype +r-x86-64-64+) (= etype +r-aarch64-abs64+))
         (when (/= addend 0)
           (elf-put 8 dst (wrap 64 (+ (coff-get 8 dst) addend)))))
        ((or (= etype +r-x86-64-pc32+) (= etype +r-x86-64-plt32+))
         ;; ELF PC32/PLT32 addend includes -4 for the 4-byte displacement; COFF REL32 subtracts 4 implicitly
         (let ((adj (wrap 32 (+ addend 4))))
           (declare (type u32 adj))
           (when (/= adj 0)
             (elf-put 4 dst (wrap 32 (+ (coff-get 4 dst) adj))))))
        ((= etype +r-aarch64-adr-prel-pg-hi21+)
         (when (/= addend 0)
           (let ((w (coff-get 4 dst)))
             (declare (type u64 w))
             (elf-put 4 dst (logior (logand w #x9F00001F)
                                    (ash (ldb (byte 2 0) addend) 29)
                                    (ash (ldb (byte 19 2) addend) 5))))))
        ((= etype +r-aarch64-add-abs-lo12-nc+)
         (when (/= addend 0)
           (let ((w (coff-get 4 dst)))
             (declare (type u64 w))
             (elf-put 4 dst (logior (logand w #xFFC003FF)
                                    (ash (ldb (byte 12 0) addend) 10)))))))
  nil)

(defun coff-shdr (ea c0 c1 c2 c3 c4 raw-size raw-off rel-off nrel flags)
  "write one 40-byte IMAGE_SECTION_HEADER at EA"
  (declare (type u64 ea raw-size raw-off rel-off) (type u8 c0 c1 c2 c3 c4) (type u32 nrel flags))
  (mem-write 8 ea c0) (mem-write 8 (+ ea 1) c1) (mem-write 8 (+ ea 2) c2)
  (mem-write 8 (+ ea 3) c3) (mem-write 8 (+ ea 4) c4)
  (elf-put 4 (+ ea 16) raw-size)
  (elf-put 4 (+ ea 20) raw-off)
  (elf-put 4 (+ ea 24) rel-off)
  (elf-put 2 (+ ea 32) (if (>= nrel #xFFFF) #xFFFF nrel))
  (elf-put 4 (+ ea 36) (if (>= nrel #xFFFF) (logior flags +coff-scn-lnk-nreloc-ovfl+) flags))
  nil)

(defun coff-write (ea room)
  "write the PE/COFF relocatable object at guest address EA in ROOM bytes -> size in bytes, 0 on error"
  (declare (type u64 ea room))
  (let ((mach (coff-machine)))
    (declare (type u16 mach))
    (when (= mach 0)
      (host-write-string "coffout: unsupported machine ")
      (host-write-udec *elf-machine*) (host-newline)
      (return-from coff-write 0))
    (when (= *elf-failed* 1)
      (elf-full ".text's bytes" *elf-ntext* *elf-text-room*)
      (elf-full ".data's bytes" *elf-ndata* *elf-data-room*)
      (elf-full "the string table's bytes" *elf-nstrtab* *elf-strtab-room*)
      (elf-full "the symbols" *elf-nsyms* +elf-max-syms+)
      (elf-full "the relocations" *elf-nrel* +elf-max-relocs+)
      (return-from coff-write 0))
    (let ((nreltext 0) (nreldata 0) (str-size 4) (bad-rel 0))
      (declare (type u64 nreltext nreldata str-size) (type u8 bad-rel))
      (dotimes (k *elf-nrel*)
        (when (= (coff-reloc-type (aref *elf-rel-type* k)) #xFFFF) (setq bad-rel 1))
        (if (= (aref *elf-rel-sec* k) +elf-text+)
            (setq nreltext (+ nreltext 1))
            (setq nreldata (+ nreldata 1))))
      (when (= bad-rel 1)
        (host-write-string "coffout: unsupported relocation type for PE/COFF") (host-newline)
        (return-from coff-write 0))
      (loop for k from 1 below *elf-nsyms*
            do (let ((len (coff-sym-len k)))
                 (declare (type u32 len))
                 (when (> len 8) (setq str-size (+ str-size len 1)))))
      (let* ((ntext *elf-ntext*) (ndata *elf-ndata*) (nsyms (if (> *elf-nsyms* 0) (- *elf-nsyms* 1) 0))
             (rt-slots (if (>= nreltext #xFFFF) (+ nreltext 1) nreltext))
             (rd-slots (if (>= nreldata #xFFFF) (+ nreldata 1) nreldata))
             (off-text 144)                                           ; 20 header + 3*40 shdrs, 16-aligned
             (off-data (elf-align (+ off-text ntext) 8))
             (off-rt (elf-align (+ off-data ndata) 4))
             (off-rd (+ off-rt (* 10 rt-slots)))
             (off-sym (elf-align (+ off-rd (* 10 rd-slots)) 4))
             (off-str (+ off-sym (* 18 nsyms)))
             (total (+ off-str str-size)))
        (declare (type u64 ntext ndata nsyms rt-slots rd-slots off-text off-data off-rt off-rd off-sym off-str total))
        (when (> total room)
          (elf-full "the COFF object's bytes" total room)
          (return-from coff-write 0))
        (dotimes (i total) (mem-write 8 (+ ea i) 0))
        ;; IMAGE_FILE_HEADER (20 bytes)
        (elf-put 2 ea mach)
        (elf-put 2 (+ ea 2) 3)
        (elf-put 4 (+ ea 8) off-sym)
        (elf-put 4 (+ ea 12) nsyms)
        ;; 3 section headers: .text, .data, .bss
        (coff-shdr (+ ea 20) 46 116 101 120 116 ntext (if (> ntext 0) off-text 0)
                   (if (> nreltext 0) off-rt 0) (wrap 32 nreltext)
                   (logior +coff-scn-cnt-code+ +coff-scn-mem-exec+ +coff-scn-mem-read+ (coff-align-flag 16)))
        (coff-shdr (+ ea 60) 46 100 97 116 97 ndata (if (> ndata 0) off-data 0)
                   (if (> nreldata 0) off-rd 0) (wrap 32 nreldata)
                   (logior +coff-scn-cnt-init+ +coff-scn-mem-read+ +coff-scn-mem-write+ (coff-align-flag 8)))
        (coff-shdr (+ ea 100) 46 98 115 115 0 *elf-nbss* 0 0 0
                   (logior +coff-scn-cnt-uninit+ +coff-scn-mem-read+ +coff-scn-mem-write+
                           (coff-align-flag *elf-bss-align*)))
        ;; Raw section bytes
        (dotimes (i ntext) (mem-write 8 (+ ea off-text i) (mem-read 8 (+ *elf-text* i))))
        (dotimes (i ndata) (mem-write 8 (+ ea off-data i) (mem-read 8 (+ *elf-data* i))))
        ;; Relocations + in-place addends
        (let ((t-at off-rt) (d-at off-rd))
          (declare (type u64 t-at d-at))
          (when (>= nreltext #xFFFF)
            (elf-put 4 (+ ea t-at) (+ nreltext 1))
            (setq t-at (+ t-at 10)))
          (when (>= nreldata #xFFFF)
            (elf-put 4 (+ ea d-at) (+ nreldata 1))
            (setq d-at (+ d-at 10)))
          (dotimes (k *elf-nrel*)
            (let* ((sec (aref *elf-rel-sec* k))
                   (off (aref *elf-rel-offset* k))
                   (sym (aref *elf-rel-sym* k))
                   (etype (aref *elf-rel-type* k))
                   (ctype (coff-reloc-type etype))
                   (addend (aref *elf-rel-addend* k))
                   (sec-off (if (= sec +elf-text+) off-text off-data))
                   (at (if (= sec +elf-text+) t-at d-at)))
              (declare (type u8 sec) (type u64 off addend sec-off at) (type u32 sym) (type u16 etype ctype))
              (coff-patch-addend (+ ea sec-off off) etype addend)
              (elf-put 4 (+ ea at) off)
              (elf-put 4 (+ ea at 4) (if (> sym 0) (- sym 1) 0))
              (elf-put 2 (+ ea at 8) ctype)
              (if (= sec +elf-text+) (setq t-at (+ t-at 10)) (setq d-at (+ d-at 10))))))
        ;; Symbol table + string table
        (elf-put 4 (+ ea off-str) str-size)
        (let ((str-pos 4))
          (declare (type u64 str-pos))
          (loop for k from 1 below *elf-nsyms*
                do (let* ((at (+ ea off-sym (* 18 (- k 1))))
                          (src (+ *elf-strtab* (aref *elf-sym-name* k)))
                          (len (coff-sym-len k))
                          (info (aref *elf-sym-info* k))
                          (sec (aref *elf-sym-sec* k)))
                     (declare (type u64 at src) (type u32 len) (type u8 info sec))
                     (if (<= len 8)
                         (dotimes (j len) (mem-write 8 (+ at j) (mem-read 8 (+ src j))))
                         (progn
                           (elf-put 4 (+ at 4) str-pos)
                           (dotimes (j len) (mem-write 8 (+ ea off-str str-pos j) (mem-read 8 (+ src j))))
                           (mem-write 8 (+ ea off-str str-pos len) 0)
                           (setq str-pos (+ str-pos len 1))))
                     (elf-put 4 (+ at 8) (aref *elf-sym-value* k))
                     (elf-put 2 (+ at 12) sec)
                     (elf-put 2 (+ at 14) (if (= (logand info #xF) +elf-func+) #x20 0))
                     (mem-write 8 (+ at 16) (if (logbitp 4 info) 2 3)))))
        total))))
