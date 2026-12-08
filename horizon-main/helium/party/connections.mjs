import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";
import { join } from "node:path";

const home = process.env.HORIZON_LAUNCHER_HOME;
const file = join(home, "helium-connections.json");
const fields = {
  relay: "HORIZON_RELAY_URL",
  mode: "HORIZON_FRIENDS_PATH",
  client: "HORIZON_MSA_CLIENT_ID",
};

function normalize(input) {
  const relay = String(input.relay ?? "").trim();
  if (relay) {
    const match = /^(\[[a-f0-9:]+\]|[A-Za-z0-9.-]+):(\d{1,5})$/i.exec(relay);
    if (!match || Number(match[2]) < 1 || Number(match[2]) > 65535)
      throw Error("Enter the relay as host:port.");
  }
  const mode = input.mode || "auto";
  if (!["auto", "direct", "relay"].includes(mode))
    throw Error("Choose a connection mode.");
  const client = String(input.client ?? "").trim();
  if (client && !/^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(client))
    throw Error("Enter the public Microsoft application ID as a UUID.");
  let directory = String(input.directory ?? "").trim();
  if (directory) {
    let url;
    try {
      url = new URL(directory);
    } catch {
      throw Error("Enter a WebSocket URL for the friend directory.");
    }
    const loopback = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
    if (
      (url.protocol !== "wss:" && !(loopback && url.protocol === "ws:")) ||
      url.username ||
      url.password ||
      url.search ||
      url.hash
    )
      throw Error(
        "Use wss:// for a remote friend directory or ws:// on loopback.",
      );
    if (url.pathname === "/") url.pathname = "/friends";
    directory = url.href;
  }
  return { relay, mode, client, directory };
}

export async function readConnections() {
  try {
    return normalize(JSON.parse(await readFile(file, "utf8")));
  } catch (err) {
    if (err.code === "ENOENT") return normalize({});
    throw err;
  }
}
export async function saveConnections(input) {
  const value = normalize(input);
  if (value.mode === "relay" && !value.relay && !process.env.HORIZON_RELAY_URL)
    throw Error("Relay-only mode needs a relay address.");
  await mkdir(home, { recursive: true, mode: 0o700 });
  const temp = file + "." + randomUUID();
  try {
    await writeFile(temp, JSON.stringify(value), { flag: "wx", mode: 0o600 });
    await rename(temp, file);
  } finally {
    await rm(temp, { force: true });
  }
  return value;
}

export async function connectionEnv() {
  const saved = await readConnections();
  const env = { ...process.env };
  for (const [key, name] of Object.entries(fields))
    if (!env[name] && saved[key]) env[name] = saved[key];
  return env;
}
