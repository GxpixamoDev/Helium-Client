# Source provenance

The Phase 0 build, engine lifecycle and tests are original Zig work. No Horizon source, shader, font, artwork, model, account material or prepared Minecraft data was copied into the build directory. The owner has not chosen a distribution license for original Helium material. Record that decision before distributing a release.

| Source | Local license evidence | Treatment |
|---|---|---|
| horizon-work game and renderer | Root LICENSE identifies MIT and copyright 2026 Ludovic Marie and the Horizon contributors. Client manifest inherits workspace license. | Inspect individual headers, upstream history where obtainable and competing notices before translating. Preserve applicable copyright and permission text for derived copies. |
| horizon-main engine and launcher | Root LICENSE, workspace.package.license, launcher/Cargo.toml, LICENSES/GPL-3.0.txt and THIRD_PARTY_NOTICES.md. Workspace and launcher specify LGPL-3.0-or-later. | Keep this snapshot distinct from work. Record the source of each port and handle applicable notices, source provision and linking conditions before release. |
| Vendor modifications | Both trees' third_party/wgpu-hal hold MIT and Apache texts. Main includes patched naga and mimalloc sources. | Use observed driver behavior to develop regression cases. If vendor code is adopted, track the exact upstream and local changes separately. |
| Older source exceptions | Main's THIRD_PARTY_NOTICES.md section “Code removed for its license” identifies historical Iris-derived shaders, OpenJDK-derived math/mipmap code and Java HashMap code, including replacements after the work snapshot. | Exclude those older implementations from translation pending per-file provenance review. The newer horizon-shaders format implementation is a different lineage. Inspect main's fluid_render.rs and its Catnip/Ponder notice independently. |
| Launcher and theme assets | Work's notices identify Pixelify Sans (OFL-1.1) and Pixelarticons (MIT). Main includes additional icon and font notices. | Treat screenshots and UI as visual references. Record font, icon and art licensing individually if ever bundled. Keep sponsor and Mojang imagery out of distribution. |
| Game inputs | research-lock.json and horizon-prepare in each tree describe owned game data. | Import owned resources locally with hashes. Ship original synthetic fixtures for default tests. Keep saves, jars and tokens outside source control. |

## Port ledger

| Original file and snapshot | Original license | Helium destination | Attribution status |
|---|---|---|---|
| Independently authored | Owner decision pending | build.zig, build.zig.zon, src/main.zig, src/core/engine.zig | No third-party code in the Phase 0 executable source. |

For every subsequent derivative entry include source path, content hash or commit, upstream author and notice location, Zig path, modifications, and where the notice ships. Record generated shaders and test fixtures as well as code. See DEPENDENCY_PLAN.md for candidate libraries. A dependency under evaluation has no entry in the shipped component inventory until selected.

## Phase 1 provenance

| Reference | SHA-256 of source snapshot file | Zig implementation |
|---|---|---|
| horizon-work/crates/horizon-client/src/mesher.rs, MIT | 3e77198087aa2a801b4c1a50479e2b4ee08c320f28667a7dc06714fa7702bb8f | src/graphics/terrain.zig reproduces the 24-byte ABI and native UV, material, light and color encodings. |
| horizon-work/crates/horizon-client/src/gfx.rs, MIT | 44a56455a9516d5f8c7ec428baf5980101f95b24ecd7db2860ee03580997368b | src/graphics/pipeline.zig maps the attribute locations to Vulkan formats. terrain.zig and surface.zig implement the shared quad index order and direct indexed draw. |

The original height field, procedural tile coloration, camera projection and GLSL are Helium fixture code. The included SPIR-V comes from those GLSL files. The Horizon and SDL notices are in docs/licenses and installed in licenses/. The local Debian SDL binary's package copyright is installed alongside them. SDL3 is dynamically linked. Vulkan headers are build inputs, and the system provides the driver and loader. No runtime Rust or Java components are included.

The sampled terrain path follows horizon-work/crates/horizon-client/src/terrain.wgsl (SHA-256 b3b500aa96ec689ed505e54497b5cfda67cf8e4fb30b1ad8b7f3f707883f3789, Horizon-work MIT) for sprite bank addressing and gradients. Its Zig/Vulkan upload is in src/graphics/textures.zig and its GLSL lookup in src/graphics/shaders/terrain.frag. The notice ships in licenses/Horizon-work-MIT.txt. The three palette tiles and diagnostic texels are original Helium data.
