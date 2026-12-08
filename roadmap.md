# Helium Client handoff

**Snapshot taken December 7, 2026 at 14:30 in Dhaka.** The active project is [horizon-main](horizon-main/). Helium uses Horizon’s Rust implementation of Minecraft Java Edition 26.3 and its existing native Rust launcher, branded with the supplied Helium logo. The release target is Linux x86-64, with the Intel HD 520 as the performance target. `Helium-client-build/` holds the earlier Zig prototype. `horizon-work/` is a reference tree.

## Keep before switching operating systems

1. **Copy this project and your game folder to storage that will survive the OS install.** The project contains source changes newer than the downloadable client. The game folder is separate. On this machine it is `~/.local/share/horizon-rust/game/`, and it contains the saved world `saves/Test!/`. Copy the whole game folder to retain settings, servers, recordings, exports and installed mods. If you selected a custom instance or set `HORIZON_HOME` or `HELIUM_GAME_DIR`, also preserve that location.
2. Keep the two archives linked below. Keep the hidden `horizon-main/.local/horizon-client/26.3/` directory if you want to reuse your prepared Minecraft resources. A fresh resource preparation requires Java 25 and a Minecraft account that owns Java Edition.
3. If present, copy `~/.local/share/helium-launcher/` and `~/.config/helium-launcher/`, or their configured alternatives. The launcher data can include the skin library, connection settings and per-directory nickname friend keys. Keep these backups private. Plan to sign in again on the new OS because account credentials can live in the OS keychain. A self-hosted operator should also preserve `HELIUM_DIRECTORY_DATA` or the Compose `accounts` volume.

## Release and working tree

| Deliverable | State at handoff |
| --- | --- |
| [Packaged Linux client](horizon-main/target/local-linux/helium-linux-x86_64.tar.gz) | Built December 7 at 10:44. Includes the December 2 optimized game, branded Horizon launcher, 43 native settings switches, Companion, server, relay, party helper, FFmpeg and FFprobe. Replay exports in this archive are video-only. |
| [Network service bundle](horizon-main/target/local-linux/helium-network.tar.gz) | Packaged December 7 at 14:26. Contains the Node.js friends and wardrobe services, web shop, cosmetics, Docker and Caddy configuration. Public deployment is pending. |
| Latest game, launcher and Companion | Source changes are on disk. The optimized game rebuild had no finished binary in its output directory at handoff. The Companion build was underway. The native launcher compiled at 14:11 and received further source edits afterward. A matching client archive still needs to be built. |

Verified SHA-256 for the client archive is `499d5be582b079839001408897f1df05a68caafc48a5bd91f33fc2f0fa0ec7eb`. The network archive is `83a1056ea708baed224e53421398e725e863f7a1bbe24481e2ff62f0ad16251a`.

On Linux, extract the client archive, open its `helium-linux/` folder, run `./helium-launcher`, select **Helium** and press **Play**. Use the extracted archive for the packaged version. The source checkout currently contains build outputs from different revisions. Runtime requirements include Node.js 20+, a Vulkan driver, ALSA, libudev and Debian 13-compatible FFmpeg 7 libraries. A different desktop OS needs its own native build.

## Features and performance

- **Already packaged.** The launcher has world backups, local mod import, skin management, Friends, party text and voice, and Replay Studio. In-game features include the movable PvP HUD, minimap, zoom, waypoints, keybind search and hotbar drop protection. The [release status](horizon-main/DEVELOPMENT_STATUS.md) lists coverage and earlier verification.
- **New in source.** The launcher’s native switch list now has 74 entries. Additions include compact hearts and boss bars, target health, TNT fuse, jump timing, dropped-item physics, memory usage and estimated server TPS. Companion adds inventory and totem counts, container tooltips and player locator readouts. Helium Optics adds adjustable saturation and camera motion blur. These changes still need a matching release build. Full Feather feature parity remains open, including Feather server-plugin interoperability.
- **Replay audio.** The export code mixes game sounds against the replay frame clock at 48 kHz stereo, then uses FFmpeg to mux AAC with H.264. The user can also choose video-only export. A completed export with this new audio path has yet to be verified.
- **Friends and cosmetics.** New source supports Minecraft-verified friends across devices, offline direct messages and the latest 80 messages per conversation. Wardrobe has a four-item starter set with a visor, backpack, badge and wave. The shop includes optional Paddle checkout and gifting. The selected endpoint is `network.client.playhelium.click`. The last public DNS lookup returned no address. A persistent host, DNS and TLS are pending. Paid sales also need operator-configured offers and merchant credentials. The Node.js website is in [helium/site](horizon-main/helium/site/) and the original logos are in [helium/brand](horizon-main/helium/brand/).
- **Last measured HD 520 performance.** The December 2 optimized build averaged **90.00 and 89.98 rendered FPS**, with **87.01 and 83.79 FPS at the 1% low**. Both 90-second runs used the same stationary coastal view with desktop apps open, audio disabled, four chunks and 1200 × 675 world rendering on a 1600 × 900 surface. The display reported 61 Hz. The latest feature changes have no FPS measurement. [Raw frame times](horizon-main/target/local-linux/hd520-frame-times.json)

## Where to resume

1. Work from `horizon-main/`. Keep using the existing Horizon launcher in `launcher/`. The user's latest instructions are to keep apps open, use a memory-limited build, and skip tests and benchmarks until requested.
2. Check the current build logs before deciding what to rebuild. `target/local-linux/export-build-dir` points to the game build workspace under the **old user’s home cache**. That workspace contains `build.log` and the expected output `result/horizon-official.next`. The Companion log is `target/local-linux/companion-build.log`. Running processes and absolute cache symlinks will need fresh setup after an OS reinstall.
3. Finish the optimized game, rebuild the launcher from the latest source, and build Companion with its matching WASM standard library. The entry points are `helium/build-linux`, `helium/build-launcher-linux` and `helium/build-companion-linux`. The Companion manifest pins Rust 1.99.1. The previous game build used a 2 GiB host memory limit and one Cargo job. Once all outputs match, run `./helium/package-linux`, record the new archive checksum and update the development status. [Build and launch notes](horizon-main/helium/README.md)
4. Deploy the separate network service when the host is available. Keep the existing website at `playhelium.click`. The service handles HTTPS for Wardrobe and WebSocket upgrades at `/friends` through the reverse proxy. [Network deployment and merchant setup](horizon-main/helium/network/README.md)
