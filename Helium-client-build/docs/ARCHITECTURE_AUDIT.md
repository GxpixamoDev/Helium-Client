# Helium Engine architecture audit

## Evidence and scope

Inspected the supplied filesystem snapshots on 2026-11-27. Paths in this report refer to the three sibling directories. The on-disk spellings are `horizon-main`, `horizon-work`, and `Helium-client-build`. Each Horizon tree has its own Cargo workspace, lockfile, research lock, launcher, tests and vendored code. Neither tree includes Git metadata. The build directory was empty, outside a Git worktree, with no prior Zig code, dependencies, docs or license. The adjacent empty `helium-open-source` is outside this project.

This is a source audit. Saved games, account files, prepared Minecraft resources, logs, prior binaries and screenshots in work are local user data and build outputs. They are unnecessary for the portable foundation. The reference test suites and launchers were not executed. Existing benchmarks have different build and scene provenance and do not establish Helium performance.

## Main execution and ownership

Main's engine, platform and product layers have one-way dependency rules in `docs/layers.md`. The official binary in `crates/horizon-official/src/main.rs` installs product hooks. The platform executable in `horizon-game/src/main.rs` enters through the guest stack and calls the game library. Its startup prepares the client, installs the menu look and connects the platform to the game. The Cargo package horizon-client-lib explicitly points its library at `../horizon-client/src/client_lib.rs`. Directory names alone do not identify all build boundaries. The GPUI launcher has a separate manifest and process.

| System | Main source under crates/ | Boundary to reproduce in Zig |
|---|---|---|
| Shared data | horizon-core/src/{version,position,paletted,nbt,random}.rs and position/ | Fixed-width signed coordinates, palette representation, typed tags, deterministic random streams. Verify byte order and negative coordinates before world IO. |
| World | horizon-world/src/{chunk,region,worldgen,chunk_status}.rs, datafix/ | Decode region locations and compressed NBT separately from live section ownership. Keep dimension height and registries in world context. Generate off-thread and validate results against the requesting world revision. |
| Gameplay and physics | horizon-world/src/{collision,entity_move,block_collision}.rs, horizon-gameplay/src/, horizon-client/src/{motion,entities,game}.rs | The game tick resolves motion against block shapes, updates authoritative state, and exposes snapshots for drawing. Preserve collision order, tick units and interaction rules. Client prediction belongs above deterministic movement. |
| Network | horizon-protocol/src/{buf,frame,connection,chunk,crypto,registry,adapter}.rs, horizon-client/src/net/ | Bound reads at the transport boundary. Route by session phase, packet direction and negotiated protocol. Decode registry-dependent payloads before publishing updates to the simulation. |
| Resources | horizon-prepare, horizon-assets, horizon-client-render/src/{assets,atlas_sources,model_library,packs}.rs | Separate discovery/import of owned files from runtime loading. Resolve pack priority, model variants, sprite identifiers, animation and reload epochs before passing immutable material tables to mesh workers. |
| Graphics | horizon-client-render/src/{gfx,mesher,lod,streaming}.rs and matching directories | Main supplies newer material, dimension, upload and capture cases. The baseline design comes from work. See RENDERER_ANALYSIS.md. |
| Audio | horizon-client-render/src/audio/, sound_engine/, horizon-client/src/{music,ambience}.rs | Resolve sound events through packs, decode samples, then mix positional voices separately from tick and device callbacks. |
| Client and extensions | horizon-client-core, horizon-client-input, horizon-platform, horizon-mod-* | Keep input mapping and client UI outside world storage. Exchange typed events across module boundaries. Defer guest runtimes until a versioned mod contract exists. |

## Build and behavior evidence

Both lockfiles pin Rust dependencies. Work builds its game from horizon-client with Cargo and has a host-tuned maxperf profile. Main builds its official and platform binaries separately. Both patch wgpu-hal locally. Main also patches naga and libmimalloc-sys. Reference builds need the features and compiler specified by the package as well as the workspace. Resource preparation has separate requirements for locally owned game data. Helium's build must succeed from the contents of its own directory.

Main has 324 top-level test_*.py files in tests/, work has 88. These counts exclude Rust unit/integration tests, Java fixtures and nested tools. Candidate behavior oracles include work's mesher::greedy_meshing_tests, main's streaming_meshes, generation_saves, tall_column, wide_states, frame/limits_tests and tests/test_block_state_codec_parity.py. Reproduce expected input/output properties using original or redistributable fixtures. Compare game-data-dependent cases locally. Keep fixture generation separate from regular Zig builds.

## Development environment

The machine is Debian 13.8 x86_64 with an Intel Skylake GT2 HD Graphics 520 and a DRM render node. Vulkan ICD manifests are present. Driver capability and presentation support still require a real surface probe. Zig, Cargo, rustc, VS Code CLI, PowerShell, SDL3 headers, Vulkan headers and shader compiler were unavailable in the initial shell. Bash was used for this session. Windows 11 execution requires separate validation. See DEPENDENCY_PLAN.md for the compiler pin.

## Launcher reference

The requested visual baseline is main's glass Home screen. The 1440 × 900 image in `docs/media/readme/launcher-home.webp` shows a rounded instance rail about 248 pixels wide, an inset navigation strip, an account cluster at upper right, then an edition label, large instance title and primary action row. The lower tabbed plate places a screenshot gallery beside patch notes. The purple Play button is the strongest action. The night backdrop grades toward a warm horizon behind translucent plates. The selected row is lighter, secondary text muted, and icons mostly fine outlines. The rail's partner artwork, social links and the sample screenshots belong to Horizon's product.

Use `launcher/src/glass_home.rs` for current behavior where the screenshot predates a control change. The 56-pixel action row reflows at widths 1280, 1200 and 1180 for different groups. Follow glass_home_tabs, glass_ui, nav_strip, titlebar, motion and the keyed fill, radius and type tokens in horizon-theme. Nav overflow arrows fade at the edges and reduced motion makes transitions instant. Preserve platform window dragging, resizing, focus, hover, and Windows caption buttons. Use the Home image for silhouette and compare captures at reference and compact widths. Use launcher-owned art, actual local screenshots, installed versions and real process state. Expose Play, directory and logs when they operate on the native engine. Subsequent settings include native memory budgets, accounts and pack selection. Keep unavailable views visibly unfinished if their layout is shown. The launcher is a separate executable that starts and observes the engine through process arguments and exit status.

The launcher reference includes multiple generations of UI. Use the glass Home source and current product screenshot together. At wide widths glass_home.rs groups Play, mods, folder and settings before the invite control. At compact widths the invite control occupies a second row. Current code places version configuration in instance settings. The screenshot records the earlier inline version picker. Preserve version selection through the working instance settings. The source includes Bricolage Grotesque heading/display faces and theme-dependent body tokens. Hover, selected and pressed fills should come from the same theme tokens across controls.
