# Helium client

Helium is a native Zig port of Horizon. The Linux client can currently open an existing Horizon overworld and display a read-only 64 × 32 × 64 area around the origin. The Anvil, NBT and saved-section reader lives under `src/horizon`. It follows the corresponding modules in `horizon-main`. The terrain draw path uses the vertex format from `horizon-work`.

Run this from `Helium-client-build` to open the existing `horizon-work/saves/New World` checkout save if present. With a standalone executable, launching without arguments opens a folder picker.

```sh
zig build run
zig build run -- "--horizon-world=../horizon-work/saves/New World (1)"
zig build test
```

Select the folder containing `level.dat`. Click in the window to look around, use WASD to walk and press Escape to release the mouse. The reader loads 16 columns of chunks and two section heights around the surface at (0, 12). Today it needs a saved chunk at the origin. It recognizes seven preview materials and displays other occupied blocks as stone. World editing, streaming, the Horizon launcher, full block models, multiplayer and gameplay parity remain to be ported.

On Linux, a save in a Horizon checkout uses its sibling `.local/horizon-client/26.3/assets` directory. To select a separately prepared installation, pass `--assets=/path/to/assets`. Prepared PNGs are decoded using GdkPixbuf and sampled at the renderer's current 8 × 8 resolution. Saves without a prepared asset folder use built-in preview materials.

## Archived renderer fixture

![HD 520 terrain capture](docs/sampled-terrain-hd520.png)

## Linux Phase 1 build

Extract `zig-out/helium-phase1-linux-x86_64.tar.gz` and run `./bin/helium-client` inside the extracted directory. It includes SDL3 and requires a working Vulkan loader and driver. Add `--test-renderer` for the hardware regression or `--frames=180 --stats` for a bounded run with frame counters and timing.

## Build and run

Use Zig 0.15.2. On Debian 13 the development packages are libsdl3-dev and libvulkan-dev. Install the Vulkan driver for the GPU. On this development machine a project-local, ignored .graphics-sdk link points to the verified Debian SDK in the user cache. The Linux install copies its SDL runtime to zig-out/lib. The machine's Vulkan loader and driver provide Vulkan at runtime.

```sh
zig build
zig build run
zig build run -- --fixture --frames=60
zig build run -- --test-textures
zig build run -- --test-renderer
zig build run -- --headless
zig build test
```

The compiler on this machine is available as `~/.cache/helium-engine/toolchains/zig-x86_64-linux-0.15.2/zig`. The archived fixture is accessible with `zig build run -- --fixture`. The graphical run opens a resizable window. The frame limit counts successful presentations. The texture test opens a Vulkan window and checks GPU readback for UV orientation, winding and sprite bank boundaries. Headless mode exercises the original lifecycle without opening a window. Core and geometry unit tests need only Zig.

For a Windows x86_64 build, pass a combined SDK prefix with SDL3 and Vulkan headers in include/, SDL3.lib and vulkan-1.lib in lib/, and SDL3.dll in bin/. Use import libraries for the selected architecture. The build installs the SDL DLL beside the executable.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe -Dgraphics-sdk=/path/to/sdk --prefix zig-out/windows
```

## Terrain shaders

The original GLSL and its validated SPIR-V are under src/graphics/shaders. The executable embeds the compiled pair so a normal build can run offline. After changing a shader, regenerate and validate both binaries from the project root.

```sh
for stage in vert frag; do
    shader="src/graphics/shaders/terrain.$stage"
    glslangValidator -V "$shader" -o "$shader.spv"
    spirv-val "$shader.spv"
done
```

See the [development status and hardware results](DEVELOPMENT_STATUS.md), [renderer analysis](docs/RENDERER_ANALYSIS.md), [dependency plan](docs/DEPENDENCY_PLAN.md), and [migration roadmap](docs/MIGRATION_ROADMAP.md).
