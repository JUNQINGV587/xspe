;;;; packjudge.lisp - the model's genxml tables judged by Mesa's own pack functions: a C program that packs every element.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Mesa's gen_pack_header.py ([MESAINTEL], MIT) makes, from the same genxml file, a C struct and a pack
;;;; function for every command, struct and register, and the macros _length, _length_bias, _num and
;;;; _header. This file writes a C program (packjudge.cmake builds it against that header and runs it) that
;;;; checks, for each element on the model's generation:
;;;;
;;;;   * its length, its bias (a command) and its MMIO offset (a register) against the macros;
;;;;   * a command's dwords packed from its _header against I915-PACK-DWORD's with the defaults;
;;;;   * each field of the top level, given all its bits (true, -1, all ones; an address or an offset its
;;;;     bits at their place), packed alone: every dword of the element against I915-PACK-DWORD's for that
;;;;     field alone (the mbo fields' ones included). The pack does not mask a value, so this judges where
;;;;     a field starts;
;;;;   * each field but a bool unpacked by Mesa from dwords all ones (an int's own top bit 0): all ones of
;;;;     the width here (an int: all but the top bit), which judges where it ends. Where Mesa's --unpack
;;;;     fails (gen70.xml, gen75.xml: a field of no name) packjudge.cmake leaves PACKJUDGE_UNPACK out and the
;;;;     pack is judged alone.
;;;;
;;;; Not judged, and counted (the dwords they lie in are not compared): the fields in a group (arrays in Mesa's structs), a float or fixed-point
;;;; field (converted by the pack), a struct-typed one (packed by the struct's own function), an address in
;;;; a dword where a later address starts (Mesa's pack writes the last), a field past
;;;; the length (:outside: the pack writes the length only), one wider than 64 bits, an element with no
;;;; length.

(in-package :isa.i915)

(defun c-name (name)
  "NAME as gen_pack_header.py's safe_name writes it (util.py): the characters  /[]()-:.,=>#&*'\"+\\ left out,
   a _ in front when it does not start with a letter"
  (let ((out (make-string-output-stream)))
    (loop for c across name
          do (unless (find c " /[]()-:.,=>#&*'\"+\\") (write-char c out)))
    (let ((s (get-output-stream-string out)))
      (if (alpha-char-p (char s 0)) s (concatenate 'string "_" s)))))

(defun c-prefix ()
  "gen_pack_header.py's GFX prefix: the genxml file's gen attribute without its dot (9, 11, 12, 125)"
  (let ((g (i915-gen)))
    (format nil "GFX~D" (if (= (mod g 10) 0) (floor g 10) g))))

(defun c-type-name (name)
  (let ((s (c-name name)))
    (if (char= (char s 0) #\_) (concatenate 'string (c-prefix) s) (concatenate 'string (c-prefix) "_" s))))

(defun fixed-type-p (type)
  (and (> (length type) 2) (member (char type 0) '(#\u #\s)) (digit-char-p (char type 1)) (find #\. type)))

(defvar *skipped* nil "((why . count) ...)")
(defun skip (why) (let ((c (assoc why *skipped* :test #'string=))) (if c (incf (cdr c)) (push (cons why 1) *skipped*))))

(defun on-gen-p (kind type)
  (find-if (lambda (f) (string= (first f) type)) (i915-forms-on kind)))

(defun address-hidden-p (spec f)
  "whether F, an address, starts in a dword where a later address of SPEC starts too: gen_pack_header.py's
   pack writes one address a dword, the last (collect_dwords), so F's is not packed (xe2.xml's
   RENDER_SURFACE_STATE: Append Counter Address under Auxiliary Surface Base Address)"
  (and (string= (fourth f) "address")
       (find-if (lambda (g) (and (string= (fourth g) "address") (= (floor (second g) 32) (floor (second f) 32))))
                (rest (member f (i915-spec-fields spec))))))

(defun field-c-value (f &optional spec)
  "the C value of field F with all its bits, or nil (and why) when it is not judged"
  (destructuring-bind (name lo hi type &rest plist) f
    (declare (ignore name))
    (let ((w (1+ (- hi lo))) (place (- lo (* 32 (floor lo 32)))))
      (cond ((getf plist :outside) (skip "past the length") nil)
            ((and spec (address-hidden-p spec f)) (skip "an address under a later one") nil)
            ((> w 64) (skip "wider than 64 bits") nil)
            ((member type '("mbo" "mbz") :test #'string=) nil)
            ((string= type "float") (skip "float") nil)
            ((fixed-type-p type) (skip "fixed point") nil)
            ((on-gen-p :struct type) (skip "a struct") nil)
            ((string= type "bool") "true")
            ((string= type "int") "-1")
            ((member type '("address" "offset") :test #'string=)
             (format nil "(~DULL << ~D)" (1- (ash 1 w)) place))
            ((on-gen-p :enum type) (format nil "(enum ~A) ~DULL" (c-type-name type) (1- (ash 1 w))))
            ((string= type "uint") (format nil "~DULL" (1- (ash 1 w))))
            (t (skip (format nil "type ~A" type)) nil)))))

(defun expected (spec len values defaults)
  (loop for d below len collect (i915-pack-dword spec d values (i915-gen) defaults)))

(defun group-extent (g)
  "(low high) of the bits a group's elements cover (a count of 0: to the element's end, nil)"
  (destructuring-bind (start count size &rest rest) (rest g)
    (declare (ignore rest))
    (list start (if (= count 0) nil (1- (+ start (* count size)))))))

(defun care-dwords (spec len)
  "for each dword, 1 when the comparison holds: 0 where a field is wider than 64 bits, of a struct's type or
   past the length, or a group lies (Mesa's pack writes such dwords its own way, or not at all)"
  (let ((care (make-array len :initial-element 1)))
    (flet ((mark (lo hi) (loop for d from (floor lo 32) to (min (1- len) (floor (or hi (1- (* 32 len))) 32))
                               do (setf (aref care d) 0))))
      (dolist (i (cddr spec))
        (if (eq (first i) :group)
            (apply #'mark (group-extent i))
            (destructuring-bind (name lo hi type &rest plist) i
              (declare (ignore name))
              (when (or (getf plist :outside) (> (1+ (- hi lo)) 64) (on-gen-p :struct type))
                (mark lo hi))))))
    (coerce care 'list)))

(defvar *dwords-not-judged* 0)

(defun emit-unpack-check (spec len f)
  "the field's width: the element's dwords all ones (an int's own top bit 0) unpacked by Mesa give the field
   all ones of the width here (an int: all but its top bit)"
  (destructuring-bind (name lo hi type &rest plist) f
    (declare (ignore plist))
    (let ((w (1+ (- hi lo))) (int (string= type "int")))
      (format t "#ifdef PACKJUDGE_UNPACK~%	{ uint32_t dw[~D]; struct ~A v; memset(dw, 0xff, sizeof dw);~@[ dw[~D] &= ~~(1u << ~D);~]~%" len
              (c-type-name (first spec)) (and int (floor hi 32)) (and int (mod hi 32)))
      (format t "	  ~A_unpack(NULL, (const uint8_t *)dw, &v); ux(~S, (uint64_t)~:[~;(int64_t)~]v.~A, ~DULL); }~%#endif~%"
              ;; gen_pack_header.py names an unpack function in upper case
              (string-upcase (c-type-name (first spec)))
              (format nil "~A.~A unpacked" (first spec) name) int (c-name name) (1- (ash 1 (if int (1- w) w)))))))

(defun emit-check (what spec len c-init values defaults)
  (format t "	{ static const uint32_t e[] = {~{~DU~^, ~}}; static const uint8_t c[] = {~{~D~^,~}};~%"
          (expected spec len values defaults) (care-dwords spec len))
  (format t "	  struct ~A v = { ~A }; uint32_t dw[~D];~%" (c-type-name (first spec)) c-init len)
  (format t "	  memset(dw, 0xa5, sizeof dw); ~A_pack(NULL, dw, &v); chk(~S, dw, e, c, ~D); }~%" (c-type-name (first spec)) what len))

(format t "/* generated by tests/isa/i915/packjudge.lisp for the model ~(~A~) */~%" (i915-model))
(format t "#include <stdbool.h>~%#include <stdint.h>~%#include <stdio.h>~%#include <string.h>~%")
(format t "#define __gen_address_type uint64_t~%#define __gen_user_data void~%")
(format t "#define __gen_combine_address(data, location, address, delta) ((address) + (delta))~%")
(format t "#include \"pack.h\"~%~%static int bad, n;~%")
(format t "static void chk(const char *what, const uint32_t *dw, const uint32_t *e, const uint8_t *c, int len)~%{~%	n++;~%")
(format t "	for (int i = 0; i < len; i++)~%		if (c[i] && dw[i] != e[i]) {~%			bad++;~%")
(format t "			printf(\"%s: dword %d is %08x, Lisp %08x\\n\", what, i, dw[i], e[i]);~%			return;~%		}~%}~%")
(format t "static void ux(const char *what, uint64_t got, uint64_t want)~%{~%	n++;~%	if (got != want) {~%		bad++;~%")
(format t "		printf(\"%s: %llx, Lisp %llx\\n\", what, (unsigned long long)got, (unsigned long long)want);~%	}~%}~%")
(format t "#define NUM(N, v) (n++, (uint64_t)(N) != (uint64_t)(v) ? (bad++, printf(\"%s: %llu, Lisp %llu\\n\", #N, (unsigned long long)(N), (unsigned long long)(v))) : 0)~%~%")
(format t "int main(void)~%{~%")

(let ((elements 0) (fields 0))
  (dolist (k '(:struct :cmd :reg))
    (dolist (spec (i915-forms-on k))
      (let ((len (getf (second spec) :length)) (c (c-type-name (first spec))))
        (incf elements)
        (when len (format t "	NUM(~A_length, ~D);~%" c len))
        (when (eq k :cmd) (format t "	NUM(~A_length_bias, ~D);~%" c (getf (second spec) :bias)))
        (when (eq k :reg) (format t "	NUM(~A_num, ~D);~%" c (getf (second spec) :num)))
        (dolist (g (remove-if-not (lambda (i) (eq (first i) :group)) (cddr spec)))
          (declare (ignore g))
          (skip "groups"))
        (cond ((null len) (skip "an element with no length"))
              (t
               (incf *dwords-not-judged* (count 0 (care-dwords spec len)))
               (when (and (eq k :cmd) (some (lambda (f) (getf (cddddr f) :default)) (i915-spec-fields spec)))
                 (emit-check (format nil "~A's header" (first spec)) spec len (format nil "~A_header" c) nil t))
               (dolist (f (i915-spec-fields spec))
                 (let ((v (field-c-value f spec)))
                   (when v
                     (incf fields)
                     (emit-check (format nil "~A.~A" (first spec) (first f)) spec len
                                 (format nil ".~A = ~A" (c-name (first f)) v)
                                 (list (list (first f) (1- (ash 1 (1+ (- (third f) (second f))))))) nil)
                     (unless (string= (fourth f) "bool") (emit-unpack-check spec len f))))))))))
  (format t "	printf(\"gen ~D: ~D elements, ~D fields packed alone, %d checks, %d wrong; not judged:~{ ~{~A ~D~}~^,~}; ~D dwords not compared\\n\", n, bad);~%"
          (i915-gen) elements fields (mapcar (lambda (s) (list (car s) (cdr s))) (reverse *skipped*)) *dwords-not-judged*)
  (format t "	return bad != 0;~%}~%"))
