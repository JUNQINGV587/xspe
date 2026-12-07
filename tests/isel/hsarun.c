/* SPDX-License-Identifier: GPL-3.0-or-later */
/* hsarun: run code objects for AMD GPUs through ROCm's HSA runtime (ROCr), the ROCm host's runner.
 *
 *   hsarun RUNTIME --isa          the first GPU agent's processor ("gfx1031"), which a code object is written for
 *   hsarun RUNTIME --smoke CO     CO's kernel on 128 invocations against the formula below
 *   hsarun RUNTIME DIR [EXT]      the differential cases of DIR/cases (gpurun.c's format and files), each
 *                                 DIR/NAME.co instead of NAME.spv; with EXT, each result buffer is written
 *                                 to DIR/NAME.EXT, to compare with another host's
 *
 * RUNTIME is libhsa-runtime64.so.1's path, opened with dlopen, so the runner builds against the runtime's
 * headers alone and says why it cannot run. Every kernel is "xspe_main" (its descriptor "xspe_main.kd"), one
 * dimension, 64 invocations a workgroup, and takes three pointers as its arguments: the storage buffer of
 * 256 words an invocation (inputs in words 0-127, results in words 128-255) and the two banks (NAME.u0,
 * NAME.u1). All three are in the agent's kernel-argument region: system memory the GPU reads and writes.
 *
 * --smoke checks, for invocation g with input word x = in[256 g] and the banks' words u0[0] and u1[1]:
 * word 128 = 3 x + u0[0] + g and word 129 = u1[1] ^ g (tests/isa/rdna/hsasmoke.lisp).
 *
 * A case compares words 128-255 of each invocation with NAME.want bit for bit (the cases' ABS is -1 and
 * COMPARE-MASK FFFFFFFF, as SM53's: tests/isel/sm53gpu.lisp); another ABS or mask is refused with its value.
 * Prints one line a case. Exit status: 0 when everything agrees or the runner prints "SKIP: why" (no runtime,
 * no /dev/kfd, no GPU agent), 1 on a difference, 2 when a case cannot run. */
#define _POSIX_C_SOURCE 200809L /* clock_gettime */
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <hsa/hsa.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define WORDS 256           /* words an invocation has in the storage buffer */
#define GROUP 64            /* invocations a workgroup */
#define WAIT_SECONDS 10     /* a dispatch that has not finished by then is a hang */

/* the runtime's entries this runner calls, looked up by name */
static struct {
	hsa_status_t (*init)(void);
	hsa_status_t (*shut_down)(void);
	hsa_status_t (*system_get_info)(hsa_system_info_t, void *);
	hsa_status_t (*status_string)(hsa_status_t, const char **);
	hsa_status_t (*iterate_agents)(hsa_status_t (*)(hsa_agent_t, void *), void *);
	hsa_status_t (*agent_get_info)(hsa_agent_t, hsa_agent_info_t, void *);
	hsa_status_t (*agent_iterate_regions)(hsa_agent_t, hsa_status_t (*)(hsa_region_t, void *), void *);
	hsa_status_t (*region_get_info)(hsa_region_t, hsa_region_info_t, void *);
	hsa_status_t (*memory_allocate)(hsa_region_t, size_t, void **);
	hsa_status_t (*memory_free)(void *);
	hsa_status_t (*queue_create)(hsa_agent_t, uint32_t, hsa_queue_type32_t,
				     void (*)(hsa_status_t, hsa_queue_t *, void *), void *, uint32_t, uint32_t,
				     hsa_queue_t **);
	hsa_status_t (*queue_destroy)(hsa_queue_t *);
	uint64_t (*queue_add_write_index_relaxed)(const hsa_queue_t *, uint64_t);
	hsa_status_t (*signal_create)(hsa_signal_value_t, uint32_t, const hsa_agent_t *, hsa_signal_t *);
	hsa_status_t (*signal_destroy)(hsa_signal_t);
	void (*signal_store_relaxed)(hsa_signal_t, hsa_signal_value_t);
	void (*signal_store_screlease)(hsa_signal_t, hsa_signal_value_t);
	hsa_signal_value_t (*signal_wait_scacquire)(hsa_signal_t, hsa_signal_condition_t, hsa_signal_value_t,
						    uint64_t, hsa_wait_state_t);
	hsa_status_t (*code_object_reader_create_from_memory)(const void *, size_t, hsa_code_object_reader_t *);
	hsa_status_t (*code_object_reader_destroy)(hsa_code_object_reader_t);
	hsa_status_t (*executable_create_alt)(hsa_profile_t, hsa_default_float_rounding_mode_t, const char *,
					      hsa_executable_t *);
	hsa_status_t (*executable_load_agent_code_object)(hsa_executable_t, hsa_agent_t, hsa_code_object_reader_t,
							  const char *, hsa_loaded_code_object_t *);
	hsa_status_t (*executable_freeze)(hsa_executable_t, const char *);
	hsa_status_t (*executable_get_symbol_by_name)(hsa_executable_t, const char *, const hsa_agent_t *,
						      hsa_executable_symbol_t *);
	hsa_status_t (*executable_symbol_get_info)(hsa_executable_symbol_t, hsa_executable_symbol_info_t, void *);
	hsa_status_t (*executable_destroy)(hsa_executable_t);
} hsa;

static hsa_agent_t gpu;
static int have_gpu;
static hsa_region_t kernarg_region;
static int have_kernarg;
static hsa_queue_t *queue;

static const char *say(hsa_status_t s)
{
	const char *t = NULL;
	if (hsa.status_string && hsa.status_string(s, &t) == HSA_STATUS_SUCCESS && t)
		return t;
	return "an unknown status";
}

/* a call that must succeed: on a failure, the call and the runtime's words, and exit 2 */
#define CHECK(call)                                                                       \
	do {                                                                              \
		hsa_status_t s_ = (call);                                                 \
		if (s_ != HSA_STATUS_SUCCESS && s_ != HSA_STATUS_INFO_BREAK) {           \
			fprintf(stderr, "hsarun: %s: status 0x%x: %s\n", #call, (unsigned)s_, say(s_)); \
			exit(2);                                                          \
		}                                                                         \
	} while (0)

static int load_runtime(const char *path)
{
	void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
	if (!h) {
		printf("SKIP: no ROCm runtime: dlopen(%s): %s\n", path, dlerror());
		return 0;
	}
#define SYM(field, name)                                                                         \
	do {                                                                                     \
		*(void **)(&hsa.field) = dlsym(h, name);                                         \
		if (!hsa.field) {                                                                \
			printf("SKIP: the ROCm runtime %s has no %s\n", path, name);             \
			return 0;                                                                \
		}                                                                                \
	} while (0)
	SYM(init, "hsa_init");
	SYM(shut_down, "hsa_shut_down");
	SYM(system_get_info, "hsa_system_get_info");
	SYM(status_string, "hsa_status_string");
	SYM(iterate_agents, "hsa_iterate_agents");
	SYM(agent_get_info, "hsa_agent_get_info");
	SYM(agent_iterate_regions, "hsa_agent_iterate_regions");
	SYM(region_get_info, "hsa_region_get_info");
	SYM(memory_allocate, "hsa_memory_allocate");
	SYM(memory_free, "hsa_memory_free");
	SYM(queue_create, "hsa_queue_create");
	SYM(queue_destroy, "hsa_queue_destroy");
	SYM(queue_add_write_index_relaxed, "hsa_queue_add_write_index_relaxed");
	SYM(signal_create, "hsa_signal_create");
	SYM(signal_destroy, "hsa_signal_destroy");
	SYM(signal_store_relaxed, "hsa_signal_store_relaxed");
	SYM(signal_store_screlease, "hsa_signal_store_screlease");
	SYM(signal_wait_scacquire, "hsa_signal_wait_scacquire");
	SYM(code_object_reader_create_from_memory, "hsa_code_object_reader_create_from_memory");
	SYM(code_object_reader_destroy, "hsa_code_object_reader_destroy");
	SYM(executable_create_alt, "hsa_executable_create_alt");
	SYM(executable_load_agent_code_object, "hsa_executable_load_agent_code_object");
	SYM(executable_freeze, "hsa_executable_freeze");
	SYM(executable_get_symbol_by_name, "hsa_executable_get_symbol_by_name");
	SYM(executable_symbol_get_info, "hsa_executable_symbol_get_info");
	SYM(executable_destroy, "hsa_executable_destroy");
#undef SYM
	return 1;
}

static hsa_status_t find_gpu(hsa_agent_t agent, void *data)
{
	hsa_device_type_t type;
	(void)data;
	CHECK(hsa.agent_get_info(agent, HSA_AGENT_INFO_DEVICE, &type));
	if (type != HSA_DEVICE_TYPE_GPU)
		return HSA_STATUS_SUCCESS;
	gpu = agent;
	have_gpu = 1;
	return HSA_STATUS_INFO_BREAK;
}

static hsa_status_t find_kernarg(hsa_region_t region, void *data)
{
	hsa_region_segment_t segment;
	uint32_t flags;
	(void)data;
	CHECK(hsa.region_get_info(region, HSA_REGION_INFO_SEGMENT, &segment));
	if (segment != HSA_REGION_SEGMENT_GLOBAL)
		return HSA_STATUS_SUCCESS;
	CHECK(hsa.region_get_info(region, HSA_REGION_INFO_GLOBAL_FLAGS, &flags));
	if (!(flags & HSA_REGION_GLOBAL_FLAG_KERNARG))
		return HSA_STATUS_SUCCESS;
	kernarg_region = region;
	have_kernarg = 1;
	return HSA_STATUS_INFO_BREAK;
}

static void queue_error(hsa_status_t s, hsa_queue_t *q, void *data)
{
	(void)q;
	(void)data;
	fprintf(stderr, "hsarun: the queue stopped: status 0x%x: %s\n", (unsigned)s, say(s));
	_exit(2);
}

/* the runtime up, a GPU agent, its kernel-argument region and a queue; 0 after printing SKIP */
static int start(const char *runtime)
{
	hsa_status_t s;
	if (!load_runtime(runtime))
		return 0;
	if (access("/dev/kfd", R_OK | W_OK) != 0) {
		printf("SKIP: /dev/kfd: %s\n", strerror(errno));
		return 0;
	}
	s = hsa.init();
	if (s != HSA_STATUS_SUCCESS) {
		printf("SKIP: hsa_init: status 0x%x: %s\n", (unsigned)s, say(s));
		return 0;
	}
	CHECK(hsa.iterate_agents(find_gpu, NULL));
	if (!have_gpu) {
		printf("SKIP: the HSA runtime has no GPU agent\n");
		return 0;
	}
	CHECK(hsa.agent_iterate_regions(gpu, find_kernarg, NULL));
	if (!have_kernarg) {
		fprintf(stderr, "hsarun: the GPU agent has no kernel-argument region\n");
		exit(2);
	}
	CHECK(hsa.queue_create(gpu, 64, HSA_QUEUE_TYPE_SINGLE, queue_error, NULL, UINT32_MAX, UINT32_MAX, &queue));
	return 1;
}

static void *read_file(const char *path, size_t *n, int must)
{
	FILE *f = fopen(path, "rb");
	void *p;
	long len;
	if (!f) {
		if (!must) {
			*n = 0;
			return NULL;
		}
		fprintf(stderr, "hsarun: cannot open %s: %s\n", path, strerror(errno));
		exit(2);
	}
	fseek(f, 0, SEEK_END);
	len = ftell(f);
	fseek(f, 0, SEEK_SET);
	p = malloc((size_t)len + 1);
	if (!p || fread(p, 1, (size_t)len, f) != (size_t)len) {
		fprintf(stderr, "hsarun: cannot read %s\n", path);
		exit(2);
	}
	fclose(f);
	*n = (size_t)len;
	return p;
}

static void *gpu_alloc(size_t bytes)
{
	void *p = NULL;
	CHECK(hsa.memory_allocate(kernarg_region, bytes, &p));
	memset(p, 0, bytes);
	return p;
}

/* CO's kernel xspe_main over INVOCATIONS invocations on the three buffers; 0 when it ran */
static int dispatch(const char *co_path, uint32_t invocations, void *io, void *u0, void *u1)
{
	size_t co_size;
	void *co = read_file(co_path, &co_size, 1);
	hsa_code_object_reader_t reader;
	hsa_executable_t exe;
	hsa_executable_symbol_t sym;
	uint64_t kernel_object, index, ticks = 0;
	uint32_t kernarg_size, group_size, private_size;
	hsa_signal_t done;
	hsa_kernel_dispatch_packet_t *p;
	uint64_t *args;
	uint16_t header, setup;
	hsa_status_t s;
	struct timespec t0, t1;

	CHECK(hsa.code_object_reader_create_from_memory(co, co_size, &reader));
	CHECK(hsa.executable_create_alt(HSA_PROFILE_FULL, HSA_DEFAULT_FLOAT_ROUNDING_MODE_DEFAULT, NULL, &exe));
	s = hsa.executable_load_agent_code_object(exe, gpu, reader, NULL, NULL);
	if (s != HSA_STATUS_SUCCESS) {
		char name[64] = {0};
		hsa.agent_get_info(gpu, HSA_AGENT_INFO_NAME, name);
		fprintf(stderr, "hsarun: %s does not load on the agent %s: status 0x%x: %s\n", co_path, name,
			(unsigned)s, say(s));
		return 0;
	}
	CHECK(hsa.executable_freeze(exe, NULL));
	s = hsa.executable_get_symbol_by_name(exe, "xspe_main.kd", &gpu, &sym);
	if (s != HSA_STATUS_SUCCESS) {
		fprintf(stderr, "hsarun: %s has no kernel xspe_main: status 0x%x: %s\n", co_path, (unsigned)s,
			say(s));
		return 0;
	}
	CHECK(hsa.executable_symbol_get_info(sym, HSA_EXECUTABLE_SYMBOL_INFO_KERNEL_OBJECT, &kernel_object));
	CHECK(hsa.executable_symbol_get_info(sym, HSA_EXECUTABLE_SYMBOL_INFO_KERNEL_KERNARG_SEGMENT_SIZE,
					     &kernarg_size));
	CHECK(hsa.executable_symbol_get_info(sym, HSA_EXECUTABLE_SYMBOL_INFO_KERNEL_GROUP_SEGMENT_SIZE, &group_size));
	CHECK(hsa.executable_symbol_get_info(sym, HSA_EXECUTABLE_SYMBOL_INFO_KERNEL_PRIVATE_SEGMENT_SIZE,
					     &private_size));
	if (kernarg_size < 3 * sizeof(uint64_t)) {
		fprintf(stderr, "hsarun: %s: xspe_main takes %u bytes of arguments, not the 24 of its three pointers\n",
			co_path, kernarg_size);
		return 0;
	}
	args = gpu_alloc(kernarg_size);
	args[0] = (uint64_t)(uintptr_t)io;
	args[1] = (uint64_t)(uintptr_t)u0;
	args[2] = (uint64_t)(uintptr_t)u1;

	CHECK(hsa.signal_create(1, 0, NULL, &done));
	index = hsa.queue_add_write_index_relaxed(queue, 1);
	p = (hsa_kernel_dispatch_packet_t *)queue->base_address + (index & (queue->size - 1));
	memset((char *)p + 4, 0, sizeof *p - 4);
	setup = 1 << HSA_KERNEL_DISPATCH_PACKET_SETUP_DIMENSIONS;
	p->workgroup_size_x = GROUP;
	p->workgroup_size_y = 1;
	p->workgroup_size_z = 1;
	p->grid_size_x = invocations;
	p->grid_size_y = 1;
	p->grid_size_z = 1;
	p->private_segment_size = private_size;
	p->group_segment_size = group_size;
	p->kernel_object = kernel_object;
	p->kernarg_address = args;
	p->completion_signal = done;
	header = (uint16_t)((HSA_PACKET_TYPE_KERNEL_DISPATCH << HSA_PACKET_HEADER_TYPE) |
			    (HSA_FENCE_SCOPE_SYSTEM << HSA_PACKET_HEADER_SCACQUIRE_FENCE_SCOPE) |
			    (HSA_FENCE_SCOPE_SYSTEM << HSA_PACKET_HEADER_SCRELEASE_FENCE_SCOPE));
	/* the packet's first word last, so the packet processor never sees a half-written packet */
	atomic_store_explicit((_Atomic uint32_t *)(void *)p, (uint32_t)header | ((uint32_t)setup << 16),
			      memory_order_release);
	hsa.signal_store_screlease(queue->doorbell_signal, (hsa_signal_value_t)index);

	/* each wait at most a tenth of a second (the runtime's timestamp ticks), so a hang meets WAIT_SECONDS */
	CHECK(hsa.system_get_info(HSA_SYSTEM_INFO_TIMESTAMP_FREQUENCY, &ticks));
	clock_gettime(CLOCK_MONOTONIC, &t0);
	while (hsa.signal_wait_scacquire(done, HSA_SIGNAL_CONDITION_LT, 1, ticks / 10, HSA_WAIT_STATE_BLOCKED) >= 1) {
		clock_gettime(CLOCK_MONOTONIC, &t1);
		if (t1.tv_sec - t0.tv_sec > WAIT_SECONDS) {
			fprintf(stderr, "hsarun: %s: the dispatch of %u invocations has not finished in %d s\n", co_path,
				invocations, WAIT_SECONDS);
			exit(2);
		}
	}
	CHECK(hsa.signal_destroy(done));
	CHECK(hsa.memory_free(args));
	CHECK(hsa.executable_destroy(exe));
	CHECK(hsa.code_object_reader_destroy(reader));
	free(co);
	return 1;
}

static int smoke(const char *co_path)
{
	const uint32_t n = 2 * GROUP;
	uint32_t *io = gpu_alloc((size_t)n * WORDS * 4), *u0 = gpu_alloc(4096 * 4), *u1 = gpu_alloc(4096 * 4);
	uint32_t g, seed = 20261207, bad = 0;
	for (g = 0; g < n * WORDS; g++) {
		seed = seed * 1103515245u + 12345u;
		io[g] = g % WORDS < 128 ? seed : 0;
	}
	u0[0] = 0x9E3779B9u;
	u1[1] = 0x7F4A7C15u;
	if (!dispatch(co_path, n, io, u0, u1))
		return 2;
	for (g = 0; g < n; g++) {
		uint32_t x = io[g * WORDS], want0 = 3u * x + u0[0] + g, want1 = u1[1] ^ g;
		if (io[g * WORDS + 128] != want0 || io[g * WORDS + 129] != want1) {
			if (bad++ < 8)
				printf("smoke: invocation %u: words 128, 129 are %08x %08x, not %08x %08x\n", g,
				       io[g * WORDS + 128], io[g * WORDS + 129], want0, want1);
		}
	}
	if (bad) {
		printf("smoke: %u of %u invocations differ\n", bad, n);
		return 1;
	}
	printf("smoke: %u invocations agree\n", n);
	return 0;
}

static void write_file(const char *path, const void *p, size_t n)
{
	FILE *f = fopen(path, "wb");
	if (!f || fwrite(p, 1, n, f) != n || fclose(f) != 0) {
		fprintf(stderr, "hsarun: cannot write %s: %s\n", path, strerror(errno));
		exit(2);
	}
}

/* one case: 0 when it agrees, 1 when it differs, 2 when it cannot run */
static int run_case(const char *dir, const char *name, uint32_t invocations, uint32_t mask, double abs_tol,
		    const char *ext)
{
	char path[1024];
	size_t n_in, n_want, n_u0, n_u1;
	uint32_t *in, *want, *u0f, *u1f, *io, *u0, *u1;
	uint32_t g, w, bad = 0;
	if (abs_tol != -1 || mask != 0xFFFFFFFFu) {
		printf("%s: ABS %g and COMPARE-MASK %08x: hsarun compares every result word bit for bit only (ABS -1, "
		       "COMPARE-MASK FFFFFFFF)\n", name, abs_tol, mask);
		return 2;
	}
	snprintf(path, sizeof path, "%s/%s.in", dir, name);
	in = read_file(path, &n_in, 1);
	snprintf(path, sizeof path, "%s/%s.want", dir, name);
	want = read_file(path, &n_want, 1);
	snprintf(path, sizeof path, "%s/%s.u0", dir, name);
	u0f = read_file(path, &n_u0, 0);
	snprintf(path, sizeof path, "%s/%s.u1", dir, name);
	u1f = read_file(path, &n_u1, 0);
	if (n_in != (size_t)invocations * WORDS * 4 || n_want != n_in) {
		printf("%s: %zu bytes of input and %zu of reference, not the %u of %u invocations\n", name, n_in,
		       n_want, invocations * WORDS * 4, invocations);
		return 2;
	}
	io = gpu_alloc(n_in);
	memcpy(io, in, n_in);
	u0 = gpu_alloc(n_u0 ? n_u0 : 4);
	u1 = gpu_alloc(n_u1 ? n_u1 : 4);
	if (n_u0)
		memcpy(u0, u0f, n_u0);
	if (n_u1)
		memcpy(u1, u1f, n_u1);
	snprintf(path, sizeof path, "%s/%s.co", dir, name);
	if (!dispatch(path, invocations, io, u0, u1))
		return 2;
	if (ext) {
		snprintf(path, sizeof path, "%s/%s.%s", dir, name, ext);
		write_file(path, io, n_in);
	}
	for (g = 0; g < invocations; g++)
		for (w = 128; w < WORDS; w++)
			if (io[g * WORDS + w] != want[g * WORDS + w] && bad++ < 8)
				printf("%s: invocation %u word %u: got %08x, the interpreter %08x\n", name, g, w,
				       io[g * WORDS + w], want[g * WORDS + w]);
	CHECK(hsa.memory_free(io));
	CHECK(hsa.memory_free(u0));
	CHECK(hsa.memory_free(u1));
	free(in);
	free(want);
	free(u0f);
	free(u1f);
	if (bad) {
		printf("%s: %u words differ\n", name, bad);
		return 1;
	}
	printf("%s: %u invocations agree\n", name, invocations);
	return 0;
}

int main(int argc, char **argv)
{
	char path[1024], name[256];
	unsigned inv, mask;
	double a, r;
	int fails = 0, cases = 0, rc;
	FILE *f;
	if (argc < 3) {
		fprintf(stderr, "usage: hsarun RUNTIME --isa | --smoke CO | DIR [EXT]\n");
		return 2;
	}
	if (!start(argv[1]))
		return 0;
	if (strcmp(argv[2], "--isa") == 0) {
		char agent[64] = {0};
		CHECK(hsa.agent_get_info(gpu, HSA_AGENT_INFO_NAME, agent));
		printf("%s\n", agent);
		return 0;
	}
	if (strcmp(argv[2], "--smoke") == 0) {
		if (argc != 4) {
			fprintf(stderr, "usage: hsarun RUNTIME --smoke CO\n");
			return 2;
		}
		return smoke(argv[3]);
	}
	snprintf(path, sizeof path, "%s/cases", argv[2]);
	f = fopen(path, "r");
	if (!f) {
		fprintf(stderr, "hsarun: cannot open %s: %s\n", path, strerror(errno));
		return 2;
	}
	while (fscanf(f, "%255s %u %x %lf %lf", name, &inv, &mask, &a, &r) == 5) {
		rc = run_case(argv[2], name, inv, mask, a, argc > 3 ? argv[3] : NULL);
		cases++;
		if (rc == 2) {
			fclose(f);
			return 2;
		}
		fails += rc;
	}
	fclose(f);
	CHECK(hsa.queue_destroy(queue));
	CHECK(hsa.shut_down());
	printf("%d cases, %d differ\n", cases, fails);
	return fails ? 1 : 0;
}
