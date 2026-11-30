/* unix.c - the unix resolute's out-of-line host functions and start-up.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#define _DEFAULT_SOURCE /* glibc: mmap flags and clock_gettime under -std=c99 */
#define _FILE_OFFSET_BITS 64
#include <fcntl.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "ps3rt.h"
#include "unix.h"

uint8_t *lps3_mem;

void lps3_trap(const char *what, const char *where)
{
	fflush(stdout);
	fprintf(stderr, "lisp-ps3: trap: %s at %s\n", what, where);
	abort();
}

void ctil_host_write_string(const char *s) { fputs(s, stdout); }
void ctil_host_write_dec(int64_t x) { printf("%" PRId64, x); }
void ctil_host_write_udec(uint64_t x) { printf("%" PRIu64, x); }
void ctil_host_write_hex(uint64_t x, uint8_t digits) { printf("%0*" PRIX64, (int)digits, x); }
void ctil_host_newline(void) { putchar('\n'); }

uint64_t ctil_host_timebase(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	/* 79 800 000 ticks per second */
	return (uint64_t)ts.tv_sec * 79800000u + (uint64_t)ts.tv_nsec * 798u / 10000u;
}

/* ---- the loader's host files (src/loader/hosts.lisp) ---- */

#define HOST_FILE_MAX 16
static int host_fd[HOST_FILE_MAX] = {-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
static int lps3_argc;
static char **lps3_argv;

/* the LEN guest bytes at EA as a NUL-terminated string in BUF; 0 if too long */
static char *guest_string(uint32_t ea, uint32_t len, char *buf, size_t size)
{
	uint32_t i;
	if (len >= size)
		return NULL;
	for (i = 0; i < len; i++)
		buf[i] = (char)lps3_mem[(uint32_t)(ea + i)];
	buf[len] = 0;
	return buf;
}

int32_t ctil_host_file_open(uint32_t path, uint32_t len)
{
	char name[4096];
	int h, fd;
	if (!guest_string(path, len, name, sizeof name))
		return -1;
	for (h = 0; h < HOST_FILE_MAX && host_fd[h] >= 0; h++)
		;
	if (h == HOST_FILE_MAX)
		return -6;
	fd = open(name, O_RDONLY);
	if (fd < 0)
		return -1;
	host_fd[h] = fd;
	return h;
}

static int host_file_fd(uint32_t h) { return h < HOST_FILE_MAX ? host_fd[h] : -1; }

int64_t ctil_host_file_size(uint32_t h)
{
	struct stat st;
	int fd = host_file_fd(h);
	if (fd < 0)
		return -4;
	if (fstat(fd, &st) != 0)
		return -5;
	return (int64_t)st.st_size;
}

int64_t ctil_host_file_read(uint32_t h, uint64_t off, uint32_t ea, uint32_t n)
{
	int fd = host_file_fd(h);
	uint64_t done = 0, room = ((uint64_t)1 << 32) - ea;
	if (fd < 0)
		return -4;
	if (n > room)
		n = (uint32_t)room;
	while (done < n) {
		ssize_t k = pread(fd, lps3_mem + ea + done, (size_t)(n - done), (off_t)(off + done));
		if (k < 0)
			return -5;
		if (k == 0)
			break;
		done += (uint64_t)k;
	}
	return (int64_t)done;
}

int32_t ctil_host_file_close(uint32_t h)
{
	int fd = host_file_fd(h);
	if (fd < 0)
		return -4;
	close(fd);
	host_fd[h] = -1;
	return 0;
}

void ctil_host_write_bytes(uint32_t ea, uint32_t len)
{
	uint32_t i;
	for (i = 0; i < len; i++)
		putchar(lps3_mem[(uint32_t)(ea + i)]);
}

int32_t ctil_host_arg(uint32_t i, uint32_t ea, uint32_t max)
{
	size_t n;
	if ((int64_t)i + 1 >= lps3_argc)
		return -1;
	n = strlen(lps3_argv[i + 1]);
	if (n > max)
		n = max;
	memcpy(lps3_mem + ea, lps3_argv[i + 1], n);
	return (int32_t)n;
}

/* 32 hex digits -> 16 bytes at guest EA; 0, or -1 when S is not that */
static int32_t put_hex_key(const char *s, uint32_t ea)
{
	int i;
	if (!s || strlen(s) != 32)
		return -1;
	for (i = 0; i < 16; i++) {
		unsigned v;
		if (sscanf(s + 2 * i, "%2x", &v) != 1)
			return -1;
		lps3_mem[(uint32_t)(ea + i)] = (uint8_t)v;
	}
	return 0;
}

/* the disc key: LPS3_DISC_KEY, 32 hex digits (the contents of a .dkey) */
int32_t ctil_host_disc_key(uint32_t ea) { return put_hex_key(getenv("LPS3_DISC_KEY"), ea); }

/* an NPDRM license: $LPS3_RAP_DIR/<content id>.rap, else LPS3_KLICENSEE
 * (32 hex digits) */
int32_t ctil_host_npdrm_license(uint32_t cid, uint32_t ea)
{
	const char *dir = getenv("LPS3_RAP_DIR");
	char id[49], path[4096];
	if (dir && guest_string(cid, 48, id, sizeof id)) {
		FILE *f;
		snprintf(path, sizeof path, "%s/%s.rap", dir, id);
		f = fopen(path, "rb");
		if (f) {
			uint8_t rap[16];
			size_t k = fread(rap, 1, 16, f);
			fclose(f);
			if (k == 16) {
				memcpy(lps3_mem + ea, rap, 16);
				return 1;
			}
		}
	}
	return put_hex_key(getenv("LPS3_KLICENSEE"), ea) == 0 ? 2 : -1;
}

/* the entry the description defines with (define-entry ... "lps3_main" ...) */
void lps3_main(void);

int main(int argc, char **argv)
{
	void *m = mmap(NULL, (size_t)1 << 32, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (m == MAP_FAILED) {
		perror("lisp-ps3: mmap of guest memory");
		return 1;
	}
	lps3_mem = m;
	lps3_argc = argc;
	lps3_argv = argv;
	lps3_main();
	fflush(stdout);
	return 0;
}
