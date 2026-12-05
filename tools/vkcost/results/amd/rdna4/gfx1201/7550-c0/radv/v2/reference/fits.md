| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | 110.2 ± 71.3 | bytes: 0.0003932 ± 7.04e-05 | 5 | 34% |
| cpu_record | vkCmdClearColorImage | color | 1095 ± 4.15 | bytes: 1.779e-07 ± 1.34e-07 | 5 | 1% |
| gpu | vkCmdBindDescriptorSets | alone | -0.01 ± 9.01e-18 | sets: 0 ± 3.29e-18 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 6.884 ± 0.478 | sets: 3.103 ± 0.215 | 4 | 4% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 3.473 ± 1.13 | vertices: 0.02295 ± 0.0038; pixels: 0.006278 ± 0.00128 | 8 | 49% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 8.33 ± 0.41 | vertices: 1.998e-06 ± 7.37e-07; pixels: 2.035e-06 ± 1.12e-06 | 8 | 10% |
| gpu | vkCmdDraw | medium, blend off, depth on | 3.542 ± 1.38 | vertices: 0.02257 ± 0.00455; pixels: 0.007631 ± 0.00191 | 8 | 65% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 7.987 ± 0.333 | vertices: 1.824e-06 ± 5.87e-07; pixels: 2.053e-06 ± 9.03e-07 | 8 | 11% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 8.7 ± 2.57 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 35.04 ± 7.18 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0.12 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 34.63 ± 2.65 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 0.3567 | color attachments: 22.69 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 84.63 | color attachments: 54.03 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 210.2 ± 60 | bytes: 0.0007198 ± 0.000345 | 6 | 96% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 944.1 ± 4.73 | bytes: 5.57e-06 ± 2.3e-07 | 6 | 2% |
| gpu | vkCmdDrawIndirect | 1px | 25.21 ± 15.1 | draws: 13.41 ± 4.07 | 4 | 51% |
| cpu_record | vkCmdDrawIndirect | 1px | 11.62 ± 0.805 | draws: 0.01119 ± 0.0248 | 4 | 11% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 3.607 ± 1.49 | vertices: 0.0216 ± 0.00447; pixels: 0.004025 ± 0.00111 | 8 | 55% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 7.977 ± 0.401 | vertices: 1.844e-06 ± 6.78e-07; pixels: 1.421e-06 ± 1.04e-06 | 8 | 12% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.16 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 45.92 ± 16.3 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 6.319 ± 2.26 | vertices: 0.02139 ± 0.00453; pixels: 0.1188 ± 0.0238 | 8 | 64% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 7.195 ± 0.976 | vertices: 4.341e-06 ± 2.15e-06; pixels: 8.461e-06 ± 3.2e-06 | 8 | 36% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | -721.6 ± 160 | color attachments: 2877 ± 105 | 4 | 5% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | -20.12 ± 63 | color attachments: 768.4 ± 38.1 | 4 | 6% |
| gpu | vkCmdDispatch | heavy | 7.728 ± 0.329 | groups of 64: 5.218 ± 0.0752 | 4 | 3% |
| cpu_record | vkCmdDispatch | heavy | 14.81 ± 0.355 | groups of 64: 4.478e-06 ± 4.34e-05 | 4 | 4% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 41.93 ± 4.15 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 85.99 ± 3.1 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 63.63 ± 22.7 | bytes: 0.0003778 ± 0.000223 | 6 | 98% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 249.1 ± 1.33 | bytes: -1.383e-08 ± 4.85e-08 | 6 | 2% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 0.06 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 40.86 ± 3.33 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 3.493 ± 1.18 | vertices: 0.02053 ± 0.00392; pixels: 0.1176 ± 0.0217 | 8 | 65% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 7.844 ± 1.07 | vertices: 2.868e-06 ± 2.06e-06; pixels: 7.283e-06 ± 3.27e-06 | 8 | 35% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 5.28 | color attachments: 2650 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 71.01 | color attachments: 764.5 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.17 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 28.96 ± 3.82 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 163.3 ± 12.9 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 11.42 ± 0.821 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 980.7 ± 216 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 70.15 ± 9.69 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.1016 ± 0.0247 | buffer barriers: 0.0007556 ± 0.00294 | 5 | 45% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 19.12 ± 1.76 | buffer barriers: 9.886 ± 0.553 | 5 | 8% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 3.858 ± 1.62 | vertices: 0.02151 ± 0.0045; pixels: 0.002453 ± 0.000703 | 8 | 63% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 8.147 ± 0.56 | vertices: 2.373e-06 ± 9.87e-07; pixels: 1.958e-07 ± 1.46e-06 | 8 | 15% |
| gpu | pair copy+copy | one call, two regions | 143.4 ± 50.6 | bytes: 0.0006688 ± 0.000298 | 4 | 45% |
| cpu_record | pair copy+copy | one call, two regions | 498.7 ± 10.3 | bytes: -1.565e-06 ± 2.4e-06 | 4 | 4% |
| gpu | vkCmdBindDescriptorSets | +draw | 5.472 ± 0.583 | sets: -0.4701 ± 0.197 | 4 | 9% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 14.45 ± 1.39 | sets: 4.842 ± 0.605 | 4 | 5% |
| gpu | vkCmdBeginRendering+End | load/store | 34.2 ± 4.52 | color attachments: 5.006 ± 1.82 | 4 | 10% |
| cpu_record | vkCmdBeginRendering+End | load/store | 60.87 ± 11 | color attachments: 26.67 ± 4.95 | 4 | 8% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 16.65 ± 14.1 | color attachments: 12.74 ± 6.87 | 4 | 31% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 61.25 ± 6.2 | color attachments: 25.27 ± 2.76 | 4 | 6% |
| gpu | vkCmdCopyBuffer | src device-local | 78.42 ± 28.4 | bytes: 0.0002918 ± 0.000193 | 6 | 91% |
| cpu_record | vkCmdCopyBuffer | src device-local | 249.3 ± 1.07 | bytes: 3.351e-07 ± 4.18e-08 | 6 | 1% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 6.62 ± 1.56 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 25.56 ± 3.25 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 7.044 ± 1.86 | vertices: 0.02182 ± 0.00304; pixels: 0.00761 ± 0.00127 | 8 | 51% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 7.879 ± 0.292 | vertices: 1.939e-06 ± 5.11e-07; pixels: 1.829e-06 ± 7.8e-07 | 8 | 11% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 1207 ± 203 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 306.2 ± 4.6 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 3.59 ± 0.168 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.11 ± 0.0129 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 44.78 ± 4.59 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 4.774 ± 1.49 | vertices: 0.02155 ± 0.00344; pixels: 0.006269 ± 0.00123 | 8 | 52% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 8.293 ± 0.283 | vertices: 8.726e-07 ± 4.67e-07; pixels: 2.077e-06 ± 7.59e-07 | 8 | 9% |
| gpu | vkCmdDraw | medium, blend on, depth off | 4.487 ± 1.22 | vertices: 0.02054 ± 0.0029; pixels: 0.007771 ± 0.0013 | 8 | 53% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 7.713 ± 0.211 | vertices: 2.489e-06 ± 3.96e-07; pixels: 3.215e-06 ± 5.87e-07 | 8 | 6% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 5.475 ± 2.03 | vertices: 0.02271 ± 0.00491; pixels: 0.1182 ± 0.024 | 8 | 64% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 7.925 ± 0.849 | vertices: 3.809e-06 ± 1.78e-06; pixels: 8.996e-06 ± 2.74e-06 | 8 | 29% |
| gpu | vkCmdBeginRenderPass+End | load/store | 11.57 | color attachments: 11.14 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 88.08 | color attachments: 54.46 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 3.6 ± 1.64 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 7.69 ± 2.82 | | 1 | |
| gpu | vkCmdPushConstants | alone | -0.01 ± 1.81e-18 | bytes: 0 ± 2.51e-20 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 5.411 ± 0.27 | bytes: 0.006389 ± 0.00397 | 4 | 7% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 78.69 ± 2.51 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 19.29 ± 1.9 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 1385 ± 103 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 1032 ± 15.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | 21.45 ± 16.6 | color attachments: 9.749 ± 7.42 | 4 | 29% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 59.1 ± 6.47 | color attachments: 27.23 ± 2.92 | 4 | 6% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 3.65 ± 1.61 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 17.65 ± 1.65 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | -564.3 | color attachments: 2790 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 50.77 | color attachments: 781 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 993.2 ± 415 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 303.3 ± 6.83 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.08 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 41.61 ± 3.63 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 1.92 ± 0.881 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 550.8 ± 170 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 301.6 ± 6.47 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 874.3 ± 139 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 304.3 ± 6.09 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 5.838 ± 2.19 | vertices: 0.02212 ± 0.00486; pixels: 0.1187 ± 0.0243 | 8 | 64% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 7.467 ± 0.989 | vertices: 4.237e-06 ± 2.14e-06; pixels: 8.669e-06 ± 3.24e-06 | 8 | 38% |
| gpu | pair copy+copy | two calls, disjoint | 143.7 ± 43.5 | bytes: 0.0006797 ± 0.000264 | 4 | 44% |
| cpu_record | pair copy+copy | two calls, disjoint | 528.9 ± 6.77 | bytes: 1.717e-07 ± 1.61e-06 | 4 | 2% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 0.05 ± 0.0172 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 40.93 ± 3.65 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 163.2 ± 12 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 14.48 ± 0.843 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 2.04 ± 0.688 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 46.03 ± 7.35 | draws: 890 ± 3.67 | 4 | 1% |
| cpu_record | vkCmdDrawIndirect | half the target | 13.05 ± 0.438 | draws: 0.05484 ± 0.0153 | 4 | 5% |
| gpu | vkCmdDispatch | trivial | 5.609 ± 2.36 | groups of 64: 0.3948 ± 0.104 | 4 | 51% |
| cpu_record | vkCmdDispatch | trivial | 15.37 ± 0.146 | groups of 64: -7.86e-06 ± 1.77e-05 | 4 | 2% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 4.67 ± 0.284 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1345 ± 273 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 641.2 ± 5.82 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 2.88 ± 1.38 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 5012 | dst pixels: 0.004857 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 1002 | dst pixels: 2.768e-05 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 4.292 ± 1.62 | vertices: 0.02149 ± 0.0042; pixels: 0.007436 ± 0.00179 | 8 | 62% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 7.999 ± 0.506 | vertices: 2.424e-06 ± 9.18e-07; pixels: 2.14e-06 ± 1.37e-06 | 8 | 18% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 9.26 ± 2.92 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0.05597 ± 0.00309 | image barriers: 0.0231 ± 0.00151 | 3 | 2% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 25.44 ± 3.62 | image barriers: 15.13 ± 1.86 | 3 | 5% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 786.7 ± 146 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 65.77 ± 6.07 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 2039 ± 398 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 964.2 ± 14.6 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 116.8 ± 45.2 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 195.6 ± 10.1 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 170.4 ± 12.7 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 11.95 ± 3.61 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 550.7 | dst pixels: 0.003196 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 1014 | dst pixels: 3.967e-06 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 5.065 ± 8.15 | color attachments: 17.44 ± 4.51 | 4 | 24% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 57.81 ± 13.6 | color attachments: 26.88 ± 6.12 | 4 | 12% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 29.42 | color attachments: 8.667 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 76.67 | color attachments: 60.93 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.14 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 38.54 ± 4.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.1 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 39.79 ± 3.72 | | 1 | |
| gpu | vkCmdDispatch | medium | 11.13 ± 0.198 | groups of 64: 0.3168 ± 0.00382 | 4 | 2% |
| cpu_record | vkCmdDispatch | medium | 15.38 ± 0.472 | groups of 64: 0.0005981 ± 8.47e-05 | 4 | 5% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 199.4 ± 27.8 | bytes: 0.0009731 ± 0.000165 | 6 | 33% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 949.1 ± 1.98 | bytes: 1.303e-07 ± 7.27e-08 | 6 | 0% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 7675 ± 58.1 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 579.9 ± 14.5 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1049 ± 180 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 564.1 ± 7.78 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 1.92 ± 0.658 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | -1265 ± 219 | color attachments: 3078 ± 155 | 4 | 7% |
| cpu_record | vkCmdBeginRendering+End | clear/store | -23.6 ± 70.3 | color attachments: 769.4 ± 42.5 | 4 | 7% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 2.36 ± 0.254 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 30.62 ± 0.739 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 7.64 ± 2.19 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 468 ± 160 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 61.4 ± 8.91 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 590.3 ± 162 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 308.5 ± 6.82 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 5.099 ± 0.994 | draws: 29.56 ± 0.464 | 4 | 3% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 11.95 ± 0.393 | draws: 0.04591 ± 0.0136 | 4 | 5% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 822.4 ± 187 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 302 ± 9.74 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.11 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 37.7 ± 13.8 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 0.04333 | color attachments: 22.36 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 91.89 | color attachments: 52.62 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 1535 ± 236 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 88.21 ± 6.9 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 763 ± 174 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 578.1 ± 10.3 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.16 ± 0.0473 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 39.91 ± 2.24 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 61.05 ± 22 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 35.17 ± 7.69 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 5245 ± 702 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 1021 ± 6.87 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 155.9 ± 34.8 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 23.81 ± 1.38 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 565.1 ± 89.5 | draws: 853.5 ± 32.8 | 4 | 6% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 12.51 ± 0.98 | draws: 0.0601 ± 0.0345 | 4 | 11% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 55.64 ± 12.9 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 8855 ± 23.7 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 646.9 ± 14.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.09 ± 0.0215 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 51.28 ± 2.25 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 31.18 ± 0.623 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 13.62 ± 2.78 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 54.96 ± 8.33 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 4.57 ± 0.314 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.1 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 39.71 ± 7.98 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 3.97 ± 1.52 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 46.38 ± 4.81 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 513.3 ± 54.4 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 520.3 ± 9.14 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 15.79 ± 3.95 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 25.07 ± 1.83 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 1053 ± 198 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 314.7 ± 58.7 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.17 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 36.88 ± 2.85 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.1 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 33.16 ± 2.71 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 3.82 ± 1.65 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 18.73 ± 7.11 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 40.65 ± 4.34 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 12.36 ± 4.38 | bytes: -0.005675 ± 0.0495 | 3 | 33% |
| cpu_record | vkCmdPushConstants | +draw | 29.05 ± 1.05 | bytes: 0.05023 ± 0.0137 | 3 | 3% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 676.6 ± 5.61 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1086 ± 15.5 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 7.24 ± 0.662 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 1136 ± 151 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 296.8 ± 3.14 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 42.42 ± 12.9 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 97.2 ± 8.62 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 40.23 ± 2.19 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 25.07 ± 2.9 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 1.95 ± 0.241 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 665.4 ± 181 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 311.6 ± 5.25 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 5.79 ± 2.65 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 15.24 ± 5.25 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 7.17 ± 1.44 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 132 | pixels: 0.001326 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 574.4 | pixels: 6.424e-06 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 3553 ± 476 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 1354 ± 11.7 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1009 ± 171 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 597.6 ± 9.76 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 3.9 ± 1.7 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 10.14 ± 3.37 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 9168 ± 76.3 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 13.78 ± 2.89 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 6936 ± 392 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2051 ± 30.1 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 5.85 ± 1.71 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 8.96 ± 0.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 673.1 ± 81.3 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 760.4 ± 17.3 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 29.12 ± 9.73 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 640.4 ± 159 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 64.36 ± 14.8 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 6.12 ± 0.559 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 127.5 ± 34.4 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 88.29 ± 4.08 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | -0.01 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 29.17 ± 3.3 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 104 ± 35 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 113 ± 5.53 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.08 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 31.82 ± 2.91 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 229.2 ± 42.6 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 203.2 ± 60.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 5255 ± 41.8 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 2067 ± 290 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 4.79 ± 1.59 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 25.45 ± 1.56 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 3722 ± 480 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 1373 ± 26.1 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 4.81 ± 1.56 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 29.56 ± 11.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.09 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 38.77 ± 3.37 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 17.05 ± 3.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.11 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 25.92 ± 11 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 1433 | dst pixels: 0.004702 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 1012 | dst pixels: 1.508e-05 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 4443 ± 18.6 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 306.9 ± 14.1 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 3.61 ± 1.41 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 5.76 ± 1.84 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 1177 ± 346 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 51.81 ± 9.28 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0.17 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 38.79 ± 8.43 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 1213 ± 236 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 121.9 ± 6.94 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 3.54 ± 1.64 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 7.8 ± 0.585 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.09 ± 0.0086 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 66.67 ± 11.9 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 90.44 ± 36.1 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 18.23 ± 8.34 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 610.8 ± 187 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 302.9 ± 53.3 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.19 ± 0.0473 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 29.42 ± 7.47 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.01 ± 0.0129 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 29.11 ± 7.34 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1794 ± 361 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 632.8 ± 86.5 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 4.69 ± 1.7 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 18.79 ± 2.18 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1113 ± 169 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 112.1 ± 4.41 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 3.83 ± 0.404 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.16 ± 0.0473 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 40.13 ± 9.45 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 16.77 ± 3.81 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 23.99 ± 4.81 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0.09 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 34.85 ± 9.88 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 4441 ± 541 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 311.4 ± 60 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 4445 ± 48.7 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 310.3 ± 14.5 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 2.12 ± 0.628 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.12 ± 0.043 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 38.83 ± 10.3 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 1785 ± 85.1 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 632.3 ± 10.7 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 909.6 ± 173 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 314.8 ± 6.5 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 3624 ± 92.6 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1576 ± 26.1 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 156.2 ± 27 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 23 ± 1.26 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 7.74 ± 0.516 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 162.2 ± 37.3 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 40.49 ± 4.1 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 3.92 ± 1.41 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0.15 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 45.6 ± 12.6 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 185.6 ± 11.3 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 13.3 ± 0.899 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1022 ± 412 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 291.8 ± 54.6 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 139.6 ± 22.5 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 148.6 ± 6.61 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 54.74 ± 3.85 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | -0.01 ± 0.0043 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 9.53 ± 0.98 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0.1 ± 0.0473 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 45.5 ± 4.31 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 93.96 ± 35.2 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 24.74 ± 8.37 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | -0.01 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 34.57 ± 11.2 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 974.2 ± 411 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 300.8 ± 14.2 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 79.38 ± 23.2 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 24.6 ± 6.51 | | 1 | |
| cpu | vkQueueSubmit | empty | 4447 ± 165 | command buffers: 272.3 ± 14.9 | 7 | 7% |
| cpu | vkQueueSubmit | fill64 | 4608 ± 173 | command buffers: 283.4 ± 15.6 | 7 | 9% |
| cpu | vkQueueSubmit2 | empty | 4268 ± 148 | command buffers: 251 ± 13.1 | 7 | 7% |
| cpu | vkQueueSubmit2 | fill64 | 4504 ± 115 | command buffers: 279.2 ± 10.4 | 7 | 6% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 5440 ± 1.45e+03 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 502.8 ± 41.4 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 477.6 ± 41.8 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 426 ± 34.6 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 453.7 ± 37.9 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 509.7 ± 42.9 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 635.4 ± 77.3 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 5.519e+04 ± 1.38e+04 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 5.791e+04 ± 1.26e+04 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 5.783e+04 ± 9.5e+03 | | 1 | |
