/* netaddr.h - what the host network's two resolutes share (unix/net.c, win32/net.c): the state's
 * Linux numbers, the net-addr in guest memory, the map of the options and the poll bits.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Each net.c includes its host's socket headers first, then this file. The maps are those of ScarletNX's
 * src/common/network/abi/ (sockopt.inc, poll.inc; GPL-3.0-or-later, [SCARLETNX] in docs/refs.md).
 *
 * An address goes through guest memory as the state's net-addr, 32 bytes (little-endian words): the family
 * (u16) at 0, the port (u16) at 2, the IPv6 flow (u32) at 4, the IPv4 address (u32, 127.0.0.1 is 0x7F000001)
 * at 8, the IPv6 scope (u32) at 12, the IPv6 address as two u64 (::1 is 0 and 1) at 16 and 24. A poll set's
 * entry is 12 bytes: the handle, the bits wanted and the bits got.
 *
 * The host's interface (host_net_iface) is a record of 96 bytes: the IPv4 address, its mask and the gateway of
 * the default route, each 4 bytes as written (192.168.0.1 is C0 A8 00 01), at 0, 4 and 8; 1 for Wi-Fi at 12;
 * the count of IPv4 DNS servers at 13; up to 4 servers, 4 bytes each, at 16; the interface's name, UTF-8 and
 * ended by a zero, at 32 (63 bytes at most).
 */
#ifndef CTIL_NETADDR_H
#define CTIL_NETADDR_H

#include <stdint.h>
#include <string.h>

#include "unix.h"

#define NET_MAX 256           /* the most sockets of a machine (the Switch's two sessions of 128) */
#define NET_CHUNK (64u << 10) /* the most bytes of one send or recv */
#define NET_ADDR_SIZE 32u
#define NET_IFACE_SIZE 96u
#define NET_IFACE_DNS 4 /* the most DNS servers in the record */
#define NET_IFACE_NAME 64u
#define NET_NAME_MAX 256u /* the bytes of a host name, with its end */

/* the host's getaddrinfo error as the state's (FreeBSD's) number: each name the hosts share, as ScarletNX's
   abi/gai.inc gives it */
static inline int32_t net_gai(int e)
{
	if (e == EAI_AGAIN)
		return 2;
	if (e == EAI_BADFLAGS)
		return 3;
	if (e == EAI_FAIL)
		return 4;
	if (e == EAI_FAMILY)
		return 5;
	if (e == EAI_MEMORY)
		return 6;
#if defined(EAI_NODATA) && EAI_NODATA != EAI_NONAME
	if (e == EAI_NODATA)
		return 7;
#endif
	if (e == EAI_NONAME)
		return 8;
	if (e == EAI_SERVICE)
		return 9;
	if (e == EAI_SOCKTYPE)
		return 10;
	return 4;
}

/* the state's (Linux's) error numbers */
#define L_EIO 5
#define L_EBADF 9
#define L_EAGAIN 11
#define L_EINVAL 22
#define L_EMFILE 24
#define L_ENOPROTOOPT 92
#define L_EPROTONOSUPPORT 93
#define L_ESOCKTNOSUPPORT 94
#define L_EOPNOTSUPP 95
#define L_EAFNOSUPPORT 97
#define L_EPIPE 32
#define L_ENETDOWN 100
#define L_EINPROGRESS 115

static inline uint32_t net_ld32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

static inline void net_st32(uint8_t *p, uint32_t v)
{
	for (int i = 0; i < 4; i++)
		p[i] = (uint8_t)(v >> (8 * i));
}

/* the net-addr at EA as a host sockaddr -> its length, 0 for a family the host does not take */
static inline socklen_t net_addr_in(uint32_t ea, struct sockaddr_storage *ss)
{
	uint8_t a[NET_ADDR_SIZE];
	uint32_t family, port;
	CTIL_N(mem_copy_from)(a, ea, NET_ADDR_SIZE);
	family = (uint32_t)a[0] | (uint32_t)a[1] << 8;
	port = (uint32_t)a[2] | (uint32_t)a[3] << 8;
	memset(ss, 0, sizeof *ss);
	if (family == 2) {
		struct sockaddr_in *s = (struct sockaddr_in *)ss;
		uint32_t v = net_ld32(a + 8);
		s->sin_family = AF_INET;
		s->sin_port = htons((uint16_t)port);
		s->sin_addr.s_addr = htonl(v);
		return sizeof *s;
	}
	if (family == 10) {
		struct sockaddr_in6 *s = (struct sockaddr_in6 *)ss;
		s->sin6_family = AF_INET6;
		s->sin6_port = htons((uint16_t)port);
		s->sin6_flowinfo = htonl(net_ld32(a + 4));
		s->sin6_scope_id = net_ld32(a + 12);
		/* the two u64, high then low, each little-endian: the address's bytes are their big-endian bytes */
		for (int i = 0; i < 8; i++) {
			s->sin6_addr.s6_addr[i] = a[16 + 7 - i];
			s->sin6_addr.s6_addr[8 + i] = a[24 + 7 - i];
		}
		return sizeof *s;
	}
	return 0;
}

/* a host sockaddr as the net-addr at EA (the any address of no family when the host gives another) */
static inline void net_addr_out(uint32_t ea, const struct sockaddr_storage *ss)
{
	uint8_t a[NET_ADDR_SIZE] = {0};
	if (ss->ss_family == AF_INET) {
		const struct sockaddr_in *s = (const struct sockaddr_in *)ss;
		uint32_t port = ntohs(s->sin_port);
		a[0] = 2;
		a[2] = (uint8_t)port;
		a[3] = (uint8_t)(port >> 8);
		net_st32(a + 8, ntohl(s->sin_addr.s_addr));
	} else if (ss->ss_family == AF_INET6) {
		const struct sockaddr_in6 *s = (const struct sockaddr_in6 *)ss;
		uint32_t port = ntohs(s->sin6_port);
		a[0] = 10;
		a[2] = (uint8_t)port;
		a[3] = (uint8_t)(port >> 8);
		net_st32(a + 4, ntohl(s->sin6_flowinfo));
		net_st32(a + 12, s->sin6_scope_id);
		for (int i = 0; i < 8; i++) {
			a[16 + 7 - i] = s->sin6_addr.s6_addr[i];
			a[24 + 7 - i] = s->sin6_addr.s6_addr[8 + i];
		}
	}
	CTIL_N(mem_copy_to)(ea, a, NET_ADDR_SIZE);
}

/* the state's MSG flags (Linux's) that reach the host: OOB 1 and PEEK 2 */
static inline int net_msg(uint32_t flags)
{
	int f = 0;
	if (flags & 1)
		f |= MSG_OOB;
	if (flags & 2)
		f |= MSG_PEEK;
#ifdef MSG_NOSIGNAL
	f |= MSG_NOSIGNAL;
#endif
	return f;
}


/* option NAME at LEVEL (Linux's) of the int and address kinds, and the IPv4 memberships, as the host's:
 * ScarletNX's sockopt.inc; KIND 0 an int, 1 an IPv4 address, 2 a membership's group */
static inline int net_option(uint32_t level, uint32_t name, int *hl, int *hn, int *kind)
{
	static const struct {
		uint16_t level, name;
		int hl, hn, kind;
	} map[] = {
		{1, 2, SOL_SOCKET, SO_REUSEADDR, 0}, {1, 5, SOL_SOCKET, SO_DONTROUTE, 0},
		{1, 6, SOL_SOCKET, SO_BROADCAST, 0}, {1, 7, SOL_SOCKET, SO_SNDBUF, 0},
		{1, 8, SOL_SOCKET, SO_RCVBUF, 0}, {1, 9, SOL_SOCKET, SO_KEEPALIVE, 0},
		{1, 10, SOL_SOCKET, SO_OOBINLINE, 0},
#ifdef SO_REUSEPORT
		{1, 15, SOL_SOCKET, SO_REUSEPORT, 0},
#endif
		{1, 18, SOL_SOCKET, SO_RCVLOWAT, 0},
		{0, 1, IPPROTO_IP, IP_TOS, 0}, {0, 2, IPPROTO_IP, IP_TTL, 0},
		{0, 32, IPPROTO_IP, IP_MULTICAST_IF, 1}, {0, 33, IPPROTO_IP, IP_MULTICAST_TTL, 0},
		{0, 34, IPPROTO_IP, IP_MULTICAST_LOOP, 0}, {0, 35, IPPROTO_IP, IP_ADD_MEMBERSHIP, 2},
		{0, 36, IPPROTO_IP, IP_DROP_MEMBERSHIP, 2},
		{41, 16, IPPROTO_IPV6, IPV6_UNICAST_HOPS, 0}, {41, 18, IPPROTO_IPV6, IPV6_MULTICAST_HOPS, 0},
		{41, 19, IPPROTO_IPV6, IPV6_MULTICAST_LOOP, 0}, {41, 26, IPPROTO_IPV6, IPV6_V6ONLY, 0},
		{6, 1, IPPROTO_TCP, TCP_NODELAY, 0},
	};
	for (size_t i = 0; i < sizeof map / sizeof map[0]; i++)
		if (map[i].level == level && map[i].name == name) {
			*hl = map[i].hl;
			*hn = map[i].hn;
			*kind = map[i].kind;
			return 1;
		}
	return 0;
}

/* the state's poll bits (Linux's: IN 1, PRI 2, OUT 4, ERR 8, HUP 0x10, NVAL 0x20) as the host's, and back.
 * WSAPoll refuses PRI in the events it is asked for (ScarletNX's poll.inc): on Windows it is not asked */
static inline short net_poll_out(uint32_t want)
{
#ifdef _WIN32
	return (short)(((want & 1) ? POLLIN : 0) | ((want & 4) ? POLLOUT : 0));
#else
	return (short)(((want & 1) ? POLLIN : 0) | ((want & 2) ? POLLPRI : 0) | ((want & 4) ? POLLOUT : 0));
#endif
}

static inline uint32_t net_poll_in(short got)
{
	return ((got & POLLIN) ? 1u : 0) | ((got & POLLPRI) ? 2u : 0) | ((got & POLLOUT) ? 4u : 0) |
	       ((got & POLLERR) ? 8u : 0) | ((got & POLLHUP) ? 0x10u : 0) | ((got & POLLNVAL) ? 0x20u : 0);
}

#endif
