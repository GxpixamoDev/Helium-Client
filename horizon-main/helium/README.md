# Helium for Linux

Run `./helium-launcher` from the extracted folder to open Helium’s edition of Horizon’s native Rust launcher. Choose the Helium instance and press **Play**. It uses the optimized Linux executable bundled with the launcher. This build requires a Vulkan driver, ALSA, libudev and the Debian 13 FFmpeg 7 shared libraries. Node.js 20 or later is used for first-run graphics defaults and the launcher’s local browser tools.

## First launch

Use the native launcher's account and resource setup for Minecraft Java Edition 26.3. Preparing fresh game resources requires Java 25 and a Minecraft Java Edition account with ownership. A source checkout reuses its prepared files. Set `HORIZON_RESOURCES` to use another prepared resource directory. The default instance uses your existing game folder at `~/.local/share/horizon-rust/game`, or `HELIUM_GAME_DIR` when set. Launcher settings use `$XDG_DATA_HOME/helium-launcher`, defaulting to `~/.local/share/helium-launcher`. A fresh game folder starts with the four-chunk Performance preset, 75% world resolution and a 90 FPS cap.

## Client mods, party and skins

In the native launcher's glass layout, open the Helium instance's folder menu. **Client mods** searches the native settings including toggle sprint, keystrokes, CPS, frame times, armour durability, crosshair and hit colour. Close the game to change them here. In a world, use **Options → Horizon Settings → PvP & HUD → Edit HUD** to drag and scale individual widgets. In the glass launcher's instance **Mods** tab, choose **Import .hmod** to install a local package. Import checks the package and keeps any existing mod with the same ID. Enable or build it from the native Mods tab using the normal Horizon workflow. The online Horizon registry is an alternative when available. Forge and Fabric jars need a Java instance with a compatible loader and Minecraft version.

**Party chat** opens a local browser panel. Choose a nickname and **Create party**, then share the invite with friends who have Helium. They can paste it into **Join with code** while playing on a different Minecraft server. Use **Enable microphone** to start transmitting, **Mute microphone** to stop capture, or **Mute speakers** to silence incoming audio. Set each guest’s playback volume in Members. The host can mute a guest for the room or remove them. Up to eight guests can join. The last 50 messages are shared with new members and stay in the host process until the party closes. Direct invites contain host addresses. For relay-only parties, set `HORIZON_RELAY_URL=host:port` and `HORIZON_FRIENDS_PATH=relay` before starting the launcher.

With **Helium Companion** enabled under **Options → Mods**, choose **Connect game** in the party. Type the short local command the panel displays. Incoming messages appear in your local chat. Use `/helium_chat` to write in the private party window, then press Enter to send. The native Controls screen also lets you bind a key to this window. Type `/helium_party off` to disconnect the game. Closing the party removes its local mailbox.

After connecting the game, each player can select **Nearby voice** in Party chat and turn their microphone back on. Audio is full volume within four blocks and fades out at 32 blocks. Both games must see the other Minecraft player in their current level and both party members must opt in. The game shares its profile ID and volume levels through the party connection. Coordinates stay on the client. Changing voice mode switches the microphone off. Other members using ordinary party voice can still talk across servers.

**Skin library** imports 64×64 and legacy 64×32 PNGs. Choose Classic or Slim, save the skin, preview the front and back, and use **Wear on account** to upload it to the Minecraft account named on the page. New sign-ins require Helium’s own approved Microsoft public client ID in `HORIZON_MSA_CLIENT_ID`. No Microsoft token is sent to the browser.

The **Connections** tab saves your relay address, connection mode and public Microsoft application ID for future launches. Direct and automatic modes work without a configured relay when the host is reachable. Relay-only hosting requires a running relay. Restart the native launcher after changing settings used by the game. Go offline and online again to change friend directories.

**Friends** connects to `network.client.playhelium.click` by default. Connect with a nickname or choose **Use my signed-in Minecraft account** for a verified friend code that follows you across devices. Share your code or opt into name discovery. Mutual friends can message while the recipient is offline. Open a friend's Messages to load the latest 80 messages. The server remembers read positions. Removing or blocking the friend clears the conversation. Party invitations require both players online.

**Wardrobe → Shop** in Horizon’s launcher previews Helium cosmetics and grants the free starter set to a verified Minecraft account. Equip the Orbit visor, backpack and badge in Wardrobe, or play the wave from the game's emote wheel. The public catalogue is served at `/shop` on the network host. Paid items and gifts require a configured merchant and catalogue. See [network hosting and checkout](network/README.md) for DNS, TLS, data storage and merchant settings.

Client mods adds display and gameplay options for compact health, armour points, inventory themes, advancement requirements, targeted TNT and mob health, dropped-item physics, mouse motion, jump timing, memory usage and server tick estimates. Compact health draws large health pools on one row and reports actual HP. The TNT timer shows the fuse for the targeted entity within reach. Item expiry flashing uses single-player age. **Options → Mods → Helium Companion** includes inventory and totem counts, container tooltips, tracker distances from the server's locator, mount speed and a thunder/explosion volume filter. Under **Video Settings → Shaders**, select **Helium-Optics** to adjust saturation and camera motion blur. Motion blur defaults to zero. Backups remain available in the launcher's Worlds tab.

Each tool can also be opened with `./helium-launcher --client-mods`, `--party`, `--friends`, `--skins` or `--connections`. Closing its browser tab disconnects the party and releases the microphone.

## In-game Helium Companion

The release installs the optional Rust mod for the default Helium instance. Enable **Helium Companion** under **Options → Mods** and apply the change when the game prompts you. Its **Config** page controls target information, light levels, compass, world clock, saturation, player model, tab ping, recipe and tutorial notifications, mount perspective, zoom strength and the last-death marker. The optional terrain minimap uses Horizon’s cached chunk tiles. Adjust its size, scale, corner, rotation and shape in the mod’s Config page. The player model and minimap are off by default. Under **Client mods → Vanilla PvP tiers**, look up a Minecraft username to save its Vanilla ranking and lookup date from MCTiers. Enable **Show saved Vanilla PvP tiers in tab** in Helium Companion to display matching UUIDs. Refresh a saved ranking by looking it up again. The game reads the saved entries locally. [MCTiers public API](https://mctiers.net/docs/v2)

| Control | Effect |
| --- | --- |
| Hold Z | Smooth zoom. Rebind it in Controls. |
| Controls → Helium Companion | Bind hold-to-snap perspective, private chat and the stopwatch. |
| `/helium_waypoint set Home` | Save a named marker at your position. A world or direct server address can hold 32 per dimension. |
| `/helium_waypoint list`, `/helium_waypoint clear Home` | List or remove the current dimension's markers. |
| `/helium_timer start`, `pause`, `reset` | Start, pause or reset the on-screen stopwatch. |
| `/helium_quick 1 Good game!` | Save one of three chat or slash-command shortcuts. Bind its key in Controls to send it to the current server. Omit the message to clear the slot. |
| `/helium_keys` | Search vanilla, Horizon and installed mod bindings by action, category, mod or key. |
| `/helium_lock 1` | Protect or unlock hotbar slot 1 against the keyboard or mouse drop binding in the world. Use slots 1–9, `all`, `none` or `list`. Inventory-screen and controller drops are separate actions. |
| `/helium_location` | Request Hypixel's current game, mode, map and server from its own `/locraw` command. Requires a direct connection to Hypixel. |

## Hosting

On the launcher's **Servers** page, choose the prepared Helium version when setting up a local dedicated server. The server supervisor is bundled. In single-player use the pause menu's **Play with Friends** to share a world.

To keep a **dedicated server** behind a relay, run the included `target/local-linux/horizon-relay` on a separate internet-reachable machine and allow incoming TCP on its port (7000 by default). Start your Minecraft server on the host's loopback address, port 25565, with online mode enabled. On the host, run `HORIZON_RELAY_URL=relay.example.org:7000 ./helium-launcher --share-server`, substituting the relay's real address. Guests enter the same relay address and the short code in **Join a friend**. Press Enter in the host terminal to stop sharing. The Linux archive includes the software to operate a relay. No publicly operated Helium relay is configured.

## Replay export

Record in a world using `/studio record start` and `/studio record stop`. In the native launcher’s glass layout, choose **Replay Studio** from the Helium instance’s folder menu. You can also open it with `./helium-launcher --replays`. It lists finalized .mcpr files under the game folder’s recordings directory. Close the game, select a recording, resolution and frame rate, then choose Export MP4. The client records the initial terrain-load event and supports older Studio snapshots that omit it. During export it waits for available terrain meshes and GPU uploads before capture. An isolated offscreen Rust client drives replay time and sends ordered RGB frames to FFmpeg. FFprobe decodes and checks the finished stream before the launcher publishes it under exports. The Game audio option mixes the replay at 48 kHz stereo and muxes AAC with the H.264 video. Clearing it produces a video-only MP4. Each submitted frame advances the audio sample clock. The mix reflects game sounds available during replay, including the selected resource pack and volume settings. Desktop sound, party voice and microphone input are outside the game mix. A failed job leaves diagnostics in helium-render.log and can be retried. Close Replay Studio stops the local export service.

## Source checkout

Start the website with `node helium/site/server.mjs` (localhost port 4173). Set PORT and HOST to change its listener. Run helium/build-linux with the normal Horizon build prerequisites to build the complete Rust runtime with the optimized Cargo fast profile. A source archive without Git needs HORIZON_GAME_BUILD_ID as documented by Horizon. The build installs the game binary under target/local-linux. Place horizon-prepare and compatible FFmpeg/FFprobe binaries alongside it as in this checkout. Build the native launcher with `./helium/build-launcher-linux`. Build the server, relay and party helper with `./helium/build-hosting-linux`. Build the optional in-game mod and its shared WebAssembly standard library using `./helium/build-companion-linux`. In a source checkout run `npm ci --prefix helium/party` to install the locked WebSocket dependency. Run `./helium/package-linux` to generate the site download.

The bundled FFmpeg and FFprobe binaries come from Debian’s ffmpeg source package 7:7.1.5-0+deb13u1. The package copyright file accompanies them. The corresponding Debian source is available from https://deb.debian.org/debian/pool/main/f/ffmpeg/ and Debian Snapshot. Game assets, accounts and saves are excluded from the download.
