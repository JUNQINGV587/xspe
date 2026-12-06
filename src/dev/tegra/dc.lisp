;;;; dc.lisp - Tegra's display controller (DC): windows A-D on assembly and active registers, scanned out each frame.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A scanout (src/dev/fb) with Tegra's registers, as [HEKATE]
;;;; bdk/display/di.h and di.c use them (the T210 TRM "Display Controller",
;;;; not read here: *unverified* beyond that use). Registers are numbered
;;;; by word (byte offset / 4):
;;;;
;;;;   032h DISPLAY_COMMAND: the mode (6:5): stop, continuous (C_DISPLAY),
;;;;        on demand (NC_DISPLAY)
;;;;   037h INT_STATUS (write one to clear): FRAME_END (1), V_BLANK (2), set
;;;;        at each frame whatever the mask (a driver polls them)
;;;;   039h INT_ENABLE: the bits that raise the interrupt line
;;;;   041h STATE_CONTROL: GENERAL_ACT_REQ (0), WIN_A-D_ACT_REQ (1-4): a
;;;;        window's assembly registers become its active ones; the
;;;;        requests clear themselves (here at once, not at the next frame)
;;;;   042h DISPLAY_WINDOW_HEADER: the windows (A-D, bits 4-7) that the
;;;;        window registers 700h-8FFh write to and (the first) read from
;;;;   700h WIN_OPTIONS: WIN_ENABLE (30); 703h COLOR_DEPTH; 705h SIZE: V
;;;;        (28:16), H (12:0); 70Ah LINE_STRIDE (15:0); 800h
;;;;        WINBUF_START_ADDR; 806h, 808h WINBUF_ADDR_H_OFFSET, _V_OFFSET
;;;;
;;;; Window A is the scanout: while the display runs continuously and the
;;;; window is enabled, its active registers give the surface. Its depths:
;;;; B8G8R8A8 (0Ch) is the word A:R:G:B (bytes B, G, R, A), R8G8B8A8 (0Dh)
;;;; A:B:G:R, B5G6R5 (06h) 5:6:5 (the component order is [HEKATE]'s
;;;; framebuffer's: *unverified* against the TRM); any other depth shows
;;;; nothing, refused once. The machine ends each frame (TDC-FRAME).
;;;;
;;;; The DC is a client of the MC's SMMU (its ASID register MC_SMMU_DC_ASID,
;;;; 240h: [AMS] tegra_mc.hpp; Horizon's kernel attaches DeviceName_Dc to
;;;; it, kern_k_device_page_table.cpp): WINBUF_START_ADDR is a device
;;;; address while the SMMU translates the client. As the hardware does,
;;;; each fetch of a pixel (TDC-FETCH) goes through the SMMU's tables as
;;;; they are at that time. The maintainer chose: describe the fetch, and
;;;; let the transpiler derive the cheap form (a translation per 4 KiB
;;;; page, not per pixel). ctil does not derive it yet: the gap is said in
;;;; src/sys/nx/README.md ("The lle mode"), with its measured cost.

(in-package :dev.tegra)

(defconstant +dc-win-words+ #x200)       ; registers 700h-8FFh of a window

(defstruct (tegra-dc (:include fb) (:conc-name tdc-))
  (asm (make-array (* 4 #x200) :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (2048)))       ; each window's assembly registers
  (act (make-array (* 4 #x200) :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (2048))))      ; and its active ones

(defmacro tdc-r (d n) `(dev-reg ,d (* 4 ,n)))

(defun tdc-window-reg-p (n) (declare (type u32 n)) (and (>= n #x700) (< n #x900)))

(defun tdc-first-window (d)
  "the first window the header selects, 0 (A) when none"
  (declare (type tegra-dc d))
  (let ((h (ldb (byte 4 4) (tdc-r d #x42))))
    (cond ((logbitp 0 h) 0) ((logbitp 1 h) 1) ((logbitp 2 h) 2) ((logbitp 3 h) 3) (t 0))))

(defun tdc-active (d w n)
  "window W's active register N"
  (declare (type tegra-dc d) (type u32 w n))
  (aref (tdc-act d) (+ (* w +dc-win-words+) (- n #x700))))

(defun tdc-depth-format (depth)
  (declare (type u32 depth))
  (cond ((= depth #x0C) +fb-argb8888+)
        ((= depth #x0D) +fb-abgr8888+)
        ((= depth #x06) +fb-rgb565+)
        (t 0)))

(defun tdc-scanout (d)
  "the surface from window A's active registers"
  (declare (type tegra-dc d))
  (let* ((size (tdc-active d 0 #x705)) (stride (ldb (byte 16 0) (tdc-active d 0 #x70A)))
         (depth (ldb (byte 7 0) (tdc-active d 0 #x703))) (fmt (tdc-depth-format depth)))
    (when (and (= fmt 0) (logbitp 30 (tdc-active d 0 #x700)))
      (dev-refuse d 0 "tegra dc: a colour depth other than B8G8R8A8, R8G8B8A8, B5G6R5 is not shown"))
    (setf (fb-addr d) (+ (tdc-active d 0 #x800) (tdc-active d 0 #x806) (* stride (tdc-active d 0 #x808)))
          (fb-width d) (ldb (byte 13 0) size)
          (fb-height d) (ldb (byte 13 16) size)
          (fb-stride d) stride
          (fb-format d) fmt
          (fb-enabled d) (if (and (logbitp 30 (tdc-active d 0 #x700)) (= (ldb (byte 2 5) (tdc-r d #x32)) 1)) 1 0)))
  nil)

(defun tdc-update-irq (d)
  (declare (type tegra-dc d))
  (setf (dev-irq d) (if (/= 0 (logand (tdc-r d #x37) (tdc-r d #x39))) 1 0))
  nil)

(defun tdc-read (d off)
  (declare (type tegra-dc d) (type u32 off))
  (let ((n (ash off -2)))
    (if (tdc-window-reg-p n)
        (aref (tdc-asm d) (+ (* (tdc-first-window d) +dc-win-words+) (- n #x700)))
        (dev-read d off))))

(defun tdc-write (d off v mask)
  (declare (type tegra-dc d) (type u32 off v mask))
  (let ((n (ash off -2)))
    (cond ((tdc-window-reg-p n)
           (let ((h (ldb (byte 4 4) (tdc-r d #x42))))
             (dotimes (w 4)
               (when (logbitp w h)
                 (let ((i (+ (* w +dc-win-words+) (- n #x700))))
                   (setf (aref (tdc-asm d) i) (dev-merge (aref (tdc-asm d) i) v mask)))))))
          ((= n #x37) (dev-w1c d off v mask) (tdc-update-irq d))
          ((= n #x41)
           (let ((w (dev-merge 0 v mask)))
             (dotimes (k 4)
               (when (logbitp (+ k 1) w)
                 (dotimes (i +dc-win-words+)
                   (setf (aref (tdc-act d) (+ (* k +dc-win-words+) i)) (aref (tdc-asm d) (+ (* k +dc-win-words+) i))))))
             ;; the requests are taken at once: they read 0, the update bits stay
             (setf (tdc-r d #x41) (logand w (lognot #x9F)))
             (tdc-scanout d)))
          (t (dev-store d off v mask)
             (when (or (= n #x32) (= n #x39)) (tdc-scanout d) (tdc-update-irq d)))))
  nil)

(defun tdc-frame (d)
  "a frame's end: counted while the display runs, FRAME_END and V_BLANK latched"
  (declare (type tegra-dc d))
  (when (/= (ldb (byte 2 5) (tdc-r d #x32)) 0)
    (setf (fb-frames d) (+ (fb-frames d) 1))
    (setf (tdc-r d #x37) (logior (tdc-r d #x37) #x6))
    (tdc-update-irq d))
  nil)

(defconstant +dc-asid-reg+ #x240)         ; MC_SMMU_DC_ASID

(defun tdc-fetch (d m off)
  "the pixel at byte OFF of window A's surface, as the DC fetches it: the device address through the SMMU of M
   (the DC's client), the pixel as A:R:G:B"
  (declare (type tegra-dc d) (type tegra-mc m) (type u64 off))
  (fb-rgba (fb-format d) (tmc-translate m +dc-asid-reg+ (+ (fb-addr d) off))))

(defun tdc-hash (d m)
  "FB-HASH of the surface as the DC fetches it (TDC-FETCH); 0 when nothing is shown"
  (declare (type tegra-dc d) (type tegra-mc m))
  (if (not (fb-shown-p d))
      0
      (let ((h #x811C9DC5) (bpp (fb-bpp (fb-format d))))
        (declare (type u32 h))
        (dotimes (y (fb-height d))
          (dotimes (x (fb-width d))
            (setq h (fb-hash-pixel h (tdc-fetch d m (+ (* y (fb-stride d)) (* x bpp)))))))
        h)))
