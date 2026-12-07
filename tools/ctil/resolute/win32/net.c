/* net.c - the win32 resolute's host network (src/lib/nethost.lisp): the
 * network state's sockets on Winsock.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The same host functions as the unix resolute's net.c, and its net-addr,
 * option and poll maps (../unix/netaddr.h). What Winsock does otherwise:
 *  - WSAStartup 2.2 at the first open, and WSACleanup at exit; a failed
 *    start makes each open ENETDOWN;
 *  - ioctlsocket(FIONBIO) makes a socket non-blocking, and WSAPoll polls
 *    the set, asked for IN and OUT alone (it refuses PRI);
 *  - the errors are ScarletNX's errno_win32.inc (GPL-3.0-or-later,
 *    [SCARLETNX] in docs/refs.md; a port of the Windows half of Eden's
 *    TranslateNativeError, [EDEN]), with its two special cases:
 *    WSAEWOULDBLOCK from a connect is EINPROGRESS, and WSAECONNABORTED from
 *    a send is EPIPE, as POSIX hosts give them;
 *  - a datagram longer than the buffer is cut, as on POSIX: Winsock fails
 *    it with WSAEMSGSIZE after it fills the buffer;
 *  - a datagram socket does not take an ICMP port-unreachable as a reset of
 *    its next recv (SIO_UDP_CONNRESET off), as on POSIX;
 *  - an inet6 socket takes IPv4 too (IPV6_V6ONLY off), as on Linux;
 *  - host_net_iface reads the adapters with GetAdaptersAddresses, as
 *    ScarletNX's net_iface.c does: the IPv4 address, the mask of its prefix,
 *    the gateway, Wi-Fi by the adapter's type, the friendly name in UTF-8
 *    and the adapter's DNS servers;
 *  - host_net_resolve and host_net_rname are Winsock's getaddrinfo and
 *    getnameinfo, as the unix resolute's: they wait for the answer.
 */
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <mswsock.h>
#include <iphlpapi.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "netaddr.h"

#ifndef SIO_UDP_CONNRESET
#define SIO_UDP_CONNRESET _WSAIOW(IOC_VENDOR, 12)
#endif

static SOCKET net_fd[NET_MAX];
static uint8_t net_used[NET_MAX];
static uint8_t net_buf[NET_CHUNK];
static int net_started; /* 0 not yet, 1 up, -1 WSAStartup failed */

static void net_stop(void) { WSACleanup(); }

static int net_start(void)
{
	if (net_started == 0) {
		WSADATA wsa;
		if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
			net_started = -1;
		} else {
			net_started = 1;
			atexit(net_stop);
		}
	}
	return net_started == 1;
}

/* Winsock's error as the state's number (errno_win32.inc) */
static int32_t net_errno(int e)
{
	static const struct {
		int host;
		int32_t num;
	} map[] = {
		{WSAEINTR, 4}, {WSAEBADF, 9}, {WSAEACCES, 13}, {WSAEFAULT, 14}, {WSAEINVAL, 22}, {WSAEMFILE, 24},
		{WSAEWOULDBLOCK, 11}, {WSAEINPROGRESS, 115}, {WSAEALREADY, 114}, {WSAENOTSOCK, 88},
		{WSAEDESTADDRREQ, 89}, {WSAEMSGSIZE, 90}, {WSAEPROTOTYPE, 91}, {WSAENOPROTOOPT, 92},
		{WSAEPROTONOSUPPORT, 93}, {WSAESOCKTNOSUPPORT, 94}, {WSAEOPNOTSUPP, 95}, {WSAEPFNOSUPPORT, 96},
		{WSAEAFNOSUPPORT, 97}, {WSAEADDRINUSE, 98}, {WSAEADDRNOTAVAIL, 99}, {WSAENETDOWN, 100},
		{WSAENETUNREACH, 101}, {WSAENETRESET, 102}, {WSAECONNABORTED, 103}, {WSAECONNRESET, 104},
		{WSAENOBUFS, 105}, {WSAEISCONN, 106}, {WSAENOTCONN, 107}, {WSAESHUTDOWN, 108},
		{WSAETOOMANYREFS, 109}, {WSAETIMEDOUT, 110}, {WSAECONNREFUSED, 111}, {WSAELOOP, 40},
		{WSAENAMETOOLONG, 36}, {WSAEHOSTDOWN, 112}, {WSAEHOSTUNREACH, 113}, {WSAEDQUOT, 122},
		{WSAESTALE, 116}, {WSAECANCELLED, 125}, {WSA_NOT_ENOUGH_MEMORY, 12}, {WSANOTINITIALISED, 100},
	};
	for (size_t i = 0; i < sizeof map / sizeof map[0]; i++)
		if (map[i].host == e)
			return map[i].num;
	return L_EIO;
}

static int32_t net_fail(void) { return -net_errno(WSAGetLastError()); }

static SOCKET net_get(uint32_t h)
{
	return h < NET_MAX && net_used[h] ? net_fd[h] : INVALID_SOCKET;
}

static int32_t net_take(SOCKET fd)
{
	u_long on = 1;
	ioctlsocket(fd, FIONBIO, &on);
	for (uint32_t h = 0; h < NET_MAX; h++)
		if (!net_used[h]) {
			net_used[h] = 1;
			net_fd[h] = fd;
			return (int32_t)h;
		}
	closesocket(fd);
	return -L_EMFILE;
}

int32_t CTIL_N(host_net_open)(uint32_t domain, uint32_t type, uint32_t proto)
{
	int d = domain == 2 ? AF_INET : domain == 10 ? AF_INET6 : -1;
	int t = type == 1 ? SOCK_STREAM : type == 2 ? SOCK_DGRAM : type == 3 ? SOCK_RAW : -1;
	int p = proto == 6 ? IPPROTO_TCP : proto == 17 ? IPPROTO_UDP : proto == 1 ? IPPROTO_ICMP
	        : proto == 58 ? IPPROTO_ICMPV6 : proto == 0 ? 0 : -1;
	SOCKET fd;
	if (d < 0)
		return -L_EAFNOSUPPORT;
	if (t < 0)
		return -L_ESOCKTNOSUPPORT;
	if (p < 0)
		return -L_EPROTONOSUPPORT;
	if (!net_start())
		return -L_ENETDOWN;
	fd = socket(d, t, p);
	if (fd == INVALID_SOCKET)
		return net_fail();
	if (d == AF_INET6) {
		DWORD off = 0;
		setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, (const char *)&off, sizeof off);
	}
	if (t == SOCK_DGRAM) {
		BOOL off = FALSE;
		DWORD n = 0;
		WSAIoctl(fd, SIO_UDP_CONNRESET, &off, sizeof off, NULL, 0, &n, NULL, NULL);
	}
	return net_take(fd);
}

int32_t CTIL_N(host_net_close)(uint32_t h)
{
	SOCKET fd = net_get(h);
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	net_used[h] = 0;
	closesocket(fd);
	return 0;
}

void CTIL_N(host_net_reset)(void)
{
	for (uint32_t h = 0; h < NET_MAX; h++)
		if (net_used[h]) {
			net_used[h] = 0;
			closesocket(net_fd[h]);
		}
}

int32_t CTIL_N(host_net_bind)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	SOCKET fd = net_get(h);
	socklen_t n;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	n = net_addr_in(ea, &ss);
	if (n == 0)
		return -L_EAFNOSUPPORT;
	return bind(fd, (struct sockaddr *)&ss, n) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_connect)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	SOCKET fd = net_get(h);
	socklen_t n;
	int e;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	n = net_addr_in(ea, &ss);
	if (n == 0)
		return -L_EAFNOSUPPORT;
	if (connect(fd, (struct sockaddr *)&ss, n) == 0)
		return 0;
	e = WSAGetLastError();
	return e == WSAEWOULDBLOCK ? -L_EINPROGRESS : -net_errno(e);
}

int32_t CTIL_N(host_net_listen)(uint32_t h, uint32_t backlog)
{
	SOCKET fd = net_get(h);
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	return listen(fd, backlog > 1024 ? 1024 : (int)backlog) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_accept)(uint32_t h, uint32_t ea)
{
	struct sockaddr_storage ss;
	socklen_t n = sizeof ss;
	SOCKET fd = net_get(h), c;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	c = accept(fd, (struct sockaddr *)&ss, &n);
	if (c == INVALID_SOCKET)
		return net_fail();
	net_addr_out(ea, &ss);
	return net_take(c);
}

int32_t CTIL_N(host_net_send)(uint32_t h, uint32_t ea, uint32_t n, uint32_t flags, uint32_t to)
{
	struct sockaddr_storage ss;
	socklen_t len = 0;
	SOCKET fd = net_get(h);
	int k, e;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (to != 0) {
		len = net_addr_in(to, &ss);
		if (len == 0)
			return -L_EAFNOSUPPORT;
	}
	if (n > NET_CHUNK)
		n = NET_CHUNK;
	CTIL_N(mem_copy_from)(net_buf, ea, n);
	k = to != 0 ? sendto(fd, (const char *)net_buf, (int)n, net_msg(flags), (struct sockaddr *)&ss, len)
	            : send(fd, (const char *)net_buf, (int)n, net_msg(flags));
	if (k != SOCKET_ERROR)
		return (int32_t)k;
	e = WSAGetLastError();
	return e == WSAECONNABORTED ? -L_EPIPE : -net_errno(e);
}

int32_t CTIL_N(host_net_recv)(uint32_t h, uint32_t ea, uint32_t n, uint32_t flags, uint32_t from)
{
	struct sockaddr_storage ss;
	socklen_t len = sizeof ss;
	SOCKET fd = net_get(h);
	int k;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (n > NET_CHUNK)
		n = NET_CHUNK;
	memset(&ss, 0, sizeof ss);
	k = recvfrom(fd, (char *)net_buf, (int)n, net_msg(flags), (struct sockaddr *)&ss, &len);
	if (k == SOCKET_ERROR) {
		if (WSAGetLastError() != WSAEMSGSIZE)
			return net_fail();
		k = (int)n;
	}
	CTIL_N(mem_copy_to)(ea, net_buf, (uint32_t)k);
	net_addr_out(from, &ss);
	return (int32_t)k;
}

int32_t CTIL_N(host_net_shutdown)(uint32_t h, uint32_t how)
{
	SOCKET fd = net_get(h);
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (how > 2)
		return -L_EINVAL;
	return shutdown(fd, how == 0 ? SD_RECEIVE : how == 1 ? SD_SEND : SD_BOTH) ? net_fail() : 0;
}

int32_t CTIL_N(host_net_name)(uint32_t h, uint32_t peer, uint32_t ea)
{
	struct sockaddr_storage ss;
	socklen_t len = sizeof ss;
	SOCKET fd = net_get(h);
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	memset(&ss, 0, sizeof ss);
	if ((peer ? getpeername(fd, (struct sockaddr *)&ss, &len) : getsockname(fd, (struct sockaddr *)&ss, &len)) != 0)
		return net_fail();
	net_addr_out(ea, &ss);
	return 0;
}

int32_t CTIL_N(host_net_setopt)(uint32_t h, uint32_t level, uint32_t name, uint32_t value)
{
	SOCKET fd = net_get(h);
	int hl, hn, kind, r;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (!net_option(level, name, &hl, &hn, &kind))
		return -L_ENOPROTOOPT;
	if (kind == 1) {
		struct in_addr a;
		a.s_addr = htonl(value);
		r = setsockopt(fd, hl, hn, (const char *)&a, sizeof a);
	} else if (kind == 2) {
		struct ip_mreq m;
		memset(&m, 0, sizeof m);
		m.imr_multiaddr.s_addr = htonl(value);
		m.imr_interface.s_addr = htonl(INADDR_ANY);
		r = setsockopt(fd, hl, hn, (const char *)&m, sizeof m);
	} else {
		/* each int option is a DWORD on Windows, the multicast TTL and loop too */
		DWORD v = value;
		r = setsockopt(fd, hl, hn, (const char *)&v, sizeof v);
	}
	return r ? net_fail() : 0;
}

int32_t CTIL_N(host_net_error)(uint32_t h)
{
	SOCKET fd = net_get(h);
	int e = 0;
	socklen_t n = sizeof e;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (getsockopt(fd, SOL_SOCKET, SO_ERROR, (char *)&e, &n))
		return net_fail();
	return e == 0 ? 0 : net_errno(e);
}

int32_t CTIL_N(host_net_pending)(uint32_t h)
{
	SOCKET fd = net_get(h);
	u_long n = 0;
	if (fd == INVALID_SOCKET)
		return -L_EBADF;
	if (ioctlsocket(fd, FIONREAD, &n))
		return net_fail();
	return n > 0x7FFFFFFFu ? 0x7FFFFFFF : (int32_t)n;
}

int32_t CTIL_N(host_net_poll)(uint32_t ea, uint32_t count)
{
	WSAPOLLFD p[NET_MAX];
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
	/* WSAPoll fails a set with a socket that is not one: such an entry is NVAL, and is not given to it */
	{
		WSAPOLLFD q[NET_MAX];
		uint32_t map[NET_MAX], k = 0;
		for (uint32_t i = 0; i < count; i++)
			if (p[i].fd != INVALID_SOCKET) {
				q[k] = p[i];
				map[k++] = i;
			}
		if (k > 0 && WSAPoll(q, k, 0) == SOCKET_ERROR)
			return net_fail();
		for (uint32_t j = 0; j < k; j++)
			p[map[j]].revents = q[j].revents;
	}
	for (uint32_t i = 0; i < count; i++) {
		uint32_t r = p[i].fd == INVALID_SOCKET ? 0x20u : net_poll_in(p[i].revents);
		CTIL_N(mem_copy_from)(e, ea + 12u * i, 12);
		net_st32(e + 8, r);
		CTIL_N(mem_copy_to)(ea + 12u * i, e, 12);
		if (r != 0)
			got++;
	}
	return got;
}

/* the local address of the default route, 0 when the host has none */
static int net_routed(struct in_addr *out)
{
	struct sockaddr_in to, me;
	int len = sizeof me, ok;
	SOCKET fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd == INVALID_SOCKET)
		return 0;
	memset(&to, 0, sizeof to);
	to.sin_family = AF_INET;
	to.sin_port = htons(53);
	to.sin_addr.s_addr = htonl(0x08080808u);
	memset(&me, 0, sizeof me);
	ok = connect(fd, (struct sockaddr *)&to, sizeof to) == 0 && getsockname(fd, (struct sockaddr *)&me, &len) == 0 &&
	     me.sin_addr.s_addr != 0;
	if (ok)
		*out = me.sin_addr;
	closesocket(fd);
	return ok;
}

static IP_ADAPTER_ADDRESSES *net_adapters(void)
{
	ULONG size = 16u * 1024u;
	for (int tries = 0; tries < 4; tries++) {
		IP_ADAPTER_ADDRESSES *a = malloc(size);
		ULONG r;
		if (!a)
			return NULL;
		r = GetAdaptersAddresses(AF_UNSPEC, GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_INCLUDE_GATEWAYS,
					 NULL, a, &size);
		if (r == NO_ERROR)
			return a;
		free(a);
		if (r != ERROR_BUFFER_OVERFLOW)
			return NULL;
	}
	return NULL;
}

int32_t CTIL_N(host_net_iface)(uint32_t ea)
{
	IP_ADAPTER_ADDRESSES *list, *pick = NULL;
	IP_ADAPTER_UNICAST_ADDRESS *pick_u = NULL;
	struct in_addr routed;
	uint8_t r[NET_IFACE_SIZE];
	int have;
	if (!net_start())
		return -L_ENETDOWN;
	have = net_routed(&routed);
	list = net_adapters();
	for (IP_ADAPTER_ADDRESSES *a = list; a; a = a->Next) {
		IP_ADAPTER_UNICAST_ADDRESS *u = a->FirstUnicastAddress;
		if (a->OperStatus != IfOperStatusUp || a->IfType == IF_TYPE_SOFTWARE_LOOPBACK)
			continue;
		while (u && u->Address.lpSockaddr->sa_family != AF_INET)
			u = u->Next;
		if (!u)
			continue;
		if (!pick) {
			pick = a;
			pick_u = u;
		}
		if (have && ((struct sockaddr_in *)u->Address.lpSockaddr)->sin_addr.s_addr == routed.s_addr) {
			pick = a;
			pick_u = u;
			break;
		}
	}
	if (!pick) {
		free(list);
		return -L_ENETDOWN;
	}
	memset(r, 0, sizeof r);
	memcpy(r, &((struct sockaddr_in *)pick_u->Address.lpSockaddr)->sin_addr, 4);
	{
		unsigned prefix = pick_u->OnLinkPrefixLength;
		uint32_t m = prefix >= 32 ? 0xFFFFFFFFu : prefix ? ~((1u << (32 - prefix)) - 1u) : 0;
		for (int i = 0; i < 4; i++)
			r[4 + i] = (uint8_t)(m >> (24 - i * 8));
	}
	for (IP_ADAPTER_GATEWAY_ADDRESS *g = pick->FirstGatewayAddress; g; g = g->Next)
		if (g->Address.lpSockaddr->sa_family == AF_INET) {
			memcpy(r + 8, &((struct sockaddr_in *)g->Address.lpSockaddr)->sin_addr, 4);
			break;
		}
	r[12] = pick->IfType == IF_TYPE_IEEE80211;
	for (IP_ADAPTER_DNS_SERVER_ADDRESS *d = pick->FirstDnsServerAddress; d && r[13] < NET_IFACE_DNS; d = d->Next)
		if (d->Address.lpSockaddr->sa_family == AF_INET) {
			memcpy(r + 16 + 4u * r[13], &((struct sockaddr_in *)d->Address.lpSockaddr)->sin_addr, 4);
			r[13]++;
		}
	WideCharToMultiByte(CP_UTF8, 0, pick->FriendlyName, -1, (char *)r + 32, (int)NET_IFACE_NAME - 1, NULL, NULL);
	r[32 + NET_IFACE_NAME - 1] = 0;
	free(list);
	CTIL_N(mem_copy_to)(ea, r, NET_IFACE_SIZE);
	return 0;
}

/* the IPv4 addresses of the name at EA (N bytes): up to MAX of them, 4 bytes each as written, at OUT -> their
 * count, or -(the getaddrinfo error). The host's resolver waits for its answer */
int32_t CTIL_N(host_net_resolve)(uint32_t ea, uint32_t n, uint32_t out, uint32_t max)
{
	char name[NET_NAME_MAX];
	struct addrinfo hints, *list = NULL;
	int32_t count = 0;
	int r;
	if (n >= NET_NAME_MAX)
		return -8;
	if (!net_start())
		return -2;
	CTIL_N(mem_copy_from)((uint8_t *)name, ea, n);
	name[n] = 0;
	memset(&hints, 0, sizeof hints);
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_STREAM;
	r = getaddrinfo(name, NULL, &hints, &list);
	if (r != 0)
		return -net_gai(r);
	for (struct addrinfo *a = list; a && (uint32_t)count < max; a = a->ai_next) {
		uint8_t b[4];
		int seen = 0;
		if (a->ai_family != AF_INET)
			continue;
		memcpy(b, &((struct sockaddr_in *)a->ai_addr)->sin_addr, 4);
		for (int32_t k = 0; k < count; k++) {
			uint8_t c[4];
			CTIL_N(mem_copy_from)(c, out + 4u * (uint32_t)k, 4);
			if (memcmp(b, c, 4) == 0)
				seen = 1;
		}
		if (!seen)
			CTIL_N(mem_copy_to)(out + 4u * (uint32_t)count++, b, 4);
	}
	freeaddrinfo(list);
	return count;
}

/* the name of the IPv4 address A4 (127.0.0.1 is 0x7F000001), the host's reverse lookup, at OUT (MAX bytes at
 * most, with no end) -> its length, or -(the getaddrinfo error) */
int32_t CTIL_N(host_net_rname)(uint32_t a4, uint32_t out, uint32_t max)
{
	struct sockaddr_in s;
	char name[NET_NAME_MAX];
	size_t len;
	int r;
	if (!net_start())
		return -2;
	memset(&s, 0, sizeof s);
	s.sin_family = AF_INET;
	s.sin_addr.s_addr = htonl(a4);
	r = getnameinfo((struct sockaddr *)&s, sizeof s, name, sizeof name, NULL, 0, NI_NAMEREQD);
	if (r != 0)
		return -net_gai(r);
	len = strlen(name);
	if (len > max)
		len = max;
	CTIL_N(mem_copy_to)(out, (const uint8_t *)name, (uint32_t)len);
	return (int32_t)len;
}
