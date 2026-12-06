/* SPDX-License-Identifier: GPL-3.0-or-later
 * vkcost.c - the GPU and CPU price of Vulkan commands on one device, for xspe's cost models.
 *
 * Method. A case records N copies of a body between two vkCmdWriteTimestamp2 (ALL_COMMANDS)
 * in one command buffer. An empty timestamp pair recorded just before it, in the same command
 * buffer and state, is the baseline. GPU time per command = ((t3 - t2) - (t1 - t0)) / N, in ns
 * (timestampPeriod). N sweeps 1, 4, 16 ... 4096; each N runs opt.runs times after one warm-up run;
 * a row gives the median, p5 and p95 over the runs. The CPU time of recording the N bodies is
 * the metric cpu_record. gpu_slope is the marginal cost from the two largest N.
 * CPU-only cases (submits, fences, semaphores) are the metric cpu.
 *
 * Build and run: README.md (CMake with -DXSPE_BUILD_VKCOST=ON, or this folder on its own).
 * Run:   vkcost --out DIR [--only SUBSTRING] [--quick] [--runs N] [--seed N] [--validate] [--driver LIBRARY]
 *               [--missing-from RESULTS]   (only the cases a results folder of this device and driver lacks)
 *        vkcost --list      (the version, the case set and its fingerprint, with no device)
 * fit.py fits cost = A + B1*C1 + ... to the rows; summarize.py makes the tables.
 *
 * The measure (vkc_measure, vkc_list) takes its options in a VkcOptions and gives its results
 * to a VkcSink; main() alone reads the command line and writes the files (README.md, "The
 * result folder").
 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <vulkan/vulkan.h>
#include <math.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <direct.h>
#include <windows.h>
#include <setupapi.h>
#include <devguid.h>
#else
#include <dlfcn.h>
#include <sys/utsname.h>
#endif
#ifdef __ANDROID__
#include <sys/system_properties.h>
#endif

#define CK(x)                                                                                      \
    do {                                                                                           \
        VkResult r_ = (x);                                                                         \
        if (r_ != VK_SUCCESS) {                                                                    \
            fprintf(stderr, "%s:%d: %s -> %d\n", __FILE__, __LINE__, #x, (int)r_);                 \
            exit(1);                                                                               \
        }                                                                                          \
    } while (0)
#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

/* ---- shaders (glslc -mfmt=c) ---- */
static const uint32_t spv_tri_vert[] =
#include "tri.vert.inc"
    ;
static const uint32_t spv_trivial_frag[] =
#include "trivial.frag.inc"
    ;
static const uint32_t spv_medium_frag[] =
#include "medium.frag.inc"
    ;
static const uint32_t spv_heavy_frag[] =
#include "heavy.frag.inc"
    ;
static const uint32_t spv_trivial_comp[] =
#include "trivial.comp.inc"
    ;
static const uint32_t spv_medium_comp[] =
#include "medium.comp.inc"
    ;
static const uint32_t spv_heavy_comp[] =
#include "heavy.comp.inc"
    ;

/* ---- device functions, loaded with vkGetDeviceProcAddr (no loader trampoline) ---- */
#define DEVFNS(X)                                                                                  \
    X(vkCmdPipelineBarrier2) X(vkCmdPipelineBarrier) X(vkCmdWriteTimestamp2) X(vkCmdResetQueryPool) \
    X(vkCmdSetEvent2) X(vkCmdWaitEvents2) X(vkCmdResetEvent2) X(vkCmdSetEvent) X(vkCmdWaitEvents)  \
    X(vkCmdResetEvent) X(vkCmdCopyBuffer) X(vkCmdCopyBufferToImage) X(vkCmdClearColorImage)        \
    X(vkCmdClearDepthStencilImage) X(vkCmdClearAttachments) X(vkCmdBlitImage) X(vkCmdBindPipeline) \
    X(vkCmdBindDescriptorSets) X(vkCmdPushConstants) X(vkCmdBeginRendering) X(vkCmdEndRendering)   \
    X(vkCmdBeginRenderPass) X(vkCmdEndRenderPass) X(vkCmdDraw) X(vkCmdDrawIndexed)                 \
    X(vkCmdDrawIndirect) X(vkCmdDrawIndexedIndirect) X(vkCmdDispatch) X(vkCmdDispatchIndirect)     \
    X(vkCmdBindVertexBuffers) X(vkCmdBindIndexBuffer) X(vkCmdSetViewport) X(vkCmdSetScissor)       \
    X(vkCmdSetDepthTestEnable) X(vkCmdSetDepthWriteEnable) X(vkCmdSetDepthCompareOp)               \
    X(vkCmdSetCullMode) X(vkCmdSetFrontFace) X(vkCmdSetStencilReference) X(vkCmdSetBlendConstants) \
    X(vkCmdSetDepthBias) X(vkCmdSetDepthBiasEnable) X(vkCmdFillBuffer) X(vkQueueSubmit)            \
    X(vkQueueSubmit2) X(vkBeginCommandBuffer) X(vkEndCommandBuffer) X(vkResetCommandBuffer)        \
    X(vkWaitForFences) X(vkResetFences) X(vkGetFenceStatus) X(vkWaitSemaphores)                    \
    X(vkSignalSemaphore) X(vkGetSemaphoreCounterValue) X(vkQueueWaitIdle)                          \
    X(vkGetQueryPoolResults) X(vkGetBufferDeviceAddress) \
    X(vkGetDeviceQueue) X(vkDeviceWaitIdle) X(vkAllocateMemory) X(vkMapMemory) \
    X(vkBindBufferMemory) X(vkBindImageMemory) X(vkGetBufferMemoryRequirements) \
    X(vkGetImageMemoryRequirements) X(vkCreateBuffer) X(vkCreateImage) X(vkCreateImageView) \
    X(vkCreateSampler) X(vkCreateShaderModule) X(vkCreatePipelineLayout) \
    X(vkCreateGraphicsPipelines) X(vkCreateComputePipelines) X(vkCreateDescriptorSetLayout) \
    X(vkCreateDescriptorPool) X(vkAllocateDescriptorSets) X(vkUpdateDescriptorSets) \
    X(vkCreateRenderPass) X(vkCreateFramebuffer) X(vkCreateCommandPool) \
    X(vkAllocateCommandBuffers) X(vkCreateFence) X(vkDestroyFence) X(vkCreateSemaphore) \
    X(vkCreateEvent) X(vkCreateQueryPool)
#define OPTFNS(X)                                                                                  \
    X(vkCmdSetColorBlendEnableEXT) X(vkCmdSetColorWriteMaskEXT) X(vkCmdPushDescriptorSetKHR)       \
    X(vkCmdBindDescriptorBuffersEXT) X(vkCmdSetDescriptorBufferOffsetsEXT) X(vkGetDescriptorEXT)   \
    X(vkGetDescriptorSetLayoutSizeEXT) X(vkGetDescriptorSetLayoutBindingOffsetEXT)
/* instance functions, from the driver's vkGetInstanceProcAddr: the loader's, or with --driver the library's own */
#define INSTFNS(X)                                                                                 \
    X(vkEnumeratePhysicalDevices) X(vkGetPhysicalDeviceProperties) X(vkGetPhysicalDeviceProperties2) \
    X(vkGetPhysicalDeviceMemoryProperties) X(vkGetPhysicalDeviceFeatures2)                        \
    X(vkGetPhysicalDeviceQueueFamilyProperties) X(vkEnumerateDeviceExtensionProperties)           \
    X(vkCreateDevice) X(vkGetDeviceProcAddr)
#define DECL(n) static PFN_##n p_##n;
DEVFNS(DECL)
OPTFNS(DECL)
INSTFNS(DECL)
static PFN_vkGetInstanceProcAddr gipa;
static PFN_vkCreateInstance p_vkCreateInstance;
static PFN_vkCreateInstance hal_create_instance; /* an Android HAL driver's own, where its gipa gives none */

/* ---- the device ---- */
static VkInstance inst;
static VkPhysicalDevice pd;
static VkDevice dev;
static VkQueue queue;
static uint32_t qfam;
static VkPhysicalDeviceProperties props;
static VkPhysicalDeviceMemoryProperties memp;
static VkCommandPool pool;
static VkCommandBuffer cb;
static VkFence fence;
static VkQueryPool qp;
static double ts_period;
static int has_eds3_blend, has_eds3_mask, has_pushdesc, has_descbuf;
static VkPhysicalDeviceDescriptorBufferPropertiesEXT dbprops = {
    VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DESCRIPTOR_BUFFER_PROPERTIES_EXT};

/* ---- the version (README.md, "Versions") ----
 * VKCOST_CASES numbers the case set and the method: what each row measures and which rows a run
 * writes. A case added, removed or changed, a new N, a new default of the runs, a new shader is a
 * new case set; aggregate.py joins only runs of one case set. VKCOST_CASES_FINGERPRINT is
 * case_set_fingerprint() of that set: vkcost refuses to run when the code's set differs from it,
 * so a change to the cases cannot keep the old number. VKCOST_VERSION numbers the program: any
 * change to what it writes or how it runs, the case set's included. */
#define VKCOST_VERSION 4
#define VKCOST_CASES 2
#define VKCOST_CASES_FINGERPRINT 0x6ff8ed89c8539916ull

/* the method's constants, in the fingerprint */
#define VKC_RUNS_DEFAULT 30      /* timed runs of each N, after one warm-up run */
#define VKC_RUNS_MAX 63          /* the arrays of one N's runs */
#define VKC_NMAX 4096            /* the largest N of a sweep */
#define VKC_WARMUP_NS 2e9        /* heavy dispatches before the first case, to bring the clocks up */
#define VKC_SUBMIT_MAX_NS 300e6  /* a sweep stops before a submit would take longer (the Windows TDR is 2 s) */
/* the longest submit of the warm-up; not in the fingerprint: the warm-up's shape is no row's meaning */
#define VKC_WARMUP_SUBMIT_NS 50e6
#define VKC_CPU_ITER 16          /* submits averaged in one run of a CPU case */
#define VKC_CPU_BATCH 1000       /* calls that do not block, timed together */
static const uint32_t vkc_ns[] = {1, 4, 16, 64, 256, 1024, 4096};

/* what a run measures: main() fills it from the command line */
typedef struct {
    int runs;         /* timed runs of each N: 1 to VKC_RUNS_MAX */
    uint32_t nmax;    /* the largest N of a sweep, one of vkc_ns */
    const char *only; /* NULL, or only the cases whose command, variant or pipeline contain it */
    unsigned seed;    /* 0: the cases in their order; else a shuffle, so that no case always follows the same one */
    int validate;     /* VK_LAYER_KHRONOS_validation */
    const char *driver; /* NULL: the system loader's driver; else the Vulkan driver library loaded from this path */
    const char *missing_from; /* NULL; else a results folder of this device and driver: only the cases it lacks */
} VkcOptions;

/* one row of vkcost.csv: a statistic of a case at one N, in ns */
typedef struct {
    const char *cmd, *var, *pipe, *metric;
    uint64_t size;
    uint32_t n;
    double median, p5, p95; /* p5 and p95 only where spread is 1 */
    int spread, runs;
} VkcRow;

/* where the results go: main() writes device.txt and vkcost.csv from these */
typedef struct {
    void *ctx;
    void (*device)(void *ctx, const char *line); /* a line of device.txt, without its newline */
    void (*row)(void *ctx, const VkcRow *r);     /* a row of vkcost.csv */
} VkcSink;

static VkcOptions opt;  /* the measure's own copies, from vkc_measure() */
static VkcSink out;
static int listing;     /* vkc_list(): the CPU cases are named, not run */

static double now_ns(void)
{
#ifdef _WIN32
    static LARGE_INTEGER f;
    if (!f.QuadPart)
        QueryPerformanceFrequency(&f);
    LARGE_INTEGER c;
    QueryPerformanceCounter(&c);
    return (double)c.QuadPart * 1e9 / (double)f.QuadPart;
#else
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e9 + t.tv_nsec;
#endif
}

/* ---- resources ---- */
typedef struct {
    VkBuffer b;
    VkDeviceMemory m;
    void *map;
    VkDeviceAddress addr;
    VkDeviceSize size;
} Buf;
typedef struct {
    VkImage i;
    VkDeviceMemory m;
    VkImageView v;
    VkFormat f;
    uint32_t w, h;
    VkImageAspectFlags asp;
} Img;

static uint32_t memtype(uint32_t bits, VkMemoryPropertyFlags want)
{
    for (uint32_t i = 0; i < memp.memoryTypeCount; i++)
        if ((bits & (1u << i)) && (memp.memoryTypes[i].propertyFlags & want) == want)
            return i;
    fprintf(stderr, "no memory type %x\n", want);
    exit(1);
}

static Buf mkbuf(VkDeviceSize size, VkBufferUsageFlags usage, int host)
{
    Buf b = {0};
    b.size = size;
    VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = size, .usage = usage};
    CK(p_vkCreateBuffer(dev, &bi, NULL, &b.b));
    VkMemoryRequirements r;
    p_vkGetBufferMemoryRequirements(dev, b.b, &r);
    VkMemoryAllocateFlagsInfo fi = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO,
                                    .flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                               .pNext = (usage & VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT) ? &fi : NULL,
                               .allocationSize = r.size,
                               .memoryTypeIndex = memtype(r.memoryTypeBits,
                                                          host ? VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                                     VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
                                                               : VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)};
    CK(p_vkAllocateMemory(dev, &ai, NULL, &b.m));
    CK(p_vkBindBufferMemory(dev, b.b, b.m, 0));
    if (host)
        CK(p_vkMapMemory(dev, b.m, 0, VK_WHOLE_SIZE, 0, &b.map));
    if (usage & VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT) {
        VkBufferDeviceAddressInfo di = {VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, .buffer = b.b};
        b.addr = p_vkGetBufferDeviceAddress(dev, &di);
    }
    return b;
}

static Img mkimg(VkFormat f, uint32_t w, uint32_t h, VkImageUsageFlags usage, VkImageAspectFlags asp)
{
    Img im = {0};
    im.f = f;
    im.w = w;
    im.h = h;
    im.asp = asp;
    VkImageCreateInfo ii = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = f,
                            .extent = {w, h, 1}, .mipLevels = 1, .arrayLayers = 1,
                            .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
                            .usage = usage, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED};
    CK(p_vkCreateImage(dev, &ii, NULL, &im.i));
    VkMemoryRequirements r;
    p_vkGetImageMemoryRequirements(dev, im.i, &r);
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = r.size,
                               .memoryTypeIndex =
                                   memtype(r.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)};
    CK(p_vkAllocateMemory(dev, &ai, NULL, &im.m));
    CK(p_vkBindImageMemory(dev, im.i, im.m, 0));
    VkImageViewCreateInfo vi = {VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = im.i,
                                .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = f,
                                .subresourceRange = {asp, 0, 1, 0, 1}};
    if (usage & (VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT |
                 VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT))
        CK(p_vkCreateImageView(dev, &vi, NULL, &im.v));
    return im;
}

#define RGBA8 VK_FORMAT_R8G8B8A8_UNORM
#define RGBA16F VK_FORMAT_R16G16B16A16_SFLOAT
#define RGBA32F VK_FORMAT_R32G32B32A32_SFLOAT
#define D32 VK_FORMAT_D32_SFLOAT
#define MiB (1024u * 1024u)

static Buf bsrc, bdst, bhost, bidx, bindirect, bubo, bcomp, bdesc;
static Img rt[4], ds, tex, big, small, bsi[3], bdi[3], dsclr;
static VkSampler samp;
static VkDescriptorSetLayout L0, LD, LP, LB;
static VkPipelineLayout PL, PLD, PLP, PLB;
static VkDescriptorPool dpool;
static VkDescriptorSet setA[4], setB[4], setD;
static VkPipeline G[3][2][2], Gdyn, GD, GP, GB, Cp[3];
static VkShaderModule vs, fs[3], csm[3];
static VkEvent ev;
static VkRenderPass rpass[3][2][2]; /* [load][store][natt 1 or 4] */
static VkFramebuffer fb[2];
static VkDeviceSize db_stride, db_bindoff;
static const char *fsname[3] = {"trivial", "medium", "heavy"};

/* ---- cases ---- */
typedef struct Case Case;
typedef void (*SetupFn)(VkCommandBuffer, const Case *);
typedef void (*BodyFn)(VkCommandBuffer, const Case *, uint32_t);
typedef void (*TeardownFn)(VkCommandBuffer, const Case *, uint32_t);
struct Case {
    char cmd[64], var[112], pipe[48];
    uint64_t size;
    SetupFn setup;
    BodyFn body;
    TeardownFn teardown;
    int k[8];
    VkPipeline pl[2];
    VkPipelineLayout lay;
    VkPipelineBindPoint bp;
    Img *img[2];
    Buf *buf[2];
    VkMemoryBarrier2 mb[2];
    VkBufferMemoryBarrier2 bb[1];
    VkImageMemoryBarrier2 ib[2];
    int nmb, nbb, nib, alt, legacy;
    const Case *sub[4];
    int nsub;
    uint32_t pc[4]; /* the grid of tri.vert: per_row, cell (float bits), z (float bits) */
    int dynstate;   /* setup sets every dynamic state of Gdyn */
    int hidden;     /* a part of a sequence, not measured alone */
    int then;       /* after the body: 0 nothing, 1 draw of then_n vertices, 2 dispatch of then_n groups */
    uint32_t then_n;
};
static Case cases[1200];
static int ncases;

static Case *add(const char *cmd, const char *var, const char *pipe, uint64_t size)
{
    if (ncases == (int)COUNT(cases)) {
        fprintf(stderr, "too many cases\n");
        exit(1);
    }
    Case *c = &cases[ncases++];
    memset(c, 0, sizeof *c);
    snprintf(c->cmd, sizeof c->cmd, "%s", cmd);
    snprintf(c->var, sizeof c->var, "%s", var);
    snprintf(c->pipe, sizeof c->pipe, "%s", pipe ? pipe : "");
    c->size = size;
    c->lay = PL;
    c->bp = VK_PIPELINE_BIND_POINT_GRAPHICS;
    return c;
}

static uint32_t fbits(float f)
{
    uint32_t u;
    memcpy(&u, &f, 4);
    return u;
}

/* the grid for V vertices: "half" covers half the 1024x1024 target, "point" fits in one pixel */
static void grid(Case *c, uint32_t verts, int point)
{
    uint32_t t = verts / 3 ? verts / 3 : 1;
    uint32_t r = (uint32_t)ceil(sqrt((double)t));
    c->pc[0] = r;
    c->pc[1] = fbits(point ? (float)(2.0 / 1024.0 / r) : (float)(2.0 / r));
    c->pc[2] = fbits(0.5f);
}

/* ---- recording helpers ---- */
static void begin_rendering(VkCommandBuffer c, int natt, VkAttachmentLoadOp load, VkAttachmentStoreOp store,
                            int depth, VkAttachmentLoadOp dload, VkAttachmentStoreOp dstore)
{
    VkRenderingAttachmentInfo ca[4], da;
    for (int i = 0; i < natt; i++)
        ca[i] = (VkRenderingAttachmentInfo){VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO, .imageView = rt[i].v,
                                            .imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                            .loadOp = load, .storeOp = store,
                                            .clearValue.color = {{0.1f, 0.2f, 0.3f, 1.0f}}};
    da = (VkRenderingAttachmentInfo){VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO, .imageView = ds.v,
                                     .imageLayout = VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL, .loadOp = dload,
                                     .storeOp = dstore, .clearValue.depthStencil = {1.0f, 0}};
    VkRenderingInfo ri = {VK_STRUCTURE_TYPE_RENDERING_INFO, .renderArea = {{0, 0}, {1024, 1024}}, .layerCount = 1,
                          .colorAttachmentCount = (uint32_t)natt, .pColorAttachments = ca,
                          .pDepthAttachment = depth ? &da : NULL};
    p_vkCmdBeginRendering(c, &ri);
}

static void set_vp(VkCommandBuffer c)
{
    VkViewport v = {0, 0, 1024, 1024, 0, 1};
    VkRect2D s = {{0, 0}, {1024, 1024}};
    p_vkCmdSetViewport(c, 0, 1, &v);
    p_vkCmdSetScissor(c, 0, 1, &s);
}

static void push_grid(VkCommandBuffer c, const Case *k, VkPipelineLayout lay)
{
    p_vkCmdPushConstants(c, lay, VK_SHADER_STAGE_ALL, 0, 16, k->pc);
}

static void set_dynamic_all(VkCommandBuffer c)
{
    p_vkCmdSetDepthTestEnable(c, VK_FALSE);
    p_vkCmdSetDepthWriteEnable(c, VK_FALSE);
    p_vkCmdSetDepthCompareOp(c, VK_COMPARE_OP_LESS_OR_EQUAL);
    p_vkCmdSetCullMode(c, VK_CULL_MODE_NONE);
    p_vkCmdSetFrontFace(c, VK_FRONT_FACE_COUNTER_CLOCKWISE);
    p_vkCmdSetStencilReference(c, VK_STENCIL_FACE_FRONT_AND_BACK, 0);
    float bc[4] = {0, 0, 0, 0};
    p_vkCmdSetBlendConstants(c, bc);
    p_vkCmdSetDepthBias(c, 0, 0, 0);
    p_vkCmdSetDepthBiasEnable(c, VK_FALSE);
    if (has_eds3_blend) {
        VkBool32 e = VK_FALSE;
        p_vkCmdSetColorBlendEnableEXT(c, 0, 1, &e);
    }
    if (has_eds3_mask) {
        VkColorComponentFlags m = 0xf;
        p_vkCmdSetColorWriteMaskEXT(c, 0, 1, &m);
    }
}

static void then(VkCommandBuffer c, const Case *k)
{
    if (k->then == 1)
        p_vkCmdDraw(c, k->then_n, 1, 0, 0);
    else if (k->then == 2)
        p_vkCmdDispatch(c, k->then_n, 1, 1);
}

/* ---- setups and teardowns ---- */
static void s_none(VkCommandBuffer c, const Case *k)
{
    (void)c;
    (void)k;
}
static void t_none(VkCommandBuffer c, const Case *k, uint32_t n)
{
    (void)c;
    (void)k;
    (void)n;
}

/* inside a rendering instance: rt[0] and ds, the pipeline pl[0] bound */
static void s_pass(VkCommandBuffer c, const Case *k)
{
    begin_rendering(c, 1, VK_ATTACHMENT_LOAD_OP_LOAD, VK_ATTACHMENT_STORE_OP_STORE, 1, VK_ATTACHMENT_LOAD_OP_LOAD,
                    VK_ATTACHMENT_STORE_OP_STORE);
    set_vp(c);
    if (k->lay == PL)
        p_vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PL, 0, 1, &setA[0], 0, NULL);
    if (k->lay == PLB) {
        VkDescriptorBufferBindingInfoEXT bi = {VK_STRUCTURE_TYPE_DESCRIPTOR_BUFFER_BINDING_INFO_EXT,
                                               .address = bdesc.addr,
                                               .usage = VK_BUFFER_USAGE_RESOURCE_DESCRIPTOR_BUFFER_BIT_EXT};
        p_vkCmdBindDescriptorBuffersEXT(c, 1, &bi);
        uint32_t idx = 0;
        VkDeviceSize off = 0;
        p_vkCmdSetDescriptorBufferOffsetsEXT(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PLB, 0, 1, &idx, &off);
    }
    if (k->lay == PLP) {
        VkDescriptorBufferInfo bi = {bubo.b, 0, 256};
        VkWriteDescriptorSet w = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstBinding = 0, .descriptorCount = 1,
                                  .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .pBufferInfo = &bi};
        p_vkCmdPushDescriptorSetKHR(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PLP, 0, 1, &w);
    }
    if (k->lay == PLD) {
        uint32_t o = 0;
        p_vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PLD, 0, 1, &setD, 1, &o);
    }
    push_grid(c, k, k->lay);
    p_vkCmdBindIndexBuffer(c, bidx.b, 0, VK_INDEX_TYPE_UINT32);
    if (k->pl[0])
        p_vkCmdBindPipeline(c, VK_PIPELINE_BIND_POINT_GRAPHICS, k->pl[0]);
    if (k->dynstate)
        set_dynamic_all(c);
}
static void t_pass(VkCommandBuffer c, const Case *k, uint32_t n)
{
    (void)k;
    (void)n;
    p_vkCmdEndRendering(c);
}

/* outside a pass, a graphics pipeline and the grid set for passes that the body begins */
static void s_gfx_out(VkCommandBuffer c, const Case *k)
{
    set_vp(c);
    p_vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PL, 0, 1, &setA[0], 0, NULL);
    push_grid(c, k, PL);
    if (k->pl[0])
        p_vkCmdBindPipeline(c, VK_PIPELINE_BIND_POINT_GRAPHICS, k->pl[0]);
}

static void s_comp(VkCommandBuffer c, const Case *k)
{
    p_vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_COMPUTE, PL, 0, 1, &setA[0], 0, NULL);
    push_grid(c, k, PL);
    if (k->pl[0])
        p_vkCmdBindPipeline(c, VK_PIPELINE_BIND_POINT_COMPUTE, k->pl[0]);
}

/* ---- bodies ---- */
static void rec_dep(VkCommandBuffer c, const Case *k, uint32_t i, int which)
{
    /* which: -1 every barrier of the case in one call, else memory barrier `which` alone */
    const VkMemoryBarrier2 *mb = which < 0 ? k->mb : &k->mb[which];
    uint32_t nmb = which < 0 ? (uint32_t)k->nmb : 1;
    const VkImageMemoryBarrier2 *ib = &k->ib[k->alt ? (i & 1) : 0];
    uint32_t nbb = which < 0 ? (uint32_t)k->nbb : 0, nib = which < 0 ? (uint32_t)k->nib : 0;
    if (!k->legacy) {
        VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = nmb, .pMemoryBarriers = mb,
                              .bufferMemoryBarrierCount = nbb, .pBufferMemoryBarriers = k->bb,
                              .imageMemoryBarrierCount = nib, .pImageMemoryBarriers = ib};
        p_vkCmdPipelineBarrier2(c, &d);
        return;
    }
    VkPipelineStageFlags ss = 0, dsm = 0;
    VkMemoryBarrier m1[2];
    VkBufferMemoryBarrier b1;
    VkImageMemoryBarrier i1;
    for (uint32_t j = 0; j < nmb; j++) {
        ss |= (VkPipelineStageFlags)mb[j].srcStageMask;
        dsm |= (VkPipelineStageFlags)mb[j].dstStageMask;
        m1[j] = (VkMemoryBarrier){VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = (VkAccessFlags)mb[j].srcAccessMask,
                                  .dstAccessMask = (VkAccessFlags)mb[j].dstAccessMask};
    }
    if (nbb) {
        ss |= (VkPipelineStageFlags)k->bb[0].srcStageMask;
        dsm |= (VkPipelineStageFlags)k->bb[0].dstStageMask;
        b1 = (VkBufferMemoryBarrier){VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER,
                                     .srcAccessMask = (VkAccessFlags)k->bb[0].srcAccessMask,
                                     .dstAccessMask = (VkAccessFlags)k->bb[0].dstAccessMask,
                                     .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                     .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .buffer = k->bb[0].buffer,
                                     .offset = k->bb[0].offset, .size = k->bb[0].size};
    }
    if (nib) {
        ss |= (VkPipelineStageFlags)ib->srcStageMask;
        dsm |= (VkPipelineStageFlags)ib->dstStageMask;
        i1 = (VkImageMemoryBarrier){VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                                    .srcAccessMask = (VkAccessFlags)ib->srcAccessMask,
                                    .dstAccessMask = (VkAccessFlags)ib->dstAccessMask, .oldLayout = ib->oldLayout,
                                    .newLayout = ib->newLayout, .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                    .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = ib->image,
                                    .subresourceRange = ib->subresourceRange};
    }
    if (!ss)
        ss = VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
    if (!dsm)
        dsm = VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT;
    p_vkCmdPipelineBarrier(c, ss, dsm, 0, nmb, m1, nbb, nbb ? &b1 : NULL, nib, nib ? &i1 : NULL);
}

static void b_barrier(VkCommandBuffer c, const Case *k, uint32_t i)
{
    if (k->k[0] == 1) { /* two barriers, one call each */
        rec_dep(c, k, i, 0);
        rec_dep(c, k, i, 1);
    } else
        rec_dep(c, k, i, -1);
}
static void t_barrier(VkCommandBuffer c, const Case *k, uint32_t n)
{
    if (k->alt && (n & 1)) {
        VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1,
                              .pImageMemoryBarriers = &k->ib[1]};
        p_vkCmdPipelineBarrier2(c, &d);
    }
}

static void b_event(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    int mode = k->k[0];
    if (!k->legacy) {
        VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = k->mb};
        if (mode != 2)
            p_vkCmdSetEvent2(c, ev, &d);
        if (mode == 1 || mode == 3)
            p_vkCmdWaitEvents2(c, 1, &ev, &d);
        if (mode >= 2)
            p_vkCmdResetEvent2(c, ev, VK_PIPELINE_STAGE_2_TRANSFER_BIT);
    } else {
        VkMemoryBarrier m = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
                             .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT};
        if (mode != 2)
            p_vkCmdSetEvent(c, ev, VK_PIPELINE_STAGE_TRANSFER_BIT);
        if (mode == 1 || mode == 3)
            p_vkCmdWaitEvents(c, 1, &ev, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 1, &m, 0,
                              NULL, 0, NULL);
        if (mode >= 2)
            p_vkCmdResetEvent(c, ev, VK_PIPELINE_STAGE_TRANSFER_BIT);
    }
}

/* k[0] size, k[1] dst offset, k[2]: 0 one region, 1 two calls, 2 one call with two regions; buf[0] the source */
static void b_copy(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    VkDeviceSize s = (VkDeviceSize)k->k[0], o = (VkDeviceSize)k->k[1];
    VkBufferCopy r[2] = {{0, o, s}, {s, o + s, s}};
    if (k->k[2] == 0)
        p_vkCmdCopyBuffer(c, k->buf[0]->b, bdst.b, 1, r);
    else if (k->k[2] == 1) {
        p_vkCmdCopyBuffer(c, k->buf[0]->b, bdst.b, 1, &r[0]);
        p_vkCmdCopyBuffer(c, k->buf[0]->b, bdst.b, 1, &r[1]);
    } else
        p_vkCmdCopyBuffer(c, k->buf[0]->b, bdst.b, 2, r);
}

static void b_copyimg(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    VkBufferImageCopy r = {0, 0, 0, {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, {0, 0, 0},
                           {(uint32_t)k->k[0], (uint32_t)k->k[1], 1}};
    p_vkCmdCopyBufferToImage(c, k->buf[0]->b, big.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &r);
}

static void b_clearcol(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkClearColorValue v = {{(float)(i & 1), 0.5f, 0.25f, 1.0f}};
    VkImageSubresourceRange r = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    p_vkCmdClearColorImage(c, k->img[0]->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &v, 1, &r);
}
static void b_cleardepth(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkClearDepthStencilValue v = {(i & 1) ? 1.0f : 0.5f, 0};
    VkImageSubresourceRange r = {VK_IMAGE_ASPECT_DEPTH_BIT, 0, 1, 0, 1};
    p_vkCmdClearDepthStencilImage(c, k->img[0]->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &v, 1, &r);
}
/* k[0]: 0 color, 1 depth; k[1] the rectangle's side */
static void b_clearatt(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkClearAttachment a = {k->k[0] ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT, 0, {{{0}}}};
    if (k->k[0])
        a.clearValue.depthStencil.depth = (i & 1) ? 1.0f : 0.75f;
    else
        a.clearValue.color = (VkClearColorValue){{(float)(i & 1), 0.5f, 0.25f, 1.0f}};
    VkClearRect r = {{{0, 0}, {(uint32_t)k->k[1], (uint32_t)k->k[1]}}, 0, 1};
    p_vkCmdClearAttachments(c, 1, &a, 1, &r);
}

/* k[0], k[1]: the destination's size; k[2]: filter */
static void b_blit(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    VkImageBlit b = {{VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                     {{0, 0, 0}, {(int32_t)k->img[0]->w, (int32_t)k->img[0]->h, 1}},
                     {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                     {{0, 0, 0}, {k->k[0], k->k[1], 1}}};
    p_vkCmdBlitImage(c, k->img[0]->i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, k->img[1]->i,
                     VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &b, (VkFilter)k->k[2]);
}

static void b_bindpipe(VkCommandBuffer c, const Case *k, uint32_t i)
{
    p_vkCmdBindPipeline(c, k->bp, k->pl[1] && (i & 1) ? k->pl[1] : k->pl[0]);
    then(c, k);
}

/* k[0] sets, k[1] dynamic offsets */
static void b_sets(VkCommandBuffer c, const Case *k, uint32_t i)
{
    if (k->k[1]) {
        uint32_t o = (i & 1) * 256;
        p_vkCmdBindDescriptorSets(c, k->bp, PLD, 0, 1, &setD, 1, &o);
    } else
        p_vkCmdBindDescriptorSets(c, k->bp, PL, 0, (uint32_t)k->k[0], (i & 1) ? setB : setA, 0, NULL);
    then(c, k);
}

static void b_push(VkCommandBuffer c, const Case *k, uint32_t i)
{
    uint32_t data[32];
    memset(data, 0, sizeof data);
    memcpy(data, k->pc, 16);
    data[31] = i;
    p_vkCmdPushConstants(c, k->lay, VK_SHADER_STAGE_ALL, 0, (uint32_t)k->k[0], data);
    then(c, k);
}

static void b_pushdesc(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkDescriptorBufferInfo bi = {bubo.b, (i & 1) * 256, 256};
    VkWriteDescriptorSet w = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstBinding = 0, .descriptorCount = 1,
                              .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .pBufferInfo = &bi};
    p_vkCmdPushDescriptorSetKHR(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PLP, 0, 1, &w);
    then(c, k);
}

/* k[0]: also bind the descriptor buffer each time */
static void b_descbuf(VkCommandBuffer c, const Case *k, uint32_t i)
{
    if (k->k[0]) {
        VkDescriptorBufferBindingInfoEXT bi = {VK_STRUCTURE_TYPE_DESCRIPTOR_BUFFER_BINDING_INFO_EXT,
                                               .address = bdesc.addr,
                                               .usage = VK_BUFFER_USAGE_RESOURCE_DESCRIPTOR_BUFFER_BIT_EXT};
        p_vkCmdBindDescriptorBuffersEXT(c, 1, &bi);
    }
    uint32_t idx = 0;
    VkDeviceSize off = (i & 1) * db_stride;
    p_vkCmdSetDescriptorBufferOffsetsEXT(c, VK_PIPELINE_BIND_POINT_GRAPHICS, PLB, 0, 1, &idx, &off);
    then(c, k);
}

static void b_vb(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkDeviceSize o = 0;
    p_vkCmdBindVertexBuffers(c, 0, 1, (i & 1) ? &bsrc.b : &bdst.b, &o);
    then(c, k);
}
static void b_ib(VkCommandBuffer c, const Case *k, uint32_t i)
{
    p_vkCmdBindIndexBuffer(c, bidx.b, (i & 1) * 256, VK_INDEX_TYPE_UINT32);
    then(c, k);
}

enum { DS_VIEWPORT, DS_SCISSOR, DS_DEPTHTEST, DS_DEPTHWRITE, DS_COMPARE, DS_CULL, DS_FRONT, DS_STENCILREF,
       DS_BLENDCONST, DS_DEPTHBIAS, DS_BLENDENABLE, DS_WRITEMASK, DS_COUNT };
static const char *dsname[DS_COUNT] = {"vkCmdSetViewport", "vkCmdSetScissor", "vkCmdSetDepthTestEnable",
                                       "vkCmdSetDepthWriteEnable", "vkCmdSetDepthCompareOp", "vkCmdSetCullMode",
                                       "vkCmdSetFrontFace", "vkCmdSetStencilReference", "vkCmdSetBlendConstants",
                                       "vkCmdSetDepthBias", "vkCmdSetColorBlendEnableEXT",
                                       "vkCmdSetColorWriteMaskEXT"};
static void b_dyn(VkCommandBuffer c, const Case *k, uint32_t i)
{
    uint32_t a = i & 1;
    switch (k->k[0]) {
    case DS_VIEWPORT: {
        VkViewport v = {0, 0, 1024.0f - (float)a, 1024, 0, 1};
        p_vkCmdSetViewport(c, 0, 1, &v);
        break;
    }
    case DS_SCISSOR: {
        VkRect2D s = {{0, 0}, {1024 - a, 1024}};
        p_vkCmdSetScissor(c, 0, 1, &s);
        break;
    }
    case DS_DEPTHTEST: p_vkCmdSetDepthTestEnable(c, a); break;
    case DS_DEPTHWRITE: p_vkCmdSetDepthWriteEnable(c, a); break;
    case DS_COMPARE: p_vkCmdSetDepthCompareOp(c, a ? VK_COMPARE_OP_ALWAYS : VK_COMPARE_OP_LESS_OR_EQUAL); break;
    case DS_CULL: p_vkCmdSetCullMode(c, a ? VK_CULL_MODE_FRONT_BIT : VK_CULL_MODE_NONE); break;
    case DS_FRONT: p_vkCmdSetFrontFace(c, a ? VK_FRONT_FACE_CLOCKWISE : VK_FRONT_FACE_COUNTER_CLOCKWISE); break;
    case DS_STENCILREF: p_vkCmdSetStencilReference(c, VK_STENCIL_FACE_FRONT_AND_BACK, a); break;
    case DS_BLENDCONST: {
        float bc[4] = {(float)a, 0, 0, 0};
        p_vkCmdSetBlendConstants(c, bc);
        break;
    }
    case DS_DEPTHBIAS: p_vkCmdSetDepthBias(c, (float)a, 0, 0); break;
    case DS_BLENDENABLE: {
        VkBool32 e = a;
        p_vkCmdSetColorBlendEnableEXT(c, 0, 1, &e);
        break;
    }
    case DS_WRITEMASK: {
        VkColorComponentFlags m = a ? 0x7 : 0xf;
        p_vkCmdSetColorWriteMaskEXT(c, 0, 1, &m);
        break;
    }
    }
    then(c, k);
}

/* k[0] color attachments, k[1] load op, k[2] store op, k[3] depth attachment, k[4] render pass object */
static void b_render(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    if (k->k[4]) {
        VkClearValue cv[5];
        for (int j = 0; j < 5; j++)
            cv[j].color = (VkClearColorValue){{0.1f, 0.2f, 0.3f, 1.0f}};
        int natt = k->k[0];
        VkRenderPassBeginInfo bi = {VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
                                    .renderPass = rpass[k->k[1]][k->k[2]][natt == 4],
                                    .framebuffer = fb[natt == 4], .renderArea = {{0, 0}, {1024, 1024}},
                                    .clearValueCount = (uint32_t)natt, .pClearValues = cv};
        p_vkCmdBeginRenderPass(c, &bi, VK_SUBPASS_CONTENTS_INLINE);
        p_vkCmdEndRenderPass(c);
        return;
    }
    static const VkAttachmentLoadOp lo[3] = {VK_ATTACHMENT_LOAD_OP_LOAD, VK_ATTACHMENT_LOAD_OP_CLEAR,
                                             VK_ATTACHMENT_LOAD_OP_DONT_CARE};
    static const VkAttachmentStoreOp so[2] = {VK_ATTACHMENT_STORE_OP_STORE, VK_ATTACHMENT_STORE_OP_DONT_CARE};
    begin_rendering(c, k->k[0], lo[k->k[1]], so[k->k[2]], k->k[3], lo[k->k[1]], so[k->k[2]]);
    then(c, k);
    p_vkCmdEndRendering(c);
}

/* k[0] vertices, k[1]: 0 direct, 1 indexed, 2 indirect, 3 indexed indirect; k[2] draw count (indirect) */
static void b_draw(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    uint32_t v = (uint32_t)k->k[0];
    switch (k->k[1]) {
    case 0: p_vkCmdDraw(c, v, 1, 0, 0); break;
    case 1: p_vkCmdDrawIndexed(c, v, 1, 0, 0, 0); break;
    case 2: p_vkCmdDrawIndirect(c, bindirect.b, 0, (uint32_t)k->k[2], sizeof(VkDrawIndirectCommand)); break;
    case 3:
        p_vkCmdDrawIndexedIndirect(c, bindirect.b, 4096, (uint32_t)k->k[2], sizeof(VkDrawIndexedIndirectCommand));
        break;
    }
}

static void b_dispatch(VkCommandBuffer c, const Case *k, uint32_t i)
{
    (void)i;
    if (k->k[1])
        p_vkCmdDispatchIndirect(c, bindirect.b, 8192);
    else
        p_vkCmdDispatch(c, (uint32_t)k->k[0], 1, 1);
}

static void b_seq(VkCommandBuffer c, const Case *k, uint32_t i)
{
    for (int j = 0; j < k->nsub; j++)
        k->sub[j]->body(c, k->sub[j], i);
}

/* clear then draw on rt[0], outside any pass. k[0]: 0 clear image + load, 1 load op clear, 2 clear attachments,
 * 3 load, 4 don't care, 5 load op clear with no draw */
static void b_cleardraw(VkCommandBuffer c, const Case *k, uint32_t i)
{
    int mode = k->k[0];
    if (mode == 0) {
        VkImageMemoryBarrier2 b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2,
                                   .srcStageMask = VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT,
                                   .srcAccessMask = VK_ACCESS_2_COLOR_ATTACHMENT_WRITE_BIT,
                                   .dstStageMask = VK_PIPELINE_STAGE_2_TRANSFER_BIT,
                                   .dstAccessMask = VK_ACCESS_2_TRANSFER_WRITE_BIT,
                                   .oldLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                   .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                   .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                   .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = rt[0].i,
                                   .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
        VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1,
                              .pImageMemoryBarriers = &b};
        p_vkCmdPipelineBarrier2(c, &d);
        VkClearColorValue v = {{(float)(i & 1), 0.2f, 0.3f, 1.0f}};
        VkImageSubresourceRange r = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
        p_vkCmdClearColorImage(c, rt[0].i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &v, 1, &r);
        b.srcStageMask = VK_PIPELINE_STAGE_2_TRANSFER_BIT;
        b.srcAccessMask = VK_ACCESS_2_TRANSFER_WRITE_BIT;
        b.dstStageMask = VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT;
        b.dstAccessMask = VK_ACCESS_2_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_2_COLOR_ATTACHMENT_READ_BIT;
        b.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        b.newLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        p_vkCmdPipelineBarrier2(c, &d);
    }
    VkAttachmentLoadOp lo = mode == 1 || mode == 5 ? VK_ATTACHMENT_LOAD_OP_CLEAR
                            : mode == 4            ? VK_ATTACHMENT_LOAD_OP_DONT_CARE
                                                   : VK_ATTACHMENT_LOAD_OP_LOAD;
    begin_rendering(c, 1, lo, VK_ATTACHMENT_STORE_OP_STORE, 1, VK_ATTACHMENT_LOAD_OP_LOAD,
                    VK_ATTACHMENT_STORE_OP_STORE);
    if (mode == 2) {
        VkClearAttachment a = {VK_IMAGE_ASPECT_COLOR_BIT, 0, {.color = {{(float)(i & 1), 0.2f, 0.3f, 1.0f}}}};
        VkClearRect r = {{{0, 0}, {1024, 1024}}, 0, 1};
        p_vkCmdClearAttachments(c, 1, &a, 1, &r);
    }
    if (mode != 5)
        p_vkCmdDraw(c, 3, 1, 0, 0);
    p_vkCmdEndRendering(c);
}

/* k[1] barriers in one call: k[2] 0 buffer barriers on disjoint 256 B ranges, 1 image layout changes on rt[0..] */
static VkBufferMemoryBarrier2 g_bb[16];
static VkImageMemoryBarrier2 g_ib[2][4];
static void b_multibar(VkCommandBuffer c, const Case *k, uint32_t i)
{
    VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO};
    if (k->k[2] == 0) {
        d.bufferMemoryBarrierCount = (uint32_t)k->k[1];
        d.pBufferMemoryBarriers = g_bb;
    } else {
        d.imageMemoryBarrierCount = (uint32_t)k->k[1];
        d.pImageMemoryBarriers = g_ib[i & 1];
    }
    p_vkCmdPipelineBarrier2(c, &d);
}
static void t_multibar(VkCommandBuffer c, const Case *k, uint32_t n)
{
    if (k->k[2] == 1 && (n & 1)) {
        VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = (uint32_t)k->k[1],
                              .pImageMemoryBarriers = g_ib[1]};
        p_vkCmdPipelineBarrier2(c, &d);
    }
}

/* ---- measurement ---- */
static int cmpd(const void *a, const void *b)
{
    double x = *(const double *)a, y = *(const double *)b;
    return x < y ? -1 : x > y;
}
static double pct(const double *s, int n, double p)
{
    double x = p * (n - 1);
    int i = (int)x;
    if (i >= n - 1)
        return s[n - 1];
    return s[i] + (s[i + 1] - s[i]) * (x - i);
}
static void row(const Case *c, const char *metric, uint32_t n, double *v, int nv)
{
    qsort(v, (size_t)nv, sizeof *v, cmpd);
    VkcRow r = {c->cmd, c->var, c->pipe, metric, c->size, n, pct(v, nv, 0.5), pct(v, nv, 0.05), pct(v, nv, 0.95),
                1, nv};
    out.row(out.ctx, &r);
}

static void submit_wait(VkCommandBuffer c)
{
    VkSubmitInfo si = {VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &c};
    CK(p_vkQueueSubmit(queue, 1, &si, fence));
    CK(p_vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX));
    CK(p_vkResetFences(dev, 1, &fence));
}

static void begin_cb(void)
{
    CK(p_vkResetCommandBuffer(cb, 0));
    VkCommandBufferBeginInfo bi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
                                   .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    CK(p_vkBeginCommandBuffer(cb, &bi));
}

static void measure(const Case *c)
{
    const uint32_t *ns = vkc_ns;
    double gpu[VKC_RUNS_MAX], cpu[VKC_RUNS_MAX], tot[VKC_RUNS_MAX], prev_tot = -1;
    uint32_t prev_n = 0;
    fprintf(stderr, "%-34s %-48s %s\n", c->cmd, c->var, c->pipe);
    for (size_t ni = 0; ni < COUNT(vkc_ns) && ns[ni] <= opt.nmax; ni++) {
        uint32_t n = ns[ni];
        int k = 0;
        double walls = 0; /* the longest submit and wait of this N, by the CPU's clock */
        for (int r = 0; r <= opt.runs; r++) {
            begin_cb();
            p_vkCmdResetQueryPool(cb, qp, 0, 4);
            c->setup(cb, c);
            p_vkCmdWriteTimestamp2(cb, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, qp, 0);
            p_vkCmdWriteTimestamp2(cb, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, qp, 1);
            p_vkCmdWriteTimestamp2(cb, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, qp, 2);
            double t0 = now_ns();
            for (uint32_t i = 0; i < n; i++)
                c->body(cb, c, i);
            double t1 = now_ns();
            p_vkCmdWriteTimestamp2(cb, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, qp, 3);
            c->teardown(cb, c, n);
            CK(p_vkEndCommandBuffer(cb));
            double w0 = now_ns();
            submit_wait(cb);
            double wall = now_ns() - w0;
            if (wall > walls)
                walls = wall;
            uint64_t t[4];
            CK(p_vkGetQueryPoolResults(dev, qp, 0, 4, sizeof t, t, 8,
                                       VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WAIT_BIT));
            if (r == 0)
                continue; /* warm-up */
            double g = ((double)(t[3] - t[2]) - (double)(t[1] - t[0])) * ts_period;
            tot[k] = g;
            gpu[k] = g / n;
            cpu[k] = (t1 - t0) / n;
            k++;
        }
        row(c, "gpu", n, gpu, k);
        row(c, "cpu_record", n, cpu, k);
        qsort(tot, (size_t)k, sizeof *tot, cmpd);
        double med = pct(tot, k, 0.5);
        if (prev_tot >= 0) {
            VkcRow sr = {c->cmd, c->var, c->pipe, "gpu_slope", c->size, n, (med - prev_tot) / (double)(n - prev_n),
                         0, 0, 0, k};
            out.row(out.ctx, &sr);
        }
        prev_tot = med;
        prev_n = n;
        /* keep one submit under VKC_SUBMIT_MAX_NS, by the timestamps and by the CPU's clock: on a tiling GPU (a
         * phone's) the timestamps around draws in a render pass leave out most of their time, and a submit that
         * outlives the GPU's watchdog loses the device */
        double longest = med > walls ? med : walls;
        if (ni + 1 < COUNT(vkc_ns) && longest * ((double)ns[ni + 1] / n) > VKC_SUBMIT_MAX_NS)
            break;
    }
}

/* ---- CPU-only cases ---- */
static VkCommandBuffer cbs_empty[64], cbs_fill[64];
static VkSemaphore tsem;
static uint64_t tval;

static void cpu_row(const char *cmd, const char *var, uint32_t n, double *v, int nv)
{
    Case c = {0};
    snprintf(c.cmd, sizeof c.cmd, "%s", cmd);
    snprintf(c.var, sizeof c.var, "%s", var);
    row(&c, "cpu", n, v, nv);
}
static uint64_t fnv_str(uint64_t h, const char *s);
static uint64_t cpu_fingerprint;
static void (*list_line)(void *ctx, const char *line);
static void *list_ctx;

static int counting; /* missing_read(), with listing: the CPU cases are counted against the folder, never run */
static void missing_count_cpu(const char *cmd, const char *var);
static int missing_case(const char *cmd, const char *var, const char *pipe, int cpu);

/* run the CPU case CMD VAR? Under vkc_list() it is named (and fingerprinted), under missing_read() counted, never
 * run; with --missing-from only where the folder lacks it */
static int want(const char *cmd, const char *var)
{
    if (counting) {
        missing_count_cpu(cmd, var);
        return 0;
    }
    if (listing) {
        cpu_fingerprint = fnv_str(fnv_str(cpu_fingerprint, cmd), var);
        if (list_line) {
            char l[256];
            snprintf(l, sizeof l, "cpu | %s | %s", cmd, var);
            list_line(list_ctx, l);
        }
        return 0;
    }
    if (opt.only && !strstr(cmd, opt.only) && !strstr(var, opt.only))
        return 0;
    return !opt.missing_from || missing_case(cmd, var, "", 1);
}

static void cpu_cases(void)
{
    double v[VKC_RUNS_MAX];
    const int ITER = VKC_CPU_ITER;
    static const uint32_t ks[] = {1, 2, 4, 8, 16, 32, 64};
    for (int sub2 = 0; sub2 < 2; sub2++)
        for (int fill = 0; fill < 2; fill++)
            for (size_t ki = 0; ki < COUNT(ks); ki++) {
                const char *cmd = sub2 ? "vkQueueSubmit2" : "vkQueueSubmit";
                char var[64];
                snprintf(var, sizeof var, "%u command buffers %s", ks[ki], fill ? "fill64" : "empty");
                if (!want(cmd, var))
                    continue;
                fprintf(stderr, "%-34s %s\n", cmd, var);
                for (int r = 0; r <= opt.runs; r++) {
                    double sum = 0;
                    for (int it = 0; it < ITER; it++) {
                        VkCommandBufferSubmitInfo ci[64];
                        for (uint32_t j = 0; j < ks[ki]; j++)
                            ci[j] = (VkCommandBufferSubmitInfo){VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO,
                                                                .commandBuffer =
                                                                    fill ? cbs_fill[j] : cbs_empty[j]};
                        VkSubmitInfo si = {VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = ks[ki],
                                           .pCommandBuffers = fill ? cbs_fill : cbs_empty};
                        VkSubmitInfo2 s2 = {VK_STRUCTURE_TYPE_SUBMIT_INFO_2, .commandBufferInfoCount = ks[ki],
                                            .pCommandBufferInfos = ci};
                        double t0 = now_ns();
                        if (sub2)
                            CK(p_vkQueueSubmit2(queue, 1, &s2, fence));
                        else
                            CK(p_vkQueueSubmit(queue, 1, &si, fence));
                        double t1 = now_ns();
                        sum += t1 - t0;
                        CK(p_vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX));
                        CK(p_vkResetFences(dev, 1, &fence));
                    }
                    if (r)
                        v[r - 1] = sum / ITER;
                }
                cpu_row(cmd, var, ks[ki], v, opt.runs);
            }

    /* a submit that signals a timeline semaphore */
    if (want("vkQueueSubmit2", "1 command buffer empty, timeline signal")) {
        for (int r = 0; r <= opt.runs; r++) {
            double sum = 0;
            for (int it = 0; it < ITER; it++) {
                VkCommandBufferSubmitInfo ci = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO,
                                                .commandBuffer = cbs_empty[0]};
                VkSemaphoreSubmitInfo ss = {VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO, .semaphore = tsem,
                                            .value = ++tval, .stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT};
                VkSubmitInfo2 s2 = {VK_STRUCTURE_TYPE_SUBMIT_INFO_2, .commandBufferInfoCount = 1,
                                    .pCommandBufferInfos = &ci, .signalSemaphoreInfoCount = 1,
                                    .pSignalSemaphoreInfos = &ss};
                double t0 = now_ns();
                CK(p_vkQueueSubmit2(queue, 1, &s2, VK_NULL_HANDLE));
                sum += now_ns() - t0;
                VkSemaphoreWaitInfo wi = {VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO, .semaphoreCount = 1,
                                          .pSemaphores = &tsem, .pValues = &tval};
                CK(p_vkWaitSemaphores(dev, &wi, UINT64_MAX));
            }
            if (r)
                v[r - 1] = sum / ITER;
        }
        cpu_row("vkQueueSubmit2", "1 command buffer empty, timeline signal", 1, v, opt.runs);
    }

    /* fences and semaphores: calls that do not block, timed in batches of 1000 */
    const int B = VKC_CPU_BATCH;
#define BATCH(cmd, var, call)                                                                                  \
    if (want(cmd, var)) {                                                                                      \
        for (int r = 0; r <= opt.runs; r++) {                                                                  \
            double t0 = now_ns();                                                                              \
            for (int it = 0; it < B; it++) {                                                                   \
                call;                                                                                          \
            }                                                                                                  \
            if (r)                                                                                             \
                v[r - 1] = (now_ns() - t0) / B;                                                                \
        }                                                                                                      \
        cpu_row(cmd, var, 1, v, opt.runs);                                                                     \
    }
    VkFenceCreateInfo fi = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, .flags = VK_FENCE_CREATE_SIGNALED_BIT};
    VkFence sf = VK_NULL_HANDLE;
    if (!listing)
        CK(p_vkCreateFence(dev, &fi, NULL, &sf));
    BATCH("vkWaitForFences", "signaled fence", p_vkWaitForFences(dev, 1, &sf, VK_TRUE, UINT64_MAX));
    BATCH("vkGetFenceStatus", "signaled fence", p_vkGetFenceStatus(dev, sf));
    BATCH("vkResetFences", "unsignaled fence", p_vkResetFences(dev, 1, &fence));
    {
        uint64_t cur;
        BATCH("vkGetSemaphoreCounterValue", "timeline", p_vkGetSemaphoreCounterValue(dev, tsem, &cur));
        VkSemaphoreWaitInfo wi = {VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO, .semaphoreCount = 1, .pSemaphores = &tsem,
                                  .pValues = &tval};
        BATCH("vkWaitSemaphores", "value reached", p_vkWaitSemaphores(dev, &wi, UINT64_MAX));
        VkSemaphoreSignalInfo si = {VK_STRUCTURE_TYPE_SEMAPHORE_SIGNAL_INFO, .semaphore = tsem};
        BATCH("vkSignalSemaphore", "host signal", (si.value = ++tval, p_vkSignalSemaphore(dev, &si)));
    }
    if (!listing)
        p_vkDestroyFence(dev, sf, NULL);

    /* round trips: submit an empty command buffer, then wait for it on the CPU */
    for (int mode = 0; mode < 3; mode++) {
        static const char *cmd[3] = {"vkWaitForFences", "vkWaitSemaphores", "vkQueueWaitIdle"};
        if (!want(cmd[mode], "submit+wait round trip"))
            continue;
        for (int r = 0; r <= opt.runs; r++) {
            double sum = 0, wsum = 0;
            for (int it = 0; it < ITER; it++) {
                VkCommandBufferSubmitInfo ci = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO,
                                                .commandBuffer = cbs_empty[0]};
                VkSemaphoreSubmitInfo ss = {VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO, .semaphore = tsem,
                                            .value = ++tval, .stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT};
                VkSubmitInfo2 s2 = {VK_STRUCTURE_TYPE_SUBMIT_INFO_2, .commandBufferInfoCount = 1,
                                    .pCommandBufferInfos = &ci, .signalSemaphoreInfoCount = 1,
                                    .pSignalSemaphoreInfos = &ss};
                double t0 = now_ns();
                CK(p_vkQueueSubmit2(queue, 1, &s2, mode == 0 ? fence : VK_NULL_HANDLE));
                double t1 = now_ns();
                if (mode == 0) {
                    CK(p_vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX));
                } else if (mode == 1) {
                    VkSemaphoreWaitInfo wi = {VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO, .semaphoreCount = 1,
                                              .pSemaphores = &tsem, .pValues = &tval};
                    CK(p_vkWaitSemaphores(dev, &wi, UINT64_MAX));
                } else
                    CK(p_vkQueueWaitIdle(queue));
                double t2 = now_ns();
                if (mode == 0)
                    CK(p_vkResetFences(dev, 1, &fence));
                sum += t2 - t0;
                wsum += t2 - t1;
            }
            if (r)
                v[r - 1] = sum / ITER;
            (void)wsum;
        }
        cpu_row(cmd[mode], "submit+wait round trip", 1, v, opt.runs);
    }
}

/* ---- setup of the device ---- */
static int has_ext(const VkExtensionProperties *e, uint32_t n, const char *name)
{
    for (uint32_t i = 0; i < n; i++)
        if (!strcmp(e[i].extensionName, name))
            return 1;
    return 0;
}

static VkShaderModule mkshader(const uint32_t *code, size_t bytes)
{
    VkShaderModuleCreateInfo ci = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = bytes, .pCode = code};
    VkShaderModule m;
    CK(p_vkCreateShaderModule(dev, &ci, NULL, &m));
    return m;
}

static VkPipeline mk_gfx(VkShaderModule f, int blend, int depth, int dyn, VkPipelineLayout lay,
                         VkPipelineCreateFlags flags)
{
    VkPipelineShaderStageCreateInfo st[2] = {
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = vs,
         .pName = "main"},
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = f,
         .pName = "main"}};
    VkPipelineVertexInputStateCreateInfo vi = {VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    VkPipelineInputAssemblyStateCreateInfo ia = {VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
                                                 .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};
    VkPipelineViewportStateCreateInfo vp = {VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
                                            .viewportCount = 1, .scissorCount = 1};
    VkPipelineRasterizationStateCreateInfo rs = {VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
                                                 .polygonMode = VK_POLYGON_MODE_FILL,
                                                 .cullMode = VK_CULL_MODE_NONE,
                                                 .frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE, .lineWidth = 1};
    VkPipelineMultisampleStateCreateInfo ms = {VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
                                               .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT};
    VkPipelineDepthStencilStateCreateInfo dss = {VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
                                                 .depthTestEnable = (VkBool32)depth,
                                                 .depthWriteEnable = (VkBool32)depth,
                                                 .depthCompareOp = VK_COMPARE_OP_LESS_OR_EQUAL};
    VkPipelineColorBlendAttachmentState ba = {(VkBool32)blend,
                                              VK_BLEND_FACTOR_SRC_ALPHA,
                                              VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
                                              VK_BLEND_OP_ADD,
                                              VK_BLEND_FACTOR_ONE,
                                              VK_BLEND_FACTOR_ZERO,
                                              VK_BLEND_OP_ADD,
                                              0xf};
    VkPipelineColorBlendStateCreateInfo cbs = {VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
                                               .attachmentCount = 1, .pAttachments = &ba};
    VkDynamicState dy[16];
    uint32_t nd = 0;
    dy[nd++] = VK_DYNAMIC_STATE_VIEWPORT;
    dy[nd++] = VK_DYNAMIC_STATE_SCISSOR;
    if (dyn) {
        dy[nd++] = VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE;
        dy[nd++] = VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE;
        dy[nd++] = VK_DYNAMIC_STATE_DEPTH_COMPARE_OP;
        dy[nd++] = VK_DYNAMIC_STATE_CULL_MODE;
        dy[nd++] = VK_DYNAMIC_STATE_FRONT_FACE;
        dy[nd++] = VK_DYNAMIC_STATE_STENCIL_REFERENCE;
        dy[nd++] = VK_DYNAMIC_STATE_BLEND_CONSTANTS;
        dy[nd++] = VK_DYNAMIC_STATE_DEPTH_BIAS;
        dy[nd++] = VK_DYNAMIC_STATE_DEPTH_BIAS_ENABLE;
        if (has_eds3_blend)
            dy[nd++] = VK_DYNAMIC_STATE_COLOR_BLEND_ENABLE_EXT;
        if (has_eds3_mask)
            dy[nd++] = VK_DYNAMIC_STATE_COLOR_WRITE_MASK_EXT;
    }
    VkPipelineDynamicStateCreateInfo dsi = {VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
                                            .dynamicStateCount = nd, .pDynamicStates = dy};
    VkFormat cf = RGBA8;
    VkPipelineRenderingCreateInfo ri = {VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO,
                                        .colorAttachmentCount = 1, .pColorAttachmentFormats = &cf,
                                        .depthAttachmentFormat = D32};
    VkGraphicsPipelineCreateInfo gi = {VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .pNext = &ri,
                                       .flags = flags, .stageCount = 2, .pStages = st, .pVertexInputState = &vi,
                                       .pInputAssemblyState = &ia, .pViewportState = &vp,
                                       .pRasterizationState = &rs, .pMultisampleState = &ms,
                                       .pDepthStencilState = &dss, .pColorBlendState = &cbs,
                                       .pDynamicState = &dsi, .layout = lay};
    VkPipeline p;
    CK(p_vkCreateGraphicsPipelines(dev, VK_NULL_HANDLE, 1, &gi, NULL, &p));
    return p;
}

static VkPipeline mk_comp(VkShaderModule m)
{
    VkComputePipelineCreateInfo ci = {VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
                                      .stage = {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                                                .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = m, .pName = "main"},
                                      .layout = PL};
    VkPipeline p;
    CK(p_vkCreateComputePipelines(dev, VK_NULL_HANDLE, 1, &ci, NULL, &p));
    return p;
}

static VkDescriptorSetLayout mk_dsl(const VkDescriptorSetLayoutBinding *b, uint32_t n,
                                    VkDescriptorSetLayoutCreateFlags flags)
{
    VkDescriptorSetLayoutCreateInfo ci = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .flags = flags,
                                          .bindingCount = n, .pBindings = b};
    VkDescriptorSetLayout l;
    CK(p_vkCreateDescriptorSetLayout(dev, &ci, NULL, &l));
    return l;
}
static VkPipelineLayout mk_pl(const VkDescriptorSetLayout *s, uint32_t n)
{
    VkPushConstantRange pr = {VK_SHADER_STAGE_ALL, 0, 128};
    VkPipelineLayoutCreateInfo ci = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = n,
                                     .pSetLayouts = s, .pushConstantRangeCount = 1, .pPushConstantRanges = &pr};
    VkPipelineLayout l;
    CK(p_vkCreatePipelineLayout(dev, &ci, NULL, &l));
    return l;
}

static void img_layout(VkCommandBuffer c, Img *im, VkImageLayout to)
{
    VkImageMemoryBarrier2 b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2,
                               .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                               .srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT,
                               .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                               .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT,
                               .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED, .newLayout = to,
                               .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                               .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = im->i,
                               .subresourceRange = {im->asp, 0, 1, 0, 1}};
    VkDependencyInfo d = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1,
                          .pImageMemoryBarriers = &b};
    p_vkCmdPipelineBarrier2(c, &d);
}

static void write_sets(VkDescriptorSet s)
{
    VkDescriptorBufferInfo ub = {bubo.b, 0, 256}, sb = {bcomp.b, 0, VK_WHOLE_SIZE};
    VkDescriptorImageInfo ii = {samp, tex.v, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
    VkWriteDescriptorSet w[3] = {
        {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = s, .dstBinding = 0, .descriptorCount = 1,
         .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .pBufferInfo = &ub},
        {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = s, .dstBinding = 1, .descriptorCount = 1,
         .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .pBufferInfo = &sb},
        {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = s, .dstBinding = 2, .descriptorCount = 1,
         .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = &ii}};
    p_vkUpdateDescriptorSets(dev, 3, w, 0, NULL);
}

/* a line of device.txt: a value that runs over lines (a driverInfo) is put on this one, its lines joined by "; " */
/* device.txt's lines kept back, each with its terminating 0: a --missing-from run's run: line says how many cases it
 * measures, which only the open device tells, and it goes before the device's lines (missing_release) */
static char *held;
static size_t held_len, held_cap;
static int holding;
/* this run's ids:, driver: and driver-library: values as device.txt has them: a --missing-from run compares its
 * folder's with them */
static char now_ids[512], now_driver[512], now_lib[1024];

static void dev_line(const char *fmt, ...)
{
    char l[1024], one[1024];
    size_t o = 0;
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(l, sizeof l, fmt, ap);
    va_end(ap);
    for (const char *c = l; *c && o + 3 < sizeof one; c++) {
        if (*c == '\n' || *c == '\r') {
            while (o && one[o - 1] == ' ')
                o--;
            if (o && one[o - 1] != ' ' && c[1] && c[1] != '\n' && c[1] != '\r') {
                one[o++] = ';';
                one[o++] = ' ';
            }
        } else
            one[o++] = *c;
    }
    one[o] = 0;
    if (!strncmp(one, "ids: ", 5))
        snprintf(now_ids, sizeof now_ids, "%s", one + 5);
    else if (!strncmp(one, "driver: ", 8))
        snprintf(now_driver, sizeof now_driver, "%s", one + 8);
    else if (!strncmp(one, "driver-library: ", 16))
        snprintf(now_lib, sizeof now_lib, "%s", one + 16);
    if (holding) {
        size_t n = o + 1;
        if (held_len + n > held_cap) {
            char *more = realloc(held, held_cap = 2 * (held_len + n));
            if (!more) {
                fprintf(stderr, "vkcost: no memory for %zu bytes of device.txt's lines\n", held_cap);
                exit(1);
            }
            held = more;
        }
        memcpy(held + held_len, one, n);
        held_len += n;
        return;
    }
    out.device(out.ctx, one);
}

static const char *devtype_name(VkPhysicalDeviceType t)
{
    switch (t) {
    case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU:
        return "integrated";
    case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU:
        return "discrete";
    case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU:
        return "virtual";
    case VK_PHYSICAL_DEVICE_TYPE_CPU:
        return "cpu";
    default:
        return "other";
    }
}

/* the short name of a VkDriverId, for device.txt's driver-id: line and the results folder of a driver
 * (results/README.md); by its number, so that an older header still names the newer ones */
static const char *driver_short(int id)
{
    static const char *const names[] = {
        NULL,          "amd",        "amdvlk",     "radv",         "nvidia",  "intel",       "anv",   "imagination",
        "qualcomm",    "arm",        "swiftshader", "ggp",         "broadcom", "llvmpipe",   "moltenvk", "coreavi",
        "juice",       "verisilicon", "turnip",    "v3dv",         "panvk",   "samsung",     "venus", "dozen",
        "nvk",         "powervr",    "honeykrisp", "vulkansc-emu", "kosmickrisp", "gfxstream", "apesoft"};
    return id > 0 && id < (int)COUNT(names) ? names[id] : NULL;
}

/* REV: the PCI revision in a Windows PNP device id of VENDOR and DEVICE, "PCI\\VEN_10DE&DEV_2684&SUBSYS_167C10DE&REV_A1\\..."
 * -> 1 with rev "0xa1"; 0 for an id of another device or with no REV_ */
#if defined(_WIN32) || defined(VKCOST_TEST)
static int pnp_revision(const char *id, unsigned vendor, unsigned device, char *rev, size_t n)
{
    char want[32];
    snprintf(want, sizeof want, "VEN_%04X&DEV_%04X", vendor, device);
    const char *at = strstr(id, want), *r = strstr(id, "&REV_");
    if (!at || !r || !r[5] || !r[6])
        return 0;
    unsigned v;
    char c[3] = {r[5], r[6], 0};
    if (sscanf(c, "%2x", &v) != 1)
        return 0;
    snprintf(rev, n, "0x%02x", v);
    return 1;
}
#endif

/* REV: the PCI revision of the device at ADDR (domain:bus:device.function, "" for unknown), as Linux's sysfs
 * gives it ("0xc5"); "unknown" and why elsewhere. Of one deviceID it tells the products apart (libdrm's
 * amdgpu.ids: 1002:73df is an RX 6750 XT at 0xc0, an RX 6700 XT at 0xc1 or 0xc5, an RX 6700 at 0xdf ...) */
static void pci_revision(const char *addr, unsigned vendor, unsigned device, char *rev, size_t n)
{
#ifdef _WIN32
    /* Windows: the PNP id of the display device of VENDOR and DEVICE (SetupAPI) */
    (void)addr;
    snprintf(rev, n, "unknown (no display device of VEN_%04X&DEV_%04X with a REV_ in its PNP id)", vendor, device);
    HDEVINFO set = SetupDiGetClassDevsA(&GUID_DEVCLASS_DISPLAY, NULL, NULL, DIGCF_PRESENT);
    if (set == INVALID_HANDLE_VALUE)
        return;
    SP_DEVINFO_DATA d = {sizeof d};
    char id[512];
    for (DWORD i = 0; SetupDiEnumDeviceInfo(set, i, &d); i++)
        if (SetupDiGetDeviceInstanceIdA(set, &d, id, sizeof id, NULL) && pnp_revision(id, vendor, device, rev, n))
            break;
    SetupDiDestroyDeviceInfoList(set);
    return;
#else
    (void)vendor;
    (void)device;
#endif
    snprintf(rev, n, "unknown (%s)", *addr ? "no sysfs here" : "no PCI address");
#ifdef __linux__
    char path[96];
    snprintf(path, sizeof path, "/sys/bus/pci/devices/%s/revision", addr);
    FILE *f = *addr ? fopen(path, "r") : NULL;
    if (f) {
        char v[16];
        if (fgets(v, sizeof v, f)) {
            v[strcspn(v, "\n")] = 0;
            snprintf(rev, n, "%s", v);
        } else
            snprintf(rev, n, "unknown (%s is empty)", path);
        fclose(f);
    } else if (*addr)
        snprintf(rev, n, "unknown (no %s)", path);
#endif
}

/* the Android device: what names a phone where a PCI revision would name a card */
static void android_words(char *w, size_t n)
{
#ifdef __ANDROID__
    static const char *const keys[] = {"ro.product.marketname", "ro.product.vendor.marketname", "ro.product.model",
                                       "ro.board.platform",     "ro.soc.manufacturer",          "ro.soc.model",
                                       "ro.build.version.release", "ro.build.id"};
    char v[8][PROP_VALUE_MAX];
    for (int i = 0; i < 8; i++)
        if (__system_property_get(keys[i], v[i]) <= 0)
            snprintf(v[i], sizeof v[i], "(none)");
    /* the name the phone is sold under, where it says one ("POCO M3"), and which property said it; else its model */
    int named = strcmp(v[0], "(none)") ? 0 : strcmp(v[1], "(none)") ? 1 : -1;
    if (named >= 0)
        snprintf(w, n, "%s (%s), model %s (ro.product.model)", v[named], keys[named], v[2]);
    else
        snprintf(w, n, "%s (ro.product.model)", v[2]);
    size_t l = strlen(w);
    snprintf(w + l, n - l, ", platform %s (ro.board.platform), soc %s %s (ro.soc.manufacturer, ro.soc.model), "
             "Android %s, build %s", v[3], v[4], v[5], v[6], v[7]);
#else
    (void)n;
    *w = 0;
#endif
}

/* the system: "Linux 6.18.60-gentoo-dist-bin x86_64" */
static void os_words(char *w, size_t n)
{
#ifdef _WIN32
    /* RtlGetVersion, which GetVersionEx's compatibility shims do not change */
    typedef LONG(WINAPI * RtlGetVersionFn)(OSVERSIONINFOW *);
    OSVERSIONINFOW v = {sizeof v};
    FARPROC p = GetProcAddress(GetModuleHandleA("ntdll.dll"), "RtlGetVersion");
    RtlGetVersionFn get;
    memcpy(&get, &p, sizeof p);
    if (p && get(&v) == 0)
        snprintf(w, n, "Windows %lu.%lu.%lu", (unsigned long)v.dwMajorVersion, (unsigned long)v.dwMinorVersion,
                 (unsigned long)v.dwBuildNumber);
    else
        snprintf(w, n, "Windows (RtlGetVersion not found)");
#else
    struct utsname u;
    if (uname(&u) == 0)
        snprintf(w, n, "%s %s %s", u.sysname, u.release, u.machine);
    else
        snprintf(w, n, "unknown (uname failed)");
#endif
}

#if !defined(_WIN32) || defined(VKCOST_TEST)
/* SHA-256 (FIPS 180-4) of the file at PATH into HEX (65 bytes) -> 1, or 0 when it cannot be read */
static int sha256_file(const char *path, char *hex)
{
    static const uint32_t k[64] = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98,
        0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
        0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8,
        0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
        0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819,
        0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
        0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2};
    uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    FILE *f = fopen(path, "rb");
    if (!f)
        return 0;
    unsigned char b[128];
    uint64_t total = 0;
    size_t got;
    int last = 0;
#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
    while (!last) {
        got = fread(b, 1, 64, f);
        total += got;
        size_t blocks = 1;
        if (got < 64) { /* the end: 0x80, zeros, the length in bits, in one block or two */
            memset(b + got, 0, sizeof b - got);
            b[got] = 0x80;
            blocks = got < 56 ? 1 : 2;
            uint64_t bits = total * 8;
            for (int i = 0; i < 8; i++)
                b[blocks * 64 - 1 - i] = (unsigned char)(bits >> (8 * i));
            last = 1;
        }
        for (size_t blk = 0; blk < blocks; blk++) {
            uint32_t w[64], a[8];
            for (int i = 0; i < 16; i++)
                w[i] = (uint32_t)b[blk * 64 + 4 * i] << 24 | (uint32_t)b[blk * 64 + 4 * i + 1] << 16 |
                       (uint32_t)b[blk * 64 + 4 * i + 2] << 8 | b[blk * 64 + 4 * i + 3];
            for (int i = 16; i < 64; i++)
                w[i] = w[i - 16] + (ROR(w[i - 15], 7) ^ ROR(w[i - 15], 18) ^ (w[i - 15] >> 3)) + w[i - 7] +
                       (ROR(w[i - 2], 17) ^ ROR(w[i - 2], 19) ^ (w[i - 2] >> 10));
            memcpy(a, h, sizeof a);
            for (int i = 0; i < 64; i++) {
                uint32_t t1 = a[7] + (ROR(a[4], 6) ^ ROR(a[4], 11) ^ ROR(a[4], 25)) + ((a[4] & a[5]) ^ (~a[4] & a[6])) +
                              k[i] + w[i];
                uint32_t t2 = (ROR(a[0], 2) ^ ROR(a[0], 13) ^ ROR(a[0], 22)) + ((a[0] & a[1]) ^ (a[0] & a[2]) ^ (a[1] & a[2]));
                memmove(a + 1, a, 7 * sizeof *a);
                a[4] += t1;
                a[0] = t1 + t2;
            }
            for (int i = 0; i < 8; i++)
                h[i] += a[i];
        }
    }
#undef ROR
    int bad = ferror(f);
    fclose(f);
    for (int i = 0; i < 8; i++)
        snprintf(hex + 8 * i, 9, "%08x", h[i]);
    return !bad;
}
#endif

/* the driver's vkGetInstanceProcAddr: the system loader's, or opt.driver's own -> 1; 0 with why said */
static int load_driver(void)
{
    if (!opt.driver) {
        gipa = vkGetInstanceProcAddr;
        return 1;
    }
#ifdef _WIN32
    fprintf(stderr, "vkcost: --driver %s: loading a driver library is for Linux and Android (dlopen)\n", opt.driver);
    return 0;
#else
    char hex[65];
    if (!sha256_file(opt.driver, hex)) {
        fprintf(stderr, "vkcost: --driver %s cannot be read: %s\n", opt.driver, strerror(errno));
        return 0;
    }
    void *lib = dlopen(opt.driver, RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        fprintf(stderr, "vkcost: --driver %s does not load: %s\n", opt.driver, dlerror());
        return 0;
    }
    /* an ICD agrees its interface version with the loader first; here vkcost is the loader */
    typedef VkResult (*Negotiate)(uint32_t *);
    void *sym = dlsym(lib, "vk_icdNegotiateLoaderICDInterfaceVersion");
    uint32_t version = 0;
    if (sym) {
        Negotiate negotiate;
        memcpy(&negotiate, &sym, sizeof sym);
        version = 5;
        if (negotiate(&version) != VK_SUCCESS) {
            fprintf(stderr, "vkcost: --driver %s refuses ICD interface version 5\n", opt.driver);
            return 0;
        }
    }
    const char *entry = "vk_icdGetInstanceProcAddr";
    if (!(sym = dlsym(lib, entry)))
        sym = dlsym(lib, entry = "vkGetInstanceProcAddr");
    if (sym) {
        memcpy(&gipa, &sym, sizeof sym);
        dev_line("driver-library: %s (sha256 %s, %s, ICD interface %u)", opt.driver, hex, entry, version);
        return 1;
    }
    /* an Android driver is a HAL module (hardware/libhardware's hardware.h and hwvulkan.h): its HMI symbol, whose
     * open("vk0") gives the device with the driver's vkGetInstanceProcAddr */
    struct hw_module;
    struct hw_device {
        uint32_t tag, version;
        struct hw_module *module;
        uintptr_t reserved[12];
        int (*close)(struct hw_device *);
    };
    struct hw_methods {
        int (*open)(const struct hw_module *, const char *, struct hw_device **);
    };
    struct hw_module {
        uint32_t tag;
        uint16_t module_api_version, hal_api_version;
        const char *id, *name, *author;
        struct hw_methods *methods;
        void *dso;
        uintptr_t reserved[32 - 7];
    };
    struct hwvulkan_device {
        struct hw_device common;
        PFN_vkEnumerateInstanceExtensionProperties EnumerateInstanceExtensionProperties;
        PFN_vkCreateInstance CreateInstance;
        PFN_vkGetInstanceProcAddr GetInstanceProcAddr;
    };
    struct hw_module *hmi = dlsym(lib, "HMI");
    struct hw_device *hd = NULL;
    if (!hmi) {
        fprintf(stderr, "vkcost: --driver %s exports none of vk_icdGetInstanceProcAddr, vkGetInstanceProcAddr and HMI (an "
                        "Android Vulkan HAL module)\n", opt.driver);
        return 0;
    }
    if (!hmi->methods || !hmi->methods->open || hmi->methods->open(hmi, "vk0", &hd) != 0 || !hd) {
        fprintf(stderr, "vkcost: --driver %s: its HAL module (HMI, id %s) does not open vk0\n", opt.driver,
                hmi->id ? hmi->id : "(none)");
        return 0;
    }
    gipa = ((struct hwvulkan_device *)hd)->GetInstanceProcAddr;
    hal_create_instance = ((struct hwvulkan_device *)hd)->CreateInstance;
    dev_line("driver-library: %s (sha256 %s, HMI, Android HAL module %s %s, vk0)", opt.driver, hex,
             hmi->id ? hmi->id : "(no id)", hmi->name ? hmi->name : "(no name)");
    return 1;
#endif
}

static void init(void)
{
    const int validate = opt.validate;
    VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO, .pApplicationName = "vkcost",
                             .apiVersion = VK_API_VERSION_1_3};
    const char *layer = "VK_LAYER_KHRONOS_validation";
    VkInstanceCreateInfo ici = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app,
                                .enabledLayerCount = validate ? 1u : 0u, .ppEnabledLayerNames = &layer};
    p_vkCreateInstance = (PFN_vkCreateInstance)gipa(NULL, "vkCreateInstance");
    if (!p_vkCreateInstance)
        p_vkCreateInstance = hal_create_instance;
    if (!p_vkCreateInstance) {
        fprintf(stderr, "vkcost: the driver gives no vkCreateInstance\n");
        exit(1);
    }
    CK(p_vkCreateInstance(&ici, NULL, &inst));
#define LOADINST(n)                                                                                            \
    if (!(p_##n = (PFN_##n)gipa(inst, #n))) {                                                                  \
        fprintf(stderr, "vkcost: the driver gives no %s\n", #n);                                               \
        exit(1);                                                                                               \
    }
    INSTFNS(LOADINST)
    uint32_t n = 0;
    CK(p_vkEnumeratePhysicalDevices(inst, &n, NULL));
    VkPhysicalDevice pds[8];
    if (n > 8)
        n = 8;
    CK(p_vkEnumeratePhysicalDevices(inst, &n, pds));
    pd = pds[0];
    for (uint32_t i = 0; i < n; i++) {
        p_vkGetPhysicalDeviceProperties(pds[i], &props);
        if (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) {
            pd = pds[i];
            break;
        }
    }
    uint32_t ne = 0;
    p_vkEnumerateDeviceExtensionProperties(pd, NULL, &ne, NULL);
    VkExtensionProperties *ext = calloc(ne, sizeof *ext);
    p_vkEnumerateDeviceExtensionProperties(pd, NULL, &ne, ext);
    int e_eds3 = has_ext(ext, ne, VK_EXT_EXTENDED_DYNAMIC_STATE_3_EXTENSION_NAME);
    int e_eds2 = has_ext(ext, ne, VK_EXT_EXTENDED_DYNAMIC_STATE_2_EXTENSION_NAME);
    int e_db = has_ext(ext, ne, VK_EXT_DESCRIPTOR_BUFFER_EXTENSION_NAME);

    int e_pci = has_ext(ext, ne, VK_EXT_PCI_BUS_INFO_EXTENSION_NAME);

    VkPhysicalDeviceDriverProperties drv = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES};
    VkPhysicalDevicePCIBusInfoPropertiesEXT pcib = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PCI_BUS_INFO_PROPERTIES_EXT};
    VkPhysicalDeviceProperties2 p2 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &drv};
    void **ptail = &drv.pNext;
    if (e_db) {
        *ptail = &dbprops;
        ptail = &dbprops.pNext;
    }
    if (e_pci)
        *ptail = &pcib;
    p_vkGetPhysicalDeviceProperties2(pd, &p2);
    props = p2.properties;
    p_vkGetPhysicalDeviceMemoryProperties(pd, &memp);
    ts_period = props.limits.timestampPeriod;

    VkPhysicalDeviceExtendedDynamicState3FeaturesEXT eds3 = {
        VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTENDED_DYNAMIC_STATE_3_FEATURES_EXT};
    VkPhysicalDeviceDescriptorBufferFeaturesEXT dbf = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DESCRIPTOR_BUFFER_FEATURES_EXT};
    VkPhysicalDeviceExtendedDynamicState2FeaturesEXT eds2 = {
        VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTENDED_DYNAMIC_STATE_2_FEATURES_EXT};
    VkPhysicalDeviceVulkan13Features f13 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
    VkPhysicalDeviceVulkan12Features f12 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, .pNext = &f13};
    VkPhysicalDeviceFeatures2 f2 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &f12};
    void **ftail = &f13.pNext;
    if (e_eds3) {
        *ftail = &eds3;
        ftail = &eds3.pNext;
    }
    if (e_eds2) {
        *ftail = &eds2;
        ftail = &eds2.pNext;
    }
    if (e_db) {
        *ftail = &dbf;
        ftail = &dbf.pNext;
    }
    p_vkGetPhysicalDeviceFeatures2(pd, &f2);
    has_pushdesc = has_ext(ext, ne, VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME);
    has_eds3_blend = e_eds3 && eds3.extendedDynamicState3ColorBlendEnable;
    has_eds3_mask = e_eds3 && eds3.extendedDynamicState3ColorWriteMask;
    has_descbuf = e_db && dbf.descriptorBuffer;

    char addr[32] = "", rev[48];
    if (e_pci)
        snprintf(addr, sizeof addr, "%04x:%02x:%02x.%x", pcib.pciDomain, pcib.pciBus, pcib.pciDevice, pcib.pciFunction);
    pci_revision(addr, props.vendorID, props.deviceID, rev, sizeof rev);
    dev_line("device: %s", props.deviceName);
    dev_line("ids: vendorID 0x%04x, deviceID 0x%04x, revision %s, %s", props.vendorID, props.deviceID, rev,
             devtype_name(props.deviceType));
    dev_line("pci: %s", e_pci ? addr : "unknown (no VK_EXT_pci_bus_info)");
    dev_line("driver: %s %s (driverVersion 0x%08x)", drv.driverName, drv.driverInfo, props.driverVersion);
    if (driver_short(drv.driverID))
        dev_line("driver-id: %s (VkDriverId %d)", driver_short(drv.driverID), (int)drv.driverID);
    else
        dev_line("driver-id: driver%d (VkDriverId %d, a number this vkcost has no name for)", (int)drv.driverID,
                 (int)drv.driverID);
    dev_line("api: %u.%u.%u", VK_API_VERSION_MAJOR(props.apiVersion),
            VK_API_VERSION_MINOR(props.apiVersion), VK_API_VERSION_PATCH(props.apiVersion));
    dev_line("timestampPeriod: %g ns, timestampComputeAndGraphics %u", ts_period,
            props.limits.timestampComputeAndGraphics);
    dev_line("features: synchronization2 %u, dynamicRendering %u, extendedDynamicState (core 1.3) 1, "
             "extendedDynamicState2 %u, timelineSemaphore %u, bufferDeviceAddress %u",
            f13.synchronization2, f13.dynamicRendering, eds2.extendedDynamicState2, f12.timelineSemaphore,
            f12.bufferDeviceAddress);
    dev_line("VK_EXT_extended_dynamic_state3: %d (colorBlendEnable %u, colorWriteMask %u, "
             "colorBlendEquation %u, polygonMode %u, rasterizationSamples %u, depthClampEnable %u)",
            e_eds3, eds3.extendedDynamicState3ColorBlendEnable, eds3.extendedDynamicState3ColorWriteMask,
            eds3.extendedDynamicState3ColorBlendEquation, eds3.extendedDynamicState3PolygonMode,
            eds3.extendedDynamicState3RasterizationSamples, eds3.extendedDynamicState3DepthClampEnable);
    dev_line("VK_EXT_descriptor_buffer: %d (descriptorBuffer %u, uniformBufferDescriptorSize %zu, "
             "descriptorBufferOffsetAlignment %llu)",
            e_db, dbf.descriptorBuffer, dbprops.uniformBufferDescriptorSize,
            (unsigned long long)dbprops.descriptorBufferOffsetAlignment);
    dev_line("VK_KHR_push_descriptor: %d", has_pushdesc);
    dev_line("extensions (%u):", ne);
    for (uint32_t i = 0; i < ne; i++)
        dev_line("  %s %u", ext[i].extensionName, ext[i].specVersion);

    uint32_t nq = 0;
    p_vkGetPhysicalDeviceQueueFamilyProperties(pd, &nq, NULL);
    VkQueueFamilyProperties qfp[16];
    if (nq > 16)
        nq = 16;
    p_vkGetPhysicalDeviceQueueFamilyProperties(pd, &nq, qfp);
    for (qfam = 0; qfam < nq; qfam++)
        if ((qfp[qfam].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) ==
            (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT))
            break;
    dev_line("queue family %u, timestampValidBits %u", qfam, qfp[qfam].timestampValidBits);

    float prio = 1;
    VkDeviceQueueCreateInfo qci = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = qfam,
                                   .queueCount = 1, .pQueuePriorities = &prio};
    const char *exts[4];
    uint32_t nx = 0;
    if (has_pushdesc)
        exts[nx++] = VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME;
    if (has_eds3_blend || has_eds3_mask)
        exts[nx++] = VK_EXT_EXTENDED_DYNAMIC_STATE_3_EXTENSION_NAME;
    if (has_descbuf)
        exts[nx++] = VK_EXT_DESCRIPTOR_BUFFER_EXTENSION_NAME;
    VkPhysicalDeviceExtendedDynamicState3FeaturesEXT eds3e = {
        VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTENDED_DYNAMIC_STATE_3_FEATURES_EXT,
        .extendedDynamicState3ColorBlendEnable = (VkBool32)has_eds3_blend,
        .extendedDynamicState3ColorWriteMask = (VkBool32)has_eds3_mask};
    VkPhysicalDeviceDescriptorBufferFeaturesEXT dbe = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DESCRIPTOR_BUFFER_FEATURES_EXT,
                                                       .descriptorBuffer = VK_TRUE};
    VkPhysicalDeviceVulkan13Features e13 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
                                            .synchronization2 = VK_TRUE, .dynamicRendering = VK_TRUE};
    VkPhysicalDeviceVulkan12Features e12 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, .pNext = &e13,
                                            .timelineSemaphore = VK_TRUE, .bufferDeviceAddress = VK_TRUE};
    void **tail = &e13.pNext;
    if (has_eds3_blend || has_eds3_mask) {
        *tail = &eds3e;
        tail = &eds3e.pNext;
    }
    if (has_descbuf) {
        *tail = &dbe;
        tail = &dbe.pNext;
    }
    VkPhysicalDeviceFeatures2 e10 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &e12};
    e10.features.multiDrawIndirect = f2.features.multiDrawIndirect;
    VkDeviceCreateInfo dci = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = &e10, .queueCreateInfoCount = 1,
                              .pQueueCreateInfos = &qci, .enabledExtensionCount = nx, .ppEnabledExtensionNames = exts};
    CK(p_vkCreateDevice(pd, &dci, NULL, &dev));
#define LOAD(n)                                                                                                \
    p_##n = (PFN_##n)p_vkGetDeviceProcAddr(dev, #n);                                                           \
    if (!p_##n) {                                                                                              \
        fprintf(stderr, "no %s\n", #n);                                                                        \
        exit(1);                                                                                               \
    }
#define LOADOPT(n) p_##n = (PFN_##n)p_vkGetDeviceProcAddr(dev, #n);
    DEVFNS(LOAD)
    OPTFNS(LOADOPT)
    free(ext);
    p_vkGetDeviceQueue(dev, qfam, 0, &queue);

    VkCommandPoolCreateInfo pci = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
                                   .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
                                   .queueFamilyIndex = qfam};
    CK(p_vkCreateCommandPool(dev, &pci, NULL, &pool));
    VkCommandBufferAllocateInfo cai = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = pool,
                                       .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1};
    CK(p_vkAllocateCommandBuffers(dev, &cai, &cb));
    cai.commandBufferCount = 64;
    CK(p_vkAllocateCommandBuffers(dev, &cai, cbs_empty));
    CK(p_vkAllocateCommandBuffers(dev, &cai, cbs_fill));
    VkFenceCreateInfo fci = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    CK(p_vkCreateFence(dev, &fci, NULL, &fence));
    VkQueryPoolCreateInfo qpi = {VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_TIMESTAMP,
                                 .queryCount = 4};
    CK(p_vkCreateQueryPool(dev, &qpi, NULL, &qp));
    VkEventCreateInfo eci = {VK_STRUCTURE_TYPE_EVENT_CREATE_INFO};
    CK(p_vkCreateEvent(dev, &eci, NULL, &ev));
    VkSemaphoreTypeCreateInfo sti = {VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO,
                                     .semaphoreType = VK_SEMAPHORE_TYPE_TIMELINE};
    VkSemaphoreCreateInfo sci = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO, .pNext = &sti};
    CK(p_vkCreateSemaphore(dev, &sci, NULL, &tsem));

    /* buffers */
    VkBufferUsageFlags all = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT |
                             VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT |
                             VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT |
                             VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT;
    bsrc = mkbuf(64 * MiB, all, 0);
    bdst = mkbuf(64 * MiB, all, 0);
    bhost = mkbuf(64 * MiB, all, 1);
    bidx = mkbuf(4 * MiB + 4096, all, 0);
    bindirect = mkbuf(16384, all, 0);
    bubo = mkbuf(65536, all | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT, 0);
    bcomp = mkbuf(8 * MiB, all, 0);

    /* images */
    VkImageUsageFlags cu = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
                           VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
    for (int i = 0; i < 4; i++)
        rt[i] = mkimg(RGBA8, 1024, 1024, cu, VK_IMAGE_ASPECT_COLOR_BIT);
    ds = mkimg(D32, 1024, 1024,
               VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT |
                   VK_IMAGE_USAGE_SAMPLED_BIT,
               VK_IMAGE_ASPECT_DEPTH_BIT);
    dsclr = mkimg(D32, 1024, 1024, VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                  VK_IMAGE_ASPECT_DEPTH_BIT);
    tex = mkimg(RGBA8, 1024, 1024, VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                VK_IMAGE_ASPECT_COLOR_BIT);
    big = mkimg(RGBA8, 4096, 4096, VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
                VK_IMAGE_ASPECT_COLOR_BIT);
    small = mkimg(RGBA8, 256, 256, VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    VkFormat bf[3] = {RGBA8, RGBA16F, RGBA32F};
    for (int i = 0; i < 3; i++) {
        bsi[i] = mkimg(bf[i], 1024, 1024, VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                       VK_IMAGE_ASPECT_COLOR_BIT);
        bdi[i] = mkimg(bf[i], 1024, 1024, VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                       VK_IMAGE_ASPECT_COLOR_BIT);
    }
    VkSamplerCreateInfo sai = {VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = VK_FILTER_LINEAR,
                               .minFilter = VK_FILTER_LINEAR, .addressModeU = VK_SAMPLER_ADDRESS_MODE_REPEAT,
                               .addressModeV = VK_SAMPLER_ADDRESS_MODE_REPEAT,
                               .addressModeW = VK_SAMPLER_ADDRESS_MODE_REPEAT, .maxLod = 0};
    CK(p_vkCreateSampler(dev, &sai, NULL, &samp));

    /* data: indices 0.., indirect commands, a pattern */
    uint32_t *h = bhost.map;
    for (uint32_t i = 0; i < (4 * MiB + 4096) / 4; i++)
        h[i] = i;
    uint8_t *ind = (uint8_t *)bhost.map + 32 * MiB;
    memset(ind, 0, 16384);
    for (int i = 0; i < 64; i++) {
        VkDrawIndirectCommand d = {3, 1, 0, 0};
        memcpy(ind + i * sizeof d, &d, sizeof d);
        VkDrawIndexedIndirectCommand x = {3, 1, 0, 0, 0};
        memcpy(ind + 4096 + i * sizeof x, &x, sizeof x);
    }
    VkDispatchIndirectCommand dc = {64, 1, 1};
    memcpy(ind + 8192, &dc, sizeof dc);

    begin_cb();
    VkBufferCopy c1 = {0, 0, 4 * MiB + 4096}, c2 = {32 * MiB, 0, 16384};
    p_vkCmdCopyBuffer(cb, bhost.b, bidx.b, 1, &c1);
    p_vkCmdCopyBuffer(cb, bhost.b, bindirect.b, 1, &c2);
    p_vkCmdFillBuffer(cb, bsrc.b, 0, VK_WHOLE_SIZE, 0x3f003f00u);
    p_vkCmdFillBuffer(cb, bubo.b, 0, VK_WHOLE_SIZE, 0);
    for (int i = 0; i < 4; i++)
        img_layout(cb, &rt[i], VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    img_layout(cb, &ds, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    VkClearDepthStencilValue one = {1.0f, 0};
    VkImageSubresourceRange dr = {VK_IMAGE_ASPECT_DEPTH_BIT, 0, 1, 0, 1};
    VkMemoryBarrier2 mb = {VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                           .srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT,
                           .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                           .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT};
    VkDependencyInfo md = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = &mb};
    p_vkCmdPipelineBarrier2(cb, &md);
    p_vkCmdClearDepthStencilImage(cb, ds.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &one, 1, &dr);
    VkImageMemoryBarrier2 b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2,
                               .srcStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                               .srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT,
                               .dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT,
                               .dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT,
                               .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                               .newLayout = VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL,
                               .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                               .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = ds.i,
                               .subresourceRange = dr};
    VkDependencyInfo bd = {VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1,
                           .pImageMemoryBarriers = &b};
    p_vkCmdPipelineBarrier2(cb, &bd);
    img_layout(cb, &dsclr, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    img_layout(cb, &tex, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    VkBufferImageCopy tc = {0, 0, 0, {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, {0, 0, 0}, {1024, 1024, 1}};
    p_vkCmdCopyBufferToImage(cb, bhost.b, tex.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &tc);
    b.image = tex.i;
    b.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    b.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    b.subresourceRange = (VkImageSubresourceRange){VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    p_vkCmdPipelineBarrier2(cb, &bd);
    img_layout(cb, &big, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    img_layout(cb, &small, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    for (int i = 0; i < 3; i++) {
        img_layout(cb, &bsi[i], VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
        img_layout(cb, &bdi[i], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    }
    CK(p_vkEndCommandBuffer(cb));
    submit_wait(cb);

    /* the command buffers of the submit tests */
    for (int i = 0; i < 64; i++) {
        VkCommandBufferBeginInfo bi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        CK(p_vkBeginCommandBuffer(cbs_empty[i], &bi));
        CK(p_vkEndCommandBuffer(cbs_empty[i]));
        CK(p_vkBeginCommandBuffer(cbs_fill[i], &bi));
        p_vkCmdFillBuffer(cbs_fill[i], bdst.b, (VkDeviceSize)i * 64, 64, (uint32_t)i);
        CK(p_vkEndCommandBuffer(cbs_fill[i]));
    }

    /* descriptors */
    VkDescriptorSetLayoutBinding b0[3] = {
        {0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1, VK_SHADER_STAGE_ALL, NULL},
        {1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_ALL, NULL},
        {2, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_ALL, NULL}};
    L0 = mk_dsl(b0, 3, 0);
    VkDescriptorSetLayoutBinding bdyn = {0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 1, VK_SHADER_STAGE_ALL, NULL};
    LD = mk_dsl(&bdyn, 1, 0);
    VkDescriptorSetLayout l4[4] = {L0, L0, L0, L0};
    PL = mk_pl(l4, 4);
    PLD = mk_pl(&LD, 1);
    if (has_pushdesc) {
        LP = mk_dsl(b0, 1, VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR);
        PLP = mk_pl(&LP, 1);
    }
    if (has_descbuf) {
        LB = mk_dsl(b0, 1, VK_DESCRIPTOR_SET_LAYOUT_CREATE_DESCRIPTOR_BUFFER_BIT_EXT);
        PLB = mk_pl(&LB, 1);
        VkDeviceSize sz;
        p_vkGetDescriptorSetLayoutSizeEXT(dev, LB, &sz);
        p_vkGetDescriptorSetLayoutBindingOffsetEXT(dev, LB, 0, &db_bindoff);
        VkDeviceSize al = dbprops.descriptorBufferOffsetAlignment;
        db_stride = (sz + al - 1) / al * al;
        bdesc = mkbuf(65536,
                      VK_BUFFER_USAGE_RESOURCE_DESCRIPTOR_BUFFER_BIT_EXT | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT,
                      1);
        for (int s = 0; s < 2; s++) {
            VkDescriptorAddressInfoEXT ai = {VK_STRUCTURE_TYPE_DESCRIPTOR_ADDRESS_INFO_EXT,
                                             .address = bubo.addr + (VkDeviceAddress)s * 256, .range = 256};
            VkDescriptorGetInfoEXT gi = {VK_STRUCTURE_TYPE_DESCRIPTOR_GET_INFO_EXT,
                                         .type = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .data.pUniformBuffer = &ai};
            p_vkGetDescriptorEXT(dev, &gi, dbprops.uniformBufferDescriptorSize,
                                 (uint8_t *)bdesc.map + s * db_stride + db_bindoff);
        }
    }
    VkDescriptorPoolSize ps[4] = {{VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 16},
                                  {VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 16},
                                  {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 16},
                                  {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 4}};
    VkDescriptorPoolCreateInfo dpi = {VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 16,
                                      .poolSizeCount = 4, .pPoolSizes = ps};
    CK(p_vkCreateDescriptorPool(dev, &dpi, NULL, &dpool));
    VkDescriptorSetAllocateInfo dai = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = dpool,
                                       .descriptorSetCount = 4, .pSetLayouts = l4};
    CK(p_vkAllocateDescriptorSets(dev, &dai, setA));
    CK(p_vkAllocateDescriptorSets(dev, &dai, setB));
    dai.descriptorSetCount = 1;
    dai.pSetLayouts = &LD;
    CK(p_vkAllocateDescriptorSets(dev, &dai, &setD));
    for (int i = 0; i < 4; i++) {
        write_sets(setA[i]);
        write_sets(setB[i]);
    }
    VkDescriptorBufferInfo dbi = {bubo.b, 0, 256};
    VkWriteDescriptorSet dw = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = setD, .dstBinding = 0,
                               .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,
                               .pBufferInfo = &dbi};
    p_vkUpdateDescriptorSets(dev, 1, &dw, 0, NULL);

    /* pipelines */
    vs = mkshader(spv_tri_vert, sizeof spv_tri_vert);
    fs[0] = mkshader(spv_trivial_frag, sizeof spv_trivial_frag);
    fs[1] = mkshader(spv_medium_frag, sizeof spv_medium_frag);
    fs[2] = mkshader(spv_heavy_frag, sizeof spv_heavy_frag);
    csm[0] = mkshader(spv_trivial_comp, sizeof spv_trivial_comp);
    csm[1] = mkshader(spv_medium_comp, sizeof spv_medium_comp);
    csm[2] = mkshader(spv_heavy_comp, sizeof spv_heavy_comp);
    for (int f = 0; f < 3; f++) {
        for (int bl = 0; bl < 2; bl++)
            for (int d = 0; d < 2; d++)
                G[f][bl][d] = mk_gfx(fs[f], bl, d, 0, PL, 0);
        Cp[f] = mk_comp(csm[f]);
    }
    Gdyn = mk_gfx(fs[0], 0, 0, 1, PL, 0);
    GD = mk_gfx(fs[0], 0, 0, 0, PLD, 0);
    if (has_pushdesc)
        GP = mk_gfx(fs[0], 0, 0, 0, PLP, 0);
    if (has_descbuf)
        GB = mk_gfx(fs[0], 0, 0, 0, PLB, VK_PIPELINE_CREATE_DESCRIPTOR_BUFFER_BIT_EXT);

    /* render pass objects: color attachments in COLOR_ATTACHMENT_OPTIMAL before and after */
    static const VkAttachmentLoadOp lo[3] = {VK_ATTACHMENT_LOAD_OP_LOAD, VK_ATTACHMENT_LOAD_OP_CLEAR,
                                             VK_ATTACHMENT_LOAD_OP_DONT_CARE};
    static const VkAttachmentStoreOp so[2] = {VK_ATTACHMENT_STORE_OP_STORE, VK_ATTACHMENT_STORE_OP_DONT_CARE};
    for (int l = 0; l < 3; l++)
        for (int s = 0; s < 2; s++)
            for (int m = 0; m < 2; m++) {
                int natt = m ? 4 : 1;
                VkAttachmentDescription ad[4];
                VkAttachmentReference ar[4];
                for (int i = 0; i < natt; i++) {
                    ad[i] = (VkAttachmentDescription){0,
                                                      RGBA8,
                                                      VK_SAMPLE_COUNT_1_BIT,
                                                      lo[l],
                                                      so[s],
                                                      VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                                                      VK_ATTACHMENT_STORE_OP_DONT_CARE,
                                                      VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                                                      VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
                    ar[i] = (VkAttachmentReference){(uint32_t)i, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
                }
                VkSubpassDescription sd = {0, VK_PIPELINE_BIND_POINT_GRAPHICS, .colorAttachmentCount = (uint32_t)natt,
                                           .pColorAttachments = ar};
                VkRenderPassCreateInfo rpi = {VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
                                              .attachmentCount = (uint32_t)natt, .pAttachments = ad,
                                              .subpassCount = 1, .pSubpasses = &sd};
                CK(p_vkCreateRenderPass(dev, &rpi, NULL, &rpass[l][s][m]));
            }
    for (int m = 0; m < 2; m++) {
        VkImageView v[4] = {rt[0].v, rt[1].v, rt[2].v, rt[3].v};
        VkFramebufferCreateInfo fbi = {VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO, .renderPass = rpass[0][0][m],
                                       .attachmentCount = m ? 4u : 1u, .pAttachments = v, .width = 1024,
                                       .height = 1024, .layers = 1};
        CK(p_vkCreateFramebuffer(dev, &fbi, NULL, &fb[m]));
    }
}

/* ---- the list of cases ---- */
static VkMemoryBarrier2 membar(VkPipelineStageFlags2 ss, VkAccessFlags2 sa, VkPipelineStageFlags2 dsm,
                               VkAccessFlags2 da)
{
    return (VkMemoryBarrier2){VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = ss, .srcAccessMask = sa,
                              .dstStageMask = dsm, .dstAccessMask = da};
}
static VkImageMemoryBarrier2 imgbar(Img *im, VkImageLayout from, VkImageLayout to, VkPipelineStageFlags2 ss,
                                    VkAccessFlags2 sa, VkPipelineStageFlags2 dsm, VkAccessFlags2 da)
{
    return (VkImageMemoryBarrier2){VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2,
                                   .srcStageMask = ss,
                                   .srcAccessMask = sa,
                                   .dstStageMask = dsm,
                                   .dstAccessMask = da,
                                   .oldLayout = from,
                                   .newLayout = to,
                                   .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                   .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                   .image = im->i,
                                   .subresourceRange = {im->asp, 0, 1, 0, 1}};
}

#define ST(x) VK_PIPELINE_STAGE_2_##x##_BIT
#define AC(x) VK_ACCESS_2_##x##_BIT

static Case *copy_case(const char *var, uint64_t size, int host, int mode, uint64_t dstoff, int hidden)
{
    Case *c = add("vkCmdCopyBuffer", var, "", size);
    c->setup = s_none;
    c->body = b_copy;
    c->teardown = t_none;
    c->k[0] = (int)size;
    c->k[1] = (int)dstoff;
    c->k[2] = mode;
    c->buf[0] = host ? &bhost : &bsrc;
    c->hidden = hidden;
    return c;
}
static Case *barrier_case(const char *var, VkMemoryBarrier2 m, int legacy, int hidden)
{
    Case *c = add("vkCmdPipelineBarrier2", var, "", 0);
    if (legacy)
        snprintf(c->cmd, sizeof c->cmd, "vkCmdPipelineBarrier");
    c->setup = s_none;
    c->body = b_barrier;
    c->teardown = t_none;
    c->mb[0] = m;
    c->nmb = 1;
    c->legacy = legacy;
    c->hidden = hidden;
    return c;
}
static Case *seq(const char *cmd, const char *var, const Case *a, const Case *b, const Case *c3, const Case *d)
{
    Case *c = add(cmd, var, "", 0);
    c->setup = s_none;
    c->body = b_seq;
    c->teardown = t_none;
    const Case *s[4] = {a, b, c3, d};
    for (int i = 0; i < 4; i++)
        if (s[i])
            c->sub[c->nsub++] = s[i];
    return c;
}
static const char *szname(uint64_t s, char *buf, size_t n)
{
    if (s >= MiB)
        snprintf(buf, n, "%lluMiB", (unsigned long long)(s / MiB));
    else if (s >= 1024)
        snprintf(buf, n, "%lluKiB", (unsigned long long)(s / 1024));
    else
        snprintf(buf, n, "%lluB", (unsigned long long)s);
    return buf;
}

static void build_cases(void)
{
    char v[112], sz[32];
    const VkMemoryBarrier2 m_tt = membar(ST(TRANSFER), AC(TRANSFER_WRITE), ST(TRANSFER),
                                         AC(TRANSFER_READ) | AC(TRANSFER_WRITE));
    const VkMemoryBarrier2 m_cf = membar(ST(COLOR_ATTACHMENT_OUTPUT), AC(COLOR_ATTACHMENT_WRITE),
                                         ST(FRAGMENT_SHADER), AC(SHADER_READ));

    /* --- sync: barriers --- */
    struct {
        const char *name;
        VkMemoryBarrier2 m;
    } mbs[] = {
        {"memory transfer->transfer (same stage)", m_tt},
        {"memory transfer->fragment", membar(ST(TRANSFER), AC(TRANSFER_WRITE), ST(FRAGMENT_SHADER), AC(SHADER_READ))},
        {"memory color-attachment->fragment", m_cf},
        {"memory compute->compute (same stage)",
         membar(ST(COMPUTE_SHADER), AC(SHADER_WRITE), ST(COMPUTE_SHADER), AC(SHADER_READ))},
        {"memory compute->indirect+vertex-input",
         membar(ST(COMPUTE_SHADER), AC(SHADER_WRITE), ST(DRAW_INDIRECT) | ST(VERTEX_INPUT),
                AC(INDIRECT_COMMAND_READ) | AC(VERTEX_ATTRIBUTE_READ))},
        {"execution only all->all", membar(ST(ALL_COMMANDS), 0, ST(ALL_COMMANDS), 0)},
        {"memory all->all", membar(ST(ALL_COMMANDS), AC(MEMORY_WRITE), ST(ALL_COMMANDS),
                                   AC(MEMORY_READ) | AC(MEMORY_WRITE))},
    };
    for (int lg = 0; lg < 2; lg++) {
        for (size_t i = 0; i < COUNT(mbs); i++) {
            snprintf(v, sizeof v, "%s, %s", mbs[i].name, lg ? "sync1" : "sync2");
            barrier_case(v, mbs[i].m, lg, 0);
        }
        struct {
            const char *name;
            VkDeviceSize off, size;
            VkPipelineStageFlags2 d;
        } bbs[] = {{"buffer 64MiB transfer->transfer", 0, VK_WHOLE_SIZE, ST(TRANSFER)},
                   {"buffer 64MiB transfer->compute", 0, VK_WHOLE_SIZE, ST(COMPUTE_SHADER)},
                   {"buffer 256B transfer->transfer", 0, 256, ST(TRANSFER)}};
        for (size_t i = 0; i < COUNT(bbs); i++) {
            snprintf(v, sizeof v, "%s, %s", bbs[i].name, lg ? "sync1" : "sync2");
            Case *c = barrier_case(v, m_tt, lg, 0);
            c->nmb = 0;
            c->nbb = 1;
            c->bb[0] = (VkBufferMemoryBarrier2){VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER_2,
                                                .srcStageMask = ST(TRANSFER),
                                                .srcAccessMask = AC(TRANSFER_WRITE),
                                                .dstStageMask = bbs[i].d,
                                                .dstAccessMask = bbs[i].d == ST(TRANSFER)
                                                                     ? AC(TRANSFER_READ) | AC(TRANSFER_WRITE)
                                                                     : AC(SHADER_READ),
                                                .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                                .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                                .buffer = bdst.b,
                                                .offset = bbs[i].off,
                                                .size = bbs[i].size};
        }
        struct {
            const char *name;
            Img *im;
            VkImageLayout a, b;
            VkPipelineStageFlags2 sa;
            VkAccessFlags2 aa;
            VkPipelineStageFlags2 sb;
            VkAccessFlags2 ab;
            int alt;
        } ibs[] = {
            {"image 1024 rgba8 color-attachment<->shader-read", &rt[0], VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
             VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, ST(COLOR_ATTACHMENT_OUTPUT), AC(COLOR_ATTACHMENT_WRITE),
             ST(FRAGMENT_SHADER), AC(SHADER_READ), 1},
            {"image 1024 rgba8 undefined->color-attachment (discard)", &rt[0], VK_IMAGE_LAYOUT_UNDEFINED,
             VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, ST(COLOR_ATTACHMENT_OUTPUT), AC(COLOR_ATTACHMENT_WRITE),
             ST(COLOR_ATTACHMENT_OUTPUT), AC(COLOR_ATTACHMENT_WRITE) | AC(COLOR_ATTACHMENT_READ), 0},
            {"image 1024 d32 depth-attachment<->shader-read", &ds, VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL,
             VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, ST(LATE_FRAGMENT_TESTS), AC(DEPTH_STENCIL_ATTACHMENT_WRITE),
             ST(FRAGMENT_SHADER), AC(SHADER_READ), 1},
            {"image 4096 rgba8 transfer-dst<->general", &big, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
             VK_IMAGE_LAYOUT_GENERAL, ST(TRANSFER), AC(TRANSFER_WRITE), ST(COMPUTE_SHADER), AC(SHADER_READ), 1},
            {"image 4096 rgba8 transfer-dst<->transfer-src", &big, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
             VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, ST(TRANSFER), AC(TRANSFER_WRITE), ST(TRANSFER),
             AC(TRANSFER_READ), 1},
        };
        for (size_t i = 0; i < COUNT(ibs); i++) {
            snprintf(v, sizeof v, "%s, %s", ibs[i].name, lg ? "sync1" : "sync2");
            Case *c = barrier_case(v, m_tt, lg, 0);
            c->nmb = 0;
            c->nib = 1;
            c->alt = ibs[i].alt;
            c->teardown = t_barrier;
            c->ib[0] = imgbar(ibs[i].im, ibs[i].a, ibs[i].b, ibs[i].sa, ibs[i].aa, ibs[i].sb, ibs[i].ab);
            c->ib[1] = imgbar(ibs[i].im, ibs[i].b, ibs[i].a, ibs[i].sb, ibs[i].ab, ibs[i].sa, ibs[i].aa);
            if (!ibs[i].alt) /* the discard ends where it started */
                c->ib[1] = c->ib[0];
        }
    }

    /* --- sync: several barriers in one call --- */
    for (int j = 0; j < 16; j++)
        g_bb[j] = (VkBufferMemoryBarrier2){VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER_2,
                                           .srcStageMask = ST(TRANSFER),
                                           .srcAccessMask = AC(TRANSFER_WRITE),
                                           .dstStageMask = ST(TRANSFER),
                                           .dstAccessMask = AC(TRANSFER_READ) | AC(TRANSFER_WRITE),
                                           .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                           .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                                           .buffer = bdst.b,
                                           .offset = (VkDeviceSize)j * 256,
                                           .size = 256};
    for (int j = 0; j < 4; j++) {
        g_ib[0][j] = imgbar(&rt[j], VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                            ST(COLOR_ATTACHMENT_OUTPUT), AC(COLOR_ATTACHMENT_WRITE), ST(FRAGMENT_SHADER),
                            AC(SHADER_READ));
        g_ib[1][j] = imgbar(&rt[j], VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                            ST(FRAGMENT_SHADER), AC(SHADER_READ), ST(COLOR_ATTACHMENT_OUTPUT),
                            AC(COLOR_ATTACHMENT_WRITE));
    }
    for (int kind = 0; kind < 2; kind++)
        for (int cnt = 1; cnt <= (kind ? 4 : 16); cnt *= 2) {
            snprintf(v, sizeof v, "%d %s in one call, sync2", cnt,
                     kind ? "image barriers 1024 rgba8 color-attachment<->shader-read"
                          : "buffer barriers 256B transfer->transfer");
            Case *c = add("vkCmdPipelineBarrier2", v, "", (uint64_t)cnt);
            c->setup = s_none;
            c->body = b_multibar;
            c->teardown = t_multibar;
            c->k[1] = cnt;
            c->k[2] = kind;
        }

    /* --- sync: events --- */
    static const char *evname[4] = {"set", "set+wait", "reset", "set+wait+reset"};
    for (int lg = 0; lg < 2; lg++)
        for (int m = 0; m < 4; m++) {
            snprintf(v, sizeof v, "%s, transfer->transfer, %s", evname[m], lg ? "sync1" : "sync2");
            Case *c = add(lg ? "vkCmdSetEvent/vkCmdWaitEvents" : "vkCmdSetEvent2/vkCmdWaitEvents2", v, "", 0);
            c->setup = s_none;
            c->body = b_event;
            c->teardown = t_none;
            c->k[0] = m;
            c->legacy = lg;
            c->mb[0] = m_tt;
        }

    /* --- copies --- */
    static const uint64_t sizes[] = {64, 1024, 16384, 262144, 4 * MiB, 64 * MiB};
    static const uint32_t imgside[] = {4, 16, 64, 256, 1024, 4096};
    for (int host = 0; host < 2; host++)
        for (size_t i = 0; i < COUNT(sizes); i++) {
            snprintf(v, sizeof v, "buffer->buffer %s, src %s", szname(sizes[i], sz, sizeof sz),
                     host ? "host-visible" : "device-local");
            copy_case(v, sizes[i], host, 0, 0, 0);
            snprintf(v, sizeof v, "buffer->image rgba8 %ux%u (%s), src %s", imgside[i], imgside[i],
                     szname(sizes[i], sz, sizeof sz), host ? "host-visible" : "device-local");
            Case *c = add("vkCmdCopyBufferToImage", v, "", sizes[i]);
            c->setup = s_none;
            c->body = b_copyimg;
            c->teardown = t_none;
            c->k[0] = c->k[1] = (int)imgside[i];
            c->buf[0] = host ? &bhost : &bsrc;
        }

    /* --- clears --- */
    {
        struct {
            const char *name;
            Img *im;
            int depth;
        } cl[] = {{"color rgba8 256x256", &small, 0},     {"color rgba8 1024x1024", &bdi[0], 0},
                  {"color rgba8 4096x4096", &big, 0},     {"color rgba16f 1024x1024", &bdi[1], 0},
                  {"color rgba32f 1024x1024", &bdi[2], 0}, {"depth d32 1024x1024", &dsclr, 1}};
        for (size_t i = 0; i < COUNT(cl); i++) {
            Case *c = add(cl[i].depth ? "vkCmdClearDepthStencilImage" : "vkCmdClearColorImage", cl[i].name, "",
                          (uint64_t)cl[i].im->w * cl[i].im->h);
            c->setup = s_none;
            c->body = cl[i].depth ? b_cleardepth : b_clearcol;
            c->teardown = t_none;
            c->img[0] = cl[i].im;
        }
        struct {
            const char *name;
            int depth, side;
        } ca[] = {{"color rgba8, full 1024x1024, in pass", 0, 1024},
                  {"color rgba8, 64x64 rect, in pass", 0, 64},
                  {"depth d32, full 1024x1024, in pass", 1, 1024}};
        for (size_t i = 0; i < COUNT(ca); i++) {
            Case *c = add("vkCmdClearAttachments", ca[i].name, "", (uint64_t)ca[i].side * ca[i].side);
            c->setup = s_pass;
            c->body = b_clearatt;
            c->teardown = t_pass;
            c->k[0] = ca[i].depth;
            c->k[1] = ca[i].side;
        }
    }

    /* --- blits --- */
    {
        static const char *fn[3] = {"rgba8", "rgba16f", "rgba32f"};
        for (int f = 0; f < 3; f++)
            for (int sc = 0; sc < 2; sc++) {
                snprintf(v, sizeof v, "%s 1024->%s, linear", fn[f], sc ? "512 (scaled)" : "1024 (unscaled)");
                Case *c = add("vkCmdBlitImage", v, "", 1024 * 1024);
                c->setup = s_none;
                c->body = b_blit;
                c->teardown = t_none;
                c->img[0] = &bsi[f];
                c->img[1] = &bdi[f];
                c->k[0] = c->k[1] = sc ? 512 : 1024;
                c->k[2] = VK_FILTER_LINEAR;
            }
        Case *c = add("vkCmdBlitImage", "rgba8 1024->512 (scaled), nearest", "", 1024 * 1024);
        c->setup = s_none;
        c->body = b_blit;
        c->teardown = t_none;
        c->img[0] = &bsi[0];
        c->img[1] = &bdi[0];
        c->k[0] = c->k[1] = 512;
        c->k[2] = VK_FILTER_NEAREST;
        c = add("vkCmdBlitImage", "rgba8->rgba16f 1024->1024 (format conversion), linear", "", 1024 * 1024);
        c->setup = s_none;
        c->body = b_blit;
        c->teardown = t_none;
        c->img[0] = &bsi[0];
        c->img[1] = &bdi[1];
        c->k[0] = c->k[1] = 1024;
        c->k[2] = VK_FILTER_LINEAR;
    }

    /* --- binds, alone and with a draw of 3 vertices in one pixel --- */
    for (int withdraw = 0; withdraw < 2; withdraw++) {
        const char *wd = withdraw ? ", +draw(3, 1px)" : "";
#define BIND(c_, pl_)                                                                                          \
    do {                                                                                                       \
        (c_)->setup = s_pass;                                                                                  \
        (c_)->teardown = t_pass;                                                                               \
        (c_)->pl[0] = (pl_);                                                                                   \
        grid((c_), 3, 1);                                                                                      \
        (c_)->then = withdraw;                                                                                 \
        (c_)->then_n = 3;                                                                                      \
    } while (0)
        Case *c;
        snprintf(v, sizeof v, "graphics, same pipeline again%s", wd);
        c = add("vkCmdBindPipeline", v, "trivial", 0);
        BIND(c, G[0][0][0]);
        c->body = b_bindpipe;
        snprintf(v, sizeof v, "graphics, switch shaders trivial<->medium%s", wd);
        c = add("vkCmdBindPipeline", v, "trivial|medium", 0);
        BIND(c, G[0][0][0]);
        c->pl[1] = G[1][0][0];
        c->body = b_bindpipe;
        snprintf(v, sizeof v, "graphics, switch state blend off<->on%s", wd);
        c = add("vkCmdBindPipeline", v, "trivial", 0);
        BIND(c, G[0][0][0]);
        c->pl[1] = G[0][1][0];
        c->body = b_bindpipe;
        snprintf(v, sizeof v, "graphics, switch state depth off<->on%s", wd);
        c = add("vkCmdBindPipeline", v, "trivial", 0);
        BIND(c, G[0][0][0]);
        c->pl[1] = G[0][0][1];
        c->body = b_bindpipe;
        for (int ns = 1; ns <= 4; ns++) {
            snprintf(v, sizeof v, "%d set(s), alternate two groups%s", ns, wd);
            c = add("vkCmdBindDescriptorSets", v, "trivial", 0);
            BIND(c, G[0][0][0]);
            c->body = b_sets;
            c->k[0] = ns;
        }
        snprintf(v, sizeof v, "1 set, one dynamic UBO offset, alternate offsets%s", wd);
        c = add("vkCmdBindDescriptorSets", v, "trivial", 0);
        BIND(c, GD);
        c->lay = PLD;
        c->body = b_sets;
        c->k[0] = 1;
        c->k[1] = 1;
        for (int s = 4; s <= 128; s *= 2) {
            if (s == 8 || s == 32 || (s < 16 && withdraw)) /* the draw reads the first 16 bytes */
                continue;
            snprintf(v, sizeof v, "%d B%s", s, wd);
            c = add("vkCmdPushConstants", v, "trivial", (uint64_t)s);
            BIND(c, G[0][0][0]);
            c->body = b_push;
            c->k[0] = s;
        }
        if (has_pushdesc) {
            snprintf(v, sizeof v, "1 UBO, alternate offsets%s", wd);
            c = add("vkCmdPushDescriptorSetKHR", v, "trivial", 0);
            BIND(c, GP);
            c->lay = PLP;
            c->body = b_pushdesc;
        }
        if (has_descbuf) {
            snprintf(v, sizeof v, "offsets only, alternate%s", wd);
            c = add("vkCmdSetDescriptorBufferOffsetsEXT", v, "trivial", 0);
            BIND(c, GB);
            c->lay = PLB;
            c->body = b_descbuf;
            snprintf(v, sizeof v, "bind buffers + set offsets%s", wd);
            c = add("vkCmdBindDescriptorBuffersEXT+Offsets", v, "trivial", 0);
            BIND(c, GB);
            c->lay = PLB;
            c->body = b_descbuf;
            c->k[0] = 1;
        }
        snprintf(v, sizeof v, "1 binding, alternate buffers%s", wd);
        c = add("vkCmdBindVertexBuffers", v, "trivial", 0);
        BIND(c, G[0][0][0]);
        c->body = b_vb;
        snprintf(v, sizeof v, "uint32, alternate offsets%s", wd);
        c = add("vkCmdBindIndexBuffer", v, "trivial", 0);
        BIND(c, G[0][0][0]);
        c->body = b_ib;
        for (int s = 0; s < DS_COUNT; s++) {
            if ((s == DS_BLENDENABLE && !has_eds3_blend) || (s == DS_WRITEMASK && !has_eds3_mask))
                continue;
            snprintf(v, sizeof v, "alternate values%s", wd);
            c = add(dsname[s], v, "trivial dynamic", 0);
            BIND(c, Gdyn);
            c->dynstate = 1;
            c->body = b_dyn;
            c->k[0] = s;
        }
        /* compute */
        snprintf(v, sizeof v, "compute, same pipeline again%s", withdraw ? ", +dispatch(1)" : "");
        c = add("vkCmdBindPipeline", v, "trivial", 0);
        c->setup = s_comp;
        c->teardown = t_none;
        c->pl[0] = Cp[0];
        c->bp = VK_PIPELINE_BIND_POINT_COMPUTE;
        c->body = b_bindpipe;
        c->then = withdraw ? 2 : 0;
        c->then_n = 1;
        snprintf(v, sizeof v, "compute, switch trivial<->medium%s", withdraw ? ", +dispatch(1)" : "");
        c = add("vkCmdBindPipeline", v, "trivial|medium", 0);
        c->setup = s_comp;
        c->teardown = t_none;
        c->pl[0] = Cp[0];
        c->pl[1] = Cp[1];
        c->bp = VK_PIPELINE_BIND_POINT_COMPUTE;
        c->body = b_bindpipe;
        c->then = withdraw ? 2 : 0;
        c->then_n = 1;
        snprintf(v, sizeof v, "compute, 1 set, alternate%s", withdraw ? ", +dispatch(1)" : "");
        c = add("vkCmdBindDescriptorSets", v, "trivial", 0);
        c->setup = s_comp;
        c->teardown = t_none;
        c->pl[0] = Cp[0];
        c->bp = VK_PIPELINE_BIND_POINT_COMPUTE;
        c->body = b_sets;
        c->k[0] = 1;
        c->then = withdraw ? 2 : 0;
        c->then_n = 1;
#undef BIND
    }
    /* the draw that the "+draw" rows add, alone */
    {
        Case *c = add("vkCmdDraw", "3 vertices, 1px, alone (the +draw baseline)", "trivial", 3);
        c->setup = s_pass;
        c->teardown = t_pass;
        c->pl[0] = G[0][0][0];
        grid(c, 3, 1);
        c->body = b_draw;
        c->k[0] = 3;
        c = add("vkCmdDraw", "3 vertices, 1px, alone (the +draw baseline)", "trivial dynamic", 3);
        c->setup = s_pass;
        c->teardown = t_pass;
        c->pl[0] = Gdyn;
        c->dynstate = 1;
        grid(c, 3, 1);
        c->body = b_draw;
        c->k[0] = 3;
        c = add("vkCmdDispatch", "1 group, alone (the +dispatch baseline)", "trivial", 1);
        c->setup = s_comp;
        c->teardown = t_none;
        c->pl[0] = Cp[0];
        c->body = b_dispatch;
        c->k[0] = 1;
    }

    /* --- dynamic rendering begin and end --- */
    {
        static const char *ln[3] = {"load", "clear", "dontcare"}, *sn[2] = {"store", "dontcare"};
        for (int na = 1; na <= 4; na++)
            for (int l = 0; l < 3; l++)
                for (int s = 0; s < 2; s++) {
                    snprintf(v, sizeof v, "%d color rgba8 1024, %s/%s", na, ln[l], sn[s]);
                    Case *c = add("vkCmdBeginRendering+End", v, "", (uint64_t)na);
                    c->setup = s_none;
                    c->teardown = t_none;
                    c->body = b_render;
                    c->k[0] = na;
                    c->k[1] = l;
                    c->k[2] = s;
                    if (na == 1 || na == 4) {
                        snprintf(v, sizeof v, "%d color rgba8 1024, %s/%s, render pass object", na, ln[l], sn[s]);
                        c = add("vkCmdBeginRenderPass+End", v, "", (uint64_t)na);
                        c->setup = s_none;
                        c->teardown = t_none;
                        c->body = b_render;
                        c->k[0] = na;
                        c->k[1] = l;
                        c->k[2] = s;
                        c->k[4] = 1;
                    }
                }
        for (int l = 0; l < 2; l++)
            for (int na = 0; na <= 1; na++) {
                snprintf(v, sizeof v, "%s depth d32 1024, %s/store", na ? "1 color rgba8 +" : "only", ln[l]);
                Case *c = add("vkCmdBeginRendering+End", v, "", (uint64_t)na);
                c->setup = s_none;
                c->teardown = t_none;
                c->body = b_render;
                c->k[0] = na;
                c->k[1] = l;
                c->k[2] = 0;
                c->k[3] = 1;
            }
        for (int l = 0; l < 3; l++) {
            snprintf(v, sizeof v, "1 color rgba8 + depth, %s/store, +draw(3, half the target)", ln[l]);
            Case *c = add("vkCmdBeginRendering+End", v, "trivial", 1);
            c->setup = s_gfx_out;
            c->teardown = t_none;
            c->pl[0] = G[0][0][0];
            grid(c, 3, 0);
            c->body = b_render;
            c->k[0] = 1;
            c->k[1] = l;
            c->k[3] = 1;
            c->then = 1;
            c->then_n = 3;
        }
    }

    /* --- compound: draws with the pipeline they run --- */
    {
        static const uint32_t verts[] = {3, 3072, 98304, 1048575};
        for (int f = 0; f < 3; f++)
            for (int bl = 0; bl < 2; bl++)
                for (int d = 0; d < 2; d++)
                    for (size_t vi = 0; vi < COUNT(verts); vi++)
                        for (int pt = 0; pt < 2; pt++) {
                            char pn[48];
                            snprintf(pn, sizeof pn, "%s, blend %s, depth %s", fsname[f], bl ? "on" : "off",
                                     d ? "on" : "off");
                            snprintf(v, sizeof v, "%u vertices, %s", verts[vi],
                                     pt ? "1px (vertex-bound)" : "half the 1024x1024 target");
                            Case *c = add("vkCmdDraw", v, pn, verts[vi]);
                            c->setup = s_pass;
                            c->teardown = t_pass;
                            c->pl[0] = G[f][bl][d];
                            grid(c, verts[vi], pt);
                            c->body = b_draw;
                            c->k[0] = (int)verts[vi];
                        }
        /* the other draw commands, trivial pipeline */
        static const char *dn[4] = {"vkCmdDraw", "vkCmdDrawIndexed", "vkCmdDrawIndirect", "vkCmdDrawIndexedIndirect"};
        for (int m = 1; m < 4; m++)
            for (int pt = 0; pt < 2; pt++) {
                uint32_t vv = m >= 2 ? 3 : (pt ? 3 : 98304);
                for (int cnt = 1; cnt <= (m >= 2 ? 64 : 1); cnt *= 4) {
                    if (m >= 2)
                        snprintf(v, sizeof v, "drawCount %d, 3 vertices each, %s", cnt,
                                 pt ? "1px" : "half the target");
                    else
                        snprintf(v, sizeof v, "%u vertices, %s", vv, pt ? "1px" : "half the target");
                    Case *c = add(dn[m], v, "trivial, blend off, depth off", vv);
                    c->setup = s_pass;
                    c->teardown = t_pass;
                    c->pl[0] = G[0][0][0];
                    grid(c, vv, pt);
                    c->body = b_draw;
                    c->k[0] = (int)vv;
                    c->k[1] = m;
                    c->k[2] = cnt;
                }
            }
        /* dispatches */
        static const uint32_t groups[] = {1, 64, 1024, 16384};
        for (int f = 0; f < 3; f++)
            for (size_t gi = 0; gi < COUNT(groups); gi++) {
                snprintf(v, sizeof v, "%u groups of 64", groups[gi]);
                Case *c = add("vkCmdDispatch", v, fsname[f], groups[gi]);
                c->setup = s_comp;
                c->teardown = t_none;
                c->pl[0] = Cp[f];
                c->body = b_dispatch;
                c->k[0] = (int)groups[gi];
            }
        Case *c = add("vkCmdDispatchIndirect", "64 groups of 64", "trivial", 64);
        c->setup = s_comp;
        c->teardown = t_none;
        c->pl[0] = Cp[0];
        c->body = b_dispatch;
        c->k[1] = 1;
    }

    /* --- pairs and fused forms --- */
    {
        /* dispatch + compute->compute barrier: what a rasterizer pays per primitive when each primitive is a dispatch
         * over what the one before wrote (src/present/raster.lisp), against the dispatch alone above */
        static const uint32_t pg[] = {1, 16, 64, 1024};
        const VkMemoryBarrier2 m_ss = membar(ST(COMPUTE_SHADER), AC(SHADER_STORAGE_WRITE), ST(COMPUTE_SHADER),
                                             AC(SHADER_STORAGE_READ) | AC(SHADER_STORAGE_WRITE));
        const Case *bs = barrier_case("compute->compute (part)", m_ss, 0, 1);
        for (size_t i = 0; i < COUNT(pg); i++) {
            snprintf(v, sizeof v, "%u groups of 64 (part)", pg[i]);
            Case *d = add("vkCmdDispatch", v, fsname[1], pg[i]);
            d->body = b_dispatch;
            d->k[0] = (int)pg[i];
            d->hidden = 1;
            snprintf(v, sizeof v, "dispatch %u groups of 64; barrier compute->compute", pg[i]);
            Case *c = seq("pair dispatch+barrier", v, d, bs, NULL, NULL);
            c->setup = s_comp;
            c->pl[0] = Cp[1];
            snprintf(c->pipe, sizeof c->pipe, "%s", fsname[1]);
            c->size = pg[i];
        }
    }
    {
        /* barrier + copy, and a reorder: copy A; barrier; copy B; barrier against copy A; copy B; barrier */
        static const uint64_t ps[] = {64, 4096, 262144, 4 * MiB};
        for (size_t i = 0; i < COUNT(ps); i++) {
            szname(ps[i], sz, sizeof sz);
            snprintf(v, sizeof v, "copy %s (part)", sz);
            const Case *ca = copy_case(v, ps[i], 0, 0, 0, 1);
            const Case *cbb = copy_case(v, ps[i], 0, 0, ps[i], 1);
            const Case *bt = barrier_case("transfer->transfer (part)", m_tt, 0, 1);
            snprintf(v, sizeof v, "copy %s; barrier transfer->transfer", sz);
            seq("pair barrier+copy", v, ca, bt, NULL, NULL)->size = ps[i];
            snprintf(v, sizeof v, "copy %s; copy %s (two calls, disjoint)", sz, sz);
            snprintf(copy_case(v, ps[i], 0, 1, 0, 0)->cmd, 64, "pair copy+copy");
            snprintf(v, sizeof v, "copy %s; copy %s (one call, two regions)", sz, sz);
            snprintf(copy_case(v, ps[i], 0, 2, 0, 0)->cmd, 64, "pair copy+copy");
            snprintf(v, sizeof v, "copy A %s; barrier; copy B %s; barrier", sz, sz);
            seq("reorder copies", v, ca, bt, cbb, bt)->size = ps[i];
            snprintf(v, sizeof v, "copy A %s; copy B %s; barrier", sz, sz);
            seq("reorder copies", v, ca, cbb, bt, NULL)->size = ps[i];
            snprintf(v, sizeof v, "copy %s; barrier t->t; barrier color->fragment (two calls)", sz);
            Case *two = barrier_case("two (part)", m_tt, 0, 1);
            two->mb[1] = m_cf;
            two->nmb = 2;
            two->k[0] = 1;
            Case *one = barrier_case("merged (part)", m_tt, 0, 1);
            one->mb[1] = m_cf;
            one->nmb = 2;
            seq("pair barrier+barrier", v, ca, two, NULL, NULL)->size = ps[i];
            snprintf(v, sizeof v, "copy %s; one barrier with both (merged)", sz);
            seq("pair barrier+barrier", v, ca, one, NULL, NULL)->size = ps[i];
        }
        Case *two = barrier_case("idle: barrier t->t; barrier color->fragment (two calls)", m_tt, 0, 0);
        snprintf(two->cmd, sizeof two->cmd, "pair barrier+barrier");
        two->mb[1] = m_cf;
        two->nmb = 2;
        two->k[0] = 1;
        Case *one = barrier_case("idle: one barrier with both (merged)", m_tt, 0, 0);
        snprintf(one->cmd, sizeof one->cmd, "pair barrier+barrier");
        one->mb[1] = m_cf;
        one->nmb = 2;

        /* clear + draw on rt[0], a trivial triangle over half the target */
        static const char *cn[6] = {"clear-image + barriers + pass(load) + draw", "pass(load op clear) + draw",
                                    "pass(load) + vkCmdClearAttachments + draw", "pass(load) + draw",
                                    "pass(dontcare) + draw", "pass(load op clear), no draw"};
        for (int m = 0; m < 6; m++) {
            Case *c = add("pair clear+draw", cn[m], "trivial", 1024 * 1024);
            c->setup = s_gfx_out;
            c->teardown = t_none;
            c->pl[0] = G[0][0][0];
            grid(c, 3, 0);
            c->body = b_cleardraw;
            c->k[0] = m;
        }
    }
}

/* ---- the case set's fingerprint (README.md, "Versions") ---- */

/* FNV-1a, 64 bits: an integer as its 8 bytes from the lowest, a string with its terminating 0 */
static uint64_t fnv_u64(uint64_t h, uint64_t v)
{
    for (int i = 0; i < 8; i++) {
        h ^= (v >> (8 * i)) & 0xff;
        h *= 0x100000001b3ull;
    }
    return h;
}
static uint64_t fnv_str(uint64_t h, const char *s)
{
    do {
        h ^= (unsigned char)*s;
        h *= 0x100000001b3ull;
    } while (*s++);
    return h;
}

/* a case's image or buffer by its place in these lists (their handles do not exist without a device) */
static Img *const fp_imgs[] = {&rt[0], &rt[1], &rt[2], &rt[3], &ds, &tex, &big, &small, &bsi[0], &bsi[1],
                               &bsi[2], &bdi[0], &bdi[1], &bdi[2], &dsclr};
static Buf *const fp_bufs[] = {&bsrc, &bdst, &bhost, &bidx, &bindirect, &bubo, &bcomp, &bdesc};
static uint64_t fp_img(const Img *p)
{
    for (size_t i = 0; i < COUNT(fp_imgs); i++)
        if (fp_imgs[i] == p)
            return i + 1;
    return 0;
}
static uint64_t fp_buf(const Buf *p)
{
    for (size_t i = 0; i < COUNT(fp_bufs); i++)
        if (fp_bufs[i] == p)
            return i + 1;
    return 0;
}

static uint64_t fp_barrier(uint64_t h, VkPipelineStageFlags2 ss, VkAccessFlags2 sa, VkPipelineStageFlags2 ds_,
                           VkAccessFlags2 da)
{
    return fnv_u64(fnv_u64(fnv_u64(fnv_u64(h, ss), sa), ds_), da);
}

/* The fingerprint of the case set, with no device: the method's constants, every case build_cases() makes
 * with every optional feature on (names, sizes, parameters, barriers, the resources each uses, sequences)
 * and the CPU cases' names. With LINE, each case measured on its own is also given to it, as
 * "gpu | command | variant | pipeline | size" or "cpu | command | variant". The shaders are not in it. */
static uint64_t case_set_fingerprint(void (*line)(void *ctx, const char *line), void *ctx)
{
    const int had[4] = {has_eds3_blend, has_eds3_mask, has_pushdesc, has_descbuf};
    has_eds3_blend = has_eds3_mask = has_pushdesc = has_descbuf = 1;
    ncases = 0;
    build_cases();
    uint64_t h = 0xcbf29ce484222325ull;
    h = fnv_u64(h, VKC_RUNS_DEFAULT);
    h = fnv_u64(h, VKC_NMAX);
    h = fnv_u64(h, (uint64_t)VKC_WARMUP_NS);
    h = fnv_u64(h, (uint64_t)VKC_SUBMIT_MAX_NS);
    h = fnv_u64(h, VKC_CPU_ITER);
    h = fnv_u64(h, VKC_CPU_BATCH);
    for (size_t i = 0; i < COUNT(vkc_ns); i++)
        h = fnv_u64(h, vkc_ns[i]);
    for (int i = 0; i < ncases; i++) {
        const Case *c = &cases[i];
        h = fnv_str(fnv_str(fnv_str(h, c->cmd), c->var), c->pipe);
        h = fnv_u64(h, c->size);
        for (int j = 0; j < 8; j++)
            h = fnv_u64(h, (uint64_t)(int64_t)c->k[j]);
        for (int j = 0; j < 4; j++)
            h = fnv_u64(h, c->pc[j]);
        const int64_t ints[] = {c->bp, c->nmb, c->nbb, c->nib, c->alt, c->legacy, c->nsub, c->dynstate, c->hidden,
                                c->then, c->then_n};
        for (size_t j = 0; j < COUNT(ints); j++)
            h = fnv_u64(h, (uint64_t)ints[j]);
        for (int j = 0; j < 2; j++)
            h = fnv_u64(fnv_u64(h, fp_img(c->img[j])), fp_buf(c->buf[j]));
        for (int j = 0; j < c->nmb; j++)
            h = fp_barrier(h, c->mb[j].srcStageMask, c->mb[j].srcAccessMask, c->mb[j].dstStageMask,
                           c->mb[j].dstAccessMask);
        for (int j = 0; j < c->nbb; j++)
            h = fnv_u64(fnv_u64(fp_barrier(h, c->bb[j].srcStageMask, c->bb[j].srcAccessMask, c->bb[j].dstStageMask,
                                           c->bb[j].dstAccessMask),
                                c->bb[j].offset),
                        c->bb[j].size);
        for (int j = 0; j < c->nib; j++) {
            const VkImageMemoryBarrier2 *b = &c->ib[j];
            h = fp_barrier(h, b->srcStageMask, b->srcAccessMask, b->dstStageMask, b->dstAccessMask);
            h = fnv_u64(fnv_u64(h, (uint64_t)b->oldLayout), (uint64_t)b->newLayout);
            h = fnv_u64(fnv_u64(h, b->subresourceRange.aspectMask), b->subresourceRange.levelCount);
            h = fnv_u64(h, b->subresourceRange.layerCount);
        }
        for (int j = 0; j < c->nsub; j++)
            h = fnv_u64(h, (uint64_t)(c->sub[j] - cases));
        if (line && !c->hidden) {
            char l[320];
            snprintf(l, sizeof l, "gpu | %s | %s | %s | %llu", c->cmd, c->var, c->pipe, (unsigned long long)c->size);
            line(ctx, l);
        }
    }
    ncases = 0;
    listing = 1;
    list_line = line;
    list_ctx = ctx;
    cpu_fingerprint = h;
    cpu_cases();
    h = cpu_fingerprint;
    listing = 0;
    list_line = NULL;
    has_eds3_blend = had[0];
    has_eds3_mask = had[1];
    has_pushdesc = had[2];
    has_descbuf = had[3];
    return h;
}

/* -> 1 if the code's case set is VKCOST_CASES's; else 0, with what to do said */
static int case_set_current(uint64_t fp)
{
    if (fp == VKCOST_CASES_FINGERPRINT)
        return 1;
    fprintf(stderr,
            "vkcost: the case set's fingerprint is %016llx, not cases %d's %016llx: a case, an N or a constant of the "
            "method changed. That is a new case set: in vkcost.c, add 1 to VKCOST_CASES and VKCOST_VERSION and set "
            "VKCOST_CASES_FINGERPRINT to 0x%016llxull (README.md, \"Versions\")\n",
            (unsigned long long)fp, VKCOST_CASES, (unsigned long long)VKCOST_CASES_FINGERPRINT,
            (unsigned long long)fp);
    return 0;
}

/* ---- --missing-from RESULTS: only the cases a results folder lacks (README.md, "Completing older results") ---- */

/* The case sets a --missing-from run completes besides the code's own, and for each the cases the code's set
 * measures otherwise: those run again although the folder has rows of them. Kept beside README.md's "Versions"
 * table: a new case set adds the one before it here. */
typedef struct {
    const char *cmd, *var; /* var NULL: every case of cmd */
} VkcChanged;
typedef struct {
    int cases;
    const VkcChanged *changed;
    int nchanged;
} VkcCompletes;
static const VkcCompletes vkc_completes[] = {
    {1, NULL, 0}, /* 1 to 2: the pair dispatch+barrier added, no case changed */
};

#define VKC_MISSING_KEYS 4096 /* the folder's cases that have gpu or cpu rows */
typedef struct {
    char cmd[64], var[112], pipe[48]; /* a Case's sizes */
    int cpu;                          /* its rows are metric cpu, else gpu */
    int whole;                        /* no field was longer than its size (else it is no case of this vkcost) */
    int matched;                      /* a case of the code's set is it */
} VkcKey;
static struct {
    int loaded, counted;
    int cases;                             /* the folder's case set */
    const VkcChanged *changed;             /* its cases measured otherwise since, which run again */
    int nchanged;
    long rows;                             /* vkcost.csv's rows */
    char ids[512], driver[512], lib[1024]; /* device.txt's ids:, driver: and driver-library: ("" none), no added note */
    VkcKey key[VKC_MISSING_KEYS];
    int nkey;
    int total, cpu_run, gpu_run;           /* the case set's cases; the CPU and GPU cases this run measures */
} miss;

/* a line of F into BUF (N bytes) without its line end -> its length; -1 at the end of the file; -2 for a line that
 * does not fit (BUF holds its start, the rest is read and dropped) */
static long read_line(FILE *f, char *buf, size_t n)
{
    if (!fgets(buf, (int)n, f))
        return -1;
    size_t len = strlen(buf);
    if ((!len || buf[len - 1] != '\n') && !feof(f)) {
        int c;
        while ((c = fgetc(f)) != EOF && c != '\n')
            ;
        return -2;
    }
    while (len && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
        buf[--len] = 0;
    return (long)len;
}

/* LINE's comma-separated fields, split in place, into F (up to MAX of them) -> how many it has: a field in double
 * quotes may hold commas, and a quote doubled in it is one quote (csv_text's and Python's csv) */
static int csv_fields(char *line, char **f, int max)
{
    int n = 0;
    char *r = line, *w = line;
    for (;;) {
        char *start = w;
        if (*r == '"') {
            for (r++; *r; r++) {
                if (*r == '"' && r[1] != '"') {
                    r++;
                    break;
                }
                if (*r == '"')
                    r++;
                *w++ = *r;
            }
        }
        while (*r && *r != ',')
            *w++ = *r++;
        int more = *r == ',';
        *w++ = 0;
        if (n < max)
            f[n] = start;
        n++;
        if (!more)
            return n;
        r++;
    }
}

/* a value of device.txt without the note " (added: ...)" a results folder gives a line its runs predate */
static void cut_added(char *value)
{
    char *a = strstr(value, " (added: ");
    if (a)
        *a = 0;
}

/* the case set N of a vkcost: line's VALUE ("version 3, cases 2 (...)", "cases 1") -> 1, or 0 for none */
static int cases_of(const char *value, int *n)
{
    for (const char *c = strstr(value, "cases "); c; c = strstr(c + 1, "cases ")) {
        char *end;
        long v = strtol(c + 6, &end, 10);
        if ((c == value || c[-1] == ' ' || c[-1] == ',') && end > c + 6 && c[6] >= '0' && c[6] <= '9' &&
            (!*end || *end == ' ' || *end == ',') && v >= 0 && v < 1000000) {
            *n = (int)v;
            return 1;
        }
    }
    return 0;
}

/* the SHA-256 of a driver-library: VALUE ("PATH (sha256 HEX, ...") into HEX -> 1, or 0 for none */
static int lib_sha(const char *value, char *hex)
{
    const char *s = strstr(value, "(sha256 ");
    if (!s || strspn(s + 8, "0123456789abcdef") != 64)
        return 0;
    memcpy(hex, s + 8, 64);
    hex[64] = 0;
    return 1;
}

/* the case sets a --missing-from run completes, in words ("case sets 1 and 2") */
static void completes_words(char *w, size_t n)
{
    int count = (int)COUNT(vkc_completes) + 1;
    size_t o = (size_t)snprintf(w, n, "case set%s", count > 1 ? "s" : "");
    for (int i = 0; i < count && o < n; i++)
        o += (size_t)snprintf(w + o, n - o, "%s%d", !i ? " " : i == count - 1 ? " and " : ", ",
                              i < count - 1 ? vkc_completes[i].cases : VKCOST_CASES);
}

/* the folder's case CMD VAR PIPE, cpu (CPU 1) or gpu (0) rows, or NULL */
static VkcKey *missing_key(const char *cmd, const char *var, const char *pipe, int cpu)
{
    for (int i = 0; i < miss.nkey; i++) {
        VkcKey *k = &miss.key[i];
        if (k->cpu == cpu && k->whole && !strcmp(k->cmd, cmd) && !strcmp(k->var, var) && !strcmp(k->pipe, pipe))
            return k;
    }
    return NULL;
}

static int missing_changed(const char *cmd, const char *var)
{
    for (int i = 0; i < miss.nchanged; i++)
        if (!strcmp(miss.changed[i].cmd, cmd) && (!miss.changed[i].var || !strcmp(miss.changed[i].var, var)))
            return 1;
    return 0;
}

/* does the folder lack the case CMD VAR PIPE (its main metric: cpu for CPU 1, else gpu), or did it change since? */
static int missing_case(const char *cmd, const char *var, const char *pipe, int cpu)
{
    return !missing_key(cmd, var, pipe, cpu) || missing_changed(cmd, var);
}

static int only_gpu(const Case *c)
{
    return !opt.only || strstr(c->cmd, opt.only) || strstr(c->var, opt.only) || strstr(c->pipe, opt.only);
}

/* under counting (missing_read): a CPU case of the code's set */
static void missing_count_cpu(const char *cmd, const char *var)
{
    VkcKey *k = missing_key(cmd, var, "", 1);
    miss.total++;
    if (k)
        k->matched = 1;
    if (missing_case(cmd, var, "", 1) && (!opt.only || strstr(cmd, opt.only) || strstr(var, opt.only)))
        miss.cpu_run++;
}

/* RESULTS/device.txt: its case set, which this vkcost must complete, and its ids:, driver: and driver-library:
 * values -> 1, or 0 with why said */
static int missing_device_txt(FILE *f, const char *dir)
{
    static const char *const want[4] = {"vkcost: ", "ids: ", "driver: ", "driver-library: "};
    char line[8192], vk[512] = "", can[64];
    char *to[4] = {vk, miss.ids, miss.driver, miss.lib};
    const size_t size[4] = {sizeof vk, sizeof miss.ids, sizeof miss.driver, sizeof miss.lib};
    int seen[4] = {0, 0, 0, 0};
    long len;
    completes_words(can, sizeof can);
    while ((len = read_line(f, line, sizeof line)) != -1)
        for (int i = 0; i < 4; i++)
            if (!seen[i] && !strncmp(line, want[i], strlen(want[i]))) {
                if (len == -2 || strlen(line + strlen(want[i])) >= size[i]) {
                    fprintf(stderr, "vkcost: --missing-from %s: its device.txt's %sline is longer than the %zu "
                                    "bytes this vkcost reads\n", dir, want[i], size[i] - 1);
                    return 0;
                }
                seen[i] = 1;
                snprintf(to[i], size[i], "%s", line + strlen(want[i]));
                cut_added(to[i]);
            }
    if (!seen[0]) {
        fprintf(stderr, "vkcost: --missing-from %s: its device.txt has no vkcost: line, so its case set is none (a "
                        "vkcost from before versions); this vkcost completes %s\n", dir, can);
        return 0;
    }
    if (!cases_of(vk, &miss.cases)) {
        fprintf(stderr, "vkcost: --missing-from %s: its device.txt's vkcost: line names no case set (vkcost: %s); "
                        "this vkcost completes %s\n", dir, vk, can);
        return 0;
    }
    if (miss.cases > VKCOST_CASES) {
        fprintf(stderr, "vkcost: --missing-from %s: its case set is %d, newer than this vkcost's %d; this vkcost "
                        "completes %s\n", dir, miss.cases, VKCOST_CASES, can);
        return 0;
    }
    if (miss.cases == VKCOST_CASES)
        return 1;
    for (size_t i = 0; i < COUNT(vkc_completes); i++)
        if (vkc_completes[i].cases == miss.cases) {
            miss.changed = vkc_completes[i].changed;
            miss.nchanged = vkc_completes[i].nchanged;
            return 1;
        }
    fprintf(stderr, "vkcost: --missing-from %s: its case set is %d, which this vkcost (case set %d) cannot complete; "
                    "it completes %s\n", dir, miss.cases, VKCOST_CASES, can);
    return 0;
}

/* RESULTS/vkcost.csv: each case with a gpu or cpu row -> 1, or 0 with why said */
static int missing_csv(FILE *f, const char *dir)
{
    static const char *const names[5] = {"command", "variant", "pipeline", "metric", "cases"};
    char line[8192], head[8192], *fld[64];
    int col[5] = {-1, -1, -1, -1, -1};
    long len = read_line(f, line, sizeof line);
    if (len < 0) {
        fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv %s\n", dir,
                len == -1 ? "is empty" : "has a first line longer than 8191 bytes");
        return 0;
    }
    snprintf(head, sizeof head, "%s", line);
    int nf = csv_fields(line, fld, 64);
    for (int i = 0; i < nf && i < 64; i++)
        for (int j = 0; j < 5; j++)
            if (!strcmp(fld[i], names[j]))
                col[j] = i;
    for (int j = 0; j < 4; j++)
        if (col[j] < 0) {
            fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv's first line has no %s column: %s\n", dir,
                    names[j], head);
            return 0;
        }
    int need = 0;
    for (int j = 0; j < 5; j++)
        if (col[j] >= need)
            need = col[j] + 1;
    for (long at = 2; (len = read_line(f, line, sizeof line)) != -1; at++) {
        if (len == -2) {
            fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv's line %ld is longer than 8191 bytes\n", dir,
                    at);
            return 0;
        }
        if (!len)
            continue;
        nf = csv_fields(line, fld, 64);
        if (nf < need || nf > 64) {
            fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv's line %ld has %d fields, its first line "
                            "names %d\n", dir, at, nf, need);
            return 0;
        }
        miss.rows++;
        if (col[4] >= 0 && fld[col[4]][0]) {
            char *end;
            long rc = strtol(fld[col[4]], &end, 10);
            if (*end || rc != miss.cases) {
                fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv's line %ld is a row of case set %s, its "
                                "device.txt says %d: the two files are of different runs\n", dir, at, fld[col[4]],
                        miss.cases);
                return 0;
            }
        }
        const char *metric = fld[col[3]];
        int cpu = !strcmp(metric, "cpu");
        if (!cpu && strcmp(metric, "gpu"))
            continue;
        const char *cmd = fld[col[0]], *var = fld[col[1]], *pipe = fld[col[2]];
        int whole = strlen(cmd) < sizeof miss.key[0].cmd && strlen(var) < sizeof miss.key[0].var &&
                    strlen(pipe) < sizeof miss.key[0].pipe;
        if (whole && missing_key(cmd, var, pipe, cpu))
            continue;
        if (miss.nkey == VKC_MISSING_KEYS) {
            fprintf(stderr, "vkcost: --missing-from %s: its vkcost.csv has more than %d cases, the most this vkcost "
                            "reads\n", dir, VKC_MISSING_KEYS);
            return 0;
        }
        VkcKey *k = &miss.key[miss.nkey++];
        snprintf(k->cmd, sizeof k->cmd, "%s", cmd);
        snprintf(k->var, sizeof k->var, "%s", var);
        snprintf(k->pipe, sizeof k->pipe, "%s", pipe);
        k->cpu = cpu;
        k->whole = whole;
        k->matched = 0;
    }
    return 1;
}

/* Read the results folder O->missing_from, with no device: its case set, which this vkcost must complete, and the
 * cases it has; count the code's cases it lacks (those that match --only) and list its cases the code's set dropped
 * -> 1, or 0 with why said: no device.txt or vkcost.csv, a case set this vkcost cannot complete, nothing to measure */
static int missing_read(const VkcOptions *o)
{
    const char *dir = o->missing_from;
    char path[1024];
    FILE *dev, *csv = NULL;
    opt = *o;
    memset(&miss, 0, sizeof miss);
    snprintf(path, sizeof path, "%s/device.txt", dir);
    dev = fopen(path, "r");
    if (dev) {
        snprintf(path, sizeof path, "%s/vkcost.csv", dir);
        csv = fopen(path, "r");
    }
    if (!dev || !csv) {
        fprintf(stderr, "vkcost: --missing-from %s: %s cannot be read (%s): a results folder holds device.txt and "
                        "vkcost.csv (README.md, \"The result folder\")\n", dir, path, strerror(errno));
        if (dev)
            fclose(dev);
        return 0;
    }
    int ok = missing_device_txt(dev, dir) && missing_csv(csv, dir);
    fclose(dev);
    fclose(csv);
    if (!ok)
        return 0;

    /* the code's cases, every optional feature on as in the fingerprint: which the folder has, which it lacks */
    const int had[4] = {has_eds3_blend, has_eds3_mask, has_pushdesc, has_descbuf};
    has_eds3_blend = has_eds3_mask = has_pushdesc = has_descbuf = 1;
    ncases = 0;
    build_cases();
    int gpu_lacked = 0;
    for (int i = 0; i < ncases; i++) {
        const Case *c = &cases[i];
        if (c->hidden)
            continue;
        VkcKey *k = missing_key(c->cmd, c->var, c->pipe, 0);
        miss.total++;
        if (k)
            k->matched = 1;
        if (missing_case(c->cmd, c->var, c->pipe, 0) && only_gpu(c))
            gpu_lacked++;
    }
    ncases = 0;
    listing = counting = 1;
    cpu_cases();
    listing = counting = 0;
    has_eds3_blend = had[0];
    has_eds3_mask = had[1];
    has_pushdesc = had[2];
    has_descbuf = had[3];

    int dropped = 0;
    for (int i = 0; i < miss.nkey; i++)
        dropped += !miss.key[i].matched;
    if (dropped) {
        fprintf(stderr, "vkcost: --missing-from %s: case set %d has none of these %d of its cases; their rows stay "
                        "there and none is measured:\n", dir, VKCOST_CASES, dropped);
        for (int i = 0; i < miss.nkey; i++)
            if (!miss.key[i].matched)
                fprintf(stderr, "  %s | %s | %s | %s%s\n", miss.key[i].cpu ? "cpu" : "gpu", miss.key[i].cmd,
                        miss.key[i].var, miss.key[i].pipe, miss.key[i].whole ? "" : " (a field cut here)");
    }
    if (!gpu_lacked && !miss.cpu_run) {
        fprintf(stderr, "vkcost: --missing-from %s: nothing to measure: its %ld rows of case set %d have every case of "
                        "case set %d%s%s%s, so this run would record nothing\n", dir, miss.rows, miss.cases,
                VKCOST_CASES, opt.only ? " that --only " : "", opt.only ? opt.only : "", opt.only ? " matches" : "");
        return 0;
    }
    fprintf(stderr, "vkcost: --missing-from %s: case set %d, %ld rows; it lacks %d of case set %d's %d cases (%d GPU, %d "
                    "CPU)%s%s%s, the GPU ones run where this device has their features\n", dir, miss.cases, miss.rows,
            gpu_lacked + miss.cpu_run, VKCOST_CASES, miss.total, gpu_lacked, miss.cpu_run,
            opt.only ? " that --only " : "", opt.only ? opt.only : "", opt.only ? " matches" : "");
    miss.loaded = 1;
    return 1;
}

/* With the device open and its cases built: the folder is this device's and driver's (ids:, driver:, and the driver
 * library's SHA-256), and the cases this run measures are counted -> 1, or 0 with both values said */
static int missing_on_device(void)
{
    const char *dir = opt.missing_from;
    char a[65], b[65];
    if (strcmp(miss.ids, now_ids)) {
        fprintf(stderr, "vkcost: --missing-from %s is another GPU's: its ids: line is \"%s\", this device's is \"%s\"\n",
                dir, miss.ids[0] ? miss.ids : "(none)", now_ids);
        return 0;
    }
    if (strcmp(miss.driver, now_driver)) {
        fprintf(stderr, "vkcost: --missing-from %s is another driver's: its driver: line is \"%s\", this run's is "
                        "\"%s\"\n", dir, miss.driver[0] ? miss.driver : "(none)", now_driver);
        return 0;
    }
    int la = lib_sha(miss.lib, a), lb = lib_sha(now_lib, b);
    if (!miss.lib[0] != !now_lib[0] || (miss.lib[0] && (!la || !lb || strcmp(a, b)))) {
        fprintf(stderr, "vkcost: --missing-from %s ran another driver: its driver-library: line is %s, this run's is "
                        "%s\n", dir, miss.lib[0] ? miss.lib : "none (the system loader's driver)",
                now_lib[0] ? now_lib : "none (the system loader's driver)");
        return 0;
    }
    miss.gpu_run = 0;
    for (int i = 0; i < ncases; i++)
        if (!cases[i].hidden && only_gpu(&cases[i]) && missing_case(cases[i].cmd, cases[i].var, cases[i].pipe, 0))
            miss.gpu_run++;
    miss.counted = 1;
    if (!miss.gpu_run && !miss.cpu_run) {
        fprintf(stderr, "vkcost: --missing-from %s: nothing to measure on this device: every case of case set %d that "
                        "it lacks needs a feature this device does not have (device.txt says which)\n", dir,
                VKCOST_CASES);
        return 0;
    }
    return 1;
}

/* device.txt's run: line */
static void run_line(const char *more)
{
    dev_line("run: runs %d, n 1 to %u, seed %u, only %s, validation %s%s", opt.runs, opt.nmax, opt.seed,
             opt.only ? opt.only : "(every case)", opt.validate ? "on" : "off", more);
}

/* A --missing-from run's run: line, with the cases it measures once they are known, then device.txt's lines held
 * back since (dev_line); also at exit, should the device end the run before */
static void missing_release(void)
{
    if (!holding)
        return;
    holding = 0;
    char more[1280], counts[96] = "";
    if (miss.counted)
        snprintf(counts, sizeof counts, ", %d of case set %d's %d cases", miss.gpu_run + miss.cpu_run, VKCOST_CASES,
                 miss.total);
    snprintf(more, sizeof more, ", missing-from %s (case set %d%s)", opt.missing_from, miss.cases, counts);
    run_line(more);
    for (size_t at = 0; at < held_len; at += strlen(held + at) + 1)
        out.device(out.ctx, held + at);
    free(held);
    held = NULL;
    held_len = held_cap = 0;
}

/* ---- the measure ---- */

/* The version, the case set and every case of it, with no device -> 0, or 2 when the code's case set
 * is not VKCOST_CASES's */
static int vkc_list(void (*line)(void *ctx, const char *line), void *ctx)
{
    char l[160];
    uint64_t fp = case_set_fingerprint(NULL, NULL);
    snprintf(l, sizeof l, "vkcost: version %d, cases %d (fingerprint %016llx)", VKCOST_VERSION, VKCOST_CASES,
             (unsigned long long)fp);
    line(ctx, l);
    case_set_fingerprint(line, ctx);
    return case_set_current(fp) ? 0 : 2;
}

/* Measure the cases (O's only: those that match, and with missing_from those its folder lacks) on the first
 * discrete GPU, else the first one, and give device.txt's lines and vkcost.csv's rows to S -> 0, or 2 when the
 * code's case set is not VKCOST_CASES's or missing_from's folder is refused (nothing measured) */
static int vkc_measure(const VkcOptions *o, const VkcSink *s)
{
    opt = *o;
    out = *s;
    uint64_t fp = case_set_fingerprint(NULL, NULL);
    if (!case_set_current(fp))
        return 2;
    if (opt.missing_from && !miss.loaded && !missing_read(o))
        return 2;
    char when[32], os[192];
    time_t now = time(NULL);
    strftime(when, sizeof when, "%Y-%m-%dT%H:%M:%SZ", gmtime(&now));
    os_words(os, sizeof os);
    dev_line("vkcost: version %d, cases %d (fingerprint %016llx)", VKCOST_VERSION, VKCOST_CASES,
             (unsigned long long)fp);
    dev_line("measured: %s", when);
    if (opt.missing_from) {
        holding = 1; /* missing_release() writes the run: line once the device says which cases run */
        atexit(missing_release);
    } else
        run_line("");
    dev_line("os: %s", os);
    if (!load_driver()) {
        missing_release();
        return 2;
    }
    char phone[512];
    android_words(phone, sizeof phone);
    if (*phone)
        dev_line("android: %s", phone);
    init();
    build_cases();
    if (opt.missing_from) {
        int ok = missing_on_device();
        missing_release();
        if (!ok)
            return 2;
    }

    /* warm the clocks: heavy dispatches for VKC_WARMUP_NS, in submits of up to 64 that grow from one while a submit
     * stays under VKC_WARMUP_SUBMIT_NS: a phone's GPU takes a second over 64, and its watchdog ends the device */
    double t0 = now_ns();
    int per = 1;
    while (now_ns() - t0 < VKC_WARMUP_NS) {
        begin_cb();
        p_vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, PL, 0, 1, &setA[0], 0, NULL);
        p_vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, Cp[2]);
        for (int i = 0; i < per; i++)
            p_vkCmdDispatch(cb, 16384, 1, 1);
        CK(p_vkEndCommandBuffer(cb));
        double s0 = now_ns();
        submit_wait(cb);
        double took = now_ns() - s0;
        if (took < VKC_WARMUP_SUBMIT_NS / 2 && per < 64)
            per *= 2;
        else if (took > VKC_WARMUP_SUBMIT_NS && per > 1)
            per /= 2;
    }

    static int order[COUNT(cases)];
    for (int i = 0; i < ncases; i++)
        order[i] = i;
    uint32_t r = opt.seed;
    for (int i = ncases - 1; opt.seed && i > 0; i--) { /* Fisher-Yates with a 32-bit LCG (Numerical Recipes) */
        r = r * 1664525u + 1013904223u;
        int j = (int)(((uint64_t)r * (uint64_t)(i + 1)) >> 32), t = order[i];
        order[i] = order[j];
        order[j] = t;
    }
    int done = 0;
    for (int oi = 0; oi < ncases; oi++) {
        const Case *c = &cases[order[oi]];
        if (c->hidden)
            continue;
        if (!only_gpu(c) || (opt.missing_from && !missing_case(c->cmd, c->var, c->pipe, 0)))
            continue;
        measure(c);
        done++;
    }
    cpu_cases();
    fprintf(stderr, "%d GPU cases\n", done);
    p_vkDeviceWaitIdle(dev);
    return 0;
}

/* ---- the command line and the files ---- */

typedef struct {
    FILE *dev, *csv;
} Files;

static void file_device(void *ctx, const char *line)
{
    Files *f = ctx;
    fprintf(f->dev, "%s\n", line);
    fflush(f->dev);
}

/* a CSV text field: in double quotes, a quote doubled */
static void csv_text(FILE *f, const char *s)
{
    fputc('"', f);
    for (; *s; s++) {
        if (*s == '"')
            fputc('"', f);
        fputc(*s, f);
    }
    fputc('"', f);
}

static void file_row(void *ctx, const VkcRow *r)
{
    Files *f = ctx;
    csv_text(f->csv, r->cmd);
    fputc(',', f->csv);
    csv_text(f->csv, r->var);
    fprintf(f->csv, ",%llu,", (unsigned long long)r->size);
    csv_text(f->csv, r->pipe);
    fprintf(f->csv, ",%s,%u,%.2f,", r->metric, r->n, r->median);
    if (r->spread)
        fprintf(f->csv, "%.2f,%.2f", r->p5, r->p95);
    else
        fputc(',', f->csv);
    fprintf(f->csv, ",%d,%d\n", r->runs, VKCOST_CASES);
    fflush(f->csv);
}

static void stdout_line(void *ctx, const char *line)
{
    (void)ctx;
    printf("%s\n", line);
}

/* VALUE as a whole number from LO to HI into *V -> 1; else 0, with the option and the value said */
static int arg_number(const char *name, const char *value, unsigned long lo, unsigned long hi, unsigned long *v)
{
    char *end;
    unsigned long n = strtoul(value, &end, 10);
    if (!*value || *end || value[0] == '-' || n < lo || n > hi) {
        fprintf(stderr, "vkcost: %s %s is not a whole number from %lu to %lu\n", name, value, lo, hi);
        return 0;
    }
    *v = n;
    return 1;
}

int main(int argc, char **argv)
{
    static const char usage[] =
        "usage: vkcost [--out DIR] [--only SUBSTRING] [--quick] [--runs N] [--seed N] [--validate] [--driver LIBRARY]\n"
        "              [--missing-from RESULTS]\n"
        "       vkcost --list\n";
    const char *dir = "results";
    VkcOptions o = {VKC_RUNS_DEFAULT, VKC_NMAX, NULL, 0, 0, NULL, NULL};
    unsigned long n;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--list")) {
            if (argc != 2) {
                fprintf(stderr, "vkcost: --list takes no other option\n%s", usage);
                return 2;
            }
            return vkc_list(stdout_line, NULL);
        }
        if (!strcmp(argv[i], "--out") && i + 1 < argc)
            dir = argv[++i];
        else if (!strcmp(argv[i], "--only") && i + 1 < argc)
            o.only = argv[++i];
        else if (!strcmp(argv[i], "--quick")) {
            o.runs = 3;
            o.nmax = 16;
        } else if (!strcmp(argv[i], "--runs") && i + 1 < argc) {
            if (!arg_number("--runs", argv[++i], 1, VKC_RUNS_MAX, &n))
                return 2;
            o.runs = (int)n;
        } else if (!strcmp(argv[i], "--seed") && i + 1 < argc) {
            if (!arg_number("--seed", argv[++i], 0, 0xffffffffu, &n))
                return 2;
            o.seed = (unsigned)n;
        } else if (!strcmp(argv[i], "--validate"))
            o.validate = 1;
        else if (!strcmp(argv[i], "--driver") && i + 1 < argc) {
#ifdef _WIN32
            fprintf(stderr, "vkcost: --driver %s: loading a driver library is for Linux and Android (dlopen)\n",
                    argv[i + 1]);
            return 2;
#else
            o.driver = argv[++i];
#endif
        } else if (!strcmp(argv[i], "--missing-from") && i + 1 < argc)
            o.missing_from = argv[++i];
        else {
            fprintf(stderr, "vkcost: %s is not an option here\n%s", argv[i], usage);
            return 2;
        }
    }
    /* a results folder that cannot be completed is refused before the run's own folder is made */
    if (o.missing_from && !missing_read(&o))
        return 2;
    char path[512];
    Files f;
    snprintf(path, sizeof path, "%s", dir);
    for (char *c = path + 1;; c++) { /* DIR and the folders above it */
        char was = *c;
#ifdef _WIN32
        if (was == '/' || was == '\\' || was == 0) {
#else
        if (was == '/' || was == 0) {
#endif
            *c = 0;
#ifdef _WIN32
            int bad = _mkdir(path) && errno != EEXIST;
#else
            int bad = mkdir(path, 0777) && errno != EEXIST;
#endif
            if (bad) {
                fprintf(stderr, "vkcost: cannot make the folder %s: %s\n", path, strerror(errno));
                return 1;
            }
            *c = was;
        }
        if (!was)
            break;
    }
    snprintf(path, sizeof path, "%s/device.txt", dir);
    f.dev = fopen(path, "w");
    snprintf(path, sizeof path, "%s/vkcost.csv", dir);
    f.csv = fopen(path, "w");
    if (!f.dev || !f.csv) {
        fprintf(stderr, "vkcost: cannot write device.txt and vkcost.csv in %s\n", dir);
        return 1;
    }
    fprintf(f.csv, "command,variant,size,pipeline,metric,n,median_ns,p5_ns,p95_ns,runs,cases\n");
    VkcSink s = {&f, file_device, file_row};
    int rc = vkc_measure(&o, &s);
    missing_release();
    fclose(f.dev);
    fclose(f.csv);
    return rc;
}
