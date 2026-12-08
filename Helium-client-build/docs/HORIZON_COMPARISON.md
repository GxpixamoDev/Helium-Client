# Horizon snapshot comparison

| Evidence | horizon-work | horizon-main | Migration consequence |
|---|---|---|---|
| Root manifest | 41 workspace member entries, edition 2024, workspace Rust 1.85, client overrides to 1.90 | 74 entries, edition 2024, workspace Rust 1.95 | Treat APIs and file placement as snapshot-specific. |
| Build identity | Cargo.lock SHA-256 23ace6b19971eafb9c3f8e1de648bba6ab7e7d5543953c316a1527a2a6d52758 | Cargo.lock SHA-256 47b646c81df031b09181859bbbddb085f80f7acfc51c8caf23ba83000b6bc5dd | Package versions and timestamps cannot establish a release tag or merge base. Both release.rs files accept a build-time HORIZON_VERSION. |
| Compatibility contract | core/version.rs gives 26.3, protocol 777, save DataVersion 5023, resource format 97.1 and data-pack format 121.0 | Same constants. protocol/adapter.rs additionally lists translation sessions for older releases | Pin only 777. Reserve version-specific dispatch behind the session interface. Verify against the user's 26.3 installation at integration time. |
| Driver interface | winit, wgpu 30, patched HAL, WGSL/Naga | Larger driver policy, shader translation and adapter-specific workarounds | Work defines baseline passes. Check modern surface and upload fixes during each Vulkan milestone. |
| Simulation and presentation | Many client responsibilities share horizon-client, including game, gfx, streaming and near mesher | Explicit game/platform layer and render/gameplay packages, plus native mod hooks | Map data flow across crates. Keep presentation independent from tick state and resource preparation. |
| Modding | Optional Wasm runtime, SDK and bundled official mods | Package, runtime, guest, host, generated API and product crates | Defer guest execution. Give core systems explicit ownership and stable identifiers now. |
| Distribution | Workspace MIT default | Workspace LGPL-3.0-or-later default | Track exact snapshot and file before a port. Third-party notices qualify the defaults. |

Renderer-specific feature decisions and validation criteria are in RENDERER_ANALYSIS.md. Main and work contain far-LOD greedy geometry. Work's close-up path is a separate change, so a matching far-terrain screenshot alone is insufficient evidence of near-field parity.
