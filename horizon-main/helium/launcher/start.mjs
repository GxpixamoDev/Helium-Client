#!/usr/bin/env node
import http from "node:http";
import { randomBytes } from "node:crypto";
import { spawn } from "node:child_process";
import { readFile, mkdir } from "node:fs/promises";
import { join } from "node:path";
import {
  root,
  game,
  ready,
  recordings,
  render,
  videos,
} from "./runtime.mjs";
const token = randomBytes(32).toString("hex");
let state = { busy: false, message: "Ready" },
  origin;
const files = new Map([
  ["/", ["helium/launcher/index.html", "text/html"]],
  ["/launcher.js", ["helium/launcher/ui.js", "text/javascript"]],
  ["/theme.css", ["helium/launcher/theme.css", "text/css"]],
  ["/mark.png", ["helium/brand/mark-256.png", "image/png"]],
  ["/scenery.jpg", ["helium/site/public/village.jpg", "image/jpeg"]],
]);
function reply(res, status, data, type = "application/json") {
  res.writeHead(status, {
    "Content-Type": type,
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    "Content-Security-Policy":
      "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'",
  });
  res.end(type === "application/json" ? JSON.stringify(data) : data);
}
function ended(message) {
  state = { busy: false, message };
}
const server = http.createServer(async (req, res) => {
  try {
    if (req.headers.host !== new URL(origin).host)
      return reply(res, 403, { error: "Unknown host" });
    const file = files.get(req.url);
    if (req.method === "GET" && file)
      return reply(res, 200, await readFile(join(root, file[0])), file[1]);
    if (
      req.headers.authorization !== "Bearer " + token ||
      (req.headers.origin && req.headers.origin !== origin)
    )
      return reply(res, 403, { error: "Reopen the launcher to connect." });
    if (req.method === "GET" && req.url === "/api/state")
      return reply(res, 200, {
        ...state,
        ready: await ready(),
        recordings: await recordings(),
        game,
        videos,
      });
    if (
      req.method !== "POST" ||
      ![
        "/api/render",
        "/api/exports",
        "/api/close",
      ].includes(req.url)
    )
      return reply(res, 404, { error: "Unknown action" });
    if (req.headers.origin !== origin)
      return reply(res, 403, { error: "Unknown origin" });
    let data = "";
    for await (const chunk of req) {
      data += chunk;
      if (data.length > 8192)
        return reply(res, 413, { error: "Request too large" });
    }
    const input = JSON.parse(data || "{}");
    if (state.busy)
      return reply(res, 409, { error: "A task is already running." });
    if (req.url === "/api/close") {
      reply(res, 200, { ok: true });
      server.close();
      return;
    }
    if (req.url === "/api/exports") {
      await mkdir(videos, { recursive: true });
      spawn("xdg-open", [videos], { stdio: "ignore" }).on("error", (e) =>
        ended(e.message),
      );
      return reply(res, 200, { ok: true });
    }
    state = { busy: true, message: "Opening the recording…" };
    render(input.name, input.quality, Number(input.fps), (n, total) => {
      state.message = "Rendering frame " + n + " of " + total;
    }, input.audio !== false)
      .then((name) => ended("Saved " + name))
      .catch((e) => ended("Export failed: " + e.message));
    reply(res, 202, { ok: true });
  } catch (e) {
    reply(res, 400, { error: e.message });
  }
});
server.listen(0, "127.0.0.1", () => {
  origin = "http://127.0.0.1:" + server.address().port;
  const url = origin + "/#" + token;
  console.log(url);
  if (!process.argv.includes("--no-browser")) {
    spawn("xdg-open", [url], { stdio: "ignore" }).on("error", () =>
      console.error("Open the local URL above."),
    );
  }
});
