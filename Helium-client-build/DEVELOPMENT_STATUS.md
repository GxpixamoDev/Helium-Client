# Development status • 2026-11-27

## Horizon source migration • Linux

The normal client now reads Horizon saves. The earlier procedural scene is a development fixture. The active source migration is from `horizon-main` into Zig in this project.

| Horizon source | Zig implementation | Current coverage |
|---|---|---|
| `horizon-world/src/region.rs` and compression | `src/horizon/region.zig` | Region slots and negative chunk coordinates, inline or external payloads, gzip, zlib and uncompressed records. Read-only. |
| `horizon-core/src/nbt.rs` | `src/horizon/nbt.zig` | Bounded traversal of named tags, lists and compounds, retaining encoded string bytes. |
| `horizon-world/src/chunk.rs` and `horizon-core/src/storage.rs` | `src/horizon/chunk.zig` | Single and multi-entry block palettes, plain string IDs, compound IDs and wrapped strings, padded 64-bit storage and section Y. |
| Prepared assets from `horizon-prepare` | `src/horizon/assets.zig` | Seven local block textures, first animation frame, fixed tints. |

Two existing saves in `horizon-work/saves` loaded on the Intel HD 520. X11 rendered 16 chunks at Y 48 through 79 from `New World`. Wayland rendered 16 chunks at Y −80 through −49 from `New World (1)`. Region files are opened read-only. This is a world preview. Full registries, block properties and models, entity simulation, region writing, multiplayer and the original launcher are outstanding.

## Phase 1 complete • Linux x86_64

The SDL3/Vulkan terrain renderer runs on the Intel HD 520 under X11 and native Wayland on Debian 13. Per the revised platform scope, Linux is the Phase 1 acceptance target. Windows runtime validation is deferred. The next milestone is Phase 2, starting with section storage, ordinary geometry fixtures and the work renderer's near-field greedy mesher.

The Linux ReleaseSafe archive is `zig-out/helium-phase1-linux-x86_64.tar.gz`. Extract it and run `./bin/helium-client` from the extracted directory. SDL3 and the license notices are included. The system supplies the Vulkan loader and GPU driver.

| Exit check | Evidence |
|---|---|
| Pipeline and camera | Direct indexed drawing with the reference 24-byte terrain vertex, sampled sprite banks, reversed depth and back-face culling. Orbit and zoom are handled by the SDL window layer. |
| Frame uploads | A persistently mapped staging slot updates one animated sprite in the frame command buffer. The frame fence guards host reuse. The GPU probe alternated the final sprite in bank 7 and checked every readback, including after swaps of extent-dependent resources. Four updates transferred 1,024 bytes. |
| UVs, winding and depth | The renderer probe checked 1,536 RGBA pixels on each of five frames per backend. Two cells contained overlapping faces drawn in opposite near/far orders. The nearer face won both times. Reversed winding retained the clear color. All 7,680 pixel comparisons passed separately on X11 and Wayland. |
| Window lifecycle | X11 recreated 960 × 640 → 784 × 544 → 960 × 640 and observed minimize/restore through SDL. Native Wayland recreated 1200 × 800 → 980 × 680 → 1200 × 800. Wayland minimize state is unobservable through this SDL backend. Khronos synchronization validation reported no warnings or errors during the probes. |
| Diagnostics | `--stats` reports submitted draws, triangles, staged bytes, presentation rate, mean CPU command-recording time and GPU command time when timestamps are supported. A 180-frame X11 ReleaseSafe smoke run at 960 × 640 FIFO reported 180 draws, 194,400 triangles, 1,280 staged bytes, 60.8 FPS, 133.4 µs CPU recording per draw and 284.4 µs GPU commands per submission. These are single-run fixture measurements. |
| Build and package | Native Debug and ReleaseSafe builds, five CPU tests, SPIR-V validation and headless lifecycle checks. The extracted ReleaseSafe archive loaded its bundled SDL3 and the system Vulkan loader. It passed the renderer probe on both display backends outside the project tree. |

The Zig build now resolves the local graphics SDK from the project root. From the extracted package directory under zig-out, zig build run presented five frames on the HD 520 and all five unit tests passed.

Reproduce the full hardware check with `zig build run -- --test-renderer`. Keep `--test-textures` for the single-frame check. A ReleaseSafe fixture timing run uses `zig build run -Doptimize=ReleaseSafe -- --frames=180 --stats`.

## Phase 1 history • sampled terrain materials

The terrain client uploads three original 8 × 8 RGBA8 tiles once and samples them through Vulkan 2D array views. The same 24-byte Horizon-work vertex and direct indexed draw carry sprite IDs, UVs, tint and light. A nearest-repeat sampler addresses mip level zero. The texture resources survive swapchain recreation.

![Sampled terrain after resize on the Intel HD 520](docs/sampled-terrain-hd520.png)

### Hardware regression

Run `zig build run -- --test-textures`. A diagnostic chart uses the terrain pipeline, copies the rendered color attachment to a coherent buffer, waits for its fence and compares the pixel bytes with source texels. A failure reports the case, sprite ID, pixel coordinate, and expected and actual colors. The diagnostic fills eight banks of 2,048 layers. The normal scene allocates one three-layer bank.

| Check | Result on Intel HD 520 (8086:1916), Mesa 25.0.7 |
|---|---|
| Ordinary UVs | Whole and cropped sprites matched at 32,768 fixed-point units per tile. |
| Tiled UVs | A 2 × 3 repeat, a horizontally mirrored repeat and a quarter-turned repeat matched at 32 units per tile. |
| Winding | The reference quad index order drew both triangles. Two reversed-index controls retained clear color on both triangle interiors, including at sprite ID 16,383. |
| Sprite addressing | Both sides of all seven bank transitions matched, from 2,047/2,048 through 14,335/14,336. IDs 0, 16,382 and 16,383 also matched. The maximum ID with both flags set selected the final sprite. CPU checks reject ID 16,384 and references to unloaded sprites. |
| GPU readback | 24 cases × 64 pixels, all 1,536 RGBA comparisons exact per run. X11 used BGRA8 UNORM at 960 × 640 and native Wayland used RGBA8 UNORM at 1200 × 800. Both presented 60 ordinary terrain frames as well. Khronos synchronization validation reported no warnings or errors in these runs. |
| Build and unit tests | Linux Debug and ReleaseSafe built and passed all five CPU tests. ReleaseSafe also passed the GPU readback. Both shader modules passed spirv-val. Windows x86_64 ReleaseSafe cross-built with SDL3. |
| Resize | A separate 180-frame X11 run recreated the swapchain at 768 × 513. The image above was captured after resize. |

**Next renderer work.** Port the near-field greedy mesher and compare merged rectangles against the ordinary mesh using these sampled tiles. Mip chains, pack-sourced sprites and native Windows execution remain pending.

## Phase 1 history • first terrain draw

**Implemented and exercised on hardware.** The Zig client opens an SDL3 window, creates its Vulkan surface, selects a graphics/present queue, uploads a static terrain section, and presents a depth-tested direct indexed draw. The captured section contains 540 outward-facing quads, 2,160 vertices and 3,240 indices. Its terrain ABI and index order come from the work snapshot. Shapes and materials are original test data. Arrow keys orbit and zoom the orthographic camera. Resize recreates the swapchain and related targets.

![Captured X11 client after resize on the HD 520](docs/terrain-hd520.png)

### Intel HD Graphics 520 capability check

Measurements are from this Debian 13 host, collected with vulkaninfo and checked against the physical device and presentation queue selected by the running client.

| Property | Observed value |
|---|---|
| Physical adapter | Intel HD Graphics 520 (Skylake GT2), integrated, PCI 8086:1916 |
| Driver and device API | Intel open-source Mesa 25.0.7-2+deb13u1, Vulkan 1.4.305. Loader 1.4.309. |
| Queue | Family 0, one graphics/compute/transfer queue with presentation support |
| Memory | One shared device-local heap of 3.81 GiB. The instantaneous reported budget was 2.76 GiB. A host-visible, coherent device-local memory type is available. |
| Images | 16,384 maximum 2D dimension, 2,048 maximum texture array layers, sampler anisotropy supported |
| Indirect drawing | multiDrawIndirect, drawIndirectFirstInstance and drawIndirectCount supported. The fixture issues a single vkCmdDrawIndexed call with one instance. |
| Other capabilities | Fragment stores/atomics and dynamic rendering supported. VK_EXT_mesh_shader absent on this Intel adapter. |
| Timing | 36 valid queue timestamp bits, timestamp period 83.3333 ns. GPU frame time has not been benchmarked. |
| Presentation | X11 advertises immediate, mailbox, FIFO and relaxed FIFO. Wayland advertises mailbox and FIFO. The client used FIFO, B8G8R8A8_SRGB color and D32_SFLOAT reversed depth on both. |

### Verification

| Check | Evidence |
|---|---|
| Native compilation | Zig 0.15.2 Linux x86_64 Debug and ReleaseSafe builds passed with SDL 3.2.10 and Vulkan headers 1.4.309 |
| CPU tests | All four passed in Debug and ReleaseSafe: three lifecycle/clock tests and one geometry test covering quad indices, unit face area and section bounds. Compile-time checks enforce the 24-byte stride and all four packed attribute offsets. |
| Shader validation | glslangValidator compiled both GLSL stages for Vulkan. spirv-val accepted both modules. |
| Real window and resize | X11 presented 220 frames on the HD 520 and recreated the swapchain from 960 × 640 to 768 × 513. Captured the resized client, checked for nonuniform pixels and inspected the image. Native Wayland also presented at 1200 × 800. |
| Vulkan validation | Khronos validation layer 1.4.309 loaded at instance and device level. With synchronization validation requested, X11 and native Wayland each presented 60 frames without a reported validation warning or error. |
| Camera and close | Targeted X11 key events for right and up changed 1,914 and 2,229 of 4,592 sampled window pixels respectively. Escape exited successfully before the frame limit. |
| Windows build | Zig cross-compiled a ReleaseSafe x86_64 PE executable. SDL3.dll and notices installed alongside the build. Verified references to the Vulkan loader, SDL surface creation and vkCmdDrawIndexed. Native Windows execution pending. |
| Headless regression | The executable ran its lifecycle and exited with --headless. |

## Phase 0 • foundation history

Six repository audit reports, pinned build, headless lifecycle and fixed-step clock were completed before graphics integration. These results refer to the Phase 0 executable.

| Verification | Result |
|---|---|
| Zig 0.15.2, native Debug build on Debian 13 x86_64 | Passed. Statically linked ELF produced. |
| zig build test | 3/3 passed. Covers lifecycle, irregular intervals, maximum delta and overflow rollback. |
| zig build run | Passed. Startup and shutdown logged; zero ticks on short smoke run. |
| zig fmt --check build.zig build.zig.zon src | Passed. |
| x86_64-windows ReleaseSafe cross-build | Passed. PE32+ console executable produced. Windows execution pending. |
| Independent directory with only Helium sources and documentation | Build, three tests and direct executable run passed without either reference tree. |

