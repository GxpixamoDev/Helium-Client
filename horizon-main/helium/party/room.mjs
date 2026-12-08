// One data connection per member. Only the party protocol enters the friends tunnel.
import { randomBytes } from "node:crypto";
import { spawn } from "node:child_process";
import { createConnection } from "node:net";
import { createInterface } from "node:readline";
import WebSocket, { WebSocketServer } from "ws";
import { GameLink } from "./game-link.mjs";

const open = WebSocket.OPEN;
const audioBytes = 1280; // 40 ms of signed mono PCM at 16 kHz
const profileId = /^[0-9a-f]{32}$/;
function hearingReport(value) {
  if (value === null) return null;
  if (
    !value ||
    typeof value.uuid !== "string" ||
    !profileId.test(value.uuid) ||
    !value.gains ||
    Array.isArray(value.gains) ||
    typeof value.gains !== "object"
  )
    throw Error("Invalid nearby voice profile");
  const gains = Object.entries(value.gains);
  if (
    gains.length > 9 ||
    gains.some(
      ([k, v]) =>
        !profileId.test(k) || !Number.isInteger(v) || v < 0 || v > 255,
    )
  )
    throw Error("Invalid nearby voice distances");
  return { uuid: value.uuid, gains: Object.fromEntries(gains) };
}
function send(socket, data) {
  if (socket.readyState !== open) return;
  if (socket.bufferedAmount > 65536) {
    if (typeof data === "string") socket.terminate();
    return;
  }
  socket.send(data);
}

export class Party {
  constructor(program, browser, env) {
    this.program = program;
    this.env = env;
    this.browser = browser;
    this.members = new Map();
    this.history = [];
    this.nextId = 0;
  }

  report(type, fields = {}) {
    send(this.browser, JSON.stringify({ type, ...fields }));
  }

  async connectGame(home) {
    if (!this.joined || this.closed) throw Error("Join a party first.");
    if (!this.link || this.link.closed) {
      this.creatingLink ??= GameLink.create(
        home,
        (text) => this.outgoing(text, false),
        (note) => this.report("error", { note }),
        (report) => {
          if (this.nearby) this.sendHearing(report);
        },
      ).finally(() => {
        this.creatingLink = undefined;
      });
      this.link = await this.creatingLink;
    }
    if (this.closed) {
      await this.link.close();
      return;
    }
    this.report("gameLink", { tag: this.link.tag });
  }

  setNearby(enabled) {
    if (
      !this.joined ||
      this.closed ||
      (enabled && (!this.link || this.link.closed))
    )
      throw Error("Connect the game to your party first.");
    if (typeof enabled !== "boolean") throw Error("Invalid voice mode.");
    this.nearby = enabled;
    this.setPeerProfiles(this.people || []);
    this.sendHearing(null);
    this.report("nearbyMode", { enabled });
  }
  setPeerProfiles(people) {
    this.people = people;
    this.link?.nearbyPeers(
      this.nearby
        ? people
            .filter(
              (p) =>
                p.id !== this.self &&
                typeof p.profile === "string" &&
                profileId.test(p.profile),
            )
            .slice(0, 8)
            .map((p) => p.profile)
            .sort()
        : null,
    );
  }
  sendHearing(snapshot) {
    if (this.closed) return;
    this.canSpeakUntil =
      snapshot && Object.values(snapshot.gains).some((v) => v > 0)
        ? performance.now() + 1800
        : 0;
    const data = { type: "nearby", enabled: this.nearby, snapshot };
    if (this.isHost) this.receiveHearing(0, data);
    else if (this.peer) send(this.peer, JSON.stringify(data));
  }
  receiveHearing(id, data) {
    if (typeof data.enabled !== "boolean") throw Error("Invalid voice mode");
    const member = this.members.get(id);
    const previous = member.hearing?.uuid;
    const newMode = member.nearby !== data.enabled;
    const hearing = data.enabled ? hearingReport(data.snapshot) : null;
    if (
      hearing &&
      [...this.members].some(
        ([other, m]) =>
          other !== id &&
          m.hearing?.uuid === hearing.uuid &&
          performance.now() - m.heardAt < 2200,
      )
    )
      throw Error("A nearby member already uses this Minecraft profile.");
    member.hearing = hearing;
    member.nearby = data.enabled;
    member.heardAt = performance.now();
    if (newMode || previous !== member.hearing?.uuid) this.roster();
  }

  listenHelper(args, onLine) {
    const child = spawn(this.program, args, {
      env: this.env,
      stdio: ["pipe", "pipe", "pipe"],
    });
    this.child = child;
    let reason = "";
    child.stderr.on("data", (data) => {
      reason = (reason + data).slice(-500);
    });
    child.stdin.on("error", () => {});
    const lines = createInterface({ input: child.stdout });
    lines.on("line", (line) => {
      if (this.closed) return;
      try {
        onLine(JSON.parse(line));
      } catch (e) {
        this.end(e.message);
      }
    });
    child.on("error", (e) => this.end(e.message));
    child.on("close", () =>
      this.end(reason.trim() || "Party connection closed."),
    );
    return child;
  }

  async host(name) {
    this.isHost = true;
    this.self = 0;
    const secret = randomBytes(24).toString("hex");
    this.members.set(0, { name });
    this.hub = new WebSocketServer({
      host: "127.0.0.1",
      port: 0,
      maxPayload: 4096,
      perMessageDeflate: false,
      verifyClient: ({ req }) =>
        !req.headers.origin &&
        req.headers.authorization === "Bearer " + secret &&
        req.headers["sec-websocket-protocol"] === "helium-party-v1",
    });
    this.hub.on("error", (e) => this.end(e.message));
    this.hub.on("connection", (socket) => this.accept(socket));
    this.hub.on("listening", () => {
      if (this.closed) return;
      this.joined = true;
      this.report("joined", { id: 0 });
      this.roster();
      this.listenHelper(["host", String(this.hub.address().port)], (state) =>
        this.report("invite", {
          code: state.invite ? state.invite + "." + secret : "",
          note: state.problem || state.summary,
        }),
      );
    });
  }

  accept(socket) {
    if (this.closed || this.hub.clients.size > 8) return socket.terminate();
    let id;
    const timeout = setTimeout(() => socket.terminate(), 8000);
    let count = 0,
      start = Date.now();
    socket.on("error", () => socket.terminate());
    socket.on("message", (data, binary) => {
      try {
        if (Date.now() - start >= 1000) {
          start = Date.now();
          count = 0;
        }
        if (++count > 80) throw Error("Too many packets");
        if (id === undefined) {
          if (binary) throw Error("Expected a name");
          const hello = JSON.parse(data);
          const name = playerName(hello.name);
          if (
            hello.type !== "hello" ||
            [...this.members.values()].some(
              (m) => m.name.toLowerCase() === name.toLowerCase(),
            )
          )
            throw Error("Choose a different party name");
          clearTimeout(timeout);
          if (this.nextId >= 65535) throw Error("Create a new party");
          id = ++this.nextId;
          this.members.set(id, { name, socket });
          send(socket, JSON.stringify({ type: "joined", id }));
          this.roster();
          for (const event of this.history) send(socket, event);
        } else if (binary) {
          this.audio(id, data);
        } else {
          const item = JSON.parse(data);
          if (item.type === "nearby") this.receiveHearing(id, item);
          else if (item.type === "text") this.chat(id, item.text);
          else throw Error("Unknown party message");
        }
      } catch (e) {
        socket.close(1008, e.message.slice(0, 80));
      }
    });
    socket.on("close", () => {
      clearTimeout(timeout);
      if (this.members.delete(id) && !this.closed) this.roster();
    });
  }

  join(name, { code, secret }) {
    const child = this.listenHelper(["join"], ({ port, token }) => {
      const socket = new WebSocket(
        "ws://127.0.0.1:" + port,
        "helium-party-v1",
        {
          maxPayload: 8192,
          perMessageDeflate: false,
          handshakeTimeout: 8000,
          headers: { Authorization: "Bearer " + secret },
          createConnection: () => {
            const stream = createConnection(port, "127.0.0.1");
            stream.write(Buffer.from(token));
            return stream;
          },
        },
      );
      this.peer = socket;
      socket.on("open", () =>
        send(socket, JSON.stringify({ type: "hello", name })),
      );
      socket.on("message", (data, binary) => {
        if (
          binary &&
          (data.length === audioBytes + 2 || data.length === audioBytes + 3)
        ) {
          if (Boolean(this.nearby) === (data.length === audioBytes + 3))
            send(this.browser, data);
        }
        if (!binary) {
          try {
            const event = JSON.parse(data);
            if (event.type === "joined") {
              this.joined = true;
              this.self = event.id;
            }
            if (event.type === "roster")
              this.setPeerProfiles(event.people.slice(0, 9));
            if (event.type === "text")
              this.link?.append(event.name, event.text);
            if (["joined", "roster", "text"].includes(event.type))
              send(this.browser, JSON.stringify(event));
          } catch {
            socket.terminate();
          }
        }
      });
      socket.on("error", (e) => this.end(e.message));
      socket.on("close", (_, why) =>
        this.end(why.toString() || "The host closed the connection."),
      );
    });
    child.stdin.end(code + "\n");
  }

  broadcast(data, except) {
    for (const [id, member] of this.members) {
      if (id !== except) send(member.socket || this.browser, data);
    }
  }
  moderate(id, action) {
    const member = this.members.get(id);
    if (!this.isHost || !member?.socket || !Number.isInteger(id))
      throw Error("Choose a guest in the party you host.");
    if (action === "remove") {
      member.silenced = true;
      member.socket.close(1008, "Removed by the party host.");
      return;
    }
    if (action !== "mute" && action !== "unmute")
      throw Error("Unknown party control.");
    member.silenced = action === "mute";
    this.roster();
  }
  roster() {
    const people = [...this.members].map(
      ([id, { name, silenced, hearing, nearby }]) => ({
        id,
        name,
        silenced: Boolean(silenced),
        nearby: Boolean(nearby),
        profile: hearing?.uuid,
      }),
    );
    this.setPeerProfiles(people);
    this.broadcast(JSON.stringify({ type: "roster", people }));
  }
  chat(id, text) {
    if (typeof text !== "string" || !text.trim() || text.length > 500)
      throw Error("Use 1–500 characters.");
    const name = this.members.get(id).name;
    this.link?.append(name, text);
    const event = JSON.stringify({ type: "text", name, text: text.trim() });
    this.history.push(event);
    if (this.history.length > 50) this.history.shift();
    this.broadcast(event);
  }
  audio(id, data) {
    const speaker = this.members.get(id);
    if (!speaker || speaker.silenced) return;
    if (data.length !== audioBytes) throw Error("Invalid voice frame");
    const frame = Buffer.allocUnsafe(2 + audioBytes);
    frame.writeUInt16LE(id);
    data.copy(frame, 2);
    const now = performance.now();
    for (const [other, listener] of this.members) {
      if (other === id) continue;
      const socket = listener.socket || this.browser;
      if (!speaker.nearby && !listener.nearby) {
        send(socket, frame);
        continue;
      }
      if (
        !speaker.nearby ||
        !listener.nearby ||
        !speaker.hearing ||
        !listener.hearing ||
        now - speaker.heardAt > 2200 ||
        now - listener.heardAt > 2200 ||
        speaker.hearing.uuid === listener.hearing.uuid
      )
        continue;
      const gain = Math.min(
        speaker.hearing.gains[listener.hearing.uuid] ?? 0,
        listener.hearing.gains[speaker.hearing.uuid] ?? 0,
      );
      if (gain) send(socket, Buffer.concat([frame, Buffer.from([gain])]));
    }
  }
  outgoing(data, binary) {
    if (binary && this.nearby && !(performance.now() < this.canSpeakUntil))
      return;
    if (this.isHost) {
      if (binary) this.audio(0, data);
      else this.chat(0, data);
    } else if (this.peer?.readyState === open) {
      send(
        this.peer,
        binary ? data : JSON.stringify({ type: "text", text: data }),
      );
    }
  }
  end(note = "Left party.") {
    if (this.closed) return;
    this.closed = true;
    this.link?.close().catch((e) => this.report("error", { note: e.message }));
    if (this.hub) {
      for (const socket of this.hub.clients) socket.terminate();
      this.hub.close();
    }
    this.peer?.terminate();
    if (this.isHost) this.child?.stdin.end();
    else this.child?.kill();
    this.report("ended", { note });
  }
}

export function playerName(name) {
  if (typeof name !== "string" || !/^[\p{L}\p{N}_ -]{1,24}$/u.test(name.trim()))
    throw Error(
      "Enter a party name of 1–24 letters, numbers, spaces, dashes or underscores.",
    );
  return name.trim();
}

export function parseInvite(value) {
  const match =
    typeof value === "string" &&
    /^([a-z0-9 -]{4,1024})\.([0-9a-f]{48})$/i.exec(value.trim());
  if (!match) throw Error("Paste the complete Helium party invite.");
  return { code: match[1], secret: match[2].toLowerCase() };
}
