/* net.c - the unix resolute's host network (src/lib/nethost.lisp): the
 * network state's sockets on the host's BSD sockets.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The description gives each number in Linux's numbering, as the network
 * state has it (src/lib/net.lisp): domains, types, option levels and names,
 * MSG flags, poll bits and error numbers. This file maps each one by name to
 * the host's constant, so that it is right on FreeBSD and macOS too, whose
 * numbers are not Linux's. The maps are those of ScarletNX's
 * src/common/network/abi/ (errno.inc, sockopt.inc, poll.inc; GPL-3.0-or-later,
 * [SCARLETNX] in docs/refs.md).
 *
 * A handle is an index in this file's table, never a host descriptor: a
 * handle that is not open is EBADF. Each host socket is non-blocking from its
 * open and never raises SIGPIPE: no call here waits.
 *
 * An address goes through guest memory as the state's net-addr, 32 bytes
 * (little-endian words): the family (u16) at 0, the port (u16) at 2, the IPv6
 * flow (u32) at 4, the IPv4 address (u32, 127.0.0.1 is 0x7F000001) at 8, the
 * IPv6 scope (u32) at 12, the IPv6 address as two u64 (::1 is 0 and 1) at
 * 16 and 24.
 */
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE /* Darwin: SO_NOSIGPIPE and the BSD error names under -std=c99 */
#endif
#if defined(__FreeBSD__)
#define __BSD_VISIBLE 1
#endif
#define _DEFAULT_SOURCE /* glibc: the BSD socket names (ETOOMANYREFS, EHOSTDOWN) under -std=c99 */
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

#include "unix.h"

#define NET_MAX 256           /* the most sockets of a machine (the Switch's two sessions of 128) */
#define NET_CHUNK (64u << 10) /* the most bytes of one send or recv */
#define NET_ADDR_SIZE 32u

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

static int net_fd[NET_MAX];
static uint8_t net_used[NET_MAX];
static uint8_t net_buf[NET_CHUNK];

/* the host's errno as the state's number: each name the hosts share, as ScarletNX's errno.inc gives it */
static int32_t net_errno(int e)
{
	static const struct {
		int host;
		int32_t num;
	} map[] = {
		{EPERM, 1}, {ENOENT, 2}, {EINTR, 4}, {EIO, 5}, {EBADF, 9}, {EAGAIN, 11}, {ENOMEM, 12},
		{EACCES, 13}, {EFAULT, 14}, {EBUSY, 16}, {EEXIST, 17}, {EINVAL, 22}, {ENFILE, 23}, {EMFILE, 24},
		{ENOSPC, 28}, {EPIPE, 32}, {EDOM, 33}, {ERANGE, 34}, {ENAMETOOLONG, 36}, {ENOSYS, 38},
		{ENOTSOCK, 88}, {EDESTADDRREQ, 89}, {EMSGSIZE, 90}, {EPROTOTYPE, 91}, {ENOPROTOOPT, 92},
		{EPROTONOSUPPORT, 93}, {ESOCKTNOSUPPORT, 94}, {EOPNOTSUPP, 95}, {EPFNOSUPPORT, 96},
		{EAFNOSUPPORT, 97}, {EADDRINUSE, 98}, {EADDRNOTAVAIL, 99}, {ENETDOWN, 100}, {ENETUNREACH, 101},
		{ENETRESET, 102}, {ECONNABORTED, 103}, {ECONNRESET, 104}, {ENOBUFS, 105}, {EISCONN, 106},
		{ENOTCONN, 107}, {ESHUTDOWN, 108}, {ETOOMANYREFS, 109}, {ETIMEDOUT, 110}, {ECONNREFUSED, 111},
		{EHOSTDOWN, 112}, {EHOSTUNREACH, 113}, {EALREADY, 114}, {EINPROGRESS, 115},
	};
	if (e == EWOULDBLOCK)
		return L_EAGAIN;
#ifdef ENOTSUP
	if (e == ENOTSUP)
		return L_EOPNOTSUPP;
#endif
	for (size_t i = 0; i < sizeof map / sizeof map[0]; i++)
		if (map[i].host == e)
			return map[i].num;
	return L_EIO;
}

static int32_t net_fail(void) { return -net_errno(errno); }

static int net_get(uint32_t h)
{
	return h < NET_MAX && net_used[h] ? net_fd[h] : -1;
}

static void net_prepare(int fd)
{
	int on = 1;
	fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
	fcntl(fd, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#endif
	(void)on;
}

static int32_t net_take(int fd)
{
	for (uint32_t h = 0; h < NET_MAX; h++)
		if (!net_used[h]) {
			net_used[h] = 1;
			net_fd[h] = fd;
			return (int32_t)h;
		}
	close(fd);
	return -L_EMFILE;
}

static uint32_t net_ld32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

static void net_st32(uint8_t *p, uint32_t v)
{
	for (int i = 0; i < 4; i++)
		p[i] = (uint8_t)(v >> (8 * i));
}

/* the net-addr at EA as a host sockaddr -> its length, 0 for a family the host does not take */
static socklen_t net_addr_in(uint32_t ea, struct sockaddr_storage *ss)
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
static void net_addr_out(uint32_t ea, const struct sockaddr_storage *ss)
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

int32_t CTIL_N(host_net_open)(uint32_t domain, uint32_t type, uint32_t proto)
{
	int d = domain == 2 ? AF_INET : domain == 10 ? AF_INET6 : -1;
	int t = type == 1 ? SOCK_STREAM : type == 2 ? SOCK_DGRAM : type == 3 ? SOCK_RAW : -1;
	int p = proto == 6 ? IPPROTO_TCP : proto == 17 ? IPPROTO_UDP : proto == 1 ? IPPROTO_ICMP
	        : proto == 58 ? IPPROTO_ICMPV6 : proto == 0 ? 0 : -1;
	int fd;
	if (d < 0)
		return -L_EAFNOSUPPORT;
	if (t < 0)
		return -L_ESOCKTNOSUPPORT;
	if (p < 0)
		return -L_EPROTONOSUPPORT;
	fd = socket(d, t, p);
	if (fd < 0)
		return net_fail();
	net_prepare(fd);
	return net_take(fd);
}

int32_t CTIL_N(host_net_close)(uint32_t h)
{
	int fd = net_get(h);
	if (fd < 0)
		return -L_EBADF;
	net_used[h] = 0;
	close(fd);
	return 0;
}

void CTIL_N(host_net_reset)(void)
{
	for (uint32_t h = 0; h < NET_MAX; h++)
		if (net_used[h]) {
			net_used[h] = 0;
			close(net_fd[h]);
		}
}

int32_t CTIL_N(host_net_bind)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	int fd = net_get(h);
	socklen_t n;
	if (fd < 0)
		return -L_EBADF;
	n = net_addr_in(ea, &ss);
	if (n == 0)
		return -L_EAFNOSUPPORT;
	return bind(fd, (struct sockaddr *)&ss, n) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_connect)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	int fd = net_get(h);
	socklen_t n;
	if (fd < 0)
		return -L_EBADF;
	n = net_addr_in(ea, &ss);
	if (n == 0)
		return -L_EAFNOSUPPORT;
	return connect(fd, (struct sockaddr *)&ss, n) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_listen)(uint32_t h, uint32_t backlog)
{
	int fd = net_get(h);
	if (fd < 0)
		return -L_EBADF;
	return listen(fd, backlog > 1024 ? 1024 : (int)backlog) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_accept)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	socklen_t n = sizeof ss;
	int fd = net_get(h), c;
	if (fd < 0)
		return -L_EBADF;
	c = accept(fd, (struct sockaddr *)&ss, &n);
	if (c < 0)
		return net_fail();
	net_prepare(c);
	net_addr_out(ea, &ss);
	return net_take(c);
}

/* the state's MSG flags (Linux's) that reach the host: OOB 1 and PEEK 2 */
static int net_msg(uint32_t flags)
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

int32_t CTIL_N(host_net_send)(uint32_t h, uint32_t ea, uint32_t n, uint32_t flags, uint32_t to)
{
	struct sockaddr_storage ss;
	socklen_t len = 0;
	int fd = net_get(h);
	ssize_t k;
	if (fd < 0)
		return -L_EBADF;
	if (to != 0) {
		len = net_addr_in(to, &ss);
		if (len == 0)
			return -L_EAFNOSUPPORT;
	}
	if (n > NET_CHUNK)
		n = NET_CHUNK;
	CTIL_N(mem_copy_from)(net_buf, ea, n);
	k = to != 0 ? sendto(fd, net_buf, n, net_msg(flags), (struct sockaddr *)&ss, len)
	            : send(fd, net_buf, n, net_msg(flags));
	return k < 0 ? net_fail() : (int32_t)k;
}

int32_t CTIL_N(host_net_recv)(uint32_t h, uint32_t ea, uint32_t n, uint32_t flags, uint32_t from)
{
	struct sockaddr_storage ss;
	socklen_t len = sizeof ss;
	int fd = net_get(h);
	ssize_t k;
	if (fd < 0)
		return -L_EBADF;
	if (n > NET_CHUNK)
		n = NET_CHUNK;
	memset(&ss, 0, sizeof ss);
	k = recvfrom(fd, net_buf, n, net_msg(flags), (struct sockaddr *)&ss, &len);
	if (k < 0)
		return net_fail();
	CTIL_N(mem_copy_to)(ea, net_buf, (uint32_t)k);
	net_addr_out(from, &ss);
	return (int32_t)k;
}

int32_t CTIL_N(host_net_shutdown)(uint32_t h, uint32_t how)
{
	int fd = net_get(h);
	if (fd < 0)
		return -L_EBADF;
	if (how > 2)
		return -L_EINVAL;
	return shutdown(fd, how == 0 ? SHUT_RD : how == 1 ? SHUT_WR : SHUT_RDWR) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_name)(uint32_t h, uint32_t peer, uint32_t ea)
{
	struct sockaddr_storage ss;
	socklen_t len = sizeof ss;
	int fd = net_get(h);
	if (fd < 0)
		return -L_EBADF;
	memset(&ss, 0, sizeof ss);
	if ((peer ? getpeername(fd, (struct sockaddr *)&ss, &len) : getsockname(fd, (struct sockaddr *)&ss, &len)) != 0)
		return net_fail();
	net_addr_out(ea, &ss);
	return 0;
}

/* option NAME at LEVEL (Linux's) of the int and address kinds, and the IPv4 memberships, as the host's:
 * ScarletNX's sockopt.inc; KIND 0 an int, 1 an IPv4 address, 2 a membership's group */
static int net_option(uint32_t level, uint32_t name, int *hl, int *hn, int *kind)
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

int32_t CTIL_N(host_net_setopt)(uint32_t h, uint32_t level, uint32_t name, uint32_t value)
{
	int fd = net_get(h), hl, hn, kind, r;
	if (fd < 0)
		return -L_EBADF;
	if (!net_option(level, name, &hl, &hn, &kind))
		return -L_ENOPROTOOPT;
	if (kind == 1) {
		struct in_addr a;
		a.s_addr = htonl(value);
		r = setsockopt(fd, hl, hn, &a, sizeof a);
	} else if (kind == 2) {
		struct ip_mreq m;
		memset(&m, 0, sizeof m);
		m.imr_multiaddr.s_addr = htonl(value);
		m.imr_interface.s_addr = htonl(INADDR_ANY);
		r = setsockopt(fd, hl, hn, &m, sizeof m);
	} else if (hl == IPPROTO_IP && (hn == IP_MULTICAST_TTL || hn == IP_MULTICAST_LOOP)) {
		unsigned char c = (unsigned char)value; /* a byte on the BSDs, an int or a byte on Linux */
		r = setsockopt(fd, hl, hn, &c, sizeof c);
	} else {
		int v = (int)value;
		r = setsockopt(fd, hl, hn, &v, sizeof v);
	}
	return r ? net_fail() : 0;
}

int32_t CTIL_N(host_net_error)(uint32_t h)
{
	int fd = net_get(h), e = 0;
	socklen_t n = sizeof e;
	if (fd < 0)
		return -L_EBADF;
	if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &n))
		return net_fail();
	return e == 0 ? 0 : net_errno(e);
}

int32_t CTIL_N(host_net_pending)(uint32_t h)
{
	int fd = net_get(h), n = 0;
	if (fd < 0)
		return -L_EBADF;
	if (ioctl(fd, FIONREAD, &n))
		return net_fail();
	return n < 0 ? 0 : n;
}

/* the state's poll bits (Linux's: IN 1, PRI 2, OUT 4, ERR 8, HUP 0x10, NVAL 0x20) as the host's, and back */
static short net_poll_out(uint32_t want)
{
	return (short)(((want & 1) ? POLLIN : 0) | ((want & 2) ? POLLPRI : 0) | ((want & 4) ? POLLOUT : 0));
}

static uint32_t net_poll_in(short got)
{
	return ((got & POLLIN) ? 1u : 0) | ((got & POLLPRI) ? 2u : 0) | ((got & POLLOUT) ? 4u : 0) |
	       ((got & POLLERR) ? 8u : 0) | ((got & POLLHUP) ? 0x10u : 0) | ((got & POLLNVAL) ? 0x20u : 0);
}

int32_t CTIL_N(host_net_poll)(uint32_t ea, uint32_t count)
{
	struct pollfd p[NET_MAX];
	uint8_t e[12];
	int32_t got = 0;
	if (count > NET_MAX)
		count = NET_MAX;
	for (uint32_t i = 0; i < count; i++) {
		CTIL_N(mem_copy_from)(e, ea + 12u * i, 12);
		p[i].fd = net_get(net_ld32(e));
		p[i].events = net_poll_out(net_ld32(e + 4));
		p[i].revents = 0;
	}
	if (count > 0 && poll(p, (nfds_t)count, 0) < 0)
		return net_fail();
	for (uint32_t i = 0; i < count; i++) {
		uint32_t r = p[i].fd < 0 ? 0x20u : net_poll_in(p[i].revents);
		CTIL_N(mem_copy_from)(e, ea + 12u * i, 12);
		net_st32(e + 8, r);
		CTIL_N(mem_copy_to)(ea + 12u * i, e, 12);
		if (r != 0)
			got++;
	}
	return got;
}
