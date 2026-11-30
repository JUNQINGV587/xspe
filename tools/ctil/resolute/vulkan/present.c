/* present.c - the vulkan resolute's device layer: device, frames, targets, presentation.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * What the presenter (src/present) cannot say in Vulkan commands alone:
 * the instance and the device, the images the RSX surfaces become, a
 * host-visible upload buffer, the frame's command buffer and its
 * submission, and showing an image: blitted to the SDL3 window's swapchain
 * (built with CTIL_HAVE_SDL3, tools/ctil/resolute/sdl3), or to an
 * offscreen image that is read back (headless), whose pixels the
 * description can read and dump as a PPM.
 *
 * Layouts: colour targets stay in COLOR_ATTACHMENT_OPTIMAL, depth targets
 * in DEPTH_ATTACHMENT_OPTIMAL or DEPTH_STENCIL_ATTACHMENT_OPTIMAL, between
 * and within frames; a frame ends with the shown image blitted out and put
 * back. One frame is in flight: frame_begin waits for the last one.
 *
 * Environment: KIT_VK_DEVICE=<n> (CTIL_ENV) picks a physical device (default: the
 * first discrete GPU); KIT_PRESENT_DUMP=<dir> writes every headless frame
 * as <dir>/frame-NNNNN.ppm.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vulkan/vulkan.h>

#include "vulkan.h"

#ifdef CTIL_HAVE_SDL3
#include "sdl3.h"
#endif

extern VkDevice CTIL_N(vk_device);    /* vulkan.c: extension commands are looked up through it */

#define MAX_IMAGES 64
#define UPLOAD_SIZE (16u << 20)

struct target {
	VkImage image;
	VkImageView view;
	VkDeviceMemory mem;
	uint32_t width, height, format, depth;
	VkImageLayout layout;
};

static struct {
	int open, window;
	VkInstance inst;
	VkPhysicalDevice pd;
	VkDevice dev;
	VkQueue queue;
	uint32_t family;
	VkCommandPool pool;
	VkCommandBuffer cb;
	VkFence fence;
	int recording, submitted;
	uint32_t width, height, frames;
	/* window */
	VkSurfaceKHR surface;
	VkSwapchainKHR swapchain;
	VkImage sc_images[8];
	uint32_t sc_count;
	VkExtent2D sc_extent;
	VkSemaphore acquired, rendered;
	/* headless: the shown image and its read-back copy */
	struct target out;
	VkBuffer read_buf;
	VkDeviceMemory read_mem;
	uint8_t *read_ptr;
	/* render targets, the upload buffer, the empty pipeline layout */
	struct target img[MAX_IMAGES];
	uint32_t nimg;
	VkBuffer up_buf;
	VkDeviceMemory up_mem;
	uint8_t *up_ptr;
	VkPipelineLayout layout;
} P;

static void fail(const char *what, VkResult r)
{
	fprintf(stderr, "present: %s failed (%d)\n", what, (int)r);
}

static int32_t memory_type(uint32_t bits, VkMemoryPropertyFlags want)
{
	VkPhysicalDeviceMemoryProperties mp;
	uint32_t i;
	vkGetPhysicalDeviceMemoryProperties(P.pd, &mp);
	for (i = 0; i < mp.memoryTypeCount; i++)
		if ((bits & (1u << i)) && (mp.memoryTypes[i].propertyFlags & want) == want)
			return (int32_t)i;
	return -1;
}

static int alloc_bind(VkMemoryRequirements *req, VkMemoryPropertyFlags want, VkDeviceMemory *mem)
{
	VkMemoryAllocateInfo ai;
	int32_t t = memory_type(req->memoryTypeBits, want);
	VkResult r;
	if (t < 0)
		return -1;
	memset(&ai, 0, sizeof ai);
	ai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
	ai.allocationSize = req->size;
	ai.memoryTypeIndex = (uint32_t)t;
	r = vkAllocateMemory(P.dev, &ai, NULL, mem);
	if (r != VK_SUCCESS) {
		fail("vkAllocateMemory", r);
		return -1;
	}
	return 0;
}

static int make_buffer(VkDeviceSize size, VkBufferUsageFlags usage, VkBuffer *buf, VkDeviceMemory *mem,
	uint8_t **ptr)
{
	VkBufferCreateInfo bi;
	VkMemoryRequirements req;
	void *p;
	memset(&bi, 0, sizeof bi);
	bi.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
	bi.size = size;
	bi.usage = usage;
	if (vkCreateBuffer(P.dev, &bi, NULL, buf) != VK_SUCCESS)
		return -1;
	vkGetBufferMemoryRequirements(P.dev, *buf, &req);
	if (alloc_bind(&req, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, mem))
		return -1;
	vkBindBufferMemory(P.dev, *buf, *mem, 0);
	if (vkMapMemory(P.dev, *mem, 0, size, 0, &p) != VK_SUCCESS)
		return -1;
	*ptr = p;
	return 0;
}

static int is_depth(uint32_t format)
{
	return format == VK_FORMAT_D16_UNORM || format == VK_FORMAT_D24_UNORM_S8_UINT ||
		format == VK_FORMAT_D32_SFLOAT || format == VK_FORMAT_D32_SFLOAT_S8_UINT ||
		format == VK_FORMAT_X8_D24_UNORM_PACK32;
}

static int has_stencil(uint32_t format)
{
	return format == VK_FORMAT_D24_UNORM_S8_UINT || format == VK_FORMAT_D32_SFLOAT_S8_UINT;
}

static VkImageAspectFlags aspects(uint32_t format)
{
	if (!is_depth(format))
		return VK_IMAGE_ASPECT_COLOR_BIT;
	return VK_IMAGE_ASPECT_DEPTH_BIT | (has_stencil(format) ? VK_IMAGE_ASPECT_STENCIL_BIT : 0);
}

static void barrier(VkCommandBuffer cb, VkImage image, uint32_t format, VkImageLayout from, VkImageLayout to)
{
	VkImageMemoryBarrier b;
	memset(&b, 0, sizeof b);
	b.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
	b.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT;
	b.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	b.oldLayout = from;
	b.newLayout = to;
	b.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	b.image = image;
	b.subresourceRange.aspectMask = aspects(format);
	b.subresourceRange.levelCount = 1;
	b.subresourceRange.layerCount = 1;
	vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0,
		NULL, 0, NULL, 1, &b);
}

static int make_image(struct target *t, uint32_t width, uint32_t height, uint32_t format, VkImageUsageFlags usage)
{
	VkImageCreateInfo ii;
	VkImageViewCreateInfo vi;
	VkMemoryRequirements req;
	VkResult r;
	memset(t, 0, sizeof *t);
	memset(&ii, 0, sizeof ii);
	ii.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
	ii.imageType = VK_IMAGE_TYPE_2D;
	ii.format = (VkFormat)format;
	ii.extent.width = width;
	ii.extent.height = height;
	ii.extent.depth = 1;
	ii.mipLevels = 1;
	ii.arrayLayers = 1;
	ii.samples = VK_SAMPLE_COUNT_1_BIT;
	ii.tiling = VK_IMAGE_TILING_OPTIMAL;
	ii.usage = usage;
	ii.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
	r = vkCreateImage(P.dev, &ii, NULL, &t->image);
	if (r != VK_SUCCESS) {
		fail("vkCreateImage", r);
		return -1;
	}
	vkGetImageMemoryRequirements(P.dev, t->image, &req);
	if (alloc_bind(&req, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, &t->mem))
		return -1;
	vkBindImageMemory(P.dev, t->image, t->mem, 0);
	t->width = width;
	t->height = height;
	t->format = format;
	t->depth = (uint32_t)is_depth(format);
	t->layout = VK_IMAGE_LAYOUT_UNDEFINED;
	if (!(usage & (VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT)))
		return 0;       /* a transfer image: no view */
	memset(&vi, 0, sizeof vi);
	vi.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
	vi.image = t->image;
	vi.viewType = VK_IMAGE_VIEW_TYPE_2D;
	vi.format = (VkFormat)format;
	vi.subresourceRange.aspectMask = aspects(format);
	vi.subresourceRange.levelCount = 1;
	vi.subresourceRange.layerCount = 1;
	r = vkCreateImageView(P.dev, &vi, NULL, &t->view);
	if (r != VK_SUCCESS) {
		fail("vkCreateImageView", r);
		return -1;
	}
	return 0;
}

static void destroy_image(struct target *t)
{
	if (t->view)
		vkDestroyImageView(P.dev, t->view, NULL);
	if (t->image)
		vkDestroyImage(P.dev, t->image, NULL);
	if (t->mem)
		vkFreeMemory(P.dev, t->mem, NULL);
	memset(t, 0, sizeof *t);
}

/* run one command buffer to completion (set-up work outside frames) */
static VkCommandBuffer one_shot_begin(void)
{
	VkCommandBufferAllocateInfo ai;
	VkCommandBufferBeginInfo bi;
	VkCommandBuffer cb;
	memset(&ai, 0, sizeof ai);
	ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
	ai.commandPool = P.pool;
	ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
	ai.commandBufferCount = 1;
	if (vkAllocateCommandBuffers(P.dev, &ai, &cb) != VK_SUCCESS)
		return VK_NULL_HANDLE;
	memset(&bi, 0, sizeof bi);
	bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
	bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
	vkBeginCommandBuffer(cb, &bi);
	return cb;
}

static void one_shot_end(VkCommandBuffer cb)
{
	VkSubmitInfo si;
	vkEndCommandBuffer(cb);
	memset(&si, 0, sizeof si);
	si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
	si.commandBufferCount = 1;
	si.pCommandBuffers = &cb;
	vkQueueSubmit(P.queue, 1, &si, VK_NULL_HANDLE);
	vkQueueWaitIdle(P.queue);
	vkFreeCommandBuffers(P.dev, P.pool, 1, &cb);
}

static VkImageLayout attachment_layout(uint32_t format)
{
	if (!is_depth(format))
		return VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
	return has_stencil(format) ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
				   : VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL;
}

/* ---- the instance and the device -------------------------------------------------------- */

static int has_extension(VkExtensionProperties *ext, uint32_t n, const char *name)
{
	uint32_t i;
	for (i = 0; i < n; i++)
		if (!strcmp(ext[i].extensionName, name))
			return 1;
	return 0;
}

static int pick_device(void)
{
	VkPhysicalDevice pds[16];
	uint32_t n = 16, i, pick = 0;
	const char *env = getenv(CTIL_ENV("VK_DEVICE"));
	if (vkEnumeratePhysicalDevices(P.inst, &n, pds) < 0 || n == 0)
		return -1;
	if (env) {
		pick = (uint32_t)atoi(env);
		if (pick >= n)
			pick = 0;
	} else {
		for (i = 0; i < n; i++) {
			VkPhysicalDeviceProperties pp;
			vkGetPhysicalDeviceProperties(pds[i], &pp);
			if (pp.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) {
				pick = i;
				break;
			}
		}
	}
	P.pd = pds[pick];
	return 0;
}

static int make_device(void)
{
	VkQueueFamilyProperties qf[16];
	uint32_t nq = 16, i, next = 0;
	VkExtensionProperties ext[512];
	uint32_t next_n = 512;
	const char *names[8];
	float prio = 1.0f;
	VkDeviceQueueCreateInfo qi;
	VkDeviceCreateInfo di;
	VkPhysicalDeviceVulkan12Features f12;
	VkPhysicalDeviceVulkan13Features f13;
	VkPhysicalDeviceDepthClipEnableFeaturesEXT clip;
	VkPhysicalDeviceColorWriteEnableFeaturesEXT cw;
	VkPhysicalDeviceFeatures2 f2;
	VkResult r;

	vkGetPhysicalDeviceQueueFamilyProperties(P.pd, &nq, qf);
	P.family = nq;
	for (i = 0; i < nq; i++) {
		VkBool32 ok = VK_TRUE;
		if (P.surface)
			vkGetPhysicalDeviceSurfaceSupportKHR(P.pd, i, P.surface, &ok);
		if ((qf[i].queueFlags & VK_QUEUE_GRAPHICS_BIT) && ok) {
			P.family = i;
			break;
		}
	}
	if (P.family == nq)
		return -1;
	vkEnumerateDeviceExtensionProperties(P.pd, NULL, &next_n, ext);
	/* the pipeline create info of src/isa/vk/emit.lisp chains these */
	if (has_extension(ext, next_n, "VK_EXT_depth_clip_enable"))
		names[next++] = "VK_EXT_depth_clip_enable";
	if (has_extension(ext, next_n, "VK_EXT_provoking_vertex"))
		names[next++] = "VK_EXT_provoking_vertex";
	if (has_extension(ext, next_n, "VK_EXT_color_write_enable"))
		names[next++] = "VK_EXT_color_write_enable";
	if (has_extension(ext, next_n, "VK_KHR_line_rasterization"))
		names[next++] = "VK_KHR_line_rasterization";
	else if (has_extension(ext, next_n, "VK_EXT_line_rasterization"))
		names[next++] = "VK_EXT_line_rasterization";
	if (P.window)
		names[next++] = "VK_KHR_swapchain";

	memset(&qi, 0, sizeof qi);
	qi.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
	qi.queueFamilyIndex = P.family;
	qi.queueCount = 1;
	qi.pQueuePriorities = &prio;
	memset(&cw, 0, sizeof cw);
	cw.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_COLOR_WRITE_ENABLE_FEATURES_EXT;
	cw.colorWriteEnable = VK_TRUE;
	memset(&clip, 0, sizeof clip);
	clip.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DEPTH_CLIP_ENABLE_FEATURES_EXT;
	clip.pNext = &cw;
	clip.depthClipEnable = VK_TRUE;
	memset(&f13, 0, sizeof f13);
	f13.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
	f13.pNext = &clip;
	f13.dynamicRendering = VK_TRUE;
	memset(&f12, 0, sizeof f12);
	f12.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
	f12.pNext = &f13;
	f12.separateDepthStencilLayouts = VK_TRUE;
	memset(&f2, 0, sizeof f2);
	f2.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
	f2.pNext = &f12;
	f2.features.fillModeNonSolid = VK_TRUE;
	f2.features.wideLines = VK_TRUE;
	f2.features.depthClamp = VK_TRUE;
	f2.features.depthBounds = VK_TRUE;
	f2.features.logicOp = VK_TRUE;
	if (!has_extension(ext, next_n, "VK_EXT_depth_clip_enable"))
		f13.pNext = has_extension(ext, next_n, "VK_EXT_color_write_enable") ? (void *)&cw : NULL;
	else if (!has_extension(ext, next_n, "VK_EXT_color_write_enable"))
		clip.pNext = NULL;
	memset(&di, 0, sizeof di);
	di.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
	di.pNext = &f2;
	di.queueCreateInfoCount = 1;
	di.pQueueCreateInfos = &qi;
	di.enabledExtensionCount = next;
	di.ppEnabledExtensionNames = names;
	r = vkCreateDevice(P.pd, &di, NULL, &P.dev);
	if (r != VK_SUCCESS) {
		fail("vkCreateDevice", r);
		return -1;
	}
	vkGetDeviceQueue(P.dev, P.family, 0, &P.queue);
	CTIL_N(vk_device) = P.dev;
	return 0;
}

#ifdef CTIL_HAVE_SDL3
static int make_swapchain(void)
{
	VkSurfaceCapabilitiesKHR caps;
	VkSurfaceFormatKHR formats[32];
	uint32_t nf = 32, i;
	VkSwapchainCreateInfoKHR si;
	VkSemaphoreCreateInfo sem;
	VkResult r;
	vkGetPhysicalDeviceSurfaceCapabilitiesKHR(P.pd, P.surface, &caps);
	vkGetPhysicalDeviceSurfaceFormatsKHR(P.pd, P.surface, &nf, formats);
	memset(&si, 0, sizeof si);
	si.sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
	si.surface = P.surface;
	si.minImageCount = caps.minImageCount + 1;
	if (caps.maxImageCount && si.minImageCount > caps.maxImageCount)
		si.minImageCount = caps.maxImageCount;
	si.imageFormat = formats[0].format;
	si.imageColorSpace = formats[0].colorSpace;
	for (i = 0; i < nf; i++)
		if (formats[i].format == VK_FORMAT_B8G8R8A8_UNORM) {
			si.imageFormat = formats[i].format;
			si.imageColorSpace = formats[i].colorSpace;
		}
	si.imageExtent = caps.currentExtent;
	if (si.imageExtent.width == 0xFFFFFFFFu) {
		si.imageExtent.width = P.width;
		si.imageExtent.height = P.height;
	}
	si.imageArrayLayers = 1;
	si.imageUsage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
	si.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE;
	si.preTransform = caps.currentTransform;
	si.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
	si.presentMode = VK_PRESENT_MODE_FIFO_KHR;
	si.clipped = VK_TRUE;
	r = vkCreateSwapchainKHR(P.dev, &si, NULL, &P.swapchain);
	if (r != VK_SUCCESS) {
		fail("vkCreateSwapchainKHR", r);
		return -1;
	}
	P.sc_extent = si.imageExtent;
	P.sc_count = 8;
	vkGetSwapchainImagesKHR(P.dev, P.swapchain, &P.sc_count, P.sc_images);
	memset(&sem, 0, sizeof sem);
	sem.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
	vkCreateSemaphore(P.dev, &sem, NULL, &P.acquired);
	vkCreateSemaphore(P.dev, &sem, NULL, &P.rendered);
	return 0;
}
#endif

int32_t CTIL_N(host_vkp_open)(uint32_t width, uint32_t height, uint32_t mode)
{
	VkApplicationInfo app;
	VkInstanceCreateInfo ii;
	VkCommandPoolCreateInfo pi;
	VkCommandBufferAllocateInfo ai;
	VkFenceCreateInfo fi;
	VkPipelineLayoutCreateInfo li;
	const char *exts[8];
	uint32_t next = 0;
	VkResult r;

	if (P.open)
		return 0;
	memset(&P, 0, sizeof P);
	P.width = width;
	P.height = height;
#ifdef CTIL_HAVE_SDL3
	if (mode == 1 || (mode == 0 && CTIL_N(sdl3_available)())) {
		uint32_t n = 0, i;
		const char *const *se;
		if (CTIL_N(sdl3_open)(width, height))
			return -2;
		se = CTIL_N(sdl3_instance_extensions)(&n);
		for (i = 0; i < n && next < 8; i++)
			exts[next++] = se[i];
		P.window = 1;
	}
#else
	if (mode == 1) {
		fprintf(stderr, "present: no window (built without SDL3)\n");
		return -2;
	}
#endif
	memset(&app, 0, sizeof app);
	app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
	app.pApplicationName = CTIL_NAME;
	app.apiVersion = VK_API_VERSION_1_3;
	memset(&ii, 0, sizeof ii);
	ii.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
	ii.pApplicationInfo = &app;
	ii.enabledExtensionCount = next;
	ii.ppEnabledExtensionNames = exts;
	r = vkCreateInstance(&ii, NULL, &P.inst);
	if (r != VK_SUCCESS) {
		fail("vkCreateInstance", r);
		return -1;
	}
	if (pick_device())
		return -1;
#ifdef CTIL_HAVE_SDL3
	if (P.window && CTIL_N(sdl3_surface)(P.inst, &P.surface))
		return -2;
#endif
	if (make_device())
		return -1;
	memset(&pi, 0, sizeof pi);
	pi.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
	pi.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
	pi.queueFamilyIndex = P.family;
	vkCreateCommandPool(P.dev, &pi, NULL, &P.pool);
	memset(&ai, 0, sizeof ai);
	ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
	ai.commandPool = P.pool;
	ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
	ai.commandBufferCount = 1;
	vkAllocateCommandBuffers(P.dev, &ai, &P.cb);
	memset(&fi, 0, sizeof fi);
	fi.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
	vkCreateFence(P.dev, &fi, NULL, &P.fence);
	memset(&li, 0, sizeof li);
	li.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
	vkCreatePipelineLayout(P.dev, &li, NULL, &P.layout);
	if (make_buffer(UPLOAD_SIZE, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
		    &P.up_buf, &P.up_mem, &P.up_ptr))
		return -1;
#ifdef CTIL_HAVE_SDL3
	if (P.window) {
		if (make_swapchain())
			return -1;
	} else
#endif
	{
		VkCommandBuffer cb;
		if (make_image(&P.out, width, height, VK_FORMAT_R8G8B8A8_UNORM,
			    VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT))
			return -1;
		if (make_buffer((VkDeviceSize)width * height * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT, &P.read_buf,
			    &P.read_mem, &P.read_ptr))
			return -1;
		memset(P.read_ptr, 0, (size_t)width * height * 4);
		cb = one_shot_begin();
		barrier(cb, P.out.image, P.out.format, VK_IMAGE_LAYOUT_UNDEFINED,
			VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
		one_shot_end(cb);
		P.out.layout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
	}
	P.open = 1;
	return 0;
}

void CTIL_N(host_vkp_close)(void)
{
	uint32_t i;
	if (!P.open)
		return;
	vkDeviceWaitIdle(P.dev);
	for (i = 0; i < P.nimg; i++)
		destroy_image(&P.img[i]);
	destroy_image(&P.out);
	if (P.read_buf) {
		vkDestroyBuffer(P.dev, P.read_buf, NULL);
		vkFreeMemory(P.dev, P.read_mem, NULL);
	}
	vkDestroyBuffer(P.dev, P.up_buf, NULL);
	vkFreeMemory(P.dev, P.up_mem, NULL);
	vkDestroyPipelineLayout(P.dev, P.layout, NULL);
	vkDestroyFence(P.dev, P.fence, NULL);
	vkDestroyCommandPool(P.dev, P.pool, NULL);
#ifdef CTIL_HAVE_SDL3
	if (P.window) {
		vkDestroySemaphore(P.dev, P.acquired, NULL);
		vkDestroySemaphore(P.dev, P.rendered, NULL);
		vkDestroySwapchainKHR(P.dev, P.swapchain, NULL);
	}
#endif
	vkDestroyDevice(P.dev, NULL);
	CTIL_N(vk_device) = VK_NULL_HANDLE;
#ifdef CTIL_HAVE_SDL3
	if (P.window) {
		vkDestroySurfaceKHR(P.inst, P.surface, NULL);
		CTIL_N(sdl3_close)();
	}
#endif
	vkDestroyInstance(P.inst, NULL);
	memset(&P, 0, sizeof P);
}

uint64_t CTIL_N(host_vkp_device)(void)
{
	return (uint64_t)(uintptr_t)P.dev;
}

uint64_t CTIL_N(host_vkp_pipeline_layout)(void)
{
	return (uint64_t)(uintptr_t)P.layout;
}

int32_t CTIL_N(host_vkp_poll)(void)
{
#ifdef CTIL_HAVE_SDL3
	if (P.window)
		return CTIL_N(sdl3_poll)();
#endif
	return 0;
}

/* ---- render targets ---------------------------------------------------------------------- */

uint32_t CTIL_N(host_vkp_image)(uint32_t width, uint32_t height, uint32_t format)
{
	struct target *t;
	VkCommandBuffer cb;
	VkImageUsageFlags usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
	if (!P.open || P.nimg >= MAX_IMAGES || width == 0 || height == 0)
		return 0;
	usage |= is_depth(format) ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
	t = &P.img[P.nimg];
	if (make_image(t, width, height, format, usage)) {
		destroy_image(t);
		return 0;
	}
	if (P.recording) {
		barrier(P.cb, t->image, format, VK_IMAGE_LAYOUT_UNDEFINED, attachment_layout(format));
	} else {
		cb = one_shot_begin();
		barrier(cb, t->image, format, VK_IMAGE_LAYOUT_UNDEFINED, attachment_layout(format));
		one_shot_end(cb);
	}
	t->layout = attachment_layout(format);
	return ++P.nimg;
}

uint64_t CTIL_N(host_vkp_image_view)(uint32_t image)
{
	if (image == 0 || image > P.nimg)
		return 0;
	return (uint64_t)(uintptr_t)P.img[image - 1].view;
}

/* ---- the upload buffer -------------------------------------------------------------------- */

uint64_t CTIL_N(host_vkp_upload_buffer)(void)
{
	return (uint64_t)(uintptr_t)P.up_buf;
}

uint32_t CTIL_N(host_vkp_upload_size)(void)
{
	return UPLOAD_SIZE;
}

void CTIL_N(host_vkp_put8)(uint32_t offset, uint32_t value)
{
	if (offset < UPLOAD_SIZE)
		P.up_ptr[offset] = (uint8_t)value;
}

void CTIL_N(host_vkp_put16)(uint32_t offset, uint32_t value)
{
	uint16_t v = (uint16_t)value;
	if (offset + 2 <= UPLOAD_SIZE)
		memcpy(P.up_ptr + offset, &v, 2);
}

void CTIL_N(host_vkp_put32)(uint32_t offset, uint32_t value)
{
	if (offset + 4 <= UPLOAD_SIZE)
		memcpy(P.up_ptr + offset, &value, 4);
}

/* ---- frames --------------------------------------------------------------------------------- */

uint64_t CTIL_N(host_vkp_frame_begin)(void)
{
	VkCommandBufferBeginInfo bi;
	VkMemoryBarrier mb;
	if (!P.open)
		return 0;
	if (P.recording)
		return (uint64_t)(uintptr_t)P.cb;
	if (P.submitted) {
		vkWaitForFences(P.dev, 1, &P.fence, VK_TRUE, UINT64_MAX);
		vkResetFences(P.dev, 1, &P.fence);
		P.submitted = 0;
	}
	vkResetCommandBuffer(P.cb, 0);
	memset(&bi, 0, sizeof bi);
	bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
	bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
	vkBeginCommandBuffer(P.cb, &bi);
	memset(&mb, 0, sizeof mb);
	mb.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER;
	mb.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_HOST_WRITE_BIT;
	mb.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	vkCmdPipelineBarrier(P.cb, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | VK_PIPELINE_STAGE_HOST_BIT,
		VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &mb, 0, NULL, 0, NULL);
	P.recording = 1;
	return (uint64_t)(uintptr_t)P.cb;
}

void CTIL_N(host_vkp_pass_barrier)(void)
{
	VkMemoryBarrier mb;
	if (!P.recording)
		return;
	memset(&mb, 0, sizeof mb);
	mb.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER;
	mb.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT;
	mb.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	vkCmdPipelineBarrier(P.cb, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1,
		&mb, 0, NULL, 0, NULL);
}

static void blit(VkCommandBuffer cb, struct target *src, VkImage dst, uint32_t dw, uint32_t dh)
{
	VkImageBlit b;
	memset(&b, 0, sizeof b);
	b.srcSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	b.srcSubresource.layerCount = 1;
	b.srcOffsets[1].x = (int32_t)src->width;
	b.srcOffsets[1].y = (int32_t)src->height;
	b.srcOffsets[1].z = 1;
	b.dstSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	b.dstSubresource.layerCount = 1;
	b.dstOffsets[1].x = (int32_t)dw;
	b.dstOffsets[1].y = (int32_t)dh;
	b.dstOffsets[1].z = 1;
	barrier(cb, src->image, src->format, src->layout, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
	vkCmdBlitImage(cb, src->image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, dst, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
		1, &b, VK_FILTER_LINEAR);
	barrier(cb, src->image, src->format, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, src->layout);
}

static void clear_black(VkCommandBuffer cb, VkImage dst)
{
	VkClearColorValue black;
	VkImageSubresourceRange range;
	memset(&black, 0, sizeof black);
	black.float32[3] = 1.0f;
	memset(&range, 0, sizeof range);
	range.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	range.levelCount = 1;
	range.layerCount = 1;
	vkCmdClearColorImage(cb, dst, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &black, 1, &range);
}

static void dump_frame(void)
{
	const char *dir = getenv(CTIL_ENV("PRESENT_DUMP"));
	char path[1024];
	if (!dir || P.window)
		return;
	snprintf(path, sizeof path, "%s/frame-%05u.ppm", dir, P.frames);
	CTIL_N(host_vkp_dump)(path);
}

int32_t CTIL_N(host_vkp_frame_end)(uint32_t image)
{
	VkSubmitInfo si;
	struct target *src = (image && image <= P.nimg && !P.img[image - 1].depth) ? &P.img[image - 1] : NULL;
	VkResult r;
	if (!P.open)
		return -1;
	CTIL_N(host_vkp_frame_begin)();
	memset(&si, 0, sizeof si);
	si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
	si.commandBufferCount = 1;
	si.pCommandBuffers = &P.cb;
#ifdef CTIL_HAVE_SDL3
	if (P.window) {
		uint32_t index;
		VkPipelineStageFlags wait = VK_PIPELINE_STAGE_TRANSFER_BIT;
		VkPresentInfoKHR pi;
		r = vkAcquireNextImageKHR(P.dev, P.swapchain, UINT64_MAX, P.acquired, VK_NULL_HANDLE, &index);
		if (r < 0) {
			vkEndCommandBuffer(P.cb);
			P.recording = 0;
			return -1;
		}
		barrier(P.cb, P.sc_images[index], VK_FORMAT_B8G8R8A8_UNORM, VK_IMAGE_LAYOUT_UNDEFINED,
			VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
		if (src)
			blit(P.cb, src, P.sc_images[index], P.sc_extent.width, P.sc_extent.height);
		else
			clear_black(P.cb, P.sc_images[index]);
		barrier(P.cb, P.sc_images[index], VK_FORMAT_B8G8R8A8_UNORM, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
			VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
		vkEndCommandBuffer(P.cb);
		si.waitSemaphoreCount = 1;
		si.pWaitSemaphores = &P.acquired;
		si.pWaitDstStageMask = &wait;
		si.signalSemaphoreCount = 1;
		si.pSignalSemaphores = &P.rendered;
		r = vkQueueSubmit(P.queue, 1, &si, P.fence);
		P.recording = 0;
		P.submitted = (r == VK_SUCCESS);
		memset(&pi, 0, sizeof pi);
		pi.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR;
		pi.waitSemaphoreCount = 1;
		pi.pWaitSemaphores = &P.rendered;
		pi.swapchainCount = 1;
		pi.pSwapchains = &P.swapchain;
		pi.pImageIndices = &index;
		vkQueuePresentKHR(P.queue, &pi);
		P.frames++;
		return r == VK_SUCCESS ? 0 : -1;
	}
#endif
	{
		VkBufferImageCopy c;
		if (src)
			blit(P.cb, src, P.out.image, P.width, P.height);
		else
			clear_black(P.cb, P.out.image);
		barrier(P.cb, P.out.image, P.out.format, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
			VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
		memset(&c, 0, sizeof c);
		c.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
		c.imageSubresource.layerCount = 1;
		c.imageExtent.width = P.width;
		c.imageExtent.height = P.height;
		c.imageExtent.depth = 1;
		vkCmdCopyImageToBuffer(P.cb, P.out.image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, P.read_buf, 1, &c);
		barrier(P.cb, P.out.image, P.out.format, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
			VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
		vkEndCommandBuffer(P.cb);
		r = vkQueueSubmit(P.queue, 1, &si, P.fence);
		P.recording = 0;
		if (r != VK_SUCCESS) {
			fail("vkQueueSubmit", r);
			return -1;
		}
		/* headless: the frame is read back before anyone looks at it */
		vkWaitForFences(P.dev, 1, &P.fence, VK_TRUE, UINT64_MAX);
		vkResetFences(P.dev, 1, &P.fence);
		P.frames++;
		dump_frame();
		return 0;
	}
}

/* ---- the shown frame, headless ---------------------------------------------------------------- */

uint32_t CTIL_N(host_vkp_pixel)(uint32_t x, uint32_t y)
{
	const uint8_t *p;
	if (!P.read_ptr || x >= P.width || y >= P.height)
		return 0;
	p = P.read_ptr + ((size_t)y * P.width + x) * 4;
	return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}

int32_t CTIL_N(host_vkp_dump)(const char *path)
{
	FILE *f;
	uint32_t i;
	if (!P.read_ptr)
		return -1;
	f = fopen(path, "wb");
	if (!f)
		return -1;
	fprintf(f, "P6\n%u %u\n255\n", P.width, P.height);
	for (i = 0; i < P.width * P.height; i++)
		fwrite(P.read_ptr + (size_t)i * 4, 1, 3, f);
	fclose(f);
	return 0;
}
