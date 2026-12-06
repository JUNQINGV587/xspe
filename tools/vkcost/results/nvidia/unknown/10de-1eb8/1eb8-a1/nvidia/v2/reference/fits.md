| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | -875.5 ± 21 | bytes: 0.003994 ± 7.59e-05 | 5 | 4% |
| cpu_record | vkCmdClearColorImage | color | 649.3 ± 35.3 | bytes: 1.043e-07 ± 1.13e-06 | 5 | 15% |
| gpu | vkCmdBindDescriptorSets | alone | -1.404 ± 0.518 | sets: 5.91 ± 0.339 | 4 | 8% |
| cpu_record | vkCmdBindDescriptorSets | alone | 21.73 ± 1.11 | sets: 12.88 ± 0.515 | 4 | 2% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 4.513 ± 1.59 | vertices: 0.08854 ± 0.0146; pixels: 0.01234 ± 0.00279 | 8 | 59% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 44.45 ± 2.62 | vertices: 7.42e-07 ± 4.05e-06; pixels: 6.713e-06 ± 6.79e-06 | 8 | 21% |
| gpu | vkCmdDraw | medium, blend off, depth on | 4.407 ± 1.94 | vertices: 0.09166 ± 0.0198; pixels: 0.03795 ± 0.0105 | 8 | 57% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 44.39 ± 0.611 | vertices: 3.236e-06 ± 9.47e-07; pixels: 1.856e-06 ± 1.54e-06 | 8 | 4% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 183.2 ± 8.92 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 382.1 ± 20.3 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 248.6 ± 15.6 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 36.09 | color attachments: 3.943 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 438 | color attachments: 372.1 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 19.98 ± 12.5 | bytes: 0.02645 ± 0.00881 | 6 | 75% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 356.3 ± 19.3 | bytes: 6.542e-06 ± 1.4e-06 | 6 | 22% |
| gpu | vkCmdDrawIndirect | 1px | 27.62 ± 3.89 | draws: 1.424 ± 0.314 | 4 | 14% |
| cpu_record | vkCmdDrawIndirect | 1px | 69.3 ± 0.893 | draws: 0.007216 ± 0.0272 | 4 | 2% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 4.215 ± 1.53 | vertices: 0.08824 ± 0.015; pixels: 0.0125 ± 0.00292 | 8 | 63% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 43.8 ± 0.646 | vertices: 2.667e-06 ± 9.86e-07; pixels: 1.697e-06 ± 1.62e-06 | 8 | 4% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 294.8 ± 7.94 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 4.413 ± 1.56 | vertices: 0.08138 ± 0.0155; pixels: 0.6524 ± 0.121 | 8 | 58% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 43.91 ± 0.844 | vertices: 2.875e-06 ± 1.34e-06; pixels: 1.15e-05 ± 2.23e-06 | 8 | 5% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | -190.3 ± 59.8 | color attachments: 1321 ± 37.3 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 900.6 ± 27.7 | color attachments: 382.9 ± 12.4 | 4 | 1% |
| gpu | vkCmdDispatch | heavy | 153.9 ± 12.6 | groups of 64: 26.41 ± 1.09 | 4 | 8% |
| cpu_record | vkCmdDispatch | heavy | 330.6 ± 4.69 | groups of 64: 0.001494 ± 0.000602 | 4 | 3% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 41.12 ± 0.7 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 962 ± 1.41 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 16.83 ± 10.5 | bytes: 0.005979 ± 0.00359 | 6 | 94% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 156.9 ± 35.4 | bytes: 1.252e-05 ± 6.2e-06 | 6 | 65% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 291.7 ± 0.559 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 4.37 ± 1.55 | vertices: 0.08513 ± 0.0163; pixels: 0.6378 ± 0.119 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 44.04 ± 0.661 | vertices: 2.953e-06 ± 1.05e-06; pixels: 1.016e-05 ± 1.73e-06 | 8 | 4% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | -190.7 | color attachments: 1330 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 684 | color attachments: 336.2 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 294.5 ± 0.55 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 1037 ± 7.62 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 101.3 ± 6.56 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 2063 ± 5.67 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 688.4 ± 2.54 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | -0.02 ± 6.06e-18 | buffer barriers: 0 ± 7.34e-19 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 258.4 ± 4.28 | buffer barriers: 46.95 ± 0.968 | 5 | 3% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 4.302 ± 1.09 | vertices: 0.08781 ± 0.0102; pixels: 0.01173 ± 0.0019 | 8 | 48% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 43.56 ± 0.594 | vertices: 3.72e-06 ± 9.2e-07; pixels: 1.718e-06 ± 1.49e-06 | 8 | 3% |
| gpu | pair copy+copy | one call, two regions | 25.27 ± 12.5 | bytes: 0.006071 ± 0.00212 | 4 | 63% |
| cpu_record | pair copy+copy | one call, two regions | 215.9 ± 70.9 | bytes: 8.376e-05 ± 5.35e-05 | 4 | 70% |
| gpu | vkCmdBindDescriptorSets | +draw | 3.904 ± 0.996 | sets: 5.863 ± 0.513 | 4 | 7% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 63.96 ± 4.49 | sets: 11.85 ± 1.84 | 4 | 4% |
| gpu | vkCmdBeginRendering+End | load/store | 39.84 ± 7.16 | color attachments: 3.258 ± 2.76 | 4 | 17% |
| cpu_record | vkCmdBeginRendering+End | load/store | 815.3 ± 12.9 | color attachments: 231.8 ± 5.5 | 4 | 1% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | -88.17 ± 54.7 | color attachments: 792.2 ± 33.7 | 4 | 5% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 769 ± 28.4 | color attachments: 258.2 ± 12.3 | 4 | 2% |
| gpu | vkCmdCopyBuffer | src device-local | 14.82 ± 5.85 | bytes: 0.006613 ± 0.00172 | 6 | 69% |
| cpu_record | vkCmdCopyBuffer | src device-local | 158.8 ± 37.1 | bytes: 5.32e-06 ± 3.48e-06 | 6 | 65% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 5.09 ± 0.284 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 73.47 ± 1.98 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 4.51 ± 1.96 | vertices: 0.0867 ± 0.0184; pixels: 0.03878 ± 0.0106 | 8 | 58% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 43.6 ± 0.664 | vertices: 2.406e-06 ± 1.02e-06; pixels: 3.683e-06 ± 1.69e-06 | 8 | 3% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 2414 ± 70.9 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 755.9 ± 18.5 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | -0.04 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 26.01 ± 4.71 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 288.6 ± 7.23 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 4.703 ± 0.985 | vertices: 0.08579 ± 0.00829; pixels: 0.0118 ± 0.00158 | 8 | 39% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 44.34 ± 0.468 | vertices: 2.33e-06 ± 7.12e-07; pixels: 1.721e-06 ± 1.17e-06 | 8 | 3% |
| gpu | vkCmdDraw | medium, blend on, depth off | 4.624 ± 1.75 | vertices: 0.08578 ± 0.0158; pixels: 0.03861 ± 0.00919 | 8 | 53% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 43.44 ± 0.604 | vertices: 2.899e-06 ± 9.48e-07; pixels: 5.564e-06 ± 1.55e-06 | 8 | 3% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 4.563 ± 1.62 | vertices: 0.08137 ± 0.0156; pixels: 0.6403 ± 0.119 | 8 | 58% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 44.12 ± 0.853 | vertices: 3.234e-06 ± 1.36e-06; pixels: 1.045e-05 ± 2.23e-06 | 8 | 5% |
| gpu | vkCmdBeginRenderPass+End | load/store | 37.08 | color attachments: 3.793 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 587.7 | color attachments: 226.5 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 5.19 ± 0.629 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 43.37 ± 2.44 | | 1 | |
| gpu | vkCmdPushConstants | alone | 0.3421 ± 0.184 | bytes: 0.1533 ± 0.0175 | 4 | 16% |
| cpu_record | vkCmdPushConstants | alone | 59.35 ± 2.62 | bytes: 0.1302 ± 0.0408 | 4 | 7% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 7.97 ± 0.541 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 66.06 ± 1.07 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 2.598e+04 ± 45.5 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 933 ± 19.6 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | -73.34 ± 31.6 | color attachments: 771.9 ± 19.4 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 816.6 ± 5.27 | color attachments: 242.6 ± 2.26 | 4 | 0% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 9.06 ± 0.177 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 64.83 ± 2.35 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | -92.02 | color attachments: 665.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 664.8 | color attachments: 334.4 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 5551 ± 1.25 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 1337 ± 2.77 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 289 ± 13.4 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 4.31 ± 0.00887 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 29.71 ± 1.06 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 1193 ± 63.7 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 393.9 ± 7.31 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 2458 ± 60 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 899.3 ± 57.3 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 5.732 ± 1.98 | vertices: 0.08143 ± 0.0154; pixels: 0.6496 ± 0.119 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 44.39 ± 0.854 | vertices: 2.688e-06 ± 1.35e-06; pixels: 9.66e-06 ± 2.23e-06 | 8 | 5% |
| gpu | pair copy+copy | two calls, disjoint | 24.67 ± 13.3 | bytes: 0.006045 ± 0.00231 | 4 | 70% |
| cpu_record | pair copy+copy | two calls, disjoint | 258.4 ± 79.3 | bytes: 8.292e-05 ± 5.29e-05 | 4 | 66% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 232.1 ± 4.35 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 1117 ± 30.3 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 85.8 ± 2.64 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 15.55 ± 0.559 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 4.927 ± 16.1 | draws: 5521 ± 8.31 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 82.07 ± 2.45 | draws: 0.2651 ± 0.0831 | 4 | 5% |
| gpu | vkCmdDispatch | trivial | 177.6 ± 8.18 | groups of 64: 1.039 ± 0.0444 | 4 | 6% |
| cpu_record | vkCmdDispatch | trivial | 316.7 ± 7.75 | groups of 64: 0.001477 ± 0.000994 | 4 | 5% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0.22 ± 0.115 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 26.6 ± 1.44 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1402 ± 0.355 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 673.1 ± 14.7 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 4.06 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 40.36 ± 0.709 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 6.836e+04 | dst pixels: 0.1265 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 994.6 | dst pixels: 2.569e-05 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 4.344 ± 1.61 | vertices: 0.08618 ± 0.0155; pixels: 0.03847 ± 0.00889 | 8 | 53% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 44.36 ± 0.53 | vertices: 2.613e-06 ± 8.15e-07; pixels: 2.686e-06 ± 1.34e-06 | 8 | 3% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 6.56 ± 0.0355 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 23.41 ± 0.904 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | -0.02 ± 1.34e-17 | image barriers: 3.469e-18 ± 5.08e-18 | 3 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 154 ± 7.76 | image barriers: 80.35 ± 3.9 | 3 | 2% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 1354 ± 39.9 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 896 ± 28.1 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 597.7 ± 0.00887 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 1508 ± 8.9 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 144.8 ± 2.75 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 424.3 ± 9.89 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 1046 ± 22.8 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 86.84 ± 5.04 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 1.727e+04 | dst pixels: 0.03338 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 943.1 | dst pixels: 2.656e-05 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 39.43 ± 5.92 | color attachments: 3.279 ± 2.28 | 4 | 14% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 794.9 ± 28.8 | color attachments: 229.1 ± 12.3 | 4 | 2% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 41.31 | color attachments: 693.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 635 | color attachments: 211.9 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 336.4 ± 3.08 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 239.7 ± 4.79 | | 1 | |
| gpu | vkCmdDispatch | medium | 168.1 ± 13.8 | groups of 64: 1.117 ± 0.0829 | 4 | 9% |
| cpu_record | vkCmdDispatch | medium | 321.3 ± 3.19 | groups of 64: 0.0007836 ± 0.000399 | 4 | 2% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 18.04 ± 5.76 | bytes: 0.02258 ± 0.00308 | 6 | 36% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 346.8 ± 4.32 | bytes: 1.614e-06 ± 1.98e-07 | 6 | 4% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 7.014e+04 ± 53.6 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1216 ± 6.5 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 3626 ± 9.27 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1232 ± 58.8 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 15.53 ± 0.957 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | -93.25 ± 29.9 | color attachments: 661.5 ± 18.6 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 854.8 ± 22.1 | color attachments: 386.2 ± 9.92 | 4 | 1% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 4.29 ± 0.133 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 29.48 ± 0.186 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 5.42 ± 0.47 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 47.13 ± 0.514 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 1358 ± 15 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 906.5 ± 26 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1031 ± 6.47 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 549.6 ± 10.4 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 25.16 ± 2.83 | draws: 2.949 ± 0.34 | 4 | 12% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 73.24 ± 0.951 | draws: -0.01825 ± 0.0284 | 4 | 2% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 1207 ± 240 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 542.5 ± 21.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 331.5 ± 12.8 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 34.31 | color attachments: 744 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 614.7 | color attachments: 214.4 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 3157 ± 136 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 819.9 ± 0.771 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 1442 ± 69.4 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 502.1 ± 4.09 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 331.6 ± 13.8 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 185.2 ± 5.78 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 417 ± 8.4 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 8.694e+04 ± 336 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 999.4 ± 23.1 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 8.38 ± 0.222 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 77.68 ± 1.44 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 29.46 ± 3.47 | draws: 5513 ± 1.79 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 86.18 ± 0.309 | draws: 0.2447 ± 0.0104 | 4 | 1% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 128.5 ± 3.71 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 368.2 ± 13 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 7.012e+04 ± 0.355 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1405 ± 16.3 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 2323 ± 45.9 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 452.7 ± 10.6 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 274.5 ± 6.18 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 372.2 ± 12.5 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 135.8 ± 18.4 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 368.8 ± 6.01 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 5.47 ± 0.213 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 20.46 ± 1.47 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 245.1 ± 1.96 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 4.67 ± 0.168 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 80.66 ± 3.24 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 2934 ± 39.1 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 312.8 ± 6.01 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 179.5 ± 0.0621 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 411.5 ± 1.67 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 2465 ± 1.14 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 901.8 ± 26.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 239.6 ± 7.06 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 298.3 ± 3.57 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 9.12 ± 0.434 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 76.66 ± 2.93 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 323.6 ± 19.7 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 5.375 ± 0.0172 | bytes: 0.133 ± 0.000356 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 102.1 ± 1.95 | bytes: 0.1259 ± 0.0247 | 3 | 1% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2909 ± 2.01 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 646.4 ± 14.6 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 4.81 ± 0.426 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 141.3 ± 3.8 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 5550 ± 0.532 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 1336 ± 12.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 44.55 ± 0.754 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 1264 ± 73.4 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 330.9 ± 10.2 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 36.73 ± 0.736 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.01 ± 0.00887 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 18.86 ± 7.36 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1168 ± 22.1 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 533.5 ± 4.64 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 179 ± 0.106 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 322.4 ± 9.05 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 4.69 ± 0.0621 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 38.45 ± 0.736 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 19.53 | pixels: 0.0005702 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 225.5 | pixels: 1.124e-05 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 6025 ± 0.532 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 1586 ± 18.2 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1322 ± 220 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 512.8 ± 3.08 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 7.57 ± 0.479 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 59.78 ± 1.65 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 2.878e+04 ± 6.87e+03 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 47.73 ± 0.106 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 8544 ± 3.88 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2802 ± 4 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 9.55 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 76.66 ± 0.576 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1024 ± 0.177 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1260 ± 26.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 299.6 ± 5.36 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 1487 ± 5.76 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 869.9 ± 4.47 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 71.65 ± 1.81 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 6.97 ± 0.638 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 85.9 ± 3.78 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 1974 ± 29.3 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 337.7 ± 0.133 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 8.94 ± 0.0975 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 67.91 ± 0.248 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 293.5 ± 3.03 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 143.1 ± 0.443 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 427.3 ± 14 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 6031 ± 8.79 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 1837 ± 68 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 7.42 ± 0.115 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 83.6 ± 2.25 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 6142 ± 0.762 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 1598 ± 32.5 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 5.19 ± 0.434 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 60.98 ± 2.07 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 333.3 ± 17.3 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 1.25 ± 0.124 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 38.27 ± 3.37 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 305.1 ± 4.32 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 3.503e+04 | dst pixels: 0.0634 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 946.4 | dst pixels: 4.897e-05 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 3.599e+04 ± 12.8 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 905.4 ± 12.1 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 1.75 ± 0.133 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 19.07 ± 0.443 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 9.62 ± 6.59 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 34.91 ± 2.34 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 2292 ± 2.01 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 903.6 ± 19.2 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 323.7 ± 8.3 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 3055 ± 20.9 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 760.8 ± 25.4 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 4.81 ± 0.426 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 43.56 ± 0.293 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | -0.02 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 582.5 ± 23.2 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 9.66 ± 3.59 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 64.98 ± 3.14 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 1024 ± 2.98 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 389.5 ± 12.9 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 298.4 ± 4.83 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 296.3 ± 6.11 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 3612 ± 10.3 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1330 ± 0.142 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 9.07 ± 0.674 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 77 ± 0.984 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 2040 ± 41.3 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 658.5 ± 9.18 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 2.12 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 24.42 ± 1.29 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 333.3 ± 12.2 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 9.16 ± 1.3 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 75.86 ± 0.275 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 298.9 ± 1.27 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 3.599e+04 ± 17.6 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 753.2 ± 6.27 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 3.598e+04 ± 0.922 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 892.9 ± 0.869 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 9.34 ± 0.434 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 33.05 ± 0.488 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | -0.02 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 429.9 ± 25.7 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 1199 ± 8.04 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 666.9 ± 25.5 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1187 ± 19.3 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 540 ± 2.33 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1581 ± 0.754 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1728 ± 30.4 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 6.3 ± 0.869 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 71.01 ± 2.39 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 45.08 ± 4.44 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 10.75 ± 1.21 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 181.5 ± 3.9 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 0.01 ± 0.0443 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 73.91 ± 3.09 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | -0.02 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 292.2 ± 0.585 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 1078 ± 82.9 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 116.5 ± 1.1 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 5550 ± 0.00887 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1372 ± 15.7 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 152 ± 2.36 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 415.7 ± 18 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 134.9 ± 3.57 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 365 ± 6.69 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 4.66 ± 0.0798 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 34.02 ± 0.674 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 2304 ± 35.4 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 426.9 ± 28.5 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 5.3 ± 0.0975 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 59.95 ± 0.505 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 1949 ± 4.69 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 362 ± 33 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 5551 ± 2.24 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 1312 ± 36.5 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 5.27 ± 0.0621 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 59.03 ± 0.328 | | 1 | |
| cpu | vkQueueSubmit | empty | 4207 ± 69.6 | command buffers: 166.2 ± 5.2 | 7 | 4% |
| cpu | vkQueueSubmit | fill64 | 4064 ± 48.9 | command buffers: 170.9 ± 3.74 | 7 | 3% |
| cpu | vkQueueSubmit2 | empty | 3372 ± 225 | command buffers: 82.86 ± 14.1 | 7 | 21% |
| cpu | vkQueueSubmit2 | fill64 | 2995 ± 21.9 | command buffers: 104.5 ± 1.55 | 7 | 2% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 3070 ± 179 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 126.5 ± 9.63 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 45.21 ± 1.31 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 12.88 ± 1.29 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 10.18 ± 0.904 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 75.28 ± 3.59 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 5757 ± 218 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 3.552e+04 ± 1.58e+03 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 3.569e+04 ± 115 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 3.567e+04 ± 1.34e+03 | | 1 | |
