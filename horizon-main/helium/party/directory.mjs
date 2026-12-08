// Shared Wardrobe API and friends WebSocket. TLS may terminate at a reverse proxy.
import { createServer } from "node:http";
import { isIP } from "node:net";
import { openStore, joinedProfile } from "./store.mjs";
import { createHash, randomUUID, randomBytes } from "node:crypto";
import {
  mkdirSync,
  readFileSync,
  writeFileSync,
  renameSync,
  rmSync,
} from "node:fs";
import { join } from "node:path";
import { homedir } from "node:os";
import { WebSocketServer, WebSocket } from "ws";
import { parseInvite, playerName } from "./room.mjs";

const data =
  process.env.HELIUM_DIRECTORY_DATA ||
  join(
    process.env.XDG_DATA_HOME || join(homedir(), ".local/share"),
    "helium-friend-directory",
  );
mkdirSync(data, { recursive: true, mode: 0o700 });
const file = join(data, "contacts.json");
let records = {};
try {
  records = JSON.parse(readFileSync(file, "utf8"));
} catch (err) {
  if (err.code !== "ENOENT") throw err;
}
const sessions = new Map(),
  discoverable = new Set(),
  registrations = new Map();
const limits = { accounts: 5000, friends: 100, requests: 32, blocked: 100 };
const conversations = join(data,"conversations");
mkdirSync(conversations,{recursive:true,mode:0o700});
const handleStore = openStore(data);
const quotas = new Map();
function remote(req) {
  const peer = req.socket.remoteAddress;
  const forwarded = req.headers["x-real-ip"];
  if (process.env.HELIUM_TRUST_LOOPBACK_PROXY === "1" && ["127.0.0.1","::1","::ffff:127.0.0.1"].includes(peer) && typeof forwarded === "string" && isIP(forwarded)) return forwarded;
  return peer;
}
const http = createServer({requestTimeout:15000,headersTimeout:10000}, (req,res) => {
  const address=remote(req), time=Date.now();
  let bucket=quotas.get(address);
  if (!bucket || time>=bucket.until) {
    if (quotas.size>=8192) for (const [key,v] of quotas) if (time>=v.until) quotas.delete(key);
    if (quotas.size>=8192 && !bucket) {res.writeHead(429);return res.end();}
    bucket={until:time+60000,count:0};quotas.set(address,bucket);
  }
  const cost=["/v1/web/checkout","/shop/checkout"].includes(req.url)?12:1;
  if((bucket.count+=cost)>600){res.writeHead(429,{"Retry-After":"60"});return res.end();}
  void handleStore(req,res);
});
const server = new WebSocketServer({
  server:http,
  path: "/friends",
  maxPayload: 4096,
  perMessageDeflate: false,
  verifyClient: ({ req }) => !req.headers.origin && server.clients.size < 512,
});

function transmit(sock, type, fields = {}) {
  if (sock?.readyState !== WebSocket.OPEN) return;
  if (sock.bufferedAmount > 128 * 1024) {
    sock.terminate();
    return;
  }
  sock.send(JSON.stringify({ type, ...fields }));
}
function persist(change) {
  const next = { ...records, ...change };
  const temp = join(data, randomUUID() + ".tmp");
  try {
    writeFileSync(temp, JSON.stringify(next), { flag: "wx", mode: 0o600 });
    renameSync(temp, file);
    records = next;
  } finally {
    rmSync(temp, { force: true });
  }
}
const summary = (id) => ({
  id,
  name: records[id].name,
  online: sessions.has(id),
  verified: records[id].verified===true,
});
function roster(id) {
  if (!sessions.has(id)) return;
  const r = records[id];
  const card = (peer) => ({ id: peer, name: records[peer].name, verified:records[peer].verified===true });
  transmit(sessions.get(id), "contacts", {
    self: summary(id),
    discoverable: discoverable.has(id),
    friends: r.friends.map(summary),
    incoming: r.incoming.map(card),
    outgoing: r.outgoing.map(card),
    blocked: r.blocked.map(card),
  });
}
function rememberRegistration(peer) {
  const now = Date.now();
  for (const [key, val] of registrations)
    if (val.until <= now) registrations.delete(key);
  const quota = registrations.get(peer) || { count: 0, until: now + 3600000 };
  if (quota.count >= 32)
    throw Error("New profile limit reached. Try again later.");
  quota.count++;
  registrations.set(peer, quota);
}
const without = (arr, id) => arr.filter((entry) => entry !== id);
function threadFile(a,b) {
  return join(conversations,[a,b].sort().join("-")+".json");
}
function thread(a,b) {
  try {
    const saved=JSON.parse(readFileSync(threadFile(a,b),"utf8"));
    return Array.isArray(saved) ? {messages:saved,read:{}} : saved;
  } catch(e){if(e.code==="ENOENT")return {messages:[],read:{}};throw e;}
}
function saveThread(a,b,value) {
  const file=threadFile(a,b), tmp=file+"."+randomUUID();
  try {
    writeFileSync(tmp,JSON.stringify(value),{flag:"wx",mode:0o600});
    renameSync(tmp,file);
  } finally {rmSync(tmp,{force:true});}
}
function appendMessage(a,b,event) {
  const saved=thread(a,b);
  saved.messages=[...saved.messages.slice(-79),event];
  saveThread(a,b,saved);
}
function showHistory(a,b) {
  const saved=thread(a,b), last=saved.messages.findLast(m=>m.from.id===b);
  if(last && saved.read[a]!==last.id) {
    saved.read[a]=last.id;
    saveThread(a,b,saved);
  }
  transmit(sessions.get(a),"history",{peer:b,messages:saved.messages});
}
function inbox(id) {
  const peers=records[id].friends.filter(peer=>{
    const saved=thread(id,peer), last=saved.messages.findLast(m=>m.from.id===peer);
    return last && saved.read[id]!==last.id;
  });
  if(peers.length)transmit(sessions.get(id),"inbox",{peers});
}
function interact(id, item) {
  const self = records[id],
    target = item.target;
  if (
    typeof target !== "string" ||
    !/^[0-9a-f]{24}$/.test(target) ||
    target === id ||
    !Object.hasOwn(records, target)
  )
    throw Error("Unknown friend code.");
  const other = records[target];
  const a = { ...self },
    b = { ...other };
  switch (item.action) {
    case "request":
      if (
        a.blocked.includes(target) ||
        b.blocked.includes(id) ||
        a.friends.includes(target) ||
        a.outgoing.includes(target) ||
        a.incoming.includes(target)
      )
        throw Error("Friend request unavailable.");
      if (
        a.outgoing.length >= limits.requests ||
        b.incoming.length >= limits.requests
      )
        throw Error("Too many pending requests.");
      a.outgoing = [...a.outgoing, target];
      b.incoming = [...b.incoming, id];
      break;
    case "accept":
      if (!a.incoming.includes(target) || !b.outgoing.includes(id))
        throw Error("Request expired.");
      if (
        a.friends.length >= limits.friends ||
        b.friends.length >= limits.friends
      )
        throw Error("Contact list is full.");
      a.incoming = without(a.incoming, target);
      b.outgoing = without(b.outgoing, id);
      a.friends = [...a.friends, target];
      b.friends = [...b.friends, id];
      break;
    case "remove":
    case "block":
      if (
        !["friends", "incoming", "outgoing"].some((k) => a[k].includes(target))
      )
        throw Error("Contact is no longer on your list.");
      if (item.action === "block") {
        if (a.blocked.length >= limits.blocked)
          throw Error("Blocked list is full.");
        a.blocked = [...a.blocked, target];
      }
      rmSync(threadFile(id,target),{force:true});
      for (const key of ["friends", "incoming", "outgoing"]) {
        a[key] = without(a[key], target);
        b[key] = without(b[key], id);
      }
      break;
    case "unblock":
      if (!a.blocked.includes(target)) throw Error("Player is not blocked.");
      a.blocked = without(a.blocked, target);
      break;
    case "history":
      if (!a.friends.includes(target)) throw Error("Add this friend first.");
      showHistory(id,target);
      return;
    case "message":
    case "invite": {
      if (!a.friends.includes(target)) throw Error("Add this friend first.");
      if (item.action === "invite" && !sessions.has(target))
        throw Error("Your friend must be online.");
      const invite = item.action === "invite";
      if (
        typeof item.text !== "string" ||
        (!invite && (!item.text.trim() || item.text.length > 500))
      )
        throw Error("Use 1–500 characters.");
      if (invite) parseInvite(item.text);
      const event = {
        id: randomUUID(), at: Date.now(),
        from: summary(id),
        to: summary(target),
        text: item.text.trim(),
        invite,
      };
      if (!invite) appendMessage(id,target,event);
      transmit(sessions.get(target), "direct", event);
      transmit(sessions.get(id), "direct", event);
      return;
    }
    default:
      throw Error("Unknown friend action.");
  }
  persist({ [id]: a, [target]: b });
  roster(id);
  roster(target);
}
// Expire presence when a suspended or disconnected machine never sends a close frame.
const alive = new WeakSet();
const heartbeat = setInterval(() => {
  for (const socket of server.clients) {
    if (!alive.delete(socket)) socket.terminate();
    else if (socket.readyState === WebSocket.OPEN) socket.ping();
  }
}, 30000);
heartbeat.unref();
server.on("close", () => clearInterval(heartbeat));
server.on("connection", (socket, req) => {
  alive.add(socket);
  socket.on("pong", () => alive.add(socket));
  let id,
    used = 0,
    window = Date.now();
  let challenge, verifying=false;
  const authTimeout = setTimeout(() => socket.close(1008,"Sign-in expired."), 45000);
  socket.on("error", () => socket.terminate());
  socket.on("close", () => {
    clearTimeout(authTimeout);
    if (!id || sessions.get(id) !== socket) return;
    sessions.delete(id);
    discoverable.delete(id);
    records[id].friends.forEach(roster);
  });
  socket.on("message", async (raw, binary) => {
    try {
      if (Date.now() - window > 10000) {
        window = Date.now();
        used = 0;
      }
      if (binary || ++used > 30) {
        socket.close(1008, "Too many requests.");
        return;
      }
      const m = JSON.parse(raw);
      if (!id) {
        if (verifying) return;
        if (m.action==="minecraftStart" && !challenge) {
          challenge="hefriend"+randomBytes(16).toString("hex");
          transmit(socket,"minecraftChallenge",{challenge});return;
        }
        let identity,name,verified=false;
        if(m.action==="minecraftFinish" && challenge){
          verifying=true;
          try {
            const account=await joinedProfile(m.name,challenge);
            if(socket.readyState!==WebSocket.OPEN)return;
            name=account.name;
            identity=createHash("sha256").update("minecraft:"+account.uuid).digest("hex").slice(0,24);
            verified=true;
          } catch {socket.close(1008,"Minecraft could not verify the selected account.");return;}
          finally {challenge=undefined;verifying=false;}
        } else if (m.action==="login" && !challenge && typeof m.key==="string" && /^[0-9a-f]{64}$/.test(m.key)) {
          name=playerName(m.name);
          identity=createHash("sha256").update(m.key,"hex").digest("hex").slice(0,24);
        } else {socket.close(1008,"Invalid friend profile.");return;}
        if (!records[identity]) {
          if (Object.keys(records).length >= limits.accounts)
            throw Error("Directory is full.");
          rememberRegistration(remote(req));
          persist({
            [identity]: {
              name,verified,
              friends: [],
              incoming: [],
              outgoing: [],
              blocked: [],
            },
          });
        } else if (records[identity].name !== name)
          persist({ [identity]: { ...records[identity], name } });
        const other = sessions.get(identity);
        if (other) other.close(1000, "Profile opened in another panel.");
        id = identity;
        sessions.set(id, socket);
        clearTimeout(authTimeout);
        discoverable.delete(id);
        roster(id);
        inbox(id);
        records[id].friends.forEach(roster);
      } else if (sessions.get(id) !== socket) socket.terminate();
      else if (m.action === "discovery") {
        if (m.enabled === true) discoverable.add(id);
        else discoverable.delete(id);
        roster(id);
      } else if (m.action === "search") {
        const name = String(m.query || "")
          .trim()
          .toLowerCase();
        if (name.length < 3 || name.length > 24)
          throw Error("Search with 3–24 characters.");
        const matches = [...discoverable]
          .filter(
            (k) =>
              k !== id &&
              !records[k].blocked.includes(id) &&
              !records[id].blocked.includes(k) &&
              records[k].name.toLowerCase().includes(name),
          )
          .slice(0, 12);
        transmit(socket, "matches", { people: matches.map(summary) });
      } else interact(id, m);
    } catch (err) {
      transmit(socket, "error", { note: err.message });
    }
  });
});
http.listen(Number(process.env.HELIUM_DIRECTORY_PORT || 7010), process.env.HELIUM_DIRECTORY_HOST || "127.0.0.1", () => {
  console.log("Helium friends and wardrobe listening on",http.address());
});
