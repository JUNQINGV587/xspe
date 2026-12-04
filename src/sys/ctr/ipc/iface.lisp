;;;; iface.lisp - the CTR IPC's interfaces as Lisp forms: the generated table, the commands' bodies, the dispatch.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A command is 64 words at the thread's TLS + #x80 [SCARLETNX
;;;; docs/platforms/3ds/ipc.md] [3DBREW "IPC"]: the header (the command's id
;;;; << 16 | its normal words << 6 | its translate words), then the words.
;;;; The reply goes over it: the header, the result in word 1, the outputs.
;;;;
;;;;   (defctr-interface "name" :services ("srv:" ...) :commands (...)): an
;;;;     interface and its commands' layout, as tools/swipcgen --ctr writes
;;;;     them from ScarletNX's .swipc files (gen/ifaces.lisp) or as a
;;;;     service's file declares one of its own (with :commands ()). Kept at
;;;;     compile time; its number is its place, from 1 (IFACE-OF).
;;;;   (ctr-alias "service" "interface"): another service name of an interface
;;;;     (APT:U as APT:S).
;;;;   (defctr-service "interface" command body...): the body of a generated
;;;;     command. Its inputs are bound by their names (a u32, a u64, the
;;;;     address of word-sized bytes, the caller's process ID), its outputs
;;;;     are variables of their names, 0 at first; the body's value is the
;;;;     result, and with 0 the outputs are written as the layout says.
;;;;   (defctr-command "interface" id (normal translate) body...): a command
;;;;     the .swipc files do not list, written here as ScarletNX writes it in
;;;;     C. The body reads the request with (in WORD) before it writes the
;;;;     reply with (out WORD VALUE); with a result of 0 the header says
;;;;     NORMAL (the result included) and TRANSLATE words.
;;;;   (define-ctr-dispatch): last (kernel/last.lisp): the function from an
;;;;   interface's number and a command's id to its body, and the one from a
;;;;   service's name to its interface.
;;;;
;;;; A generated command with no body, or a command of no layout, answers
;;;; success with the result alone, said once (ipc.lisp, IPC-UNKNOWN).

(in-package :sys.ctr.hle)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *ctr-ifaces* nil "((\"Interface\" plist) ...), in their order")
  (defvar *ctr-bodies* nil "((\"Interface\" command-id function) ...)")
  (defvar *ctr-aliases* nil "((\"service\" \"Interface\") ...)")

  (defun ctr-iface-entry (name)
    (or (find name *ctr-ifaces* :key #'first :test #'string=)
        (error "CTR IPC: no interface ~A" name)))

  (defun ctr-iface-number (name)
    (ctr-iface-entry name)
    (+ 1 (position name *ctr-ifaces* :key #'first :test #'string=)))

  (defun ctr-iface-short (name)
    "the interface's name for its functions: after the last ::, without _wire"
    (let ((p 0) (s name) (w nil))
      (dotimes (i (- (length name) 1))
        (when (and (char= (char name i) #\:) (char= (char name (+ i 1)) #\:)) (setq p (+ i 2))))
      (setq s (subseq name p))
      (setq w (search "_wire" s))
      (string-upcase (if w (subseq s 0 w) s))))

  (defun ctr-command (name cmd)
    (or (find (symbol-name cmd) (getf (second (ctr-iface-entry name)) :commands)
              :key (lambda (c) (symbol-name (second c))) :test #'string=)
        (error "CTR IPC: no command ~A in ~A" cmd name)))

  (defun ctr-arg-get (arg key) (getf (nthcdr 4 arg) key))

  (defun ctr-body-add (name id fn)
    (setq *ctr-bodies* (append (remove-if (lambda (b) (and (string= (first b) name) (= (second b) id)))
                                          *ctr-bodies*)
                               (list (list name id fn)))))

  (defun ctr-has-body (name id)
    (find-if (lambda (b) (and (string= (first b) name) (= (second b) id))) *ctr-bodies*)))

(defmacro defctr-interface (name &rest plist)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (unless (find ,name *ctr-ifaces* :key #'first :test #'string=)
       (setq *ctr-ifaces* (append *ctr-ifaces* (list (list ,name ',plist)))))
     nil))

(defmacro ctr-alias (service name)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (unless (find ,service *ctr-aliases* :key #'first :test #'string=)
       (setq *ctr-aliases* (append *ctr-aliases* (list (list ,service ,name)))))
     nil))

(defmacro iface-of (name) (ctr-iface-number name))

;; the request's words and the reply's: *CB* is the command buffer's address (ipc.lisp)
(defmacro in (word) `(rd32 (+ *cb* ,(if (integerp word) (* 4 word) `(* 4 ,word)))))
(defmacro out (word value) `(wr32 (+ *cb* ,(if (integerp word) (* 4 word) `(* 4 ,word))) ,value))

(defmacro defctr-service (name cmd &body body)
  (let* ((entry (ctr-command name cmd))
         (id (first entry))
         (plist (nthcdr 3 entry))
         (args (getf plist :args))
         (fn (intern (format nil "IPC-~A-~A" (ctr-iface-short name) (symbol-name cmd)) :sys.ctr.hle))
         (ins (remove-if-not (lambda (a) (eq (third a) :in)) args))
         (outs (remove-if-not (lambda (a) (eq (third a) :out)) args))
         (var (lambda (a) (intern (symbol-name (first a)) :sys.ctr.hle)))
         (res (gensym "R")))
    (ctr-body-add name id fn)
    `(defun ,fn ()
       (let (,@(mapcar (lambda (a)
                         (let ((w (* 4 (ctr-arg-get a :word))))
                           (list (funcall var a)
                                 (ecase (fourth a)
                                   (:u32 `(rd32 (+ *cb* ,w)))
                                   (:u64 `(rd64 (+ *cb* ,w)))
                                   (:bytes `(+ *cb* ,w))
                                   (:pid `(rd32 (+ *cb* ,w)))))))
                       ins)
             ,@(mapcar (lambda (a) (list (funcall var a) 0)) outs))
         (declare ,@(mapcar (lambda (a) `(type ,(if (eq (fourth a) :u64) 'u64 'u32) ,(funcall var a)))
                            (append ins outs))
                  (ignorable ,@(mapcar var (append ins outs))))
         (let ((,res (progn ,@body)))
           (declare (type u32 ,res))
           (if (= ,res 0)
               (progn
                 (wr32 *cb* ,(logior (ash id 16) (ash (getf plist :reply-normal) 6) (getf plist :reply-translate)))
                 (wr32 (+ *cb* 4) 0)
                 ,@(mapcan (lambda (a)
                             (let ((w (* 4 (ctr-arg-get a :word))) (v (funcall var a)))
                               (ecase (fourth a)
                                 (:u32 `((wr32 (+ *cb* ,w) ,v)))
                                 (:u64 `((wr64 (+ *cb* ,w) ,v)))
                                 (:handle
                                  (append (when (ctr-arg-get a :desc-word)
                                            `((wr32 (+ *cb* ,(* 4 (ctr-arg-get a :desc-word))) ,(ctr-arg-get a :desc))))
                                          `((wr32 (+ *cb* ,w) ,v)))))))
                           outs))
               (ipc-error ,res))
           ,res)))))

(defmacro defctr-command (name id (normal translate) &body body)
  (let ((fn (intern (format nil "IPC-~A-~A" (ctr-iface-short name) id) :sys.ctr.hle))
        (res (gensym "R")))
    (ctr-iface-entry name)
    (ctr-body-add name id fn)
    `(defun ,fn ()
       (let ((,res (progn ,@body)))
         (declare (type u32 ,res))
         (if (= ,res 0)
             (progn (wr32 *cb* ,(logior (ash id 16) (ash normal 6) translate)) (wr32 (+ *cb* 4) 0))
             (ipc-error ,res))
         ,res))))

(defmacro define-ctr-dispatch ()
  (let ((cmd (gensym "CMD")) (n 0) (iface-cases nil) (name-cases nil) (say-cases nil))
    (dolist (f *ctr-ifaces*)
      (incf n)
      (let ((name (first f)) (plist (second f)) (cases nil) (k n))
        (dolist (b *ctr-bodies*)
          (when (string= (first b) name) (push `(,(second b) (,(third b))) cases)))
        (dolist (c (getf plist :commands))
          (unless (ctr-has-body name (first c)) (push `(,(first c) (ipc-todo ,k ,cmd)) cases)))
        (push `(,k (case ,cmd ,@(nreverse cases) (t (ipc-unknown ,k ,cmd)))) iface-cases)
        (dolist (s (getf plist :services))
          (push `((and (= len ,(length s)) (bytes= ea ,s)) ,k) name-cases))
        (push `(,k (host-write-string ,(or (first (getf plist :services)) name))) say-cases)))
    (dolist (a *ctr-aliases*)
      (push `((and (= len ,(length (first a))) (bytes= ea ,(first a))) ,(ctr-iface-number (second a))) name-cases))
    `(progn
       (defun ctr-dispatch (iface ,cmd)
         (declare (type u32 iface ,cmd))
         (case iface
           ,@(nreverse iface-cases)
           (t (ipc-unknown iface ,cmd))))
       (defun ctr-service-iface (ea len)
         "the interface of the service named by the LEN bytes at EA, 0 for none the kit has"
         (declare (type u32 ea len))
         (cond ,@(nreverse name-cases)
               (t 0)))
       (defun ctr-iface-say (iface)
         "write the first service name of interface IFACE"
         (declare (type u32 iface))
         (case iface
           ,@(nreverse say-cases)
           (t (host-write-string "?")))
         nil))))
