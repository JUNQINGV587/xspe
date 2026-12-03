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
;;;; *), and the h l ll z j t length modifiers; %f %F %e %E %g %G %a %A of a
;;;; double as C99 7.19.6.1 says, exactly: the double m 2^e is the decimal
;;;; m 5^-e / 10^-e (or the integer m 2^e), its every digit made with a big
;;;; integer, then rounded to the precision at that digit, ties to even (the
;;;; rounding of the default mode); infinities and NaNs as inf and nan.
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

;;; ---- doubles: the exact decimal digits ------------------------------------------------------------

(declaim (type (simple-array u32 (96)) *bn*) (type u32 *bn-n*)
         (type (simple-array u8 (1200)) *fd*) (type (simple-array u8 (1500)) *fo-body*)
         (type (signed-byte 32) *fd-n* *fd-point*) (type u32 *fo-blen*))
(defparameter *bn* (make-array 96 :element-type 'u32 :initial-element 0))   ; a big integer, 32 bits a limb, low first
(defparameter *bn-n* 0)
(defparameter *fd* (make-array 1200 :element-type 'u8 :initial-element 0))  ; decimal digits (0-9), the first the top
(defparameter *fd-n* 0)
(defparameter *fd-point* 0)        ; the digits before the decimal point
(defparameter *fo-body* (make-array 1500 :element-type 'u8 :initial-element 0))
(defparameter *fo-blen* 0)

(defun bn-mul (k)
  "*BN* times K"
  (declare (type u32 k))
  (let ((carry 0))
    (declare (type u64 carry))
    (dotimes (i *bn-n*)
      (let ((v (+ (* (aref *bn* i) k) carry)))
        (setf (aref *bn* i) (wrap 32 v))
        (setq carry (ash v -32))))
    (when (and (/= carry 0) (< *bn-n* 96))
      (setf (aref *bn* *bn-n*) (wrap 32 carry))
      (setq *bn-n* (+ *bn-n* 1))))
  nil)

(defun bn-div (d)
  "*BN* divided by D -> the remainder"
  (declare (type u32 d))
  (let ((r 0))
    (declare (type u64 r))
    (dotimes (j *bn-n*)
      (let* ((i (- *bn-n* j 1)) (v (logior (ash r 32) (aref *bn* i))))
        (setf (aref *bn* i) (wrap 32 (floor v d)))
        (setq r (mod v d))))
    (loop while (and (> *bn-n* 0) (= (aref *bn* (- *bn-n* 1)) 0)) do (setq *bn-n* (- *bn-n* 1)))
    (wrap 32 r)))

(defun fd-digits (bits)
  "the exact decimal digits of the finite double BITS' magnitude into *FD*, *FD-POINT* of them before
   the point (at least one)"
  (declare (type u64 bits))
  (let* ((be (ldb (byte 11 52) bits)) (m (logior (ldb (byte 52 0) bits) (if (= be 0) 0 (ash 1 52))))
         (e (- (if (= be 0) 1 be) 1075)) (k (if (< e 0) (- e) 0)))
    (declare (type (signed-byte 32) e k))
    (setf (aref *bn* 0) (wrap 32 m) (aref *bn* 1) (wrap 32 (ash m -32)))
    (setq *bn-n* 2)
    (if (< e 0)
        (let ((left k))
          (declare (type (signed-byte 32) left))
          (loop while (>= left 13) do (bn-mul 1220703125) (setq left (- left 13)))   ; 5^13
          (dotimes (i left) (bn-mul 5)))
        (let ((left e))
          (declare (type (signed-byte 32) left))
          (loop while (>= left 31) do (bn-mul #x80000000) (setq left (- left 31)))
          (bn-mul (ash 1 left))))
    (loop while (and (> *bn-n* 0) (= (aref *bn* (- *bn-n* 1)) 0)) do (setq *bn-n* (- *bn-n* 1)))
    ;; the digits from the bottom, nine at a time, then turned round
    (let ((n 0))
      (declare (type (signed-byte 32) n))
      (loop (let ((r (bn-div 1000000000)))
              (dotimes (i 9) (setf (aref *fd* n) (mod r 10)) (setq r (floor r 10) n (+ n 1)))
              (when (= *bn-n* 0) (return))))
      ;; at least one digit before the point
      (loop while (< n (+ k 1)) do (setf (aref *fd* n) 0) (setq n (+ n 1)))
      (loop while (and (> n (+ k 1)) (= (aref *fd* (- n 1)) 0)) do (setq n (- n 1)))
      (dotimes (i (floor n 2))
        (let ((x (aref *fd* i))) (setf (aref *fd* i) (aref *fd* (- n i 1)) (aref *fd* (- n i 1)) x)))
      (setq *fd-n* n *fd-point* (- n k))))
  nil)

(defun fd-round (keep)
  "round *FD* to its first KEEP digits (KEEP may pass its end: zeros), ties to even; a carry out of the
   first digit adds one before it (the point moves)"
  (declare (type (signed-byte 32) keep))
  (if (>= keep *fd-n*)
      (progn (loop while (< *fd-n* (min keep 1199)) do (setf (aref *fd* *fd-n*) 0) (setq *fd-n* (+ *fd-n* 1))) nil)
      (let ((up 0))
        (declare (type u32 up))
        (when (>= keep 0)
          (let ((d (aref *fd* keep)) (rest 0))
            (declare (type u32 rest))
            (loop for i from (+ keep 1) below *fd-n* do (when (/= (aref *fd* i) 0) (setq rest 1)))
            (setq up (cond ((> d 5) 1) ((< d 5) 0) ((= rest 1) 1)
                           ((= keep 0) 0) ((logbitp 0 (aref *fd* (- keep 1))) 1) (t 0)))))
        (setq *fd-n* (max keep 0))
        (when (= up 1)
          (let ((i (- keep 1)) (carry 1))
            (declare (type (signed-byte 32) i) (type u32 carry))
            (loop while (and (= carry 1) (>= i 0)) do
              (if (= (aref *fd* i) 9) (progn (setf (aref *fd* i) 0) (setq i (- i 1)))
                  (progn (setf (aref *fd* i) (+ (aref *fd* i) 1)) (setq carry 0))))
            (when (= carry 1)
              (loop for j from *fd-n* downto 1 do (setf (aref *fd* j) (aref *fd* (- j 1))))
              (setf (aref *fd* 0) 1)
              (setq *fd-n* (+ *fd-n* 1) *fd-point* (+ *fd-point* 1)))))
        nil)))

(defun fb-put (c) (declare (type u32 c)) (when (< *fo-blen* 1500) (setf (aref *fo-body* *fo-blen*) c) (setq *fo-blen* (+ *fo-blen* 1))) nil)
(defun fd-at (i) (declare (type (signed-byte 32) i)) (if (and (>= i 0) (< i *fd-n*)) (+ 48 (aref *fd* i)) 48))

(defun ff-fixed (prec alt)
  "*FD* (rounded) as ddd.ddd with PREC digits after the point, into the body"
  (declare (type u32 prec alt))
  (dotimes (i (max *fd-point* 1)) (fb-put (if (<= *fd-point* 0) 48 (fd-at i))))
  (when (or (> prec 0) (= alt 1)) (fb-put 46))
  (dotimes (i prec) (fb-put (fd-at (+ *fd-point* i))))
  nil)

(defun ff-first ()
  "the first nonzero digit of *FD*, or -1 for zero"
  (let ((f -1))
    (declare (type (signed-byte 32) f))
    (dotimes (i *fd-n*) (when (and (< f 0) (/= (aref *fd* i) 0)) (setq f i)))
    f))

(defun ff-exp (prec alt upper x)
  "*FD* (rounded to PREC + 1 digits from its first nonzero one) as d.ddde+XX, its exponent X"
  (declare (type u32 prec alt upper) (type (signed-byte 32) x))
  (let ((f (max 0 (ff-first))))
    (fb-put (fd-at f))
    (when (or (> prec 0) (= alt 1)) (fb-put 46))
    (dotimes (i prec) (fb-put (fd-at (+ f 1 i))))
    (fb-put (if (= upper 1) 69 101))
    (fb-put (if (< x 0) 45 43))
    (let ((a (abs x)))
      (when (< a 10) (fb-put 48))
      (when (>= a 100) (fb-put (+ 48 (floor a 100))))
      (when (>= a 10) (fb-put (+ 48 (mod (floor a 10) 10))))
      (fb-put (+ 48 (mod a 10)))))
  nil)

(defun ff-e-round (prec)
  "round *FD* to PREC + 1 significant digits -> the decimal exponent of the first"
  (declare (type u32 prec))
  (let ((f (ff-first)))
    (if (< f 0)
        0
        (progn (fd-round (+ f prec 1))
               (let ((g (ff-first))) (- *fd-point* g 1))))))

(defun ff-strip (alt)
  "%g: the trailing zeros of the fraction dropped, and the point with them, unless ALT"
  (declare (type u32 alt))
  (unless (= alt 1)
    (let ((dot *fo-blen*) (end *fo-blen*))
      (declare (type u32 dot end))
      (dotimes (i *fo-blen*) (when (= (aref *fo-body* i) 46) (setq dot i)))
      ;; the exponent's part, if any, stays
      (dotimes (i *fo-blen*) (when (and (= end *fo-blen*) (or (= (aref *fo-body* i) 101) (= (aref *fo-body* i) 69))) (setq end i)))
      (when (< dot end)
        (let ((last end))
          (declare (type u32 last))
          (loop while (and (> last (+ dot 1)) (= (aref *fo-body* (- last 1)) 48)) do (setq last (- last 1)))
          (when (= last (+ dot 1)) (setq last dot))
          (let ((cut (- end last)))
            (when (> cut 0)
              (loop for i from end below *fo-blen* do (setf (aref *fo-body* (- i cut)) (aref *fo-body* i)))
              (setq *fo-blen* (- *fo-blen* cut))))))))
  nil)

(defun ff-hex (bits prec upper)
  "%a: 0x1.hhhp+d (0x0. for a subnormal), PREC hex digits (#xFFFFFFFF: as many as it needs), rounded
   ties to even"
  (declare (type u64 bits) (type u32 prec upper))
  (let* ((be (ldb (byte 11 52) bits)) (frac (ldb (byte 52 0) bits)) (lead (if (= be 0) 0 1))
         (x (if (and (= be 0) (= frac 0)) 0 (- (if (= be 0) 1 be) 1023))) (digits 13))
    (declare (type u64 frac) (type u32 lead digits) (type (signed-byte 32) x))
    (if (= prec #xFFFFFFFF)
        (loop while (and (> digits 0) (= (logand frac #xF) 0) (/= frac 0)) do (setq frac (ash frac -4) digits (- digits 1)))
        (when (< prec 13)
          (let* ((drop (* 4 (- 13 prec))) (rest (ldb (byte drop 0) frac)) (half (ash 1 (- drop 1))) (q (ash frac (- drop))))
            (declare (type u64 rest half q))
            (when (or (> rest half) (and (= rest half) (logbitp 0 q))) (setq q (+ q 1)))
            (when (logbitp (* 4 prec) q) (setq lead (+ lead 1) q (ldb (byte (* 4 prec) 0) q)))
            (setq frac q digits prec))))
    (when (and (= frac 0) (/= prec #xFFFFFFFF) (< prec 13)) (setq digits prec))
    (when (and (= frac 0) (= prec #xFFFFFFFF)) (setq digits 0))
    (fb-put 48) (fb-put (if (= upper 1) 88 120))
    (fb-put (+ 48 lead))
    (when (> (if (and (/= prec #xFFFFFFFF) (> prec 13)) prec digits) 0) (fb-put 46))
    (dotimes (i digits)
      (let ((d (ldb (byte 4 (* 4 (- digits i 1))) frac)))
        (fb-put (if (< d 10) (+ 48 d) (+ (if (= upper 1) 55 87) d)))))
    (when (and (/= prec #xFFFFFFFF) (> prec 13)) (dotimes (i (- prec 13)) (fb-put 48)))
    (fb-put (if (= upper 1) 80 112))
    (fb-put (if (< x 0) 45 43))
    (let ((a (abs x)) (n 0))
      (declare (type u32 n))
      (loop (setf (aref *fo-digits* n) (+ 48 (mod a 10))) (setq n (+ n 1) a (floor a 10)) (when (= a 0) (return)))
      (dotimes (i n) (fb-put (aref *fo-digits* (- n i 1))))))
  nil)

(defun fo-float (bits k width prec left zero plus space alt)
  "the double BITS by conversion K (f F e E g G a A), padded and signed as the flags say"
  (declare (type u64 bits) (type u32 k width prec left zero plus space alt))
  (let* ((neg (logbitp 63 bits)) (upper (if (or (= k 70) (= k 69) (= k 71) (= k 65)) 1 0))
         (be (ldb (byte 11 52) bits)) (finite (/= be 2047))
         (sign (cond (neg 45) ((= plus 1) 43) ((= space 1) 32) (t 0))))
    (setq *fo-blen* 0)
    (cond ((not finite)
           (if (= (ldb (byte 52 0) bits) 0)
               (if (= upper 1) (progn (fb-put 73) (fb-put 78) (fb-put 70)) (progn (fb-put 105) (fb-put 110) (fb-put 102)))
               (if (= upper 1) (progn (fb-put 78) (fb-put 65) (fb-put 78)) (progn (fb-put 110) (fb-put 97) (fb-put 110))))
           (setq zero 0))
          ((or (= k 97) (= k 65)) (ff-hex bits prec upper))
          (t
           (fd-digits bits)
           (let ((p (if (= prec #xFFFFFFFF) 6 prec)))
             (case k
               ((102 70) (fd-round (+ *fd-point* p)) (ff-fixed p alt))
               ((101 69) (ff-exp p alt upper (ff-e-round p)))
               (t (let* ((pg (max p 1)) (x (ff-e-round (- pg 1))))
                    (if (and (< x pg) (>= x -4))
                        (progn (fd-digits bits) (fd-round (+ *fd-point* (- pg 1 x))) (ff-fixed (wrap 32 (- pg 1 x)) alt))
                        (ff-exp (- pg 1) alt upper x))
                    (ff-strip alt)))))))
    (let* ((hex (or (= k 97) (= k 65))) (n (+ *fo-blen* (if (= sign 0) 0 1)))
           (pad (if (> width n) (- width n) 0)) (zpad (and (= zero 1) (= left 0))))
      (unless (or (= left 1) zpad) (dotimes (i pad) (fo-put 32)))
      (unless (= sign 0) (fo-put sign))
      (if (and zpad finite)
          (progn (when hex (fo-put (aref *fo-body* 0)) (fo-put (aref *fo-body* 1)))
                 (dotimes (i pad) (fo-put 48))
                 (loop for i from (if hex 2 0) below *fo-blen* do (fo-put (aref *fo-body* i))))
          (dotimes (i *fo-blen*) (fo-put (aref *fo-body* i))))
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
                  (fo-float (fo-arg64) k width prec left zero plus space alt))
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
