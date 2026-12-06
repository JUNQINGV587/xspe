;;;; calls.lisp - the HLE BIOS's functions: the A, B and C tables.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PSXSPX] "BIOS Function Summary" names them; what each does follows
;;;; the "BIOS ... Functions" chapters and [XPS1EMU]'s hle.c. A function not
;;;; here returns 0 and is counted (*BIOS-UNKNOWN*; logged with --log 2).
;;;; Memory cards: the sector functions and _card_info work on the cards of
;;;; card.lisp (--cards), their files ("bu00:", "bu10:") through bu.lisp.
;;;; Each returns 0 (go on), 1 (blocked: WaitEvent on an event not ready,
;;;; the machine idles until an interrupt) or 2 (the program ended).

(in-package :sys.ps1.bios)

(defun unknown-call (table n)
  (declare (type u32 table n))
  (setq *bios-unknown* (+ *bios-unknown* 1))
  (when (>= *bios-log* 2)
    (say 0 "bios: no " (hex table 1) "(" (hex n 2) ") ra " (hex (reg r-ra) 8)))
  (ret 0))

(defun card-slot (port) (declare (type u32 port)) (if (logbitp 4 port) 1 0))

;;; ---- calls through the device control blocks -------------------------------------------------------
;;;
;;; B(42h) firstfile and B(43h) nextfile call the firstfile2 and nextfile of the device the name gives, through its
;;; DCB ([PSXSPX] "Device Control Blocks" +34h, +38h): a program may have put its own there (libcard's _patch_card
;;; reads 150h and takes bu's firstfile2, then calls the one it found). That call gets a file control block
;;; ("File Control Blocks": +04h the card's port, 00h or 10h, +14h the device's flags, +1Ch its DCB) and the name
;;; past "dev:"; the HLE's own functions, at trap addresses, make the full name again from them.

(declaim (type u32 *dev-last* *dev-port*))
(defparameter *dev-last* 0)              ; the DCB of the last firstfile, which nextfile goes on with
(defparameter *dev-port* 0)              ; and its card port (00h, 10h)

(defun dev-dcb (name)
  "the DCB whose short name NAME starts with, then a digit or ':' -> its kernel address, or 0"
  (declare (type u32 name))
  (dotimes (n 10)
    (let* ((d (+ k-dcb (* n #x50))) (short (rd32 d)) (i 0))
      (declare (type u32 i))
      (when (/= short 0)
        (loop while (and (/= (rd8 (+ short i)) 0) (= (logior (rd8 (+ name i)) 32) (rd8 (+ short i))) (< i 16))
              do (setq i (+ i 1)))
        (when (and (> i 0) (= (rd8 (+ short i)) 0)
                   (let ((c (rd8 (+ name i)))) (or (= c 58) (and (>= c 48) (<= c 57)))))
          (return-from dev-dcb d)))))
  0)

(defun dev-path (name)
  "NAME past its device's ':' (all of it without one)"
  (declare (type u32 name))
  (let ((i 0))
    (declare (type u32 i))
    (loop while (and (/= (rd8 (+ name i)) 0) (/= (rd8 (+ name i)) 58) (< i 32)) do (setq i (+ i 1)))
    (if (= (rd8 (+ name i)) 58) (+ name i 1) name)))

(defun dev-call (d func port a1 a2)
  "the device function FUNC of DCB D, a program's, with a file control block for card PORT, A1 and A2; its
   result is the BIOS function's"
  (declare (type u32 d func port a1 a2))
  (if (/= (fr-push fr-dev) 0)
      (progn (say 0 "bios: a call through a DCB with " (udec fr-max) " BIOS calls under way: returns 0") (ret 0))
      (progn
        (loop for o from 0 below #x2C by 4 do (wr32 (+ k-dev-fcb o) 0))
        (wr32 (+ k-dev-fcb 4) port)
        (wr32 (+ k-dev-fcb #x14) (rd32 (+ d 4)))
        (wr32 (+ k-dev-fcb #x1C) (logior d #x80000000))
        (setf (fr 4) (reg r-ra) (fr 5) (reg r-sp))
        (set-reg r-sp (- (reg r-sp) #x20))
        (set-reg r-a2 a2)
        (set-call func (logior k-dev-fcb #x80000000) a1)))
  0)

(defun dev-resume ()
  "a device function a program put in a DCB returned: its result goes to the caller of B(42h) or B(43h)"
  (let ((ra (fr 4)) (sp (fr 5)))
    (fr-pop)
    (set-reg r-sp sp) (set-pc ra))
  0)

(defun dev-first (name dirent)
  "B(42h) firstfile through NAME's DCB"
  (declare (type u32 name dirent))
  (let* ((d (dev-dcb name)) (f (if (= d 0) 0 (rd32 (+ d #x34)))))
    (setq *dev-last* d *dev-port* (if (= (bu-slot name) 1) #x10 0))
    (if (or (= f 0) (= f trap-dev-firstfile))
        (ret (f-firstfile name dirent))
        (dev-call d f *dev-port* (dev-path name) dirent)))
  0)

(defun dev-next (dirent)
  "B(43h) nextfile through the DCB of the last firstfile"
  (declare (type u32 dirent))
  (let* ((d *dev-last*) (f (if (= d 0) 0 (rd32 (+ d #x38)))))
    (if (or (= f 0) (= f trap-dev-nextfile))
        (ret (bu-nextfile dirent))
        (dev-call d f *dev-port* dirent 0)))
  0)

(defun dev-firstfile2 ()
  "the HLE's firstfile2(fcb, name past \"dev:\", direntry) in the cdrom and bu DCBs: the full name again (bu's with
   the port of the FCB), then firstfile"
  (let* ((fcb (reg r-a0)) (d (rd32 (+ fcb #x1C))) (short (rd32 d)) (path (reg r-a1)) (o 0))
    (declare (type u32 o))
    (loop while (and (/= (rd8 (+ short o)) 0) (< o 8)) do (wr8 (+ k-dev-name o) (rd8 (+ short o))) (setq o (+ o 1)))
    (when (= (rd32 (+ d 8)) #x80)
      (wr8 (+ k-dev-name o) (if (= (rd32 (+ fcb 4)) #x10) 49 48)) (wr8 (+ k-dev-name o 1) 48) (setq o (+ o 2)))
    (wr8 (+ k-dev-name o) 58) (setq o (+ o 1))
    (let ((i 0))
      (declare (type u32 i))
      (loop while (and (/= (rd8 (+ path i)) 0) (< i 40))
            do (wr8 (+ k-dev-name o) (rd8 (+ path i))) (setq o (+ o 1) i (+ i 1))))
    (wr8 (+ k-dev-name o) 0)
    (ret (f-firstfile (logior k-dev-name #x80000000) (reg r-a2))))
  0)

(defun dev-nextfile2 ()
  "the HLE's nextfile(fcb, direntry) in the cdrom and bu DCBs"
  (ret (bu-nextfile (reg r-a1)))
  0)

(defun dev-other ()
  "a DCB function the HLE does not model"
  (say 0 "bios: a device function the HLE does not model (called from " (hex (reg r-ra) 8) "): it returns -1")
  (ret #xFFFFFFFF)
  0)

(defun card-done (port)
  "a card operation on PORT (00h or 10h) ends: EvSpIOE and status 01h with a card, EvSpTIMOUT and 11h without"
  (declare (type u32 port))
  (let* ((on (= (aref *card-on* (card-slot port)) 1)) (spec (if on evspec-ioe evspec-timeout)))
    (setf (aref *card-status* (card-slot port)) (if on 1 #x11))
    (post-event evclass-swcard spec)
    (post-event evclass-hwcard spec)))

(defun card-absent () (card-done 0) (card-done #x10))

(defun card-sector (port sector buf write)
  "B(4Eh)/B(4Fh): a 128-byte frame of the card on PORT to or from BUF -> 1, the transfer started, or 0 for a
   sector past 400h ([PSXSPX] \"BIOS Memory Card Functions\": 0 only \"on invalid sector numbers\", and 400h is
   taken). How it ended is the event and the status: no card, EvSpTIMOUT and 11h (CARD-DONE); sector 400h,
   which the card answers with the end byte FFh=BadSector (\"Memory Card Read/Write Commands\"), EvSpERROR and
   21h"
  (declare (type u32 port sector buf write))
  (let ((p (card-slot port)))
    (cond ((> sector #x400) 0)
          ((= (aref *card-on* p) 0) (card-done port) 1)
          ((= sector #x400)
           (setf (aref *card-status* p) #x21)
           (post-event evclass-swcard evspec-error)
           (post-event evclass-hwcard evspec-error)
           1)
          (t
           (let ((o (+ (* p card-bytes) (* 128 sector))))
             (dotimes (i 128)
               (if (= write 1)
                   (setf (aref *card-data* (+ o i)) (rd8 (+ buf i)))
                   (wr8 (+ buf i) (aref *card-data* (+ o i)))))
             (when (= write 1) (card-save-frame p sector))
             (card-done port)
             1)))))

(defun gpu-upload (x y w h src)
  (declare (type u32 x y w h src))
  (io-write32 #x1F801810 #xA0000000)
  (io-write32 #x1F801810 (logior (ash (logand y #xFFFF) 16) (logand x #xFFFF)))
  (io-write32 #x1F801810 (logior (ash (logand h #xFFFF) 16) (logand w #xFFFF)))
  (dotimes (i (floor (+ (* (logand w #xFFFF) (logand h #xFFFF)) 1) 2))
    (io-write32 #x1F801810 (rd32 (+ src (* 4 i)))))
  nil)

(defun gpu-linked-list (addr)
  (declare (type u32 addr))
  (dotimes (guard #x100000)
    (let ((hdr (rd32 addr)))
      (dotimes (i (ash hdr -24)) (io-write32 #x1F801810 (rd32 (+ addr 4 (* 4 i)))))
      (when (logbitp 23 hdr) (return))
      (setq addr (logand hdr #x1FFFFC))))
  nil)

;; qsort: an insertion sort through the guest's comparison; frame 1 base,
;; 2 count, 3 size, 4 the comparison, 5 i, 6 j, 7 the caller's ra
(defun qsort-compare ()
  "compare elements j-1 and j of the sort in the top frame, or end it"
  (let ((base (fr 1)) (sz (fr 3)) (j (fr 6)))
    (if (>= (fr 5) (fr 2))
        (let ((ra (fr 7))) (fr-pop) (set-pc ra))
        (set-call (fr 4) (+ base (* (- j 1) sz)) (+ base (* j sz)))))
  0)

(defun qsort-resume ()
  "the comparison returned: swap and go down, or take the next element"
  (let ((base (fr 1)) (sz (fr 3)) (j (fr 6)))
    (if (> (sext 32 (reg r-v0)) 0)
        (progn
          (dotimes (k sz)
            (let ((x (rd8 (+ base (* (- j 1) sz) k))))
              (wr8 (+ base (* (- j 1) sz) k) (rd8 (+ base (* j sz) k)))
              (wr8 (+ base (* j sz) k) x)))
          (setf (fr 6) (- j 1))
          (when (= (fr 6) 0)
            (setf (fr 5) (+ (fr 5) 1) (fr 6) (fr 5))))
        (setf (fr 5) (+ (fr 5) 1) (fr 6) (fr 5))))
  (qsort-compare))

(defun rcnt-io (n r) (declare (type u32 n r)) (+ #x1F801100 (* n 16) r))

(defun call-a (n)
  (declare (type u32 n))
  (let ((a0 (reg r-a0)) (a1 (reg r-a1)) (a2 (reg r-a2)))
    (case n
      (#x00 (ret (f-open a0 a1)))
      (#x01 (ret (f-lseek a0 a1 a2)))
      (#x02 (ret (f-read a0 a1 a2)))
      (#x03 (ret (f-write a0 a1 a2)))
      (#x04 (ret (f-close a0)))
      (#x05 (ret 0))                                          ; ioctl
      ((#x06 #x3A) (say 1 "bios: the program exited (" (dec (sext 32 a0)) ")")   ; exit
       (set-pc trap-exit))
      (#x08 (ret #xFFFFFFFF))                                 ; getc
      (#x09 (tty-char a0) (ret a0))                           ; putc
      (#x0A (let ((c (logand a0 #xFF)))                        ; todigit
              (ret (cond ((and (>= c 48) (<= c 57)) (- c 48))
                         ((and (>= c 97) (<= c 122)) (- c 87))
                         ((and (>= c 65) (<= c 90)) (- c 55))
                         (t 9999999)))))
      ((#x0C #x0D) (let ((v (g-strtol a0 a2)))                 ; strtoul, strtol
                     (unless (= a1 0) (wr32 a1 *strtol-end*))
                     (ret v)))
      ((#x0E #x0F) (ret (if (logbitp 31 a0) (wrap 32 (- a0)) a0)))    ; abs, labs
      ((#x10 #x11) (ret (g-strtol a0 10)))                    ; atoi, atol
      (#x12 (let ((v (g-strtol a0 10))) (wr32 a1 v) (ret *strtol-end*)))  ; atob
      (#x13 (wr32 a0 (reg r-ra)) (wr32 (+ a0 4) (reg r-sp)) (wr32 (+ a0 8) (reg r-fp))   ; setjmp
            (dotimes (i 8) (wr32 (+ a0 12 (* 4 i)) (reg (+ r-s0 i))))
            (wr32 (+ a0 #x2C) (reg r-gp))
            (ret 0))
      (#x14 (set-reg r-ra (rd32 a0)) (set-reg r-sp (rd32 (+ a0 4))) (set-reg r-fp (rd32 (+ a0 8)))  ; longjmp
            (dotimes (i 8) (set-reg (+ r-s0 i) (rd32 (+ a0 12 (* 4 i)))))
            (set-reg r-gp (rd32 (+ a0 #x2C)))
            (ret a1))
      (#x15 (let ((d (+ a0 (g-strlen a0))) (s a1))             ; strcat
              (loop (let ((c (rd8 s))) (wr8 d c) (setq d (+ d 1) s (+ s 1)) (when (= c 0) (return))))
              (ret a0)))
      (#x16 (let ((d (+ a0 (g-strlen a0))) (s a1) (k a2))       ; strncat
              (loop while (> k 0) do
                (let ((c (rd8 s))) (when (= c 0) (return)) (wr8 d c) (setq d (+ d 1) s (+ s 1) k (- k 1))))
              (wr8 d 0)
              (ret a0)))
      (#x17 (ret (g-strncmp a0 a1 #xFFFFFFFF)))               ; strcmp
      (#x18 (ret (g-strncmp a0 a1 a2)))                       ; strncmp
      (#x19 (let ((d a0) (s a1))                              ; strcpy
              (loop (let ((c (rd8 s))) (wr8 d c) (setq d (+ d 1) s (+ s 1)) (when (= c 0) (return))))
              (ret a0)))
      (#x1A (let ((i 0))                                      ; strncpy
              (declare (type u32 i))
              (loop while (< i a2) do
                (let ((c (rd8 (+ a1 i)))) (wr8 (+ a0 i) c) (setq i (+ i 1)) (when (= c 0) (return))))
              (loop while (< i a2) do (wr8 (+ a0 i) 0) (setq i (+ i 1)))
              (ret a0)))
      (#x1B (ret (g-strlen a0)))
      ((#x1C #x1E) (ret (g-strchr a0 a1)))                    ; index, strchr
      ((#x1D #x1F) (ret (g-strrchr a0 a1)))                   ; rindex, strrchr
      (#x20 (let ((s a0) (r 0))                               ; strpbrk
              (declare (type u32 s r))
              (loop while (/= (rd8 s) 0) do
                (when (g-in-set a1 (rd8 s)) (setq r s) (return))
                (setq s (+ s 1)))
              (ret r)))
      ((#x21 #x22) (let ((s a0))                              ; strspn, strcspn
                     (declare (type u32 s))
                     (loop while (and (/= (rd8 s) 0) (if (= n #x21) (g-in-set a1 (rd8 s)) (not (g-in-set a1 (rd8 s))))) do (setq s (+ s 1)))
                     (ret (- s a0))))
      (#x23 (let ((s (if (= a0 0) *strtok-save* a0)))          ; strtok
              (declare (type u32 s))
              (if (= s 0)
                  (ret 0)
                  (progn
                    (loop while (and (/= (rd8 s) 0) (g-in-set a1 (rd8 s))) do (setq s (+ s 1)))
                    (if (= (rd8 s) 0)
                        (progn (setq *strtok-save* 0) (ret 0))
                        (let ((tok s))
                          (loop while (and (/= (rd8 s) 0) (not (g-in-set a1 (rd8 s)))) do (setq s (+ s 1)))
                          (if (/= (rd8 s) 0)
                              (progn (wr8 s 0) (setq *strtok-save* (+ s 1)))
                              (setq *strtok-save* 0))
                          (ret tok)))))))
      (#x24 (let ((nl (g-strlen a1)) (s a0) (r 0))              ; strstr
              (declare (type u32 s r))
              (if (= nl 0)
                  (ret a0)
                  (progn
                    (loop while (/= (rd8 s) 0) do
                      (when (= (g-strncmp s a1 nl) 0) (setq r s) (return))
                      (setq s (+ s 1)))
                    (ret r)))))
      (#x25 (let ((c (logand a0 #xFF))) (ret (if (and (>= c 97) (<= c 122)) (- c 32) c))))   ; toupper
      (#x26 (let ((c (logand a0 #xFF))) (ret (if (and (>= c 65) (<= c 90)) (+ c 32) c))))    ; tolower
      (#x27 (g-memmove a1 a0 a2) (ret a1))                    ; bcopy
      (#x28 (dotimes (i a1) (wr8 (+ a0 i) 0)) (ret a0))       ; bzero
      ((#x29 #x2D) (let ((r 0))                               ; bcmp, memcmp
                     (declare (type u32 r))
                     (dotimes (i a2)
                       (let ((d (- (rd8 (+ a0 i)) (rd8 (+ a1 i)))))
                         (unless (= d 0) (setq r (wrap 32 d)) (return))))
                     (ret r)))
      (#x2A (dotimes (i a2) (wr8 (+ a0 i) (rd8 (+ a1 i)))) (ret a0))   ; memcpy
      (#x2B (dotimes (i a2) (wr8 (+ a0 i) a1)) (ret a0))                ; memset
      (#x2C (g-memmove a0 a1 a2) (ret a0))                              ; memmove
      (#x2E (let ((r 0))                                                ; memchr
              (declare (type u32 r))
              (dotimes (i a2) (when (= (rd8 (+ a0 i)) (logand a1 #xFF)) (setq r (+ a0 i)) (return)))
              (ret r)))
      (#x2F (setq *rand-seed* (wrap 32 (+ (* *rand-seed* 1103515245) 12345)))   ; rand
            (ret (logand (ash *rand-seed* -16) #x7FFF)))
      (#x30 (setq *rand-seed* a0) (ret-void))                  ; srand
      (#x31 (if (or (< a1 2) (/= (fr-push fr-qsort) 0))       ; qsort(base, n, size, cmp)
                (ret-void)
                (progn
                  (setf (fr 1) a0 (fr 2) a1 (fr 3) a2 (fr 4) (reg r-a3) (fr 5) 1 (fr 6) 1 (fr 7) (reg r-ra))
                  (qsort-compare))))
      (#x33 (ret (heap-malloc a0)))
      (#x34 (heap-free a0) (ret-void))
      (#x37 (let* ((sz (wrap 32 (* a0 a1))) (p (heap-malloc sz)))   ; calloc
              (unless (= p 0) (dotimes (i sz) (wr8 (+ p i) 0)))
              (ret p)))
      (#x38 (cond ((= a0 0) (ret (heap-malloc a1)))                  ; realloc
                  ((= a1 0) (heap-free a0) (ret 0))
                  (t (let ((old (- (logand (rd32 (- a0 4)) #xFFFFFFFC) 4)) (p (heap-malloc a1)))
                       (unless (= p 0) (g-memmove p a0 (min old a1)) (heap-free a0))
                       (ret p)))))
      (#x39 (heap-init a0 a1) (ret-void))                      ; InitHeap
      (#x3B (ret #xFFFFFFFF))                                  ; getchar
      (#x3C (tty-char a0) (ret a0))                            ; putchar
      (#x3D (ret 0))                                           ; gets
      (#x3E (tty-puts a0) (ret 0))                             ; puts
      (#x3F (ret (g-printf a0 1)))                             ; printf
      (#x40 (say 1 "bios: SystemErrorUnresolvedException ra " (hex (reg r-ra) 8)) (ret-void))
      (#x41 (if (= (find-file a0) 0)                           ; LoadExeHeader
                (progn (iso-read *iso-file-lba* 2048 *file-buf*) (to-ram a1 (+ *file-buf* #x10) #x3C) (ret 1))
                (ret 0)))
      (#x42 (ret (load-exe a0 a1)))                            ; LoadExeFile
      (#x43 (hle-exec a0 a1 a2))                               ; DoExecute
      (#x44 (r3k-icache-flush *itag*) (ret-void))             ; FlushCache: every line of the instruction cache empty
      (#x45 (ret-void))                                        ; init_a0_b0_c0_vectors
      ((#x46 #x47) (gpu-upload a0 a1 a2 (reg r-a3) (arg 4)) (ret 0))   ; GPU_dw, gpu_send_dma
      (#x48 (io-write32 #x1F801814 a0) (ret 0))                 ; SendGP1Command
      (#x49 (io-write32 #x1F801810 a0) (ret 0))                 ; GPU_cw
      (#x4A (dotimes (i a1) (io-write32 #x1F801810 (rd32 (+ a0 (* 4 i))))) (ret 0))   ; GPU_cwp
      (#x4B (gpu-linked-list a0) (ret 0))                      ; send_gpu_linked_list
      (#x4C (ret-void))                                        ; gpu_abort_dma
      (#x4D (ret (io-read32 #x1F801814)))                      ; GetGPUStatus
      (#x4E (ret 0))                                           ; gpu_sync
      (#x51 (let ((hdr (logior k-exehdr #x80000000)))          ; LoadAndExecute
              (if (= (load-exe a0 hdr) 0)
                  (ret 0)
                  (progn (wr32 (+ hdr xh-saddr) a1) (wr32 (+ hdr xh-ssize) a2) (hle-exec hdr 1 0)))))
      ((#x54 #x71) (cd-intr-install) (ret 1))                 ; _96_init: the CD-ROM's IRQ handler (kernel.lisp)
      ((#x55 #x70) (ret 1))                                    ; _bu_init
      ((#x56 #x72) (cd-intr-remove) (ret-void))                ; _96_remove: only as the chain's first
      (#x9C (wr32 k-boot-conf a1) (wr32 (+ k-boot-conf 4) a0) (wr32 (+ k-boot-conf 8) a2)   ; SetConf
            (ret-void))
      (#x9D (wr32 a0 (rd32 (+ k-boot-conf 4))) (wr32 a1 (rd32 k-boot-conf))                 ; GetConf
            (wr32 a2 (rd32 (+ k-boot-conf 8)))
            (ret-void))
      (#x9F (ret-void))                                        ; SetMemSize
      (#xA2 (cd-intr-install) (ret 0))                         ; EnqueueCdIntr
      (#xA3 (cd-intr-remove) (ret 0))                          ; DequeueCdIntr: only as the chain's first
      (#x94 (wr8 a0 *cd-err1*) (wr8 a1 *cd-err2*) (ret-void)) ; CdromGetInt5errCode(dst1, dst2)
      (#x9E (let ((old (aref *cd-autoack* (logand a0 1))))      ; SetCdromIrqAutoAbort(type, flag) -> the old flag
              (setf (aref *cd-autoack* (logand a0 1)) (if (= a1 0) 0 1))
              (ret old)))
      (#xA5 (dotimes (i a0)                                    ; CdReadSector(count, sector, buffer)
              (iso-read (+ a1 i) 2048 *file-buf*)
              (to-ram (+ a2 (* i 2048)) *file-buf* 2048))
            (cd-bios-read (+ a1 150) a0)                       ; the drive as its reads leave it
            (ret a0))
      (#xA6 (ret 0))                                           ; CdGetStatus
      ((#xAB #xAC) (card-done a0) (ret 1))                     ; _card_info, _card_async_load_directory
      (#xAD (ret-void))                                        ; set_card_auto_format
      (#xAF (ret 1))                                           ; card_write_test
      (#xB4 (ret 0))                                           ; GetSystemInfo
      (t (unknown-call #xA n))))
  0)

(defun call-b (n)
  (declare (type u32 n))
  (let ((a0 (reg r-a0)) (a1 (reg r-a1)) (a2 (reg r-a2)))
    (case n
      (#x00 (let ((sz (logand (+ a0 3) #xFFFFFFFC)))              ; alloc_kernel_memory
              (if (> (+ *kheap-ptr* sz) *kheap-end*)
                  (ret 0)
                  (progn (ret *kheap-ptr*) (setq *kheap-ptr* (wrap 32 (+ *kheap-ptr* sz)))))))
      (#x01 (ret 0))                                           ; free_kernel_memory
      (#x02 (let ((tm (logand a0 #xFFFF)) (mode #x48))         ; SetRCnt(spec, target, flags)
              (declare (type u32 tm mode))
              ;; [PSXSPX] "B(02h) init_timer": MODE 48h (reset at the target, repeat), flags bit 4 the gate, bit 12
              ;; the IRQ at the target, bit 0 clear MODE bit 8, the counter's own clock (the dotclock, hblanks,
              ;; nothing on timer 2, whose divider is bit 9). [OPENBIOS] reads bit 0 the other way; the event classes
              ;; name the clock flags 0 gives, "F2000001h Root counter 1 (horizontal retrace?)"
              (if (> tm 2)
                  (ret 0)
                  (progn
                    (io-write16 (rcnt-io tm 4) 0)
                    (io-write16 (rcnt-io tm 8) (logand a1 #xFFFF))
                    (when (logbitp 4 a2) (setq mode (logior mode 1)))
                    (unless (logbitp 0 a2) (setq mode (logior mode #x100)))
                    (when (logbitp 12 a2) (setq mode (logior mode #x10)))
                    (io-write16 (rcnt-io tm 4) mode)
                    (ret 1)))))
      (#x03 (ret (if (= (logand a0 3) 3) 0 (io-read16 (rcnt-io (logand a0 3) 0)))))   ; GetRCnt
      (#x04 (let ((tm (logand a0 3)))                          ; StartRCnt
              (io-write32 #x1F801074 (logior (io-read32 #x1F801074) (if (= tm 3) 1 (ash 1 (+ tm 4)))))
              (ret 1)))
      (#x05 (let ((tm (logand a0 3)))                          ; StopRCnt
              (io-write32 #x1F801074 (logand (io-read32 #x1F801074) (lognot (if (= tm 3) 1 (ash 1 (+ tm 4))))))
              (ret 1)))
      (#x06 (unless (= (logand a0 3) 3) (io-write16 (rcnt-io (logand a0 3) 0) 0)) (ret 1))   ; ResetRCnt
      (#x07 (deliver-event a0 a1 (reg r-ra)))                  ; DeliverEvent
      (#x08 (let ((h #xFFFFFFFF))                              ; OpenEvent(class, spec, mode, func)
              (declare (type u32 h))
              (dotimes (i (evcb-count))
                (let ((e (evcb i)))
                  (when (= (rd32 (+ e 4)) evst-free)
                    (wr32 e a0) (wr32 (+ e 8) a1) (wr32 (+ e 12) a2) (wr32 (+ e 16) (reg r-a3))
                    (wr32 (+ e 4) evst-disabled)
                    (setq h (logior #xF1000000 i))
                    (return))))
              (when (= h #xFFFFFFFF) (say 1 "bios: OpenEvent: no EvCB left"))
              (ret h)))
      (#x09 (let ((s (ev-slot a0)))                             ; CloseEvent
              (when (>= s 0) (wr32 (+ (evcb s) 4) evst-free))
              (ret 1)))
      ((#x0A #x0B) (let ((s (ev-slot a0)))                      ; WaitEvent, TestEvent
                     (if (< s 0)
                         (ret 0)
                         (let ((st (rd32 (+ (evcb s) 4))))
                           (cond ((= st evst-ready)
                                  (when (= (rd32 (+ (evcb s) 12)) evmd-ready)
                                    (wr32 (+ (evcb s) 4) evst-enabled))
                                  (ret 1))
                                 ((and (= n #x0A) (= st evst-enabled))
                                  (return-from call-b 1))
                                 (t (ret 0)))))))
      ((#x0C #x0D) (let ((s (ev-slot a0)))                      ; EnableEvent, DisableEvent
                     (when (and (>= s 0) (/= (rd32 (+ (evcb s) 4)) evst-free))
                       (wr32 (+ (evcb s) 4) (if (= n #x0C) evst-enabled evst-disabled)))
                     (ret 1)))
      (#x0E (let ((h #xFFFFFFFF))                              ; OpenThread(pc, sp, gp)
              (declare (type u32 h))
              (dotimes (i (tcb-count))
                (let ((tc (tcb-at i)))
                  (when (= (rd32 tc) tcb-free)
                    (wr32 tc tcb-used)
                    (wr32 (+ tc 8 (* 4 r-gp)) a2) (wr32 (+ tc 8 (* 4 r-sp)) a1) (wr32 (+ tc 8 (* 4 r-fp)) a1)
                    (wr32 (+ tc #x88) a0) (wr32 (+ tc #x94) #x40000404)
                    (setq h (logior #xFF000000 i))
                    (return))))
              (ret h)))
      (#x0F (when (< (logand a0 #xFFFF) (tcb-count))             ; CloseThread
              (wr32 (tcb-at (logand a0 #xFFFF)) tcb-free))
            (ret 1))
      (#x10 (if (>= (logand a0 #xFFFF) (tcb-count))             ; ChangeThread
                (ret #xFFFFFFFF)
                (let ((from (cur-tcb)) (to (tcb-at (logand a0 #xFFFF))))
                  (set-reg r-v0 1)
                  (save-context from (reg r-ra))
                  (wr32 (+ from #x94) (sr-push (cop0r 12)))
                  (wr32 (logand (rd32 k-process) #x1FFFFF) (logior to #x80000000))
                  (restore-context to))))
      (#x12 (say 1 "bios: InitPAD")                            ; InitPAD(buf1, siz1, buf2, siz2)
            (setq *pad-buf-old* 0 *pad-buf1* a0 *pad-buf2* a2)
            (unless (= a0 0) (wr8 a0 #xFF) (wr8 (+ a0 1) #xFF))
            (unless (= a2 0) (wr8 a2 #xFF) (wr8 (+ a2 1) #xFF))
            (ret 1))
      (#x13 (say 1 "bios: StartPAD")                           ; StartPAD
            (setq *pad-started* 1)
            (io-write32 #x1F801074 (logior (io-read32 #x1F801074) 1))
            (setf (cop0r 12) (logior (cop0r 12) #x401))
            (irq-update)
            (ret 1))
      (#x14 (setq *pad-started* 0) (ret-void))                 ; StopPAD
      (#x15 (if (and (/= a0 #x20000000) (/= a0 #x20000001))   ; PAD_init(type, buf)
                (ret 0)
                (progn
                  (setq *pad-buf-old* a1 *pad-buf1* 0 *pad-buf2* 0 *pad-started* 1)
                  (wr32 a1 #xFFFFFFFF)
                  (io-write32 #x1F801074 (logior (io-read32 #x1F801074) 1))
                  (setf (cop0r 12) (logior (cop0r 12) #x401))
                  (irq-update)
                  (ret 2))))
      (#x16 (ret #xFFFFFFFF))                                  ; PAD_dr
      (#x17 (return-from-exception))                           ; ReturnFromException
      (#x18 (setq *custom-exit* 0) (ret-void))                 ; ResetEntryInt
      (#x19 (setq *custom-exit* a0) (ret-void))                ; HookEntryInt
      (#x20 (dotimes (i (evcb-count))                          ; UnDeliverEvent(class, spec)
              (let ((e (evcb i)))
                (when (and (= (rd32 (+ e 4)) evst-ready) (= (rd32 e) a0) (= (rd32 (+ e 8)) a1)
                           (= (rd32 (+ e 12)) evmd-ready))
                  (wr32 (+ e 4) evst-enabled))))
            (ret-void))
      (#x32 (ret (f-open a0 a1)))
      (#x33 (ret (f-lseek a0 a1 a2)))
      (#x34 (ret (f-read a0 a1 a2)))
      (#x35 (ret (f-write a0 a1 a2)))
      (#x36 (ret (f-close a0)))
      (#x37 (ret 0))                                           ; ioctl
      (#x38 (say 1 "bios: the program exited (" (dec (sext 32 a0)) ")") (set-pc trap-exit))
      (#x39 (ret 0))                                           ; FileGetDeviceFlag
      (#x3A (ret #xFFFFFFFF))                                  ; getc
      (#x3B (tty-char a0) (ret a0))                            ; putc
      (#x3C (ret #xFFFFFFFF))                                  ; getchar
      (#x3D (tty-char a0) (ret a0))                            ; putchar
      (#x3E (ret 0))                                           ; gets
      (#x3F (tty-puts a0) (ret 0))                             ; puts
      (#x40 (ret 1))                                           ; cd
      (#x41 (ret (bu-format a0)))                              ; format
      (#x42 (dev-first a0 a1))                                 ; firstfile, through the device's DCB
      (#x43 (dev-next a0))                                     ; nextfile: the disc's names match one file
      (#x44 (ret (bu-rename a0 a1)))                           ; rename
      (#x45 (ret (bu-erase a0)))                               ; erase
      (#x46 (ret 0))                                           ; undelete: fails
      ((#x47 #x48 #x49 #x4A #x4B #x4C) (ret 1))                ; AddDevice ..., InitCARD, StartCARD, StopCARD
      (#x4D (card-done a0) (ret 1))                            ; _card_info_subfunc
      (#x4E (ret (card-sector a0 a1 a2 1)))                    ; write_card_sector(port, sector, src)
      (#x4F (ret (card-sector a0 a1 a2 0)))                    ; read_card_sector(port, sector, dst)
      (#x50 (ret-void))                                        ; allow_new_card
      (#x51 (ret (krom2-raw-add a0)))                          ; Krom2RawAdd
      (#x53 (ret (krom2-offset a0)))                           ; Krom2Offset
      (#x54 (ret *file-errno*))                                ; _get_errno
      (#x55 (ret (if (or (>= a0 max-fds) (= (aref *fd-used* a0) 0)) #xFFFFFFFF (aref *fd-err* a0))))   ; _get_error(fd)
      (#x56 (ret k-table-c0))                                  ; GetC0Table
      (#x57 (ret k-table-b0))                                  ; GetB0Table
      ((#x58 #x59) (ret 0))                                    ; get_bu_callback_port, testdevice
      (#x5B (setq *clear-pad* a0) (ret-void))                  ; ChangeClearPad
      ((#x5C #x5D) (ret (aref *card-status* (logand a0 1))))   ; _card_status(slot), _card_wait(slot): never busy
      (t (unknown-call #xB n))))
  0)

(defun call-c (n)
  (declare (type u32 n))
  (let ((a0 (reg r-a0)) (a1 (reg r-a1)))
    (case n
      (#x00 (dotimes (i 4) (setf (aref *autoack* i) 1)) (ret 0))   ; EnqueueTimerAndVblankIrqs
      (#x01 (ret 0))                                           ; EnqueueSyscallHandler
      (#x02 (let ((head (excb-head a0)))                       ; SysEnqIntRP(prio, elem)
              (wr32 a1 (rd32 head))
              (wr32 head a1)
              (ret 0)))
      (#x03 (let* ((prev (excb-head a0)) (cur (rd32 prev)) (guard 0))   ; SysDeqIntRP
              (declare (type u32 prev cur guard))
              (loop while (and (/= cur 0) (< guard 64)) do
                (when (= cur a1) (wr32 prev (rd32 cur)) (return))
                (setq prev cur cur (rd32 cur) guard (+ guard 1)))
              (ret 0)))
      (#x04 (let ((r #xFFFFFFFF))                              ; get_free_EvCB_slot
              (declare (type u32 r))
              (dotimes (i (evcb-count)) (when (= (rd32 (+ (evcb i) 4)) evst-free) (setq r i) (return)))
              (ret r)))
      (#x05 (let ((r #xFFFFFFFF))                              ; get_free_TCB_slot
              (declare (type u32 r))
              (dotimes (i (tcb-count)) (when (= (rd32 (tcb-at i)) tcb-free) (setq r i) (return)))
              (ret r)))
      (#x06 (hle-exception))                                   ; ExceptionHandler
      (#x08 (setq *kheap-ptr* a0 *kheap-end* (wrap 32 (+ a0 a1))) (ret 0))   ; SysInitMemory(addr, size)
      ((#x07 #x09) (ret 0))                                    ; InstallExceptionHandlers, SysInitErrorHandler
      (#x0A (let ((old (aref *autoack* (logand a0 3))))         ; ChangeClearRCnt(t, flag)
              (setf (aref *autoack* (logand a0 3)) a1)
              (ret old)))
      ((#x0C #x0D) (ret 0))                                    ; InitDefInt, SetIrqAutoAck
      (#x1C (ret-void))                                        ; AdjustA0Table
      (t (unknown-call #xC n))))
  0)
