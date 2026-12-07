/* SPDX-License-Identifier: GPL-3.0-or-later */
/* sem.c's interface: an opcode's description read into a semantic body (src/isa/gcn/gen/sem.lisp, and with
   sem_family("rdna") src/isa/rdna/gen/sem-<model>.lisp) */
#ifndef GCNGEN_SEM_H
#define GCNGEN_SEM_H
#include <stdio.h>
int sem_read(FILE* out, const char* name, const char* fmt, const char* desc);
const char* sem_why(void);
const char* sem_mend_compare(const char* op, const char* desc);
void sem_family(const char* family);
#endif
