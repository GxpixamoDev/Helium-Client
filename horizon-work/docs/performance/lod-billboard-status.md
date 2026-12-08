# Far-terrain billboard status

## Existing changes in this build

- The visible LOD tile list is not sorted every frame. Solid terrain draws are grouped later, and translucent draws are sorted in their own pass.
- The per-tile LOD visibility check compares squared distance using multiplication rather than calling `powi(2)` in the hot path.
- The visibility check clamps the distance radius at zero defensively.

## 450-chunk billboard conversion

A correct cached terrain impostor needs a dedicated render path: bake each tile's terrain appearance into a texture, keep that texture cached while its terrain is unchanged, render a camera-facing quad with correct depth/fog, and blend across the transition. The current renderer only uploads LOD meshes into the terrain mesh arena; it does not have an impostor texture cache or billboard pipeline. Simply dropping meshes past 450 chunks would create missing terrain, while replacing them with flat single-color quads would badly damage terrain appearance. For that reason, this build deliberately does not switch terrain to fake billboards or hide the 3D LODs at 450 chunks.

## Validation

The source-level changes are deliberately small. Run `cargo fmt --check` and `cargo check --workspace` on a machine with the Rust toolchain before using the build. FPS gains have not been benchmarked here.
