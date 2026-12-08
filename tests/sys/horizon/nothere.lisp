;; The services the kit does not serve, named at the end of a run (src/sys/horizon/ipc/object.lisp,
;; NOT-SERVED-SAY): a program asks sm for a name that no service here serves, the stand-in answers
;; its commands, and the end of the run names what was missing, once for each name, in the order
;; the program asked. This boot asks for a service the kit serves, then for three it does not (one
;; of them twice), and prints the line the end of a run prints; a second launch asks for a served
;; service only and prints nothing.
(in-package :sys.horizon.ipc)

(boot)
(defparameter *set* (open-service "set:sys"))
(check "a service the kit serves is not kept" *ipc-nns* 0)
(defparameter *out* (open-service "audout:u"))
(defparameter *out2* (open-service "audout:u"))
(defparameter *snd* (open-service "snd:ctl"))
(check "three names, one of them twice: two kept, in the order they came" *ipc-nns* 2)
(not-served-say)

(boot)
(defparameter *set2* (open-service "set:sys"))
(check "another launch names nothing to keep" *ipc-nns* 0)
(not-served-say)
