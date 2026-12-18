;;;; pipe.lisp - named pipes: NtCreateNamedPipeFile's server end, NtOpenFile's client end, bytes between
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A pipe has a name (\??\pipe\..., as Wine's CreatePipe makes it: [WINESRC] dlls/kernelbase/sync.c,
;;;; CreatePipe), one instance and one ring of bytes in each direction. The server end reads what the client
;;;; end writes, and the other way. A read of an empty ring blocks while the other end is open (the call is
;;;; made again when bytes come or the end closes, thread.lisp), and gives STATUS_PIPE_BROKEN when the other
;;;; end is closed ([WINESRC] server/named_pipe.c, pipe_end_read). A write puts in what fits and blocks when
;;;; no byte fits. Gaps, refused: message mode, a second instance, the FSCTLs (peek, listen, wait) and the
;;;; pipe information classes; a client end opened before the server listens is connected at once.

(in-package :os.win32)

(defconstant +pipe-max+ 32)
(defconstant +pipe-name-max+ 96)        ; a pipe name's UTF-16 units; a longer name is refused
(defconstant +pipe-ring+ #x10000)       ; the bytes of each direction's ring
(defconstant +status-pipe-broken+ #xC000014B)             ; [WINESRC] include/ntstatus.h
(defconstant +status-instance-not-available+ #xC00000AB)  ; [WINESRC] include/ntstatus.h
(defconstant +status-pipe-not-available+ #xC00000AC)      ; [WINESRC] include/ntstatus.h
(defconstant +status-name-too-long+ #xC0000106)           ; [WINESRC] include/ntstatus.h

;; each pipe P: its name, which ends are open (bit 0 the server's, bit 1 the client's), and two rings:
;; ring 2P the bytes to the server (the client writes), ring 2P+1 the bytes to the client
(declaim (type (simple-array u8 (#.+pipe-max+)) *pipe-used* *pipe-open*)
         (type (simple-array u32 (#.+pipe-max+)) *pipe-nlen*)
         (type (simple-array u16 (#.(* +pipe-max+ +pipe-name-max+))) *pipe-name*)
         (type (simple-array u32 (#.(* 2 +pipe-max+))) *pipe-head* *pipe-fill*)
         (type (simple-array u8 (#.(* 2 +pipe-max+ +pipe-ring+))) *pipe-ring*))
(defparameter *pipe-used* (make-array +pipe-max+ :element-type 'u8 :initial-element 0))
(defparameter *pipe-open* (make-array +pipe-max+ :element-type 'u8 :initial-element 0))
(defparameter *pipe-nlen* (make-array +pipe-max+ :element-type 'u32 :initial-element 0))
(defparameter *pipe-name* (make-array (* +pipe-max+ +pipe-name-max+) :element-type 'u16 :initial-element 0))
(defparameter *pipe-head* (make-array (* 2 +pipe-max+) :element-type 'u32 :initial-element 0))
(defparameter *pipe-fill* (make-array (* 2 +pipe-max+) :element-type 'u32 :initial-element 0))
(defparameter *pipe-ring* (make-array (* 2 +pipe-max+ +pipe-ring+) :element-type 'u8 :initial-element 0))

(defun pipe-reset ()
  "no pipe (a boot)"
  (dotimes (p +pipe-max+) (setf (aref *pipe-used* p) 0 (aref *pipe-open* p) 0))
  nil)

(defun pipe-name-p (oa)
  "1 when the name of OBJECT_ATTRIBUTES OA is a pipe's: \\??\\pipe\\..., no root directory"
  (declare (type u64 oa))
  (let ((name (oa-name oa)))
    (if (and (/= name 0) (= (oa-root oa) 0) (> (ustr-len name) 18)
             (wstr-literal-ieq (ustr-buf name) 18 "\\??\\pipe\\"))
        1 0)))

(defun pipe-find (name)
  "the pipe whose name is the UNICODE_STRING at NAME (case ignored), +PIPE-MAX+ when none"
  (declare (type u64 name))
  (let ((r +pipe-max+) (units (ash (ustr-len name) -1)) (buf (ustr-buf name)))
    (declare (type u32 r units))
    (dotimes (p +pipe-max+)
      (when (and (= r +pipe-max+) (= (aref *pipe-used* p) 1) (= (aref *pipe-nlen* p) units))
        (let ((same 1))
          (declare (type u32 same))
          (dotimes (i units)
            (when (/= (wchar-lower (aref *pipe-name* (+ (* p +pipe-name-max+) i)))
                      (wchar-lower (mem-read 16 (+ buf (* 2 i)) :le)))
              (setq same 0)))
          (when (= same 1) (setq r p)))))
    r))

(defun pipe-create (handle-out access oa io)
  "NtCreateNamedPipeFile: the server end of a new pipe of OA's name, its handle at HANDLE-OUT -> the status.
   A name in use: STATUS_INSTANCE_NOT_AVAILABLE (one instance; [WINESRC] server/named_pipe.c,
   create_named_pipe: the instances at their maximum)"
  (declare (type u64 handle-out oa io) (type u32 access))
  (let ((st 0) (name (oa-name oa)) (p +pipe-max+) (h 0))
    (declare (type u32 st p) (type u64 h))
    (cond ((or (= name 0) (= (pipe-name-p oa) 0)) (setq st +status-object-name-invalid+))
          ((> (ash (ustr-len name) -1) +pipe-name-max+) (setq st +status-name-too-long+))
          ((< (pipe-find name) +pipe-max+) (setq st +status-instance-not-available+))
          (t
           (dotimes (k +pipe-max+) (when (and (= p +pipe-max+) (= (aref *pipe-used* k) 0)) (setq p k)))
           (if (= p +pipe-max+)
               (setq st +status-insufficient-resources+)
               (progn
                 (setq h (obj-new +obj-pipe+ (* 2 p) access))
                 (if (= h 0)
                     (setq st +status-insufficient-resources+)
                     (let ((units (ash (ustr-len name) -1)) (buf (ustr-buf name)))
                       (dotimes (i units)
                         (setf (aref *pipe-name* (+ (* p +pipe-name-max+) i)) (mem-read 16 (+ buf (* 2 i)) :le)))
                       (setf (aref *pipe-used* p) 1 (aref *pipe-open* p) 1 (aref *pipe-nlen* p) units
                             (aref *pipe-head* (* 2 p)) 0 (aref *pipe-fill* (* 2 p)) 0
                             (aref *pipe-head* (+ (* 2 p) 1)) 0 (aref *pipe-fill* (+ (* 2 p) 1)) 0)
                       (put-u64 handle-out h)))))))
    ;; FILE_CREATED ([WINESRC] include/winternl.h)
    (iosb-set io st (if (= st 0) 2 0))
    st))

(defun pipe-open (handle-out access oa io)
  "NtOpenFile of a pipe's name: its client end, its handle at HANDLE-OUT -> the status. No pipe of the name:
   STATUS_OBJECT_NAME_NOT_FOUND; its client end open already: STATUS_PIPE_NOT_AVAILABLE ([WINESRC]
   server/named_pipe.c, named_pipe_open_file: no listening instance)"
  (declare (type u64 handle-out oa io) (type u32 access))
  (let* ((p (pipe-find (oa-name oa))) (st 0) (h 0))
    (declare (type u32 p st) (type u64 h))
    (cond ((= p +pipe-max+) (setq st +status-object-name-not-found+))
          ((/= (logand (aref *pipe-open* p) 2) 0) (setq st +status-pipe-not-available+))
          (t (setq h (obj-new +obj-pipe+ (+ (* 2 p) 1) access))
             (if (= h 0)
                 (setq st +status-insufficient-resources+)
                 (progn (setf (aref *pipe-open* p) (logior (aref *pipe-open* p) 2))
                        (put-u64 handle-out h)))))
    ;; FILE_OPENED
    (iosb-set io st (if (= st 0) 1 0))
    st))

(defun pipe-release (payload)
  "the pipe end PAYLOAD (2P the server's, 2P+1 the client's) has no handle: closed; a pipe with no end open is
   free. The threads that wait on it make their calls again (a read of a closed pipe: STATUS_PIPE_BROKEN)"
  (declare (type u32 payload))
  (let ((p (ash payload -1)))
    (when (< p +pipe-max+)
      (setf (aref *pipe-open* p) (logand (aref *pipe-open* p) (lognot (ash 1 (logand payload 1)))))
      (when (= (aref *pipe-open* p) 0) (setf (aref *pipe-used* p) 0))
      (thread-wake +wait-pipe+ p)))
  nil)

(defun pipe-io (handle event io buf len write)
  "NtReadFile (WRITE 0) or NtWriteFile (WRITE 1) on a pipe end's HANDLE: IO's status and information set,
   EVENT signalled -> the status. The end reads ring 2P+END and writes the other one"
  (declare (type u64 handle event io buf) (type u32 len write))
  (let* ((e (obj-payload handle)) (p (ash e -1)) (other (logxor (logand e 1) 1))
         (ring (if (= write 1) (logxor e 1) e))
         (st 0) (moved 0))
    (declare (type u32 e p other ring st moved))
    (let ((head (aref *pipe-head* ring)) (fill (aref *pipe-fill* ring)) (base (* ring +pipe-ring+)))
      (declare (type u32 head fill base))
      (cond ((= (logand (aref *pipe-open* p) (ash 1 other)) 0)
             ;; the other end is closed: a write has no reader; a read has the bytes left, then the break
             (if (and (= write 0) (> fill 0) (> len 0))
                 (setq moved (min len fill))
                 (setq st +status-pipe-broken+)))
            ((= len 0) nil)
            ((= write 1) (setq moved (min len (- +pipe-ring+ fill))))
            (t (setq moved (min len fill))))
      (when (and (= st 0) (= moved 0) (> len 0))
        ;; nothing to read or no room: wait for the other end (the call is made again)
        (if (= (thread-block +wait-pipe+ p 0) 1)
            (setq st +status-pending+)
            (setq st +status-pipe-broken+)))
      (when (and (= st 0) (> moved 0))
        (if (= write 1)
            (dotimes (i moved)
              (setf (aref *pipe-ring* (+ base (mod (+ head fill i) +pipe-ring+))) (mem-read 8 (+ buf i))))
            (progn
              (dotimes (i moved)
                (mem-write 8 (+ buf i) (aref *pipe-ring* (+ base (mod (+ head i) +pipe-ring+)))))
              (setf (aref *pipe-head* ring) (mod (+ head moved) +pipe-ring+))))
        (setf (aref *pipe-fill* ring) (if (= write 1) (+ fill moved) (- fill moved)))
        (thread-wake +wait-pipe+ p)))
    (unless (= st +status-pending+)
      (iosb-set io st moved)
      (when (= st 0) (file-signal event)))
    st))
