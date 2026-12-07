/* ctil: a whole run kept in a cache outside the tree, as ccache keeps a compilation.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 *   ctil --eval --cache DIR [--cache-max MIB] ...
 *   ctil --emit OUT.c --cache DIR [--cache-max MIB] ...
 *
 * What a run gives (what it prints on both streams, and the file --emit writes) follows from ctil
 * itself, the mode and its options, the bytes of the files it was started with, the environment values
 * ctil's own C reads (CTIL_GC_STATS, CTIL_GC_STRESS), and whatever the Lisp reads besides: an environment
 * value, a file it opens, loads or probes. All but the last are known before anything is evaluated, and
 * their digest is the run's key. DIR holds:
 *
 *   <key>.inputs     for each run kept under the key, what that run read besides (a line for each: its
 *                    kind, how it read, its name) and the name of its result
 *   <result>.run     a result: the file --emit wrote, then what the run printed on stdout and on stderr
 *
 * A run whose key has a kept run that read besides what reads the same now takes its result: it writes the
 * file, prints both streams, says on stderr where they came from, and evaluates nothing. Any other run goes
 * on as without a cache, its streams copied on their way out, and is kept once it ended well. Not kept: a
 * run that failed, one whose Lisp opened a file for writing (the cache would not write it again), one
 * that read something two ways, one whose files changed while it ran; each says so on stderr, with why.
 * Two runs with the same inputs give the same bytes: a result that differs from the one kept under its
 * name (the file, or stdout) is an error that names both.
 *
 * Of the path of a file ctil was started with, only the name after the last '/' is an input (the emitted C
 * says "name:line" where a check may fail), with its bytes: a tree elsewhere whose files hold the same bytes
 * takes the same result. A run that names a folder of its files in what it gives (a warning's "path:line")
 * is kept for the runs started with the same paths alone. CTIL_WORKERS is no input, nor what %CACHE-READ
 * reads.
 *
 * --cache-max: the most DIR's results may take, in MiB (0: no limit). Past it, a run that keeps a result
 * removes the ones taken or kept longest ago. Needs fork (the copy of the streams): where there is none
 * (MS-DOS, Windows) --cache is refused.
 */
#define _POSIX_C_SOURCE 200809L /* fork, pipe, poll, dup2, opendir, futimens: ctil is C99 */
#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#endif
#include "lisp.h"
#include "stoke.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if (defined(__unix__) || defined(__APPLE__)) && !defined(__DJGPP__) && !defined(__MSDOS__)
#define CTIL_HAVE_FORK 1 /* as worker.c */
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#endif

#define RUN_MAGIC "ctil run 1"
#define INPUTS_MAGIC "ctil runs 1\n"

#ifndef CTIL_HAVE_FORK

int runcache_take(const char *dir, long max_mib, const char *mode, const char *out, const char *resolutes,
		  const char *prefix, int nfiles, char **files)
{
	(void)max_mib, (void)mode, (void)out, (void)resolutes, (void)prefix, (void)nfiles, (void)files;
	fprintf(stderr, "ctil: --cache %s: this ctil keeps no runs (it has no fork: MS-DOS, Windows); run it without --cache\n",
		dir);
	exit(2);
}
void runcache_keep(void) {}
void runcache_static_load(void) {}
int runcache_notes(void) { return 0; }
void runcache_note_load(const char *path, const void *bytes, size_t n, const char *hex)
{
	(void)path, (void)bytes, (void)n, (void)hex;
}
void runcache_note(const char *kind, const char *name, const char *state) { (void)kind, (void)name, (void)state; }
void runcache_wrote(const char *path) { (void)path; }
void runcache_note_gpu(void) {}

#else

static struct {
	int on;                 /* this run's inputs are noted, to keep it */
	pid_t owner;            /* the ctil that keeps it (a worker only notes) */
	const char *dir, *out;  /* the cache's folder; --emit's file (NULL: --eval) */
	long max_mib;
	unsigned char key[32];  /* the run's key, from the files as they read before the run */
	char key_hex[65];
	ctil_sha256 loaded;     /* the same digest over the files as the run loaded them */
	int static_next;        /* the next load is of a file ctil was started with */
	int notes_fd;           /* what the Lisp read besides, a line each: shared with the workers */
	int out_fd, err_fd;     /* the streams ctil was started with */
	pid_t tee;              /* the copy of the streams */
	char *notes_path, *stdout_path, *stderr_path;
	char **files;           /* the files ctil was started with */
	int nfiles;
	char paths_hex[65];     /* the digest of their paths */
} rc;

static void die(const char *fmt, const char *a, const char *b)
{
	fputs("ctil: ", stderr);
	fprintf(stderr, fmt, a, b);
	fputc('\n', stderr);
	exit(1);
}

/* a line about the cache on the stream ctil was started with: never in a kept result */
static void say(const char *what, const char *a, const char *b)
{
	char line[8192];
	int n = snprintf(line, sizeof line, what, a, b);
	if (n < 0)
		return;
	if ((size_t)n >= sizeof line)
		n = (int)sizeof line - 1;
	fflush(stderr);
	if (write(rc.on ? rc.err_fd : 2, line, (size_t)n) < 0)
		return; /* stderr is gone: nobody to tell */
}

static char *path_of(const char *dir, const char *name, const char *ext)
{
	char *p = malloc(strlen(dir) + strlen(name) + strlen(ext) + 2);
	if (!p)
		die("--cache %s: no memory for the name of %s", dir, name);
	sprintf(p, "%s/%s%s", dir, name, ext);
	return p;
}

static char *tmp_of(const char *dir, const char *name, const char *ext)
{
	char pid[64];
	snprintf(pid, sizeof pid, ".%ld%s.tmp", (long)getpid(), ext);
	return path_of(dir, name, pid);
}

static int write_all(int fd, const void *data, size_t n)
{
	const char *p = data;
	while (n) {
		ssize_t k = write(fd, p, n);
		if (k < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		p += k;
		n -= (size_t)k;
	}
	return 0;
}

static void hex_of(const void *p, size_t n, char hex[65])
{
	ctil_sha256 s;
	unsigned char d[32];
	ctil_sha_init(&s);
	ctil_sha_add(&s, p, n);
	ctil_sha_end(&s, d);
	ctil_sha_hex(d, hex);
}

static void add_bytes(ctil_sha256 *s, const void *p, size_t n)
{
	uint64_t len = n;
	ctil_sha_add(s, &len, sizeof len);
	ctil_sha_add(s, p, n);
}

/* a file ctil was started with, as the key has it: its name without the folders, then its bytes */
static void add_file(ctil_sha256 *s, const char *path, const void *bytes, size_t n)
{
	const char *name = strrchr(path, '/');
	name = name ? name + 1 : path;
	add_bytes(s, name, strlen(name));
	add_bytes(s, bytes, n);
}

/* whether the N bytes at P hold WHAT */
static int holds(const unsigned char *p, size_t n, const char *what, size_t m)
{
	const unsigned char *q = p, *end = p + n;
	if (!m || m > n)
		return 0;
	while ((q = memchr(q, what[0], (size_t)(end - q) - (m - 1)))) {
		if (!memcmp(q, what, m))
			return 1;
		if ((size_t)(end - ++q) < m)
			break;
	}
	return 0;
}

/* whether the N bytes at P name a folder of a file ctil was started with: what the run gave then follows
 * from where its files are */
static int names_a_folder(const unsigned char *p, size_t n)
{
	int i, j;
	for (i = 0; i < rc.nfiles; i++) {
		const char *path = rc.files[i], *cut = strrchr(path, '/');
		size_t m = cut ? (size_t)(cut - path) + 1 : 0;
		if (!m)
			continue;
		for (j = 0; j < i; j++) /* a folder looked for already */
			if (!strncmp(rc.files[j], path, m) && !strchr(rc.files[j] + m, '/'))
				break;
		if (j == i && holds(p, n, path, m))
			return 1;
	}
	return 0;
}

/* ---- what the Lisp read besides the files ctil was started with ---- */

typedef struct {
	char *kind, *state, *name; /* into the text they were read from */
} note;

/* the Vulkan device STOKE's chains would run on, by what it says of itself (stoke_vk.c) */
static void gpu_state(char state[65])
{
	char info[128], text[160];
	int ok;
	info[0] = 0;
	ok = ctil_stoke_vk_available(info, sizeof info);
	snprintf(text, sizeof text, "%d %s", ok, info);
	hex_of(text, strlen(text), state);
}

/* how NAME reads now, as runcache_note's callers say it */
static void state_now(const char *kind, const char *name, char state[65])
{
	if (!strcmp(kind, "env")) {
		const char *v = getenv(name);
		if (v)
			hex_of(v, strlen(v), state);
		else
			strcpy(state, "none");
	} else if (!strcmp(kind, "file")) {
		size_t n;
		unsigned char *p = ctil_read_whole(name, &n);
		if (p)
			hex_of(p, n, state);
		else
			strcpy(state, "none");
		free(p);
	} else if (!strcmp(kind, "gpu")) {
		gpu_state(state);
	} else if (!strcmp(kind, "paths")) {
		strcpy(state, rc.paths_hex);
	} else if (!strcmp(kind, "probe")) {
		FILE *f = fopen(name, "rb");
		strcpy(state, f ? "there" : "missing");
		if (f)
			fclose(f);
	} else
		strcpy(state, "?"); /* a kind this ctil does not know reads as no kept state */
}

/* TEXT's lines "kind TAB state TAB name" up to END (not included) as notes, in place; -1: a line that is none */
static long notes_of(char *text, char *end, note **out)
{
	long n = 0, cap = 0;
	note *v = NULL;
	char *p = text;
	while (p < end) {
		char *nl = memchr(p, '\n', (size_t)(end - p)), *t1, *t2;
		if (!nl)
			break;
		*nl = 0;
		t1 = strchr(p, '\t');
		t2 = t1 ? strchr(t1 + 1, '\t') : NULL;
		if (!t2) {
			free(v);
			return -1;
		}
		*t1 = *t2 = 0;
		if (n == cap) {
			note *w = realloc(v, (size_t)(cap = cap ? 2 * cap : 64) * sizeof *v);
			if (!w) {
				free(v);
				return -1;
			}
			v = w;
		}
		v[n].kind = p, v[n].state = t1 + 1, v[n].name = t2 + 1;
		n++;
		p = nl + 1;
	}
	*out = v;
	return n;
}

static int note_cmp(const void *a, const void *b)
{
	const note *x = a, *y = b;
	int c = strcmp(x->kind, y->kind);
	if (!c)
		c = strcmp(x->name, y->name);
	if (!c)
		c = strcmp(x->state, y->state);
	return c;
}

int runcache_notes(void) { return rc.on; }

void runcache_note(const char *kind, const char *name, const char *state)
{
	size_t n;
	char *line;
	if (!rc.on)
		return;
	if (strchr(name, '\n')) { /* a name that is no line: the run reads something the cache cannot ask again */
		kind = "unkept", state = "-", name = "it read a name with a newline in it";
	}
	n = strlen(kind) + strlen(state) + strlen(name) + 3;
	line = malloc(n + 1);
	if (!line || (snprintf(line, n + 1, "%s\t%s\t%s\n", kind, state, name), write_all(rc.notes_fd, line, n)) < 0)
		die("--cache %s: cannot write %s", rc.dir, rc.notes_path);
	free(line);
}

void runcache_static_load(void) { rc.static_next = 1; }

void runcache_note_load(const char *path, const void *bytes, size_t n, const char *hex)
{
	if (!rc.on)
		return;
	if (rc.static_next) {
		rc.static_next = 0;
		add_file(&rc.loaded, path, bytes, n);
	} else
		runcache_note("file", path, hex); /* a LOAD of the Lisp's own */
}

void runcache_wrote(const char *path) { runcache_note("wrote", path, "-"); }

/* the Lisp asked the Vulkan device something (what it is, or to run STOKE's chains): an input of the run */
void runcache_note_gpu(void)
{
	char state[65];
	if (!rc.on)
		return;
	gpu_state(state);
	runcache_note("gpu", "the Vulkan device of STOKE's chains", state);
}

/* ---- a kept result ---- */

static void touch(const char *path)
{
	int fd = open(path, O_RDONLY);
	if (fd >= 0) {
		futimens(fd, NULL); /* taken now: the last to go when the cache is over its limit */
		close(fd);
	}
}

/* the three parts of the result file P of N bytes (PATH, for the error): the emitted file (*no: -1 when
 * the run emitted none), stdout, stderr */
static void run_parts(const char *path, unsigned char *p, size_t n, long long *no, size_t *at, size_t *ns, size_t *ne)
{
	long long a = 0, b = 0, c = 0; /* die does not come back, which the compiler cannot know */
	int used = 0;
	unsigned char *nl = memchr(p, '\n', n < 128 ? n : 128);
	char head[129], num[128];
	if (nl) {
		memcpy(head, p, (size_t)(nl - p));
		head[nl - p] = 0;
	}
	if (!nl || sscanf(head, RUN_MAGIC " %lld %lld %lld%n", &a, &b, &c, &used) != 3 || head[used] || a < -1 || b < 0 ||
	    c < 0)
		die("the run cache's %s does not start as a result of this ctil's cache (\"" RUN_MAGIC
		    " N N N\"): remove it%s", path, "");
	*at = (size_t)(nl - p) + 1;
	if ((unsigned long long)(a < 0 ? 0 : a) + (unsigned long long)b + (unsigned long long)c != n - *at) {
		snprintf(num, sizeof num, "%llu bytes, where its first line promises %lld", (unsigned long long)n,
			 (a < 0 ? 0 : a) + b + c + (long long)*at);
		die("the run cache's %s is not whole (%s): remove it", path, num);
	}
	*no = a, *ns = (size_t)b, *ne = (size_t)c;
}

static void write_stream(FILE *f, const unsigned char *p, size_t n, const char *what, const char *path)
{
	if (fwrite(p, 1, n, f) != n || fflush(f) != 0)
		die("cannot write %s as the run cache's %s has it", what, path);
}

/* the kept result NAME, when the cache still has it, as this run's: 1, else 0 */
static int take_result(const char *dir, const char *name, const char *mode, const char *out, const char *inputs)
{
	char *path = path_of(dir, name, ".run");
	size_t n, at, ns, ne;
	long long no;
	unsigned char *p = ctil_read_whole(path, &n);
	if (!p) {
		free(path);
		return 0; /* removed since (the cache's limit, or by hand) */
	}
	run_parts(path, p, n, &no, &at, &ns, &ne);
	if ((no >= 0) != (out != NULL))
		die("the run cache's %s is not the result of a run of --%s: remove it", path, mode);
	if (out) {
		FILE *f = fopen(out, "wb");
		if (!f || fwrite(p + at, 1, (size_t)no, f) != (size_t)no || fclose(f) != 0)
			die("cannot write %s as the run cache's %s has it", out, path);
		at += (size_t)no;
	}
	write_stream(stdout, p + at, ns, "stdout", path);
	write_stream(stderr, p + at + ns, ne, "stderr", path);
	touch(path);
	touch(inputs);
	say("ctil: the run cache had this run: %s%s\n", path, "");
	free(p);
	free(path);
	return 1;
}

/* Over the limit, the cache loses the results and the inputs' lists touched longest ago, and what a run that
 * died left a day ago or more. Another run may remove the same files at once: one that is gone is gone. */
typedef struct {
	char *name;
	off_t size;
	time_t at;
	long ns;
} kept_file;

static int kept_cmp(const void *a, const void *b)
{
	const kept_file *x = a, *y = b;
	if (x->at != y->at)
		return x->at < y->at ? -1 : 1;
	if (x->ns != y->ns)
		return x->ns < y->ns ? -1 : 1;
	return strcmp(x->name, y->name);
}

static int ends_with(const char *s, const char *end)
{
	size_t n = strlen(s), m = strlen(end);
	return n >= m && !strcmp(s + n - m, end);
}

/* a name the cache gave: 64 hex digits, then .run, .inputs or a run's .<pid>...tmp */
static int cache_name(const char *s)
{
	int i;
	for (i = 0; i < 64; i++)
		if (!((s[i] >= '0' && s[i] <= '9') || (s[i] >= 'a' && s[i] <= 'f')))
			return 0;
	return !strcmp(s + 64, ".run") || !strcmp(s + 64, ".inputs") || (s[64] == '.' && ends_with(s, ".tmp"));
}

/* -> 1 when the result MINE went too (the limit is under its own size) */
static int sweep(const char *dir, long max_mib, const char *mine)
{
	DIR *d = opendir(dir);
	struct dirent *e;
	kept_file *v = NULL;
	long n = 0, cap = 0, i;
	unsigned long long total = 0, max = (unsigned long long)max_mib << 20;
	time_t now = time(NULL);
	int gone = 0;
	if (!d)
		die("--cache %s: cannot list the folder (%s)", dir, strerror(errno));
	while ((e = readdir(d))) {
		struct stat st;
		char *path;
		if (!cache_name(e->d_name))
			continue;
		path = path_of(dir, e->d_name, "");
		if (stat(path, &st) != 0 || !S_ISREG(st.st_mode)) {
			free(path);
			continue;
		}
		if (ends_with(path, ".tmp")) {
			if (now - st.st_mtime >= 24 * 60 * 60)
				unlink(path);
			free(path);
			continue;
		}
		if (n == cap) {
			kept_file *w = realloc(v, (size_t)(cap = cap ? 2 * cap : 256) * sizeof *v);
			if (!w)
				die("--cache %s: no memory to list the folder%s", dir, "");
			v = w;
		}
		v[n].name = path, v[n].size = st.st_size, v[n].at = st.st_mtime;
#ifdef __APPLE__
		v[n].ns = st.st_mtimespec.tv_nsec;
#else
		v[n].ns = st.st_mtim.tv_nsec;
#endif
		total += (unsigned long long)st.st_size;
		n++;
	}
	closedir(d);
	qsort(v, (size_t)n, sizeof *v, kept_cmp);
	for (i = 0; i < n; i++) {
		if (total > max) {
			unlink(v[i].name);
			total -= (unsigned long long)v[i].size;
			if (!strcmp(v[i].name, mine))
				gone = 1;
		}
		free(v[i].name);
	}
	free(v);
	return gone;
}

/* ---- a run that goes on: its streams copied, its end ---- */

/* the copy: what comes down each pipe goes to the stream ctil was started with and to a file */
static void tee_run(int in_out, int in_err, int file_out, int file_err)
{
	struct pollfd fds[2];
	int to[2], file[2], open_n = 2, bad = 0, k;
	char buf[65536];
	signal(SIGPIPE, SIG_IGN); /* a reader that left takes no more; the file still does */
	fds[0].fd = in_out, fds[1].fd = in_err;
	to[0] = 1, to[1] = 2;
	file[0] = file_out, file[1] = file_err;
	fds[0].events = fds[1].events = POLLIN;
	while (open_n) {
		if (poll(fds, 2, -1) < 0) {
			if (errno == EINTR)
				continue;
			_exit(3);
		}
		for (k = 0; k < 2; k++) {
			ssize_t got;
			if (fds[k].fd < 0 || !(fds[k].revents & (POLLIN | POLLHUP | POLLERR)))
				continue;
			got = read(fds[k].fd, buf, sizeof buf);
			if (got < 0 && errno == EINTR)
				continue;
			if (got <= 0) {
				close(fds[k].fd);
				fds[k].fd = -1; /* poll skips it */
				open_n--;
				continue;
			}
			if (to[k] >= 0 && write_all(to[k], buf, (size_t)got) < 0)
				to[k] = -1;
			if (write_all(file[k], buf, (size_t)got) < 0)
				bad = 1;
		}
	}
	if (close(file_out) != 0 || close(file_err) != 0)
		bad = 1;
	_exit(bad ? 4 : 0);
}

/* the streams back as ctil was started with them, and the copy at its end: 0 when it copied all */
static int streams_back(void)
{
	int st = 0;
	if (rc.tee <= 0)
		return 0;
	fflush(stdout);
	fflush(stderr);
	dup2(rc.out_fd, 1);
	dup2(rc.err_fd, 2);
	while (waitpid(rc.tee, &st, 0) < 0)
		if (errno != EINTR) {
			st = -1;
			break;
		}
	rc.tee = 0;
	return WIFEXITED(st) && WEXITSTATUS(st) == 0 ? 0 : -1;
}

static void drop_tmp(void)
{
	unlink(rc.notes_path);
	unlink(rc.stdout_path);
	unlink(rc.stderr_path);
}

/* any way out of a run that was not kept (an error, exit): the streams whole, nothing left behind */
static void at_exit(void)
{
	if (!rc.on || getpid() != rc.owner)
		return;
	streams_back();
	drop_tmp();
	rc.on = 0;
}

static int open_tmp(const char *path, int flags)
{
	int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | flags, 0666);
	if (fd < 0)
		die("--cache %s: cannot write %s", rc.dir, path);
	return fd;
}

static const char *const own_env[] = {"CTIL_GC_STATS", "CTIL_GC_STRESS"};

int runcache_take(const char *dir, long max_mib, const char *mode, const char *out, const char *resolutes,
		  const char *prefix, int nfiles, char **files)
{
	ctil_sha256 s, paths;
	unsigned char self[32];
	char *inputs, *text, *p, *end;
	size_t n;
	int i, pout[2], perr[2], fout, ferr;
	DIR *d = opendir(dir);
	if (!d)
		die("--cache %s: cannot list the folder (%s)", dir, strerror(errno));
	closedir(d);
	if (!ctil_self_digest(self))
		die("--cache %s: ctil cannot read its own binary (/proc/self/exe, nor %s): no key for this run", dir,
		    ctil_argv0 ? ctil_argv0 : "a path it was started by");
	ctil_sha_init(&s);
	add_bytes(&s, RUN_MAGIC, sizeof RUN_MAGIC);
	add_bytes(&s, self, sizeof self);
	add_bytes(&s, mode, strlen(mode));
	add_bytes(&s, resolutes, strlen(resolutes));
	add_bytes(&s, prefix, strlen(prefix));
	/* the environment values ctil's own C reads and a run's output may show (obj.c: each collection printed,
	 * collections forced); CTIL_WORKERS is none, the output is the same with any count */
	for (i = 0; i < (int)(sizeof own_env / sizeof *own_env); i++) {
		const char *v = getenv(own_env[i]);
		add_bytes(&s, v ? "set" : "not set", v ? 3 : 7);
		add_bytes(&s, v ? v : "", v ? strlen(v) : 0);
	}
	rc.loaded = s;
	ctil_sha_init(&paths);
	rc.files = malloc((size_t)nfiles * sizeof *rc.files);
	if (!rc.files)
		die("--cache %s: no memory for the list of the files ctil was started with%s", dir, "");
	for (i = 0; i < nfiles; i++) {
		unsigned char *bytes = ctil_read_whole(files[i], &n);
		if (!bytes)
			return 0; /* the load says what it cannot read: a run that fails, not kept */
		add_file(&s, files[i], bytes, n);
		add_bytes(&paths, files[i], strlen(files[i]));
		rc.files[i] = files[i];
		free(bytes);
	}
	rc.nfiles = nfiles;
	ctil_sha_end(&s, rc.key);
	ctil_sha_hex(rc.key, rc.key_hex);
	ctil_sha_end(&paths, self);
	ctil_sha_hex(self, rc.paths_hex);
	rc.dir = dir, rc.out = out, rc.max_mib = max_mib;

	/* a kept run of this key whose every other input reads now as it read then */
	inputs = path_of(dir, rc.key_hex, ".inputs");
	text = (char *)ctil_read_whole(inputs, &n);
	if (text) {
		const size_t magic = strlen(INPUTS_MAGIC);
		if (n < magic || memcmp(text, INPUTS_MAGIC, magic))
			die("the run cache's %s does not start as a list of this ctil's cache (\"ctil runs 1\"): remove it%s",
			    inputs, "");
		for (p = text + magic, end = text + n; p < end;) {
			char *stop, name[65], state[65];
			note *v = NULL;
			long k, count = 0;
			int same = 1;
			if (end - p < 4 + 64 + 1 || memcmp(p, "run ", 4) || p[4 + 64] != '\n')
				die("the run cache's %s holds a line that is none of a list's (\"run\" and a result's name): "
				    "remove it%s", inputs, "");
			memcpy(name, p + 4, 64);
			name[64] = 0;
			p += 4 + 64 + 1;
			for (stop = p; stop < end && (stop + 4 > end || memcmp(stop, "end\n", 4));) {
				char *nl = memchr(stop, '\n', (size_t)(end - stop));
				stop = nl ? nl + 1 : end;
			}
			if (stop >= end || (count = notes_of(p, stop, &v)) < 0)
				die("the run cache's %s holds a run's inputs that do not end, or a line that is none of "
				    "\"kind TAB state TAB name\": remove it%s", inputs, "");
			for (k = 0; k < count && same; k++) {
				state_now(v[k].kind, v[k].name, state);
				same = !strcmp(state, v[k].state);
			}
			free(v);
			if (same && take_result(dir, name, mode, out, inputs))
				return 1;
			p = stop + 4;
		}
		free(text);
	}
	free(inputs);

	/* none: this run goes on, noted and copied */
	rc.notes_path = tmp_of(dir, rc.key_hex, ".notes");
	rc.stdout_path = tmp_of(dir, rc.key_hex, ".stdout");
	rc.stderr_path = tmp_of(dir, rc.key_hex, ".stderr");
	rc.notes_fd = open_tmp(rc.notes_path, O_APPEND);
	fout = open_tmp(rc.stdout_path, 0);
	ferr = open_tmp(rc.stderr_path, 0);
	fflush(stdout);
	fflush(stderr);
	rc.out_fd = dup(1);
	rc.err_fd = dup(2);
	if (rc.out_fd < 0 || rc.err_fd < 0 || pipe(pout) != 0 || pipe(perr) != 0)
		die("--cache %s: no pipes for the copy of the streams (%s)", dir, strerror(errno));
	rc.tee = fork();
	if (rc.tee < 0)
		die("--cache %s: no process for the copy of the streams (%s)", dir, strerror(errno));
	if (rc.tee == 0) {
		close(pout[1]);
		close(perr[1]);
		close(rc.notes_fd);
		close(rc.out_fd);
		close(rc.err_fd);
		tee_run(pout[0], perr[0], fout, ferr);
	}
	close(pout[0]);
	close(perr[0]);
	close(fout);
	close(ferr);
	dup2(pout[1], 1);
	dup2(perr[1], 2);
	close(pout[1]);
	close(perr[1]);
	rc.owner = getpid();
	rc.on = 1;
	atexit(at_exit);
	return 0;
}

static void unkept(const char *why, const char *a)
{
	say("ctil: this run is not kept in the run cache: ", "", "");
	say(why, a, "");
	say("\n", "", "");
	drop_tmp();
	rc.on = 0;
}

void runcache_keep(void)
{
	unsigned char now[32], *emitted = NULL, *sout = NULL, *serr = NULL, *old;
	char *text, *result, *tmp, *inputs, name[65], head[160];
	size_t ntext, no = 0, ns, ne, nold;
	ctil_sha256 s;
	note *v = NULL;
	long count, k;
	int fd, copied;
	if (!rc.on || getpid() != rc.owner)
		return;
	copied = streams_back();
	close(rc.notes_fd);
	if (copied != 0) {
		unkept("the copy of its streams did not end well (%s)", rc.stdout_path);
		return;
	}
	ctil_sha_end(&rc.loaded, now);
	if (memcmp(now, rc.key, 32)) {
		unkept("a file ctil was started with changed while it ran, or was loaded another number of times%s", "");
		return;
	}
	if (rc.out && !(emitted = ctil_read_whole(rc.out, &no)))
		die("--cache %s: cannot read %s back to keep it", rc.dir, rc.out);
	sout = ctil_read_whole(rc.stdout_path, &ns);
	serr = ctil_read_whole(rc.stderr_path, &ne);
	if (!sout || !serr)
		die("--cache %s: cannot read the copy of the streams (%s)", rc.dir, rc.stdout_path);
	text = (char *)ctil_read_whole(rc.notes_path, &ntext);
	if (!text)
		die("--cache %s: cannot read %s", rc.dir, rc.notes_path);
	if ((emitted && names_a_folder(emitted, no)) || names_a_folder(sout, ns) || names_a_folder(serr, ne)) {
		/* one more input: where the files are */
		static const char line[] = "paths\t%s\tthe paths of the files ctil was started with\n";
		char *more = realloc(text, ntext + sizeof line + 64);
		if (!more)
			die("--cache %s: no memory for the notes of %s", rc.dir, rc.notes_path);
		text = more;
		ntext += (size_t)sprintf(text + ntext, line, rc.paths_hex);
	}
	count = notes_of(text, text + ntext, &v);
	if (count < 0)
		die("--cache %s: %s holds a line that is no note", rc.dir, rc.notes_path);
	qsort(v, (size_t)count, sizeof *v, note_cmp);
	ctil_sha_init(&s);
	add_bytes(&s, rc.key, sizeof rc.key);
	for (k = 0; k < count; k++) {
		if (!strcmp(v[k].kind, "wrote")) {
			unkept("its Lisp opened %s for writing, which a run taken from the cache would not write", v[k].name);
			return;
		}
		if (!strcmp(v[k].kind, "unkept")) {
			unkept("%s", v[k].name);
			return;
		}
		if (k && !strcmp(v[k].kind, v[k - 1].kind) && !strcmp(v[k].name, v[k - 1].name)) {
			if (strcmp(v[k].state, v[k - 1].state)) {
				unkept("%s read two ways in the one run", v[k].name);
				return;
			}
			continue; /* read again, the same */
		}
		add_bytes(&s, v[k].kind, strlen(v[k].kind));
		add_bytes(&s, v[k].state, strlen(v[k].state));
		add_bytes(&s, v[k].name, strlen(v[k].name));
	}
	ctil_sha_end(&s, now);
	ctil_sha_hex(now, name);

	result = path_of(rc.dir, name, ".run");
	old = ctil_read_whole(result, &nold);
	if (old) {
		/* another run with the same inputs got here first: the same bytes, or one of the two is wrong */
		size_t at, os, oe;
		long long oo;
		run_parts(result, old, nold, &oo, &at, &os, &oe);
		if ((oo >= 0) != (rc.out != NULL) || (oo >= 0 && ((size_t)oo != no || memcmp(old + at, emitted, no))) ||
		    os != ns || memcmp(old + at + (oo < 0 ? 0 : (size_t)oo), sout, ns)) {
			char *mine = path_of(rc.dir, name, ".differs");
			FILE *f = fopen(mine, "wb");
			if (f) {
				if (emitted)
					fwrite(emitted, 1, no, f);
				fwrite(sout, 1, ns, f);
				fclose(f);
			}
			drop_tmp();
			rc.on = 0;
			die("two runs with the same inputs gave different results: the run cache's %s has one, %s holds "
			    "this run's (the emitted file, then stdout); ctil's result must follow from its inputs alone",
			    result, mine);
		}
		free(old);
	} else {
		tmp = tmp_of(rc.dir, name, ".run");
		fd = open_tmp(tmp, 0);
		snprintf(head, sizeof head, RUN_MAGIC " %lld %llu %llu\n", rc.out ? (long long)no : -1LL,
			 (unsigned long long)ns, (unsigned long long)ne);
		if (write_all(fd, head, strlen(head)) < 0 || (emitted && write_all(fd, emitted, no) < 0) ||
		    write_all(fd, sout, ns) < 0 || write_all(fd, serr, ne) < 0 || close(fd) != 0 || rename(tmp, result) != 0) {
			unlink(tmp);
			die("--cache %s: cannot write %s", rc.dir, result);
		}
		free(tmp);
	}
	free(emitted);
	free(sout);
	free(serr);

	/* the key's list: the runs it had, without this result's older line, then this run */
	inputs = path_of(rc.dir, rc.key_hex, ".inputs");
	tmp = tmp_of(rc.dir, rc.key_hex, ".inputs");
	{
		size_t nin;
		char *had = (char *)ctil_read_whole(inputs, &nin), *p, *end;
		FILE *f = fopen(tmp, "wb");
		const size_t magic = strlen(INPUTS_MAGIC);
		if (!f)
			die("--cache %s: cannot write %s", rc.dir, tmp);
		fputs(INPUTS_MAGIC, f);
		if (had && nin >= magic && !memcmp(had, INPUTS_MAGIC, magic))
			for (p = had + magic, end = had + nin; p < end;) {
				char *stop = p;
				while (stop < end && (stop + 4 > end || memcmp(stop, "end\n", 4) || (stop > p && stop[-1] != '\n'))) {
					char *nl = memchr(stop, '\n', (size_t)(end - stop));
					stop = nl ? nl + 1 : end;
				}
				if (stop >= end)
					break; /* a list cut short keeps the runs that are whole */
				stop += 4;
				if (!((size_t)(stop - p) > 4 + 64 && !memcmp(p, "run ", 4) && !memcmp(p + 4, name, 64)))
					fwrite(p, 1, (size_t)(stop - p), f);
				p = stop;
			}
		free(had);
		fprintf(f, "run %s\n", name);
		for (k = 0; k < count; k++)
			if (!k || strcmp(v[k].kind, v[k - 1].kind) || strcmp(v[k].name, v[k - 1].name))
				fprintf(f, "%s\t%s\t%s\n", v[k].kind, v[k].state, v[k].name);
		fputs("end\n", f);
		if (ferror(f) || fclose(f) != 0 || rename(tmp, inputs) != 0) {
			unlink(tmp);
			die("--cache %s: cannot write %s", rc.dir, inputs);
		}
	}
	free(tmp);
	free(v);
	free(text);
	drop_tmp();
	if (rc.max_mib > 0 && sweep(rc.dir, rc.max_mib, result)) {
		char lim[64];
		snprintf(lim, sizeof lim, "%ld", rc.max_mib);
		say("ctil: this run is not kept in the run cache: %s alone is over --cache-max %s MiB\n", result, lim);
	} else
		say("ctil: this run is kept in the run cache: %s\n", result, "");
	rc.on = 0;
	free(result);
	free(inputs);
}

#endif
