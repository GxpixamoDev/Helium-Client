import http from "node:http";
import { spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";
import { WebSocketServer } from "ws";
import { Party, playerName, parseInvite } from "./room.mjs";
import { tiers, fetchTier, forgetTier } from "./tiers.mjs";
import { Friends } from "./friends.mjs";
import { Skins } from "./skins.mjs";
import {
  readConnections,
  saveConnections,
  connectionEnv,
} from "./connections.mjs";

const dir = dirname(fileURLToPath(import.meta.url));
const bin = resolve(dir, "../../target/local-linux");
const skins = new Skins(
  process.env.HORIZON_LAUNCHER_HOME,
  resolve(bin, "helium-launcher-native"),
);
const token = randomBytes(32).toString("hex");
const files = new Map([
  ["/", ["index.html", "text/html"]],
  ["/contacts.js", ["contacts.js", "text/javascript"]],
  ["/app.js", ["app.js", "text/javascript"]],
  ["/preview.js", ["preview.js", "text/javascript"]],
  ["/audio.js", ["audio.js", "text/javascript"]],
  ["/microphone.js", ["microphone.js", "text/javascript"]],
  ["/style.css", ["style.css", "text/css"]],
  ["/logo.png", ["../brand/mark-256.png", "image/png"]],
]);
let origin, browser;
const server = http.createServer(async (req, res) => {
  const asset = files.get(req.url);
  if (
    req.headers.host !== new URL(origin).host ||
    req.method !== "GET" ||
    !asset
  ) {
    res.writeHead(404).end();
    return;
  }
  try {
    const contents = await readFile(resolve(dir, asset[0]));
    res
      .writeHead(200, {
        "Content-Type": asset[1],
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Content-Security-Policy":
          "default-src 'self'; img-src 'self' data:; connect-src 'self' " +
          origin.replace("http:", "ws:") +
          "; object-src 'none'; frame-ancestors 'none'; base-uri 'none'",
      })
      .end(contents);
  } catch {
    res.writeHead(500).end();
  }
});
const local = new WebSocketServer({
  noServer: true,
  maxPayload: 96 * 1024,
  perMessageDeflate: false,
});
server.on("upgrade", (req, socket, head) => {
  if (
    req.url !== "/control" ||
    req.headers.origin !== origin ||
    req.headers.host !== new URL(origin).host ||
    req.headers["sec-websocket-protocol"] !== token ||
    browser
  )
    return socket.destroy();
  local.handleUpgrade(req, socket, head, (ws) => local.emit("connection", ws));
});
let idle = setTimeout(() => server.close(), 120000);
local.on("connection", (ws) => {
  browser = ws;
  clearTimeout(idle);
  let party,
    starting = false,
    busy = false;
  const emit = (type, fields = {}) => {
    if (ws.readyState === 1) ws.send(JSON.stringify({ type, ...fields }));
  };
  const friends = new Friends(emit, id=>skins.command(["--helium-friend-proof",id]));
  ws.on("error", () => ws.terminate());
  ws.on("close", () => {
    party?.end();
    friends.close();
    browser = undefined;
    idle = setTimeout(() => server.close(), 5000);
  });
  ws.on("message", async (data, binary) => {
    try {
      if (binary) {
        if (data.length === 1280 && !party?.closed) party?.outgoing(data, true);
        return;
      }
      const item = JSON.parse(data);
      switch (item.type) {
        case "host":
        case "join": {
          if (starting || (party && !party.closed))
            throw Error("Leave the current party first.");
          const name = playerName(item.name);
          const invite =
            item.type === "join" ? parseInvite(item.code) : undefined;
          starting = true;
          try {
            const env = await connectionEnv();
            if (ws.readyState !== 1) break;
            party = new Party(resolve(bin, "helium-party-link"), ws, env);
          } finally {
            starting = false;
          }
          if (item.type === "host") await party.host(name);
          else party.join(name, invite);
          break;
        }
        case "friendsConnect":
          await friends.connect(item.name,item.verified===true);
          break;
        case "friendsClose":
          friends.close();
          emit("friendsClosed", { note: "You are offline." });
          break;
        case "friendAction":
          friends.send(item.data);
          break;
        case "connectGame":
          await party?.connectGame(process.env.HELIUM_GAME_DIR);
          break;
        case "nearbyMode":
          party?.setNearby(item.enabled);
          break;
        case "text":
          if (!party?.closed) party?.outgoing(item.text, false);
          break;
        case "moderate":
          party?.moderate(item.id, item.action);
          break;
        case "leave":
          party?.end();
          break;
        case "features":
        case "toggle": {
          if (item.type === "toggle") {
            if (
              typeof item.key !== "string" ||
              typeof item.enabled !== "boolean"
            )
              throw Error("Invalid switch.");
            await skins.command([
              "--helium-feature-set",
              item.key,
              String(item.enabled),
            ]);
          }
          emit("features", {
            items: JSON.parse(await skins.command(["--helium-feature-list"])),
          });
          break;
        }
        case "tierList":
        case "tierLookup":
        case "tierRemove":
          if (item.type === "tierLookup") await fetchTier(item.name);
          if (item.type === "tierRemove") await forgetTier(item.id);
          emit("tiers", { items: await tiers() });
          break;
        case "connections":
          emit("connections", { value: await readConnections() });
          break;
        case "saveConnections":
          emit("connections", { value: await saveConnections(item.value) });
          emit("notice", {
            note: "Connections saved. Restart the native launcher to use these settings for the game or sign-in.",
          });
          break;
        case "list":
          emit("skins", { items: await skins.list() });
          break;
        case "account":
          emit("account", { account: await skins.account() });
          break;
        case "preview":
          emit("preview", { id: item.id, skin: await skins.read(item.id) });
          break;
        case "save":
        case "remove":
        case "wear":
          if (busy) throw Error("A skin change is still in progress.");
          busy = true;
          try {
            if (item.type === "wear") {
              await skins.apply(item.id, item.uuid);
              emit("notice", { note: "Minecraft accepted the new skin." });
            } else {
              if (item.type === "save") await skins.save(item);
              else await skins.remove(item.id);
              emit("skins", { items: await skins.list() });
            }
          } finally {
            busy = false;
          }
          break;
        default:
          throw Error("Unknown action");
      }
    } catch (e) {
      emit("error", { note: e.message });
    }
  });
});
server.listen(0, "127.0.0.1", () => {
  origin = "http://127.0.0.1:" + server.address().port;
  const page = process.argv.includes("--connections")
    ? "connections"
    : process.argv.includes("--friends")
      ? "friends"
      : process.argv.includes("--client-mods")
        ? "features"
        : process.argv.includes("--skins")
          ? "skins"
          : "party";
  const url = origin + "/#" + page + "/" + token;
  console.log(url);
  if (!process.argv.includes("--no-browser"))
    spawn("xdg-open", [url], { stdio: "ignore" }).on("error", () =>
      console.error("Open the local URL above."),
    );
});
