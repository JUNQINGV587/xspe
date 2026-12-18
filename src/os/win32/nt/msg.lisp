;;;; msg.lisp - the message queue and the input state: posted and input messages, the key states, the cursor and the capture
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The process has one queue of at most +MSG-MAX+ entries. An entry is a posted message (kind 0: PostMessage,
;;;; PostThreadMessage, TranslateMessage's WM_CHAR, the window's close, focus and size) or an input message
;;;; (kind 1: the host's keys and pointer, made as Wine's hardware messages), with its thread. A window's
;;;; messages and the input go to the main thread (thread-id-of 0); a thread's post goes to that thread.
;;;; WM_QUIT is a flag per thread (PostQuitMessage), not an entry. Wine keeps one queue per thread and takes
;;;; a message in this order ([WINESRC] dlls/win32u/message.c, peek_message; server/queue.c, get_message):
;;;; the posted messages (the first that matches), then WM_QUIT (not filtered by the range), then the input.
;;;;
;;;; The sources, each pumped by the calls that read messages or input (MSG-PUMP): the window's ring
;;;; (lib/window.lisp: HOST-WIN-GET's head and the ring's kind, argument and stamp, read with a count of this
;;;; file's own) gives WM_CLOSE, WM_ACTIVATE, WM_SETFOCUS, WM_KILLFOCUS and WM_SIZE; the keys come from
;;;; HOST-KEY-EVENT, in order, while the queue has room (lib/hosts.lisp: "a machine takes an event only when
;;;; its keyboard has room for it"), each one's HID usage turned to its set-1 code (lib/hidpc.lisp *HID-SET1*)
;;;; and that code to its virtual key (the US table below); the pointer comes from HOST-POINTER (lib/hosts.lisp,
;;;; docs/hid.md "Pointer"): panel 0 the left button, panel 1 the right one, the place while one is held.
;;;;
;;;; The key states are one array of 256 bytes ([WINESRC] server/queue.c, update_key_state: 80h down, 01h the
;;;; toggle, 40h pressed since the last async read, C0h the desktop's down value); a key's message code is chosen
;;;; from the state before the event ([WINESRC] server/queue.c, the key switch in the hardware path).
;;;;
;;;; A wait for a message (GetMessage, MsgWaitForMultipleObjectsEx with no handles) is THREAD-BLOCK on
;;;; +WAIT-MSG+, made again every +MSG-POLL-US+: the host's input is read on each run of the call, so a wait
;;;; with no time limit never stops the run as a deadlock (thread.lisp). A post or an input entry wakes it.
;;;;
;;;; Gaps (each one said once where the call is made; see the report of the port):
;;;;   - one queue for the process, not one per thread; a window's messages go to the main thread;
;;;;   - no sent messages, no WM_PAINT, no timers, no hooks, no SendMessage: the messages are posted, so
;;;;     WM_SIZE and WM_ACTIVATE come after the call that made them (Wine sends them, win32u/window.c);
;;;;   - no last-error slot (SetLastError): the return values alone say a failure;
;;;   - the sync-only refusal of PostMessage (win32u/message.c, is_pointer_message) is not ported: every
;;;;     message is queued as given;
;;;;   - the pointer's place is known only while a button is held (HOST-POINTER): GetCursorPos keeps the
;;;;     last place; the host's pointer is not moved (SetCursorPos fails) and not clipped (ClipCursor fails);
;;;;   - no raw input (RegisterRawInputDevices and its reads fail), no relative motion;
;;;;   - the US layout only (KBD_TYPE 4 of include/kbd.h), no dead keys, no IME, no Pause (E1h) key, no keys
;;;;     above usage 0E7h or set-1 codes past 58h outside E0h;
;;;;   - the keys are released (no WM_KEYUP) when the window loses the focus;
;;;;   - the messages of a window that is not the main one are not made (the ring's window bits).

(in-package :os.win32)

(defconstant +msg-max+ 512)              ; the queue's entries, posted and input together
(defconstant +msg-room+ 16)              ; the host's key events are read while this many entries are free
(defconstant +wait-msg+ 6)               ; the thread waits for a message (thread.lisp's kinds are 1..5)
(defconstant +msg-poll-us+ 4000)         ; a wait for a message is made again this often (xspe's choice, *(unverified)*)

;; [WINESRC] include/winuser.rh: the messages made here
(defconstant +wm-size+ #x0005)
(defconstant +wm-activate+ #x0006)
(defconstant +wm-setfocus+ #x0007)
(defconstant +wm-killfocus+ #x0008)
(defconstant +wm-close+ #x0010)
(defconstant +wm-quit+ #x0012)
(defconstant +wm-keydown+ #x0100)
(defconstant +wm-keyup+ #x0101)
(defconstant +wm-char+ #x0102)
(defconstant +wm-syskeydown+ #x0104)
(defconstant +wm-syskeyup+ #x0105)
(defconstant +wm-syschar+ #x0106)
(defconstant +wm-keyfirst+ #x0100)
(defconstant +wm-keylast+ #x0109)
(defconstant +wm-mousemove+ #x0200)
(defconstant +wm-lbuttondown+ #x0201)
(defconstant +wm-lbuttonup+ #x0202)
(defconstant +wm-rbuttondown+ #x0204)
(defconstant +wm-rbuttonup+ #x0205)
(defconstant +wm-mouselast+ #x020E)      ; WM_MOUSEHWHEEL, the last of WM_MOUSEFIRST's range

;; [WINESRC] include/winuser.rh: the virtual keys used here
(defconstant +vk-lbutton+ #x01)
(defconstant +vk-rbutton+ #x02)
(defconstant +vk-control+ #x11)
(defconstant +vk-menu+ #x12)
(defconstant +vk-shift+ #x10)
(defconstant +vk-capital+ #x14)
(defconstant +vk-f10+ #x79)
(defconstant +vk-numlock+ #x90)
(defconstant +vk-lshift+ #xA0)
(defconstant +vk-rshift+ #xA1)
(defconstant +vk-lcontrol+ #xA2)
(defconstant +vk-rcontrol+ #xA3)
(defconstant +vk-lmenu+ #xA4)
(defconstant +vk-rmenu+ #xA5)

;; [WINESRC] include/winuser.h: MK_* (WM_MOUSEMOVE's and the buttons' wParam), QS_* (GetQueueStatus), PM_* (PeekMessage)
(defconstant +mk-lbutton+ #x0001)
(defconstant +mk-rbutton+ #x0002)
(defconstant +mk-shift+ #x0004)
(defconstant +mk-control+ #x0008)
(defconstant +qs-key+ #x0001)
(defconstant +qs-mousemove+ #x0002)
(defconstant +qs-mousebutton+ #x0004)
(defconstant +qs-postmessage+ #x0008)
(defconstant +qs-allpostmessage+ #x0100)
(defconstant +qs-sendmessage+ #x0040)
(defconstant +qs-smresult+ #x8000)
(defconstant +qs-input+ (logior #x0001 #x0002 #x0004 #x0400 #x0800 #x1000))   ; QS_INPUT: mouse, key, rawinput, touch, pointer
(defconstant +qs-allevents+ (logior +qs-input+ #x0008 #x0010 #x0020 #x0080))  ; QS_ALLEVENTS: and post, timer, paint, hotkey
(defconstant +qs-allinput+ (logior +qs-allevents+ +qs-sendmessage+))
(defconstant +pm-remove+ #x0001)

;; [WINESRC] include/winuser.rh: WA_*, SIZE_*; WAIT_* [WINESRC] include/winbase.h, winerror.h
(defconstant +wa-inactive+ 0)
(defconstant +wa-active+ 1)
(defconstant +size-restored+ 0)
(defconstant +size-minimized+ 1)
(defconstant +wait-object-0+ 0)
(defconstant +wait-timeout+ #x102)
(defconstant +wait-failed+ #xFFFFFFFF)
(defconstant +hwnd-broadcast+ #xFFFF)   ; [WINESRC] include/winuser.h, HWND_BROADCAST
(defconstant +msg-locale-layout+ #x04090409) ; [WINESRC] dlls/win32u/input.c, get_locale_kbd_layout (en-US, *(unverified)*)

;; the gaps said once: one bit each (*MSG-SAID*)
(defconstant +said-full+ 1)
(defconstant +said-setcursor+ 2)
(defconstant +said-clip+ 4)
(defconstant +said-rawdata+ 8)
(defconstant +said-rawlist+ 16)
(defconstant +said-rawreg+ 32)
(defconstant +said-handles+ 64)
(defconstant +said-nest+ 128)
(defconstant +said-capture+ 256)
(defconstant +said-broadcast+ 512)
(defconstant +said-ime+ 1024)

;;; ---- the state --------------------------------------------------------------------------------------

(declaim (type (simple-array u8 (#.+msg-max+)) *msg-kind*)
         (type (simple-array u32 (#.+msg-max+)) *msg-tid* *msg-msg* *msg-time* *msg-x* *msg-y*)
         (type (simple-array u64 (#.+msg-max+)) *msg-hwnd* *msg-wp* *msg-lp*))
(defparameter *msg-kind* (make-array +msg-max+ :element-type 'u8 :initial-element 0))
(defparameter *msg-tid* (make-array +msg-max+ :element-type 'u32 :initial-element 0))
(defparameter *msg-msg* (make-array +msg-max+ :element-type 'u32 :initial-element 0))
(defparameter *msg-time* (make-array +msg-max+ :element-type 'u32 :initial-element 0))
(defparameter *msg-x* (make-array +msg-max+ :element-type 'u32 :initial-element 0))
(defparameter *msg-y* (make-array +msg-max+ :element-type 'u32 :initial-element 0))
(defparameter *msg-hwnd* (make-array +msg-max+ :element-type 'u64 :initial-element 0))
(defparameter *msg-wp* (make-array +msg-max+ :element-type 'u64 :initial-element 0))
(defparameter *msg-lp* (make-array +msg-max+ :element-type 'u64 :initial-element 0))

(declaim (type u32 *msg-n* *msg-seen* *msg-focus* *msg-alt* *msg-cx* *msg-cy* *msg-buttons* *msg-said*)
         (type u64 *msg-cap* *msg-cursor*)
         (type s32 *msg-show*))
(defparameter *msg-n* 0)                 ; the entries in use
(defparameter *msg-seen* 0)              ; the window ring's count of events read (this reader's own)
(defparameter *msg-focus* 0)             ; 1 while the main window has the focus
(defparameter *msg-alt* 0)               ; the desktop's alt_pressed: an Alt went down and no other key since
(defparameter *msg-cx* 0)                ; the cursor's place, in the main window's pixels
(defparameter *msg-cy* 0)
(defparameter *msg-buttons* 0)           ; the held buttons: bit 0 the left, bit 1 the right
(defparameter *msg-cap* 0)               ; the capture window (SetCapture)
(defparameter *msg-cursor* 0)            ; the cursor handle (SetCursor)
(defparameter *msg-show* 0)              ; the show count (ShowCursor)
(defparameter *msg-said* 0)              ; the gaps said

(declaim (type (simple-array u8 (256)) *msg-keys* *msg-async*)
         (type (simple-array u8 (#.+max-threads+)) *msg-quit*)
         (type (simple-array u32 (#.+max-threads+)) *msg-quit-code*)
         (type (simple-array u64 (#.+max-threads+)) *msg-dl*)
         (type (simple-array u64 (8)) *msg-out*)
         (type (simple-array u64 (4)) *msg-in*))
(defparameter *msg-keys* (make-array 256 :element-type 'u8 :initial-element 0))   ; the key states
(defparameter *msg-async* (make-array 256 :element-type 'u8 :initial-element 0))  ; GetAsyncKeyState's last state
(defparameter *msg-quit* (make-array +max-threads+ :element-type 'u8 :initial-element 0))      ; PostQuitMessage's flag
(defparameter *msg-quit-code* (make-array +max-threads+ :element-type 'u32 :initial-element 0))
(defparameter *msg-dl* (make-array +max-threads+ :element-type 'u64 :initial-element 0))      ; a timed wait's deadline (us)
(defparameter *msg-out* (make-array 8 :element-type 'u64 :initial-element 0))  ; the message found: hwnd msg wp lp time x y
(defparameter *msg-in* (make-array 4 :element-type 'u64 :initial-element 0))   ; a message read from the guest: hwnd msg wp lp

;; [WINESRC] dlls/win32u/input.c, kbd_tables_init_vsc2vk: the set-1 code (E0h at 100h) to the virtual key of the US
;; layout (KBD_TYPE 4, include/kbd.h: T00..T58 and X1C..X5D), 0 for none; the base table's entries are its 0..58h
(declaim (type (simple-array u8 (512)) *msg-vsc-vk*))
(defparameter *msg-vsc-vk*
  (let ((a (make-array 512 :element-type 'u8 :initial-element 0)))
    (loop for (i v) in
          '((#x01 #x1B) (#x02 #x31) (#x03 #x32) (#x04 #x33) (#x05 #x34) (#x06 #x35) (#x07 #x36) (#x08 #x37)
            (#x09 #x38) (#x0A #x39) (#x0B #x30) (#x0C #xBD) (#x0D #xBB) (#x0E #x08) (#x0F #x09)
            (#x10 #x51) (#x11 #x57) (#x12 #x45) (#x13 #x52) (#x14 #x54) (#x15 #x59) (#x16 #x55) (#x17 #x49)
            (#x18 #x4F) (#x19 #x50) (#x1A #xDB) (#x1B #xDD) (#x1C #x0D) (#x1D #xA2) (#x1E #x41) (#x1F #x53)
            (#x20 #x44) (#x21 #x46) (#x22 #x47) (#x23 #x48) (#x24 #x4A) (#x25 #x4B) (#x26 #x4C) (#x27 #xBA)
            (#x28 #xDE) (#x29 #xC0) (#x2A #xA0) (#x2B #xDC) (#x2C #x5A) (#x2D #x58) (#x2E #x43) (#x2F #x56)
            (#x30 #x42) (#x31 #x4E) (#x32 #x4D) (#x33 #xBC) (#x34 #xBE) (#x35 #xBF) (#x36 #xA1) (#x37 #x6A)
            (#x38 #xA4) (#x39 #x20) (#x3A #x14) (#x3B #x70) (#x3C #x71) (#x3D #x72) (#x3E #x73) (#x3F #x74)
            (#x40 #x75) (#x41 #x76) (#x42 #x77) (#x43 #x78) (#x44 #x79) (#x45 #x90) (#x46 #x91) (#x47 #x24)
            (#x48 #x26) (#x49 #x21) (#x4A #x6D) (#x4B #x25) (#x4C #x0C) (#x4D #x27) (#x4E #x6B) (#x4F #x23)
            (#x50 #x28) (#x51 #x22) (#x52 #x2D) (#x53 #x2E) (#x54 #x2C) (#x56 #xE2) (#x57 #x7A) (#x58 #x7B)
            (#x11C #x0D) (#x11D #xA3) (#x135 #x6F) (#x137 #x2C) (#x138 #xA5) (#x146 #x03) (#x147 #x24)
            (#x148 #x26) (#x149 #x21) (#x14B #x25) (#x14D #x27) (#x14F #x23) (#x150 #x28) (#x151 #x22)
            (#x152 #x2D) (#x153 #x2E) (#x15B #x5B) (#x15C #x5C) (#x15D #x5D))
      do (setf (aref a i) v))
    a))

;; [WINESRC] dlls/win32u/message.c, get_user_thread_info (the thread's queue starts empty: xspe's boot reset of the
;; process's one queue; the focus and the ring's head are read from the host as they are now)
(defun msg-reset ()
  "a boot: the queue empty, no key down, no quit, the cursor at 0,0, the window ring read up to its head, the focus as
   the main window has it"
  (setq *msg-n* 0
        *msg-seen* (host-win-get 0 win-head)
        *msg-focus* (if (/= (logand (host-win-get 0 win-flags) win-focus) 0) 1 0)
        *msg-alt* 0 *msg-cx* 0 *msg-cy* 0 *msg-buttons* 0 *msg-cap* 0 *msg-cursor* 0 *msg-show* 0 *msg-said* 0)
  (dotimes (k 256)
    (setf (aref *msg-keys* k) 0 (aref *msg-async* k) 0))
  (dotimes (q +max-threads+)
    (setf (aref *msg-quit* q) 0 (aref *msg-quit-code* q) 0 (aref *msg-dl* q) 0))
  nil)

;;; ---- the queue --------------------------------------------------------------------------------------

;; [WINESRC] dlls/win32u/message.c, get_tick_count (the time of a message: GetTickCount's milliseconds)
(defun msg-now-ms ()
  "the host's clock in milliseconds, as GetTickCount gives it (the low 32 bits)"
  (wrap 32 (floor (w32-usec) 1000)))

;; [WINESRC] dlls/win32u/message.c, NtUserPostThreadMessage (the thread the message is for: GetCurrentThreadId)
(defun msg-tid () "the current thread's id" (thread-current))

;; [WINESRC] dlls/win32u/message.c, NtUserPostThreadMessage (the thread's index, +MAX-THREADS+ when none)
(defun msg-tix () "the current thread's index in the thread table, +MAX-THREADS+ when none" (thread-index-of (thread-current)))

;; [WINESRC] dlls/win32u/message.c, put_message_in_queue (dest_tid: the queue a window's message goes to; xspe's choice
;; of the main thread for a window and for the input: the gap named in the header)
(defun msg-main-tid () "the main thread's id (the window's and the input's thread)" (thread-id-of 0))

(defmacro msg-say-once (bit level &rest items)
  "say ITEMS at LEVEL the first time BIT is asked for (*MSG-SAID*)"
  `(when (= (logand *msg-said* ,bit) 0)
     (setq *msg-said* (logior *msg-said* ,bit))
     (say ,level ,@items)))

;; [WINESRC] server/queue.c, queue_hardware_message (no Wine function is the queue: xspe's array of the entries)
(defun msg-add (kind tid hwnd m wp lp time x y)
  "an entry at the end of the queue -> 1, or 0 when the queue is full (said once; the message is refused)"
  (declare (type u32 kind tid m time x y) (type u64 hwnd wp lp))
  (cond ((>= *msg-n* +msg-max+)
         (msg-say-once +said-full+ 0 "win32: the message queue is full (" (udec +msg-max+) " entries): a message is refused")
         0)
        (t (let ((i *msg-n*))
             (declare (type u32 i))
             (setf (aref *msg-kind* i) kind (aref *msg-tid* i) tid (aref *msg-hwnd* i) hwnd
                   (aref *msg-msg* i) m (aref *msg-wp* i) wp (aref *msg-lp* i) lp
                   (aref *msg-time* i) time (aref *msg-x* i) x (aref *msg-y* i) y))
           (setq *msg-n* (+ *msg-n* 1))
           (thread-wake +wait-msg+ 0)
           1)))

;; [WINESRC] server/queue.c, get_message (the entry taken is removed and the others keep their order)
(defun msg-del (i)
  "the entry I is removed: the entries after it move down one"
  (declare (type u32 i))
  (let ((n (- *msg-n* 1)))
    (declare (type u32 n))
    (loop for j of-type u32 from i below n
          do (setf (aref *msg-kind* j) (aref *msg-kind* (+ j 1)) (aref *msg-tid* j) (aref *msg-tid* (+ j 1))
                   (aref *msg-hwnd* j) (aref *msg-hwnd* (+ j 1)) (aref *msg-msg* j) (aref *msg-msg* (+ j 1))
                   (aref *msg-wp* j) (aref *msg-wp* (+ j 1)) (aref *msg-lp* j) (aref *msg-lp* (+ j 1))
                   (aref *msg-time* j) (aref *msg-time* (+ j 1)) (aref *msg-x* j) (aref *msg-x* (+ j 1))
                   (aref *msg-y* j) (aref *msg-y* (+ j 1))))
    (setq *msg-n* n))
  nil)

;; [WINESRC] dlls/win32u/message.c, check_hwnd_filter (0: any window) and the range of peek_message (0 0: any)
(defun msg-find (kind tid filter lo hi)
  "the first entry of KIND for thread TID whose window is FILTER (0: any) and whose message is LO..HI (0 0: any)
   -> its index, +MSG-MAX+ when none"
  (declare (type u32 kind tid lo hi) (type u64 filter))
  (let ((r +msg-max+) (any (if (and (= lo 0) (= hi 0)) 1 0)))
    (declare (type u32 r any))
    (dotimes (i *msg-n*)
      (when (and (= r +msg-max+) (= (aref *msg-kind* i) kind) (= (aref *msg-tid* i) tid)
                 (or (= filter 0) (= (aref *msg-hwnd* i) filter))
                 (or (= any 1) (and (>= (aref *msg-msg* i) lo) (<= (aref *msg-msg* i) hi))))
        (setq r i)))
    r))

;; [WINESRC] dlls/win32u/message.c, peek_message (the out fields of a message: MSG's hwnd, message, wParam, lParam,
;; time and pt)
(defun msg-take (i)
  "the entry I into *MSG-OUT*"
  (declare (type u32 i))
  (setf (aref *msg-out* 0) (aref *msg-hwnd* i) (aref *msg-out* 1) (aref *msg-msg* i)
        (aref *msg-out* 2) (aref *msg-wp* i) (aref *msg-out* 3) (aref *msg-lp* i)
        (aref *msg-out* 4) (aref *msg-time* i) (aref *msg-out* 5) (aref *msg-x* i)
        (aref *msg-out* 6) (aref *msg-y* i))
  nil)

;; [WINESRC] server/queue.c, get_quit_message (WM_QUIT with the exit code, no window, the time and the cursor's place)
(defun msg-quit-take (tix)
  "WM_QUIT of thread index TIX into *MSG-OUT*"
  (declare (type u32 tix))
  (setf (aref *msg-out* 0) 0 (aref *msg-out* 1) +wm-quit+ (aref *msg-out* 2) (aref *msg-quit-code* tix)
        (aref *msg-out* 3) 0 (aref *msg-out* 4) (msg-now-ms) (aref *msg-out* 5) *msg-cx*
        (aref *msg-out* 6) *msg-cy*)
  nil)

;; [WINESRC] dlls/win32u/message.c, peek_message (the order: posted, quit, input; a sent message and WM_PAINT and the
;; timers are not made)
(defun msg-peek (hwnd lo hi rm)
  "the first message of the current thread that passes the filter (HWND, LO..HI), into *MSG-OUT*, and removed when
   REMOVE is 1 -> 1 found, 0 none"
  (declare (type u64 hwnd) (type u32 lo hi remove))
  (let* ((tid (msg-tid)) (tix (msg-tix)) (i (msg-find 0 tid hwnd lo hi)))
    (declare (type u32 tid tix i))
    (cond ((/= i +msg-max+)
           (msg-take i)
           (when (= rm 1) (msg-del i))
           1)
          ((and (< tix +max-threads+) (= (aref *msg-quit* tix) 1))
           (msg-quit-take tix)
           (when (= rm 1) (setf (aref *msg-quit* tix) 0))
           1)
          (t (setq i (msg-find 1 tid hwnd lo hi))
             (cond ((/= i +msg-max+)
                    (msg-take i)
                    (when (= rm 1) (msg-del i))
                    1)
                   (t 0))))))

;; [WINESRC] dlls/win32u/message.c, peek_message (the MSG the caller gets: the guest's layout of MSG, 48 bytes on x64)
;; [WINESRC] include/winuser.h, struct tagMSG (hwnd 0, message 8, wParam 16, lParam 24, time 32, pt 36)
(defun msg-store (at)
  "the message in *MSG-OUT* written to the guest's MSG at AT (0: nothing)"
  (declare (type u64 at))
  (when (/= at 0)
    (mem-write 64 at (aref *msg-out* 0) :le)
    (mem-write 32 (+ at 8) (aref *msg-out* 1) :le)
    (mem-write 64 (+ at 16) (aref *msg-out* 2) :le)
    (mem-write 64 (+ at 24) (aref *msg-out* 3) :le)
    (mem-write 32 (+ at 32) (aref *msg-out* 4) :le)
    (mem-write 32 (+ at 36) (aref *msg-out* 5) :le)
    (mem-write 32 (+ at 40) (aref *msg-out* 6) :le))
  nil)

;; [WINESRC] include/winuser.h, struct tagMSG (the guest's MSG read for TranslateMessage: hwnd, message, wParam, lParam)
(defun msg-load (at)
  "the guest's MSG at AT into *MSG-IN* (hwnd, message, wParam, lParam)"
  (declare (type u64 at))
  (setf (aref *msg-in* 0) (mem-read 64 at :le)
        (aref *msg-in* 1) (mem-read 32 (+ at 8) :le)
        (aref *msg-in* 2) (mem-read 64 (+ at 16) :le)
        (aref *msg-in* 3) (mem-read 64 (+ at 24) :le))
  nil)

;;; ---- the key states and the input -------------------------------------------------------------------

;; [WINESRC] server/queue.c, set_input_key_state (down: the toggle flips on a change to down, and the down bits are set;
;; up: the 80h bit is cleared)
(defun msg-set-key (key down)
  "KEY's state: DOWN (C0h, 80h) sets it down, 0 up"
  (declare (type u32 key down))
  (if (/= down 0)
      (progn (when (= (logand (aref *msg-keys* key) #x80) 0)
               (setf (aref *msg-keys* key) (logxor (aref *msg-keys* key) 1)))
             (setf (aref *msg-keys* key) (logior (aref *msg-keys* key) down)))
      (setf (aref *msg-keys* key) (logand (aref *msg-keys* key) (lognot #x80))))
  nil)

;; [WINESRC] server/queue.c, update_key_state (the aggregate keys: Control, Menu and Shift are a left or right key down)
(defun msg-set-agg (vk)
  "the aggregate of VK's left and right keys, when VK is one of them"
  (declare (type u32 vk))
  (cond ((or (= vk +vk-lcontrol+) (= vk +vk-rcontrol+))
         (msg-set-key +vk-control+ (logand (logior (aref *msg-keys* +vk-lcontrol+) (aref *msg-keys* +vk-rcontrol+)) #x80)))
        ((or (= vk +vk-lmenu+) (= vk +vk-rmenu+))
         (msg-set-key +vk-menu+ (logand (logior (aref *msg-keys* +vk-lmenu+) (aref *msg-keys* +vk-rmenu+)) #x80)))
        ((or (= vk +vk-lshift+) (= vk +vk-rshift+))
         (msg-set-key +vk-shift+ (logand (logior (aref *msg-keys* +vk-lshift+) (aref *msg-keys* +vk-rshift+)) #x80))))
  nil)

;; [WINESRC] dlls/win32u/message.c, process_keyboard_message (the left and right shift, control and menu keys are
;; delivered as the one key)
(defun msg-map-vk (vk)
  "the message's virtual key: the left and right shift, control and menu keys are the one key (message.c, peek)"
  (declare (type u32 vk))
  (cond ((or (= vk +vk-lshift+) (= vk +vk-rshift+)) +vk-shift+)
        ((or (= vk +vk-lcontrol+) (= vk +vk-rcontrol+)) +vk-control+)
        ((or (= vk +vk-lmenu+) (= vk +vk-rmenu+)) +vk-menu+)
        (t vk)))

;; [WINESRC] server/queue.c, queue_keyboard_message (WM_SYSKEY* for Alt and for F10; the state is the one before the
;; event; alt_pressed is the desktop's)
(defun msg-sys-code (vk press ctl alt)
  "the message code of VK's change (PRESS 1 down): WM_KEY* or WM_SYSKEY* as the server makes it; sets *MSG-ALT*"
  (declare (type u32 vk press ctl alt))
  (cond ((or (= vk +vk-lmenu+) (= vk +vk-rmenu+))
         (cond ((= press 0)
                (if (and (/= alt 0) (/= *msg-alt* 0))
                    (progn (setq *msg-alt* 0) +wm-syskeyup+)
                    +wm-keyup+))
               ((/= ctl 0) +wm-keydown+)
               (t (setq *msg-alt* 1) +wm-syskeydown+)))
        ((or (= vk +vk-lcontrol+) (= vk +vk-rcontrol+))
         (cond ((= press 0)
                (if (/= alt 0)
                    (progn (setq *msg-alt* 0) +wm-syskeyup+)
                    +wm-keyup+))
               (t +wm-keydown+)))
        ((= vk +vk-f10+)
         (setq *msg-alt* 0)
         (if (= press 0) +wm-syskeyup+ +wm-syskeydown+))
        ((or (/= ctl 0) (= alt 0)) (if (= press 0) +wm-keyup+ +wm-keydown+))
        (t (setq *msg-alt* 0)
           (if (= press 0) +wm-syskeyup+ +wm-syskeydown+))))

;; [WINESRC] server/queue.c, queue_hardware_message (MK_* of the desktop's key states)
(defun msg-mk ()
  "the MK_ flags of the held buttons and the shift and control keys"
  (logior (if (/= (logand (aref *msg-keys* +vk-lbutton+) #x80) 0) +mk-lbutton+ 0)
          (if (/= (logand (aref *msg-keys* +vk-rbutton+) #x80) 0) +mk-rbutton+ 0)
          (if (/= (logand (aref *msg-keys* +vk-shift+) #x80) 0) +mk-shift+ 0)
          (if (/= (logand (aref *msg-keys* +vk-control+) #x80) 0) +mk-control+ 0)))

;; [WINESRC] server/queue.c, queue_hardware_message (the QS_KEY case: the Alt bit of lParam, the extended bit, the shift
;; keys' extended bit cleared); the repeat and the transition bits are as Windows documents them (*(unverified)*:
;; Wine's driver that sets them is not in this tree)
(defun msg-key-event (vk scan press time)
  "a key VK (set-1 SCAN, bit 8 the E0h prefix) went PRESS (1) or up, at TIME ms: its state and its message on the queue
   (input kind, the main window), while the main window has the focus"
  (declare (type u32 vk scan press time))
  (let* ((before (logand (aref *msg-keys* vk) #x80))
         (ctl (logand (aref *msg-keys* +vk-control+) #x80))
         (alt (logand (aref *msg-keys* +vk-menu+) #x80))
         (code (msg-sys-code vk press ctl alt))
         (mvk (msg-map-vk vk))
         (lp (logior 1 (ash (logand scan #xFF) 16))))
    (declare (type u32 before ctl alt code mvk) (type u64 lp))
    (msg-set-key vk (if (= press 1) #xC0 0))
    (msg-set-agg vk)
    (when (logbitp 8 scan) (setq lp (logior lp (ash 1 24))))
    (when (= mvk +vk-shift+) (setq lp (logand lp (lognot (ash 1 24)))))
    (when (/= (logand (aref *msg-keys* +vk-menu+) #x80) 0) (setq lp (logior lp (ash 1 29))))
    (when (or (= press 0) (/= before 0)) (setq lp (logior lp (ash 1 30))))
    (when (= press 0) (setq lp (logior lp (ash 1 31))))
    (when (= *msg-focus* 1)
      (let ((main (wnd-main)))
        (declare (type u64 main))
        (when (/= main 0)
          (msg-add 1 (msg-main-tid) main code mvk lp time *msg-cx* *msg-cy*)))))
  nil)

;; [WINESRC] dlls/win32u/message.c, peek_message's key path (the usage of a host key event: its set-1 code by
;; *HID-SET1*, then the virtual key; a usage with no code is ignored)
(defun msg-key-usage (e)
  "the host key event E (usage in bits 0..15, bit 16 down): its message"
  (declare (type u32 e))
  (let ((usage (logand e #xFFFF)))
    (declare (type u32 usage))
    (when (< usage 232)
      (let ((set1 (aref *hid-set1* usage)))
        (declare (type u32 set1))
        (when (/= set1 0)
          (let ((vk (aref *msg-vsc-vk* (logand set1 #x1FF))))
            (declare (type u32 vk))
            (when (/= vk 0)
              (msg-key-event vk set1 (if (logbitp 16 e) 1 0) (msg-now-ms)))))))
    nil))

;; [WINESRC] dlls/win32u/input.c, the desktop-level key states: the held and the pressed-since bits (C0h), as
;; server/queue.c's update_key_state gives them; the host's keys are the events of HOST-KEY-EVENT (docs/hid.md)
(defun msg-pump-keys ()
  "the host's key events, oldest first, while the queue has room for them"
  (let ((go 1))
    (declare (type u32 go))
    (loop while (and (= go 1) (< *msg-n* (- +msg-max+ +msg-room+)))
          do (let ((e (host-key-event)))
               (declare (type u32 e))
               (if (= e 0)
                   (setq go 0)
                   (msg-key-usage e))))
    nil))

;; [WINESRC] dlls/win32u/message.c, process_mouse_message (WM_MOUSEMOVE and the buttons' messages: the place is the
;; client point of the main window, the wParam the MK_ flags)
(defun msg-button (vk down x y time)
  "the button VK went DOWN (1) or up: its state, and its message at X Y (queued when the main window has the focus)"
  (declare (type u32 vk down x y time))
  (msg-set-key vk (if (= down 1) #xC0 0))
  (when (= *msg-focus* 1)
    (let ((main (wnd-main)) (code 0))
      (declare (type u64 main) (type u32 code))
      (when (/= main 0)
        (setq code (cond ((= vk +vk-lbutton+) (if (= down 1) +wm-lbuttondown+ +wm-lbuttonup+))
                         (t (if (= down 1) +wm-rbuttondown+ +wm-rbuttonup+))))
        (msg-add 1 (msg-main-tid) main code (msg-mk) (logior x (ash y 16)) time x y))))
  nil)

;; [WINESRC] dlls/win32u/message.c, process_mouse_message (the place of a pointer message); HOST-POINTER's place is the
;; touch panel's: x in bits 16..31, y in bits 0..15 of 0..65535 across the window (docs/hid.md, "Pointer")
(defun msg-pump-pointer ()
  "the host's pointer: the place (while a button is held) and the buttons' changes, as messages"
  (let* ((p0 (host-pointer 0)) (p1 (host-pointer 1))
         (lb (if (logbitp 32 p0) 1 0)) (rb (if (logbitp 32 p1) 1 0))
         (time (msg-now-ms)))
    (declare (type u64 p0 p1) (type u32 lb rb time))
    (when (or (= lb 1) (= rb 1))
      (let* ((src (if (= lb 1) p0 p1))
             (pix (host-win-get 0 win-pixels))
             (w (ldb (byte 16 0) pix)) (h (ldb (byte 16 16) pix))
             (x (ash (* (ldb (byte 16 16) src) w) -16))
             (y (ash (* (ldb (byte 16 0) src) h) -16)))
        (declare (type u64 src pix x y) (type u32 w h))
        (when (or (/= x *msg-cx*) (/= y *msg-cy*))
          (setq *msg-cx* x *msg-cy* y)
          (when (= *msg-focus* 1)
            (let ((main (wnd-main)))
              (declare (type u64 main))
              (when (/= main 0)
                (msg-add 1 (msg-main-tid) main +wm-mousemove+ (msg-mk) (logior x (ash y 16)) time x y)))))))
    (let ((old *msg-buttons*))
      (declare (type u32 old))
      (when (/= (logand old 1) lb) (msg-button +vk-lbutton+ lb *msg-cx* *msg-cy* time))
      (when (/= (logand old 2) (* rb 2)) (msg-button +vk-rbutton+ rb *msg-cx* *msg-cy* time)))
    (setq *msg-buttons* (logior lb (ash rb 1))))
  nil)

;; [WINESRC] dlls/win32u/window.c, show_window (WM_ACTIVATE with WA_ACTIVE and lParam 0); the focus pair and the loss
;; (WA_INACTIVE, WM_KILLFOCUS) are as Windows documents them (*(unverified)*: Wine's loss is not read here)
(defun msg-release-keys ()
  "every key up with no message: the focus is lost (the gap named in the header)"
  (dotimes (k 256)
    (setf (aref *msg-keys* k) (logand (aref *msg-keys* k) (lognot #x80))))
  (setq *msg-alt* 0)
  nil)

;; [WINESRC] dlls/win32u/window.c, show_window (WM_SIZE with the client size as lParam, SIZE_MINIMIZED with lParam 0):
;; the window ring's events of the main window, as posted messages (Wine sends them: the gap in the header)
(defun msg-window-event (kind arg time)
  "a window event of KIND (win-ev-*) with ARG at TIME ms: its messages (the main window's)"
  (declare (type u32 kind arg time))
  (let ((main (wnd-main)) (tid (msg-main-tid)))
    (declare (type u64 main) (type u32 tid))
    (when (/= main 0)
      (cond ((= kind win-ev-close)
             (msg-add 0 tid main +wm-close+ 0 0 time *msg-cx* *msg-cy*))
            ((= kind win-ev-focus)
             (let ((on (if (/= arg 0) 1 0)))
               (declare (type u32 on))
               (when (/= on *msg-focus*)
                 (setq *msg-focus* on)
                 (cond ((= on 1)
                        (msg-add 0 tid main +wm-activate+ +wa-active+ 0 time *msg-cx* *msg-cy*)
                        (msg-add 0 tid main +wm-setfocus+ 0 0 time *msg-cx* *msg-cy*))
                       (t (msg-release-keys)
                          (msg-add 0 tid main +wm-activate+ +wa-inactive+ 0 time *msg-cx* *msg-cy*)
                          (msg-add 0 tid main +wm-killfocus+ 0 0 time *msg-cx* *msg-cy*))))))
            ((= kind win-ev-resize)
             (msg-add 0 tid main +wm-size+ +size-restored+ arg time *msg-cx* *msg-cy*))
            ((= kind win-ev-minimise)
             (if (/= arg 0)
                 (msg-add 0 tid main +wm-size+ +size-minimized+ 0 time *msg-cx* *msg-cy*)
                 (msg-add 0 tid main +wm-size+ +size-restored+ (host-win-get 0 win-pixels) time *msg-cx* *msg-cy*))))))
  nil)

;; [WINESRC] dlls/win32u/window.c, the window system's events as Wine's driver posts them (the ring's count is this
;; file's own: lib/window.lisp's WINDOW-EVENTS keeps the run loop's)
(defun msg-pump-window ()
  "the window ring's events since the last call, oldest first (lost ones counted as in WINDOW-EVENTS)"
  (let ((head (host-win-get 0 win-head)))
    (declare (type u32 head))
    (when (> (wrap 32 (- head *msg-seen*)) win-ring)
      (setq *msg-seen* (wrap 32 (- head win-ring))))
    (loop while (/= *msg-seen* head)
          do (let ((k (host-win-ring-kind *msg-seen*)) (arg (host-win-ring-arg *msg-seen*))
                   (ns (host-win-ring-ns *msg-seen*)))
               (declare (type u32 k arg) (type u64 ns))
               (when (= (ldb (byte 8 8) k) 0)
                 (msg-window-event (ldb (byte 8 0) k) arg (wrap 32 (floor ns 1000000))))
               (setq *msg-seen* (wrap 32 (+ *msg-seen* 1)))))
    nil))

;; the reads of the host: the window system is drained (HOST-WIN-PUMP), then the ring, the keys and the pointer
(defun msg-pump ()
  "the host's window, keys and pointer, read into the queue (the calls that read messages or input make this)"
  (host-win-pump)
  (msg-pump-window)
  (msg-pump-keys)
  (msg-pump-pointer)
  nil)

;;; ---- the posts ----------------------------------------------------------------------------------------

;; [WINESRC] dlls/win32u/message.c, NtUserPostMessage (hwnd 0: the thread's own; HWND_BROADCAST not made)
(defun msg-post-message (hwnd m wp lp)
  "PostMessage: the message to HWND's thread (the main thread), or to the calling thread when HWND is 0 -> 1 or 0"
  (declare (type u64 hwnd wp lp) (type u32 m))
  (cond ((= hwnd +hwnd-broadcast+)
         (msg-say-once +said-broadcast+ 0 "win32: NtUserPostMessage to HWND_BROADCAST is not made (no broadcast): FALSE")
         0)
        ((= hwnd 0) (msg-add 0 (msg-tid) 0 m wp lp (msg-now-ms) *msg-cx* *msg-cy*))
        (t (msg-add 0 (msg-main-tid) hwnd m wp lp (msg-now-ms) *msg-cx* *msg-cy*))))

;; [WINESRC] dlls/win32u/message.c, NtUserPostThreadMessage (a thread that does not exist: FALSE)
(defun msg-post-thread (thread m wp lp)
  "PostThreadMessage to THREAD (its id) -> 1, or 0 when no such thread is"
  (declare (type u32 thread m) (type u64 wp lp))
  (if (= (thread-index-of thread) +max-threads+)
      0
      (msg-add 0 thread 0 m wp lp (msg-now-ms) *msg-cx* *msg-cy*)))

;; [WINESRC] dlls/win32u/message.c, NtUserPostQuitMessage (the current thread's flag; server/queue.c, post_quit_message)
(defun msg-post-quit (code)
  "PostQuitMessage: the current thread's WM_QUIT with CODE (its flag; a wait is woken) -> 1"
  (declare (type u32 code))
  (let ((tix (msg-tix)))
    (declare (type u32 tix))
    (when (< tix +max-threads+)
      (setf (aref *msg-quit* tix) 1 (aref *msg-quit-code* tix) code)
      (thread-wake +wait-msg+ 0)))
  1)

;; [WINESRC] dlls/win32u/message.c, NtUserTranslateMessage (the key's characters are posted as WM_CHAR, or WM_SYSCHAR
;; for a SYSKEYDOWN, with the key's lParam; VK_PACKET posts the low word of the character; the IME key is not made)
(declaim (type (simple-array u8 (10)) *msg-shift-digit*))
(defparameter *msg-shift-digit*   ; the shifted digits 0..9 of the US layout: ) ! @ # $ % ^ & * (
  (make-array 10 :element-type 'u8 :initial-contents '(41 33 64 35 36 37 94 38 42 40)))

;; [WINESRC] dlls/win32u/input.c, the US table's characters (kbdus_tables: vk_to_wchar_table with its modifiers; the
;; shift and the caps lock as the modifiers give them, Ctrl and a letter the control code)
(defun msg-char-of (vk shift caps num ctl)
  "the character of the virtual key VK with the states SHIFT, CAPS (the toggle), NUM (the toggle) and CTL (each 1 or 0),
   US layout; 0 for none"
  (declare (type u32 vk shift caps num ctl))
  (let* ((up (logxor shift caps))
         (c 0))
    (declare (type u32 up c))
    (cond ((and (>= vk #x41) (<= vk #x5A))
           (setq c (if (= up 1) vk (+ vk #x20)))
           (when (= ctl 1) (setq c (logand c #x1F))))
          ((and (>= vk #x30) (<= vk #x39))
           (setq c (if (= shift 1) (aref *msg-shift-digit* (- vk #x30)) vk)))
          ((and (>= vk #x60) (<= vk #x69)) (setq c (if (= num 1) (+ #x30 (- vk #x60)) 0)))
          ((= vk #x6A) (setq c 42))            ; '*'
          ((= vk #x6B) (setq c 43))            ; '+'
          ((= vk #x6D) (setq c 45))            ; '-'
          ((= vk #x6E) (setq c 46))            ; '.'
          ((= vk #x6F) (setq c 47))            ; '/'
          ((= vk #x20) (setq c 32))
          ((= vk #x0D) (setq c 13))
          ((= vk #x08) (setq c 8))
          ((= vk #x09) (setq c 9))
          ((= vk #x1B) (setq c 27))
          ((= vk #xBA) (setq c (if (= shift 1) 58 59)))    ; ':' ';'
          ((= vk #xBB) (setq c (if (= shift 1) 43 61)))    ; '+' '='
          ((= vk #xBC) (setq c (if (= shift 1) 60 44)))    ; '<' ','
          ((= vk #xBD) (setq c (if (= shift 1) 95 45)))    ; '_' '-'
          ((= vk #xBE) (setq c (if (= shift 1) 62 46)))    ; '>' '.'
          ((= vk #xBF) (setq c (if (= shift 1) 63 47)))    ; '?' '/'
          ((= vk #xC0) (setq c (if (= shift 1) 126 96)))   ; '~' '`'
          ((= vk #xDB) (setq c (if (= shift 1) 123 91)))   ; '{' '['
          ((= vk #xDC) (setq c (if (= shift 1) 124 92)))   ; '|' '\'
          ((= vk #xDD) (setq c (if (= shift 1) 125 93)))   ; '}' ']'
          ((= vk #xDE) (setq c (if (= shift 1) 34 39))))   ; '"' '\''
    c))

;; [WINESRC] dlls/win32u/input.c, NtUserToUnicodeEx (the states as the desktop keeps them)
(defun msg-char (vk)
  "the character of the virtual key VK with the current states, 0 for none"
  (declare (type u32 vk))
  (msg-char-of vk
               (if (/= (logand (aref *msg-keys* +vk-shift+) #x80) 0) 1 0)
               (logand (aref *msg-keys* +vk-capital+) 1)
               (logand (aref *msg-keys* +vk-numlock+) 1)
               (if (/= (logand (aref *msg-keys* +vk-control+) #x80) 0) 1 0)))

;; [WINESRC] dlls/win32u/message.c, NtUserTranslateMessage (the key message's characters, posted in the order given)
(defun msg-translate (at)
  "TranslateMessage of the MSG at AT -> 1 for a key message (its character posted), else 0"
  (declare (type u64 at))
  (msg-load at)
  (let ((hwnd (aref *msg-in* 0)) (m (aref *msg-in* 1)) (wp (aref *msg-in* 2)) (lp (aref *msg-in* 3)))
    (declare (type u64 hwnd wp lp) (type u32 m))
    (cond ((or (< m +wm-keyfirst+) (> m +wm-keylast+)) 0)
          ((or (= m +wm-keyup+) (= m +wm-syskeyup+)) 1)
          ((and (/= m +wm-keydown+) (/= m +wm-syskeydown+)) 1)
          ((= wp #xE5)
           (msg-say-once +said-ime+ 0 "win32: TranslateMessage of VK_PROCESSKEY (the IME): not made")
           0)
          ((= wp #xE7)
           (msg-add 0 (msg-main-tid) hwnd (if (= m +wm-keydown+) +wm-char+ +wm-syschar+)
                    (ash lp -16) (logand lp #xFFFF) (msg-now-ms) *msg-cx* *msg-cy*)
           1)
          (t (let ((c (msg-char wp)))
               (declare (type u32 c))
               (when (/= c 0)
                 (msg-add 0 (msg-main-tid) hwnd (if (= m +wm-keydown+) +wm-char+ +wm-syschar+) c lp
                          (msg-now-ms) *msg-cx* *msg-cy*)))
             1))))

;;; ---- the reads ----------------------------------------------------------------------------------------

;; [WINESRC] dlls/win32u/message.c, NtUserPeekMessage (MSG out only when found; PM_REMOVE; a NULL MSG gives FALSE
;; after the removal, its last-error not set here)
(defun msg-peek-message (out hwnd lo hi flags)
  "PeekMessage -> 1 when a message was found (written to OUT), else 0"
  (declare (type u64 out hwnd) (type u32 lo hi flags))
  (msg-pump)
  (let ((got (msg-peek hwnd lo hi (logand flags +pm-remove+))))
    (declare (type u32 got))
    (cond ((= got 0) 0)
          ((= out 0) 0)
          (t (msg-store out) 1))))

;; [WINESRC] dlls/win32u/message.c, NtUserGetMessage (waits for a message; 0 for WM_QUIT, 1 otherwise, -1 when it cannot wait)
(defun msg-get-message (out hwnd lo hi)
  "GetMessage: a message is taken (written to OUT) -> 0 for WM_QUIT, 1 otherwise; with none, the thread waits (the call
   is made again) -> 0; -1 (FFFFFFFFh) when the thread cannot wait (a nested call: said once)"
  (declare (type u64 out hwnd) (type u32 lo hi))
  (msg-pump)
  (cond ((= (msg-peek hwnd lo hi 1) 1)
         (msg-store out)
         (if (= (aref *msg-out* 1) +wm-quit+) 0 1))
        ((= (thread-block +wait-msg+ 0 +msg-poll-us+) 1) 0)
        (t (msg-say-once +said-nest+ 0 "win32: GetMessage with no message in a nested call (the thread cannot wait): -1")
           #xFFFFFFFF)))

;; [WINESRC] dlls/win32u/message.c, NtUserGetQueueStatus (the wake bits of the queue: MAKELONG(changed & flags, wake & flags);
;; changed is taken as wake: *(unverified)* Wine's changed bits are cleared by the reads, not made here)
(defun msg-qs-bit (m)
  "the QS_ bit of an entry's message M (keys, the mouse's move and buttons), 0 for the others"
  (declare (type u32 m))
  (cond ((and (>= m +wm-keyfirst+) (<= m +wm-keylast+)) +qs-key+)
        ((= m +wm-mousemove+) +qs-mousemove+)
        ((and (> m +wm-mousemove+) (<= m +wm-mouselast+)) +qs-mousebutton+)
        (t 0)))

;; [WINESRC] dlls/win32u/message.c, NtUserGetQueueStatus (the flags check, and the wake of the current thread's queue)
(defun msg-queue-status (flags)
  "GetQueueStatus(FLAGS) -> MAKELONG(changed & flags, wake & flags); 0 for a flag outside QS_ALLINPUT | QS_ALLPOSTMESSAGE |
   QS_SMRESULT (the error not set here)"
  (declare (type u32 flags))
  (if (/= (logand flags (lognot (logior +qs-allinput+ +qs-allpostmessage+ +qs-smresult+))) 0)
      0
      (let ((wake 0) (tid (msg-tid)) (tix (msg-tix)))
        (declare (type u32 wake tid tix))
        (msg-pump)
        (when (and (< tix +max-threads+) (= (aref *msg-quit* tix) 1))
          (setq wake (logior wake +qs-postmessage+ +qs-allpostmessage+)))
        (dotimes (i *msg-n*)
          (when (= (aref *msg-tid* i) tid)
            (if (= (aref *msg-kind* i) 0)
                (setq wake (logior wake +qs-postmessage+ +qs-allpostmessage+))
                (setq wake (logior wake (msg-qs-bit (aref *msg-msg* i)))))))
        (logior (logand wake flags) (ash (logand wake flags) 16)))))

;; [WINESRC] dlls/win32u/message.c, NtUserMsgWaitForMultipleObjectsEx (the handles: not waited on, WAIT_FAILED said once;
;; with none: the queue's wake, WAIT_TIMEOUT for a zero or passed time limit; INFINITE is no limit)
(defun msg-wait-timed (timeout)
  "the wait for a message of TIMEOUT ms, its deadline kept per thread: blocked (0, the call is made again), or
   WAIT_TIMEOUT when the deadline has passed"
  (declare (type u32 timeout))
  (let ((tix (msg-tix)) (now (w32-usec)))
    (declare (type u32 tix) (type u64 now))
    (cond ((>= tix +max-threads+)
           (thread-block +wait-msg+ 0 +msg-poll-us+)
           0)
          (t (when (= (aref *msg-dl* tix) 0)
               (setf (aref *msg-dl* tix) (+ now (* timeout 1000))))
             (cond ((>= now (aref *msg-dl* tix))
                    (setf (aref *msg-dl* tix) 0)
                    +wait-timeout+)
                   (t (let ((left (- (aref *msg-dl* tix) now)))
                        (declare (type u64 left))
                        (cond ((= (thread-block +wait-msg+ 0 (min left +msg-poll-us+)) 1) 0)
                              (t (setf (aref *msg-dl* tix) 0)
                                 (msg-say-once +said-nest+ 0 "win32: a wait for a message in a nested call (the thread cannot wait): WAIT_FAILED")
                                 +wait-failed+)))))))))

;; [WINESRC] dlls/win32u/message.c, NtUserMsgWaitForMultipleObjectsEx
(defun msg-wait-objects (n timeout)
  "MsgWaitForMultipleObjectsEx with COUNT handles (none made) and TIMEOUT ms (FFFFFFFFh: INFINITE) -> WAIT_OBJECT_0 when a
   message waits, else the wait's result"
  (declare (type u32 n timeout))
  (cond ((> n 63) +wait-failed+)
        ((> n 0)
         (msg-say-once +said-handles+ 0 "win32: MsgWaitForMultipleObjectsEx with handles: the handles are not waited on: WAIT_FAILED")
         +wait-failed+)
        (t (msg-pump)
           (let ((tid (msg-tid)) (tix (msg-tix)) (pending 0))
             (declare (type u32 tid tix pending))
             (when (and (< tix +max-threads+) (= (aref *msg-quit* tix) 1)) (setq pending 1))
             (dotimes (i *msg-n*)
               (when (= (aref *msg-tid* i) tid) (setq pending 1)))
             (cond ((= pending 1)
                    (when (< tix +max-threads+) (setf (aref *msg-dl* tix) 0))
                    +wait-object-0+)
                   ((= timeout 0) +wait-timeout+)
                   ((= timeout #xFFFFFFFF)
                    (if (= (thread-block +wait-msg+ 0 +msg-poll-us+) 1)
                        0
                        (progn (msg-say-once +said-nest+ 0 "win32: a wait for a message in a nested call (the thread cannot wait): WAIT_FAILED")
                               +wait-failed+)))
                   (t (msg-wait-timed timeout)))))))

;;; ---- the key states, the cursor and the capture --------------------------------------------------------

;; [WINESRC] dlls/win32u/input.c, NtUserGetKeyState ((signed char) of the state & 81h, as a SHORT)
(defun msg-key-state (vk)
  "GetKeyState(VK): the state's bits 80h and 01h as a signed SHORT (16 bits)"
  (declare (type u32 vk))
  (let ((v (logand (aref *msg-keys* (logand vk #xFF)) #x81)))
    (declare (type u32 v))
    (if (logbitp 7 v) (logior #xFF00 v) v)))

;; [WINESRC] dlls/win32u/input.c, NtUserGetAsyncKeyState (0001h when pressed since the last call, 8000h when down; key
;; outside 0..255: 0)
(defun msg-async-state (key)
  "GetAsyncKeyState(KEY) as a SHORT"
  (declare (type s32 key))
  (if (or (< key 0) (>= key 256))
      0
      (let* ((state (aref *msg-keys* key)) (prev (aref *msg-async* key)) (ret 0))
        (declare (type u32 state prev ret))
        (setf (aref *msg-async* key) state)
        (when (and (logbitp 7 state) (not (logbitp 7 prev))) (setq ret (logior ret #x0001)))
        (when (logbitp 7 state) (setq ret (logior ret #x8000)))
        ret)))

;; [WINESRC] dlls/win32u/input.c, NtUserGetKeyboardState (256 bytes, each state & 81h; the state's zeroed when unread)
(defun msg-keyboard-state (at)
  "GetKeyboardState: the 256 states at AT (each & 81h) -> 1 (0 for a NULL buffer)"
  (declare (type u64 at))
  (cond ((= at 0) 0)
        (t (dotimes (i 256)
             (mem-write 8 (+ at i) (logand (aref *msg-keys* i) #x81)))
           1)))

;; [WINESRC] dlls/win32u/input.c, NtUserGetCursorPos (a NULL POINT: FALSE; the POINT written as two LONGs)
(defun msg-get-cursor-pos (pt)
  "GetCursorPos: the place (main window's pixels) into the POINT at PT -> 1, or 0 for a NULL POINT"
  (declare (type u64 pt))
  (cond ((= pt 0) 0)
        (t (mem-write 32 pt *msg-cx* :le)
           (mem-write 32 (+ pt 4) *msg-cy* :le)
           1)))

;; [WINESRC] dlls/win32u/input.c, NtUserSetCursorPos (the server's set_cursor moves the desktop's pointer; the host's
;; pointer is not moved here: FALSE, said once)
(defun msg-set-cursor-pos ()
  "SetCursorPos: the host's pointer does not move (no warp in the window host) -> 0"
  (msg-say-once +said-setcursor+ 0 "win32: SetCursorPos: the host's pointer is not moved (no warp in the window host): FALSE")
  0)

;; [WINESRC] dlls/win32u/input.c, set_capture_window (the previous capture window is returned; WM_CAPTURECHANGED to it is
;; not sent here)
(defun msg-set-capture (hwnd)
  "SetCapture(HWND) -> the previous capture window (0 for none)"
  (declare (type u64 hwnd))
  (let ((prev *msg-cap*))
    (declare (type u64 prev))
    (msg-say-once +said-capture+ 0 "win32: SetCapture: WM_CAPTURECHANGED is not sent (the capture is kept as state)")
    (setq *msg-cap* hwnd)
    prev))

;; [WINESRC] dlls/win32u/input.c, NtUserReleaseCapture (set_capture_window (0): TRUE)
(defun msg-release-capture ()
  "ReleaseCapture: the capture is cleared -> 1"
  (setq *msg-cap* 0)
  1)

;; [WINESRC] dlls/win32u/cursoricon.c, NtUserShowCursor (the show count goes up or down by one; server/queue.c, set_cursor)
(defun msg-show-cursor (show)
  "ShowCursor(SHOW): the count moves by one -> the new count (two's complement)"
  (declare (type s32 show))
  (setq *msg-show* (if (/= show 0) (+ *msg-show* 1) (- *msg-show* 1)))
  (ldb (byte 32 0) *msg-show*))

;; [WINESRC] dlls/win32u/cursoricon.c, NtUserSetCursor (the previous cursor handle is returned; the drawing is the driver's)
(defun msg-set-cursor (cursor)
  "SetCursor(CURSOR) -> the previous cursor handle (the drawing is not made: the host draws no cursor image)"
  (declare (type u64 cursor))
  (let ((prev *msg-cursor*))
    (declare (type u64 prev))
    (setq *msg-cursor* cursor)
    prev))

;; [WINESRC] dlls/win32u/input.c, NtUserClipCursor (NULL releases a clip: TRUE; a clip is not confined here: FALSE, said once)
(defun msg-clip-cursor (rect)
  "ClipCursor(RECT): no clip is ever set, so NULL is TRUE; a rectangle is refused (FALSE)"
  (declare (type u64 rect))
  (cond ((= rect 0) 1)
        (t (msg-say-once +said-clip+ 0 "win32: ClipCursor: the host's pointer is not clipped (no confinement in the window host): FALSE")
           0)))

;; [WINESRC] dlls/win32u/rawinput.c, NtUserGetRawInputDeviceList (the error is (UINT)-1; no raw device is made here)
(defun msg-raw-list ()
  "GetRawInputDeviceList: not made (no raw input) -> (UINT)-1"
  (msg-say-once +said-rawlist+ 0 "win32: GetRawInputDeviceList: no raw input device is listed (raw input is not made): (UINT)-1")
  +wait-failed+)

;; [WINESRC] dlls/win32u/rawinput.c, NtUserGetRawInputData (the error is (UINT)-1: the data is not made)
(defun msg-raw-data ()
  "GetRawInputData: not made (no raw input) -> (UINT)-1"
  (msg-say-once +said-rawdata+ 0 "win32: GetRawInputData: raw input is not made: (UINT)-1")
  +wait-failed+)

;; [WINESRC] dlls/win32u/rawinput.c, NtUserRegisterRawInputDevices (FALSE: the devices are not registered)
(defun msg-raw-register ()
  "RegisterRawInputDevices: not made (no raw input) -> FALSE"
  (msg-say-once +said-rawreg+ 0 "win32: RegisterRawInputDevices: raw input is not made: FALSE")
  0)

;; [WINESRC] dlls/win32u/input.c, NtUserGetKeyboardLayout (the default locale's layout, LANGID twice: en-US)
(defun msg-keyboard-layout ()
  "GetKeyboardLayout: the layout of the default locale (en-US, the same for every thread: a gap)"
  +msg-locale-layout+)

;; [WINESRC] dlls/win32u/input.c, NtUserMapVirtualKeyEx (types 0..4 on the US table; the code switch of the numeric keys
;; and the shift keys, and the scan code's E0h offset as the Wine code gives it)
(defun msg-vk-to-vsc (code)
  "the set-1 code of the virtual key CODE, its first index in the table (the numeric keys and the shift keys mapped as
   Wine's switch does), 0 for none"
  (declare (type u32 code))
  (let ((c code))
    (declare (type u32 c))
    (cond ((= c +vk-shift+) (setq c +vk-lshift+))
          ((= c +vk-control+) (setq c +vk-lcontrol+))
          ((= c +vk-menu+) (setq c +vk-lmenu+))
          ((= c #x60) (setq c #x2D))
          ((= c #x61) (setq c #x23))
          ((= c #x62) (setq c #x28))
          ((= c #x63) (setq c #x22))
          ((= c #x64) (setq c #x25))
          ((= c #x65) (setq c #x0C))
          ((= c #x66) (setq c #x27))
          ((= c #x67) (setq c #x24))
          ((= c #x68) (setq c #x26))
          ((= c #x69) (setq c #x21))
          ((= c #x6E) (setq c #x2E)))
    (let ((r 0) (found 0))
      (declare (type u32 r found))
      (dotimes (i 512)
        (when (and (= found 0) (= (aref *msg-vsc-vk* i) c))
          (setq r i found 1)))
      r)))

;; [WINESRC] dlls/win32u/input.c, NtUserMapVirtualKeyEx (type 2: the unshifted character, a letter as its capital)
(defun msg-mapvk (code ty)
  "MapVirtualKeyEx(CODE, TYPE) on the US layout -> the result (0 for a type not made)"
  (declare (type u32 code ty))
  (cond ((= ty 0) (let ((r (msg-vk-to-vsc code))) (if (>= r #x200) 0 (logand r #xFF))))
        ((= ty 4) (let ((r (msg-vk-to-vsc code))) (if (>= r #x100) (+ r #xDF00) r)))
        ((= ty 1) (msg-vsc-to-vk code t))
        ((= ty 3) (msg-vsc-to-vk code nil))
        ((= ty 2)
         (cond ((and (>= code #x41) (<= code #x5A)) code)
               (t (msg-char-of code 0 0 0 0))))
        (t 0)))

;; [WINESRC] dlls/win32u/input.c, NtUserMapVirtualKeyEx (MAPVK_VSC_TO_VK: the E0h offset taken off; the shift keys
;; folded for the plain type only)
(defun msg-vsc-to-vk (code plain)
  "the virtual key of the set-1 CODE (E0h at DF00h taken off); PLAIN folds the left and right keys to one"
  (declare (type u32 code))
  (let ((c code))
    (declare (type u32 c))
    (when (/= (logand c #xE000) 0) (setq c (wrap 32 (- c #xDF00))))
    (let ((r (if (>= c 512) 0 (aref *msg-vsc-vk* c))))
      (declare (type u32 r))
      (when plain
        (cond ((or (= r +vk-lshift+) (= r +vk-rshift+)) (setq r +vk-shift+))
              ((or (= r +vk-lcontrol+) (= r +vk-rcontrol+)) (setq r +vk-control+))
              ((or (= r +vk-lmenu+) (= r +vk-rmenu+)) (setq r +vk-menu+))))
      r)))

;;; (end of nt/msg.lisp)
