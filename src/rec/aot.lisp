;;;; aot.lisp - the C bitcode ahead of time: every block of an image translated by the cbcx86 pair into an ELF object.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Liz's C1 to C5 on #214. An image xcc wrote with --native (CBCEXE04, flag
;;;; bit 0: the native memory mode, XSPE_CBC_NATIVE) is read into this
;;;; program's flat memory; its blocks are translated by the JIT's own
;;;; translator with *rec-aot* 1, which hands each one to rec-aot-commit
;;;; instead of the code region; elfout.lisp writes the object. A block starts
;;;; at every place control may reach: the entry, each function the symbol
;;;; table names, each direct branch's and call's target, the word after a
;;;; call (its return), and each address constant of the code (li) or word of
;;;; the data that falls on a code word (function pointers, switch tables).
;;;; The object holds:
;;;;
;;;;   cbc_aot_text   the blocks (.text), each a function (cpu, membase)
;;;;   cbc_aot_table  a 32-bit word per code word: its block's offset in .text
;;;;                  + 1, 0 where no block starts (Liz's C5 (a): dense)
;;;;   cbc_aot_image  the image's words, which the runtime puts at their base
;;;;   cbc_aot_desc   the image's base, entry, words, code words, zeroed bytes,
;;;;                  TLS block size, its initial values' address and size
;;;;
;;;; and calls kit_rec_step (the interpreter's step at pc, for what has no
;;;; plan) and each host function an hcall names, by the SysV convention from
;;;; its signature (rec-aot-hcall). The runtime that runs the blocks is
;;;; another file's (tools/cbcaot).

(in-package :rec)

;;; where things sit in this program's flat memory
(defconstant +aot-stage+ #x1000)        ; the image's path, then its header
(defconstant +aot-names+ #x100000)      ; names this program writes for elf-symbol
(defconstant +aot-syms+ #x1000000)      ; the image's symbol table (the file's trailer), up to the words
(defconstant +aot-load+ #x10000000)     ; the image's words, up to .text
(defconstant +aot-text+ #x40000000)     ; the object's .text, .data and string table (elfout)
(defconstant +aot-data+ #x50000000)
(defconstant +aot-strtab+ #x60000000)
(defconstant +aot-mark+ #x70000000)     ; a byte per code word: 1 where a block starts
(defconstant +aot-out+ #x80000000)      ; the object
(defconstant +aot-magic+ #x3430455845434243) ; "CBCEXE04"
(defconstant +aot-head+ 112)

(declaim (type u64 *aot-base* *aot-words* *aot-ncode* *aot-entry* *aot-hosts* *aot-nhosts* *aot-bss*
               *aot-tls-size* *aot-tls-init* *aot-tls-init-size* *aot-nsyms* *aot-table-off*)
         (type u32 *aot-step-sym* *aot-blocks*) (type u8 *aot-bad*))
(defparameter *aot-base* 0)
(defparameter *aot-words* 0)
(defparameter *aot-ncode* 0)
(defparameter *aot-entry* 0)
(defparameter *aot-hosts* 0)
(defparameter *aot-nhosts* 0)
(defparameter *aot-bss* 0)
(defparameter *aot-tls-size* 0)
(defparameter *aot-tls-init* 0)
(defparameter *aot-tls-init-size* 0)
(defparameter *aot-nsyms* 0)
(defparameter *aot-table-off* 0 "cbc_aot_table's place in .data")
(defparameter *aot-step-sym* 0 "kit_rec_step's symbol")
(declaim (type u32 *aot-table-sym* *aot-text-sym*))
(defparameter *aot-table-sym* 0 "cbc_aot_table's symbol")
(defparameter *aot-text-sym* 0 "cbc_aot_text's symbol")
(defparameter *aot-blocks* 0)
(defparameter *aot-bad* 0 "1 once something was refused (said then): no object is written")

(defun aot-word (a)
  "the 64-bit little-endian word at A of this program's flat memory"
  (declare (type u64 a))
  (let ((w 0))
    (declare (type u64 w))
    (dotimes (i 8) (setq w (logior w (ash (mem-read 8 (+ a i)) (* 8 i)))))
    w))

(defun aot-put-word (a w)
  (declare (type u64 a w))
  (dotimes (i 8) (mem-write 8 (+ a i) (ldb (byte 8 (* 8 i)) w)))
  nil)

(defun aot-image-at (addr)
  "where the image's address ADDR sits in this program's flat memory"
  (declare (type u64 addr))
  (+ +aot-load+ (- addr *aot-base*)))

(defun aot-code-p (addr)
  (declare (type u64 addr))
  (and (>= addr *aot-base*) (< addr (+ *aot-base* (* 8 *aot-ncode*))) (= (logand (- addr *aot-base*) 7) 0)))

;; the instruction word the translator reads: the image's, from where it was loaded (cbcx86.lisp's reads
;; the guest's memory, which in the native memory mode is this program's own at the raw address)
(defun rec-fetch (addr)
  (declare (type u64 addr))
  (if (and (>= addr *aot-base*) (< addr (+ *aot-base* (* 8 *aot-words*))))
      (aot-word (aot-image-at addr))
      0))

(defun aot-refuse-start ()
  (setq *aot-bad* 1)
  (host-write-string "cbcaot: "))

(defun aot-strlen (a)
  (declare (type u64 a))
  (let ((n 0))
    (declare (type u32 n))
    (loop (when (or (= (mem-read 8 (+ a n)) 0) (>= n 4096)) (return n)) (setq n (+ n 1)))))

;; (aot-symbol "name" ...): the name's bytes at +aot-names+, then elfout's symbol of them -> its index
(defmacro aot-symbol (name section value size kind global)
  `(progn ,@(loop for c across name for i from 0 collect `(mem-write 8 (+ +aot-names+ ,i) ,(char-code c)))
          (elfout:elf-symbol +aot-names+ ,(length name) ,section ,value ,size ,kind ,global)))

;; the runtime's step entry, cbcx86.lisp's rec-step as the runtime defines it: its C name takes the
;; generated code's prefix (ctil --prefix, XSPE_PREFIX), which the tool's build model gives
(defmacro aot-step-symbol ()
  `(aot-symbol ,(format nil "~A_rec_step" (build-value :prefix "kit")) elfout:+elf-undef+ 0 0 elfout:+elf-func+ 1))

;; a character's code, as a constant
(defmacro aot-ch (c) (char-code c))

;;; ---- the image ---------------------------------------------------------------------------------

(defun aot-load (arg)
  "the image named by command-line argument ARG into the flat memory -> 1, or 0 after saying why"
  (declare (type u32 arg))
  (let ((n (lib::host-arg arg +aot-stage+ 4000)))
    (when (<= n 0)
      (aot-refuse-start) (host-write-string "usage: cbcaot IMAGE > OBJECT, IMAGE made by xcc --native --exe")
      (host-newline)
      (return-from aot-load 0))
    (let ((h (lib::host-file-open +aot-stage+ (wrap 32 n))))
      (when (< h 0)
        (aot-refuse-start) (host-write-string "the image does not open") (host-newline)
        (return-from aot-load 0))
      (let ((size (lib::host-file-size h)))
        (when (or (< size +aot-head+) (/= (lib::host-file-read h 0 +aot-stage+ +aot-head+) +aot-head+))
          (aot-refuse-start) (host-write-string "the image is shorter than its header of fourteen words")
          (host-newline) (lib::host-file-close h)
          (return-from aot-load 0))
        (let ((magic (aot-word +aot-stage+)) (flags (aot-word (+ +aot-stage+ 32))))
          (setq *aot-base* (aot-word (+ +aot-stage+ 8)) *aot-entry* (aot-word (+ +aot-stage+ 16))
                *aot-words* (aot-word (+ +aot-stage+ 24)) *aot-tls-size* (aot-word (+ +aot-stage+ 40))
                *aot-tls-init* (aot-word (+ +aot-stage+ 48)) *aot-tls-init-size* (aot-word (+ +aot-stage+ 56))
                *aot-bss* (aot-word (+ +aot-stage+ 64)) *aot-hosts* (aot-word (+ +aot-stage+ 72))
                *aot-nhosts* (aot-word (+ +aot-stage+ 80)) *aot-ncode* (aot-word (+ +aot-stage+ 88))
                *aot-nsyms* (aot-word (+ +aot-stage+ 104)))
          (cond ((/= magic +aot-magic+)
                 (aot-refuse-start) (host-write-string "the image starts with ") (host-write-hex magic 16)
                 (host-write-string ", not xcc --exe's magic CBCEXE04") (host-newline))
                ((/= (logand flags 1) 1)
                 (aot-refuse-start)
                 (host-write-string "the image is in the bitcode's own memory (flags 0): an object takes one made with xcc --native")
                 (host-newline))
                ((or (< size (+ +aot-head+ (* 8 *aot-words*))) (> *aot-ncode* *aot-words*)
                     (> (* 8 *aot-words*) (- +aot-text+ +aot-load+))
                     (> (- size (+ +aot-head+ (* 8 *aot-words*))) (- +aot-load+ +aot-syms+))
                     (< *aot-base* #x10000) (>= (+ *aot-base* (* 8 *aot-words*) *aot-bss*) #x80000000))
                 (aot-refuse-start) (host-write-string "the image's words (") (host-write-udec *aot-words*)
                 (host-write-string ", ") (host-write-udec *aot-ncode*)
                 (host-write-string " of code) and its symbols do not fit its file of ") (host-write-udec size)
                 (host-write-string " bytes, this tool's room or the addresses from 2^16 to 2^31 from its base ")
                 (host-write-hex *aot-base* 8) (host-newline))
                ((/= (lib::host-file-read h +aot-head+ +aot-load+ (wrap 32 (* 8 *aot-words*))) (* 8 *aot-words*))
                 (aot-refuse-start) (host-write-string "the image's words do not read") (host-newline))
                (t
                 (let ((rest (- size (+ +aot-head+ (* 8 *aot-words*)))))
                   (when (> rest 0)
                     (lib::host-file-read h (+ +aot-head+ (* 8 *aot-words*)) +aot-syms+ (wrap 32 rest))))))
          (lib::host-file-close h)
          (if (= *aot-bad* 0) 1 0))))))

;;; ---- where blocks start ----------------------------------------------------------------------------

(defun aot-mark (addr)
  (declare (type u64 addr))
  (when (aot-code-p addr)
    (mem-write 8 (+ +aot-mark+ (floor (- addr *aot-base*) 8)) 1))
  nil)

(defun aot-sym-next (at)
  "the symbol table's entry after the one at AT: its value, flags, name length, signature length, then the
   name and the signature, each to a multiple of 8 (tools/xcc/main.c)"
  (declare (type u64 at))
  (+ at 32 (* 8 (ceiling (aot-word (+ at 16)) 8)) (* 8 (ceiling (aot-word (+ at 24)) 8))))

(defun aot-mark-all ()
  "every code word a block starts at (the comment at the top)"
  (dotimes (i *aot-ncode*) (mem-write 8 (+ +aot-mark+ i) 0))
  (aot-mark *aot-entry*)
  (let ((at +aot-syms+))
    (declare (type u64 at))
    (dotimes (k *aot-nsyms*)
      (when (= (logand (aot-word (+ at 8)) 1) 1) (aot-mark (aot-word at)))
      (setq at (aot-sym-next at))))
  (dotimes (i *aot-words*)
    (let* ((pc (+ *aot-base* (* 8 i))) (w (aot-word (+ +aot-load+ (* 8 i)))) (op (ldb (byte 8 56) w))
           (imm (wrap 64 (sext 32 (ldb (byte 32 0) w)))))
      (declare (type u64 pc w imm) (type u8 op))
      (if (< i *aot-ncode*)
          (cond ((and (>= op #x30) (<= op #x33))  ; br bnz bz call
                 (aot-mark (wrap 64 (+ pc imm)))
                 (when (= op #x33) (aot-mark (+ pc 8))))
                ((= op #x34) (aot-mark (+ pc 8)))  ; callr: its return
                ((= op #x37) (aot-mark (+ pc 8)))  ; hcall ends its block
                ((= op #x1A) (aot-mark imm))       ; li of an address in the code
                ((and (= op #x36) (= *aot-entry* 0))
                 ;; the host's resolute answers sys in the bitcode's own memory, a host program's flat one
                 (aot-refuse-start) (host-write-string "the image has no entry and calls the bitcode's sys at ")
                 (host-write-hex pc 8)
                 (host-write-string ": an image the host enters calls the host's functions instead") (host-newline)))
          (aot-mark w))))
  nil)

;;; ---- the blocks --------------------------------------------------------------------------------

(defun aot-table-set (addr at)
  (declare (type u64 addr) (type u32 at))
  (let ((p (+ +aot-data+ *aot-table-off* (* 4 (floor (- addr *aot-base*) 8)))))
    (dotimes (i 4) (mem-write 8 (+ p i) (ldb (byte 8 (* 8 i)) (+ at 1))))))

;; the block just written (*rec-code*, *rec-pos* bytes, ENTRY its entry) for KEY, its address: its bytes
;; at the end of .text, its noted entries the object's relocations, its place in cbc_aot_table
(defun rec-aot-commit (key n entry mask)
  (declare (type u64 key mask) (type u32 n entry) (ignore mask))
  (when (> *rec-aot-nrel* 256)
    (aot-refuse-start) (host-write-string "the block at ") (host-write-hex key 8)
    (host-write-string " calls more than 256 runtime entries") (host-newline)
    (return-from rec-aot-commit 0))
  (loop while (/= (logand elfout:*elf-ntext* 15) 0) do (elfout:elf-text-byte #xCC))
  (let ((at elfout:*elf-ntext*))
    (declare (type u32 at))
    (dotimes (i *rec-pos*) (elfout:elf-text-byte (aref *rec-code* i)))
    ;; each a rel32: a call of the step (kind 0) or a host function (2, its symbol noted), a relocation;
    ;; a jump to another block (3, its pc noted), patched once every block has its place (aot-link-all);
    ;; the address of cbc_aot_table or cbc_aot_text (4, its symbol noted), a PC32 relocation;
    ;; a call effect's entry (1) has no name in the object
    (dotimes (k *rec-aot-nrel*)
      (let ((kind (aref *rec-aot-rel-kind* k)))
        (cond ((= kind 1)
               (aot-refuse-start) (host-write-string "the block at ") (host-write-hex key 8)
               (host-write-string " calls a call effect's entry, which the object has no name for")
               (host-newline))
              ((= kind 3)
               (aot-fix (+ at (aref *rec-aot-rel-pos* k)) (aref *rec-aot-rel-addr* k)))
              ((= kind 4)
               (elfout:elf-reloc elfout:+elf-text+ (+ at (aref *rec-aot-rel-pos* k)) (wrap 32 (aref *rec-aot-rel-addr* k))
                                 elfout:+r-x86-64-pc32+ (ldb (byte 64 0) -4)))
              (t
               (elfout:elf-reloc elfout:+elf-text+ (+ at (aref *rec-aot-rel-pos* k))
                                 (if (= kind 0) *aot-step-sym* (wrap 32 (aref *rec-aot-rel-addr* k)))
                                 elfout:+r-x86-64-plt32+ (ldb (byte 64 0) -4))))))
    (aot-table-set key (+ at entry))
    ;; the word after it starts a block too: a conditional branch's fallthrough, a block cut at its length,
    ;; the return of an hcall (aot-run goes on to it, a later address)
    (aot-mark (+ key (* 8 n)))
    (setq *aot-blocks* (+ *aot-blocks* 1))
    1))

;;; ---- hcall: a host function by the SysV convention --------------------------------------------------

(declaim (type (simple-array u32 (65536)) *aot-host-sym*))
(defparameter *aot-host-sym* (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
  "each host table entry's symbol, 0 before its first call")

(defun aot-host-symbol (k)
  "the symbol of host function K (its name from the image's table)"
  (declare (type u32 k))
  (when (= (aref *aot-host-sym* k) 0)
    (let* ((e (aot-image-at (+ *aot-hosts* (* 24 k)))) (name (aot-image-at (aot-word e))))
      (setf (aref *aot-host-sym* k)
            (elfout:elf-symbol name (aot-strlen name) elfout:+elf-undef+ 0 0 elfout:+elf-func+ 1))))
  (aref *aot-host-sym* k))

(defun aot-int-reg (k)
  "SysV's integer argument K: rdi rsi rdx rcx r8 r9"
  (declare (type u8 k))
  (case k (0 7) (1 6) (2 2) (3 1) (4 8) (t 9)))

(defun aot-extend-rax (r)
  "rax's low bits extended to 64 by the result class R (tools/xcc/README.md, Calls of the host)"
  (declare (type u8 r))
  (cond ((= r (aot-ch #\b)) (rec-x86 (rec-form movsx.r64.r/m8) 0 0 0 0))
        ((= r (aot-ch #\B)) (rec-x86 (rec-form movzx.r32.r/m8) 0 0 0 0))
        ((= r (aot-ch #\h)) (rec-x86 (rec-form movsx.r64.r/m16) 0 0 0 0))
        ((= r (aot-ch #\H)) (rec-x86 (rec-form movzx.r32.r/m16) 0 0 0 0))
        ((= r (aot-ch #\w)) (rec-x86 (rec-form movsxd.r64.r/m32) 0 0 0 0))
        ((= r (aot-ch #\W)) (rec-x86 (rec-form mov.r32.r/m32) 0 0 0 0)))
  nil)

;;; ---- blocks that go on to each other ------------------------------------------------------------
;;; A block's end goes straight on to the block its next pc names where that pc is known here: the word
;;; after it, or a branch's target and fallthrough, against the pc the branch stored (rax); else (a jump or
;;; a call through a register: a return) the block cbc_aot_table names at that pc, looked up inline. The jump is
;;; the JIT's link (emit.lisp, rec-emit-link): the next block's entry takes the state and memory where a
;;; call passes them, this block's frame undone first, so a run of blocks keeps one frame. A pc where no
;;; block starts (out of the code: a thunk's halt) returns to the runtime's loop.

(defconstant +aot-max-fixes+ (ash 1 21))
(declaim (type u32 *aot-nfix*)
         (type (simple-array u32 (2097152)) *aot-fix-at*) (type (simple-array u64 (2097152)) *aot-fix-pc*))
(defparameter *aot-nfix* 0)
(defparameter *aot-fix-at* (make-array 2097152 :element-type '(unsigned-byte 32) :initial-element 0)
  "each jump's rel32, its place in .text")
(defparameter *aot-fix-pc* (make-array 2097152 :element-type '(unsigned-byte 64) :initial-element 0)
  "the pc of the block it goes to")

(defun aot-fix (at pc)
  "the rel32 at AT of .text goes to the block at PC (aot-link-all)"
  (declare (type u32 at) (type u64 pc))
  (if (>= *aot-nfix* +aot-max-fixes+)
      (progn (when (= *aot-nfix* +aot-max-fixes+)
               (aot-refuse-start) (host-write-string "more than ") (host-write-udec +aot-max-fixes+)
               (host-write-string " jumps between blocks") (host-newline))
             (setq *aot-nfix* (+ +aot-max-fixes+ 1)))
      (setf (aref *aot-fix-at* *aot-nfix*) at
            (aref *aot-fix-pc* *aot-nfix*) pc
            *aot-nfix* (+ *aot-nfix* 1)))
  nil)

(defun aot-link (pc)
  "the jump to the block at PC: its entry takes the state in rdi and the memory in rsi, this frame undone"
  (declare (type u64 pc))
  (rec-mov 7 (rec-reg :context))
  (rec-mov 6 (rec-reg :membase))
  (rec-emit-pops)
  (rec-x86 (rec-form jmp.rel32) 0 0 0 0)
  (rec-aot-note pc 3)
  nil)

(defun aot-link-if (pc)
  "the jump to the block at PC when the stored next pc (rax) is PC"
  (declare (type u64 pc))
  (rec-x86 (rec-form cmp.r/m64.imm32) 0 0 0 pc)
  (rec-x86 (rec-form jne.rel8) 0 0 0 0)
  (let ((skip *rec-pos*))
    (declare (type u32 skip))
    (aot-link pc)
    (setf (aref *rec-code* (- skip 1)) (- *rec-pos* skip)))
  nil)

(defun aot-link-indirect ()
  "the jump to the block cbc_aot_table names at the stored next pc (rax), when one starts there: rcx the
   word's index, ecx its entry (its offset in .text + 1), rdx the block; past the code or 0: on to what
   follows (the return)"
  (rec-x86 (rec-form mov.r64.r/m64) 1 0 0 0)
  (rec-x86 (rec-form sub.r/m64.imm32) 0 1 0 *aot-base*)
  (rec-x86 (rec-form cmp.r/m64.imm32) 0 1 0 (* 8 *aot-ncode*))
  (rec-x86 (rec-form jae.rel32) 0 0 0 0)
  (let ((past *rec-pos*) (none 0))
    (declare (type u32 past none))
    (rec-x86 (rec-form shr.r/m64.imm8) 0 1 0 3)
    (rec-emit-m (rec-form lea.r64.m) 2 16 (rec-no-index) 1 0 0 0)
    (rec-aot-note *aot-table-sym* 4)
    (rec-emit-m (rec-form mov.r32.r/m32) 1 2 1 4 0 0 0)
    (rec-x86 (rec-form test.r/m32.r32) 1 1 0 0)
    (rec-x86 (rec-form je.rel32) 0 0 0 0)
    (setq none *rec-pos*)
    (rec-emit-m (rec-form lea.r64.m) 2 16 (rec-no-index) 1 0 0 0)
    (rec-aot-note *aot-text-sym* 4)
    (rec-emit-m (rec-form lea.r64.m) 2 2 1 1 -1 0 0)
    (rec-mov 7 (rec-reg :context))
    (rec-mov 6 (rec-reg :membase))
    (rec-emit-pops)
    (rec-x86 (rec-form jmp.r/m64) 0 2 0 0)
    (rec-patch-rel32 past)
    (rec-patch-rel32 none))
  nil)

(defun rec-aot-end (pc n)
  (declare (type u64 pc) (type u32 n))
  (if (= *rec-npc-set* 0)
      (if (aot-code-p pc)
          (aot-link pc)
          (progn (rec-x86 (rec-form mov.r32.imm32) 0 0 0 n) (rec-emit-epilogue)))
      (let* ((w *rec-insn-word*) (at *rec-insn-pc*) (op (ldb (byte 8 56) w))
             (target (wrap 64 (+ at (sext 32 (ldb (byte 32 0) w))))))
        (declare (type u64 w at target) (type u8 op))
        ;; br bnz bz call: the target; bnz bz: the fallthrough too
        (when (and (>= op #x30) (<= op #x33) (aot-code-p target))
          (aot-link-if target))
        (when (and (or (= op #x31) (= op #x32)) (aot-code-p (+ at 8)))
          (aot-link-if (+ at 8)))
        (when (or (= op #x34) (= op #x35))
          (aot-link-indirect))
        (rec-x86 (rec-form mov.r32.imm32) 0 0 0 n)
        (rec-emit-epilogue)))
  nil)

(defun aot-link-all ()
  "each jump between blocks to its block's entry, once every block has its place in .text"
  (dotimes (k (min *aot-nfix* +aot-max-fixes+))
    (let* ((at (aref *aot-fix-at* k)) (pc (aref *aot-fix-pc* k))
           (p (+ +aot-data+ *aot-table-off* (* 4 (floor (- pc *aot-base*) 8))))
           (e (logior (mem-read 8 p) (ash (mem-read 8 (+ p 1)) 8) (ash (mem-read 8 (+ p 2)) 16)
                      (ash (mem-read 8 (+ p 3)) 24))))
      (declare (type u32 at e) (type u64 pc p))
      (if (= e 0)
          (progn (aot-refuse-start) (host-write-string "a jump at .text+") (host-write-hex at 8)
                 (host-write-string " to pc ") (host-write-hex pc 8)
                 (host-write-string ", where no block starts") (host-newline))
          (let ((rel (wrap 32 (- (- e 1) (+ at 4)))))
            (declare (type u32 rel))
            (dotimes (i 4) (mem-write 8 (+ +aot-text+ at i) (ldb (byte 8 (* 8 i)) rel)))))))
  nil)

;;; ---- the instructions the object writes itself ----------------------------------------------------
;;; hcall, and the atomics: their plans are the one-thread values (src/isa/cbc/atomic.lisp), and the
;;; threads of a host program share an image, so each is a locked instruction here

(defun rec-aot-own-p (insn)
  (declare (type u64 insn))
  (let ((op (ldb (byte 8 56) insn)))
    (or (= op #x37) (and (>= op #x24) (<= op #x2A)))))

(defun rec-aot-own (pc i insn)
  (declare (type u64 pc insn) (type u32 i))
  (if (= (ldb (byte 8 56) insn) #x37)
      (rec-aot-hcall pc i insn)
      (rec-aot-atomic insn)))

(defun aot-atomic-m (form reg)
  "FORM with REG and the memory operand [membase + rdx]"
  (declare (type u32 form) (type u8 reg))
  (rec-emit-m form reg (rec-reg :membase) 2 1 0 0 0)
  nil)

;; cas, amoadd, amoand, amoor, amoxor, amoxchg (W bits, wc 0 to 3 for 8 to 64) and fence, seq_cst: the
;; address in rdx, then lock cmpxchg (rax the value rd expects, rcx rb), lock xadd, xchg (locked by
;; itself), a lock cmpxchg loop for AND, OR and XOR (rsi rb), or mfence; rd the old W bits, zero-extended.
;; The state is exact around it (the flush, the aliases loaded again)
(defun rec-aot-atomic (insn)
  (declare (type u64 insn))
  (let ((op (ldb (byte 8 56) insn)) (wc (ldb (byte 4 52) insn))
        (rd (ldb (byte 8 32) insn)) (ra (ldb (byte 8 16) insn)) (rb (ldb (byte 8 0) insn)))
    (declare (type u8 op wc rd ra rb))
    (rec-flush-dirty)
    (if (= op #x2A)
        (rec-x86 (rec-form mfence) 0 0 0 0)
        (progn
          (rec-load-gpr 2 ra)
          (cond ((= op #x24)
                 (rec-load-gpr 0 rd) (rec-load-gpr 1 rb)
                 (rec-x86 (rec-form lock) 0 0 0 0)
                 (aot-atomic-m (case wc (0 (rec-form cmpxchg.r/m8.r8)) (1 (rec-form cmpxchg.r/m16.r16))
                                 (2 (rec-form cmpxchg.r/m32.r32)) (t (rec-form cmpxchg.r/m64.r64))) 1))
                ((= op #x25)
                 (rec-load-gpr 0 rb)
                 (rec-x86 (rec-form lock) 0 0 0 0)
                 (aot-atomic-m (case wc (0 (rec-form xadd.r/m8.r8)) (1 (rec-form xadd.r/m16.r16))
                                 (2 (rec-form xadd.r/m32.r32)) (t (rec-form xadd.r/m64.r64))) 0))
                ((= op #x29)
                 (rec-load-gpr 0 rb)
                 (aot-atomic-m (case wc (0 (rec-form xchg.r/m8.r8)) (1 (rec-form xchg.r/m16.r16))
                                 (2 (rec-form xchg.r/m32.r32)) (t (rec-form xchg.r/m64.r64))) 0))
                (t
                 (rec-load-gpr 6 rb)
                 (aot-atomic-m (case wc (0 (rec-form movzx.r32.r/m8)) (1 (rec-form movzx.r32.r/m16))
                                 (2 (rec-form mov.r32.r/m32)) (t (rec-form mov.r64.r/m64))) 0)
                 (let ((again *rec-pos*))
                   (declare (type u32 again))
                   (rec-x86 (rec-form mov.r64.r/m64) 1 0 0 0)
                   (rec-x86 (case op (#x26 (rec-form and.r/m64.r64)) (#x27 (rec-form or.r/m64.r64))
                              (t (rec-form xor.r/m64.r64)))
                            6 1 0 0)
                   (rec-x86 (rec-form lock) 0 0 0 0)
                   (aot-atomic-m (case wc (0 (rec-form cmpxchg.r/m8.r8)) (1 (rec-form cmpxchg.r/m16.r16))
                                   (2 (rec-form cmpxchg.r/m32.r32)) (t (rec-form cmpxchg.r/m64.r64))) 1)
                   (rec-x86 (rec-form jne.rel8) 0 0 0 0)
                   (setf (aref *rec-code* (- *rec-pos* 1)) (ldb (byte 8 0) (- again *rec-pos*))))))
          (case wc
            (0 (rec-x86 (rec-form movzx.r32.r/m8) 0 0 0 0))
            (1 (rec-x86 (rec-form movzx.r32.r/m16) 0 0 0 0))
            (2 (rec-x86 (rec-form mov.r32.r/m32) 0 0 0 0)))
          (rec-store-gpr rd 0)))
    (rec-load-hot)
    nil))

;; hcall K at PC: the arguments from r0 to r7 of the state (exact after the flush; the host registers that
;; hold aliases are not read, as an argument register may be one) into the SysV registers the signature
;; says, the call (a PLT32 relocation to the name), the result into r0, extended by its class. Context
;; (r10) is no argument register; membase (r9) is pushed with it, which keeps rsp aligned. hcall ends its
;; block: the translator ends it after this, at the next word
(defun rec-aot-hcall (pc i insn)
  (declare (type u64 pc insn) (type u32 i) (ignore i))
  (let ((k (ldb (byte 32 0) insn)))
    (when (>= k *aot-nhosts*)
      (aot-refuse-start) (host-write-string "hcall ") (host-write-udec k) (host-write-string " at ")
      (host-write-hex pc 8) (host-write-string ": the host table has ") (host-write-udec *aot-nhosts*)
      (host-write-string " entries") (host-newline)
      (return-from rec-aot-hcall nil))
    (let* ((e (aot-image-at (+ *aot-hosts* (* 24 k)))) (sig (aot-image-at (aot-word (+ e 8))))
           (nsig (aot-strlen sig)) (ni 0) (nf 0) (a 2))
      (declare (type u8 ni nf) (type u32 a))
      (when (= (mem-read 8 sig) (aot-ch #\*))
        (aot-refuse-start) (host-write-string "hcall ") (host-write-udec k) (host-write-string " at ")
        (host-write-hex pc 8) (host-write-string ": entry ") (host-write-udec k)
        (host-write-string " of the host table is an object") (host-newline)
        (return-from rec-aot-hcall nil))
      (rec-flush-dirty)
      (rec-x86 (rec-form push.r64) 0 (rec-reg :membase) 0 0)
      (rec-x86 (rec-form push.r64) 0 (rec-reg :context) 0 0)
      (loop
        (when (>= a nsig) (return))
        (let ((c (mem-read 8 (+ sig a))) (g (- a 2)))
          (declare (type u8 c) (type u16 g))
          (cond ((= c (aot-ch #\i))
                 (rec-load-gpr (aot-int-reg ni) g) (setq ni (+ ni 1)))
                ((= c (aot-ch #\d))
                 (rec-x86-ctx (rec-form movq.xmm.xmm/m64) nf (rec-gpr-off g)) (setq nf (+ nf 1)))
                ((= c (aot-ch #\f))
                 (rec-x86-ctx (rec-form movd.xmm.r/m32) nf (rec-gpr-off g)) (setq nf (+ nf 1)))))
        (setq a (+ a 1)))
      (rec-x86 (rec-form call.rel32) 0 0 0 0)
      (rec-aot-note (aot-host-symbol k) 2)
      (rec-x86 (rec-form pop.r64) 0 (rec-reg :context) 0 0)
      (rec-x86 (rec-form pop.r64) 0 (rec-reg :membase) 0 0)
      (let ((r (mem-read 8 sig)))
        (declare (type u8 r))
        (cond ((= r (aot-ch #\i)) (rec-store-gpr 0 0))
              ((= r (aot-ch #\d)) (rec-x86-ctx (rec-form movq.xmm/m64.xmm) 0 (rec-gpr-off 0)))
              ((= r (aot-ch #\f))
               (rec-x86 (rec-form movd.r/m32.xmm) 0 0 0 0)   ; movd eax, xmm0: the high half cleared
               (rec-store-gpr 0 0))
              ((= r (aot-ch #\v)) nil)
              (t (aot-extend-rax r) (rec-store-gpr 0 0))))
      (rec-load-hot)
      nil)))

;;; ---- the host's objects and the thunks -------------------------------------------------------------

(defun aot-host-objects (image)
  "each host object's word in the image's copy in .data (IMAGE its place there): an absolute relocation to
   its name, which the link fills with the object's address (tools/xcc/README.md, Calls of the host)"
  (declare (type u32 image))
  (dotimes (k *aot-nhosts*)
    (let* ((e (aot-image-at (+ *aot-hosts* (* 24 k)))) (name (aot-image-at (aot-word e)))
           (sig (aot-image-at (aot-word (+ e 8)))))
      (when (= (mem-read 8 sig) (aot-ch #\*))
        (elfout:elf-reloc elfout:+elf-data+ (+ image (- (+ *aot-hosts* (* 24 k) 16) *aot-base*))
                          (elfout:elf-symbol name (aot-strlen name) elfout:+elf-undef+ 0 0 elfout:+elf-object+ 1)
                          elfout:+r-x86-64-64+ 0))))
  nil)

(defmacro aot-text (&rest bs)
  `(progn ,@(mapcar (lambda (b) `(elfout:elf-text-byte ,b)) bs) nil))

;; A thunk, for each function of an image without an entry that the symbol table gives a signature: the
;; SysV registers saved below rsp (rdi to r9, then xmm0 to xmm7), then cbc_aot_call (runtime.c) with the
;; function's descriptor (its address, then its signature, in .data) and their address, which runs it on
;; the thread's state; r0 back in rax and in xmm0. 106 bytes:
;;   sub rsp, 120; mov [rsp+8k], rdi .. r9; movsd [rsp+48+8k], xmm0 .. xmm7; lea rdi, [rip+desc];
;;   mov rsi, rsp; call cbc_aot_call; movq xmm0, rax; add rsp, 120; ret
(defun aot-thunk (at name nlen sig nsig data call)
  "the thunk of the function at AT (its name at NAME, NLEN bytes, its signature at SIG, NSIG bytes), DATA
   and CALL the symbols of .data and cbc_aot_call; a function whose arguments SysV passes on the stack has
   none, which is said"
  (declare (type u64 at name sig) (type u32 nlen nsig data call))
  (let ((ni 0))
    (declare (type u32 ni))
    (dotimes (j nsig) (when (= (mem-read 8 (+ sig j)) (aot-ch #\i)) (setq ni (+ ni 1))))
    ;; the result's class counts if it is i: one fewer argument
    (when (= (mem-read 8 sig) (aot-ch #\i)) (setq ni (- ni 1)))
    (when (> ni 6)
      (host-write-string "cbcaot: no thunk for ")
      (dotimes (j nlen) (run:host-write-char (mem-read 8 (+ name j))))
      (host-write-string ": its ") (host-write-udec ni)
      (host-write-string " integer arguments pass the sixth on the stack") (host-newline)
      (return-from aot-thunk nil)))
  (loop while (/= (logand elfout:*elf-ndata* 7) 0) do (elfout:elf-data-byte 0))
  (let ((desc elfout:*elf-ndata*))
    (declare (type u32 desc))
    (aot-data-word at)
    (dotimes (j nsig) (elfout:elf-data-byte (mem-read 8 (+ sig j))))
    (elfout:elf-data-byte 0)
    (loop while (/= (logand elfout:*elf-ntext* 15) 0) do (elfout:elf-text-byte #xCC))
    (let ((stub elfout:*elf-ntext*))
      (declare (type u32 stub))
      (aot-text #x48 #x83 #xEC #x78
                #x48 #x89 #x3C #x24  #x48 #x89 #x74 #x24 #x08  #x48 #x89 #x54 #x24 #x10
                #x48 #x89 #x4C #x24 #x18  #x4C #x89 #x44 #x24 #x20  #x4C #x89 #x4C #x24 #x28
                #xF2 #x0F #x11 #x44 #x24 #x30  #xF2 #x0F #x11 #x4C #x24 #x38  #xF2 #x0F #x11 #x54 #x24 #x40
                #xF2 #x0F #x11 #x5C #x24 #x48  #xF2 #x0F #x11 #x64 #x24 #x50  #xF2 #x0F #x11 #x6C #x24 #x58
                #xF2 #x0F #x11 #x74 #x24 #x60  #xF2 #x0F #x11 #x7C #x24 #x68
                #x48 #x8D #x3D 0 0 0 0
                #x48 #x89 #xE6
                #xE8 0 0 0 0
                #x66 #x48 #x0F #x6E #xC0
                #x48 #x83 #xC4 #x78
                #xC3)
      (elfout:elf-reloc elfout:+elf-text+ (+ stub 84) data elfout:+r-x86-64-pc32+ (ldb (byte 64 0) (- desc 4)))
      (elfout:elf-reloc elfout:+elf-text+ (+ stub 92) call elfout:+r-x86-64-plt32+ (ldb (byte 64 0) -4))
      (elfout:elf-symbol name nlen elfout:+elf-text+ stub 106 elfout:+elf-func+ 1)))
  nil)

(defun aot-thunks ()
  "a thunk for each function the symbol table gives a signature"
  (let ((data (aot-symbol "cbc_aot_data" elfout:+elf-data+ 0 0 elfout:+elf-object+ 0))
        (call (aot-symbol "cbc_aot_call" elfout:+elf-undef+ 0 0 elfout:+elf-func+ 1))
        (at +aot-syms+))
    (declare (type u32 data call) (type u64 at))
    (dotimes (k *aot-nsyms*)
      (let ((nlen (wrap 32 (aot-word (+ at 16)))) (nsig (wrap 32 (aot-word (+ at 24)))))
        (declare (type u32 nlen nsig))
        (when (and (= (logand (aot-word (+ at 8)) 1) 1) (> nsig 0))
          (aot-thunk (aot-word at) (+ at 32) nlen (+ at 32 (* 8 (ceiling nlen 8))) nsig data call)))
      (setq at (aot-sym-next at))))
  nil)

;;; ---- the object --------------------------------------------------------------------------------

(defun aot-data-word (w)
  "the 64-bit little-endian word W at the end of .data"
  (declare (type u64 w))
  (dotimes (i 8) (elfout:elf-data-byte (ldb (byte 8 (* 8 i)) w))))

(defun aot-run (arg)
  "the object of the image named by command-line argument ARG to stdout -> the process's status"
  (declare (type u32 arg))
  (when (= (aot-load arg) 0)
    (return-from aot-run 2))
  (elfout:elf-reset +aot-text+ +aot-data+ +aot-strtab+)
  (setq *aot-step-sym* (aot-step-symbol))
  ;; .data: the table, the image's words, the descriptor
  (setq *aot-table-off* 0)
  (dotimes (i (* 4 *aot-ncode*)) (elfout:elf-data-byte 0))
  (let ((image elfout:*elf-ndata*))
    (dotimes (i (* 8 *aot-words*)) (elfout:elf-data-byte (mem-read 8 (+ +aot-load+ i))))
    (loop while (/= (logand elfout:*elf-ndata* 7) 0) do (elfout:elf-data-byte 0))
    (let ((desc elfout:*elf-ndata*))
      (aot-data-word *aot-base*) (aot-data-word *aot-entry*) (aot-data-word *aot-words*)
      (aot-data-word *aot-ncode*) (aot-data-word *aot-bss*) (aot-data-word *aot-tls-size*)
      (aot-data-word *aot-tls-init*) (aot-data-word *aot-tls-init-size*)
      (setq *aot-table-sym* (aot-symbol "cbc_aot_table" elfout:+elf-data+ 0 (* 4 *aot-ncode*) elfout:+elf-object+ 1))
      (aot-symbol "cbc_aot_image" elfout:+elf-data+ image (* 8 *aot-words*) elfout:+elf-object+ 1)
      (aot-symbol "cbc_aot_desc" elfout:+elf-data+ desc 64 elfout:+elf-object+ 1)
      (setq *aot-text-sym* (aot-symbol "cbc_aot_text" elfout:+elf-text+ 0 0 elfout:+elf-func+ 1))
      (aot-host-objects image)))
  (aot-mark-all)
  (setq *rec-aot* 1 *rec-chain* 0)
  (dotimes (i *aot-ncode*)
    (when (= (mem-read 8 (+ +aot-mark+ i)) 1)
      (rec-translate (+ *aot-base* (* 8 i)))))
  (setq *rec-aot* 0)
  (aot-link-all)
  (when (= *aot-entry* 0)
    (aot-thunks))
  (if (= *aot-bad* 1)
      2
      (let ((size (elfout:elf-write +aot-out+)))
        (if (= size 0)
            2
            (progn (lib::host-write-bytes +aot-out+ size) 0)))))
