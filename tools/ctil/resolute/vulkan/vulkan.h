/* vulkan.h - the vulkan resolute: Vulkan commands as host interfaces.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Each define-vk-host of src/target/vk/host.lisp is declared here. Handles
 * and pointers are passed as uint64_t (a pointer is the host address of a
 * struct the description built in its arena, src/target/vk/arena.lisp);
 * enums, flags and VkBool32 as uint32_t; a VkResult comes back as int32_t.
 * vulkan.c implements them on the Vulkan loader. This header does not
 * include <vulkan/vulkan.h>: the generated C needs only the declarations.
 */
#ifndef CTIL_VULKAN_H
#define CTIL_VULKAN_H

#include <stdint.h>

/* the host address of the arena's bytes (src/target/vk/arena.lisp) */
uint64_t ctil_host_vk_arena_base(uint8_t *bytes);

/* commands (src/target/vk/host.lisp) */
void ctil_host_vk_cmd_set_viewport(uint64_t command_buffer, uint32_t first_viewport,
	uint32_t viewport_count, uint64_t p_viewports);
void ctil_host_vk_cmd_set_scissor(uint64_t command_buffer, uint32_t first_scissor,
	uint32_t scissor_count, uint64_t p_scissors);
void ctil_host_vk_cmd_set_depth_test_enable(uint64_t command_buffer, uint32_t depth_test_enable);
void ctil_host_vk_cmd_set_depth_write_enable(uint64_t command_buffer, uint32_t depth_write_enable);
void ctil_host_vk_cmd_set_depth_compare_op(uint64_t command_buffer, uint32_t depth_compare_op);
void ctil_host_vk_cmd_set_cull_mode(uint64_t command_buffer, uint32_t cull_mode);
void ctil_host_vk_cmd_set_front_face(uint64_t command_buffer, uint32_t front_face);
void ctil_host_vk_cmd_set_stencil_reference(uint64_t command_buffer, uint32_t face_mask,
	uint32_t reference);
void ctil_host_vk_cmd_set_blend_constants(uint64_t command_buffer, uint64_t blend_constants);
void ctil_host_vk_cmd_set_color_blend_equation_ext(uint64_t command_buffer,
	uint32_t first_attachment, uint32_t attachment_count, uint64_t p_color_blend_equations);
void ctil_host_vk_cmd_bind_pipeline(uint64_t command_buffer, uint32_t pipeline_bind_point,
	uint64_t pipeline);
void ctil_host_vk_cmd_bind_vertex_buffers(uint64_t command_buffer, uint32_t first_binding,
	uint32_t binding_count, uint64_t p_buffers, uint64_t p_offsets);
void ctil_host_vk_cmd_bind_index_buffer(uint64_t command_buffer, uint64_t buffer, uint64_t offset,
	uint32_t index_type);
void ctil_host_vk_cmd_begin_rendering(uint64_t command_buffer, uint64_t p_rendering_info);
void ctil_host_vk_cmd_end_rendering(uint64_t command_buffer);
void ctil_host_vk_cmd_draw(uint64_t command_buffer, uint32_t vertex_count, uint32_t instance_count,
	uint32_t first_vertex, uint32_t first_instance);
void ctil_host_vk_cmd_draw_indexed(uint64_t command_buffer, uint32_t index_count,
	uint32_t instance_count, uint32_t first_index, int32_t vertex_offset, uint32_t first_instance);
void ctil_host_vk_cmd_clear_attachments(uint64_t command_buffer, uint32_t attachment_count,
	uint64_t p_attachments, uint32_t rect_count, uint64_t p_rects);
int32_t ctil_host_vk_create_shader_module(uint64_t device, uint64_t p_create_info, uint64_t p_allocator,
	uint64_t p_shader_module);
void ctil_host_vk_destroy_shader_module(uint64_t device, uint64_t shader_module, uint64_t p_allocator);
void ctil_host_vk_destroy_pipeline(uint64_t device, uint64_t pipeline, uint64_t p_allocator);
int32_t ctil_host_vk_create_graphics_pipelines(uint64_t device, uint64_t pipeline_cache,
	uint32_t create_info_count, uint64_t p_create_infos, uint64_t p_allocator, uint64_t p_pipelines);

/* the device layer (present.c, src/present/hosts.lisp) */
int32_t ctil_host_vkp_open(uint32_t width, uint32_t height, uint32_t mode);
void ctil_host_vkp_close(void);
uint64_t ctil_host_vkp_device(void);
uint64_t ctil_host_vkp_pipeline_layout(void);
int32_t ctil_host_vkp_poll(void);
uint32_t ctil_host_vkp_image(uint32_t width, uint32_t height, uint32_t format);
uint64_t ctil_host_vkp_image_view(uint32_t image);
uint64_t ctil_host_vkp_upload_buffer(void);
uint32_t ctil_host_vkp_upload_size(void);
void ctil_host_vkp_put8(uint32_t offset, uint32_t value);
void ctil_host_vkp_put16(uint32_t offset, uint32_t value);
void ctil_host_vkp_put32(uint32_t offset, uint32_t value);
uint64_t ctil_host_vkp_frame_begin(void);
void ctil_host_vkp_pass_barrier(void);
int32_t ctil_host_vkp_frame_end(uint32_t image);
uint32_t ctil_host_vkp_pixel(uint32_t x, uint32_t y);
int32_t ctil_host_vkp_dump(const char *path);

#endif
