| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdClearColorImage | color | 106.7 ± 106 | bytes: 0.0008247 ± 0.000138 | 5 | 33% |
| cpu_record | vkCmdClearColorImage | color | 1728 ± 3.96 | bytes: 4.307e-07 ± 1.28e-07 | 5 | 1% |
| gpu | vkCmdBindDescriptorSets | alone | -0.01 ± 9.01e-18 | sets: 0 ± 3.29e-18 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 10.31 ± 0.0617 | sets: 5.447 ± 0.0282 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 3.502 ± 1.1 | vertices: 0.04306 ± 0.00668; pixels: 0.01208 ± 0.00234 | 8 | 47% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 17.5 ± 0.348 | vertices: 1.275e-07 ± 5.12e-07; pixels: 1.493e-06 ± 8.63e-07 | 8 | 4% |
| gpu | vkCmdDraw | medium, blend off, depth on | 3.518 ± 1.52 | vertices: 0.04199 ± 0.00912; pixels: 0.01418 ± 0.00394 | 8 | 72% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 17.96 ± 0.544 | vertices: 7.756e-07 ± 8.07e-07; pixels: 6.228e-07 ± 1.33e-06 | 8 | 7% |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 8.8 ± 3.49 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 69.77 ± 1.63 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0.14 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 107.6 ± 0.628 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 3.483 | color attachments: 22.53 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 204.1 | color attachments: 102.8 | 2 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 189.5 ± 74.4 | bytes: 0.002343 ± 0.00145 | 6 | 97% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 1768 ± 1.94 | bytes: 5.841e-06 ± 8.34e-08 | 6 | 0% |
| gpu | vkCmdDrawIndirect | 1px | 25.76 ± 13.8 | draws: 11.37 ± 3.34 | 4 | 54% |
| cpu_record | vkCmdDrawIndirect | 1px | 21.99 ± 0.532 | draws: 0.01281 ± 0.0164 | 4 | 4% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 3.375 ± 1.49 | vertices: 0.04281 ± 0.00934; pixels: 0.007656 ± 0.00222 | 8 | 75% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 18.03 ± 0.445 | vertices: 4.43e-07 ± 6.55e-07; pixels: 6.423e-07 ± 1.09e-06 | 8 | 5% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.15 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 120.3 ± 0.684 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth on | 6.827 ± 2.53 | vertices: 0.04114 ± 0.0088; pixels: 0.2148 ± 0.0443 | 8 | 65% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 17.74 ± 1.33 | vertices: 1.712e-06 ± 2.1e-06; pixels: 6.096e-06 ± 3.44e-06 | 8 | 21% |
| gpu | vkCmdBeginRendering+End | clear/dontcare | -1908 ± 355 | color attachments: 5703 ± 242 | 4 | 6% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 25.69 ± 98.3 | color attachments: 1112 ± 58.5 | 4 | 6% |
| gpu | vkCmdDispatch | heavy | 10.35 ± 2.99 | groups of 64: 10.77 ± 0.858 | 4 | 17% |
| cpu_record | vkCmdDispatch | heavy | 38.03 ± 0.405 | groups of 64: -1.999e-05 ± 4.91e-05 | 4 | 2% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 46.73 ± 1.02 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 171.9 ± 3.31 | | 1 | |
| gpu | vkCmdCopyBuffer | src host-visible | 78.1 ± 34.2 | bytes: 0.0008159 ± 0.000746 | 6 | 98% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 417.9 ± 1.98 | bytes: 2.835e-07 ± 7.46e-08 | 6 | 2% |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 0.06 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 115.5 ± 0.288 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth off | 3.486 ± 1.24 | vertices: 0.03977 ± 0.00779; pixels: 0.2135 ± 0.041 | 8 | 66% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 17.44 ± 1.37 | vertices: 1.522e-06 ± 2.15e-06; pixels: 5.726e-06 ± 3.53e-06 | 8 | 23% |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | -15.22 | color attachments: 5051 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 156.8 | color attachments: 1134 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.16 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 74.2 ± 1.71 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 167.5 ± 11 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 25.91 ± 0.567 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1189 ± 196 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 168.9 ± 0.662 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.09748 ± 0.02 | buffer barriers: 0.002417 ± 0.00269 | 5 | 37% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 52.95 ± 2.37 | buffer barriers: 18.69 ± 0.662 | 5 | 5% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 3.826 ± 1.69 | vertices: 0.04197 ± 0.00911; pixels: 0.004986 ± 0.00149 | 8 | 72% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 18.21 ± 0.536 | vertices: 1.969e-08 ± 7.74e-07; pixels: 1.782e-07 ± 1.3e-06 | 8 | 8% |
| gpu | pair copy+copy | one call, two regions | 135.7 ± 48.7 | bytes: 0.001333 ± 0.000529 | 4 | 46% |
| cpu_record | pair copy+copy | one call, two regions | 785 ± 12.4 | bytes: -9.702e-07 ± 2.92e-06 | 4 | 3% |
| gpu | vkCmdBindDescriptorSets | +draw | 4.753 ± 0.884 | sets: -0.1608 ± 0.308 | 4 | 16% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 38.91 ± 1.26 | sets: 4.928 ± 0.503 | 4 | 2% |
| gpu | vkCmdBeginRendering+End | load/store | 29.43 ± 7.35 | color attachments: 12.15 ± 3.27 | 4 | 13% |
| cpu_record | vkCmdBeginRendering+End | load/store | 130.7 ± 10.8 | color attachments: 47.01 ± 4.74 | 4 | 5% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 33.2 ± 10.2 | color attachments: 9.357 ± 4.36 | 4 | 19% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 131.1 ± 10 | color attachments: 46.53 ± 4.39 | 4 | 5% |
| gpu | vkCmdCopyBuffer | src device-local | 65.72 ± 26.1 | bytes: 0.0008212 ± 0.000474 | 6 | 88% |
| cpu_record | vkCmdCopyBuffer | src device-local | 417.3 ± 1.55 | bytes: 2.073e-07 ± 5.79e-08 | 6 | 1% |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 6.88 ± 1.26 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 68.46 ± 1.06 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 6.581 ± 1.87 | vertices: 0.0441 ± 0.00647; pixels: 0.01315 ± 0.00236 | 8 | 47% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 17.79 ± 0.458 | vertices: 2.509e-08 ± 6.67e-07; pixels: 1.218e-06 ± 1.13e-06 | 8 | 6% |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 1438 ± 162 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 583.6 ± 2.55 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 7.09 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.14 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 120.8 ± 0.279 | | 1 | |
| gpu | vkCmdDraw | trivial, blend on, depth off | 3.971 ± 1.22 | vertices: 0.04316 ± 0.00657; pixels: 0.01177 ± 0.00225 | 8 | 48% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 18.31 ± 0.584 | vertices: -2.741e-07 ± 8.35e-07; pixels: 4.275e-07 ± 1.42e-06 | 8 | 7% |
| gpu | vkCmdDraw | medium, blend on, depth off | 3.753 ± 0.97 | vertices: 0.0408 ± 0.00529; pixels: 0.01288 ± 0.00205 | 8 | 50% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 18.33 ± 0.752 | vertices: 2.367e-07 ± 1.11e-06; pixels: 1.531e-06 ± 1.85e-06 | 8 | 8% |
| gpu | vkCmdDraw | heavy, blend off, depth off | 6.776 ± 2.41 | vertices: 0.04356 ± 0.0088; pixels: 0.2136 ± 0.042 | 8 | 65% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 17.55 ± 1.26 | vertices: 1.631e-06 ± 2e-06; pixels: 6.722e-06 ± 3.28e-06 | 8 | 20% |
| gpu | vkCmdBeginRenderPass+End | load/store | 10.17 | color attachments: 14.55 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 202.9 | color attachments: 102.5 | 2 | 0% |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 4.03 ± 1.49 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 19.07 ± 1.38 | | 1 | |
| gpu | vkCmdPushConstants | alone | -0.01 ± 1.81e-18 | bytes: 0 ± 2.51e-20 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 9.401 ± 0.449 | bytes: 0.01801 ± 0.00695 | 4 | 7% |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 77.51 ± 4.63 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 53.28 ± 0.976 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, nearest | 2517 ± 1.59 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 1873 ± 5.29 | | 1 | |
| gpu | vkCmdBeginRendering+End | load/dontcare | 15.13 ± 20.1 | color attachments: 14.16 ± 9.67 | 4 | 34% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 129.7 ± 9.77 | color attachments: 47.54 ± 4.29 | 4 | 4% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 4.53 ± 1.48 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 37.41 ± 0.985 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/store | -10.25 | color attachments: 5050 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 148 | color attachments: 1142 | 2 | 0% |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 1757 ± 601 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 480.5 ± 3.9 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.09 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 124.2 ± 1.09 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 3.55 ± 0 | | 1 | |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 631.2 ± 111 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 580.8 ± 1.73 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 1126 ± 150 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 602.1 ± 2.48 | | 1 | |
| gpu | vkCmdDraw | heavy, blend on, depth on | 5.554 ± 1.97 | vertices: 0.04209 ± 0.00838; pixels: 0.214 ± 0.0415 | 8 | 65% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 17.9 ± 1.54 | vertices: 1.413e-06 ± 2.4e-06; pixels: 5.434e-06 ± 3.93e-06 | 8 | 25% |
| gpu | pair copy+copy | two calls, disjoint | 181.9 ± 53.9 | bytes: 0.001284 ± 0.000463 | 4 | 48% |
| cpu_record | pair copy+copy | two calls, disjoint | 867.3 ± 5.48 | bytes: 1.96e-06 ± 1.32e-06 | 4 | 1% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 0.06 ± 0.0258 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 102.6 ± 0.503 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 175.7 ± 10.4 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 33.51 ± 0.155 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 3.55 ± 0 | | 1 | |
| gpu | vkCmdDrawIndirect | half the target | 154.7 ± 38.4 | draws: 1445 ± 18.6 | 4 | 2% |
| cpu_record | vkCmdDrawIndirect | half the target | 22.21 ± 0.477 | draws: 0.04445 ± 0.0155 | 4 | 3% |
| gpu | vkCmdDispatch | trivial | 6.091 ± 1.47 | groups of 64: 0.7515 ± 0.1 | 4 | 20% |
| cpu_record | vkCmdDispatch | trivial | 37.86 ± 0.201 | groups of 64: -1.021e-05 ± 2.44e-05 | 4 | 1% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 8.36 ± 0 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1721 ± 10.4 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 1207 ± 3.96 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 5.58 ± 0 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 1.056e+04 | dst pixels: 0.009655 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 1882 | dst pixels: 3.7e-06 | 2 | 0% |
| gpu | vkCmdDraw | medium, blend off, depth off | 4.573 ± 1.78 | vertices: 0.04391 ± 0.00862; pixels: 0.01321 ± 0.00327 | 8 | 64% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 17.92 ± 0.395 | vertices: 3.294e-07 ± 5.84e-07; pixels: 9.641e-07 ± 9.75e-07 | 8 | 5% |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 14.44 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0.05473 ± 0.028 | image barriers: 0.02151 ± 0.0135 | 3 | 25% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 73.16 ± 4.07 | image barriers: 30.26 ± 1.98 | 3 | 2% |
| gpu | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 745.6 ± 107 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute [medium] | 149.9 ± 2.89 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 5059 ± 81.6 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 1568 ± 5.85 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 128.8 ± 31 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 426.4 ± 2.21 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 181.6 ± 37.8 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 30.14 ± 0.985 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 36.76 | dst pixels: 0.00949 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 1866 | dst pixels: 9.677e-06 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 6.055 ± 7.76 | color attachments: 17.04 ± 4.2 | 4 | 21% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 131.6 ± 9.79 | color attachments: 46.63 ± 4.28 | 4 | 4% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 22.02 | color attachments: 17.52 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 204.9 | color attachments: 101.9 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.15 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 88.04 ± 0.211 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.13 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 103.2 ± 0.404 | | 1 | |
| gpu | vkCmdDispatch | medium | 12.07 ± 0.419 | groups of 64: 0.6109 ± 0.0131 | 4 | 4% |
| cpu_record | vkCmdDispatch | medium | 37.78 ± 0.00946 | groups of 64: -1.587e-06 ± 1.15e-06 | 4 | 0% |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 192.8 ± 28.6 | bytes: 0.00231 ± 0.000366 | 6 | 37% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 1773 ± 3.25 | bytes: -2.823e-08 ± 1.18e-07 | 6 | 1% |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.986e+04 ± 42.7 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1110 ± 4.68 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1845 ± 51.2 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 1103 ± 2.48 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 3.55 ± 0 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/store | -951.8 ± 199 | color attachments: 5373 ± 127 | 4 | 3% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 29.32 ± 96.8 | color attachments: 1110 ± 57.6 | 4 | 6% |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 3.8 ± 0 | | 1 | |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 28.73 ± 1.5 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 14.24 ± 0.542 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 462.7 ± 137 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute [medium] | 149.2 ± 1.91 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 854 ± 87.2 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 659.7 ± 3.05 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 1.853 ± 2.21 | draws: 29.42 ± 1.11 | 4 | 7% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 20.91 ± 0.511 | draws: 0.012 ± 0.0157 | 4 | 4% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 860 ± 112 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 598.8 ± 1.23 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.09 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 97.69 ± 1.62 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 0.2867 | color attachments: 23.29 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 202.9 | color attachments: 102.9 | 2 | 0% |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 1626 ± 181 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 188.9 ± 0.976 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 958.5 ± 0.662 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 1103 ± 2.37 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.17 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 96.04 ± 0.632 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 70.65 ± 19.6 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 99.02 ± 0.348 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 1.037e+04 ± 856 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 1883 ± 9.42 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 146.5 ± 30.7 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 67.71 ± 1.04 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | 1504 ± 367 | draws: 1345 ± 113 | 4 | 13% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 21.06 ± 0.499 | draws: 0.04687 ± 0.0164 | 4 | 4% |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 136.8 ± 1.39 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.881e+04 ± 19.2 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1223 ± 3.91 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.09 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 117.6 ± 0.516 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 52.3 ± 2.45 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 29.65 ± 1.23 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 137.5 ± 3.46 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 7.85 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.13 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 108.1 ± 0.868 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 4.35 ± 1.39 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 120.6 ± 2.07 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 1096 ± 99.4 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 859.1 ± 1.95 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 15.21 ± 3.33 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 58.02 ± 1.01 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 1169 ± 149 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 666.7 ± 3.08 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.15 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 108.2 ± 0.322 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.1 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 75.47 ± 0.413 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 3.69 ± 1.44 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 35.33 ± 1.03 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | -0.01 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 92.42 ± 0.464 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 19.03 ± 2.18 | bytes: -0.05855 ± 0.022 | 3 | 11% |
| cpu_record | vkCmdPushConstants | +draw | 75.66 ± 0.307 | bytes: 0.01197 ± 0.00372 | 3 | 0% |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1274 ± 0.632 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 1700 ± 7.35 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 12.41 ± 0.219 | | 1 | |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 2270 ± 601 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 473.5 ± 3.93 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 53.78 ± 10.7 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 202.8 ± 5 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 88.05 ± 0.628 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 61.28 ± 1.96 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 3.55 ± 0 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 868.2 ± 112 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 602.9 ± 2.81 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 7.29 ± 2.7 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 38.56 ± 0.757 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 11.4 ± 0 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 147.2 | pixels: 0.003025 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 892.2 | pixels: 7.43e-06 | 2 | 0% |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 8073 ± 4.08 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 2157 ± 4.17 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 959.8 ± 0.434 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 1083 ± 1.81 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 4.52 ± 1.48 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 25.25 ± 1.63 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 2.649e+04 ± 1.08e+03 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 14.87 ± 0.533 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 1.089e+04 ± 39 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 3444 ± 11.1 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 6.88 ± 1.5 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 21.54 ± 0.658 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1273 ± 0.761 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1111 ± 2.63 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | -0.01 ± 0.0086 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 76.48 ± 0.486 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 793.8 ± 148 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute [medium] | 148.7 ± 2.04 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 13.55 ± 1.09 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 149.1 ± 28.6 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 209.8 ± 2.52 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | -0.01 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 76.15 ± 0.542 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 147.9 ± 27.4 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 250.1 ± 1.69 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.08 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 71.86 ± 0.241 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 217.3 ± 27.1 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 477.6 ± 2.64 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 9405 ± 4.81 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 3089 ± 13.6 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 6.88 ± 1.44 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 64.54 ± 0.834 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 8073 ± 6.13 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 2141 ± 7.17 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 3.85 ± 1.43 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 69.47 ± 1.51 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.1 ± 0.0344 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 96.34 ± 2.41 | | 1 | |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 27.23 ± 0.0989 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.11 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 74.28 ± 0.61 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 3497 | dst pixels: 0.00754 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 1873 | dst pixels: 5.341e-06 | 2 | 0% |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 9418 ± 19.8 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 670.8 ± 1.62 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 6.08 ± 0 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 9.38 ± 0 | | 1 | |
| gpu | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 1467 ± 441 | | 1 | |
| cpu_record | pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute [medium] | 151.2 ± 1.8 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0.12 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 91.42 ± 0.954 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 1565 ± 183 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 292.3 ± 1.09 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 3.51 ± 1.5 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 17.9 ± 0.985 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.09 ± 0.0215 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 152.1 ± 2.26 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 90.53 ± 31.4 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 43.15 ± 4.07 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 842.3 ± 116 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 580.2 ± 1.13 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.17 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 75.16 ± 0.525 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 71.52 ± 0.469 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 2871 ± 122 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 1210 ± 2.68 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 6.88 ± 1.48 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 37.92 ± 0.537 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1300 ± 192 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 267.8 ± 0.924 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 6.08 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.15 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 90.97 ± 1.86 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 15.86 ± 3.31 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 49.59 ± 2.43 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0.09 ± 0.0387 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 75.77 ± 0.4 | | 1 | |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 9463 ± 114 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 586.5 ± 1.75 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 9419 ± 51.4 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 608 ± 1.93 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 3.93 ± 0 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.12 ± 0.0344 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 92.81 ± 1.15 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 1689 ± 16.7 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 1211 ± 4.23 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 867.9 ± 77.2 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 666.1 ± 2.98 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 6542 ± 4.52 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 2355 ± 3.55 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 146.8 ± 20.4 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 52.63 ± 2.2 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 15.22 ± 0.0172 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 152.5 ± 31.8 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 91.93 ± 2.29 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 5.83 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0.13 ± 0.0301 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 120.3 ± 0.262 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 182.3 ± 7.85 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 31.5 ± 0.413 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 1829 ± 602 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 478.3 ± 1.76 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 152 ± 31.9 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 386.2 ± 1.26 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 137.6 ± 1.88 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 17.46 ± 0.0043 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0.11 ± 0.043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 106.1 ± 0.236 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 133.3 ± 31.1 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 60.09 ± 1.27 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | -0.01 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 92.89 ± 0.555 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 1698 ± 600 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 479.2 ± 2.88 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 87.16 ± 31 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 60.62 ± 1.4 | | 1 | |
| cpu | vkQueueSubmit | empty | 9282 ± 228 | command buffers: 702.2 ± 22.6 | 7 | 4% |
| cpu | vkQueueSubmit | fill64 | 9654 ± 219 | command buffers: 707 ± 21.3 | 7 | 4% |
| cpu | vkQueueSubmit2 | empty | 8860 ± 155 | command buffers: 715.5 ± 15.8 | 7 | 4% |
| cpu | vkQueueSubmit2 | fill64 | 9953 ± 268 | command buffers: 678.7 ± 25.4 | 7 | 4% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1.007e+04 ± 57 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 1120 ± 7.46 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 1077 ± 11.3 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 898.7 ± 12 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 964.8 ± 10.9 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 1170 ± 12 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 1314 ± 12.6 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 4.161e+04 ± 1.67e+03 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 4.342e+04 ± 1.03e+03 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 4.234e+04 ± 948 | | 1 | |
