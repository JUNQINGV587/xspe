/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xmlr: the small XML reader the generators share (tools/vkgen's vk.xml, tools/adrenogen's freedreno XML).

   Elements, attributes, text and the five predefined entities; comments, processing instructions and the
   document type are skipped. Nothing is freed: a generator reads its input once and exits. A malformed input
   stops the program with "<what> line N: <why>". */
#ifndef XMLR_H
#define XMLR_H

#include <stddef.h>

typedef struct X X;
struct X {
	char *tag;   /* NULL for a text node */
	char *text;  /* a text node's text, entities decoded */
	char **attr; /* name, value, name, value, ... */
	size_t nattr;
	X **kid;
	size_t nkid;
	int line; /* the line its start tag (or its text) begins on */
};

/* the document element of BUF[0..N); WHAT names the input in an error ("vkgen: vk.xml") */
X *parse_xml(const char *buf, size_t n, const char *what);
/* the value of attribute NAME, or NULL */
const char *attr(const X *x, const char *name);
/* is X an element named TAG? */
int is(const X *x, const char *tag);
/* X's first child element named TAG, or NULL */
X *child(const X *x, const char *tag);

#endif
