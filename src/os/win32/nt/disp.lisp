;;;; disp.lisp - the user-call dispatchers and the displays: NtUserCall* by code, the monitor and its display device, the SPI answers
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From Wine 27c3907d5438 (dlls/win32u: sysparams.c, window.c, class.c, cursoricon.c, driver.c, winstation.c; include/
;;;; ntuser.h, winuser.h, wingdi.h, winerror.h): facts only, the code is ours. The dispatchers take the codes of the
;;;; enumerations of include/ntuser.h (NtUserCallNoParam_*, NtUserCallOneParam_*, NtUserCallTwoParam_*, NtUserCallHwnd_*,
;;;; NtUserCallHwndParam_*), counted from 0 in the order of the enumeration. A code served here gives Wine's answer. A code
;;;; not served is said once, by its name and code, and gives Wine's failure (0; FALSE for the BOOL calls).
;;;;
;;;; The display is one monitor, handle 1, on the display device \\.\DISPLAY1, primary. Wine numbers the monitors from 1
;;;; (UlongToHandle(++monitor_count), sysparams.c): the handle is xspe's choice here. The monitor is host window 0's
;;;; logical size at the system DPI (win-size); GetPrimaryMonitorRect(0) gives the physical size (win-pixels), as Wine's
;;;; raw rectangle. Before host window 0 opens the size is 0, the rule of WND-SYSMETRIC (nt/wnd.lisp). The work area is the
;;;; whole screen: no taskbar is modelled (said). The monitor's enumeration needs the user callback
;;;; (NtUserCallEnumDisplayMonitor through KeUserModeCallback): not made; see DISP-ENUM-MONITORS.
;;;;
;;;; The registry is not read: the SPI and the metrics take the defaults of Wine's entries (the UINT_ENTRY, TWIPS_ENTRY,
;;;; BOOL_ENTRY ... of sysparams.c), as init_entry gives them with no registry value (said once: +DISP-G-REGISTRY+).
;;;; The fonts are GDI's: the metrics and the NONCLIENTMETRICS that need a font's text metrics are not made (said).

(in-package :os.win32)

;;; ---- the gaps, said once each (DISP-ONCE) ---------------------------------------------------------------------

;; the indices into *DISP-SAID*: a gap below 64, a call's code from 64, an SPI action from 256
(defconstant +disp-g-dialog+ 0)          ; GetDialogBaseUnits: the character size is GDI's
(defconstant +disp-g-input-time+ 1)      ; GetLastInputTime: the server's last input time is not kept here
(defconstant +disp-g-displaychange+ 2)   ; DisplayModeChanged: no WM_DISPLAYCHANGE is sent (the display is static)
(defconstant +disp-g-enum-callback+ 3)   ; EnumDisplayMonitors: the user callback is not made
(defconstant +disp-g-enum-dc+ 4)         ; EnumDisplayMonitors with a DC: the DC's clip box is GDI's
(defconstant +disp-g-screen+ 5)          ; no host window: the screen is 0
(defconstant +disp-g-font+ 6)            ; metrics that need a font's text metrics
(defconstant +disp-g-nonclient+ 7)       ; SPI_GETNONCLIENTMETRICS: the LOGFONTs are GDI's
(defconstant +disp-g-dev-strings+ 8)     ; EnumDisplayDevices: the adapter string, DeviceID and DeviceKey
(defconstant +disp-g-proc+ 9)            ; GetClassLongPtrA(GCLP_WNDPROC): the procedure is as stored
(defconstant +disp-g-class-extra+ 10)    ; GetClassLongPtr: the class's extra bytes are not kept
(defconstant +disp-g-taskbar+ 11)        ; the work area is the screen: no taskbar
(defconstant +disp-g-dpi+ 12)            ; the monitor's rectangle at a DPI other than the system's is not mapped
(defconstant +disp-g-atom+ 13)           ; NtUserGetAtomName: the server's atom table is not read
(defconstant +disp-g-cursor-cache+ 14)   ; NtUserFindExistingCursorIcon: the icon cache is empty here
(defconstant +disp-g-ime+ 15)            ; SetIMECompositionRect: the null driver's FALSE (no IME)
(defconstant +disp-g-registry+ 16)       ; the registry is not read: the entries' defaults
(defconstant +disp-g-atom-zero+ 17)      ; NtUserGetAtomName(0): STATUS_INVALID_PARAMETER is not kept

(defconstant +disp-said-n+ 512)

(defparameter *disp-said* (make-array 512 :element-type 'u8 :initial-element 0))
(defparameter *disp-startup* 0)          ; the startup info flags (NtUserModifyUserStartupInfoFlags)
(declaim (type (simple-array u8 (512)) *disp-said*)
         (type u32 *disp-startup*))

;; say ITEMS at level 0 the first time index K is asked for (*DISP-SAID*)
;; [WINESRC] dlls/win32u/sysparams.c, NtUserCallNoParam (the FIXME of an invalid code gives 0): the once-said gap is xspe's (as WND-GAP)
(defmacro disp-once (k &rest items)
  `(when (= (aref *disp-said* ,k) 0)
     (setf (aref *disp-said* ,k) 1)
     (say 0 ,@items)))

;; a code not served: said once by its function, name and code (the index: 64 + 32 * KIND + the code, KIND the
;; enumeration: 0 NoParam, 1 OneParam, 2 TwoParam, 3 Hwnd, 4 HwndParam), gives 0 (Wine's failure for an unknown code)
;; [WINESRC] dlls/win32u/sysparams.c, NtUserCallOneParam (the default: FIXME "invalid code", 0): the code is said once by name
(defmacro disp-unserved (kind fn code what)
  `(progn (disp-once (+ 64 (* ,kind 32) (min ,code 31))
                     "win32: " ,fn ": " ,what " (code " (udec ,code) ") is not made: 0")
          0))

;; [WINESRC] include/winuser.h (the defaults of the entries, sysparams.c: UINT_ENTRY, INT_ENTRY, BOOL_ENTRY, DWORD_ENTRY)
(defconstant +disp-minwidth+ 154)        ; MINWIDTH, UINT_ENTRY 154
(defconstant +disp-minhgap+ 0)           ; MINHORZGAP, UINT_ENTRY 0
(defconstant +disp-minvgap+ 0)           ; MINVERTGAP, UINT_ENTRY 0
(defconstant +disp-arw-hide+ 8)          ; MINARRANGE, UINT_ENTRY ARW_HIDE (winuser.h: ARW_HIDE 0x0008)
(defconstant +disp-keyboard-speed+ 31)   ; KEYBOARDSPEED, UINT_ENTRY 31
(defconstant +disp-keyboard-delay+ 1)    ; KEYBOARDDELAY, UINT_ENTRY 1
(defconstant +disp-screensave-timeout+ 300) ; SCREENSAVETIMEOUT, UINT_ENTRY 300
(defconstant +disp-grid+ 0)              ; GRIDGRANULARITY, UINT_ENTRY 0
(defconstant +disp-wheel-lines+ 3)       ; WHEELSCROLLLINES, UINT_ENTRY 3
(defconstant +disp-mouse-speed+ 10)      ; MOUSESPEED, UINT_ENTRY 10
(defconstant +disp-mouse-thr1+ 6)        ; MOUSETHRESHOLD1, INT_ENTRY 6
(defconstant +disp-mouse-thr2+ 10)       ; MOUSETHRESHOLD2, INT_ENTRY 10
(defconstant +disp-mouse-accel+ 1)       ; MOUSEACCELERATION, INT_ENTRY 1
(defconstant +disp-font-smoothing+ 2)    ; FONTSMOOTHING, UINT_ENTRY 2
(defconstant +disp-double-click+ 4)      ; DOUBLECLKWIDTH and HEIGHT, UINT_ENTRY 4 (mirrored)
(defconstant +disp-drag+ 4)              ; DRAGWIDTH and HEIGHT, UINT_ENTRY 4
(defconstant +disp-caret-width+ 1)       ; CARETWIDTH, DWORD_ENTRY 1
(defconstant +disp-cmouse-buttons+ 3)    ; SM_CMOUSEBUTTONS: constant 3 ([WINESRC] sysparams.c, get_system_metrics)

;; [WINESRC] include/winerror.h (facts)
(defconstant +disp-err-invalid-monitor+ 1461) ; ERROR_INVALID_MONITOR_HANDLE
(defconstant +disp-err-invalid-spi+ 1439)     ; ERROR_INVALID_SPI_VALUE

;; the monitor (xspe's handle 1; see the header) and the MONITORINFO and DISPLAY_DEVICEW layouts
(defconstant +disp-monitor+ 1)
(defconstant +disp-maxintatom+ #xC000)   ; MAXINTATOM ([WINESRC] include/winuser.h)

;; ---- the strings of the displays: UTF-16 units (the display's names, DISPLAY_DEVICEW's string) ---------------

;; "\\.\DISPLAY" in upper case, the prefix of a display device's name, compared without case (wcsnicmp, get_display_index)
(defparameter *disp-prefix* (make-array 11 :element-type 'u16 :initial-contents '(92 92 46 92 68 73 83 80 76 65 89)))
;; "\\.\DISPLAY1": the display device's name ([WINESRC] sysparams.c, NtUserEnumDisplayDevices)
(defparameter *disp-dev-name* (make-array 12 :element-type 'u16 :initial-contents '(92 92 46 92 68 73 83 80 76 65 89 49)))
;; "\\.\DISPLAY1\Monitor0": the monitor's name in DISPLAY_DEVICEW (NtUserEnumDisplayDevices, "%s\\Monitor%d")
(defparameter *disp-mon-name* (make-array 21 :element-type 'u16 :initial-contents
  '(92 92 46 92 68 73 83 80 76 65 89 49 92 77 111 110 105 116 111 114 48)))
;; "Generic Non-PnP Monitor": the monitor's DeviceString ([WINESRC] sysparams.c, NtUserEnumDisplayDevices)
(defparameter *disp-mon-str* (make-array 23 :element-type 'u16 :initial-contents
  '(71 101 110 101 114 105 99 32 78 111 110 45 80 110 80 32 77 111 110 105 116 111 114)))
(declaim (type (simple-array u16 (11)) *disp-prefix*)
         (type (simple-array u16 (12)) *disp-dev-name*)
         (type (simple-array u16 (21)) *disp-mon-name*)
         (type (simple-array u16 (23)) *disp-mon-str*))

;; a table of units written at AT, then the NUL ([WINESRC] sysparams.c, asciiz_to_unicode)
(defmacro disp-put-table (at table)
  `(let ((a ,at))
     (dotimes (i (length ,table)) (mem-write 16 (+ a (* 2 i)) (aref ,table i) :le))
     (mem-write 16 (+ a (* 2 (length ,table))) 0 :le)))

;;; ---- the arithmetic of the entries and the DPI --------------------------------------------------------------

;; [WINESRC] dlls/win32u/mapping.c, muldiv (the positive case: (a * b + c / 2) / c)
(defun disp-muldiv (a b c)
  "a * b / c, rounded half up, for the positive values used here (-1 when c is 0, as muldiv gives)"
  (if (= c 0) -1 (floor (+ (* a b) (floor c 2)) c)))

;; [WINESRC] dlls/win32u/sysparams.c, get_system_dpi (host window 0's DPI; USER_DEFAULT_SCREEN_DPI 96 with no window)
(defun disp-sysdpi ()
  "the system DPI: WND-DPI-HOST"
  (wnd-dpi-host))

;; [WINESRC] dlls/win32u/sysparams.c, map_to_dpi (a DPI of 0 is the system DPI; 96 is USER_DEFAULT_SCREEN_DPI)
(defun disp-mapdpi (v dpi)
  "V at DPI: muldiv(v, dpi, 96)"
  (disp-muldiv v (if (= dpi 0) (disp-sysdpi) dpi) 96))

;; [WINESRC] dlls/win32u/sysparams.c, get_twips_entry (negative: twips, 1440 to the inch; positive: map_to_dpi)
(defun disp-twips (v dpi)
  "an entry's dimension V (TWIPS_ENTRY) at DPI"
  (if (< v 0) (disp-muldiv (- v) dpi 1440) (disp-mapdpi v dpi)))

;; [WINESRC] dlls/win32u/sysparams.c, NtUserEnumDisplayMonitors, monitor_get_rect (no DPI mapping: said when not 96)
(defun disp-dpi-note ()
  "the monitor's rectangle is the logical size at the system DPI: a system DPI other than 96 is said (not mapped)"
  (when (/= (disp-sysdpi) 96)
    (disp-once +disp-g-dpi+ "win32: the monitor's rectangle is the logical size at the system DPI: no mapping to another DPI is made")))

;;; ---- the monitor: its size, its rectangles ------------------------------------------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, monitor_get_rect (the logical size; no window: 0, said)
(defun disp-size ()
  "host window 0's logical size as w | h << 16 (win-size), 0 before the window is open (said)"
  (if (= *wnd-host* +wnd-max+)
      (progn (disp-once +disp-g-screen+ "win32: no monitor model: the screen is host window 0's size, 0 before that window is open") 0)
      (host-win-get 0 win-size)))

;; [WINESRC] dlls/win32u/sysparams.c, monitor_get_rect (the monitor's logical width)
(defun disp-w () "the monitor's logical width" (ldb (byte 16 0) (disp-size)))
;; [WINESRC] dlls/win32u/sysparams.c, monitor_get_rect (the monitor's logical height)
(defun disp-h () "the monitor's logical height" (ldb (byte 16 16) (disp-size)))

;; [WINESRC] dlls/win32u/sysparams.c, get_primary_monitor_rect(0): the raw (physical) size, no DPI mapping (win-pixels)
(defun disp-pixels ()
  "host window 0's size in pixels as w | h << 16, 0 before the window is open (no message: see DISP-SIZE)"
  (if (= *wnd-host* +wnd-max+) 0 (host-win-get 0 win-pixels)))

;; [WINESRC] dlls/win32u/sysparams.c, monitor_get_rect (the monitor's rectangle: 0, 0, its size)
(defun disp-mon-rect-put (at)
  "the monitor's rectangle at AT (RECT, 32-bit fields): 0, 0, its logical size"
  (wnd-put-rect at 0 0 (disp-w) (disp-h)))

;; [WINESRC] dlls/win32u/sysparams.c, should_enumerate_monitor and get_monitor_from_rect (the monitor's rectangle meets
;; (L, TP, R, B) in a non-empty area: 1, else 0)
(defun disp-hits (l tp r b)
  "1 when the monitor's rectangle (0, 0, its size) meets (L, TP, R, B) in a non-empty area"
  (declare (type s32 l tp r b))
  (let ((x0 (max 0 l)) (y0 (max 0 tp)) (x1 (min (disp-w) r)) (y1 (min (disp-h) b)))
    (if (and (< x0 x1) (< y0 y1)) 1 0)))

;; the RECT at AT: one signed 32-bit field at OFF (0 left, 4 top, 8 right, 12 bottom)
;; [WINESRC] include/windef.h, RECT (four 32-bit fields: left, top, right, bottom)
(defun disp-rect-field (at off)
  "the RECT field at AT + OFF, signed 32-bit"
  (declare (type u64 at) (type u32 off))
  (sext 32 (mem-read 32 (+ at off) :le)))

;;; ---- the display device and its name -------------------------------------------------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, get_display_index (the index of "\\.\DISPLAYn": n, 0 when not that name)
(defun disp-upcase (u)
  "an ASCII letter in upper case (wcsnicmp's comparison of the prefix)"
  (declare (type u32 u))
  (if (and (>= u 97) (<= u 122)) (- u 32) u))

;; [WINESRC] dlls/win32u/sysparams.c, get_display_index and find_source_by_name (\\.\DISPLAYn, the index n)
(defun disp-name-index (us)
  "the display index n of the UNICODE_STRING US, \\.\DISPLAYn (at most 63 units read): 0 when it is not one"
  (declare (type u64 us))
  (let* ((n (min 63 (floor (ustr-len us) 2)))
         (buf (ustr-buf us))
         (ok 1) (v 0) (any 0) (bad 0))
    (declare (type u32 n ok any bad) (type u64 buf v))
    (dotimes (i 11)
      (when (/= (disp-upcase (mem-read 16 (+ buf (* 2 i)) :le)) (aref *disp-prefix* i)) (setq ok 0)))
    (when (= ok 1)
      (loop for j of-type u32 from 11 below n
            do (let ((u (mem-read 16 (+ buf (* 2 j)) :le)))
                 (declare (type u32 u))
                 (if (and (>= u 48) (<= u 57))
                     (setq v (+ (* v 10) (- u 48)) any 1)
                     (setq bad 1))))
      (when (and (= any 1) (= bad 0)) (return-from disp-name-index v)))
    0))

;;; ---- the display devices (NtUserEnumDisplayDevices) ----------------------------------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, NtUserEnumDisplayDevices (the display devices and the monitor of each: index 0 only)
(defun disp-enum-devices (device index info)
  "NtUserEnumDisplayDevices(device, index, info): the source (no device name) or the monitor of the source (its name);
   STATUS_SUCCESS when found, else STATUS_UNSUCCESSFUL. The DISPLAY_DEVICEW fields as their sizes (cb) allow"
  (declare (type u64 device info) (type u32 index))
  (let ((cb (if (= info 0) 0 (mem-read 32 info :le))))
    (declare (type u32 cb))
    (if (= cb 0)
        +status-unsuccessful+
        (let* ((empty (or (= device 0) (= (ustr-len device) 0)))
               (sidx (if empty 0 (disp-name-index device)))
               (found (if empty (= index 0) (and (= sidx 1) (= index 0))))
               (mon (if empty 0 1)))
          (declare (type u32 sidx mon))
          (cond
            ((not found) +status-unsuccessful+)
            (t
             ;; DeviceName [32] at 4: the monitor's or the display's name
             (when (>= cb 68)
               (if (= mon 1) (disp-put-table (+ info 4) *disp-mon-name*) (disp-put-table (+ info 4) *disp-dev-name*)))
             ;; DeviceString [128] at 68: the monitor's string; the adapter's (the GPU's name) is not read (said)
             (when (>= cb 324)
               (if (= mon 1)
                   (disp-put-table (+ info 68) *disp-mon-str*)
                   (progn (disp-once +disp-g-dev-strings+ "win32: EnumDisplayDevices: the adapter string, DeviceID and DeviceKey are not made (no GPU name, no PnP or registry model): empty")
                          (mem-write 16 (+ info 68) 0 :le))))
             ;; StateFlags at 324: the display is attached and primary (1 | 4); the monitor is attached and active (2 | 1)
             (when (>= cb 328)
               (mem-write 32 (+ info 324) (if (= mon 1) 3 5) :le))
             ;; DeviceID [128] at 328 and DeviceKey [128] at 584: not made (said), empty
             (when (>= cb 584)
               (disp-once +disp-g-dev-strings+ "win32: EnumDisplayDevices: the adapter string, DeviceID and DeviceKey are not made (no GPU name, no PnP or registry model): empty")
               (mem-write 16 (+ info 328) 0 :le))
             (when (>= cb 840)
               (mem-write 16 (+ info 584) 0 :le))
             0))))))

;;; ---- the monitor enumeration (NtUserEnumDisplayMonitors) and the monitor queries ---------------------------

;; [WINESRC] dlls/win32u/sysparams.c, NtUserEnumDisplayMonitors (the monitors that meet the rectangle are enumerated; with
;; none, TRUE; a callback that fails gives FALSE, the value Wine gives when KeUserModeCallback fails)
(defun disp-enum-monitors (hdc rect)
  "NtUserEnumDisplayMonitors(hdc, rect, proc): TRUE when no monitor meets the rectangle (or the rectangle is empty); the
   callback is not made, so a monitor that meets it gives FALSE (said). A DC's clip box is GDI's: FALSE (said)"
  (declare (type u64 hdc rect))
  (cond
    ((/= hdc 0)
     (disp-once +disp-g-enum-dc+ "win32: EnumDisplayMonitors with a DC: the DC's clip box is GDI's (not read): FALSE")
     0)
    ((= rect 0)
     (if (= (disp-hits -2147483648 -2147483648 2147483647 2147483647) 0)
         1
         (progn (disp-once +disp-g-enum-callback+ "win32: EnumDisplayMonitors: a monitor is enumerated, but the user callback (NtUserCallEnumDisplayMonitor) is not made: FALSE")
                0)))
    (t
     (let ((l (disp-rect-field rect 0)) (tp (disp-rect-field rect 4))
           (r (disp-rect-field rect 8)) (b (disp-rect-field rect 12)))
       (declare (type s32 l tp r b))
       (cond ((or (<= r l) (<= b tp)) 1)
             ((= (disp-hits l tp r b) 0) 1)
             (t (disp-once +disp-g-enum-callback+ "win32: EnumDisplayMonitors: a monitor is enumerated, but the user callback (NtUserCallEnumDisplayMonitor) is not made: FALSE")
                0))))))

;; [WINESRC] dlls/win32u/sysparams.c, get_monitor_info (MONITORINFO: cbSize 40 or MONITORINFOEXW 104; the rectangles; the
;; flags PRIMARY; szDevice of the EX form; an unknown handle is ERROR_INVALID_MONITOR_HANDLE)
(defun disp-monitor-info (handle info)
  "GetMonitorInfo(handle, info): TRUE with the monitor's rectangles, the flags and (EX) the device name"
  (declare (type u64 handle info))
  (if (= info 0)
      0
      (let ((cb (mem-read 32 info :le)))
        (declare (type u32 cb))
        (cond
          ((and (/= cb 40) (/= cb 104)) 0)
          ((/= handle +disp-monitor+) (wnd-err +disp-err-invalid-monitor+) 0)
          (t (disp-dpi-note)
             (disp-mon-rect-put (+ info 4))
             (disp-mon-rect-put (+ info 20))
             (mem-write 32 (+ info 36) 1 :le)
             (when (= cb 104) (disp-put-table (+ info 40) *disp-dev-name*))
             1)))))

;; [WINESRC] dlls/win32u/sysparams.c, monitor_from_rect (get_monitor_from_rect: an empty rectangle is 1x1; the intersecting
;; monitor; else the primary with MONITOR_DEFAULTTOPRIMARY (1), the nearest with MONITOR_DEFAULTTONEAREST (2); else 0)
(defun disp-monitor-of (l tp r b flags)
  "the monitor's handle for the rectangle L TP R B and FLAGS, 0 for none"
  (declare (type s32 l tp r b) (type u32 flags))
  (let* ((empty (or (<= r l) (<= b tp)))
         (rr (if empty (+ l 1) r))
         (rb (if empty (+ tp 1) b)))
    (declare (type s32 rr rb))
    (disp-dpi-note)
    (cond ((/= (disp-hits l tp rr rb) 0) +disp-monitor+)
          ((/= (logand flags 1) 0) +disp-monitor+)
          ((/= (logand flags 2) 0) +disp-monitor+)
          (t 0))))

(defun disp-monitor-from-rect (rect flags)
  "MonitorFromRect(rect, flags): the monitor's handle, 0 for none"
  (declare (type u64 rect) (type u32 flags))
  (if (= rect 0)
      0
      (disp-monitor-of (disp-rect-field rect 0) (disp-rect-field rect 4) (disp-rect-field rect 8)
                       (disp-rect-field rect 12) flags)))

;; [WINE1123] dlls/win32u/sysparams.c, monitor_from_window: the window's rectangle (as GetWindowRect gives it,
;; wnd-rect-of); no window: the primary for MONITOR_DEFAULTTOPRIMARY (1) or MONITOR_DEFAULTTONEAREST (2), else 0. A
;; minimised window's normal position is not kept (no minimised state: nt/wnd.lisp)
(defun disp-monitor-from-window (hwnd flags)
  (declare (type u64 hwnd) (type u32 flags))
  (let ((s (wnd-slot hwnd)))
    (declare (type u32 s))
    (if (= s +wnd-max+)
        (if (/= (logand flags 3) 0) (disp-monitor-of 0 0 1 1 flags) 0)
        (disp-monitor-of (aref *wn-left* s) (aref *wn-top* s) (aref *wn-right* s) (aref *wn-bottom* s) flags))))

;;; ---- the work area and the SPI answers (NtUserSystemParametersInfo) ------------------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, NtUserSystemParametersInfo (the get_entry of each action: a NULL pointer is FALSE)
(defun disp-put-u32 (at v)
  "a 32-bit value V at AT (a BOOL, a UINT or a DWORD): TRUE, or FALSE when AT is NULL"
  (declare (type u64 at) (type u64 v))
  (if (= at 0) 0 (progn (mem-write 32 at (ldb (byte 32 0) v) :le) 1)))

;; [WINESRC] dlls/win32u/sysparams.c, SPI_GETMOUSE (three INTs: the thresholds and the acceleration)
(defun disp-mouse-put (at)
  "SPI_GETMOUSE: thresholds 6 and 10, acceleration 1 (INT_ENTRY defaults)"
  (declare (type u64 at))
  (if (= at 0)
      0
      (progn (mem-write 32 at +disp-mouse-thr1+ :le)
             (mem-write 32 (+ at 4) +disp-mouse-thr2+ :le)
             (mem-write 32 (+ at 8) +disp-mouse-accel+ :le)
             1)))

;; [WINESRC] dlls/win32u/sysparams.c, SPI_GETMINIMIZEDMETRICS (cbSize 20: iWidth, iHorzGap, iVertGap, iArrange)
(defun disp-minimized-put (at)
  "SPI_GETMINIMIZEDMETRICS at AT: cbSize must be 20 (else FALSE); the entries' values, iArrange masked with 0Fh"
  (declare (type u64 at))
  (if (or (= at 0) (/= (mem-read 32 at :le) 20))
      0
      (progn (mem-write 32 (+ at 4) (max 0 +disp-minwidth+) :le)
             (mem-write 32 (+ at 8) (max 0 +disp-minhgap+) :le)
             (mem-write 32 (+ at 12) (max 0 +disp-minvgap+) :le)
             (mem-write 32 (+ at 16) (logand +disp-arw-hide+ #x0F) :le)
             1)))

;; [WINESRC] dlls/win32u/sysparams.c, SPI_GETWORKAREA (the primary monitor's rcWork: the whole screen here, said)
(defun disp-workarea-put (at)
  "SPI_GETWORKAREA at AT: the monitor's rectangle (no taskbar model: said)"
  (declare (type u64 at))
  (if (= at 0)
      0
      (progn (disp-once +disp-g-taskbar+ "win32: SystemParametersInfo: the work area is the whole screen (no taskbar or appbar is modelled)")
             (disp-mon-rect-put at)
             1)))

;; [WINESRC] dlls/win32u/sysparams.c, NtUserSystemParametersInfo (the actions of the GET entries served; the others said)
(defun disp-spi (action ptr)
  "NtUserSystemParametersInfo(action, ptr) for the GET actions whose entries have defaults here; a SET action, or an action
   not served, is said once and gives FALSE with ERROR_INVALID_SPI_VALUE (Wine's WINE_SPI_FIXME path)"
  (declare (type u32 action) (type u64 ptr))
  (disp-once +disp-g-registry+ "win32: the registry is not read: SystemParametersInfo and the metrics give the entries' defaults")
  (case action
    (1 (disp-put-u32 ptr 1))                                         ; SPI_GETBEEP: BEEP_ENTRY TRUE
    (3 (disp-mouse-put ptr))                                         ; SPI_GETMOUSE
    (5 (disp-put-u32 ptr (max 1 (disp-twips -15 (disp-sysdpi)))))   ; SPI_GETBORDER: BORDER_ENTRY -15 twips
    (10 (disp-put-u32 ptr +disp-keyboard-speed+))                    ; SPI_GETKEYBOARDSPEED
    (14 (disp-put-u32 ptr +disp-screensave-timeout+))                ; SPI_GETSCREENSAVETIMEOUT
    (16 (disp-put-u32 ptr 1))                                        ; SPI_GETSCREENSAVEACTIVE: TRUE
    (18 (disp-put-u32 ptr +disp-grid+))                              ; SPI_GETGRIDGRANULARITY
    (22 (disp-put-u32 ptr +disp-keyboard-delay+))                    ; SPI_GETKEYBOARDDELAY
    (25 (disp-put-u32 ptr 1))                                        ; SPI_GETICONTITLEWRAP: TRUE
    (27 (disp-put-u32 ptr 0))                                        ; SPI_GETMENUDROPALIGNMENT: 0
    (38 (disp-put-u32 ptr 0))                                        ; SPI_GETDRAGFULLWINDOWS: FALSE
    (41 (if (= ptr 0)                                                ; SPI_GETNONCLIENTMETRICS: the fonts are GDI's
            0
            (progn (disp-once +disp-g-nonclient+ "win32: SystemParametersInfo: SPI_GETNONCLIENTMETRICS needs the LOGFONT entries (GDI, not made): FALSE")
                   (wnd-err +wnd-err-call-not-implemented+)
                   0)))
    (43 (disp-minimized-put ptr))                                    ; SPI_GETMINIMIZEDMETRICS
    (48 (disp-workarea-put ptr))                                     ; SPI_GETWORKAREA
    (56 (disp-put-u32 ptr 0))                                        ; SPI_GETSHOWSOUNDS: FALSE
    (74 (disp-put-u32 ptr (if (/= +disp-font-smoothing+ 0) 1 0)))    ; SPI_GETFONTSMOOTHING: the value is not 0
    (104 (disp-put-u32 ptr +disp-wheel-lines+))                      ; SPI_GETWHEELSCROLLLINES
    (112 (disp-put-u32 ptr +disp-mouse-speed+))                      ; SPI_GETMOUSESPEED
    (114 (disp-put-u32 ptr 0))                                       ; SPI_GETSCREENSAVERRUNNING: FALSE
    (#x1000 (disp-put-u32 ptr 0))                                    ; SPI_GETACTIVEWINDOWTRACKING: 0
    (#x2000 (disp-put-u32 ptr 0))                                    ; SPI_GETFOREGROUNDLOCKTIMEOUT: 0
    (#x2006 (disp-put-u32 ptr +disp-caret-width+))                   ; SPI_GETCARETWIDTH: 1
    (t (progn (disp-once (+ 256 (min action 255))
                         "win32: NtUserSystemParametersInfo: action " (udec action) " is not made: FALSE")
              (wnd-err +disp-err-invalid-spi+)
              0))))

;;; ---- the metrics (get_system_metrics and get_system_metrics_for_dpi) ----------------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (the caption height in pixels: the entry at dpi)
(defun disp-capheight (dpi) "iCaptionHeight: CAPTIONHEIGHT, TWIPS_ENTRY -270, at DPI" (disp-twips -270 dpi))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CYCAPTION: iCaptionHeight + 1)
(defun disp-cycaption (dpi) "SM_CYCAPTION: iCaptionHeight + 1" (+ (disp-capheight dpi) 1))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CXFRAME: DLGFRAME 3 + the border)
(defun disp-cxframe (dpi) "SM_CXFRAME: SM_CXDLGFRAME (3) + max(1, BORDER entry -15 twips)" (+ 3 (max 1 (disp-twips -15 dpi))))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CYFRAME: DLGFRAME 3 + the border)
(defun disp-cyframe (dpi) "SM_CYFRAME: SM_CYDLGFRAME (3) + max(1, BORDER entry -15 twips)" (+ 3 (max 1 (disp-twips -15 dpi))))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CYMIN)
(defun disp-cymin (dpi) "SM_CYMIN: SM_CYCAPTION + 2 * SM_CYFRAME" (+ (disp-cycaption dpi) (* 2 (disp-cyframe dpi))))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CXMAXIMIZED)
(defun disp-cxmaximized (dpi) "SM_CXMAXIMIZED: SM_CXSCREEN + 2 * SM_CXFRAME" (+ (disp-w) (* 2 (disp-cxframe dpi))))
;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CYMAXIMIZED)
(defun disp-cymaximized (dpi) "SM_CYMAXIMIZED: SM_CYSCREEN + 2 * SM_CYCAPTION" (+ (disp-h) (* 2 (disp-cycaption dpi))))

;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (SM_CURSOR: 32, 48 or 64 by the mapped size)
(defun disp-cursor (dpi)
  "SM_CXCURSOR / SM_CYCURSOR: map_to_dpi(32), 64 from 64, 48 from 48, else 32"
  (let ((r (disp-mapdpi 32 dpi)))
    (cond ((>= r 64) 64) ((>= r 48) 48) (t 32))))

;; [WINESRC] dlls/win32u/sysparams.c, get_system_metrics (the switch: the values of each index)
(defun disp-metric (index dpi)
  "GetSystemMetrics(index) at DPI: the indices that get_system_metrics_for_dpi lists take DPI; the others take the
   system DPI (their formulas use it). The registry is not read (said); the font metrics are not made (said)"
  (declare (type s32 index) (type u32 dpi))
  (disp-once +disp-g-registry+ "win32: the registry is not read: SystemParametersInfo and the metrics give the entries' defaults")
  (let ((sys (disp-sysdpi)))
    (declare (type u32 sys))
    (cond
      ((= index 0) (disp-w))                                          ; SM_CXSCREEN
      ((= index 1) (disp-h))                                          ; SM_CYSCREEN
      ((= index 2) (max 8 (disp-twips -240 dpi)))                     ; SM_CXVSCROLL: SCROLLWIDTH
      ((= index 3) (max 8 (disp-twips -240 dpi)))                     ; SM_CYHSCROLL: SCROLLWIDTH
      ((= index 4) (disp-cycaption dpi))                              ; SM_CYCAPTION
      ((= index 5) 1)                                                 ; SM_CXBORDER
      ((= index 6) 1)                                                 ; SM_CYBORDER
      ((= index 7) 3)                                                 ; SM_CXDLGFRAME
      ((= index 8) 3)                                                 ; SM_CYDLGFRAME
      ((= index 9) (max 8 (disp-twips -240 dpi)))                     ; SM_CYVTHUMB: SCROLLHEIGHT
      ((= index 10) (max 8 (disp-twips -240 dpi)))                    ; SM_CXHTHUMB: SCROLLHEIGHT
      ((= index 11) (disp-mapdpi 32 dpi))                             ; SM_CXICON
      ((= index 12) (disp-mapdpi 32 dpi))                             ; SM_CYICON
      ((= index 13) (disp-cursor dpi))                                ; SM_CXCURSOR
      ((= index 14) (disp-cursor dpi))                                ; SM_CYCURSOR
      ((= index 15) (+ (disp-twips -270 dpi) 1))                      ; SM_CYMENU: iMenuHeight + 1
      ((= index 16) (- (disp-cxmaximized sys) (* 2 (disp-cxframe sys)))) ; SM_CXFULLSCREEN
      ((= index 17) (- (disp-cymaximized sys) (disp-cymin sys)))      ; SM_CYFULLSCREEN
      ((= index 18) 0)                                                ; SM_CYKANJIWINDOW
      ((= index 19) 1)                                                ; SM_MOUSEPRESENT
      ((= index 20) (max 8 (disp-twips -240 dpi)))                    ; SM_CYVSCROLL: SCROLLHEIGHT
      ((= index 21) (max 8 (disp-twips -240 dpi)))                    ; SM_CXHSCROLL: SCROLLHEIGHT
      ((= index 22) 0)                                                ; SM_DEBUG
      ((= index 23) 0)                                                ; SM_SWAPBUTTON: MOUSEBUTTONSWAP FALSE
      ((or (= index 24) (= index 25) (= index 26) (= index 27)) 0)    ; SM_RESERVED1..4
      ((or (= index 28) (= index 34) (= index 71) (= index 72))
       (progn (disp-once +disp-g-font+ "win32: GetSystemMetrics: the minimum width and the menu check sizes need the caption font's text metrics (GDI, not made): 0")
              0))
      ((= index 29) (disp-cymin sys))                                 ; SM_CYMIN
      ((= index 30) (max 8 (disp-twips -270 dpi)))                    ; SM_CXSIZE: CAPTIONWIDTH
      ((= index 31) (disp-capheight dpi))                             ; SM_CYSIZE: iCaptionHeight
      ((= index 32) (disp-cxframe dpi))                               ; SM_CXFRAME
      ((= index 33) (disp-cyframe dpi))                               ; SM_CYFRAME
      ((= index 35) (disp-cymin sys))                                 ; SM_CYMINTRACK
      ((= index 36) +disp-double-click+)                              ; SM_CXDOUBLECLK
      ((= index 37) +disp-double-click+)                              ; SM_CYDOUBLECLK
      ((= index 38) (disp-twips -1125 dpi))                           ; SM_CXICONSPACING: ICONHORIZONTALSPACING
      ((= index 39) (disp-twips -1125 dpi))                           ; SM_CYICONSPACING: ICONVERTICALSPACING
      ((= index 40) 0)                                                ; SM_MENUDROPALIGNMENT
      ((= index 41) 0)                                                ; SM_PENWINDOWS
      ((= index 42) 0)                                                ; SM_DBCSENABLED (single-byte code page: assumed)
      ((= index 43) +disp-cmouse-buttons+)                            ; SM_CMOUSEBUTTONS
      ((= index 44) 0)                                                ; SM_SECURE
      ((= index 45) 2)                                                ; SM_CXEDGE: CXBORDER + 1
      ((= index 46) 2)                                                ; SM_CYEDGE: CYBORDER + 1
      ((= index 47) (+ (+ +disp-minwidth+ 6) +disp-minhgap+))        ; SM_CXMINSPACING: SM_CXMINIMIZED + iHorzGap
      ((= index 48) (+ (+ (disp-capheight sys) 6) +disp-minvgap+))    ; SM_CYMINSPACING: SM_CYMINIMIZED + iVertGap
      ((= index 49) (logand (disp-mapdpi 16 dpi) (lognot 1)))         ; SM_CXSMICON
      ((= index 50) (logand (disp-mapdpi 16 dpi) (lognot 1)))         ; SM_CYSMICON
      ((= index 51) (+ (disp-twips -225 dpi) 1))                      ; SM_CYSMCAPTION: iSmCaptionHeight + 1
      ((= index 52) (disp-twips -225 dpi))                            ; SM_CXSMSIZE: SMCAPTIONWIDTH
      ((= index 53) (disp-twips -225 dpi))                            ; SM_CYSMSIZE: iSmCaptionHeight
      ((= index 54) (disp-twips -270 dpi))                            ; SM_CXMENUSIZE: MENUWIDTH
      ((= index 55) (disp-twips -270 dpi))                            ; SM_CYMENUSIZE: iMenuHeight
      ((= index 56) (logand +disp-arw-hide+ #x0F))                    ; SM_ARRANGE
      ((= index 57) (+ +disp-minwidth+ 6))                            ; SM_CXMINIMIZED: iWidth + 6
      ((= index 58) (+ (disp-capheight sys) 6))                       ; SM_CYMINIMIZED: iCaptionHeight + 6
      ((= index 59) (+ (disp-w) 4 (* 2 (disp-cxframe sys))))          ; SM_CXMAXTRACK
      ((= index 60) (+ (disp-h) 4 (* 2 (disp-cyframe sys))))          ; SM_CYMAXTRACK
      ((= index 61) (disp-cxmaximized sys))                           ; SM_CXMAXIMIZED
      ((= index 62) (disp-cymaximized sys))                           ; SM_CYMAXIMIZED
      ((= index 63) 3)                                                ; SM_NETWORK
      ((= index 67) 0)                                                ; SM_CLEANBOOT
      ((= index 68) +disp-drag+)                                      ; SM_CXDRAG
      ((= index 69) +disp-drag+)                                      ; SM_CYDRAG
      ((= index 70) 0)                                                ; SM_SHOWSOUNDS
      ((= index 73) 0)                                                ; SM_SLOWMACHINE
      ((= index 74) 0)                                                ; SM_MIDEASTENABLED
      ((= index 75) 1)                                                ; SM_MOUSEWHEELPRESENT
      ((= index 76) 0)                                                ; SM_XVIRTUALSCREEN (one monitor at 0, 0)
      ((= index 77) 0)                                                ; SM_YVIRTUALSCREEN
      ((= index 78) (disp-w))                                         ; SM_CXVIRTUALSCREEN
      ((= index 79) (disp-h))                                         ; SM_CYVIRTUALSCREEN
      ((= index 80) 1)                                                ; SM_CMONITORS: the one active monitor
      ((= index 81) 1)                                                ; SM_SAMEDISPLAYFORMAT
      ((= index 82) 0)                                                ; SM_IMMENABLED
      ((= index 83) 1)                                                ; SM_CXFOCUSBORDER
      ((= index 84) 1)                                                ; SM_CYFOCUSBORDER
      ((= index 86) 0)                                                ; SM_TABLETPC
      ((= index 87) 0)                                                ; SM_MEDIACENTER
      ((= index 90) 90)                                               ; SM_CMETRICS
      (t 0))))                                                        ; not listed by get_system_metrics: 0

;;; ---- the dispatchers (NtUserCallNoParam, NtUserCallOneParam, NtUserCallTwoParam) ------------------------------

;; [WINESRC] dlls/win32u/sysparams.c, NtUserCallNoParam (the NtUserCallNoParam_* codes of include/ntuser.h, in order)
(defun disp-call-noparam (code)
  "NtUserCallNoParam(code): 0 the desktop window, 1 the dialog base units (GDI, not made), 2 the last input time (said),
   3 progman, 4 the shell and 5 the task manager window (none set: 0), 6 DisplayModeChanged (TRUE: said)"
  (declare (type u32 code))
  (case code
    (0 +wnd-desktop+)                                                    ; NtUserCallNoParam_GetDesktopWindow
    (1 (disp-once +disp-g-dialog+ "win32: NtUserCallNoParam: GetDialogBaseUnits: the character size is GDI's (not made): 0") 0)
    (2 (disp-once +disp-g-input-time+ "win32: NtUserCallNoParam: GetLastInputTime: the server's last input time is not kept here: 0") 0)
    (3 0)                                                                ; NtUserCallNoParam_GetProgmanWindow: no shell window is set
    (4 0)                                                                ; NtUserCallNoParam_GetShellWindow: no shell window is set
    (5 0)                                                                ; NtUserCallNoParam_GetTaskmanWindow: no shell window is set
    (6 (disp-once +disp-g-displaychange+ "win32: NtUserCallNoParam: DisplayModeChanged: the display is static: nothing is re-read and no WM_DISPLAYCHANGE is sent")
       1)                                                                ; NtUserCallNoParam_DisplayModeChanged: TRUE
    (t (disp-unserved 0 "NtUserCallNoParam" code "not in the enumeration"))))

;; [WINESRC] dlls/win32u/sysparams.c, NtUserCallOneParam (the NtUserCallOneParam_* codes of [WINE1123] include/ntuser.h,
;; in order: the DLLs run are 11.23's, which have no UnregisterTouchWindow)
(defun disp-call-oneparam (arg code)
  "NtUserCallOneParam(arg, code): 5 GetPrimaryMonitorRect (the raw rectangle into arg; TRUE), 9 GetSystemMetrics (index arg)"
  (declare (type u64 arg) (type u32 code))
  (case code
    (5 (if (= arg 0)
           0
           (let ((p (disp-pixels)))
             (declare (type u64 p))
             (wnd-put-rect arg 0 0 (ldb (byte 16 0) p) (ldb (byte 16 16) p))
             1)))
    (9 (disp-metric (sext 32 (wrap 32 arg)) (disp-sysdpi)))
    (0 (disp-unserved 1 "NtUserCallOneParam" 0 "CreateCursorIcon"))
    (1 (disp-unserved 1 "NtUserCallOneParam" 1 "EnableDC (the DC's flags are GDI's)"))
    (2 (disp-unserved 1 "NtUserCallOneParam" 2 "EnableThunkLock (the callback is not kept)"))
    (3 (disp-unserved 1 "NtUserCallOneParam" 3 "GetIconParam"))
    (4 (disp-unserved 1 "NtUserCallOneParam" 4 "GetMenuItemCount"))
    (6 (disp-unserved 1 "NtUserCallOneParam" 6 "GetSysColor"))
    (7 (disp-unserved 1 "NtUserCallOneParam" 7 "GetSysColorBrush (GDI)"))
    (8 (disp-unserved 1 "NtUserCallOneParam" 8 "GetSysColorPen (GDI)"))
    (10 (disp-unserved 1 "NtUserCallOneParam" 10 "GetVirtualScreenRect (no case in Wine's switch)"))
    (11 (disp-unserved 1 "NtUserCallOneParam" 11 "SetKeyboardAutoRepeat"))
    (12 (disp-unserved 1 "NtUserCallOneParam" 12 "SetThreadDpiAwarenessContext"))
    (13 (disp-unserved 1 "NtUserCallOneParam" 13 "D3DKMTOpenAdapterFromGdiDisplayName"))
    (14 (disp-unserved 1 "NtUserCallOneParam" 14 "GetAsyncKeyboardState"))
    (t (disp-unserved 1 "NtUserCallOneParam" code "not in the enumeration"))))

;; [WINE1123] dlls/win32u/defwnd.c, adjust_window_rect: the window rectangle of the client RECT at R for STYLE, EX-STYLE, a
;; menu and DPI, from the NONCLIENTMETRICS entries' defaults (BORDER -15, PADDEDBORDERWIDTH 0, CAPTIONHEIGHT -270,
;; SMCAPTIONHEIGHT -225, MENUHEIGHT -270 twips: sysparams.c; the registry is not read) and SM_CXEDGE/SM_CYEDGE 2
(defun disp-adjust-rect (r style ex-style menu dpi)
  (declare (type u64 r) (type u32 style ex-style menu dpi))
  (if (= r 0)
      0
      (let ((adj 0)
            (l (sext 32 (mem-read 32 r :le))) (tp (sext 32 (mem-read 32 (+ r 4) :le)))
            (rt (sext 32 (mem-read 32 (+ r 8) :le))) (b (sext 32 (mem-read 32 (+ r 12) :le))))
        (declare (type s32 adj l tp rt b))
        ;; WS_EX_STATICEDGE 20000h, WS_EX_DLGMODALFRAME 1h ([WINESRC] include/winuser.h)
        (cond ((= (logand ex-style #x20001) #x20000) (setq adj 1))
              ((or (/= (logand ex-style 1) 0)
                   (/= (logand style (logior +wnd-ws-thickframe+ +wnd-ws-dlgframe+)) 0))
               (setq adj 2)))
        (when (/= (logand style +wnd-ws-thickframe+) 0)
          (setq adj (+ adj (disp-twips -15 dpi) (disp-twips 0 dpi))))
        (when (or (/= (logand style (logior +wnd-ws-border+ +wnd-ws-dlgframe+)) 0) (/= (logand ex-style 1) 0))
          (setq adj (+ adj 1)))
        (setq l (- l adj) tp (- tp adj) rt (+ rt adj) b (+ b adj))
        (when (= (logand style +wnd-ws-caption+) +wnd-ws-caption+)
          ;; WS_EX_TOOLWINDOW 80h: the small caption
          (setq tp (- tp (+ (if (/= (logand ex-style #x80) 0) (disp-twips -225 dpi) (disp-twips -270 dpi)) 1))))
        (when (/= menu 0) (setq tp (- tp (+ (disp-twips -270 dpi) 1))))
        ;; WS_EX_CLIENTEDGE 200h: SM_CXEDGE and SM_CYEDGE (2)
        (when (/= (logand ex-style #x200) 0) (setq l (- l 2) tp (- tp 2) rt (+ rt 2) b (+ b 2)))
        (wnd-put-rect r l tp rt b)
        1)))

;; [WINESRC] dlls/win32u/sysparams.c, NtUserCallTwoParam (the NtUserCallTwoParam_* codes of [WINE1123] include/ntuser.h,
;; in order: the DLLs run are 11.23's, which have no RegisterTouchWindow)
(defun disp-call-twoparam (arg1 arg2 code)
  "NtUserCallTwoParam(arg1, arg2, code): 2 GetMonitorInfo, 3 GetSystemMetricsForDpi, 4 MonitorFromRect,
   6 SetIMECompositionRect (FALSE), 7 AdjustWindowRect (arg2: struct adjust_window_rect_params, style 0, ex_style 4,
   menu 8, dpi 12, [WINE1123] include/ntuser.h)"
  (declare (type u64 arg1 arg2) (type u32 code))
  (case code
    (2 (disp-monitor-info arg1 arg2))
    (3 (disp-metric (sext 32 (wrap 32 arg1)) (wrap 32 arg2)))
    (4 (disp-monitor-from-rect arg1 (wrap 32 arg2)))
    (6 (disp-once +disp-g-ime+ "win32: NtUserCallTwoParam: SetIMECompositionRect: no IME: the null driver's FALSE")
       0)
    (7 (if (= arg2 0)
           0
           (disp-adjust-rect arg1 (mem-read 32 arg2 :le) (mem-read 32 (+ arg2 4) :le) (mem-read 32 (+ arg2 8) :le)
                             (mem-read 32 (+ arg2 12) :le))))
    (0 (disp-unserved 2 "NtUserCallTwoParam" 0 "GetDialogProc"))
    (1 (disp-unserved 2 "NtUserCallTwoParam" 1 "GetMenuInfo"))
    (5 (disp-unserved 2 "NtUserCallTwoParam" 5 "SetIconParam"))
    (8 (disp-unserved 2 "NtUserCallTwoParam" 8 "GetVirtualScreenRect"))
    (t (disp-unserved 2 "NtUserCallTwoParam" code "not in the enumeration"))))

;;; ---- the window dispatchers (NtUserCallHwnd, NtUserCallHwndParam) -------------------------------------------

;; [WINESRC] dlls/win32u/window.c, is_window_visible (the window and its parents to the desktop have WS_VISIBLE)
(defun disp-visible (hwnd)
  "IsWindowVisible: 1 when the window and each parent up to the desktop has WS_VISIBLE (the desktop's is set, WND-RESET)"
  (declare (type u64 hwnd))
  (let ((s (wnd-slot hwnd)) (r 1))
    (declare (type u32 s r))
    (dotimes (k +wnd-max+)
      (declare (ignorable k))
      (when (and (= r 1) (/= s 0))
        (cond ((= s +wnd-max+) (setq r 0))
              ((= (wnd-visible s) 0) (setq r 0))
              (t (setq s (wnd-parent-slot s))))))
    r))

;; [WINESRC] dlls/win32u/window.c, NtUserCallHwnd (the NtUserCallHwnd_* codes of include/ntuser.h, in order)
(defun disp-call-hwnd (hwnd code)
  "NtUserCallHwnd(hwnd, code): 10 IsWindow, 13 IsWindowVisible, 15 GetFullWindowHandle, 16 IsCurrentProcessWindow"
  (declare (type u64 hwnd) (type u32 code))
  (case code
    (10 (if (= (wnd-slot hwnd) +wnd-max+) 0 1))                          ; NtUserCallHwnd_IsWindow
    (13 (disp-visible hwnd))                                             ; NtUserCallHwnd_IsWindowVisible
    (0 (disp-unserved 3 "NtUserCallHwnd" 0 "ActivateOtherWindow"))
    (1 (disp-unserved 3 "NtUserCallHwnd" 1 "GetDialogInfo"))
    (2 (disp-unserved 3 "NtUserCallHwnd" 2 "GetDpiForWindow"))
    (3 (disp-unserved 3 "NtUserCallHwnd" 3 "GetLastActivePopup"))
    (4 (disp-unserved 3 "NtUserCallHwnd" 4 "GetMDIClientInfo"))
    (5 (disp-unserved 3 "NtUserCallHwnd" 5 "GetParent"))
    (6 (disp-unserved 3 "NtUserCallHwnd" 6 "GetWindowDpiAwarenessContext"))
    (7 (disp-unserved 3 "NtUserCallHwnd" 7 "GetWindowInputContext"))
    (8 (disp-unserved 3 "NtUserCallHwnd" 8 "GetWindowSysSubMenu"))
    (9 (disp-unserved 3 "NtUserCallHwnd" 9 "GetWindowTextLength"))
    (11 (disp-unserved 3 "NtUserCallHwnd" 11 "IsWindowEnabled"))
    (12 (disp-unserved 3 "NtUserCallHwnd" 12 "IsWindowUnicode"))
    (14 (disp-unserved 3 "NtUserCallHwnd" 14 "SetForegroundWindowInternal"))
    ;; [WINE1123] include/ntuser.h, the "temporary exports" after the enumeration, and dlls/win32u/window.c,
    ;; get_full_window_handle and is_current_process_window: a handle here has no generation (wnd-handle), so the
    ;; full handle is the handle; every window is this process's
    (15 (if (= (wnd-slot hwnd) +wnd-max+) (wrap 32 hwnd) (wrap 32 (wnd-handle (wnd-slot hwnd)))))
    (16 (if (= (wnd-slot hwnd) +wnd-max+) 0 (wrap 32 (wnd-handle (wnd-slot hwnd)))))
    (17 (disp-unserved 3 "NtUserCallHwnd" 17 "IsCurrentThreadWindow (a window's thread is not kept)"))
    (t (disp-unserved 3 "NtUserCallHwnd" code "not in the enumeration"))))

;; [WINESRC] dlls/win32u/class.c, get_class_long_size (the class's fields by the GCL_*/GCLP_* offset, shm for GCW_ATOM,
;; GCL_STYLE, GCL_CBCLSEXTRA, GCL_CBWNDEXTRA, GCLP_HMODULE); an invalid window is ERROR_INVALID_WINDOW_HANDLE
(defun disp-class-long (hwnd offset)
  "GetClassLongPtrA(hwnd, offset): the class's field, 0 with the last error when none"
  (declare (type u64 hwnd) (type s32 offset))
  (let ((s (wnd-slot hwnd)))
    (declare (type u32 s))
    (if (= s +wnd-max+)
        (progn (wnd-err +wnd-err-invalid-window-handle+) 0)
        (let ((c (aref *wn-class* s)))
          (declare (type u32 c))
          (cond ((= offset -34) (aref *wc-icon-sm* c))                  ; GCLP_HICONSM
                ((= offset -24)                                         ; GCLP_WNDPROC
                 (disp-once +disp-g-proc+ "win32: GetClassLongPtrA: GCLP_WNDPROC is given as the class stores it (the ANSI thunk is not made)")
                 (aref *wc-proc* c))
                ((= offset -14) (aref *wc-icon* c))                     ; GCLP_HICON
                ((= offset -12) (aref *wc-cursor* c))                   ; GCLP_HCURSOR
                ((= offset -10) (aref *wc-bg* c))                       ; GCLP_HBRBACKGROUND
                ((= offset -8) (aref *wc-menu* c))                      ; GCLP_MENUNAME ([WINE1123] class.c: the pointer)
                ((= offset -16) (aref *wc-instance* c))                 ; GCLP_HMODULE
                ((= offset -32) (aref *wc-atom* c))                     ; GCW_ATOM
                ((= offset -26) (aref *wc-style* c))                    ; GCL_STYLE
                ((= offset -20) (aref *wc-cls-extra* c))                ; GCL_CBCLSEXTRA
                ((= offset -18) (aref *wc-win-extra* c))                ; GCL_CBWNDEXTRA
                ((and (>= offset 0) (<= offset (- (aref *wc-cls-extra* c) 8)))
                 (disp-once +disp-g-class-extra+ "win32: GetClassLongPtr: the class's extra bytes are not kept: 0")
                 0)
                (t (wnd-err 1413) 0))))))

;; [WINESRC] dlls/win32u/window.c, NtUserCallHwndParam (the NtUserCallHwndParam_* codes of include/ntuser.h, in order)
(defun disp-call-hwndparam (hwnd param code)
  "NtUserCallHwndParam(hwnd, param, code): 4 GetClassLongPtrA, 9 and 10 GetWindowLongA and W (4 bytes), 11 and 12
   GetWindowLongPtrA and W (8), 13 GetWindowRect and 14 GetClientRect (param: get_window_rects_params, its RECT first)"
  (declare (type u64 hwnd param) (type u32 code))
  (case code
    (4 (disp-class-long hwnd (sext 32 (wrap 32 param))))
    (9 (wnd-get-long hwnd (sext 32 (wrap 32 param)) 4))
    (10 (wnd-get-long hwnd (sext 32 (wrap 32 param)) 4))
    (11 (wnd-get-long hwnd (sext 32 (wrap 32 param)) 8))
    (12 (wnd-get-long hwnd (sext 32 (wrap 32 param)) 8))
    (13 (wnd-rect-of hwnd param 0))
    (14 (wnd-rect-of hwnd param 1))
    (0 (disp-unserved 4 "NtUserCallHwndParam" 0 "ClientToScreen"))
    (1 (disp-unserved 4 "NtUserCallHwndParam" 1 "GetChildRect"))
    (2 (disp-unserved 4 "NtUserCallHwndParam" 2 "GetClassLongA"))
    (3 (disp-unserved 4 "NtUserCallHwndParam" 3 "GetClassLongW"))
    (5 (disp-unserved 4 "NtUserCallHwndParam" 5 "GetClassLongPtrW"))
    (6 (disp-unserved 4 "NtUserCallHwndParam" 6 "GetClassWord"))
    (7 (disp-unserved 4 "NtUserCallHwndParam" 7 "GetScrollInfo"))
    (8 (disp-unserved 4 "NtUserCallHwndParam" 8 "GetWindowInfo"))
    (15 (disp-unserved 4 "NtUserCallHwndParam" 15 "GetPresentRect"))
    (16 (disp-unserved 4 "NtUserCallHwndParam" 16 "GetWindowRelative"))
    (17 (disp-unserved 4 "NtUserCallHwndParam" 17 "GetWindowThread"))
    (18 (disp-unserved 4 "NtUserCallHwndParam" 18 "GetWindowWord"))
    (19 (disp-unserved 4 "NtUserCallHwndParam" 19 "IsChild"))
    (20 (disp-unserved 4 "NtUserCallHwndParam" 20 "MapWindowPoints"))
    (21 (disp-unserved 4 "NtUserCallHwndParam" 21 "MirrorRgn"))
    (22 (disp-monitor-from-window hwnd (wrap 32 param)))                ; MonitorFromWindow (param: the flags)
    (23 (disp-unserved 4 "NtUserCallHwndParam" 23 "ScreenToClient"))
    (24 (disp-unserved 4 "NtUserCallHwndParam" 24 "SetDialogInfo"))
    (25 (disp-unserved 4 "NtUserCallHwndParam" 25 "SetMDIClientInfo"))
    (26 (disp-unserved 4 "NtUserCallHwndParam" 26 "SendHardwareInput"))
    (27 (disp-unserved 4 "NtUserCallHwndParam" 27 "ExposeWindowSurface"))
    (28 (disp-unserved 4 "NtUserCallHwndParam" 28 "GetWinMonitorDpi"))
    (29 (disp-unserved 4 "NtUserCallHwndParam" 29 "SetRawWindowPos"))
    (t (disp-unserved 4 "NtUserCallHwndParam" code "not in the enumeration"))))

;;; ---- the class atoms (NtUserGetAtomName) and the other calls --------------------------------------------------

;; [WINESRC] dlls/win32u/class.c, integral_atom_name ("#" and the decimal atom: an integral atom below MAXINTATOM)
(defun disp-digits (atom)
  "the number of decimal digits of ATOM (at least 1)"
  (declare (type u32 atom))
  (let ((n 1) (v atom))
    (declare (type u32 n v))
    (loop while (>= v 10) do (setq v (floor v 10)) (setq n (+ n 1)))
    n))

;; [WINESRC] dlls/win32u/class.c, integral_atom_name: unit I of "#N" (TOTAL units)
(defun disp-int-unit (atom i total)
  "unit I of the integral atom's name: '#' first, then the decimal digits of ATOM"
  (declare (type u32 atom i total))
  (if (= i 0)
      #x23
      (let ((v atom) (k (- total i 1)))
        (declare (type u32 v k))
        (dotimes (j k) (setq v (floor v 10)))
        (+ #x30 (mod v 10)))))

;; [WINESRC] dlls/win32u/class.c, NtUserGetAtomName (the name copied into the UNICODE_STRING: at most MaximumLength - 2
;; bytes and a NUL; the count of units returned). C is the class index, +WND-CLASS-MAX+ for an integral atom
(defun disp-atom-out (name c atom)
  "the atom's name into NAME; the units written (0 with ERROR_INSUFFICIENT_BUFFER when the buffer is below 2 bytes)"
  (declare (type u64 name) (type u32 c atom))
  (let* ((integral (= c +wnd-class-max+))
         (off (if integral 0 (aref *wc-name-offset* c)))
         (total (if integral (+ 1 (disp-digits atom)) (max 0 (- (aref *wc-name-len* c) off))))
         (maxlen (mem-read 16 (+ name 2) :le))
         (buf (ustr-buf name)))
    (declare (type u32 off total maxlen) (type u64 buf))
    (cond
      ((< maxlen 2) (wnd-err +wnd-err-insufficient-buffer+) 0)
      ((= buf 0) 0)
      (t (let* ((size (min (* 2 total) (- maxlen 2)))
                (units (floor size 2)))
           (declare (type u32 size units))
           (dotimes (i units)
             (mem-write 16 (+ buf (* 2 i))
                        (if integral
                            (disp-int-unit atom i total)
                            (aref *wc-name* (+ (* c +wnd-name-max+) off i)))
                        :le))
           (mem-write 16 (+ buf (* 2 units)) 0 :le)
           units)))))

;; the class (slot) whose atom is ATOM: +WND-CLASS-MAX+ for none
;; [WINESRC] dlls/win32u/class.c, NtUserGetAtomName (a class atom: the class table is read here; the atom's text is the
;; class name after its version prefix, as WND-CLASS-NAME-GET copies it *(unverified)*: the server's text is not read)
(defun disp-class-of-atom (atom)
  "the class index whose atom is ATOM (in use), +WND-CLASS-MAX+ when none"
  (declare (type u32 atom))
  (let ((r +wnd-class-max+))
    (declare (type u32 r))
    (dotimes (c +wnd-class-max+)
      (when (and (= r +wnd-class-max+) (= (aref *wc-used* c) 1) (= (aref *wc-atom* c) atom))
        (setq r c)))
    r))

;; [WINESRC] dlls/win32u/class.c, NtUserGetAtomName (atom 0 is invalid; an integral atom is its "#N"; another atom is a
;; class's name here: the server's atom table is not read, so an atom of no class gives 0)
(defun disp-atom-name (atom name)
  "NtUserGetAtomName(atom, name): the units written, 0 when the atom has no name here"
  (declare (type u32 atom) (type u64 name))
  (cond
    ((= atom 0)
     (disp-once +disp-g-atom-zero+ "win32: NtUserGetAtomName: atom 0 is invalid (STATUS_INVALID_PARAMETER is not kept here): 0")
     0)
    ((< atom +disp-maxintatom+) (disp-atom-out name +wnd-class-max+ atom))
    (t (let ((c (disp-class-of-atom atom)))
         (declare (type u32 c))
         (cond ((= c +wnd-class-max+)
                (disp-once +disp-g-atom+ "win32: NtUserGetAtomName: an atom that is no class atom is not read (the server's atom table): 0")
                0)
               (t (disp-atom-out name c atom)))))))

;; [WINESRC] dlls/win32u/window.c, NtUserModifyUserStartupInfoFlags (set_startup_info_flags: the mask clears, the flags
;; set; the previous value is kept; TRUE)
(defun disp-startup-flags (mask flags)
  "NtUserModifyUserStartupInfoFlags(mask, flags): *DISP-STARTUP* = (old and not mask) or flags; TRUE"
  (declare (type u32 mask flags))
  (setq *disp-startup* (logior (logand *disp-startup* (ldb (byte 32 0) (lognot mask))) flags))
  1)

;; [WINESRC] dlls/win32u/cursoricon.c, NtUserFindExistingCursorIcon (the icon cache: an entry per loaded icon; none is
;; made here, so none is found)
(defun disp-find-icon ()
  "NtUserFindExistingCursorIcon: no cached icon exists (the icons are not loaded here): 0"
  (disp-once +disp-g-cursor-cache+ "win32: NtUserFindExistingCursorIcon: the icon cache is empty (no icon is loaded here): 0")
  0)

;;; ---- the reset (the boot: the said flags and the startup flags) ------------------------------------------------

;; a boot: no gap said, the startup flags clear (the lead wires it with WND-RESET)
;; [WINESRC] dlls/win32u/class.c, init_user (the said gaps and the startup flags of a boot, as WND-RESET)
(defun disp-reset ()
  "the said gaps cleared and the startup flags zero"
  (dotimes (k +disp-said-n+) (setf (aref *disp-said* k) 0))
  (setq *disp-startup* 0)
  nil)

;;; (end of nt/disp.lisp)
