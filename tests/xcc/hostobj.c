/* SPDX-License-Identifier: GPL-3.0-or-later */
/* An object no file defines, read and written with --native: the host's, a host table entry of signature *
 * (hostcall.cmake). With -DTLS a host thread-local is used too, with -DINIT an initialiser takes the host
 * object's address: both refused by name. */
extern int host_count;

#ifdef TLS
extern __thread int host_tls;
int tls_read(void) { return host_tls; }
#endif
#ifdef INIT
int *where = &host_count;
#endif

int
bump(void)
{
	return ++host_count;
}
