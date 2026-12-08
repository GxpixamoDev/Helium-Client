import { spawn } from "node:child_process";
import { createConnection } from "node:net";
import { once } from "node:events";
import { createInterface } from "node:readline";
import {
  open,
  mkdir,
  mkdtemp,
  readdir,
  readFile,
  writeFile,
  stat,
  appendFile,
  rm,
  copyFile,
  link,
  access,
  rename,
} from "node:fs/promises";
import { constants } from "node:fs";
import { dirname, join, resolve, basename } from "node:path";
import { homedir, tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { randomUUID } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";

export const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
export const binDir = join(root, "target/local-linux");
export const game = resolve(
  process.env.HELIUM_GAME_DIR ||
    join(
      process.env.XDG_DATA_HOME || join(homedir(), ".local/share"),
      "horizon-rust/game",
    ),
);
export const resources = resolve(
  process.env.HORIZON_RESOURCES || join(root, ".local/horizon-client/26.3"),
);
const binary = join(binDir, "horizon-official");
const mediaTools = join(binDir, "media-tools");
export const profiles = { performance: 4, balanced: 8, quality: 12 };
export const videos = join(game, "exports");
export async function ready() {
  try {
    await access(binary, constants.X_OK);
    await access(join(resources, "horizon-resources.json"));
    return true;
  } catch {
    return false;
  }
}
export async function recordings() {
  try {
    return (await readdir(join(game, "recordings"), { withFileTypes: true }))
      .filter((e) => e.isFile() && e.name.endsWith(".mcpr"))
      .map((e) => e.name)
      .sort()
      .reverse();
  } catch (e) {
    if (e.code === "ENOENT") return [];
    throw e;
  }
}
export async function run(program, args, cwd, log, env = {}) {
  await mkdir(cwd, { recursive: true });
  const handle = await open(log, "a", 0o600);
  try {
    const child = spawn(program, args, {
      cwd,
      env: { ...process.env, ...env },
      stdio: ["ignore", handle.fd, handle.fd],
    });
    await once(child, "spawn");
    return child;
  } finally {
    await handle.close();
  }
}
async function updateSettings(path, changes) {
  const settings = await readFile(path, "utf8").catch((error) => {
    if (error.code === "ENOENT") return "";
    throw error;
  });
  const lines = settings
    .split(/\r?\n/)
    .filter(
      (line) => line.length && !Object.hasOwn(changes, line.split(":", 1)[0]),
    );
  for (const [name, value] of Object.entries(changes))
    lines.push(name + ":" + value);
  const temp = path + "." + randomUUID();
  try {
    await writeFile(temp, lines.join("\n") + "\n", { flag: "wx", mode: 0o600 });
    await rename(temp, path);
  } finally {
    await rm(temp, { force: true });
  }
}
export async function applyProfile(profile, directory = game) {
  if (!Object.hasOwn(profiles, profile)) throw Error("Choose a graphics profile.");
  const fast = profile === "performance";
  const quality = profile === "quality";
  await updateSettings(join(directory, "options.txt"), {
    renderDistance: profiles[profile],
    enableVsync: !fast,
    inactivityFpsLimit: JSON.stringify(fast ? "minimized" : "afk"),
    maxFps: fast ? 90 : 120,
    simulationDistance: fast ? 5 : quality ? 12 : 8,
    renderClouds: JSON.stringify(fast ? "false" : quality ? "true" : "fast"),
    particles: fast ? 2 : quality ? 0 : 1,
    entityShadows: !fast,
    biomeBlendRadius: fast ? 0 : quality ? 2 : 1,
    mipmapLevels: fast ? 0 : quality ? 4 : 2,
    entityDistanceScaling: fast ? 0.5 : quality ? 1 : 0.75,
  });
  await updateSettings(join(directory, "horizon-graphics.txt"), {
    resolutionScale: fast ? 75 : 100,
    dynamicResolution: false,
    fxaa: quality,
    presentMode: fast ? "mailbox" : "auto",
    gpuCulling: fast ? "off" : "auto",
    particleCulling: "async",
    entityCulling: "async",
  });
}
export async function play(profile) {
  if (!Object.hasOwn(profiles, profile))
    throw Error("Choose a graphics profile.");
  if (!(await ready())) throw Error("Prepare Minecraft 26.3 resources first.");
  await mkdir(game, { recursive: true });
  await applyProfile(profile);
  return run(
    binary,
    [
      "--game-dir",
      game,
      "--resources",
      resources,
      "--render-distance",
      String(profiles[profile]),
    ],
    game,
    join(game, "helium-play.log"),
    { PATH: mediaTools + ":" + process.env.PATH },
  );
}
export async function prepare(minecraft, serverJar, javaHome) {
  const args = [
    "--root",
    root,
    "--output",
    resources,
    "--prepare",
    "--complete",
  ];
  for (const [flag, value] of [
    ["--minecraft-dir", minecraft],
    ["--server-jar", serverJar],
    ["--java-home", javaHome],
  ]) {
    if (value) {
      if (typeof value !== "string" || !value.startsWith("/"))
        throw Error("Use absolute paths for setup.");
      args.push(flag, value);
    }
  }
  await mkdir(game, { recursive: true });
  return run(
    join(binDir, "horizon-prepare"),
    args,
    game,
    join(game, "helium-prepare.log"),
  );
}
async function connect(path, child) {
  const deadline = Date.now() + 300_000;
  while (Date.now() < deadline) {
    if (child.exitCode !== null || child.signalCode)
      throw Error("The render process exited during startup.");
    const sock = createConnection(path);
    try {
      await once(sock, "connect");
      return sock;
    } catch (e) {
      sock.destroy();
      if (!["ENOENT", "ECONNREFUSED"].includes(e.code)) throw e;
    }
    await delay(300);
  }
  throw Error("Timed out opening the replay renderer.");
}
export async function render(name, quality, fps, update, audio = true) {
  if (
    !Object.hasOwn({ preview: 1, hd: 1, full: 1 }, quality) ||
    ![24, 30, 60].includes(fps)
  )
    throw Error("Invalid export settings.");
  if (!(await recordings()).includes(name))
    throw Error("Select an existing .mcpr recording.");
  if (!(await ready())) throw Error("Prepare resources before exporting.");
  const dims = { preview: "640x360", hd: "1280x720", full: "1920x1080" }[
    quality
  ];
  const tmp = await mkdtemp(join(tmpdir(), "helium-render-"));
  // Keep the take on the destination filesystem for atomic publication after verification.
  await mkdir(videos, { recursive: true });
  const job = await mkdtemp(join(videos, ".render-"));
  const output = join(videos, "Replay-" + randomUUID() + ".mp4");
  let child, sock;
  const log = join(game, "helium-render.log");
  try {
    await copyFile(
      join(game, "recordings", name),
      join(job, "source.mcpr"),
      constants.COPYFILE_FICLONE,
    );
    await writeFile(
      join(job, "horizon-export.txt"),
      "container=mp4\nencoder_args=-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p\n",
    );
    child = await run(
      binary,
      [
        "--resources",
        resources,
        "--game-dir",
        job,
        "--render-distance",
        "4",
        "--offscreen",
        "--control",
        "--control-socket",
        join(tmp, "ctl"),
        "--width",
        "640",
        "--height",
        "360",
      ],
      job,
      log,
      {
        HORIZON_NO_AUDIO: "1",
        HELIUM_EXPORT_AUDIO: audio ? "1" : "0",
        HORIZON_HOME: join(job, "home"),
        PATH: mediaTools + ":" + process.env.PATH,
      },
    );
    sock = await connect(join(tmp, "ctl"), child);
    const lines = createInterface({ input: sock })[Symbol.asyncIterator]();
    const send = async (line) => {
      sock.write(line + "\n");
      let timer;
      try {
        const answer = await Promise.race([
          lines.next(),
          new Promise((_, reject) => {
            timer = setTimeout(
              () => reject(Error("Renderer stopped responding.")),
              180000,
            );
          }),
        ]);
        if (answer.done) throw Error("Renderer disconnected.");
        const data = JSON.parse(answer.value);
        if (data.error || data.ok === false)
          throw Error(data.error || "Replay command failed.");
        return data;
      } finally {
        clearTimeout(timer);
      }
    };
    await send("studio replay open source.mcpr");
    const deadline = Date.now() + 180000;
    let replay;
    do {
      replay = await send("studio replay status");
      if (replay.active) break;
      if (Date.now() > deadline) throw Error("Replay did not open.");
      await delay(250);
    } while (true);
    await send("studio replay pause");
    await send("studio replay seek 0");
    if (!(replay.duration_ms > 0)) throw Error("This recording is empty.");
    // Older native builds wait forever for neighbours outside a finite recording.
    // Warm the paused scene before capture when that build is installed.
    const nativeSettle = await access(join(binDir, "replay-terrain-v2")).then(
      () => true,
      () => false,
    );
    if (!nativeSettle) {
      const warmDeadline = Date.now() + 120000;
      let settled = 0;
      while (settled < 3) {
        const world = await send("status");
        if (
          world.chunks > 0 &&
          world.meshed_sections > 0 &&
          !world.terrain_loading &&
          world.pending_chunks === 0 &&
          world.dirty_light === 0
        ) {
          settled++;
        } else {
          settled = 0;
        }
        if (Date.now() >= warmDeadline)
          throw Error("The opening scene never finished loading.");
        await delay(150);
      }
    }
    const frames = Math.ceil((replay.duration_ms * fps) / 1000);
    await send(
      "export start movie " +
        (nativeSettle ? "" : "--no-settle ") +
        "--format encoder --size " +
        dims +
        " --fps " +
        fps +
        " --frames " +
        frames,
    );
    const dir = join(job, "exports/movie");
    let last = -1,
      changed = Date.now();
    for (;;) {
      let manifest;
      try {
        manifest = JSON.parse(await readFile(join(dir, "export.json"), "utf8"));
      } catch (e) {
        if (e.code !== "ENOENT") throw e;
      }
      if (manifest) {
        if (manifest.state !== "finished" || manifest.frames_written < 1) {
          const events = await send("events --since 0").catch(() => ({}));
          const encoder = await readFile(
            join(dir, "encoder.log"),
            "utf8",
          ).catch(() => "");
          await appendFile(
            log,
            "\n" +
              JSON.stringify({ manifest, events }) +
              "\n" +
              encoder.slice(-5000),
          );
          throw Error("Incomplete export. See " + log);
        }
        let movie = join(dir, "video.mp4");
        if (audio) {
          const pcm = join(dir, "audio.s16le");
          const sampleCount = Math.floor(manifest.frames_written * 48000 / fps);
          if ((await stat(pcm)).size !== sampleCount * 4)
            throw Error("The game audio length differs from the captured video.");
          const muxed = join(job, "with-audio.mp4");
          const proc = spawn(join(mediaTools, "ffmpeg"), [
            "-hide_banner", "-nostdin", "-loglevel", "error", "-i", movie,
            "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", pcm,
            "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-c:a", "aac",
            "-b:a", "192k", "-movflags", "+faststart", "-n", muxed,
          ], { stdio: ["ignore", "ignore", "pipe"] });
          let error = "";
          proc.stderr.on("data", b => { error = (error + b).slice(-2000); });
          if ((await once(proc, "close"))[0] !== 0) throw Error("Audio encoding failed. " + error);
          movie = muxed;
        }
        const ffprobe = join(mediaTools, "ffprobe");
        const probe = spawn(
          ffprobe,
          [
            "-v",
            "error",
            "-count_frames",
            "-show_entries",
            "stream=codec_type,nb_read_frames,width,height,pix_fmt,codec_name,avg_frame_rate,sample_rate,channels,duration",
            "-of",
            "json",
            movie,
          ],
          { stdio: ["ignore", "pipe", "pipe"] },
        );
        let info = "";
        let decodeError = "";
        probe.stderr.on("data", (chunk) => {
          decodeError = (decodeError + chunk).slice(-1024);
        });
        probe.stdout.on("data", (chunk) => (info += chunk));
        if ((await once(probe, "close"))[0] !== 0 || decodeError)
          throw Error("FFprobe could not decode the output.");
        const tracks = JSON.parse(info).streams;
        const track = tracks.find(t => t.codec_type === "video");
        const sound = tracks.find(t => t.codec_type === "audio");
        if (audio && (sound?.codec_name !== "aac" || Number(sound.sample_rate) !== 48000 ||
            sound.channels !== 2 || !Number.isFinite(Number(sound.duration)) ||
            Math.abs(Number(sound.duration) - manifest.frames_written / fps) > 0.022))
          throw Error("Encoded audio failed verification.");
        if (
          !track ||
          Number(track.nb_read_frames) !== manifest.frames_written ||
          track.width + "x" + track.height !== dims ||
          track.codec_name !== "h264" ||
          track.avg_frame_rate !== fps + "/1" ||
          track.pix_fmt !== "yuv420p"
        )
          throw Error("Encoded frames failed verification.");
        await link(movie, output);
        return basename(output);
      }
      const status = await send("export status");
      const count = status.frames_written || 0;
      if (count > last) {
        changed = Date.now();
        last = count;
        update(count, frames);
      }
      if (Date.now() - changed > 180000)
        throw Error("The render stopped making progress.");
      await delay(350);
    }
  } finally {
    if (sock && !sock.destroyed) {
      sock.end("quit\n");
    }
    if (child && child.exitCode === null && !child.signalCode) {
      const exited = once(child, "exit");
      let t = setTimeout(() => child.kill("SIGTERM"), 4000);
      let kill = setTimeout(() => child.kill("SIGKILL"), 8000);
      try {
        await exited;
      } finally {
        clearTimeout(t);
        clearTimeout(kill);
      }
    }
    await rm(tmp, { recursive: true, force: true });
    await rm(job, { recursive: true, force: true });
  }
}
