;; SPU ISA 1.2's five optional instructions (dfceq, dfcgt, dfcmeq, dfcmgt, dftsv) under the model loaded, and a
;; word that is no instruction under any (opcode 0x004): each word alone at 0x100, a stop 0x123 after it. On the
;; PS3's model (cbe) the five are words that are no instruction, as on a console: the SPU halts invalid on each,
;; its pc past the word. On pxc8i each runs and the SPU goes on to the stop.

(in-package :isa.spu)

(defun model-word (op rt ra rb)
  "an RR word by its fields, written without the instruction's definition, which a model may not have"
  (logior (ash op 21) (ash rb 14) (ash ra 7) rt))

(defun model-run (name word)
  (let ((cpu (make-spu)))
    ;; lane 0: 1.0 against 1.0; lane 1: a NaN against 2.0
    (setf (aref (spu-gpr cpu) 4) #x3FF00000000000007FF8000000000000
          (aref (spu-gpr cpu) 5) #x3FF00000000000004000000000000000)
    (spu-ls-store cpu #x100 4 word)
    (spu-ls-store cpu #x104 4 #x00000123)
    (spu-start cpu #x100)
    (let ((n (spu-run cpu 10)))
      (format t "~A ~8,'0X: decodes as ~D; ran ~D status ~X stop ~X pc ~5,'0X r3 ~32,'0X~%"
              name word (spu-decode word) n (spu-status cpu) (spu-stop-code cpu) (spu-pc cpu)
              (aref (spu-gpr cpu) 3)))))

(model-run "dfceq" (model-word #x3c3 3 4 5))
(model-run "dfcgt" (model-word #x2c3 3 4 5))
(model-run "dfcmeq" (model-word #x3cb 3 4 5))
(model-run "dfcmgt" (model-word #x2cb 3 4 5))
(model-run "dftsv 0x40" (model-word #x3bf 3 4 #x40))
(model-run "dftsv 0x7f" (model-word #x3bf 3 4 #x7F))
(model-run "no instruction" #x00800000)
