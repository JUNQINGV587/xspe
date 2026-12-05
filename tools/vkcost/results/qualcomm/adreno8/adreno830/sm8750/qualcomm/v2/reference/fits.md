| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 86.06 ± 50.6 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 10.32 ± 8.93 | | 1 | |
| gpu | vkCmdDispatch | heavy | 870.5 ± 28.7 | groups of 64: 93.44 ± 1.69 | 4 | 3% |
| cpu_record | vkCmdDispatch | heavy | 334 ± 3.53 | groups of 64: 0.01306 ± 0.000637 | 4 | 2% |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 1572 ± 378 | | 1 | |
| gpu | vkCmdDraw | trivial, blend off, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 551.7 ± 40.5 | vertices: 7.303e-05 ± 6.83e-05; pixels: 0.0001662 ± 0.00011 | 8 | 21% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 4164 ± 707 | bytes: 0.01809 ± 0.00363 | 6 | 37% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 3417 ± 248 | bytes: 3.305e-05 ± 1.36e-05 | 6 | 25% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 301.5 ± 187 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 100.2 ± 37.2 | | 1 | |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 2.905e+05 ± 2.47e+04 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.499e+04 ± 3.61e+03 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 30.57 ± 8.49 | | 1 | |
| gpu | vkCmdDraw | medium, blend off, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 568.2 ± 36.8 | vertices: 9.71e-05 ± 6.19e-05; pixels: 0.0001532 ± 9.81e-05 | 8 | 18% |
| gpu | vkCmdDraw | heavy, blend off, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 530.6 ± 89.2 | vertices: 0.0002316 ± 0.000184; pixels: 0.0007911 ± 0.000305 | 8 | 44% |
| gpu | vkCmdBeginRenderPass+End | clear/store | -1.54e+04 | color attachments: 2.092e+04 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 3464 | color attachments: 1943 | 2 | 0% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 640.5 ± 7.36 | vertices: 2.138e-05 ± 1.1e-05; pixels: 1.639e-05 ± 1.83e-05 | 8 | 3% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 367.2 ± 77.7 | vertices: 0.0001944 ± 0.000176; pixels: 0.0004497 ± 0.000266 | 8 | 44% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 83.39 ± 42.5 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 4761 ± 1.32e+03 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 593.4 ± 9.38 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 541.7 ± 95.1 | vertices: 0.000229 ± 0.000194; pixels: 0.0007907 ± 0.000324 | 8 | 43% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 1158 ± 868 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 588.3 ± 6.61 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0 ± 0 | buffer barriers: 0 ± 0 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 75.63 ± 29.4 | buffer barriers: 24.47 ± 7.78 | 5 | 32% |
| gpu | vkCmdDraw | medium, blend on, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 575.5 ± 36.9 | vertices: 9.591e-05 ± 6.2e-05; pixels: 0.0001599 ± 9.85e-05 | 8 | 18% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 4642 ± 1.14e+03 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 396.6 ± 6.18 | | 1 | |
| gpu | vkCmdDispatch | medium | 435.3 ± 212 | groups of 64: 12.22 ± 4.17 | 4 | 71% |
| cpu_record | vkCmdDispatch | medium | 336.8 ± 2.29 | groups of 64: 0.001057 ± 0.00029 | 4 | 1% |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 141.3 ± 39.2 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 3315 ± 798 | bytes: 0.03032 ± 0.00742 | 6 | 53% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 3389 ± 251 | bytes: 3.29e-05 ± 1.38e-05 | 6 | 27% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 104.2 ± 46.3 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 0 ± 0 | draws: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 681.1 ± 83 | draws: 2.549 ± 2.79 | 4 | 17% |
| gpu | vkCmdClearColorImage | color | 2555 ± 122 | bytes: 0.0047 ± 7.98e-05 | 5 | 4% |
| cpu_record | vkCmdClearColorImage | color | 2415 ± 68.3 | bytes: 3.463e-06 ± 2.32e-06 | 5 | 7% |
| gpu | vkCmdDraw | medium, blend off, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 633.6 ± 12.2 | vertices: 5.206e-05 ± 1.88e-05; pixels: 3.32e-05 ± 3.05e-05 | 8 | 4% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 27.87 ± 0.0086 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 9728 ± 270 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 3339 ± 603 | | 1 | |
| gpu | vkCmdBindDescriptorSets | alone | 0 ± 0 | sets: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 159.6 ± 33.1 | sets: -18.26 ± 10.4 | 4 | 24% |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 23.99 ± 11.4 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 9926 ± 2.93e+03 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 3724 ± 224 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 707.8 ± 263 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 140.2 ± 51.2 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 9690 ± 1.18e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 3279 ± 725 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 28.8 ± 24.9 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 26.98 ± 7.98 | | 1 | |
| gpu | vkCmdBindDescriptorSets | +draw | 0 ± 0 | sets: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 947.5 ± 109 | sets: 51.9 ± 41.4 | 4 | 10% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 9679 ± 1.98e+03 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 3477 ± 603 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 0 ± 0 | draws: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 804.2 ± 6.64 | draws: 1.43 ± 0.215 | 4 | 1% |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 1503 ± 368 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | -1.522e+04 | color attachments: 2.088e+04 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 798.6 | color attachments: 2708 | 2 | 0% |
| gpu | vkCmdPushConstants | alone | 0 ± 0 | bytes: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 35.36 ± 1.01 | bytes: -0.104 ± 0.0113 | 4 | 5% |
| gpu | vkCmdDraw | trivial, blend on, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 648.7 ± 7 | vertices: 5.954e-06 ± 1.03e-05; pixels: 3.335e-05 ± 1.74e-05 | 8 | 3% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 655.6 ± 806 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 301.5 ± 5.52 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 74.79 ± 38.9 | | 1 | |
| gpu | pair copy+copy | two calls, disjoint | 4538 ± 744 | bytes: 0.02954 ± 0.00534 | 4 | 25% |
| cpu_record | pair copy+copy | two calls, disjoint | 5898 ± 348 | bytes: 0.000447 ± 0.000123 | 4 | 11% |
| gpu | vkCmdDraw | medium, blend on, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 572.5 ± 35.5 | vertices: 7.067e-05 ± 5.83e-05; pixels: 0.0001687 ± 9.47e-05 | 8 | 18% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 171.4 ± 53.5 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/store | 0.95 | color attachments: -0.01 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 1150 | color attachments: 41.34 | 2 | 0% |
| gpu | vkCmdCopyBuffer | src device-local | 3580 ± 591 | bytes: 0.02987 ± 0.00524 | 6 | 39% |
| cpu_record | vkCmdCopyBuffer | src device-local | 3615 ± 213 | bytes: 2.751e-05 ± 1.09e-05 | 6 | 23% |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 4450 ± 2.78e+03 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 6528 ± 2.49e+03 | | 1 | |
| gpu | vkCmdDrawIndirect | 1px | 0 ± 0 | draws: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | 1px | 693 ± 65.5 | draws: 2.223 ± 2.18 | 4 | 14% |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 664.7 ± 262 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 49.9 ± 49 | | 1 | |
| gpu | vkCmdBeginRendering+End | dontcare/store | 1.914 ± 0.0305 | color attachments: 0.01109 ± 0.0112 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 2.428e+04 ± 2.88e+03 | color attachments: 1702 ± 1.1e+03 | 4 | 10% |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 50.92 ± 46 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 278.6 ± 138 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 94.83 ± 23.8 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 541.9 ± 92.5 | vertices: 0.0002336 ± 0.000189; pixels: 0.0007647 ± 0.000311 | 8 | 45% |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 179.7 ± 61.4 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1.538e+04 ± 58.7 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 2.925e+04 ± 1.63e+03 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 726.4 ± 4.31e+03 | color attachments: 1.51e+04 ± 2.5e+03 | 4 | 16% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 2.535e+04 ± 1.83e+03 | color attachments: 2311 ± 713 | 4 | 5% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 0 ± 0 | vertices: 0 ± 0; pixels: 0 ± 0 | 8 | 0% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 522.4 ± 91.9 | vertices: 0.0002382 ± 0.000192; pixels: 0.0007894 ± 0.000315 | 8 | 47% |
| gpu | vkCmdBlitImage | rgba32f, linear | 4.267e+04 | dst pixels: 0.04168 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 2379 | dst pixels: 0.000892 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 1.717e+04 ± 10.9 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 3.244e+04 ± 2.2e+03 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1.863e+04 ± 324 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 5562 ± 931 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/store | 1.914 ± 0.0425 | color attachments: 0.004004 ± 0.0156 | 4 | 2% |
| cpu_record | vkCmdBeginRendering+End | load/store | 2.301e+04 ± 975 | color attachments: 2440 ± 383 | 4 | 3% |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 58.71 ± 26.9 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 0.64 | color attachments: 0 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 1215 | color attachments: 6.707 | 2 | 0% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1554 ± 403 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 260.6 ± 78.3 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 0 | pixels: 0 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 2710 | pixels: -0.0001168 | 2 | 0% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 836.4 ± 162 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 3.016e+04 ± 62.3 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 3.052e+04 ± 1.88e+03 | | 1 | |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 1.953 ± 0.0793 | color attachments: 0.007933 ± 0.0291 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 2.513e+04 ± 1.59e+03 | color attachments: 1754 ± 614 | 4 | 4% |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 48.26 ± 50 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 0.6333 | color attachments: 0.006667 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 1092 | color attachments: 62.1 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 52.17 ± 40.7 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 297.9 ± 158 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 0 ± 0 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 2524 ± 426 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 3110 ± 392 | bytes: 0.021 ± 0.003 | 6 | 28% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 3410 ± 259 | bytes: 3.41e-05 ± 1.44e-05 | 6 | 25% |
| gpu | vkCmdBeginRendering+End | clear/store | 810.8 ± 4.77e+03 | color attachments: 1.487e+04 ± 2.76e+03 | 4 | 18% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 3.054e+04 ± 2.23e+03 | color attachments: 720.2 ± 826 | 4 | 7% |
| gpu | vkCmdBeginRendering+End | load/dontcare | 1.946 ± 0.0819 | color attachments: 0.01383 ± 0.0301 | 4 | 4% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 2.513e+04 ± 1.08e+03 | color attachments: 2060 ± 417 | 4 | 3% |
| gpu | vkCmdDispatch | trivial | 869.7 ± 218 | groups of 64: 11.93 ± 2.34 | 4 | 38% |
| cpu_record | vkCmdDispatch | trivial | 336.8 ± 4.84 | groups of 64: 0.001097 ± 0.000613 | 4 | 3% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 612.3 ± 197 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 626.6 ± 280 | | 1 | |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 37.74 ± 11.6 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 5308 ± 876 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 6063 ± 458 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 137 ± 32.3 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 126.5 ± 51.3 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 2684 ± 1.49e+03 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 596.2 ± 14.1 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 3536 ± 2.28e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 3811 ± 650 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0 ± 0 | image barriers: 0 ± 0 | 3 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 170.3 ± 76.2 | image barriers: -7.971 ± 26.1 | 3 | 38% |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 40.28 ± 41.5 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 0.64 | color attachments: 0 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 1214 | color attachments: 12.02 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 168.4 ± 138 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 57.74 ± 28.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 2.01 ± 0.0989 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 2.723e+04 ± 1.77e+03 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 873.4 ± 435 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 1133 ± 204 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 670.4 ± 306 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.884e+05 ± 1.34e+04 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.135e+04 ± 4.61e+03 | | 1 | |
| gpu | pair copy+copy | one call, two regions | 5130 ± 818 | bytes: 0.02819 ± 0.00516 | 4 | 20% |
| cpu_record | pair copy+copy | one call, two regions | 5454 ± 321 | bytes: 0.0005015 ± 0.000121 | 4 | 12% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 80.41 ± 21.9 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 996.5 ± 1.31e+03 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 507.9 ± 6.03 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 80.4 ± 20.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 72.36 ± 52.4 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 4665 ± 1e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 4208 ± 689 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 0 ± 0 | bytes: 0 ± 0 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 542.7 ± 107 | bytes: -0.08898 ± 1.25 | 3 | 17% |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 50.89 ± 35.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 143.7 ± 44.6 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 134.7 ± 41.8 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 0 ± 0 | draws: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 810.8 ± 9.01 | draws: 1.473 ± 0.291 | 4 | 2% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 4190 ± 813 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 3805 ± 547 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 606.3 ± 249 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 906 ± 379 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 330.1 ± 95.4 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 630 ± 35.7 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 2 ± 0.103 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 2.698e+04 ± 1.55e+03 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 84.42 ± 43.9 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 1.524e+04 ± 31.1 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 2450 ± 279 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 21.4 ± 7.94 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 92.2 ± 37.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 77.64 ± 40.3 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 185.5 ± 77.3 | | 1 | |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1.204e+04 ± 149 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2073 ± 156 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 1.369e+05 ± 7.11e+03 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 5075 ± 28.9 | | 1 | |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 1.935e+04 ± 3.09e+03 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 3.113e+04 ± 2.79e+03 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 321.1 ± 135 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 653.9 ± 5.22 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 4.166e+04 ± 1.6e+03 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2.904e+04 ± 3.66e+03 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 3.018e+04 ± 99.6 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 2.833e+04 ± 1.72e+03 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 2.184e+04 ± 79.6 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 3.032e+04 ± 1.37e+03 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 4.314e+04 ± 105 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 3087 ± 399 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 27.87 ± 9.18 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 43.14 ± 13.4 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 470 ± 451 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 375.8 ± 91 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 147.3 ± 26.5 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 995.1 ± 564 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 664.8 ± 67.9 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 85.96 ± 32.9 | | 1 | |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 3.021e+04 ± 34.9 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 3.138e+04 ± 1.67e+03 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 882.4 ± 311 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 731.4 ± 281 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 1.711e+04 | dst pixels: 0.02684 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 2892 | dst pixels: -0.0003329 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 133.8 ± 14.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 143.7 ± 50 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 1.085e+04 | dst pixels: 0.01671 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 2685 | dst pixels: -0.0001625 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.285e+05 ± 3.61e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 5173 ± 169 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 79.08 ± 24.5 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 1.66e+04 ± 124 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 605.8 ± 8.74 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 3.749e+04 ± 1.05e+03 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 3.03e+04 ± 2.3e+03 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 100.1 ± 97 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 7225 ± 1.07e+03 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 5197 ± 850 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 4450 ± 765 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 348.8 ± 6.8 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0 ± 0.0043 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 159.4 ± 85.2 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 628.4 ± 124 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 2539 ± 246 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 3432 ± 209 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 106.9 ± 42.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 114.9 ± 45.9 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1.858e+04 ± 116 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 5269 ± 801 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 1152 ± 240 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 487.9 ± 149 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 99.95 ± 22.9 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 30.57 ± 10.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 134.8 ± 31.3 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 921 ± 375 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 143.7 ± 43 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.354e+05 ± 7.32e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 5199 ± 42.8 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 26.07 ± 2.88 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 4644 ± 2.89e+03 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 6115 ± 1.02e+03 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 4989 ± 2.36e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 3198 ± 682 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 2e+04 ± 2.25e+03 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 3.205e+04 ± 1.96e+03 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 513.7 ± 142 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 799.2 ± 312 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 21.12 ± 10.1 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 141.3 ± 44.3 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 487.9 ± 138 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 115 ± 34.8 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 1531 ± 377 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 13.77 ± 9.73 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 131.2 ± 14.5 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 635.4 ± 160 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 138.3 ± 42.9 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 3.024e+04 ± 25.7 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 2.813e+04 ± 869 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 451.8 ± 193 | | 1 | |
| cpu | vkQueueSubmit | empty | 3.348e+04 ± 1.17e+03 | command buffers: 1017 ± 79.1 | 7 | 8% |
| cpu | vkQueueSubmit | fill64 | 3.845e+04 ± 868 | command buffers: 1409 ± 62.4 | 7 | 5% |
| cpu | vkQueueSubmit2 | empty | 2.403e+04 ± 4.87e+03 | command buffers: 1464 ± 412 | 7 | 44% |
| cpu | vkQueueSubmit2 | fill64 | 2.897e+04 ± 4.24e+03 | command buffers: 1693 ± 358 | 7 | 32% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 3.134e+04 ± 7.99e+03 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 14.69 ± 7.86 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 8.44 ± 4.5 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 10.52 ± 5.62 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 586.6 ± 185 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 1464 ± 164 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 379.9 ± 24.8 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 3.46e+05 ± 9.5e+04 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 2.9e+05 ± 3.46e+04 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 2.795e+05 ± 5.28e+04 | | 1 | |
