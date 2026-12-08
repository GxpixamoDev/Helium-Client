// Opt-in lookups: transmit only the name a player explicitly submits.
import {
  lstat,
  mkdir,
  readFile,
  readdir,
  rename,
  rm,
  writeFile,
} from "node:fs/promises";
import { randomUUID } from "node:crypto";
import { join } from "node:path";

const validId = /^[a-f0-9]{32}$/;
const accepted = /^[a-z0-9_]{1,16}$/i;
const folder = () =>
  join(
    process.env.HELIUM_GAME_DIR,
    "horizon-mod-data",
    "helium_companion",
    "tiers",
  );
async function prepare() {
  let p = process.env.HELIUM_GAME_DIR;
  await mkdir(p, { recursive: true, mode: 0o700 });
  for (const part of ["horizon-mod-data", "helium_companion", "tiers"]) {
    p = join(p, part);
    await mkdir(p, { mode: 0o700 }).catch((e) => {
      if (e.code !== "EEXIST") throw e;
    });
    if (!(await lstat(p)).isDirectory())
      throw Error("Invalid tier library directory.");
  }
}
const nameOf = (id) => {
  if (!validId.test(id)) throw Error("Invalid profile ID.");
  return join(folder(), id + ".json");
};
export async function tiers() {
  await prepare();
  const files = (await readdir(folder())).filter((f) =>
    /^[a-f0-9]{32}\.json$/.test(f),
  );
  const list = [];
  for (const f of files) {
    const path = join(folder(), f),
      st = await lstat(path).catch(() => null);
    if (!st?.isFile() || st.size > 1024) continue;
    try {
      const r = JSON.parse(await readFile(path, "utf8"));
      if (accepted.test(r.name) && validId.test(r.id)) list.push(r);
    } catch {}
  }
  return list.sort((a, b) => a.name.localeCompare(b.name));
}
let nextLookup = 0;
export async function fetchTier(value) {
  const name = String(value).trim();
  if (!accepted.test(name)) throw Error("Enter a Minecraft Java username.");
  if (Date.now() < nextLookup)
    throw Error("Wait a moment before another tier lookup.");
  nextLookup = Date.now() + 2500;
  const res = await fetch(
    "https://mctiers.net/api/v2/profile/by-name/" + name,
    {
      signal: AbortSignal.timeout(10000),
      headers: { accept: "application/json" },
    },
  );
  if (res.status === 404) throw Error("This player has no MCTiers profile.");
  if (res.status === 429) {
    nextLookup = Date.now() + 60000;
    throw Error("MCTiers rate limit reached. Try again in a minute.");
  }
  if (!res.ok) throw Error("MCTiers could not return this profile.");
  let chunks = [],
    size = 0;
  for await (const part of res.body) {
    size += part.length;
    if (size > 256 * 1024) throw Error("Unexpected tier response.");
    chunks.push(part);
  }
  const player = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  const id = String(player.uuid || "")
    .replaceAll("-", "")
    .toLowerCase();
  if (
    !validId.test(id) ||
    !accepted.test(player.name) ||
    player.name.toLowerCase() !== name.toLowerCase()
  )
    throw Error("MCTiers returned an invalid profile.");
  const rank = player.rankings?.vanilla;
  const tier = rank?.retired ? (rank.peak_tier ?? rank.tier) : rank?.tier;
  const pos = rank?.retired ? (rank.peak_pos ?? rank.pos) : rank?.pos;
  const items = await tiers();
  if (
    !rank ||
    !Number.isInteger(tier) ||
    tier < 1 ||
    tier > 5 ||
    ![0, 1].includes(pos)
  ) {
    if (items.some((p) => p.id === id)) await forgetTier(id);
    throw Error("No current Vanilla ranking for this player.");
  }
  if (items.length >= 128 && !items.some((p) => p.id === id))
    throw Error("Remove a saved tier before adding another.");
  const record = {
    id,
    name: player.name,
    label: (rank.retired ? "R" : "") + (pos === 0 ? "HT" : "LT") + tier,
    updated: new Date().toISOString().slice(0, 10),
  };
  const target = nameOf(id),
    tmp = target + "." + randomUUID();
  try {
    await writeFile(tmp, JSON.stringify(record), { flag: "wx", mode: 0o600 });
    await rename(tmp, target);
  } finally {
    await rm(tmp, { force: true });
  }
}
export async function forgetTier(id) {
  await prepare();
  await rm(nameOf(id), { force: true });
}
