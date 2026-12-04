;;;; sem.lisp - the PICA200 shader instructions: encodings and semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings are ScarletNX's pica.decode, its opcodes and formats
;;;; nihstro's (shader_bytecode.h) [SCARLETNX] [NIHSTRO]; the semantics are
;;;; ScarletNX's interpreter (shader.c, its port of Azahar's
;;;; shader_interpreter.cpp) [AZAHAR]. Written as committed Lisp from the
;;;; decode file, not through tools/sailscaf: README.md says why.
;;;;
;;;; Formats (the word MSB first):
;;;;   1   op:6 dest:5 addr:2 src1:7 src2:5 desc:7   the address register offsets src1
;;;;   1i  op:6 dest:5 addr:2 src1:5 src2:7 desc:7   ... src2 (DPHI DSTI SGEI SLTI)
;;;;   1c  op:5 cmpx:3 cmpy:3 addr:2 src1:7 src2:5 desc:7   CMP
;;;;   5   op:3 dest:5 addr:2 src1:5 src2:7 src3:5 desc:5   MAD, the address register offsets src2
;;;;   5i  op:3 dest:5 addr:2 src1:5 src2:5 src3:7 desc:5   MADI, ... src3
;;;;   2   op:6 refx:1 refy:1 cond:2 dest:12 - num:8 (conditions), op:6 id:4 dest:12 - num:8 (bool uniforms),
;;;;       op:6 - dest:12 - num:8 (CALL)
;;;;
;;;; Choices (*(unverified)* on hardware, the maintainer's to confirm):
;;;;  - MAX is a > b ? a : b and MIN a < b ? a : b: max(0, NaN) is the NaN,
;;;;    max(NaN, 0) is 0 (ScarletNX: "hardware's NaN results");
;;;;  - a dot product sums from +0 in order x y z w, each step rounded, each
;;;;    product the PICA's (float.lisp);
;;;;  - RCP, RSQ, EX2 and LG2 compute on the first source's x and write it to
;;;;    every enabled component; RSQ is 1 / sqrt(x), rounded twice;
;;;;  - MAD multiplies the PICA's way, then adds: rounded twice.
;;;; Refused by name (:unsupported): DST, DSTI and LITP, which neither
;;;; ScarletNX nor Azahar implement.

(in-package :isa.pica)

;;; ---- format 1: arithmetic ----------------------------------------------------------------------

(defpica add "000000 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a + b")
  (pica-write dest (fmap (a b) (fadd :f32 :rne a b) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defun pica-dot (n a b homogeneous)
  "the dot product of the first N components of A and B (HOMOGENEOUS: A's w taken as 1.0), from +0, in order,
   each product the PICA's"
  (declare (type (unsigned-byte 3) n) (type vec4 a b) (type (unsigned-byte 1) homogeneous))
  (let ((s 0))
    (declare (type u32 s))
    (dotimes (k n s)
      (let ((x (if (and (= k 3) (= homogeneous 1)) (fconst :f32 1.0) (lane 32 a k))))
        (declare (type u32 x))
        (setq s (fadd :f32 :rne s (pica-mul x (lane 32 b k))))))))

(defpica dp3 "000001 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a.xyz . b.xyz in every enabled component")
  (pica-write dest (vec4-splat (pica-dot 3 (pica-src 1 src1 addr) (pica-src 2 src2 0) 0))))

(defpica dp4 "000010 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a . b in every enabled component")
  (pica-write dest (vec4-splat (pica-dot 4 (pica-src 1 src1 addr) (pica-src 2 src2 0) 0))))

(defpica dph "000011 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "(a.xyz, 1) . b in every enabled component")
  (pica-write dest (vec4-splat (pica-dot 4 (pica-src 1 src1 addr) (pica-src 2 src2 0) 1))))

(defpica dst "000100 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "the distance vector: refused, not described")
  (setf (pica-why cpu) +why-dst+)
  (raise :unsupported))

(defpica ex2 "000101 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "2^a.x in every enabled component")
  (pica-write dest (fmap (a) (fexp2 :f32 a) (pica-srcx 1 src1 addr))))

(defpica lg2 "000110 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "log2 a.x in every enabled component")
  (pica-write dest (fmap (a) (flog2 :f32 a) (pica-srcx 1 src1 addr))))

(defpica litp "000111 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "partial lighting: refused, not described")
  (setf (pica-why cpu) +why-litp+)
  (raise :unsupported))

(defpica mul "001000 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a * b, the PICA's product")
  (pica-write dest (fmap (a b) (pica-mul a b) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defpica sge "001001 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "1.0 where a >= b, else 0.0")
  (pica-write dest (fmap (a b) (if (= (fle :f32 b a) 1) (fconst :f32 1.0) 0) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defpica slt "001010 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "1.0 where a < b, else 0.0")
  (pica-write dest (fmap (a b) (if (= (flt :f32 a b) 1) (fconst :f32 1.0) 0) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defpica flr "001011 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "floor a")
  (pica-write dest (fmap (a) (fround-int :f32 :rdn a) (pica-src 1 src1 addr))))

(defpica max "001100 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a > b ? a : b")
  (pica-write dest (fmap (a b) (if (= (flt :f32 b a) 1) a b) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defpica min "001101 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a < b ? a : b")
  (pica-write dest (fmap (a b) (if (= (flt :f32 a b) 1) a b) (pica-src 1 src1 addr) (pica-src 2 src2 0))))

(defpica rcp "001110 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "1 / a.x in every enabled component")
  (pica-write dest (fmap (a) (fdiv :f32 :rne (fconst :f32 1.0) a) (pica-srcx 1 src1 addr))))

(defpica rsq "001111 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "1 / sqrt(a.x) in every enabled component")
  (pica-write dest (fmap (a) (fdiv :f32 :rne (fconst :f32 1.0) (fsqrt :f32 :rne a)) (pica-srcx 1 src1 addr))))

(defpica mova "010010 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a0.x, a0.y := a.x, a.y as integers, as the mask enables")
  (let ((a (pica-src 1 src1 addr)) (mask (pica-pattern-mask (aref (pica-opdesc cpu) desc))))
    (when (logbitp 0 mask) (setf (aref (pica-addr cpu) 0) (pica-to-s32 (lane 32 a 0))))
    (when (logbitp 1 mask) (setf (aref (pica-addr cpu) 1) (pica-to-s32 (lane 32 a 1))))))

(defpica mov "010011 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "a")
  (pica-write dest (fmap (a) a (pica-src 1 src1 addr))))

;;; ---- format 1i: the address register offsets src2 ------------------------------------------------

(defpica dphi "011000 dest:5 addr:2 src1:5 src2:7 desc:7" (:doc "DPH, src2 through the address register")
  (pica-write dest (vec4-splat (pica-dot 4 (pica-src 1 src1 0) (pica-src 2 src2 addr) 1))))

(defpica dsti "011001 dest:5 addr:2 src1:5 src2:7 desc:7" (:doc "DST, src2 through the address register: refused")
  (setf (pica-why cpu) +why-dst+)
  (raise :unsupported))

(defpica sgei "011010 dest:5 addr:2 src1:5 src2:7 desc:7" (:doc "SGE, src2 through the address register")
  (pica-write dest (fmap (a b) (if (= (fle :f32 b a) 1) (fconst :f32 1.0) 0) (pica-src 1 src1 0) (pica-src 2 src2 addr))))

(defpica slti "011011 dest:5 addr:2 src1:5 src2:7 desc:7" (:doc "SLT, src2 through the address register")
  (pica-write dest (fmap (a b) (if (= (flt :f32 a b) 1) (fconst :f32 1.0) 0) (pica-src 1 src1 0) (pica-src 2 src2 addr))))

;;; ---- format 1c: CMP ----------------------------------------------------------------------------

(defpica cmp "10111 cmpx:3 cmpy:3 addr:2 src1:7 src2:5 desc:7"
  (:doc "the conditional codes: a.x against b.x by cmpx, a.y against b.y by cmpy (0 ==, 1 !=, 2 <, 3 <=, 4 >, 5 >=)")
  (let ((a (pica-src 1 src1 addr)) (b (pica-src 2 src2 0)) (cc (pica-cc cpu)))
    (setf (pica-cc cpu)
          (logior (pica-compare cmpx (lane 32 a 0) (lane 32 b 0) (ldb (byte 1 0) cc))
                  (ash (pica-compare cmpy (lane 32 a 1) (lane 32 b 1) (ldb (byte 1 1) cc)) 1)))))

;;; ---- formats 5 and 5i: MAD and MADI --------------------------------------------------------------

(defpica madi "110 dest:5 addr:2 src1:5 src2:5 src3:7 desc:5" (:doc "a * b + c, src3 through the address register")
  (pica-write dest (fmap (a b c) (fadd :f32 :rne (pica-mul a b) c)
                         (pica-src 1 src1 0) (pica-src 2 src2 0) (pica-src 3 src3 addr))))

(defpica mad "111 dest:5 addr:2 src1:5 src2:7 src3:5 desc:5" (:doc "a * b + c, src2 through the address register")
  (pica-write dest (fmap (a b c) (fadd :f32 :rne (pica-mul a b) c)
                         (pica-src 1 src1 0) (pica-src 2 src2 addr) (pica-src 3 src3 0))))

;;; ---- flow control --------------------------------------------------------------------------------
;;; A target is a word of the program. The scopes (IF, CALL, LOOP) close
;;; after the step (exec.lisp, PICA-CLOSE-SCOPES).

(defun pica-call (cpu dest num)
  "the subroutine DEST .. DEST + NUM - 1 called: it returns to the word after the call"
  (declare (type pica cpu) (type u32 dest num))
  (when (= (pica-calls cpu) 4)          ; full: the oldest entry dropped
    (dotimes (k 3)
      (setf (aref (pica-call-end cpu) k) (aref (pica-call-end cpu) (+ k 1))
            (aref (pica-call-ret cpu) k) (aref (pica-call-ret cpu) (+ k 1))))
    (setf (pica-calls cpu) 3))
  (setf (aref (pica-call-end cpu) (pica-calls cpu)) (+ dest num)
        (aref (pica-call-ret cpu) (pica-calls cpu)) (wrap 32 (+ (pica-pc cpu) 1))
        (pica-calls cpu) (+ (pica-calls cpu) 1)
        (pica-npc cpu) dest)
  nil)

(defun pica-if (cpu taken dest num)
  "IF: TAKEN runs on to the else part at DEST, which then skips to DEST + NUM; not taken goes to DEST"
  (declare (type pica cpu) (type (unsigned-byte 1) taken) (type u32 dest num))
  (if (= taken 1)
      (progn
        (when (= (pica-ifs cpu) 8)
          (dotimes (k 7)
            (setf (aref (pica-if-else cpu) k) (aref (pica-if-else cpu) (+ k 1))
                  (aref (pica-if-end cpu) k) (aref (pica-if-end cpu) (+ k 1))))
          (setf (pica-ifs cpu) 7))
        (setf (aref (pica-if-else cpu) (pica-ifs cpu)) dest
              (aref (pica-if-end cpu) (pica-ifs cpu)) (+ dest num)
              (pica-ifs cpu) (+ (pica-ifs cpu) 1)))
      (setf (pica-npc cpu) dest))
  nil)

(defpica break "100000 --------------------------" (:doc "leave the innermost loop")
  (setf (pica-brk cpu) 1))

(defpica nop "100001 --------------------------" (:doc "nothing"))

(defpica end "100010 --------------------------" (:doc "the program ends")
  (setf (pica-done cpu) 1))

(defpica breakc "100011 refx:1 refy:1 cond:2 dest:12 -- num:8" (:doc "BREAK where the condition holds")
  (when (= (pica-condition cpu refx refy cond) 1) (setf (pica-brk cpu) 1)))

(defpica call "100100 ---- dest:12 -- num:8" (:doc "call DEST .. DEST + NUM - 1")
  (pica-call cpu dest num))

(defpica callc "100101 refx:1 refy:1 cond:2 dest:12 -- num:8" (:doc "CALL where the condition holds")
  (when (= (pica-condition cpu refx refy cond) 1) (pica-call cpu dest num)))

(defpica callu "100110 id:4 dest:12 -- num:8" (:doc "CALL where bool uniform ID is set")
  (when (= (pica-bool cpu id) 1) (pica-call cpu dest num)))

(defpica ifu "100111 id:4 dest:12 -- num:8" (:doc "IF bool uniform ID: the else part at DEST, NUM words")
  (pica-if cpu (pica-bool cpu id) dest num))

(defpica ifc "101000 refx:1 refy:1 cond:2 dest:12 -- num:8" (:doc "IF the condition: the else part at DEST, NUM words")
  (pica-if cpu (pica-condition cpu refx refy cond) dest num))

(defpica loop "101001 -- id:2 dest:12 ----------"
  (:doc "aL := i[id].y; the body up to DEST (included) runs i[id].x + 1 times, aL += i[id].z after each")
  (when (= (pica-loops cpu) 4)
    (dotimes (k 3)
      (setf (aref (pica-loop-entry cpu) k) (aref (pica-loop-entry cpu) (+ k 1))
            (aref (pica-loop-end cpu) k) (aref (pica-loop-end cpu) (+ k 1))
            (aref (pica-loop-down cpu) k) (aref (pica-loop-down cpu) (+ k 1))
            (aref (pica-loop-inc cpu) k) (aref (pica-loop-inc cpu) (+ k 1))
            (aref (pica-loop-prev cpu) k) (aref (pica-loop-prev cpu) (+ k 1))))
    (setf (pica-loops cpu) 3))
  (let ((n (pica-loops cpu)))
    (setf (aref (pica-addr cpu) 2) (pica-int-ref cpu id 1)
          (aref (pica-loop-entry cpu) n) (wrap 32 (+ (pica-pc cpu) 1))
          (aref (pica-loop-end cpu) n) (+ dest 1)
          (aref (pica-loop-down cpu) n) (pica-int-ref cpu id 0)
          (aref (pica-loop-inc cpu) n) (pica-int-ref cpu id 2)
          ;; aL as just set: Azahar's do_loop reads it after the write [SCARLETNX]
          (aref (pica-loop-prev cpu) n) (pica-int-ref cpu id 1)
          (pica-loops cpu) (+ n 1))))

(declaim (notinline pica-emit))
(defun pica-emit (cpu)
  "the geometry emitter takes the outputs of the bank in use as vertex EMIT-VERTEX (with EMIT-PRIM and
   EMIT-WINDING); a hook the command processor defines again (here: counted)"
  (declare (type pica cpu))
  (setf (pica-emits cpu) (wrap 32 (+ (pica-emits cpu) 1)))
  nil)

(defpica emit "101010 --------------------------" (:doc "a geometry shader's vertex out; the output bank swaps")
  (when (= (pica-geometry cpu) 1)
    (pica-emit cpu)
    (setf (pica-bank cpu) (- 1 (pica-bank cpu)))))

(defpica setemit "101011 vertex:2 prim:1 winding:1 ----------------------"
  (:doc "the next EMIT's vertex number, whether it ends a primitive, its winding")
  (when (= (pica-geometry cpu) 1)
    (setf (pica-emit-vertex cpu) vertex (pica-emit-prim cpu) prim (pica-emit-winding cpu) winding)))

(defpica jmpc "101100 refx:1 refy:1 cond:2 dest:12 -- num:8" (:doc "jump to DEST where the condition holds")
  (when (= (pica-condition cpu refx refy cond) 1) (setf (pica-npc cpu) dest)))

(defpica jmpu "101101 id:4 dest:12 -- num:8" (:doc "jump to DEST where bool uniform ID differs from NUM's bit 0")
  (when (/= (pica-bool cpu id) (ldb (byte 1 0) num)) (setf (pica-npc cpu) dest)))
