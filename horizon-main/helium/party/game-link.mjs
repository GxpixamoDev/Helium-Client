// A private, opt-in mailbox scoped to one running party and the default game instance.
import { randomBytes } from "node:crypto";
import { constants } from "node:fs";
import { lstat, mkdir, open, rename, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";

function plain(value, limit) {
  if (typeof value !== "string") return "";
  return Array.from(value.replace(/[\p{Cc}\p{Cf}§]/gu, " "))
    .slice(0, limit)
    .join("")
    .trim();
}

export class GameLink {
  static async create(home, outgoing, onError, onHearing) {
    await mkdir(home, { recursive: true, mode: 0o700 });
    let parent = home;
    for (const name of ["horizon-mod-data", "helium_companion"]) {
      parent = join(parent, name);
      await mkdir(parent, { mode: 0o700 }).catch((e) => {
        if (e.code !== "EEXIST") throw e;
      });
      if (!(await lstat(parent)).isDirectory())
        throw Error("Invalid game mod data directory.");
    }
    const tag = randomBytes(6).toString("hex");
    const folder = join(parent, "party-" + tag);
    await mkdir(folder, { mode: 0o700 });
    const link = new GameLink(tag, folder, outgoing, onError, onHearing);
    try {
      await link.flush();
      link.timer = setInterval(() => link.pump(), 300);
      return link;
    } catch (err) {
      await link.close();
      throw err;
    }
  }

  constructor(tag, folder, outgoing, onError, onHearing) {
    this.tag = tag;
    this.folder = folder;
    this.outgoing = outgoing;
    this.onError = onError;
    this.onHearing = onHearing;
    this.nearby = null;
    this.hearingTime = 0;
    this.last = this.ack = 0;
    this.lines = [];
    this.dirty = false;
    this.active = null;
  }

  nearbyPeers(ids) {
    if (JSON.stringify(ids) === JSON.stringify(this.nearby)) return;
    if (this.nearby === null || ids === null) this.hearingTime = Date.now();
    this.nearby = ids;
    this.dirty = true;
  }

  async pollHearing() {
    if (this.nearby === null) return;
    let file;
    try {
      file = await open(
        join(this.folder, "near.json"),
        constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK,
      );
      const meta = await file.stat();
      if (
        !meta.isFile() ||
        meta.size > 2048 ||
        meta.mtimeMs <= this.hearingTime ||
        Date.now() - meta.mtimeMs > 1800
      )
        return;
      const report = JSON.parse(await file.readFile("utf8"));
      if (!this.closed && this.nearby !== null) {
        this.onHearing(report);
        this.hearingTime = meta.mtimeMs;
      }
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    } finally {
      await file?.close();
    }
  }

  append(name, text) {
    const message = plain(text, 500),
      author = plain(name, 24);
    if (!message || !author) return;
    this.lines.push([++this.last, author, message]);
    if (this.lines.length > 24) this.lines.shift();
    this.dirty = true;
  }

  async flush() {
    const pending = join(this.folder, "next-" + randomBytes(8).toString("hex"));
    const payload = JSON.stringify({
      last: this.last,
      ack: this.ack,
      lines: this.lines,
      nearby: this.nearby,
    });
    this.dirty = false;
    await writeFile(pending, payload, { mode: 0o600, flag: "wx" });
    await rename(pending, join(this.folder, "in.json"));
  }

  pump() {
    if (this.active || this.closed) return;
    this.active = this.poll()
      .catch((err) => {
        this.onError(err.message);
        queueMicrotask(() => this.close().catch(() => {}));
      })
      .finally(() => {
        this.active = null;
      });
  }

  async poll() {
    let file;
    try {
      file = await open(
        join(this.folder, "out.json"),
        constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK,
      );
      const meta = await file.stat();
      if (!meta.isFile() || meta.size > 4096)
        throw Error("Invalid game party message.");
      const msg = JSON.parse(await file.readFile("utf8"));
      if (msg.sequence === this.ack + 1 && !this.closed) {
        const text = plain(msg.text, 250);
        if (text) this.outgoing(text);
        this.ack = msg.sequence;
        this.dirty = true;
      }
    } catch (err) {
      if (err.code !== "ENOENT") throw err;
    } finally {
      await file?.close();
    }
    if (!this.closed && this.dirty) await this.flush();
    if (!this.closed) await this.pollHearing();
  }

  async close() {
    if (this.closed) return;
    this.closed = true;
    clearInterval(this.timer);
    await this.active;
    await rm(this.folder, { recursive: true, force: true });
  }
}
