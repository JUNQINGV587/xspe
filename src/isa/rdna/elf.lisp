;;;; elf.lisp - a kernel's dwords as a code object ROCm's HSA runtime loads.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (rdna-code-object dwords :processor "gfx1031" :vgprs 6 :sgprs 13)   ; -> the file's bytes, a list
;;;;
;;;; The loader takes a shared object (ET_DYN) for amdgcn-amd-amdhsa, as
;;;; LLVM's linker makes of an assembled kernel; this writes that file from
;;;; the kernel's dwords alone, so no assembler or linker stands between
;;;; the encoder (encode.lisp) and the device. What it holds, after LLVM's
;;;; AMDGPU back-end's documentation, "Code Object V3 and above" [LLVMAMDGPU]:
;;;;
;;;;   the ELF header   EI_OSABI ELFOSABI_AMDGPU_HSA (64), EI_ABIVERSION 4 (code object V6, the one LLVM 23
;;;;                    writes by default), e_machine EM_AMDGPU (224), e_flags the processor's
;;;;                    EF_AMDGPU_MACH (*RDNA-ELF-MACH*)
;;;;   .note            one note, owner "AMDGPU", type NT_AMDGPU_METADATA (32): a MessagePack map with
;;;;                    amdhsa.version (1 2) and amdhsa.kernels, one kernel with its name, its descriptor's
;;;;                    symbol, its kernel argument segment and each argument in it, its SGPR and VGPR counts,
;;;;                    its wavefront size
;;;;   .dynsym, .hash, .dynstr   two symbols: NAME (the code, STT_FUNC, protected) and NAME.kd (the
;;;;                    descriptor, STT_OBJECT); the runtime finds a kernel by the second
;;;;   .rodata          the kernel descriptor, 64 bytes ("Kernel Descriptor", Tables 1-4 there): the
;;;;                    argument segment's size, the offset from the descriptor to the code,
;;;;                    COMPUTE_PGM_RSRC1 (the VGPRs in granules of 8 for wave32; float mode, DX10 clamp
;;;;                    and IEEE as LLVM sets them; WGP mode, memory ordered, forward progress, as it
;;;;                    sets for gfx10), COMPUTE_PGM_RSRC2 (two user SGPRs: the argument segment's
;;;;                    pointer; the workgroup's X in the next), the code properties (that pointer, wave32)
;;;;   .text            the dwords, at a 256-byte boundary
;;;;   .dynamic         DT_SYMTAB, DT_SYMENT, DT_STRTAB, DT_STRSZ, DT_HASH
;;;;   .symtab, .strtab the two symbols again, in no segment: ROCr 7.2.4's loader finds a kernel in the
;;;;                    static table (a file with .dynsym alone loads and then has "no symbol with the
;;;;                    given name")
;;;;
;;;; in three PT_LOAD segments (read; read and execute; read and write, the
;;;; dynamic section's) whose addresses are their file offsets plus a page
;;;; each, as the linker lays them, with PT_PHDR, PT_DYNAMIC and PT_NOTE.
;;;; The harness ABI is the one kernel shape of tests/isel/hsarun.c: wave32,
;;;; the arguments ARGS global buffers' pointers (8 bytes each) behind
;;;; s[0:1], the workgroup's X in s2. A value a field cannot hold is an
;;;; error naming it. tests/isa/rdna/elf.lisp (rdna_elf) reads a file back;
;;;; rdna_hsa, rdna_sem_gpu and isel_sm53rdna_gpu load them on the device.

(in-package :isa.rdna)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rdna-elf-mach*
    '(("gfx1030" . #x36) ("gfx1031" . #x37) ("gfx1032" . #x38) ("gfx1033" . #x39)
      ("gfx1034" . #x3E) ("gfx1035" . #x3D) ("gfx1036" . #x45))
    "EF_AMDGPU_MACH of the RDNA 2 processors (LLVM's BinaryFormat/ELF.h; its assembler writes the same for
     each), by the name the HSA agent gives. RDNA 1's (gfx1010-gfx1013) are left out: LLVM sets the XNACK
     feature flag with theirs, and no such device has loaded a file of ours")

  (defun rdna-elf-le (value bytes)
    "VALUE as BYTES little-endian bytes"
    (unless (and (integerp value) (<= 0 value) (< value (ash 1 (* 8 bytes))))
      (error "RDNA code object: ~A does not fit ~D bytes" value bytes))
    (loop for i below bytes collect (ldb (byte 8 (* 8 i)) value)))

  (defun rdna-elf-pad (bytes align)
    "BYTES with zeros up to a multiple of ALIGN"
    (append bytes (make-list (mod (- (length bytes)) align) :initial-element 0)))

  (defun rdna-elf-chars (s) (loop for c across s collect (char-code c)))

  (defun rdna-msgpack (x)
    "X as MessagePack bytes: a non-negative integer below 2^32, a string below 256 bytes, (:map (key .
     value) ...) and (:array item ...) below 16 entries"
    (cond ((integerp x)
           (cond ((<= 0 x 127) (list x))
                 ((<= 128 x #xFF) (cons #xCC (rdna-elf-le x 1)))
                 ((<= #x100 x #xFFFF) (cons #xCD (reverse (rdna-elf-le x 2))))
                 ((<= #x10000 x #xFFFFFFFF) (cons #xCE (reverse (rdna-elf-le x 4))))
                 (t (error "RDNA code object: the metadata integer ~A is not in 0 .. 2^32-1" x))))
          ((stringp x)
           (cond ((< (length x) 32) (cons (+ #xA0 (length x)) (rdna-elf-chars x)))
                 ((< (length x) 256) (list* #xD9 (length x) (rdna-elf-chars x)))
                 (t (error "RDNA code object: the metadata string ~S is ~D bytes, past 255" x (length x)))))
          ((and (consp x) (member (car x) '(:map :array)) (< (length (cdr x)) 16))
           (cons (+ (if (eq (car x) :map) #x80 #x90) (length (cdr x)))
                 (loop for item in (cdr x)
                       append (if (eq (car x) :map)
                                  (append (rdna-msgpack (car item)) (rdna-msgpack (cdr item)))
                                  (rdna-msgpack item)))))
          (t (error "RDNA code object: no MessagePack form for the metadata ~S" x))))

  (defun rdna-elf-metadata (name args vgprs sgprs max-workgroup)
    "the NT_AMDGPU_METADATA map of one kernel (header), its keys in LLVM's order (sorted)"
    (rdna-msgpack
     `(:map ("amdhsa.kernels"
             . (:array
                (:map (".args"
                       . (:array ,@(loop for i below args
                                         collect `(:map (".address_space" . "global") (".offset" . ,(* 8 i))
                                                        (".size" . 8) (".value_kind" . "global_buffer")))))
                      (".group_segment_fixed_size" . 0)
                      (".kernarg_segment_align" . 8)
                      (".kernarg_segment_size" . ,(* 8 args))
                      (".max_flat_workgroup_size" . ,max-workgroup)
                      (".name" . ,name)
                      (".private_segment_fixed_size" . 0)
                      (".sgpr_count" . ,sgprs)
                      (".symbol" . ,(format nil "~A.kd" name))
                      (".vgpr_count" . ,vgprs)
                      (".wavefront_size" . 32))))
            ("amdhsa.version" . (:array 1 2)))))

  (defun rdna-elf-descriptor (entry-offset args vgprs)
    "the 64-byte kernel descriptor (header): ENTRY-OFFSET from it to the code"
    (append (rdna-elf-le 0 4)                ; GROUP_SEGMENT_FIXED_SIZE
            (rdna-elf-le 0 4)                ; PRIVATE_SEGMENT_FIXED_SIZE
            (rdna-elf-le (* 8 args) 4)       ; KERNARG_SIZE
            (rdna-elf-le 0 4)
            (rdna-elf-le entry-offset 8)     ; KERNEL_CODE_ENTRY_BYTE_OFFSET
            (make-list 20 :initial-element 0)
            (rdna-elf-le 0 4)                ; COMPUTE_PGM_RSRC3
            ;; COMPUTE_PGM_RSRC1: GRANULATED_WORKITEM_VGPR_COUNT [5:0] (wave32: units of 8, less one),
            ;; FLOAT_MODE [19:12] C0h, ENABLE_DX10_CLAMP [21], ENABLE_IEEE_MODE [23], WGP_MODE [29],
            ;; MEM_ORDERED [30], FWD_PROGRESS [31]
            (rdna-elf-le (logior #xE0AC0000 (1- (ceiling (max vgprs 1) 8))) 4)
            ;; COMPUTE_PGM_RSRC2: USER_SGPR_COUNT [5:1] 2 (the argument segment's pointer),
            ;; ENABLE_SGPR_WORKGROUP_ID_X [7]
            (rdna-elf-le (logior (ash 2 1) (ash 1 7)) 4)
            ;; the code properties: ENABLE_SGPR_KERNARG_SEGMENT_PTR [3], ENABLE_WAVEFRONT_SIZE32 [10]
            (rdna-elf-le (logior (ash 1 3) (ash 1 10)) 2)
            (make-list 6 :initial-element 0)))

  (defun rdna-code-object (dwords &key (processor "gfx1030") (name "xspe_main") (args 3) vgprs sgprs
                                    (max-workgroup 64))
    "the kernel DWORDS as a code object for PROCESSOR (header): NAME its symbol, ARGS its global-buffer
     arguments, VGPRS and SGPRS the registers it uses (one past the highest) -> the file's bytes"
    (let ((mach (or (cdr (assoc processor *rdna-elf-mach* :test #'string=))
                    (error "RDNA code object: no EF_AMDGPU_MACH for the processor ~S (known:~{ ~A~})" processor
                           (mapcar #'car *rdna-elf-mach*)))))
      (unless (and (integerp vgprs) (<= 1 vgprs 256)) (error "RDNA code object: ~A VGPRs, not 1 to 256" vgprs))
      (unless (and (integerp sgprs) (<= 1 sgprs 106)) (error "RDNA code object: ~A SGPRs, not 1 to 106" sgprs))
      (unless (and (integerp args) (<= 1 args 15)) (error "RDNA code object: ~A arguments, not 1 to 15" args))
      (unless dwords (error "RDNA code object: a kernel of no dwords"))
      (let* ((nphdr 6) (phoff 64)
             (desc (rdna-elf-metadata name args vgprs sgprs max-workgroup))
             (note (rdna-elf-pad (append (rdna-elf-le 7 4) (rdna-elf-le (length desc) 4) (rdna-elf-le 32 4)
                                         (rdna-elf-chars "AMDGPU") (list 0 0) desc)
                                 4))
             (dynstr (append (list 0) (rdna-elf-chars name) (list 0) (rdna-elf-chars name)
                             (rdna-elf-chars ".kd") (list 0)))
             (kd-name (+ 2 (length name)))
             (text (loop for d in dwords append (rdna-elf-le d 4)))
             ;; the read segment: the headers, then .note .dynsym .hash .dynstr .rodata
             (note-off (+ phoff (* 56 nphdr)))
             (dynsym-off (* 8 (ceiling (+ note-off (length note)) 8)))
             (hash-off (+ dynsym-off 72))
             (dynstr-off (+ hash-off 24))
             (rodata-off (* 64 (ceiling (+ dynstr-off (length dynstr)) 64)))
             (read-end (+ rodata-off 64))
             ;; each later segment a page above its file offset
             (text-off (* 256 (ceiling read-end 256))) (text-addr (+ text-off #x1000))
             (dynamic-off (* 8 (ceiling (+ text-off (length text)) 8))) (dynamic-addr (+ dynamic-off #x2000))
             (dynamic (loop for (tag value) in `((6 ,dynsym-off) (11 24) (5 ,dynstr-off) (10 ,(length dynstr))
                                                 (4 ,hash-off) (0 0))
                            append (append (rdna-elf-le tag 8) (rdna-elf-le value 8))))
             (shstrtab (append (list 0)
                               (loop for s in '(".note" ".dynsym" ".hash" ".dynstr" ".rodata" ".text" ".dynamic"
                                                ".symtab" ".strtab" ".shstrtab")
                                     append (append (rdna-elf-chars s) (list 0)))))
             ;; not loaded: the same symbols and names again, then the section names
             (symtab-off (+ dynamic-off (length dynamic)))
             (strtab-off (+ symtab-off 72))
             (shstrtab-off (+ strtab-off (length dynstr)))
             (shoff (* 8 (ceiling (+ shstrtab-off (length shstrtab)) 8)))
             (out nil))
        (labels ((put (bytes) (setq out (append out bytes)))
                 (to (offset)
                   (when (< offset (length out))
                     (error "RDNA code object: the file is at ~D, past the offset ~D of its next part" (length out)
                            offset))
                   (put (make-list (- offset (length out)) :initial-element 0)))
                 (phdr (type flags off addr filesz memsz align)
                   (put (append (rdna-elf-le type 4) (rdna-elf-le flags 4) (rdna-elf-le off 8) (rdna-elf-le addr 8)
                                (rdna-elf-le addr 8) (rdna-elf-le filesz 8) (rdna-elf-le memsz 8)
                                (rdna-elf-le align 8))))
                 (sym (name-off info other shndx value size)
                   (put (append (rdna-elf-le name-off 4) (list info other) (rdna-elf-le shndx 2)
                                (rdna-elf-le value 8) (rdna-elf-le size 8))))
                 (syms ()
                   (sym 0 0 0 0 0 0)
                   (sym 1 #x12 3 6 text-addr (length text))  ; NAME: STB_GLOBAL STT_FUNC, STV_PROTECTED, in .text
                   (sym kd-name #x11 0 5 rodata-off 64))     ; NAME.kd: STB_GLOBAL STT_OBJECT, in .rodata
                 (shdr (name-off type flags addr off size link info align entsize)
                   (put (append (rdna-elf-le name-off 4) (rdna-elf-le type 4) (rdna-elf-le flags 8)
                                (rdna-elf-le addr 8) (rdna-elf-le off 8) (rdna-elf-le size 8) (rdna-elf-le link 4)
                                (rdna-elf-le info 4) (rdna-elf-le align 8) (rdna-elf-le entsize 8)))))
          ;; e_ident: ELF64, little-endian, EV_CURRENT, ELFOSABI_AMDGPU_HSA, ABI version 4
          (put (append (list #x7F 69 76 70 2 1 1 64 4) (make-list 7 :initial-element 0)
                       (rdna-elf-le 3 2) (rdna-elf-le 224 2) (rdna-elf-le 1 4)   ; ET_DYN, EM_AMDGPU
                       (rdna-elf-le 0 8) (rdna-elf-le phoff 8) (rdna-elf-le shoff 8) (rdna-elf-le mach 4)
                       (rdna-elf-le 64 2) (rdna-elf-le 56 2) (rdna-elf-le nphdr 2) (rdna-elf-le 64 2)
                       (rdna-elf-le 11 2) (rdna-elf-le 10 2)))
          (phdr 6 4 phoff phoff (* 56 nphdr) (* 56 nphdr) 8)                       ; PT_PHDR
          (phdr 1 4 0 0 read-end read-end #x1000)                                 ; PT_LOAD R
          (phdr 1 5 text-off text-addr (length text) (length text) #x1000)        ; PT_LOAD R X
          (phdr 1 6 dynamic-off dynamic-addr (length dynamic) (length dynamic) #x1000) ; PT_LOAD R W
          (phdr 2 6 dynamic-off dynamic-addr (length dynamic) (length dynamic) 8) ; PT_DYNAMIC
          (phdr 4 4 note-off note-off (length note) (length note) 4)              ; PT_NOTE
          (to note-off) (put note)
          (to dynsym-off) (syms)
          ;; .hash: one bucket holding every symbol (2, then 1, then the end), whatever their names' hashes
          (to hash-off)
          (put (loop for w in '(1 3 2 0 0 1) append (rdna-elf-le w 4)))
          (to dynstr-off) (put dynstr)
          (to rodata-off) (put (rdna-elf-descriptor (- text-addr rodata-off) args vgprs))
          (to text-off) (put text)
          (to dynamic-off) (put dynamic)
          (to symtab-off) (syms)
          (to strtab-off) (put dynstr)
          (to shstrtab-off) (put shstrtab)
          (to shoff)
          (shdr 0 0 0 0 0 0 0 0 0 0)
          (shdr 1 7 2 note-off note-off (length note) 0 0 4 0)                        ; .note      SHT_NOTE A
          (shdr 7 11 2 dynsym-off dynsym-off 72 4 1 8 24)                             ; .dynsym    SHT_DYNSYM A
          (shdr 15 5 2 hash-off hash-off 24 2 0 4 4)                                  ; .hash      SHT_HASH A
          (shdr 21 3 2 dynstr-off dynstr-off (length dynstr) 0 0 1 0)                 ; .dynstr    SHT_STRTAB A
          (shdr 29 1 2 rodata-off rodata-off 64 0 0 64 0)                             ; .rodata    PROGBITS A
          (shdr 37 1 6 text-addr text-off (length text) 0 0 256 0)                    ; .text      PROGBITS A X
          (shdr 43 6 3 dynamic-addr dynamic-off (length dynamic) 4 0 8 16)            ; .dynamic   W A
          (shdr 52 2 0 0 symtab-off 72 9 1 8 24)                                      ; .symtab    SHT_SYMTAB
          (shdr 60 3 0 0 strtab-off (length dynstr) 0 0 1 0)                          ; .strtab
          (shdr 68 3 0 0 shstrtab-off (length shstrtab) 0 0 1 0))                     ; .shstrtab
        out))))
