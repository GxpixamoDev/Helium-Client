const token = location.hash.slice(1) || sessionStorage.heliumSession;
if (location.hash) {
  sessionStorage.heliumSession = token;
  history.replaceState(null, "", "/");
}
const el = (id) => document.getElementById(id);
async function api(route, data) {
  const r = await fetch("/api/" + route, {
    method: data ? "POST" : "GET",
    headers: {
      Authorization: "Bearer " + token,
      "Content-Type": "application/json",
    },
    body: data ? JSON.stringify(data) : undefined,
  });
  const result = await r.json();
  if (!r.ok) throw Error(result.error);
  return result;
}
let previous = "";
async function refresh() {
  const s = await api("state");
  el("status").textContent = s.ready ? s.message : "Prepare Minecraft resources in the native launcher to enable export.";
  const list = JSON.stringify(s.recordings);
  if (list !== previous) {
    const old = el("recording").value;
    el("recording").replaceChildren(
      ...(s.recordings.length ? s.recordings : ["No recordings yet"]).map(
        (n) => new Option(n, n),
      ),
    );
    if (s.recordings.includes(old)) el("recording").value = old;
    previous = list;
  }
  for (const id of ["render", "exports", "close"])
    el(id).disabled = s.busy;
  el("render").disabled = s.busy || !s.ready || !s.recordings.length;

}
async function action(route, data = {}) {
  try {
    await api(route, data);
    if (route === "close") {
      clearInterval(timer);
      el("status").textContent = "Replay Studio closed";
      return;
    }
    await refresh();
  } catch (e) {
    el("status").textContent = e.message;
  }
}
el("render").onclick = () =>
  action("render", {
    name: el("recording").value,
    quality: el("quality").value,
    audio: el("audio").checked,
    fps: el("fps").value,
  });
el("exports").onclick = () => action("exports");
el("close").onclick = () => action("close");
const poll = () =>
  refresh().catch((e) => (el("status").textContent = e.message));
const timer = setInterval(poll, 1800);
poll();
