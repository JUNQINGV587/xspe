| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdDraw | medium, blend off, depth off | 13.68 ± 5.86 | vertices: 0.03628 ± 0.00857; pixels: 0.01282 ± 0.00354 | 8 | 78% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 16.79 ± 0.888 | vertices: 4.703e-06 ± 1.58e-06; pixels: 6.166e-06 ± 2.38e-06 | 8 | 14% |
| gpu | vkCmdBindDescriptorSets | alone | -0.01181 ± 0.00927 | sets: -2.813e-05 ± 0.0032 | 4 | 70% |
| cpu_record | vkCmdBindDescriptorSets | alone | 6.422 ± 0.0382 | sets: 3.123 ± 0.0173 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 18.28 ± 7.5 | vertices: 0.03515 ± 0.00811; pixels: 0.01712 ± 0.00441 | 8 | 77% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 17.03 ± 1.03 | vertices: 4.655e-06 ± 1.82e-06; pixels: 6.008e-06 ± 2.76e-06 | 8 | 15% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 30.6 ± 16.1 | vertices: 0.03168 ± 0.00928; pixels: 0.006999 ± 0.00231 | 8 | 82% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 16.35 ± 0.915 | vertices: 5.778e-06 ± 1.69e-06; pixels: 5.629e-06 ± 2.45e-06 | 8 | 15% |
| gpu | vkCmdDraw | medium, blend off, depth on | 14.12 ± 6.07 | vertices: 0.03676 ± 0.00875; pixels: 0.01286 ± 0.00358 | 8 | 78% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 16.88 ± 0.859 | vertices: 4.514e-06 ± 1.52e-06; pixels: 6.21e-06 ± 2.3e-06 | 8 | 14% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.42 ± 0.331 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 25.2 ± 0.0043 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 907.1 ± 220 | color attachments: 2017 ± 118 | 4 | 5% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 301.1 ± 1.64 | color attachments: 798.5 ± 0.891 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth off | 13.67 ± 5.9 | vertices: 0.03528 ± 0.00839; pixels: 0.0145 ± 0.00397 | 8 | 78% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 16.56 ± 0.868 | vertices: 4.825e-06 ± 1.56e-06; pixels: 6.759e-06 ± 2.35e-06 | 8 | 14% |
| gpu | vkCmdBeginRendering+End | load/dontcare | -37.45 ± 22.9 | color attachments: 174.6 ± 14.9 | 4 | 11% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 194.8 ± 15.3 | color attachments: 49.11 ± 6.43 | 4 | 5% |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 1.01 ± 0.34 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 29.02 ± 0.086 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth off | 17.88 ± 7.29 | vertices: 0.03522 ± 0.00804; pixels: 0.01571 ± 0.00403 | 8 | 78% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 16.78 ± 0.801 | vertices: 5.226e-06 ± 1.46e-06; pixels: 7.006e-06 ± 2.18e-06 | 8 | 12% |
| gpu | pair copy+copy | two calls, disjoint | 125.4 ± 23.5 | bytes: 0.001662 ± 0.000316 | 4 | 22% |
| cpu_record | pair copy+copy | two calls, disjoint | 49.98 ± 36.1 | bytes: 4.486e-05 ± 4.15e-05 | 4 | 87% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 88.14 ± 2 | color attachments: 132.8 ± 1.03 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 195.7 ± 15.3 | color attachments: 48.44 ± 6.45 | 4 | 5% |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 193.2 ± 20.1 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 23.26 ± 0.421 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 3.524 ± 3.22 | draws: 3246 ± 1.66 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 22.57 ± 0.612 | draws: 0.168 ± 0.024 | 4 | 4% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 87.96 | color attachments: 133.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 223 | color attachments: 78.3 | 2 | 0% |
| gpu | vkCmdDraw | heavy, blend off, depth on | 19.4 ± 6.11 | vertices: 0.03087 ± 0.00583; pixels: 0.2996 ± 0.0503 | 8 | 57% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 16.52 ± 2.29 | vertices: 5.593e-06 ± 4.59e-06; pixels: 2.779e-05 ± 8.11e-06 | 8 | 45% |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.26 ± 0.288 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 40.72 ± 6.8 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | -0.02 ± 0.0172 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 53.39 ± 0.744 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 64.73 ± 27.9 | vertices: 0.0332 ± 0.00884; pixels: 0.01533 ± 0.00414 | 8 | 79% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 16.44 ± 0.786 | vertices: 4.845e-06 ± 1.42e-06; pixels: 7.395e-06 ± 2.15e-06 | 8 | 13% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.56 ± 0.185 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 38.47 ± 5.65 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 1757 ± 6.99 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 271.9 ± 0.83 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 511.7 | pixels: 0.002474 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 566.5 | pixels: 0.0001958 | 2 | 0% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 2315 ± 12.4 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 95.85 ± 47.9 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 11.52 ± 13.2 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 27.92 ± 58.6 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.3 ± 0.314 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 49.63 ± 0.49 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 72.11 ± 25.4 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 20.19 ± 0.628 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1406 ± 4.39 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 93.53 ± 0.658 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 3217 ± 30.3 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 419.6 ± 23.4 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 72.77 ± 25.3 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 17.43 ± 0.649 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.19 ± 0.181 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 39.73 ± 8 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth off | 17.17 ± 5.08 | vertices: 0.03502 ± 0.00627; pixels: 0.3091 ± 0.0505 | 8 | 54% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 17.03 ± 2.25 | vertices: 5.822e-06 ± 4.53e-06; pixels: 2.782e-05 ± 7.9e-06 | 8 | 44% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 20.22 ± 9.39 | vertices: 0.0357 ± 0.00918; pixels: 0.006982 ± 0.00218 | 8 | 80% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 16.97 ± 0.977 | vertices: 4.547e-06 ± 1.71e-06; pixels: 5.454e-06 ± 2.58e-06 | 8 | 15% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 20.7 ± 0.43 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 665.5 ± 251 | bytes: 0.008502 ± 0.00466 | 6 | 77% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 1209 ± 11.3 | bytes: 6.566e-06 ± 5.36e-07 | 6 | 4% |
| gpu | vkCmdDraw | heavy, blend on, depth off | 21.61 ± 6.73 | vertices: 0.03057 ± 0.00575; pixels: 0.3096 ± 0.051 | 8 | 56% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 16.81 ± 2.27 | vertices: 5.316e-06 ± 4.49e-06; pixels: 2.771e-05 ± 7.97e-06 | 8 | 44% |
| gpu | vkCmdDraw | heavy, blend on, depth on | 13.67 ± 4.33 | vertices: 0.03152 ± 0.00587; pixels: 0.2934 ± 0.0499 | 8 | 57% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 16.29 ± 2.17 | vertices: 5.722e-06 ± 4.42e-06; pixels: 2.79e-05 ± 7.76e-06 | 8 | 44% |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 1212 ± 8.61 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 215.1 ± 5.83 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | -0.04 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 52.01 ± 0.206 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1306 ± 2.42 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 245.2 ± 7.79 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 8597 ± 88.9 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 1658 ± 35.7 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 3017 ± 36.5 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 1174 ± 34.2 | | 1 | |
| gpu | vkCmdDispatch | medium | 10.58 ± 3.75 | groups of 64: 0.6433 ± 0.143 | 4 | 48% |
| cpu_record | vkCmdDispatch | medium | 14.1 ± 0.0547 | groups of 64: 2.997e-05 ± 6.83e-06 | 4 | 1% |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 9939 ± 6.94 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 216.7 ± 6.63 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 1002 ± 11.3 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 267.1 ± 36 | | 1 | |
| gpu | pair copy+copy | one call, two regions | 120.5 ± 23.1 | bytes: 0.001503 ± 0.000302 | 4 | 25% |
| cpu_record | pair copy+copy | one call, two regions | 33.92 ± 26.5 | bytes: 4.493e-05 ± 4.13e-05 | 4 | 91% |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.36 ± 0.121 | buffer barriers: 0.001814 ± 0.0138 | 5 | 59% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 17.95 ± 0.452 | buffer barriers: 6.838 ± 0.129 | 5 | 2% |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | -0.01 ± 0.0043 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 4.39 ± 0.245 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.9 ± 0.292 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 28.64 ± 7.62 | | 1 | |
| gpu | vkCmdDispatch | heavy | 62.86 ± 3.13 | groups of 64: 14.41 ± 0.343 | 4 | 5% |
| cpu_record | vkCmdDispatch | heavy | 14.43 ± 0.192 | groups of 64: 8.908e-05 ± 2.5e-05 | 4 | 2% |
| gpu | vkCmdCopyBuffer | src host-visible | 65.01 ± 22.8 | bytes: 0.01495 ± 0.00393 | 6 | 57% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 22.06 ± 0.164 | bytes: 2.172e-07 ± 9.32e-09 | 6 | 2% |
| gpu | vkCmdBeginRendering+End | load/store | 89.25 ± 1.93 | color attachments: 132 ± 0.995 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | load/store | 197.4 ± 14.4 | color attachments: 48 ± 6.06 | 4 | 4% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0.27 ± 0.271 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 43.06 ± 0.0258 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 20.66 ± 25.4 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 18.23 ± 0.512 | | 1 | |
| gpu | vkCmdPushConstants | alone | -0.01 ± 1.81e-18 | bytes: 0 ± 2.51e-20 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 5.329 ± 0.451 | bytes: 0.01542 ± 0.00724 | 4 | 12% |
| gpu | vkCmdDrawIndirect | half the target | -11.93 ± 11.5 | draws: 3241 ± 5.95 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 23.47 ± 0.68 | draws: 0.1702 ± 0.0265 | 4 | 4% |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 87.94 | color attachments: 133.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 222.3 | color attachments: 78.64 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 88.38 ± 7.67 | color attachments: 131.2 ± 3.96 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 194.1 ± 13.5 | color attachments: 49.61 ± 5.7 | 4 | 4% |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 3.25 ± 0.245 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 3.63 ± 0.576 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 19.96 ± 13.7 | draws: 23.32 ± 4.94 | 4 | 41% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 20.83 ± 0.306 | draws: 0.01581 ± 0.00952 | 4 | 2% |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 15.37 ± 15.5 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 54.95 ± 4.31 | | 1 | |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.903e+04 ± 5.3 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 423.3 ± 9.52 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 1752 ± 4.98 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 247.6 ± 8.68 | | 1 | |
| gpu | vkCmdCopyBuffer | src device-local | 61.48 ± 16.6 | bytes: 0.00175 ± 0.000485 | 6 | 71% |
| cpu_record | vkCmdCopyBuffer | src device-local | 25.38 ± 11.7 | bytes: 3.216e-06 ± 2.53e-06 | 6 | 87% |
| gpu | vkCmdBeginRendering+End | clear/store | 966.5 ± 178 | color attachments: 1980 ± 94.6 | 4 | 4% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 299 ± 4.84 | color attachments: 800.3 ± 2.63 | 4 | 0% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 1403 ± 4.38 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 73.57 ± 1.44 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/store | 87.87 | color attachments: 133.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 222.1 | color attachments: 78.56 | 2 | 0% |
| gpu | vkCmdDrawIndirect | 1px | 14.45 ± 1.51 | draws: 20.11 ± 0.544 | 4 | 5% |
| cpu_record | vkCmdDrawIndirect | 1px | 21.73 ± 0.231 | draws: 0.0181 ± 0.00722 | 4 | 2% |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | -0.04 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 13.55 ± 2.32 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 564.8 ± 0.297 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 11.59 ± 0.163 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 2310 ± 9.9 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 62.33 ± 0.258 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 52.03 ± 25.3 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 27.59 ± 4.82 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 564.8 ± 0.0903 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 13.55 ± 0.0817 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.25 ± 0.279 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 36.75 ± 0.163 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 192.2 ± 43.7 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 26.83 ± 57.2 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.14 ± 0.189 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 34.18 ± 0.37 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 189.7 ± 61.9 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 102.9 ± 0.344 | | 1 | |
| gpu | vkCmdClearColorImage | color | 1638 ± 203 | bytes: 0.001397 ± 8.08e-05 | 5 | 12% |
| cpu_record | vkCmdClearColorImage | color | 1205 ± 5.48 | bytes: -7.05e-07 ± 1.71e-07 | 5 | 1% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1949 ± 0.236 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 84.81 ± 53.4 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 289.3 ± 159 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 239.8 ± 1.26 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 5.03 ± 0.116 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 38.14 ± 35.6 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 43.45 ± 59.6 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | -0.01 ± 0.0172 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 7.64 ± 0 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 7.26 ± 0.245 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 7847 ± 49.7 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 1665 ± 51.4 | | 1 | |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 1673 ± 6.57 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 215.3 ± 7.73 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 751 ± 161 | bytes: 0.002364 ± 0.000703 | 6 | 60% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 1223 ± 3.88 | bytes: 9.059e-07 ± 1.47e-07 | 6 | 1% |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 3.25 ± 0.249 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.48 ± 0.335 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 29.02 ± 7.79 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.003e+04 ± 3.21 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 274.1 ± 2.24 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0.2504 ± 0.00654 | image barriers: 0.01693 ± 0.00265 | 3 | 2% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 16.98 ± 0.102 | image barriers: 25.96 ± 0.0587 | 3 | 0% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1390 ± 472 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 527.7 ± 138 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1949 ± 0.0817 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 51.36 ± 0.163 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.34 ± 0.103 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 39.9 ± 3.51 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 2425 ± 1.15 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 466.2 ± 5.04 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 587.2 ± 167 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 232.9 ± 44.1 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.31 ± 0.271 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 33.03 ± 0.163 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 4783 | dst pixels: 0.01064 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 1273 | dst pixels: 1.731e-05 | 2 | 0% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 15.02 ± 4.72 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 44.54 ± 4.69 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.007e+04 ± 3.57 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 472.1 ± 6.34 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 1016 | color attachments: 2071 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 384.8 | color attachments: 845.3 | 2 | 0% |
| gpu | vkCmdBlitImage | rgba8, nearest | 3701 ± 15.4 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 1297 ± 21.5 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 26.92 ± 0.206 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 7.67 ± 0.241 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 1224 ± 2.78 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 422.4 ± 9.07 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0.03 ± 0.0215 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 28.26 ± 7 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 2.86 ± 0.0043 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 979.5 ± 12.7 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 250.3 ± 9.14 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.14 ± 0.185 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 34.37 ± 0.142 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.29 ± 0.279 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 24.63 ± 0.245 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 7979 ± 242 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 1359 ± 38.4 | | 1 | |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 7973 ± 254 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 1356 ± 34.1 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 1744 ± 24.7 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 468 ± 3.69 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 25.21 ± 0.539 | bytes: 0.1813 ± 0.00826 | 3 | 1% |
| cpu_record | vkCmdPushConstants | +draw | 36.45 ± 0.122 | bytes: 0.001042 ± 0.00147 | 3 | 0% |
| gpu | vkCmdBeginRenderPass+End | clear/store | 903.2 | color attachments: 2104 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 374.5 | color attachments: 848.5 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.28 ± 0.0645 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 28.26 ± 6.6 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 78.98 ± 59.6 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 35.13 ± 4.2 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 1.037e+04 | dst pixels: 0.02111 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 1281 | dst pixels: -3.37e-06 | 2 | 0% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | -0.01 ± 0.0172 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 5.35 ± 0.0043 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 145.8 ± 48.8 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 89.59 ± 0.357 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 17.09 ± 6.51 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 16.65 ± 0.55 | | 1 | |
| gpu | vkCmdDispatch | trivial | 6.777 ± 1.24 | groups of 64: 0.62 ± 0.0654 | 4 | 22% |
| cpu_record | vkCmdDispatch | trivial | 14.26 ± 0.0643 | groups of 64: 1.98e-05 ± 7.97e-06 | 4 | 1% |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.05 ± 0.0215 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 27.88 ± 7.73 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 142.3 ± 54.4 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 52.25 ± 1.79 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 200.5 ± 25.5 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 32.67 ± 0.598 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 7.17 ± 3.23 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 14.15 ± 2.06 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1360 ± 13.4 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 87.18 ± 0.92 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 2.86 ± 0.658 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 4.97 ± 0 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 9.08 ± 1.39 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 155.5 ± 52.1 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 30.82 ± 2.39 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | -0.06 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 23.68 ± 0.163 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 79.51 ± 48.7 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 30.5 ± 0.847 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.29 ± 0.344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 24.44 ± 0.0817 | | 1 | |
| gpu | vkCmdBindDescriptorSets | +draw | 16.62 ± 12 | sets: 0.3248 ± 4.2 | 4 | 76% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 29.46 ± 0.513 | sets: 3.266 ± 0.202 | 4 | 1% |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 4.16 ± 7.58 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 17.09 ± 0.456 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 72.76 ± 25.4 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 24.38 ± 0.546 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.25 ± 0.301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 28.64 ± 7.96 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.28 ± 0.279 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 24.82 ± 0 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 2292 | dst pixels: 0.005445 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 1274 | dst pixels: 6.434e-06 | 2 | 0% |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 3206 ± 8.87 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 417.4 ± 20.9 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 87.92 | color attachments: 133.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 223.7 | color attachments: 78.07 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0.01 ± 0.0172 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 24.82 ± 0.245 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 5.72 ± 0.327 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 50.19 ± 44.9 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 13.54 ± 1.63 | | 1 | |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 3225 ± 30.4 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 418.6 ± 18.9 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 564.8 ± 0.189 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 11.65 ± 0.133 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 11.49 ± 2.4 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 21.82 ± 4.93 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 258.3 ± 94.8 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 217.1 ± 1.01 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 14.31 ± 25.2 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 32.37 ± 0.722 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 1293 ± 9.45 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 65.39 ± 0.606 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.25 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 24.7 ± 0.245 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.06 ± 0.0215 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 24.06 ± 0.0817 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 1.902e+04 ± 22.2 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 20.23 ± 0.486 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 3220 ± 10.6 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 470.3 ± 6.06 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 3323 ± 219 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1455 ± 36.6 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 2241 ± 10.4 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 422.9 ± 10.2 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 564.8 ± 0.0043 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 14.91 ± 0.206 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 3.05 ± 0.0043 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.29 ± 0.292 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 28.83 ± 6.89 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 1.01 ± 0.327 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 25.01 ± 0.245 | | 1 | |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 620.9 ± 2.94 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 355.1 ± 4.43 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.003e+04 ± 3.06 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 246.6 ± 50.2 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 3.05 ± 0.249 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 3253 ± 25.4 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 416.3 ± 22.3 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 2587 ± 19.3 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 175.9 ± 10.1 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1305 ± 1.47 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 271.7 ± 1.75 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 4.01 ± 0.163 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 14.22 ± 25.3 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 28.96 ± 4.72 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 4.96 ± 3.21 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0.38 ± 0.288 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 47.25 ± 8.05 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 278.7 ± 67.9 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 289.3 ± 22.9 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | -0.04 ± 0.0172 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 7.63 ± 0.494 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 1.381e+04 ± 16.4 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 1289 ± 23.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0.29 ± 0.138 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 34.74 ± 0.0645 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 119.3 ± 45.6 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 28.52 ± 9.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | -0.04 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 27.5 ± 6.75 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 138.7 ± 67.2 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 232.3 ± 21.2 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 72.01 ± 25.2 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 32.26 ± 0.61 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 51.72 ± 0.327 | | 1 | |
| cpu | vkQueueSubmit | empty | 5709 ± 100 | command buffers: 796.1 ± 13.2 | 7 | 3% |
| cpu | vkQueueSubmit | fill64 | 5725 ± 114 | command buffers: 807.4 ± 15.1 | 7 | 3% |
| cpu | vkQueueSubmit2 | empty | 5988 ± 162 | command buffers: 778 ± 20.6 | 7 | 5% |
| cpu | vkQueueSubmit2 | fill64 | 5717 ± 97.5 | command buffers: 808.1 ± 12.9 | 7 | 3% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 6778 ± 217 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 859.8 ± 3.37 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 814 ± 0.77 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 722 ± 1.75 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 753.6 ± 2.43 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 907 ± 1.02 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 1024 ± 4.62 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 6.081e+04 ± 122 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 6.141e+04 ± 416 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 6.144e+04 ± 416 | | 1 | |
