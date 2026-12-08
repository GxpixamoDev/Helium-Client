# Helium network

The launcher uses `wss://network.client.playhelium.click/friends` for contacts and `https://network.client.playhelium.click` for the Wardrobe. The website on the apex and www can stay on Vercel. The service requires one long-running Node process and persistent disk. Run a single writer against each data directory.

## Host the service

Point an A or AAAA record for `network.client.playhelium.click` at the service host. On Linux, from this directory, run `docker compose up -d --build`. The container listens on the host's loopback port 7010. Import this directory's Caddyfile into the host's Caddy configuration and reload Caddy. It terminates HTTPS, forwards WebSocket upgrades, and overwrites the client IP header. The Compose volume named `accounts` holds contacts, chat, equipped items and order records. Keep the volume when updating. Take a backup with the service stopped for a consistent snapshot.

Alternatively, install the locked Node dependencies with `npm ci --omit=dev --prefix ../party`, set `HELIUM_DIRECTORY_DATA` to a persistent folder owned by the service user, and run `node ../party/directory.mjs` under a process supervisor. With the full launcher bundle, `./helium-launcher --network-server` runs the same service. It binds to 127.0.0.1:7010 by default. Only enable `HELIUM_TRUST_LOOPBACK_PROXY=1` when the local reverse proxy overwrites X-Real-IP. The public shop is at `/shop`; the service identity and protocol version are at `/health`.

For a local installation of the full bundle, start the network server, then use `HELIUM_NETWORK_ORIGIN=http://127.0.0.1:7010 ./helium-launcher` in a second terminal. A saved directory in Connections overrides the friends endpoint. `HORIZON_COSMETICS_API` overrides only Wardrobe. Two machines need the same service for shared contacts and cosmetics.

## Friends and game accounts

A nickname has a device-specific credential held by the launcher. Choosing the Minecraft account option asks Mojang to verify the selected signed-in profile. Verified profiles use their Minecraft UUID across devices. Nickname and verified-account contact lists are separate. Players can connect by code or use opt-in name discovery. Only mutual contacts can exchange messages or invites. The server retains the newest 80 messages per conversation and the read position. Removing or blocking a contact clears the conversation. Party invites are delivered live. The operator can read stored direct messages. Party audio and party chat use Horizon's encrypted tunnel.

Wardrobe uses Minecraft session verification for claims, visibility and equipment. Each free starter set includes the Orbit visor and backpack, Helium badge and wave emote. A published catalogue entry identifies its model and texture by SHA-256. Player preferences and grants persist on the server.

## Paid items

The starter catalogue works without a merchant. To add paid items, use a Paddle Billing account with an approved default payment link on your shop domain. Supply the server process with `PADDLE_API_KEY`, `PADDLE_CLIENT_TOKEN`, `PADDLE_WEBHOOK_SECRET` and `HELIUM_STORE_OFFERS`. Use `PADDLE_ENVIRONMENT=sandbox` for matching sandbox credentials. Keep private values out of the launcher, website bundle, and Git. In Compose, use an operator-owned override to inject environment values and mount model and offer files read-only. Set the webhook destination to `https://network.client.playhelium.click/v1/web/webhook` for transaction.completed, adjustment.created and adjustment.updated.

The offers file has a top-level `currency` and an `items` array. Each item has a unique `id`, public `name`, a `file` path to its Horizon cosmetic JSON relative to the offers file, a Paddle `price_id` and an integer `amount` in minor units. Use a two-decimal currency supported by the launcher. The ID in the model must match the offer. Each item needs its own one-time price in the catalogue currency. The server checks the price on the provider's transaction and grants cosmetics only on a signed completion. Full refunds and chargebacks revoke the affected entitlement. Partial refunds appear in purchase history. Gift checkout uses the recipient's Minecraft name.
