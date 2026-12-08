# Performance and Hydrogen renderer work

## Existing CPU-side LOD optimizations

- LOD mesh face aggregation uses `FxHashMap` instead of `BTreeMap`; keys are sorted before output to retain deterministic mesh output.
- Reuses calculated cell steps while building a mesh.
- LOD dirty-region selection sorts changed rectangles and narrows candidate comparisons before applying the same exact overlap/edge-adjacency test.

## Hydrogen-gated runtime optimization

The Advanced Graphics renderer selector is stored in `horizon-graphics.txt` as `rendererBackend:horizon` or `rendererBackend:hydrogen`.

- **Horizon (Current):** retains the established adapter-selected occlusion-culling depth-test path.
- **Hydrogen (Experimental):** uses the shader-side occlusion-culling depth-test path only on Metal, where early fragment depth testing is not available for this storage-writing shader. On Vulkan/Linux it keeps hardware early-depth testing; the selector does not currently represent a wholly separate renderer.
- If the adapter cannot use occlusion culling, Hydrogen falls back to the existing non-occlusion path.
- Default occlusion culling is skipped below 1,600 visible sections to avoid extra-pass overhead in smaller scenes. This is a heuristic and should be benchmarked on target hardware. `HORIZON_GPU_CULL=all` bypasses the threshold to force culling for A/B tests.
- The choice applies when the renderer is constructed (restart after changing it). The rest of the game continues to use the same established renderer; this is an experimental optimization path, not yet a wholly separate rendering engine.

This is deliberately conservative: shader-side culling can be faster on some drivers and slower on others. No FPS gain is guaranteed; compare both settings in the same scene. Setting `HORIZON_GPU_CULL=0` still disables occlusion culling for diagnostics, and `HORIZON_GPU_CULL=shader` explicitly requests shader-side culling for A/B testing.

## Maximum-performance build

Run `./build-maxperf.sh` to build the client with Rust's `maxperf` profile, fat LTO, and host-CPU tuning. These are compile-time optimizations shared by both renderer selections; they do not change which runtime renderer path is selected.

Run `./run-maxperf.sh` after preparing resources at `.local/horizon-client/26.3`, or set `HORIZON_RESOURCES` to the prepared directory.

## Benchmarking

Compare both renderer choices using the same scene, camera position, render distance, resolution, and warm-up period. Disable VSync and any FPS cap for maximum-FPS tests. Record average FPS, 1% lows, CPU frame time, and GPU frame time. Keep Hydrogen enabled only if it actually wins on the user's driver and workload.

## Far-terrain LOD frame-time pass

The renderer no longer sorts the visible far-terrain tile list immediately after visibility testing. That ordering was redundant: solid far-terrain draw runs are regrouped by distance and page, while the combined near/far translucent draw list is explicitly sorted back-to-front when far-terrain translucent faces are present. Removing the unconditional per-frame sort avoids O(n log n) CPU work proportional to the number of visible LOD tiles without changing LOD selection, tile bounds, geometry, or the translucent ordering path.

This is a targeted CPU-side optimization, not proof that all LOD bottlenecks are fixed. Validate on the target GPU with the same world, LOD distance, camera path, and resolution; compare frame times and visual output, especially water at LOD boundaries.
