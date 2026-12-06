| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdDraw | medium, blend on, depth off | 156 ± 34.1 | vertices: 1.285 ± 0.148; pixels: 1.441 ± 0.183 | 8 | 28% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 204 ± 16.2 | vertices: 0.0001495 ± 3.86e-05; pixels: 0.0001232 ± 4.92e-05 | 8 | 27% |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | -0.1 ± 0.0172 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 30.42 ± 3.38 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 158 ± 66.4 | vertices: 1.242 ± 0.295; pixels: 13.05 ± 3.06 | 8 | 77% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 197.4 ± 35.1 | vertices: 0.0002042 ± 0.000111; pixels: 0.001507 ± 0.000297 | 8 | 62% |
| gpu | pair copy+copy | two calls, disjoint | 5547 ± 670 | bytes: 0.2432 ± 0.0255 | 4 | 13% |
| cpu_record | pair copy+copy | two calls, disjoint | 7342 ± 680 | bytes: 0.0004784 ± 0.000224 | 4 | 20% |
| gpu | vkCmdDraw | medium, blend on, depth on | 157.9 ± 30.7 | vertices: 1.257 ± 0.132; pixels: 2.486 ± 0.272 | 8 | 32% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 205.6 ± 20.3 | vertices: 0.0001314 ± 4.91e-05; pixels: 0.0001877 ± 6.73e-05 | 8 | 22% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 158.5 ± 32.2 | vertices: 1.189 ± 0.134; pixels: 1.797 ± 0.216 | 8 | 38% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 203.1 ± 15.6 | vertices: 0.0001429 ± 3.65e-05; pixels: 0.0001192 ± 4.7e-05 | 8 | 27% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 54.45 ± 0.482 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 6617 ± 175 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 4902 ± 42.5 | | 1 | |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 2.214e+06 ± 1.54e+05 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.157e+04 ± 94.3 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 758.7 ± 0.0774 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 135.8 ± 0.245 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth off | 158 ± 66.4 | vertices: 1.241 ± 0.295; pixels: 13.05 ± 3.06 | 8 | 77% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 197.2 ± 34.6 | vertices: 0.0002016 ± 0.000108; pixels: 0.001542 ± 0.000297 | 8 | 61% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 5884 ± 97.4 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 4154 ± 40.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 382.5 ± 96.1 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/dontcare | -9.589e+04 ± 1.81e+03 | color attachments: 3.746e+05 ± 1.18e+03 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 250.3 ± 53.7 | color attachments: 3905 ± 31.5 | 4 | 1% |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 113.9 | color attachments: 0.7567 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 843.9 | color attachments: 199 | 2 | 0% |
| gpu | vkCmdClearAttachments | color, in pass | 3933 | pixels: 0.2619 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 2332 | pixels: 4.395e-06 | 2 | 0% |
| gpu | vkCmdBindDescriptorSets | alone | -0.1045 ± 0.00891 | sets: 5.551e-17 ± 0.00327 | 4 | 5% |
| cpu_record | vkCmdBindDescriptorSets | alone | 44.21 ± 0.227 | sets: 16.57 ± 0.0997 | 4 | 0% |
| gpu | pair copy+copy | one call, two regions | 5560 ± 669 | bytes: 0.244 ± 0.0255 | 4 | 13% |
| cpu_record | pair copy+copy | one call, two regions | 7784 ± 573 | bytes: 0.0004189 ± 0.00018 | 4 | 15% |
| gpu | vkCmdDraw | heavy, blend on, depth off | 157.9 ± 66.4 | vertices: 1.241 ± 0.295; pixels: 13.05 ± 3.06 | 8 | 77% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 197.2 ± 34.8 | vertices: 0.0002025 ± 0.000109; pixels: 0.001527 ± 0.000297 | 8 | 62% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 161.1 ± 0.808 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 201.7 ± 27.9 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 1921 ± 0.946 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 1997 ± 9.05 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 4131 ± 1.47e+03 | bytes: 0.05922 ± 0.0283 | 6 | 73% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 5069 ± 124 | bytes: 3.333e-05 ± 6.18e-06 | 6 | 9% |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 2.787e+05 ± 304 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 4286 ± 31.2 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 158 ± 66.4 | vertices: 1.241 ± 0.295; pixels: 13.05 ± 3.06 | 8 | 77% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 197.1 ± 34.9 | vertices: 0.0002023 ± 0.00011; pixels: 0.001519 ± 0.000297 | 8 | 62% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 114.4 ± 0.134 | color attachments: 0.1728 ± 0.049 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 639.4 ± 53.4 | color attachments: 191.7 ± 22.9 | 4 | 6% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 549.3 ± 28.7 | | 1 | |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 67.52 ± 11.3 | | 1 | |
| gpu | vkCmdDraw | trivial, blend off, depth off | 158.2 ± 60.8 | vertices: 1.229 ± 0.234; pixels: 0.291 ± 0.0773 | 8 | 68% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 201.1 ± 4.42 | vertices: 0.000157 ± 1.01e-05; pixels: 3.409e-05 ± 1.19e-05 | 8 | 7% |
| gpu | vkCmdDraw | medium, blend off, depth on | 157.7 ± 39.6 | vertices: 1.267 ± 0.17; pixels: 2.082 ± 0.301 | 8 | 43% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 205.9 ± 20.2 | vertices: 0.0001309 ± 4.88e-05; pixels: 0.000186 ± 6.68e-05 | 8 | 21% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 476.7 ± 69.9 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 6.508e+05 ± 574 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 6640 ± 63.2 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 5953 ± 6.03 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 4868 ± 46.5 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | -9.731e+04 | color attachments: 3.757e+05 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 488.4 | color attachments: 4320 | 2 | 0% |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 45.5 ± 1.67 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 114 | color attachments: 0.6467 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 889.8 | color attachments: 199 | 2 | 0% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 158.3 ± 43.6 | vertices: 1.199 ± 0.179; pixels: 1.388 ± 0.234 | 8 | 53% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 203.7 ± 15.7 | vertices: 0.0001379 ± 3.65e-05; pixels: 0.0001159 ± 4.74e-05 | 8 | 26% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 1.21e+05 ± 1.6e+04 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 2504 ± 63 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 158.9 ± 35.1 | vertices: 1.152 ± 0.136; pixels: 0.8138 ± 0.112 | 8 | 36% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 203.2 ± 4.12 | vertices: 0.0001429 ± 9.51e-06; pixels: 7.585e-05 ± 1.17e-05 | 8 | 5% |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 397.7 ± 1.07 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 1104 ± 15.5 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | -75.95 ± 446 | draws: 1.201e+05 ± 230 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 112.6 ± 8.34 | draws: 684.3 ± 3.92 | 4 | 1% |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 24.16 ± 0.0301 | | 1 | |
| gpu | vkCmdDraw | medium, blend off, depth off | 157.5 ± 50.3 | vertices: 1.308 ± 0.215; pixels: 0.9829 ± 0.191 | 8 | 49% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 203.1 ± 15.9 | vertices: 0.0001498 ± 3.8e-05; pixels: 0.000123 ± 4.84e-05 | 8 | 27% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.003e+06 ± 6.24e+04 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 5788 ± 94 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 6747 ± 17.2 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 7227 ± 170 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 593.5 ± 0.709 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 534.6 ± 3.71 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | -9.725e+04 | color attachments: 3.757e+05 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 503.1 | color attachments: 4327 | 2 | 0% |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 1.003e+06 ± 6.22e+04 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 5739 ± 77.9 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 6.384e+04 ± 1.05e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 4950 ± 38.8 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.45 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 150.2 ± 7.05 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | -0.11 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 31.71 ± 0.0258 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 5018 ± 1.84 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 444.4 ± 16.4 | | 1 | |
| gpu | vkCmdDrawIndirect | 1px | 857.7 ± 368 | draws: 565.7 ± 107 | 4 | 35% |
| cpu_record | vkCmdDrawIndirect | 1px | 498.8 ± 285 | draws: 336.2 ± 86.3 | 4 | 32% |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 5956 ± 15.1 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 4912 ± 47.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 108.3 ± 28.1 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 208.9 ± 0.83 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 261.2 ± 1.2 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 2993 ± 304 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 372.7 ± 11.4 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/store | 10.82 ± 0.512 | color attachments: 386.2 ± 0.303 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | load/store | 376.7 ± 94.2 | color attachments: 661.8 ± 49.6 | 4 | 6% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 3206 ± 12 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 4041 ± 107 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 4120 ± 1.45e+03 | bytes: 0.05955 ± 0.0279 | 6 | 73% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 5088 ± 136 | bytes: 3.324e-05 ± 6.72e-06 | 6 | 10% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | -0.1 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 359.6 ± 83.5 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 553 ± 30.5 | | 1 | |
| gpu | vkCmdBeginRendering+End | dontcare/store | 114.5 ± 0.172 | color attachments: 0.1519 ± 0.0629 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 660.8 ± 41.5 | color attachments: 184.6 ± 17.7 | 4 | 4% |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.45 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 77.61 ± 20.4 | | 1 | |
| gpu | vkCmdBindDescriptorSets | +draw | 543.4 ± 0.326 | sets: 0.04393 ± 0.119 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 871.5 ± 4.58 | sets: 18.01 ± 1.7 | 4 | 0% |
| gpu | vkCmdDispatch | medium | 729 ± 14.9 | groups of 64: 25.55 ± 0.339 | 4 | 2% |
| cpu_record | vkCmdDispatch | medium | 135.2 ± 0.665 | groups of 64: 0.00215 ± 9.68e-05 | 4 | 1% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 161.7 ± 0.761 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 202.9 ± 18.3 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 25.41 ± 2.04 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 7.844e+05 ± 4.93e+04 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 8680 ± 117 | | 1 | |
| gpu | vkCmdCopyBuffer | src device-local | 4074 ± 313 | bytes: 0.2376 ± 0.0151 | 6 | 14% |
| cpu_record | vkCmdCopyBuffer | src device-local | 4697 ± 35.6 | bytes: 0.0002242 ± 4.76e-06 | 6 | 3% |
| gpu | vkCmdCopyBuffer | src host-visible | 4088 ± 252 | bytes: 0.232 ± 0.0119 | 6 | 10% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 4732 ± 28.5 | bytes: 0.0001628 ± 3.04e-06 | 6 | 2% |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 68.11 ± 0.516 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 0.62 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 98.3 ± 25.1 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 1100 ± 365 | draws: 695.2 ± 103 | 4 | 27% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 525 ± 319 | draws: 345.3 ± 96 | 4 | 34% |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 4.091e+05 ± 5.33e+04 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 5476 ± 224 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 39.4 ± 0.0645 | | 1 | |
| gpu | vkCmdPushConstants | alone | -0.1009 ± 0.00615 | bytes: -0.0001122 ± 9.21e-05 | 4 | 8% |
| cpu_record | vkCmdPushConstants | alone | 54.55 ± 1.39 | bytes: 0.102 ± 0.0215 | 4 | 3% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 1320 ± 139 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 64.36 ± 0.494 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 5016 ± 1.15e+03 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 295 ± 1.01 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 1320 ± 186 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 73.86 ± 12.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 99.61 ± 8.53 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1.257e+05 ± 1.86e+03 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 9814 ± 78.6 | | 1 | |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 6.387e+04 ± 1.08e+03 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 4894 ± 45.9 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 377.5 ± 0.963 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.55 ± 9.7e-17 | buffer barriers: 1.388e-17 ± 1.17e-17 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 57.74 ± 0.65 | buffer barriers: 1.326 ± 0.0911 | 5 | 2% |
| gpu | vkCmdDispatch | trivial | 757.9 ± 47.7 | groups of 64: 20.3 ± 0.879 | 4 | 8% |
| cpu_record | vkCmdDispatch | trivial | 135.1 ± 0.679 | groups of 64: 0.00211 ± 9.86e-05 | 4 | 1% |
| gpu | vkCmdClearColorImage | color | -7446 ± 1.95e+03 | bytes: 0.07739 ± 0.00458 | 5 | 15% |
| cpu_record | vkCmdClearColorImage | color | 2730 ± 23.3 | bytes: 1.68e-05 ± 9.41e-07 | 5 | 2% |
| gpu | vkCmdBeginRendering+End | clear/store | -9.67e+04 ± 1.73e+03 | color attachments: 3.748e+05 ± 1.13e+03 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 285 ± 61 | color attachments: 3892 ± 35.7 | 4 | 1% |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 238.7 ± 0.236 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 304.9 ± 76.4 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 69.84 ± 6.17 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/store | 9.83 | color attachments: 386.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 995.5 | color attachments: 537.4 | 2 | 0% |
| gpu | vkCmdBlitImage | rgba32f, linear | 1.335e+06 | dst pixels: 2 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 4228 | dst pixels: 7.708e-05 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | load/dontcare | 10.63 ± 1.09 | color attachments: 386.4 ± 0.646 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 388.6 ± 71.6 | color attachments: 644.2 ± 37.4 | 4 | 5% |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 6606 ± 168 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 4929 ± 45.1 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 11.89 | color attachments: 385.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 792.3 | color attachments: 573.3 | 2 | 0% |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 23.5 ± 5.99 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 104.4 ± 15.3 | | 1 | |
| gpu | vkCmdDispatch | heavy | 1124 ± 28.7 | groups of 64: 598.4 ± 5.7 | 4 | 2% |
| cpu_record | vkCmdDispatch | heavy | 135.5 ± 0.923 | groups of 64: 0.03026 ± 0.000418 | 4 | 1% |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 1.21e+05 ± 1.61e+04 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 2281 ± 62.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 2214 ± 688 | image barriers: 1173 ± 347 | 3 | 12% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 2420 ± 402 | image barriers: 1663 ± 210 | 3 | 6% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 2789 ± 166 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 231.5 ± 1.21 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.68 ± 0.163 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 105.8 ± 28.8 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 3056 ± 538 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 303.6 ± 47.5 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1.029e+04 ± 132 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 8661 ± 64.4 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.55 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 79.67 ± 0.525 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 6.356e+05 | dst pixels: 0.9161 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 3950 | dst pixels: 0.0002223 | 2 | 0% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 3178 ± 174 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 303.4 ± 3.03 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.216e+06 ± 1.54e+05 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.152e+04 ± 102 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | -0.1 ± 0.0344 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 25.4 ± 4.96 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 84.85 ± 2.54 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.11 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 540.4 ± 82.2 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 5888 ± 182 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 4129 ± 37 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 306.8 ± 36.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 52.83 ± 16.5 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 6.382e+04 ± 1.03e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 4924 ± 46.2 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 351.8 ± 1.1 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 196.7 ± 0.421 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 161.3 ± 0.752 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 226.3 ± 61.7 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 2.761e+05 ± 35.6 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 2630 ± 32.8 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.51 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 102 ± 1.25 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 25.39 ± 0.0215 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 60 ± 6.2 | | 1 | |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 4.057e+05 ± 5.41e+04 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 6317 ± 118 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 593.9 ± 0.58 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 525.1 ± 2.37 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 8.783e+05 ± 1.41e+04 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 243.6 ± 1.02 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 474.2 ± 0.331 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 255.5 ± 37 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 4.097e+05 ± 5.37e+04 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 1.475e+04 ± 407 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 1.218e+05 ± 1.68e+04 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 2514 ± 22.7 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 3.854e+05 ± 3.72e+04 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 3989 ± 70.8 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 129.6 ± 330 | draws: 1.199e+05 ± 171 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 125 ± 13.1 | draws: 636.9 ± 6.06 | 4 | 2% |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 4030 ± 1.47 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 303.9 ± 1.69 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 0.62 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 65.68 ± 0.314 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 1086 ± 1.13 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 589 ± 10.1 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.51 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 54.84 ± 9.98 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 1837 ± 0.817 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 1703 ± 11.1 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 5251 ± 953 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 460.5 ± 101 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 544.3 ± 1 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 1230 ± 111 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 208.9 ± 0.752 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 260.8 ± 21.6 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 107.9 ± 10.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 115.1 ± 0.662 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 390.3 ± 5.43 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 65 ± 0.503 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 2.696e+05 | dst pixels: 0.4416 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 3971 | dst pixels: 2.96e-05 | 2 | 0% |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 758.6 ± 0.0516 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 142.4 ± 0.185 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1.215e+05 ± 1.68e+04 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 2296 ± 17.6 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 44.15 ± 0.267 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 543.6 ± 0.847 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 887.2 ± 87.6 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 3.73e+04 ± 0.813 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 304.8 ± 1.14 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 8424 ± 14.8 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 7796 ± 77.3 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 1320 ± 0.043 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 60.22 ± 0.314 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 542.4 ± 0.0255 | bytes: 0.0031 ± 0.000307 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 722.7 ± 2.16 | bytes: 0.1214 ± 0.0261 | 3 | 0% |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.55 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 98.63 ± 0.516 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 3789 ± 3.16 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 710.2 ± 2.21 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 6605 ± 131 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 4880 ± 49.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 64.67 ± 17 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 0.62 ± 0.107 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 55.67 ± 13.3 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1.283e+05 ± 1.23e+03 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 9809 ± 80.9 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 205.2 ± 0.228 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 287.8 ± 1.13 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 1320 ± 0.0215 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 87.35 ± 19.6 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | -0.11 ± 0.0086 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 45.4 ± 6.27 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 102.1 ± 24.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0.55 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 54.47 ± 0.4 | | 1 | |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2.753e+05 ± 77.7 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2093 ± 30.3 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.003e+06 ± 6.26e+04 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 5733 ± 71.7 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.11 ± 0.0301 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 24.14 ± 6.52 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 8609 ± 21.8 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 7822 ± 150 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 5958 ± 5.68 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 4931 ± 41.7 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 201.9 ± 0.77 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 304 ± 73.4 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 160.3 ± 0.0215 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 807.5 ± 69.6 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 201.9 ± 0.636 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 303.9 ± 1.1 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 31.23 ± 0.267 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 3187 ± 15.9 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 4040 ± 138 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 2.754e+05 ± 694 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 2033 ± 9.45 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 1877 ± 1.23 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 1694 ± 3.07 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 1.21e+06 ± 3.71e+03 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 4220 ± 775 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0.68 ± 0.116 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 64.24 ± 16.6 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 474.1 ± 0.864 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 253.3 ± 36.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 0.62 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 105.8 ± 6.66 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 208.7 ± 0.249 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 294.6 ± 0.813 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | -0.1 ± 0.0086 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 595.1 ± 88.4 | | 1 | |
| cpu | vkQueueSubmit | empty | 7.138e+04 ± 1.48e+03 | command buffers: 2639 ± 107 | 7 | 4% |
| cpu | vkQueueSubmit | fill64 | 9.551e+04 ± 2.47e+03 | command buffers: 2762 ± 162 | 7 | 8% |
| cpu | vkQueueSubmit2 | empty | 9.105e+04 ± 2.12e+03 | command buffers: 2314 ± 133 | 7 | 6% |
| cpu | vkQueueSubmit2 | fill64 | 8.506e+04 ± 7.24e+03 | command buffers: 2560 ± 493 | 7 | 17% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 9.822e+04 ± 3.42e+03 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 3182 ± 36.7 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 1443 ± 5.89 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 1277 ± 8.74 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 1397 ± 5.18 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 2718 ± 9.63 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 1848 ± 18.6 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 1.457e+05 ± 1.85e+04 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 1.553e+05 ± 2.23e+04 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 1.14e+05 ± 329 | | 1 | |
