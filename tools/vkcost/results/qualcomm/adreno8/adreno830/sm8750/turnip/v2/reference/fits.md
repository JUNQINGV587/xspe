| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | 847.9 ± 30.6 | bytes: 0.003044 ± 2.85e-05 | 5 | 2% |
| cpu_record | vkCmdClearColorImage | color | 1596 ± 58.7 | bytes: 1.066e-06 ± 1.97e-06 | 5 | 9% |
| gpu | vkCmdBindDescriptorSets | alone | 0 ± 0 | sets: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 67.79 ± 1.41 | sets: 10.61 ± 0.57 | 4 | 1% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 143 ± 23.2 | vertices: 0.1089 ± 0.00945; pixels: 0.01743 ± 0.00196 | 8 | 22% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 325.4 ± 13.2 | vertices: 1.886e-05 ± 2e-05; pixels: 4.207e-06 ± 3.3e-05 | 8 | 12% |
| gpu | vkCmdDraw | medium, blend off, depth on | 151 ± 42.4 | vertices: 0.1157 ± 0.0177; pixels: 0.04915 ± 0.00848 | 8 | 34% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 338.8 ± 7.26 | vertices: 2.705e-05 ± 1.11e-05; pixels: 1.734e-05 ± 1.8e-05 | 8 | 5% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 206 ± 267 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 721.1 ± 204 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 112.9 ± 86.3 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 1291 | color attachments: 321.5 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 3890 | color attachments: -80.83 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 109.3 ± 47.3 | bytes: 0.008152 ± 0.00307 | 6 | 71% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 1016 ± 172 | bytes: 1.082e-05 ± 9.36e-06 | 6 | 42% |
| gpu | vkCmdDrawIndirect | 1px | -4.351 ± 81.1 | draws: 161.3 ± 45.8 | 4 | 59% |
| cpu_record | vkCmdDrawIndirect | 1px | 381.4 ± 46.2 | draws: -0.2529 ± 1.35 | 4 | 23% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 143 ± 23.2 | vertices: 0.1088 ± 0.00945; pixels: 0.01742 ± 0.00196 | 8 | 22% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 344.6 ± 5.5 | vertices: 9.781e-06 ± 8.03e-06; pixels: -2.76e-05 ± 1.34e-05 | 8 | 4% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 212 ± 68 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 572.1 ± 231 | vertices: 0.123 ± 0.0397; pixels: 2.319 ± 0.629 | 8 | 83% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 352.3 ± 54.2 | vertices: 4.696e-05 ± 9.67e-05; pixels: 0.0005255 ± 0.000182 | 8 | 49% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 178.3 ± 255 | color attachments: 1.332e+04 ± 152 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 3172 ± 1.71e+03 | color attachments: 1202 ± 766 | 4 | 28% |
| gpu | vkCmdDispatch | heavy | 1707 ± 124 | groups of 64: 115.9 ± 4.92 | 4 | 8% |
| cpu_record | vkCmdDispatch | heavy | 888.4 ± 43.9 | groups of 64: 0.004496 ± 0.00569 | 4 | 10% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 3848 ± 1.04e+03 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 5303 ± 213 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 122.8 ± 22.9 | bytes: 0.01927 ± 0.00267 | 6 | 34% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 723.9 ± 66.5 | bytes: 0.0007932 ± 0.000105 | 6 | 31% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 178.3 ± 102 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 225.2 ± 107 | vertices: 0.1275 ± 0.043; pixels: 2.317 ± 0.683 | 8 | 83% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 317.2 ± 51.1 | vertices: 6.741e-05 ± 9.72e-05; pixels: 0.0005469 ± 0.000183 | 8 | 55% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | -2742 | color attachments: 1.487e+04 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 2654 | color attachments: 1001 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 217.7 ± 88.8 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 140.3 ± 74.4 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 300.7 ± 56.4 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 677.9 ± 126 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 616.2 ± 137 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0 ± 0 | buffer barriers: 0 ± 0 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 188.8 ± 11.1 | buffer barriers: 39.97 ± 2.65 | 5 | 6% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 143.1 ± 23.2 | vertices: 0.1088 ± 0.00946; pixels: 0.01742 ± 0.00196 | 8 | 22% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 314.1 ± 10.1 | vertices: 2.143e-05 ± 1.56e-05; pixels: 4.536e-06 ± 2.55e-05 | 8 | 10% |
| gpu | pair copy+copy | one call, two regions | 268.4 ± 54.4 | bytes: 0.01736 ± 0.00299 | 4 | 27% |
| cpu_record | pair copy+copy | one call, two regions | 1271 ± 57.9 | bytes: 0.0008087 ± 6.74e-05 | 4 | 8% |
| gpu | vkCmdBindDescriptorSets | +draw | 154.6 ± 39.7 | sets: 4.324 ± 14.8 | 4 | 27% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 689.2 ± 86.3 | sets: 13.63 ± 31.8 | 4 | 12% |
| gpu | vkCmdBeginRendering+End | load/store | 1080 ± 767 | color attachments: 428.1 ± 345 | 4 | 29% |
| cpu_record | vkCmdBeginRendering+End | load/store | 4150 ± 810 | color attachments: 1304 ± 350 | 4 | 10% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 2274 ± 1.36e+03 | color attachments: -173.8 ± 458 | 4 | 49% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 5041 ± 632 | color attachments: 311.3 ± 242 | 4 | 10% |
| gpu | vkCmdCopyBuffer | src device-local | 96.36 ± 28.4 | bytes: 0.01529 ± 0.00325 | 6 | 46% |
| cpu_record | vkCmdCopyBuffer | src device-local | 611.8 ± 24.3 | bytes: 0.0008178 ± 4.58e-05 | 6 | 11% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 212.8 ± 203 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 1032 ± 293 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 249.9 ± 79.6 | vertices: 0.1333 ± 0.0261; pixels: 0.04784 ± 0.0111 | 8 | 59% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 379.9 ± 28 | vertices: -3.053e-06 ± 3.86e-05; pixels: -4.345e-05 ± 6.49e-05 | 8 | 22% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 5616 ± 45.2 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 963.5 ± 3.87 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 29.41 ± 8.22 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 282 ± 41 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 168.9 ± 19.6 | vertices: 0.1161 ± 0.00758; pixels: 0.01717 ± 0.00151 | 8 | 23% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 343.9 ± 13.7 | vertices: 8.411e-06 ± 1.95e-05; pixels: -4.45e-05 ± 3.24e-05 | 8 | 14% |
| gpu | vkCmdDraw | medium, blend on, depth off | 142 ± 38.4 | vertices: 0.1164 ± 0.0171; pixels: 0.04911 ± 0.00822 | 8 | 33% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 325.6 ± 5.48 | vertices: 2.401e-05 ± 8.38e-06; pixels: 2.125e-05 ± 1.37e-05 | 8 | 4% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 225.9 ± 107 | vertices: 0.1275 ± 0.043; pixels: 2.32 ± 0.684 | 8 | 83% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 316.6 ± 51.1 | vertices: 6.351e-05 ± 9.66e-05; pixels: 0.0005608 ± 0.000184 | 8 | 55% |
| gpu | vkCmdBeginRenderPass+End | load/store | 1462 | color attachments: -68.79 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 3177 | color attachments: 725.2 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 189.7 ± 193 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 332.6 ± 77.8 | | 1 | |
| gpu | vkCmdPushConstants | alone | 0 ± 0 | bytes: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 51.33 ± 0.405 | bytes: 0.07433 ± 0.00612 | 4 | 1% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 154.8 ± 2.39 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 577 ± 230 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 8356 ± 34.4 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 2182 ± 7.19 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | 2530 ± 1.54e+03 | color attachments: -170.9 ± 525 | 4 | 48% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 3737 ± 704 | color attachments: 1342 ± 308 | 4 | 11% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 154.6 ± 19.5 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 617.5 ± 125 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | -2944 | color attachments: 1.504e+04 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 2658 | color attachments: 1035 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 1.143e+04 ± 97.6 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 5584 ± 690 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 272.6 ± 81.4 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 12.86 ± 9.76 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 801.9 ± 907 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 965.3 ± 172 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 5624 ± 115 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 1119 ± 5.37 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 399.3 ± 179 | vertices: 0.1251 ± 0.0424; pixels: 2.317 ± 0.671 | 8 | 83% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 371 ± 64.2 | vertices: 2.365e-05 ± 0.00011; pixels: 0.0005048 ± 0.000209 | 8 | 55% |
| gpu | pair copy+copy | two calls, disjoint | 216.8 ± 60.1 | bytes: 0.01616 ± 0.00362 | 4 | 32% |
| cpu_record | pair copy+copy | two calls, disjoint | 1355 ± 48 | bytes: 0.0007692 ± 5.18e-05 | 4 | 6% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 228.2 ± 84.2 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 137.4 ± 107 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 527.9 ± 185 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 29.67 ± 2.68 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 3.665 ± 0.587 | draws: 8141 ± 0.303 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 342.8 ± 3.25 | draws: 0.8998 ± 0.109 | 4 | 2% |
| gpu | vkCmdDispatch | trivial | 293.2 ± 71.3 | groups of 64: 7.798 ± 1.33 | 4 | 35% |
| cpu_record | vkCmdDispatch | trivial | 921.8 ± 65.7 | groups of 64: -0.004713 ± 0.00755 | 4 | 13% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 62.89 ± 16 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 2502 ± 1.49e+03 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 2244 ± 290 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 28.08 ± 9.6 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 2.286e+04 | dst pixels: 0.03771 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 2130 | dst pixels: 8.333e-05 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 254.9 ± 59.3 | vertices: 0.122 ± 0.0167; pixels: 0.04799 ± 0.00746 | 8 | 34% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 355.1 ± 15.8 | vertices: 7.712e-06 ± 2.27e-05; pixels: -1.846e-05 ± 3.77e-05 | 8 | 9% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 137.9 ± 37.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0 ± 0 | image barriers: 0 ± 0 | 3 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 186 ± 151 | image barriers: 20.55 ± 64.1 | 3 | 31% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 2621 ± 599 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 1210 ± 198 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 1.361e+04 ± 134 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 5055 ± 937 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 946.8 ± 264 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 2479 ± 152 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 309.5 ± 109 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 391.1 ± 64.9 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 5806 | dst pixels: 0.009667 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 2179 | dst pixels: -2.047e-06 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 3406 ± 878 | color attachments: -313.2 ± 291 | 4 | 28% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 4426 ± 87.1 | color attachments: 551.1 ± 34.6 | 4 | 2% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 1776 | color attachments: -46.9 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 3215 | color attachments: 826.9 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 259.3 ± 85.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 235.5 ± 69.4 | | 1 | |
| gpu | vkCmdDispatch | medium | 261.8 ± 79 | groups of 64: 7.884 ± 1.64 | 4 | 43% |
| cpu_record | vkCmdDispatch | medium | 880.1 ± 63.1 | groups of 64: -0.001733 ± 0.00751 | 4 | 14% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 95.49 ± 33.1 | bytes: 0.008112 ± 0.00253 | 6 | 58% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 1054 ± 146 | bytes: 1.016e-05 ± 7.78e-06 | 6 | 33% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.965e+05 ± 9.07e+03 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 8231 ± 75 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 9349 ± 66.3 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1821 ± 77.3 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 28.76 ± 7.94 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | 595.9 ± 118 | color attachments: 1.312e+04 ± 69.4 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 3314 ± 1.35e+03 | color attachments: 1412 ± 601 | 4 | 20% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 30.56 ± 5.52 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 604.5 ± 193 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 513.2 ± 139 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 1289 ± 267 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 909.7 ± 50.9 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1270 ± 704 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1279 ± 300 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | -3.333 ± 8.3 | draws: 152.4 ± 4.34 | 4 | 5% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 446.6 ± 7.48 | draws: 0.2638 ± 0.231 | 4 | 3% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 2234 ± 753 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 1220 ± 101 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 280 ± 61.7 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 963.8 | color attachments: 2.843 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 2669 | color attachments: 118.6 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 4178 ± 1.71e+03 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 1562 ± 194 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 2450 ± 1.09e+03 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 2059 ± 162 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 218.4 ± 104 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 275.8 ± 343 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 897.7 ± 121 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 2.979e+04 ± 103 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 2208 ± 202 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 265.7 ± 203 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 1144 ± 227 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 2.7 ± 0.437 | draws: 8141 ± 0.225 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 411.1 ± 3.25 | draws: 1.449 ± 0.112 | 4 | 1% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 616.1 ± 86.3 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.886e+05 ± 1e+04 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 8347 ± 140 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 182 ± 85.7 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 2473 ± 674 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 969.1 ± 180 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 622.2 ± 64.6 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 34.15 ± 9.43 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 178.3 ± 96 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 376.9 ± 349 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 1731 ± 621 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 7102 ± 149 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 975.8 ± 238 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 1040 ± 329 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 1148 ± 226 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 5667 ± 122 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 1238 ± 5.25 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 242.1 ± 77.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 335.4 ± 92.6 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 155.1 ± 40.1 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 623.4 ± 172 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 151.6 ± 98.1 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 546.7 ± 235 | bytes: -2.825 ± 2.02 | 3 | 47% |
| cpu_record | vkCmdPushConstants | +draw | 836.6 ± 266 | bytes: -0.8527 ± 2.93 | 3 | 30% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 7256 ± 206 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 2094 ± 13.3 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 66.49 ± 20.6 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 1.123e+04 ± 119 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 5470 ± 163 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 2637 ± 1.02e+03 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 5747 ± 636 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 217.2 ± 93 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 617.9 ± 102 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 30.57 ± 8.44 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1144 ± 934 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1170 ± 89.1 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 279.1 ± 266 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 868 ± 109 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 75.48 ± 19.2 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 1829 | pixels: 0.01098 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 704.7 | pixels: -5.907e-06 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 2.284e+04 ± 211 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 6223 ± 239 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1101 ± 830 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 1975 ± 648 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 154.8 ± 15 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 545.7 ± 111 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 1.952e+04 ± 1.98 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 406.7 ± 5.67 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2.535e+04 ± 172 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 7100 ± 837 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 154.8 ± 203 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 937.6 ± 290 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 5529 ± 1.34e+03 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 5023 ± 138 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 302.6 ± 64.4 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 3885 ± 1.73e+03 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 1292 ± 170 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 102.2 ± 109 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 42.34 ± 9.42 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 229.8 ± 203 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 1010 ± 286 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 234.3 ± 52.3 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 167.4 ± 203 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 970.3 ± 382 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 288.1 ± 80.2 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 1483 ± 375 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 3288 ± 590 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 2.472e+04 ± 475 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 8907 ± 712 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 155.1 ± 193 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 654.2 ± 280 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 2.324e+04 ± 142 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 5784 ± 332 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 154.8 ± 27.7 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 813.5 ± 107 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 232.5 ± 116 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 139.8 ± 66.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 296.3 ± 0.142 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 8396 | dst pixels: 0.02673 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 1887 | dst pixels: 0.0001778 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 9.904e+04 ± 1.74e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 4468 ± 5.84 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 43.14 ± 4.75 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 34.41 ± 16.4 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 1.116e+04 ± 216 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 868.9 ± 160 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 181.8 ± 106 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 894.9 ± 945 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 1300 ± 203 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 189.7 ± 196 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 331.1 ± 61.9 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 329.9 ± 94.4 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 230 ± 196 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 852.2 ± 289 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 1230 ± 686 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 1175 ± 333 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 313.7 ± 68.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 150.6 ± 79.8 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1.127e+04 ± 280 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1630 ± 217 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 604.3 ± 193 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 1016 ± 151 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1196 ± 963 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1321 ± 152 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 46.73 ± 12.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 349.6 ± 38.2 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 154.9 ± 194 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 571.7 ± 245 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 231.5 ± 79.2 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 9.852e+04 ± 423 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 4189 ± 14.6 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 9.954e+04 ± 1.52e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 4337 ± 26.8 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 25.41 ± 8.68 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 257 ± 55.2 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 4514 ± 1.06e+03 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 2338 ± 227 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1539 ± 883 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1272 ± 53.6 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1.528e+04 ± 63.8 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 5508 ± 925 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 604.1 ± 197 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 1108 ± 231 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 86.24 ± 23.8 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 604.4 ± 193 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 1748 ± 440 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 102.2 ± 109 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 42.8 ± 10.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 333.7 ± 41.4 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 1289 ± 417 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 768.4 ± 91.8 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1.147e+04 ± 150 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 6161 ± 335 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 1106 ± 531 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 2842 ± 181 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 614.2 ± 63.3 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 95.83 ± 48.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 240.7 ± 99.4 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 212 ± 203 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 908 ± 310 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 178.8 ± 86.9 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 1.129e+04 ± 106 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 5939 ± 452 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 154.9 ± 203 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 730.7 ± 290 | | 1 | |
| cpu | vkQueueSubmit | empty | 1.734e+04 ± 1.82e+03 | command buffers: 850 ± 145 | 7 | 26% |
| cpu | vkQueueSubmit | fill64 | 2.339e+04 ± 1.47e+03 | command buffers: 846.5 ± 104 | 7 | 17% |
| cpu | vkQueueSubmit2 | empty | 1.614e+04 ± 2.27e+03 | command buffers: 959.9 ± 198 | 7 | 28% |
| cpu | vkQueueSubmit2 | fill64 | 1.862e+04 ± 2.69e+03 | command buffers: 940.6 ± 215 | 7 | 34% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1.131e+04 ± 8.71e+03 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 1007 ± 340 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 16.93 ± 0.899 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 8.85 ± 0.482 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 50.88 ± 2.73 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 522.2 ± 69.4 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 83.85 ± 2.93 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 2.952e+05 ± 3.6e+04 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 2.781e+05 ± 4.73e+04 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 2.876e+05 ± 7.21e+04 | | 1 | |
