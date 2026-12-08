# Linux Rust client

Updated December 7, 2026.

## December 7 Linux client features

The [Linux x86-64 archive](target/local-linux/helium-linux-x86_64.tar.gz) is 132,011,260 bytes. Its SHA-256 is `499d5be582b079839001408897f1df05a68caafc48a5bd91f33fc2f0fa0ec7eb`. It contains the previously optimized December 2 game, the newly compiled native Horizon launcher, Helium Companion and its matching WebAssembly runtime, the server, relay, party helper and FFmpeg/FFprobe. The launcher, hosting tools and mod built under a 2 GiB memory limit. Verification for this release covered compilation and archive contents. The game stayed closed.

The default instance's folder menu opens Client mods, Friends, Party chat, Skin library and Replay Studio. Client mods exposes 43 switches already read by the native game. Party text and mono microphone audio travel over Horizon's encrypted friend tunnel while players use different servers. Listeners can adjust each speaker’s volume. The host can mute a guest for the entire room or remove them. Party names are session nicknames. Closing the host's party ends the room. The skin library saves PNGs locally and applies a selected skin using the selected Minecraft account after confirmation.

The optional Helium Companion mod uses Horizon's Rust mod API for in-game party messages and a private input window, world- and dimension-specific named markers, a stopwatch, hold-to-zoom, snap perspective, third-person riding, numeric tab ping, target information, light levels, saturation and player model HUD. It also supports a terrain minimap using Horizon’s tile cache, a world clock and keyboard/mouse drop protection for selected hotbar slots. Players can save dated Vanilla PvP rankings by username from the MCTiers public API and show them next to matching Minecraft UUIDs in the tab list. Its Hypixel location command asks the connected server for its own location report. Both the player model and game-party bridge are opt-in.

The Friends panel supports nicknames, persistent contact lists, requests, blocking, online presence, opt-in search, direct messages and party invitations on a self-hosted directory. The operator supplies a TLS endpoint for clients on different machines. The native Mods tab can import local Horizon packages while the game is closed.

Linux packaging includes the dedicated server supervisor, the self-hostable friend relay and the party transport helper. A relay on a separate machine is required for relay-only hosting. An approved application client ID belonging to Helium is required for a new Microsoft sign-in. The previous FPS measurements describe the existing game binary. This change has no new runtime tests or FPS measurements.

Feather's [published feature list](https://feathermc.com/) and [server mod API catalogue](https://docs.feathermc.com/server-api/mods/) were used as references. The 43 switches are Helium settings, not a count of matching Feather mods. Open parity gaps include a publicly operated Helium network, Feather’s server plugin protocol and additional network-specific and visual mods. Linux runtime verification of the new features is pending.

### Feature coverage

| Area | Included in this Linux build | Remaining limits |
| --- | --- | --- |
| Multiplayer and social | Minecraft server browser, friend world sharing, dedicated hosting, Helium contact directory, party text and voice, optional proximity voice within 32 blocks | Public directory and relay need an operator. Nearby voice requires two consenting members of the same party whose games can see each other's profiles. |
| Mods and packs | Native Horizon Mods tab, local package import, Modrinth browser, Java instances for Java loaders, resource packs | The default upstream Horizon registry returned HTTP 404 during source review. Local package import is available independently. |
| HUD and PvP | Movable HUD, three layouts, FPS and frame times, CPS and keystrokes, armour, effects, hit distance, combo, clock, held items, chat tools, minimap, waypoint markers and searchable bindings | Individual Feather mod settings and specialized server integrations have partial coverage. |
| Cosmetics | Skin library with classic/slim previews, account skin uploads, Horizon’s existing Wardrobe, emote and cosmetic support | A public Helium catalogue, entitlements and checkout service are pending. |
| Replay and media | In-game recording, replay camera and FFmpeg video export; launcher’s screenshot library | Replay exports are silent H.264. This feature build has had no new runtime verification. |
| Servers and worlds | Native server supervisor and relay, world backup from the launcher's Worlds page | Operators configure public endpoints. The Feather server plugin handshake and controls are pending. |

## Native Linux launcher

The Helium entry point now uses Horizon’s existing Rust launcher in `launcher/`. Its default instance targets the bundled Helium runtime and shares the existing game folder. The title bar, splash screen, instance icon and Linux application menu use Helium branding. The Linux archive now includes the compiled GPUI launcher (Cargo dev profile, debug symbols disabled) alongside the optimized game. The FFmpeg export interface opens with `./helium-launcher --replays`. The December 1–2 results below cover the earlier release. No launcher tests or FPS benchmarks were run for this change.

The local Linux build runs Horizon’s official Rust game executable for Minecraft Java Edition 26.3. From this directory, run `./helium-launcher` to open the local launcher, or `./target/local-linux/play` to start the game directly. It reads this checkout’s prepared resources and stores the player’s world and settings in `$XDG_DATA_HOME/horizon-rust/game`, defaulting to `~/.local/share/horizon-rust/game`. The Linux release uses Cargo’s optimized fast profile for the complete native client, gameplay, renderer and dependencies. The build used one Cargo job with a 2 GiB host memory limit. Its linked Horizon integrations include friends, the official server list and Discord presence.

## Changes in this build

The terrain renderer reuses index-range storage between frames, skips sorting already ordered page runs, and avoids rescanning index-source boundaries. The PvP HUD now has three saved arrangements, a frame-time graph and a session timer. Holding Shift while dragging allows fine placement. The PvP preset can use the built-in FPS and keystroke/CPS displays when their native mods are unavailable. See [PvP and HUD settings](docs/pvp.md).

## Verification

- Built the game and official executable on Linux. The resource preparation check passed using the machine’s local game files and asset store.
- Opened a disposable copy of an existing world on Intel HD Graphics 520 using Vulkan and Mesa 25.0.7. The window presented frames at 1000 × 625. The recorded run ended with 49 chunks, 358 meshed sections, 24 frames and no reported error. Audio was disabled for this test.
- Compared 5,120 generated draw plans with the previous implementation and checked the terrain shader’s output on the GPU. Exercised preset activation and layout persistence against the compiled Rust settings library.
- The world test covered single-player startup and rendering. Live multiplayer, account sign-in, voice, third-party mod compatibility and full Feather/Lunar feature parity remain unverified.


## December 2 launcher and website

The Node.js launcher starts the native Linux game, prepares local game resources, and lists completed recordings for FFmpeg export. The performance, balanced and quality profiles use render distances of 4, 8 and 12 chunks. Performance sets the world resolution to 75% on each axis, leaving the UI at native resolution. Run the product website locally with `node helium/site/server.mjs`. Its Linux download comes from `helium/package-linux`. Both interfaces use the supplied Helium artwork.

The launcher started the actual client through its Play action. Its local API rejected an unauthenticated request. The Linux archive was extracted separately and its resource preparer, game and FFprobe executables started successfully. Website layout checks covered desktop and mobile widths.


## Replay and native build verification

The launcher’s Play action started the executable from a fresh extraction of the Linux download. The in-game home screen displayed the supplied Helium logo. The downloaded archive matched the local archive by SHA-256, and the game executable inside matched the one used for verification.

Studio saved a live recording with the initial terrain-load event. The launcher exported it and a compatibility fixture made by removing that event. Both exports in the December 2 package check decoded to 62 silent H.264 frames at 1280 × 720 with successive presentation timestamps 1/30 second apart. Inspection of the new recording’s first and last frames showed the camera turning across water toward the shoreline. See the [sample MP4](target/local-linux/replay-preview.mp4).

## December 1 baseline on Intel HD Graphics 520

With the launcher’s Performance preset active, the packaged game presented 809 frames in 30.20 seconds, averaging **26.8 FPS**. This was a stationary coastal view in a copy of an existing single-player world, after a 12-second warm-up. Vulkan used Mesa 25.0.7, a 1600 × 900 presentation surface and a 75% world resolution scale (1200 × 675). Render distance was four chunks. The end-of-run status reported 117 loaded chunks and 498 resident terrain sections. Audio was disabled and the user’s other applications stayed open. The result covers this scene. See the [frame counts and renderer settings](target/local-linux/hd520-performance.json).

## December 2 optimized Linux release

The Performance preset keeps the four-chunk render distance and 75% world scale. It uses mailbox presentation where supported and a 90 FPS render cap. A stationary player keeps that cap while the game is visible. Minimizing the window still throttles the game. The renderer uses CPU culling at this short draw distance. Linux frame pacing sleeps through the coarse part of the wait in one call.

The previous binary and preset averaged 27.5 FPS in a fresh 45-second baseline. Its 95th-percentile frame time was 51.6 ms. The optimized executable and final preset were tested twice in the same saved coastal world with the other desktop apps open. Each run used Vulkan on the Intel HD 520, a 1600 × 900 surface, 1200 × 675 world rendering, audio disabled, a 12-second warm-up and a 90-second measurement. One-second observations checked the playing screen, position (593, 71, −212), yaw 90° and pitch 16°.

| Run | Rendered frames | Average FPS | 1% low FPS | 99th-percentile frame time | Longest frame |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 8,100 | 90.00 | 87.01 | 11.35 ms | 13.54 ms |
| 2 | 8,099 | 89.98 | 83.79 | 11.40 ms | 30.87 ms |

One of 16,199 frame intervals exceeded 16.67 ms. The display reported 61 Hz. These measurements count the frames the client renders and submits while the compositor displays the latest available frame. They cover a stationary single-player scene. [Raw frame times, camera observations and package checksum](target/local-linux/hd520-frame-times.json).
