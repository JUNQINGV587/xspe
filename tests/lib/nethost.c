/* nethost.c - the host network's resolute functions (tools/ctil/resolute/unix/net.c, win32/net.c) on the
 * host's loopback, 127.0.0.1 and ::1 alone: no byte leaves the machine.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Each check is a line, "ok" or "FAIL", and the program exits 1 when one failed. It checks what the network
 * state needs of a host (src/lib/nethost.lisp): the net-addr in and out, a datagram both ways with its sender,
 * a stream's connect (EINPROGRESS, then OUT in a poll), accept, send and recv, a peek, FIONREAD, a recv that
 * would block (EAGAIN), a connect to a closed port (ECONNREFUSED, from SO_ERROR), an inet6 stream on ::1, a
 * handle that is not open (EBADF, NVAL in a poll), and the end of a stream. The numbers are Linux's, as the
 * state's are, on each host. The ports are the host's.
 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L /* nanosleep under -std=c99 */
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <time.h>
#endif

#include "unix.h"

uint8_t *CTIL_N(mem); /* the guest memory: the net-addr, the poll set and the bytes */
#if CTIL_SOFT_ALIAS
uint8_t **CTIL_N(fmem_soft);
#endif
void CTIL_N(host_mem_outside)(uint32_t ea)
{
	fprintf(stderr, "outside: %08x\n", ea);
	exit(2);
}

enum { ADDR = 0x100, SET = 0x200, T_OUT = 0x1000, T_IN = 0x2000, MEM = 0x4000 };

static int failed;

static void check(const char *what, long long got, long long want)
{
	printf("%s %s: %lld", got == want ? "ok" : "FAIL", what, got);
	if (got != want)
		printf(" (wanted %lld)", want);
	printf("\n");
	if (got != want)
		failed = 1;
}

static void put16(uint32_t ea, uint32_t v) { CTIL_N(mem)[ea] = (uint8_t)v, CTIL_N(mem)[ea + 1] = (uint8_t)(v >> 8); }
static void put32(uint32_t ea, uint32_t v) { for (int i = 0; i < 4; i++) CTIL_N(mem)[ea + i] = (uint8_t)(v >> (8 * i)); }
static uint32_t get16(uint32_t ea) { return CTIL_N(mem)[ea] | (uint32_t)CTIL_N(mem)[ea + 1] << 8; }
static uint32_t get32(uint32_t ea)
{
	return CTIL_N(mem)[ea] | (uint32_t)CTIL_N(mem)[ea + 1] << 8 | (uint32_t)CTIL_N(mem)[ea + 2] << 16 |
	       (uint32_t)CTIL_N(mem)[ea + 3] << 24;
}

static void addr4(uint32_t a, uint32_t port)
{
	memset(CTIL_N(mem) + ADDR, 0, 32);
	put16(ADDR, 2);
	put16(ADDR + 2, port);
	put32(ADDR + 8, a);
}

static void addr6(uint32_t lo, uint32_t port)
{
	memset(CTIL_N(mem) + ADDR, 0, 32);
	put16(ADDR, 10);
	put16(ADDR + 2, port);
	put32(ADDR + 24, lo); /* the low u64's low word: ::1 is 1 */
}

/* the poll bits of handle H, wanting IN and OUT, after at most a second of polls with no wait */
static uint32_t poll_until(uint32_t h, uint32_t bits)
{
	uint32_t got = 0;
	for (int i = 0; i < 1000; i++) {
		put32(SET, h);
		put32(SET + 4, 1 | 4);
		put32(SET + 8, 0);
		CTIL_N(host_net_poll)(SET, 1);
		got = get32(SET + 8);
		if (got & bits)
			break;
#ifdef _WIN32
		Sleep(1);
#else
		nanosleep(&(struct timespec){0, 1000000}, NULL);
#endif
	}
	return got;
}

int main(void)
{
	int32_t a, b, s, c, e, r, port;
	CTIL_N(mem) = calloc(1, MEM);
	for (int i = 0; i < 256; i++)
		CTIL_N(mem)[T_OUT + i] = (uint8_t)(i * 7 + 1);

	/* datagrams both ways, with the sender */
	a = CTIL_N(host_net_open)(2, 2, 17);
	b = CTIL_N(host_net_open)(2, 2, 17);
	check("open datagrams A", a >= 0, 1);
	check("open datagrams B", b >= 0, 1);
	addr4(0x7F000001, 0);
	check("bind A to 127.0.0.1:0", CTIL_N(host_net_bind)(a, ADDR), 0);
	check("name of A", CTIL_N(host_net_name)(a, 0, ADDR), 0);
	check("its family", get16(ADDR), 2);
	check("its address", get32(ADDR + 8), 0x7F000001);
	port = (int32_t)get16(ADDR + 2);
	check("its port is one", port != 0, 1);
	check("recv on A before a send", CTIL_N(host_net_recv)(a, T_IN, 64, 0, ADDR), -11);
	addr4(0x7F000001, (uint32_t)port);
	check("send 5 from B to A", CTIL_N(host_net_send)(b, T_OUT, 5, 0, ADDR), 5);
	check("A is IN", poll_until((uint32_t)a, 1) & 1, 1);
	check("pending on A", CTIL_N(host_net_pending)(a) >= 5, 1);
	check("peek 2 on A", CTIL_N(host_net_recv)(a, T_IN, 2, 2, ADDR), 2);
	check("recv on A", CTIL_N(host_net_recv)(a, T_IN, 64, 0, ADDR), 5);
	check("the bytes", memcmp(CTIL_N(mem) + T_IN, CTIL_N(mem) + T_OUT, 5), 0);
	check("the sender's address", get32(ADDR + 8), 0x7F000001);
	check("the sender's port is one", get16(ADDR + 2) != 0, 1);
	check("send 3 back", CTIL_N(host_net_send)(a, T_OUT, 3, 0, ADDR), 3);
	poll_until((uint32_t)b, 1);
	check("a datagram cut to 2 bytes", CTIL_N(host_net_recv)(b, T_IN, 2, 0, ADDR), 2);
	check("close A", CTIL_N(host_net_close)(a), 0);
	check("close A again", CTIL_N(host_net_close)(a), -9);
	CTIL_N(host_net_close)(b);

	/* a stream on 127.0.0.1 */
	s = CTIL_N(host_net_open)(2, 1, 6);
	c = CTIL_N(host_net_open)(2, 1, 6);
	addr4(0x7F000001, 0);
	check("bind the server", CTIL_N(host_net_bind)(s, ADDR), 0);
	check("listen", CTIL_N(host_net_listen)(s, 4), 0);
	CTIL_N(host_net_name)(s, 0, ADDR);
	port = (int32_t)get16(ADDR + 2);
	check("accept before a connect", CTIL_N(host_net_accept)(s, ADDR), -11);
	addr4(0x7F000001, (uint32_t)port);
	r = CTIL_N(host_net_connect)(c, ADDR);
	check("connect: done or under way", r == 0 || r == -115, 1);
	check("the client is OUT", poll_until((uint32_t)c, 4) & 4, 4);
	check("the client's error", CTIL_N(host_net_error)(c), 0);
	check("the server is IN", poll_until((uint32_t)s, 1) & 1, 1);
	e = CTIL_N(host_net_accept)(s, ADDR);
	check("accept", e >= 0, 1);
	check("the peer's address", get32(ADDR + 8), 0x7F000001);
	check("send 200 from the client", CTIL_N(host_net_send)(c, T_OUT, 200, 0, 0), 200);
	poll_until((uint32_t)e, 1);
	check("recv 200", CTIL_N(host_net_recv)(e, T_IN, 256, 0, ADDR), 200);
	check("the bytes", memcmp(CTIL_N(mem) + T_IN, CTIL_N(mem) + T_OUT, 200), 0);
	check("peer name of the client", CTIL_N(host_net_name)(c, 1, ADDR), 0);
	check("its port", (int32_t)get16(ADDR + 2), port);
	check("TCP_NODELAY", CTIL_N(host_net_setopt)(c, 6, 1, 1), 0);
	check("an option no host has", CTIL_N(host_net_setopt)(c, 1, 0x7F00, 1), -92);
	check("shutdown the client's sending", CTIL_N(host_net_shutdown)(c, 1), 0);
	poll_until((uint32_t)e, 1);
	check("the end of the stream", CTIL_N(host_net_recv)(e, T_IN, 16, 0, ADDR), 0);
	CTIL_N(host_net_close)(e);
	CTIL_N(host_net_close)(c);
	CTIL_N(host_net_close)(s);

	/* a connect to a port no one listens at */
	c = CTIL_N(host_net_open)(2, 1, 6);
	addr4(0x7F000001, (uint32_t)port);
	r = CTIL_N(host_net_connect)(c, ADDR);
	if (r == -115) {
		poll_until((uint32_t)c, 4 | 8 | 0x10);
		r = -CTIL_N(host_net_error)(c);
	}
	check("connect to a closed port", r, -111);
	CTIL_N(host_net_close)(c);

	/* an inet6 stream on ::1 */
	s = CTIL_N(host_net_open)(10, 1, 0);
	c = CTIL_N(host_net_open)(10, 1, 0);
	addr6(1, 0);
	r = CTIL_N(host_net_bind)(s, ADDR);
	if (r == -99) {
		printf("ok inet6: the host has no ::1, the stream is left out\n");
	} else {
		check("bind ::1", r, 0);
		CTIL_N(host_net_listen)(s, 1);
		CTIL_N(host_net_name)(s, 0, ADDR);
		check("its family", get16(ADDR), 10);
		check("its address", get32(ADDR + 24), 1);
		port = (int32_t)get16(ADDR + 2);
		addr6(1, (uint32_t)port);
		r = CTIL_N(host_net_connect)(c, ADDR);
		check("connect to ::1", r == 0 || r == -115, 1);
		poll_until((uint32_t)s, 1);
		e = CTIL_N(host_net_accept)(s, ADDR);
		check("accept", e >= 0, 1);
		check("the peer's family", get16(ADDR), 10);
		CTIL_N(host_net_close)(e);
	}
	CTIL_N(host_net_close)(c);
	CTIL_N(host_net_close)(s);

	/* a handle that is not open */
	check("bind a handle not open", CTIL_N(host_net_bind)(200, ADDR), -9);
	put32(SET, 200);
	put32(SET + 4, 1);
	put32(SET + 8, 0);
	check("poll it", CTIL_N(host_net_poll)(SET, 1), 1);
	check("its bits", get32(SET + 8), 0x20);

	/* the host's interface: a record, or ENETDOWN on a host with no connection. Its values are the host's, so
	   the check is their form alone: an address outside loopback, a name, at most 4 DNS servers */
	{
		int32_t r = CTIL_N(host_net_iface)(T_OUT);
		const uint8_t *i = CTIL_N(mem) + T_OUT;
		check("the interface, or ENETDOWN", r == 0 || r == -100, 1);
		if (r == 0) {
			check("its address is not loopback", i[0] != 127 && get32(T_OUT) != 0, 1);
			check("its name", i[32] != 0 && memchr(i + 32, 0, 64) != NULL, 1);
			check("its DNS servers", i[13] <= 4, 1);
		}
	}

	/* the host's resolver, with no query out of the machine: a number, localhost, a name too long */
	memcpy(CTIL_N(mem) + T_IN, "127.0.0.2", 9);
	check("resolve 127.0.0.2", CTIL_N(host_net_resolve)(T_IN, 9, T_OUT, 16), 1);
	check("its address", get32(T_OUT), 0x0200007F);
	memcpy(CTIL_N(mem) + T_IN, "localhost", 9);
	{
		int32_t r = CTIL_N(host_net_resolve)(T_IN, 9, T_OUT, 16);
		int lo = 0;
		for (int32_t k = 0; k < r; k++)
			if (get32(T_OUT + 4u * (uint32_t)k) == 0x0100007F)
				lo = 1;
		check("localhost is 127.0.0.1", lo, 1);
	}
	check("a name of 256 bytes: EAI_NONAME", CTIL_N(host_net_resolve)(T_IN, 256, T_OUT, 16), -8);
	check("the name of 127.0.0.1", CTIL_N(host_net_rname)(0x7F000001, T_OUT, 255) > 0, 1);
	CTIL_N(host_net_reset)();
	return failed;
}
