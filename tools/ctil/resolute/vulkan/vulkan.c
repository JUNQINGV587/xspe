/* vulkan.c - the vulkan resolute on the Vulkan loader.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Each host function converts its integer arguments back to Vulkan's types
 * and calls the command. The structs behind the pointers were laid out by
 * the description with the host ABI's layout (src/target/vk/layout.lisp,
 * checked by the vk_layout test), so they are passed as they are.
 * TODO: call through per-device dispatch tables (vkGetDeviceProcAddr)
 * instead of the loader's trampolines.
 */
#include <stdint.h>

#include <vulkan/vulkan.h>

#include "vulkan.h"

uint64_t ctil_host_vk_arena_base(uint8_t *bytes)
{
	return (uint64_t)(uintptr_t)bytes;
}

void ctil_host_vk_cmd_set_viewport(uint64_t command_buffer, uint32_t first_viewport,
	uint32_t viewport_count, uint64_t p_viewports)
{
	vkCmdSetViewport((VkCommandBuffer)(uintptr_t)command_buffer, first_viewport, viewport_count,
		(const VkViewport *)(uintptr_t)p_viewports);
}

void ctil_host_vk_cmd_set_scissor(uint64_t command_buffer, uint32_t first_scissor,
	uint32_t scissor_count, uint64_t p_scissors)
{
	vkCmdSetScissor((VkCommandBuffer)(uintptr_t)command_buffer, first_scissor, scissor_count,
		(const VkRect2D *)(uintptr_t)p_scissors);
}

void ctil_host_vk_cmd_set_depth_test_enable(uint64_t command_buffer, uint32_t depth_test_enable)
{
	vkCmdSetDepthTestEnable((VkCommandBuffer)(uintptr_t)command_buffer, depth_test_enable);
}

void ctil_host_vk_cmd_set_depth_write_enable(uint64_t command_buffer, uint32_t depth_write_enable)
{
	vkCmdSetDepthWriteEnable((VkCommandBuffer)(uintptr_t)command_buffer, depth_write_enable);
}

void ctil_host_vk_cmd_set_depth_compare_op(uint64_t command_buffer, uint32_t depth_compare_op)
{
	vkCmdSetDepthCompareOp((VkCommandBuffer)(uintptr_t)command_buffer, (VkCompareOp)depth_compare_op);
}

void ctil_host_vk_cmd_set_cull_mode(uint64_t command_buffer, uint32_t cull_mode)
{
	vkCmdSetCullMode((VkCommandBuffer)(uintptr_t)command_buffer, cull_mode);
}

void ctil_host_vk_cmd_set_front_face(uint64_t command_buffer, uint32_t front_face)
{
	vkCmdSetFrontFace((VkCommandBuffer)(uintptr_t)command_buffer, (VkFrontFace)front_face);
}

void ctil_host_vk_cmd_set_stencil_reference(uint64_t command_buffer, uint32_t face_mask,
	uint32_t reference)
{
	vkCmdSetStencilReference((VkCommandBuffer)(uintptr_t)command_buffer, face_mask, reference);
}

void ctil_host_vk_cmd_set_blend_constants(uint64_t command_buffer, uint64_t blend_constants)
{
	vkCmdSetBlendConstants((VkCommandBuffer)(uintptr_t)command_buffer,
		(const float *)(uintptr_t)blend_constants);
}

void ctil_host_vk_cmd_set_color_blend_equation_ext(uint64_t command_buffer,
	uint32_t first_attachment, uint32_t attachment_count, uint64_t p_color_blend_equations)
{
	vkCmdSetColorBlendEquationEXT((VkCommandBuffer)(uintptr_t)command_buffer, first_attachment,
		attachment_count, (const VkColorBlendEquationEXT *)(uintptr_t)p_color_blend_equations);
}

void ctil_host_vk_cmd_bind_pipeline(uint64_t command_buffer, uint32_t pipeline_bind_point,
	uint64_t pipeline)
{
	vkCmdBindPipeline((VkCommandBuffer)(uintptr_t)command_buffer,
		(VkPipelineBindPoint)pipeline_bind_point, (VkPipeline)(uintptr_t)pipeline);
}

void ctil_host_vk_cmd_bind_vertex_buffers(uint64_t command_buffer, uint32_t first_binding,
	uint32_t binding_count, uint64_t p_buffers, uint64_t p_offsets)
{
	vkCmdBindVertexBuffers((VkCommandBuffer)(uintptr_t)command_buffer, first_binding, binding_count,
		(const VkBuffer *)(uintptr_t)p_buffers, (const VkDeviceSize *)(uintptr_t)p_offsets);
}

void ctil_host_vk_cmd_bind_index_buffer(uint64_t command_buffer, uint64_t buffer, uint64_t offset,
	uint32_t index_type)
{
	vkCmdBindIndexBuffer((VkCommandBuffer)(uintptr_t)command_buffer, (VkBuffer)(uintptr_t)buffer,
		offset, (VkIndexType)index_type);
}

void ctil_host_vk_cmd_begin_rendering(uint64_t command_buffer, uint64_t p_rendering_info)
{
	vkCmdBeginRendering((VkCommandBuffer)(uintptr_t)command_buffer,
		(const VkRenderingInfo *)(uintptr_t)p_rendering_info);
}

void ctil_host_vk_cmd_end_rendering(uint64_t command_buffer)
{
	vkCmdEndRendering((VkCommandBuffer)(uintptr_t)command_buffer);
}

void ctil_host_vk_cmd_draw(uint64_t command_buffer, uint32_t vertex_count, uint32_t instance_count,
	uint32_t first_vertex, uint32_t first_instance)
{
	vkCmdDraw((VkCommandBuffer)(uintptr_t)command_buffer, vertex_count, instance_count, first_vertex,
		first_instance);
}

void ctil_host_vk_cmd_draw_indexed(uint64_t command_buffer, uint32_t index_count,
	uint32_t instance_count, uint32_t first_index, int32_t vertex_offset, uint32_t first_instance)
{
	vkCmdDrawIndexed((VkCommandBuffer)(uintptr_t)command_buffer, index_count, instance_count,
		first_index, vertex_offset, first_instance);
}

int32_t ctil_host_vk_create_graphics_pipelines(uint64_t device, uint64_t pipeline_cache,
	uint32_t create_info_count, uint64_t p_create_infos, uint64_t p_allocator, uint64_t p_pipelines)
{
	return (int32_t)vkCreateGraphicsPipelines((VkDevice)(uintptr_t)device,
		(VkPipelineCache)(uintptr_t)pipeline_cache, create_info_count,
		(const VkGraphicsPipelineCreateInfo *)(uintptr_t)p_create_infos,
		(const VkAllocationCallbacks *)(uintptr_t)p_allocator, (VkPipeline *)(uintptr_t)p_pipelines);
}
