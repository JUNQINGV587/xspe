/* metal.h - the metal resolute: Metal 4 commands and presenter device layer.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Pure C99 header included by generated C (ctil --emit ... -R unix,metal)
 * and platform tests. Objective-C and Metal 4 framework details live strictly
 * in metal.m and present.m (compiled with -fno-objc-arc).
 *
 * Each define-mtl-host of src/isa/mtl/host.lisp is declared here using the
 * exact signatures produced by tests/isa/mtl/traceh.lisp [MTLSDK].
 */
#ifndef CTIL_METAL_H
#define CTIL_METAL_H

#include <stdint.h>

#include "ctilrt.h"

/* the host address of the arena's bytes (src/isa/mtl/arena.lisp) */
uint64_t CTIL_N(host_mtl_arena_base)(uint8_t *bytes);

/* runtime plan switch (src/isa/mtl/host.lisp) */
uint32_t CTIL_N(host_mtl_on)(uint32_t key);

/* Metal 4 commands (src/isa/mtl/host.lisp) */
void CTIL_N(host_mtl_4_render_command_encoder_set_viewports_count)(uint64_t enc, uint64_t viewports, uint64_t count);
void CTIL_N(host_mtl_4_render_command_encoder_set_scissor_rects_count)(uint64_t enc, uint64_t scissor_rects,
	uint64_t count);
void CTIL_N(host_mtl_4_render_command_encoder_set_cull_mode)(uint64_t enc, uint64_t cull_mode);
void CTIL_N(host_mtl_4_render_command_encoder_set_front_facing_winding)(uint64_t enc, uint64_t front_facing_winding);
void CTIL_N(host_mtl_4_render_command_encoder_set_triangle_fill_mode)(uint64_t enc, uint64_t fill_mode);
void CTIL_N(host_mtl_4_render_command_encoder_set_depth_clip_mode)(uint64_t enc, uint64_t depth_clip_mode);
void CTIL_N(host_mtl_4_render_command_encoder_set_depth_bias_slope_scale_clamp)(uint64_t enc, float depth_bias,
	float slope_scale, float clamp);
void CTIL_N(host_mtl_4_render_command_encoder_set_depth_test_min_bound_max_bound)(uint64_t enc, float min_bound,
	float max_bound);
void CTIL_N(host_mtl_4_render_command_encoder_set_blend_color_red_green_blue_alpha)(uint64_t enc, float red, float green,
	float blue, float alpha);
void CTIL_N(host_mtl_4_render_command_encoder_set_stencil_reference_value)(uint64_t enc, uint32_t reference_value);
void CTIL_N(host_mtl_4_render_command_encoder_set_stencil_front_reference_value_back_reference_value)(uint64_t enc,
	uint32_t front_reference_value, uint32_t back_reference_value);
void CTIL_N(host_mtl_4_render_command_encoder_set_render_pipeline_state)(uint64_t enc, uint64_t pipeline_state);
void CTIL_N(host_mtl_4_render_command_encoder_set_depth_stencil_state)(uint64_t enc, uint64_t depth_stencil_state);
void CTIL_N(host_mtl_4_render_command_encoder_set_argument_table_at_stages)(uint64_t enc, uint64_t argument_table,
	uint64_t stages);
void CTIL_N(host_mtl_4_render_command_encoder_draw_primitives_vertex_start_vertex_count_instance_count_base_instance)(
	uint64_t enc, uint64_t primitive_type, uint64_t vertex_start, uint64_t vertex_count, uint64_t instance_count,
	uint64_t base_instance);
void CTIL_N(host_mtl_4_render_command_encoder_draw_indexed_primitives_index_count_index_type_index_buffer_index_buffer_length_instance_count_base_vertex_base_instance)(
	uint64_t enc, uint64_t primitive_type, uint64_t index_count, uint64_t index_type, uint64_t index_buffer,
	uint64_t index_buffer_length, uint64_t instance_count, int64_t base_vertex, uint64_t base_instance);
uint64_t CTIL_N(host_mtl_4_command_buffer_render_command_encoder_with_descriptor)(uint64_t command_buffer,
	uint64_t descriptor);
void CTIL_N(host_mtl_4_command_buffer_use_residency_set)(uint64_t command_buffer, uint64_t residency_set);
void CTIL_N(host_mtl_4_command_encoder_end_encoding)(uint64_t enc);
void CTIL_N(host_mtl_4_argument_table_set_address_at_index)(uint64_t table, uint64_t gpu_address,
	uint64_t binding_index);
void CTIL_N(host_mtl_4_argument_table_set_address_attribute_stride_at_index)(uint64_t table, uint64_t gpu_address,
	uint64_t stride, uint64_t binding_index);
void CTIL_N(host_mtl_4_argument_table_set_texture_at_index)(uint64_t table, uint64_t resource_id,
	uint64_t binding_index);
void CTIL_N(host_mtl_4_argument_table_set_sampler_state_at_index)(uint64_t table, uint64_t resource_id,
	uint64_t binding_index);
void CTIL_N(host_mtl_residency_set_add_allocation)(uint64_t residency_set, uint64_t allocation);
void CTIL_N(host_mtl_residency_set_commit)(uint64_t residency_set);
uint64_t CTIL_N(host_mtl_device_new_render_pipeline_state_with_descriptor_error)(uint64_t device, uint64_t descriptor,
	uint64_t error_out);
uint64_t CTIL_N(host_mtl_device_new_depth_stencil_state_with_descriptor)(uint64_t device, uint64_t descriptor);
uint64_t CTIL_N(host_mtl_device_new_sampler_state_with_descriptor)(uint64_t device, uint64_t descriptor);
uint64_t CTIL_N(host_mtl_device_new_texture_with_descriptor)(uint64_t device, uint64_t descriptor);
uint64_t CTIL_N(host_mtl_device_new_argument_table_with_descriptor_error)(uint64_t device, uint64_t descriptor,
	uint64_t error_out);
uint64_t CTIL_N(host_mtl_device_new_library_with_data_error)(uint64_t device, uint64_t descriptor, uint64_t error_out);

/* the Metal presenter device layer (present.m) */
int32_t CTIL_N(host_mtlp_open)(uint32_t width, uint32_t height, uint32_t mode);
void CTIL_N(host_mtlp_close)(void);
uint64_t CTIL_N(host_mtlp_device)(void);
uint64_t CTIL_N(host_mtlp_queue)(void);
uint64_t CTIL_N(host_mtlp_residency_set)(void);
uint64_t CTIL_N(host_mtlp_binary_archive)(void);
int32_t CTIL_N(host_mtlp_poll)(void);
void CTIL_N(host_mtlp_title)(uint32_t c);
void CTIL_N(host_mtlp_title_fact)(uint32_t which);
void CTIL_N(host_mtlp_video_mode)(uint32_t width, uint32_t height);
uint32_t CTIL_N(host_mtlp_surface_size)(void);
void CTIL_N(host_mtlp_show_rect)(uint32_t x, uint32_t y, uint32_t w, uint32_t h);
uint32_t CTIL_N(host_mtlp_image)(uint32_t width, uint32_t height, uint32_t format);
uint32_t CTIL_N(host_mtlp_image_memoryless)(uint32_t width, uint32_t height, uint32_t format);
uint32_t CTIL_N(host_mtlp_texture)(uint32_t width, uint32_t height, uint32_t depth, uint32_t layers, uint32_t levels,
	uint32_t format, uint32_t flags);
uint64_t CTIL_N(host_mtlp_image_handle)(uint32_t image);
void CTIL_N(host_mtlp_image_free)(uint32_t image);
void CTIL_N(host_mtlp_texture_copy)(uint32_t image, uint32_t level, uint32_t layer, uint32_t width, uint32_t height,
	uint32_t depth, uint32_t offset);
uint64_t CTIL_N(host_mtlp_upload_buffer)(uint32_t k);
uint32_t CTIL_N(host_mtlp_upload_size)(void);
uint32_t CTIL_N(host_mtlp_upload_chunk)(void);
uint32_t CTIL_N(host_mtlp_in_flight)(void);
void CTIL_N(host_mtlp_put8)(uint32_t offset, uint32_t value);
void CTIL_N(host_mtlp_put16)(uint32_t offset, uint32_t value);
void CTIL_N(host_mtlp_put32)(uint32_t offset, uint32_t value);
uint32_t CTIL_N(host_mtlp_get)(uint32_t offset, uint32_t bytes);
void CTIL_N(host_mtlp_put_constants)(uint32_t offset, const uint32_t *words, uint32_t bytes);
void CTIL_N(host_mtlp_put_guest)(uint32_t offset, uint32_t ea, uint32_t bytes, uint32_t swap);
uint64_t CTIL_N(host_mtlp_library_function)(uint64_t lib, const char *name);
uint64_t CTIL_N(host_mtlp_frame_begin)(void);
void CTIL_N(host_mtlp_pass_barrier)(void);
int32_t CTIL_N(host_mtlp_frame_end)(uint32_t image);
void CTIL_N(host_mtlp_wait)(void);
void CTIL_N(host_mtlp_flush)(void);
int32_t CTIL_N(host_mtlp_read_image)(uint32_t image, uint32_t width, uint32_t height, uint32_t offset,
	uint32_t texel_bytes);
uint32_t CTIL_N(host_mtlp_pixel)(uint32_t x, uint32_t y);
int32_t CTIL_N(host_mtlp_dump)(const char *path);
void CTIL_N(host_mtlp_say)(const char *s);
void CTIL_N(host_mtlp_release)(uint64_t handle);

#endif
