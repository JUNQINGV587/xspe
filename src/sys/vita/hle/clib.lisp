;;;; clib.lisp - SceLibKernel's small C library: memory and strings, mspaces in guest memory, formatted output.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; sceClib* are the kernel library's own C functions, which the shipped
;;;; modules (libc, libfios2, libult) import as well as the game
;;;; [VITAHEADERS psp2/kernel/clib.h]. The memory and string functions as C
;;;; defines them; memcmp, strncmp and strncasecmp return the difference of
;;;; the first bytes that differ.
;;;;
;;;; An mspace is a heap in memory the caller gives (sceClibMspaceCreate's
;;;; base and size), kept in that memory: a header (the magic "HEAP", the
;;;; end), then blocks to the end, each with an 8-byte header (its size,
;;;; bit 0 set while in use) before its bytes, 8-aligned. Malloc takes the
;;;; first free block that fits, joining free neighbours as it walks, and
;;;; splits it; free clears the bit. An aligned block's bytes start past its
;;;; own: a header (2, the block's address) before them leads free to it. The
;;;; console's mspaces are dlmalloc's; this one keeps the same contract with
;;;; a simpler walk, the same every run.
;;;;
;;;; Formatted output (sceClibPrintf, Snprintf, Vsnprintf): %d %i %u %x %X %o
;;;; %p %c %s %%, with the flags - 0 + space #, a width and a precision (also
;;;; *), and the h l ll z j t length modifiers; a float conversion (%f %e %g
;;;; %a) prints its bits in hex, marked. A variadic call's arguments are in
;;;; the core registers after the fixed ones and on the stack (the base
;;;; standard [AAPCS32] 6.1.2): the registers are written below the stack
;;;; pointer, where they are contiguous with the stacked ones, as a va_list
;;;; is (a pointer, a 64-bit value 8-aligned).

(in-package :sys.vita)

;;; ---- memory and strings -------------------------------------------------------------------------------

(defun mem-copy (d s n)
  "N bytes from S to D, overlapping or not"
  (declare (type u32 d s n))
  (if (or (<= d s) (>= d (+ s n)))
      (dotimes (i n) (mem-write 8 (+ d i) (mem-read 8 (+ s i))))
      (let ((i n)) (declare (type u32 i)) (loop while (> i 0) do (setq i (- i 1)) (mem-write 8 (+ d i) (mem-read 8 (+ s i))))))
  d)

(defun byte-lower (c) (declare (type u32 c)) (if (and (>= c 65) (<= c 90)) (+ c 32) c))

(defun str-cmp (a b n ci)
  "compare at most N bytes of the strings A and B (CI 1: ignoring ASCII case) -> the difference, as a u32"
  (declare (type u32 a b n ci))
  (let ((r 0))
    (declare (type (signed-byte 32) r))
    (block scan
      (dotimes (i n)
        (let ((x (mem-read 8 (+ a i))) (y (mem-read 8 (+ b i))))
          (when (= ci 1) (setq x (byte-lower x) y (byte-lower y)))
          (when (/= x y) (setq r (- x y)) (return-from scan))
          (when (= x 0) (return-from scan)))))
    (wrap 32 r)))

(defvhle "sceClibMemcpy" (d s n) (mem-copy d s n))
(defvhle "sceClibMemcpyChk" (d s n) (mem-copy d s n))
(defvhle "sceClibMemcpy_safe" (d s n) (mem-copy d s n))
(defvhle "sceClibMemmove" (d s n) (mem-copy d s n))
(defvhle "sceClibMemmoveChk" (d s n) (mem-copy d s n))
(defvhle "sceClibMemset" (d c n) (dotimes (i n) (mem-write 8 (+ d i) (logand c #xFF))) d)
(defvhle "sceClibMemsetChk" (d c n) (dotimes (i n) (mem-write 8 (+ d i) (logand c #xFF))) d)
(defvhle "sceClibMemcmp" (a b n)
  (let ((r 0))
    (declare (type (signed-byte 32) r))
    (dotimes (i n) (when (= r 0) (setq r (- (mem-read 8 (+ a i)) (mem-read 8 (+ b i))))))
    (wrap 32 r)))
(defvhle "sceClibMemchr" (s c n)
  (let ((r 0)) (declare (type u32 r))
    (dotimes (i n) (when (and (= r 0) (= (mem-read 8 (+ s i)) (logand c #xFF))) (setq r (+ s i))))
    r))
(defvhle "sceClibStrcmp" (a b) (str-cmp a b #xFFFFFFFF 0))
(defvhle "sceClibStrncmp" (a b n) (str-cmp a b n 0))
(defvhle "sceClibStrncasecmp" (a b n) (str-cmp a b n 1))
(defvhle "sceClibStrnlen" (s n) (cstr-len s n))
(defvhle "sceClibStrchr" (s c)
  (let ((r 0) (i 0)) (declare (type u32 r i))
    (loop (let ((x (mem-read 8 (+ s i))))
            (when (= x (logand c #xFF)) (setq r (+ s i)) (return))
            (when (= x 0) (return))
            (setq i (+ i 1))))
    r))
(defvhle "sceClibStrrchr" (s c)
  (let ((r 0) (n (cstr-len s #xFFFFFFFF))) (declare (type u32 r))
    (dotimes (i (+ n 1)) (when (= (mem-read 8 (+ s i)) (logand c #xFF)) (setq r (+ s i))))
    r))
(defvhle "sceClibStrstr" (h nd)
  (let ((n (cstr-len nd #xFFFFFFFF)) (hl (cstr-len h #xFFFFFFFF)) (r 0)) (declare (type u32 r))
    (when (<= n hl)
      (dotimes (i (+ (- hl n) 1)) (when (and (= r 0) (= (str-cmp (+ h i) nd n 0) 0)) (setq r (+ h i)))))
    (if (= n 0) h r)))
(defvhle "sceClibStrncpy" (d s n)
  (let ((l (cstr-len s n)))
    (mem-copy d s l)
    (loop for i from l below n do (mem-write 8 (+ d i) 0))
    d))
(defvhle "sceClibStrlcpy" (d s n)
  (let ((l (cstr-len s #xFFFFFFFF)))
    (when (> n 0) (let ((k (min l (- n 1)))) (mem-copy d s k) (mem-write 8 (+ d k) 0)))
    l))
(defvhle "sceClibStrlcat" (d s n)
  (let ((dl (cstr-len d n)) (sl (cstr-len s #xFFFFFFFF)))
    (when (< dl n) (let ((k (min sl (- n dl 1)))) (mem-copy (+ d dl) s k) (mem-write 8 (+ d dl k) 0)))
    (+ dl sl)))
(defvhle "sceClibTolower" (c) (byte-lower c))
(defvhle "sceClibToupper" (c) (if (and (>= c 97) (<= c 122)) (- c 32) c))

;; a division by zero in the run-time's division helpers: the quotient 0
(defvhle "__sce_aeabi_idiv0" () 0)
(defvhle "__sce_aeabi_ldiv0" () 0)

;;; ---- mspaces ------------------------------------------------------------------------------------------

(defconstant +heap-magic+ #x50414548)

(defun heap-init (base size)
  "a heap in the SIZE bytes at BASE -> its handle (its 8-aligned start), or 0 when it is too small"
  (declare (type u32 base size))
  (let* ((start (logand (+ base 7) #xFFFFFFF8)) (end (logand (+ base size) #xFFFFFFF8)))
    (declare (type u32 start end))
    (if (or (= base 0) (< end (+ start 48)))
        0
        (progn
          (mem-write 32 start +heap-magic+ :le)
          (mem-write 32 (+ start 4) end :le)
          (mem-write 32 (+ start 16) (- end start 16) :le)    ; one free block to the end
          (mem-write 32 (+ start 20) 0 :le)
          start))))

(defun heap-alloc (heap size align)
  "SIZE bytes from HEAP at ALIGN (8 or more, a power of two) -> their address, or 0"
  (declare (type u32 heap size align))
  (if (or (= heap 0) (/= (mem-read 32 heap :le) +heap-magic+) (> size #x7FFFFFFF))
      0
      (let* ((end (mem-read 32 (+ heap 4) :le)) (b (+ heap 16)) (r 0)
             (extra (if (> align 8) (+ align 8) 0)) (need (+ 8 (* 8 (ceiling (+ (max size 1) extra) 8)))))
        (declare (type u32 end b r extra need))
        (loop while (and (= r 0) (< b end)) do
          (let ((h (mem-read 32 b :le)))
            (if (logbitp 0 h)
                (setq b (+ b (logand h #xFFFFFFF8)))
                ;; free: join the free blocks after it
                (let ((s h))
                  (declare (type u32 s))
                  (loop while (and (< (+ b s) end) (not (logbitp 0 (mem-read 32 (+ b s) :le)))
                                   (/= (mem-read 32 (+ b s) :le) 0))
                        do (setq s (+ s (mem-read 32 (+ b s) :le))))
                  (if (>= s need)
                      (progn
                        (if (>= (- s need) 16)
                            (progn (mem-write 32 (+ b need) (- s need) :le) (mem-write 32 (+ b need 4) 0 :le)
                                   (mem-write 32 b (logior need 1) :le))
                            (mem-write 32 b (logior s 1) :le))
                        (mem-write 32 (+ b 4) 0 :le)
                        (setq r (+ b 8)))
                      (progn (mem-write 32 b s :le) (setq b (+ b s))))))))
        (if (and (/= r 0) (> align 8))
            (let ((a (* align (ceiling (+ r 8) align))))
              (declare (type u32 a))
              (mem-write 32 (- a 8) 2 :le)
              (mem-write 32 (- a 4) (- r 8) :le)
              a)
            r))))

(defun heap-block (p)
  "the block header of the bytes at P"
  (declare (type u32 p))
  (if (= (mem-read 32 (- p 8) :le) 2) (mem-read 32 (- p 4) :le) (- p 8)))

(defun heap-free (heap p)
  (declare (type u32 heap p) (ignorable heap))
  (unless (= p 0)
    (let ((b (heap-block p)))
      (mem-write 32 b (logand (mem-read 32 b :le) #xFFFFFFF8) :le)))
  0)

(defun heap-size (p)
  "the bytes the block at P holds"
  (declare (type u32 p))
  (let ((b (heap-block p))) (- (+ b (logand (mem-read 32 b :le) #xFFFFFFF8)) p)))

(defvhle "sceClibMspaceCreate" (base size) (heap-init base size))
(defvhle "sceClibMspaceDestroy" () 0)
(defvhle "sceClibMspaceMalloc" (heap size) (heap-alloc heap size 8))
(defvhle "sceClibMspaceMemalign" (heap align size) (heap-alloc heap size (max 8 align)))
(defvhle "sceClibMspaceCalloc" (heap n size)
  (let ((p (heap-alloc heap (* n size) 8))) (unless (= p 0) (guest-zero p (* n size))) p))
(defvhle "sceClibMspaceFree" (heap p) (heap-free heap p))
(defvhle "sceClibMspaceRealloc" (heap p size)
  (if (= p 0)
      (heap-alloc heap size 8)
      (let ((q (heap-alloc heap size 8)))
        (unless (= q 0) (mem-copy q p (min size (heap-size p))) (heap-free heap p))
        q)))

;;; ---- formatted output ---------------------------------------------------------------------------------

(declaim (type u32 *fo-dst* *fo-cap* *fo-n* *fo-va*))
(defparameter *fo-dst* 0)    ; the buffer (0: the host's output)
(defparameter *fo-cap* 0)    ; its size
(defparameter *fo-n* 0)      ; the characters formatted so far
(defparameter *fo-va* 0)     ; the next argument's address

(defun fo-put (c)
  (declare (type u32 c))
  (if (= *fo-dst* 0)
      (progn (mem-write 8 +io-scratch+ c) (host-write-bytes +io-scratch+ 1))
      (when (< (+ *fo-n* 1) *fo-cap*) (mem-write 8 (+ *fo-dst* *fo-n*) c)))
  (setq *fo-n* (+ *fo-n* 1))
  nil)

(defun fo-arg32 ()
  (let ((v (mem-read 32 *fo-va* :le))) (setq *fo-va* (+ *fo-va* 4)) v))
(defun fo-arg64 ()
  (setq *fo-va* (logand (+ *fo-va* 7) #xFFFFFFF8))
  (let ((v (mem-read 64 *fo-va* :le))) (setq *fo-va* (+ *fo-va* 8)) v))

(declaim (type (simple-array u8 (32)) *fo-digits*))
(defparameter *fo-digits* (make-array 32 :element-type 'u8 :initial-element 0))

(defun fo-number (v base upper neg width prec left zero plus space alt)
  "V (its sign NEG) in BASE, padded and signed as the flags say"
  (declare (type u64 v) (type u32 base upper neg width prec left zero plus space alt))
  (let ((n 0) (x v) (sign (cond ((= neg 1) 45) ((= plus 1) 43) ((= space 1) 32) (t 0))))
    (declare (type u32 n sign) (type u64 x))
    (loop (let ((d (mod x base)))
            (setf (aref *fo-digits* n) (if (< d 10) (+ 48 d) (+ (if (= upper 1) 55 87) d)))
            (setq n (+ n 1) x (floor x base))
            (when (or (= x 0) (>= n 32)) (return))))
    (when (and (= v 0) (= prec 0)) (setq n 0))
    (let* ((digits (max n (if (= prec #xFFFFFFFF) 0 prec)))
           (prefix (+ (if (= sign 0) 0 1) (if (and (= alt 1) (= base 16) (/= v 0)) 2 (if (and (= alt 1) (= base 8)) 1 0))))
           (pad (if (> width (+ digits prefix)) (- width digits prefix) 0))
           (zpad (and (= zero 1) (= left 0) (= prec #xFFFFFFFF))))
      (unless (or (= left 1) zpad) (dotimes (i pad) (fo-put 32)))
      (unless (= sign 0) (fo-put sign))
      (when (and (= alt 1) (= base 16) (/= v 0)) (fo-put 48) (fo-put (if (= upper 1) 88 120)))
      (when (and (= alt 1) (= base 8)) (fo-put 48))
      (when zpad (dotimes (i pad) (fo-put 48)))
      (dotimes (i (- digits n)) (fo-put 48))
      (dotimes (i n) (fo-put (aref *fo-digits* (- n i 1))))
      (when (= left 1) (dotimes (i pad) (fo-put 32)))))
  nil)

(defun format-out (fmt)
  "the format at FMT with the arguments at *FO-VA* -> the characters it makes"
  (declare (type u32 fmt))
  (setq *fo-n* 0)
  (let ((p fmt))
    (declare (type u32 p))
    (loop
      (let ((c (mem-read 8 p)))
        (setq p (+ p 1))
        (cond
          ((= c 0) (return))
          ((/= c 37) (fo-put c))
          (t
           (let ((left 0) (zero 0) (plus 0) (space 0) (alt 0) (width 0) (prec #xFFFFFFFF) (len 0))
             (declare (type u32 left zero plus space alt width prec len))
             (loop (case (mem-read 8 p)
                     (45 (setq left 1)) (48 (setq zero 1)) (43 (setq plus 1)) (32 (setq space 1)) (35 (setq alt 1))
                     (t (return)))
                   (setq p (+ p 1)))
             (if (= (mem-read 8 p) 42)
                 (let ((w (fo-arg32))) (setq p (+ p 1)) (if (logbitp 31 w) (setq left 1 width (wrap 32 (- w))) (setq width w)))
                 (loop while (and (>= (mem-read 8 p) 48) (<= (mem-read 8 p) 57))
                       do (setq width (+ (* width 10) (- (mem-read 8 p) 48)) p (+ p 1))))
             (when (= (mem-read 8 p) 46)
               (setq p (+ p 1) prec 0)
               (if (= (mem-read 8 p) 42)
                   (let ((v (fo-arg32))) (setq p (+ p 1) prec (if (logbitp 31 v) #xFFFFFFFF v)))
                   (loop while (and (>= (mem-read 8 p) 48) (<= (mem-read 8 p) 57))
                         do (setq prec (+ (* prec 10) (- (mem-read 8 p) 48)) p (+ p 1)))))
             ;; length: 1 h, 2 hh, 3 l (32 bits here), 4 ll and j (64)
             (loop (case (mem-read 8 p)
                     (104 (setq len (if (= len 1) 2 1))) (108 (setq len (if (= len 3) 4 3))) (106 (setq len 4))
                     ((122 116 76) nil)
                     (t (return)))
                   (setq p (+ p 1)))
             (let ((k (mem-read 8 p)))
               (setq p (+ p 1))
               (case k
                 ((100 105)
                  (let* ((v (if (= len 4) (fo-arg64) (fo-arg32)))
                         (s (case len (4 (sext 64 v)) (1 (sext 16 v)) (2 (sext 8 v)) (t (sext 32 v)))))
                    (fo-number (wrap 64 (if (< s 0) (- s) s)) 10 0 (if (< s 0) 1 0) width prec left zero plus space 0)))
                 ((117 120 88 111)
                  (let ((v (if (= len 4) (fo-arg64) (case len (1 (wrap 16 (fo-arg32))) (2 (wrap 8 (fo-arg32))) (t (fo-arg32))))))
                    (fo-number v (case k (117 10) (111 8) (t 16)) (if (= k 88) 1 0) 0 width prec left zero 0 0 alt)))
                 (112 (fo-number (fo-arg32) 16 0 0 width prec left zero 0 0 1))
                 (99 (let ((ch (logand (fo-arg32) #xFF)) (pad (if (> width 1) (- width 1) 0)))
                       (unless (= left 1) (dotimes (i pad) (fo-put 32)))
                       (fo-put ch)
                       (when (= left 1) (dotimes (i pad) (fo-put 32)))))
                 (115 (let* ((s (fo-arg32)) (n (if (= s 0) 0 (cstr-len s (if (= prec #xFFFFFFFF) 4096 prec))))
                             (pad (if (> width n) (- width n) 0)))
                        (unless (= left 1) (dotimes (i pad) (fo-put 32)))
                        (if (= s 0)
                            (progn (fo-put 40) (fo-put 110) (fo-put 117) (fo-put 108) (fo-put 108) (fo-put 41))
                            (dotimes (i n) (fo-put (mem-read 8 (+ s i)))))
                        (when (= left 1) (dotimes (i pad) (fo-put 32)))))
                 ((102 70 101 69 103 71 97 65)
                  ;; a double: its bits, marked (no float formatting yet)
                  (let ((v (fo-arg64)))
                    (fo-put 60) (fo-put 102) (fo-put 58)
                    (fo-number v 16 0 0 16 #xFFFFFFFF 0 1 0 0 0)
                    (fo-put 62)))
                 (37 (fo-put 37))
                 (t (fo-put 37) (fo-put k)))))))))
    (when (and (/= *fo-dst* 0) (> *fo-cap* 0)) (mem-write 8 (+ *fo-dst* (min *fo-n* (- *fo-cap* 1))) 0))
    *fo-n*))

(defun va-from (k)
  "the variadic arguments after the K fixed ones in the core registers: R K..R3 written below the
   stack pointer, contiguous with the stacked ones -> where they start"
  (declare (type u32 k))
  (let ((sp (gr 13)))
    (loop for i from k below 4 do (mem-write 32 (- sp (* 4 (- 4 i))) (gr i) :le))
    (- sp (* 4 (- 4 k)))))

(defvhle "sceClibPrintf" (fmt)
  (setq *fo-dst* 0 *fo-cap* 0 *fo-va* (va-from 1))
  (format-out fmt))
(defvhle "sceClibSnprintf" (buf size fmt)
  (setq *fo-dst* buf *fo-cap* size *fo-va* (va-from 3))
  (format-out fmt))
(defvhle "sceClibVsnprintf" (buf size fmt list)
  (setq *fo-dst* buf *fo-cap* size *fo-va* list)
  (format-out fmt))
