// Launcher-side directory client. A different random credential is kept for each operator.
import { createHash, randomBytes } from "node:crypto";
import { link, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import WebSocket from "ws";
import { playerName } from "./room.mjs";
import { readConnections } from "./connections.mjs";

import { network } from "./network.mjs";

async function profile(endpoint) {
  const dir = join(process.env.HORIZON_LAUNCHER_HOME, "helium-friend-keys");
  const file = join(dir, createHash("sha256").update(endpoint).digest("hex"));
  await mkdir(dir, { recursive: true, mode: 0o700 });
  try {
    return await readFile(file, "utf8");
  } catch (err) {
    if (err.code !== "ENOENT") throw err;
  }
  const key = randomBytes(32).toString("hex");
  const temp = file + "." + randomBytes(8).toString("hex");
  try {
    await writeFile(temp, key, { flag: "wx", mode: 0o600 });
    try {
      await link(temp, file);
    } catch (err) {
      if (err.code !== "EEXIST") throw err;
    }
    return await readFile(file, "utf8");
  } finally {
    await rm(temp, { force: true });
  }
}

export class Friends {
  constructor(emit,prove) {
    this.prove=prove;
    this.emit = emit;
    this.generation = 0;
  }
  async connect(nick, verified=false, attempt = 0) {
    clearTimeout(this.retry);
    const name = verified ? undefined : playerName(nick);
    const generation = ++this.generation;
    this.socket?.close();
    const { directory } = network(await readConnections());
    const key = verified ? undefined : await profile(directory);
    if (generation !== this.generation) return;
    const socket = new WebSocket(directory, {
      maxPayload: 384 * 1024,
      perMessageDeflate: false,
      handshakeTimeout: 8000,
    });
    this.socket = socket;
    let pending = verified;
    socket.on("open", () =>
      socket.send(JSON.stringify(verified?{action:"minecraftStart"}:{ action: "login", name, key })),
    );
    socket.on("message", async (data, binary) => {
      if (generation !== this.generation || binary) return;
      try {
        const m = JSON.parse(data);
        if(m.type==="minecraftChallenge" && pending){
          pending=false;
          if(!/^hefriend[a-f0-9]{32}$/.test(m.challenge))throw Error("Invalid friend challenge");
          try {
            const name=(await this.prove(m.challenge)).trim();
            if (socket.readyState===WebSocket.OPEN && generation===this.generation)socket.send(JSON.stringify({action:"minecraftFinish",name}));
          }catch {socket.close(1000,"Select a signed-in Minecraft account in the launcher and retry.");}
          return;
        }
        if (m.type === "contacts") attempt = 0;
        if (["contacts", "inbox", "direct", "history", "matches", "error"].includes(m.type))
          this.emit(m.type, { ...m });
      } catch {
        socket.terminate();
      }
    });
    socket.on("error", () => {
      if (generation === this.generation)
        this.emit("error", {
          note: "Could not connect to the friend directory.",
        });
    });
    socket.on("close", (code, reason) => {
      if (generation === this.generation && ![1000,1008].includes(code)) {
        this.retry = setTimeout(() => {
          if (this.generation === generation) this.connect(name, verified, attempt + 1).catch(e => this.emit("error", { note:e.message }));
        }, Math.min(30000, 1000 * 2 ** Math.min(attempt,5)));
      }
      if (generation === this.generation)
        this.emit("friendsClosed", {
          note: reason.toString() || "Friend directory disconnected.",
        });
    });
  }
  send(item) {
    if (this.socket?.readyState !== WebSocket.OPEN)
      throw Error("Connect to your friend directory first.");
    this.socket.send(JSON.stringify(item));
  }
  close() {
    clearTimeout(this.retry);
    this.generation++;
    this.socket?.terminate();
    this.socket = undefined;
  }
}
