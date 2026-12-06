| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | -322.8 ± 203 | bytes: 0.001993 ± 0.000632 | 5 | 50% |
| cpu_record | vkCmdClearColorImage | color | 593.7 ± 2.41 | bytes: 5.039e-07 ± 8e-08 | 5 | 1% |
| gpu | vkCmdBindDescriptorSets | alone | -1.655 ± 0.0824 | sets: 4.28 ± 0.0574 | 4 | 2% |
| cpu_record | vkCmdBindDescriptorSets | alone | 21.01 ± 0.847 | sets: 10.98 ± 0.387 | 4 | 2% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 3.091 ± 0.997 | vertices: 0.04984 ± 0.00765; pixels: 0.00775 ± 0.00159 | 8 | 49% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 40.94 ± 0.495 | vertices: 1.967e-06 ± 7.45e-07; pixels: 2.07e-06 ± 1.23e-06 | 8 | 2% |
| gpu | vkCmdDraw | medium, blend off, depth on | 2.846 ± 0.93 | vertices: 0.04914 ± 0.0079; pixels: 0.01829 ± 0.0036 | 8 | 52% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 41.24 ± 0.268 | vertices: 1.42e-06 ± 4.04e-07; pixels: 3.23e-06 ± 6.71e-07 | 8 | 1% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 129.6 ± 1.99 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 358.3 ± 0.86 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 226.5 ± 0.23 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 24.32 | color attachments: 2.29 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 550.4 | color attachments: 203 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 16.09 ± 10.7 | bytes: 0.02189 ± 0.00724 | 6 | 73% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 325.8 ± 1.5 | bytes: 5.036e-06 ± 1.02e-07 | 6 | 1% |
| gpu | vkCmdDrawIndirect | 1px | 24.05 ± 3.99 | draws: 1.223 ± 0.323 | 4 | 20% |
| cpu_record | vkCmdDrawIndirect | 1px | 65.79 ± 0.292 | draws: 0.01522 ± 0.00894 | 4 | 1% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 2.846 ± 0.714 | vertices: 0.04898 ± 0.00574; pixels: 0.007724 ± 0.00123 | 8 | 45% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 40.75 ± 0.4 | vertices: 5.673e-07 ± 5.93e-07; pixels: 1.243e-06 ± 9.97e-07 | 8 | 2% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 268.1 ± 3.79 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 2.86 ± 0.961 | vertices: 0.04584 ± 0.00837; pixels: 0.3304 ± 0.0584 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 40.27 ± 0.423 | vertices: 2.515e-06 ± 6.64e-07; pixels: 9.496e-06 ± 1.1e-06 | 8 | 2% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 47.52 ± 32.5 | color attachments: 959.5 ± 19.1 | 4 | 2% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 834.6 ± 17.3 | color attachments: 393.3 ± 7.8 | 4 | 1% |
| gpu | vkCmdDispatch | heavy | 113 ± 14.1 | groups of 64: 13.15 ± 0.881 | 4 | 12% |
| cpu_record | vkCmdDispatch | heavy | 316.8 ± 6.07 | groups of 64: 0.00123 ± 0.000773 | 4 | 3% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 27.16 ± 0.151 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 896.2 ± 13.7 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 15.94 ± 8.07 | bytes: 0.003194 ± 0.00139 | 6 | 96% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 142.8 ± 32.8 | bytes: 9.726e-06 ± 5.07e-06 | 6 | 66% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | -0.01 ± 0.00887 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 269.2 ± 1.35 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 2.86 ± 0.976 | vertices: 0.04725 ± 0.00875; pixels: 0.3296 ± 0.0593 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 40.51 ± 0.393 | vertices: 2.016e-06 ± 6.13e-07; pixels: 9.322e-06 ± 1.02e-06 | 8 | 2% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 30.54 | color attachments: 981.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 611.1 | color attachments: 364.1 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 279.1 ± 5.25 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 987.2 ± 58.8 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 94.11 ± 1.56 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1840 ± 3.57 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 633 ± 8.63 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | -0.01 ± 3.03e-18 | buffer barriers: 0 ± 3.67e-19 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 237.3 ± 4.77 | buffer barriers: 45.44 ± 1.09 | 5 | 3% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 2.848 ± 0.51 | vertices: 0.04906 ± 0.00409; pixels: 0.007648 ± 0.000872 | 8 | 28% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 40.47 ± 0.305 | vertices: 1.558e-06 ± 4.57e-07; pixels: 1.744e-06 ± 7.59e-07 | 8 | 2% |
| gpu | pair copy+copy | one call, two regions | 23.92 ± 12 | bytes: 0.003079 ± 0.00115 | 4 | 71% |
| cpu_record | pair copy+copy | one call, two regions | 199.4 ± 64.7 | bytes: 8.048e-05 ± 5.03e-05 | 4 | 70% |
| gpu | vkCmdBindDescriptorSets | +draw | 3.386 ± 0.353 | sets: 3.369 ± 0.174 | 4 | 4% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 60.15 ± 2.82 | sets: 10.06 ± 1.15 | 4 | 3% |
| gpu | vkCmdBeginRendering+End | load/store | 23.22 ± 0.416 | color attachments: 2.752 ± 0.165 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | load/store | 720.8 ± 3.3 | color attachments: 230.2 ± 1.43 | 4 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 22.67 ± 8.78 | color attachments: 765.9 ± 5.19 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 709.2 ± 5.93 | color attachments: 246.8 ± 2.59 | 4 | 1% |
| gpu | vkCmdCopyBuffer | src device-local | 13.46 ± 6.09 | bytes: 0.003441 ± 0.00116 | 6 | 79% |
| cpu_record | vkCmdCopyBuffer | src device-local | 144.8 ± 34.1 | bytes: 5.372e-06 ± 3.42e-06 | 6 | 66% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 3.5 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 68.3 ± 1.57 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 3.095 ± 0.951 | vertices: 0.04888 ± 0.00738; pixels: 0.01891 ± 0.0035 | 8 | 45% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 39.63 ± 0.497 | vertices: 2.526e-06 ± 7.67e-07; pixels: 4.668e-06 ± 1.26e-06 | 8 | 3% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 2291 ± 30.1 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 701.8 ± 0.0177 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 21.62 ± 0.754 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 269.9 ± 1.41 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 3.226 ± 0.619 | vertices: 0.0486 ± 0.00437; pixels: 0.007672 ± 0.000941 | 8 | 31% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 41.15 ± 0.424 | vertices: 9.915e-07 ± 6.3e-07; pixels: 1.165e-06 ± 1.05e-06 | 8 | 3% |
| gpu | vkCmdDraw | medium, blend on, depth off | 3.227 ± 0.83 | vertices: 0.04843 ± 0.00608; pixels: 0.01871 ± 0.00291 | 8 | 40% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 40.99 ± 0.367 | vertices: 1.986e-06 ± 5.54e-07; pixels: 2.095e-06 ± 9.15e-07 | 8 | 2% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 2.801 ± 0.951 | vertices: 0.04585 ± 0.00844; pixels: 0.3308 ± 0.0591 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 40.81 ± 0.606 | vertices: 2.419e-06 ± 9.44e-07; pixels: 8.754e-06 ± 1.56e-06 | 8 | 4% |
| gpu | vkCmdBeginRenderPass+End | load/store | 23.58 | color attachments: 2.637 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 561.3 | color attachments: 197.9 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 3.06 ± 0.106 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 40.99 ± 0.745 | | 1 | |
| gpu | vkCmdPushConstants | alone | 0.5135 ± 0.233 | bytes: 0.06659 ± 0.0142 | 4 | 26% |
| cpu_record | vkCmdPushConstants | alone | 56.23 ± 2.52 | bytes: 0.1002 ± 0.0384 | 4 | 6% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 5 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 61.87 ± 3.5 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 4590 ± 18.7 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 839.5 ± 8.77 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | 23.8 ± 10.9 | color attachments: 766 ± 6.41 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 712.8 ± 8.22 | color attachments: 248.3 ± 3.59 | 4 | 1% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 8.12 ± 0.222 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 60.72 ± 3.78 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | 1.47 | color attachments: 453.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 623.2 | color attachments: 352.1 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 3676 ± 0 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 1242 ± 2.58 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 270.7 ± 2 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 0.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 30.02 ± 0.0532 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 1040 ± 1.75 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 358.3 ± 6.22 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 2293 ± 11.9 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 826.8 ± 1.58 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 3.24 ± 1.09 | vertices: 0.04581 ± 0.00845; pixels: 0.3305 ± 0.0591 | 8 | 59% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 40.73 ± 0.601 | vertices: 1.625e-06 ± 9.25e-07; pixels: 8.833e-06 ± 1.54e-06 | 8 | 3% |
| gpu | pair copy+copy | two calls, disjoint | 23.88 ± 12.1 | bytes: 0.003078 ± 0.00117 | 4 | 72% |
| cpu_record | pair copy+copy | two calls, disjoint | 231.8 ± 72 | bytes: 7.943e-05 ± 5.01e-05 | 4 | 67% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 223.3 ± 0.195 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 947.4 ± 0.532 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 78.09 ± 1.29 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 14.59 ± 0.0266 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 4.264 ± 0.0282 | draws: 3676 ± 0.0145 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 74.74 ± 2.7 | draws: 0.1556 ± 0.0877 | 4 | 6% |
| gpu | vkCmdDispatch | trivial | 144.4 ± 25.7 | groups of 64: 0.6964 ± 0.119 | 4 | 20% |
| cpu_record | vkCmdDispatch | trivial | 308.2 ± 3.69 | groups of 64: 0.00118 ± 0.000469 | 4 | 2% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 24.41 ± 0.301 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1287 ± 0.133 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 629.4 ± 5.91 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 0.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 37.78 ± 0.195 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 7375 | dst pixels: 0.02085 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 889.7 | dst pixels: 6.905e-06 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 2.849 ± 0.654 | vertices: 0.04839 ± 0.00539; pixels: 0.01793 ± 0.00247 | 8 | 32% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 40.56 ± 0.121 | vertices: 2.158e-06 ± 1.84e-07; pixels: 2.95e-06 ± 3.03e-07 | 8 | 1% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 6.25 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 21.54 ± 0.186 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | -0.01 ± 6.72e-18 | image barriers: 1.735e-18 ± 2.54e-18 | 3 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 148.6 ± 0.806 | image barriers: 75.25 ± 0.404 | 3 | 0% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 1376 ± 19.5 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 806.7 ± 2.03 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 455.1 ± 1.11 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 1449 ± 8.33 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 97.62 ± 0.222 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 395.5 ± 3.38 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 948.3 ± 2.42 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 76.92 ± 2.46 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 2948 | dst pixels: 0.006297 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 876.8 | dst pixels: 1.368e-05 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 24.61 ± 0.881 | color attachments: 2.16 ± 0.342 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 712.8 ± 6.35 | color attachments: 230.4 ± 2.75 | 4 | 0% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 20.26 | color attachments: 771.4 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 564 | color attachments: 206.3 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 307.1 ± 6.76 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 225.2 ± 0.142 | | 1 | |
| gpu | vkCmdDispatch | medium | 146 ± 28.1 | groups of 64: 0.7085 ± 0.13 | 4 | 26% |
| cpu_record | vkCmdDispatch | medium | 310.4 ± 2.48 | groups of 64: 0.001007 ± 0.000313 | 4 | 2% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 17.52 ± 3.83 | bytes: 0.01927 ± 0.00197 | 6 | 29% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 326.5 ± 2.36 | bytes: 1.299e-06 ± 1.05e-07 | 6 | 2% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 2.241e+04 ± 3.19 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1157 ± 3.02 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 3369 ± 4.93 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1131 ± 21.9 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 17.7 ± 5.52 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | 2.648 ± 1.12 | color attachments: 454 ± 0.668 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 841 ± 11 | color attachments: 374.8 ± 4.93 | 4 | 1% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 0.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 29.92 ± 5.2 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 3.25 ± 0 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 41.94 ± 4.16 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 1376 ± 45.2 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 818.2 ± 7.79 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1026 ± 71 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 500 ± 0.301 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 23.09 ± 3.17 | draws: 2.356 ± 0.357 | 4 | 11% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 66.92 ± 0.248 | draws: 0.002051 ± 0.00752 | 4 | 1% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 944.4 ± 0.949 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 488.9 ± 1.21 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 312.1 ± 4.28 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 21.31 | color attachments: 770.5 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 572.7 | color attachments: 203.5 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 2780 ± 4.95 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 759.8 ± 37.5 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 1294 ± 12.7 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 474.9 ± 2.23 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 311.4 ± 4.77 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 129 ± 0.887 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 395.7 ± 0.0355 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 1.563e+04 ± 13.8 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 895.8 ± 1.96 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 7.5 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 72.92 ± 1.36 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 9.331 ± 2.97 | draws: 3677 ± 1.53 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 76.64 ± 2.32 | draws: 0.1397 ± 0.0749 | 4 | 5% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 95.75 ± 0.443 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 345.5 ± 0.824 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.241e+04 ± 10.1 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1311 ± 12.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 1906 ± 50.4 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 417.3 ± 0.257 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 257.6 ± 0.665 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 356.8 ± 9.48 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 96.38 ± 3.77 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 348.2 ± 2.77 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 0.62 ± 0.222 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 19.27 ± 0.789 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 225.8 ± 0.248 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 3 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 75.38 ± 0.904 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 1424 ± 9.53 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 280.9 ± 3.41 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 128.5 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 391.3 ± 2.08 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 2300 ± 39.1 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 837.6 ± 4.88 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 222.7 ± 0.319 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 282.2 ± 4.65 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 5.75 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 70.53 ± 0.647 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 309.8 ± 5.2 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 3.605 ± 0.0977 | bytes: 0.08216 ± 0.00197 | 3 | 1% |
| cpu_record | vkCmdPushConstants | +draw | 95.56 ± 2.88 | bytes: 0.1284 ± 0.0365 | 3 | 2% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1419 ± 11.1 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 613.4 ± 2.06 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 3 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 136.1 ± 0.771 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 3676 ± 0 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 1248 ± 5.45 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 30.46 ± 1.59 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 1175 ± 4.66 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 306.4 ± 4.47 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 34.94 ± 0.381 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 14.98 ± 0.142 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1040 ± 1.55 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 488 ± 6.24 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 128.5 ± 0 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 307.5 ± 5.04 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 4.25 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 35.46 ± 1.76 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 13.77 | pixels: 0.0004222 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 228.4 | pixels: 1.35e-06 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 4126 ± 0 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 1516 ± 7.51 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1101 ± 0 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 473.8 ± 1.65 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 4.75 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 56.1 ± 0.461 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 1.191e+04 ± 164 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 44.26 ± 0.727 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 6503 ± 0.222 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2636 ± 25.5 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 4.12 ± 0.222 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 69.67 ± 1.46 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 427.1 ± 2.99 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1159 ± 5.41 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 282.7 ± 5.58 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 1428 ± 0 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 817.3 ± 8.54 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 65.34 ± 0.523 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 4.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 78.52 ± 0.417 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 1677 ± 79.7 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 317.3 ± 7.9 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 6.88 ± 0.222 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 65.4 ± 0.851 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 280.1 ± 5.43 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 99.38 ± 1.11 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 392.6 ± 1.17 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 4298 ± 0.222 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 1758 ± 15 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 4.88 ± 0.222 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 78.72 ± 0.124 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 4127 ± 0 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 1532 ± 9.05 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 4 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 56.99 ± 0.736 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 310.1 ± 6.14 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 0.75 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 38.53 ± 2.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 282.4 ± 6.51 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 4566 | dst pixels: 0.01061 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 873.5 | dst pixels: 1.888e-05 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.178e+04 ± 37.6 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 849.5 ± 2.6 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 1 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 16.76 ± 0.115 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 5.69 ± 2.11 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 33.64 ± 0.284 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 2129 ± 6.76 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 824 ± 3.41 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 306.6 ± 4.45 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 2692 ± 13.5 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 701.3 ± 15.6 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 3 ± 0 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 41.34 ± 0.275 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | -0.01 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 561.5 ± 4.52 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 4.44 ± 0.106 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 59.63 ± 1.18 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 947 ± 1.91 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 362 ± 0.514 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 282.4 ± 4.34 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 279.2 ± 5.11 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 3382 ± 8.34 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1273 ± 6.79 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 5.75 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 71.95 ± 0.443 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1869 ± 26.8 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 611.6 ± 8.13 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 1.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 24.2 ± 0.31 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 308.2 ± 4.92 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 5.5 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 69.09 ± 2.07 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 282.1 ± 7.71 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 1.178e+04 ± 7.08 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 708 ± 8.33 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.177e+04 ± 5.98 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 841.4 ± 6.76 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 1.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 30.37 ± 0.931 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | -0.01 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 408.8 ± 11.9 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 1101 ± 0.0355 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 626.3 ± 10 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1041 ± 1.35 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 502 ± 4.1 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 944.9 ± 1.85 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1691 ± 6.27 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 3.75 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 64.44 ± 1 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 43.66 ± 0.31 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 7.5 ± 1.33 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 178.9 ± 2.75 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 65.91 ± 0.381 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 270.4 ± 1.98 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 967.3 ± 34.7 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 101.1 ± 0.975 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 3676 ± 0 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1254 ± 0.0355 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 104.8 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 393 ± 6.83 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 101.8 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 344.3 ± 2.69 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 4.25 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 31.99 ± 1.08 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 1921 ± 75.2 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 390.7 ± 5.14 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 3.25 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 56.44 ± 2.7 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 1627 ± 8.07 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 340.3 ± 1.74 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 3676 ± 0 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 1250 ± 5.27 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 3.5 ± 0.887 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 56.83 ± 0.372 | | 1 | |
| cpu | vkQueueSubmit | empty | 3062 ± 92 | command buffers: 83.86 ± 6 | 7 | 8% |
| cpu | vkQueueSubmit | fill64 | 2549 ± 15.7 | command buffers: 95.14 ± 1.14 | 7 | 1% |
| cpu | vkQueueSubmit2 | empty | 2423 ± 6.6 | command buffers: 93.48 ± 0.486 | 7 | 1% |
| cpu | vkQueueSubmit2 | fill64 | 2495 ± 26.1 | command buffers: 94.32 ± 1.9 | 7 | 2% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 2543 ± 253 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 116 ± 1.07 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 42.77 ± 0.479 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 12.62 ± 0.0177 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 11.06 ± 0 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 82.22 ± 8.94 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 3562 ± 52.6 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 3.156e+04 ± 6.84e+03 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 3.138e+04 ± 7.16e+03 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 3.187e+04 ± 7.05e+03 | | 1 | |
