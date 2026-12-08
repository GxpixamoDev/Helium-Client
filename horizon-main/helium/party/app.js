import { Contacts } from "./contacts.js";
import { Voice } from "./audio.js";
import { drawSkin } from "./preview.js";
const el = (id) => document.getElementById(id);
const [initial, fragment] = location.hash.slice(1).split("/");
const token = fragment || sessionStorage.heliumToolToken;
if (fragment) sessionStorage.heliumToolToken = fragment;
history.replaceState(null, "", "/");
const ws = new WebSocket(
  location.origin.replace("http:", "ws:") + "/control",
  token,
);
ws.binaryType = "arraybuffer";
const tell = (type, fields = {}) => {
  if (ws.readyState === 1) ws.send(JSON.stringify({ type, ...fields }));
};
const status = (note) => {
  el("status").textContent = note;
};
const contacts = new Contacts(
  tell,
  status,
  () => el("invite").value,
  (code) => {
    el("code").value = code;
    tab("party");
    status("Invite selected. Choose Join with code when ready.");
  },
);
const voice = new Voice((frame) => {
  if (ws.readyState === 1 && ws.bufferedAmount < 8192) ws.send(frame);
});
let muted = false,
  selfId,
  who,
  inParty = false;
let preview,
  back = false;
function clearPreview() {
  preview = undefined;
  back = false;
  el("rotate").disabled = true;
  el("rotate").textContent = "Show back";
  el("preview").getContext("2d").clearRect(0, 0, 16, 32);
}
el("rotate").onclick = () => {
  if (!preview) return;
  back = !back;
  drawSkin(el("preview"), preview.image, preview.model, back);
  el("rotate").textContent = back ? "Show front" : "Show back";
};
function tab(page) {
  for (const key of ["features", "party", "friends", "skins", "connections"]) {
    el(key).hidden = key !== page;
    el(key + "Tab").setAttribute("aria-pressed", key === page);
  }
  if (page === "features") {
    tell("features");
    tell("tierList");
  }
  if (page === "connections") tell("connections");
  if (page === "skins") {
    who = undefined;
    el("wear").disabled = true;
    el("account").textContent =
      "Select a Minecraft account in the native launcher to wear a skin.";
    tell("list");
    tell("account");
  }
}
function micOff() {
  voice.disable();
  el("mic").textContent = "Enable microphone";
}
function room(joined) {
  inParty = joined;
  el("room").hidden = !joined;
  el("lobby").hidden = joined;
  el("host").disabled = el("join").disabled = false;
  if (!joined) {
    el("gameHelp").hidden = true;
    el("nearbyControls").hidden = true;
    el("nearbyVoice").checked = false;
    voice.nearby = false;
    micOff();
    voice.keepSpeakers(new Set());
    selfId = undefined;
    el("people").textContent = "";
    el("messages").replaceChildren();
    el("inviteLabel").hidden = el("copy").hidden = true;
    el("invite").value = el("reach").textContent = "";
  }
}
function showPeople(people) {
  const list = el("people");
  list.replaceChildren();
  const ids = new Set();
  for (const { id, name, silenced, nearby } of people.slice(0, 9)) {
    if (!Number.isInteger(id) || id < 0 || id > 65535 || ids.has(id)) continue;
    ids.add(id);
    const row = document.createElement("li");
    const label = document.createElement("span");
    label.textContent =
      name +
      (id === selfId ? " (you)" : "") +
      (nearby ? " · nearby voice" : "") +
      (silenced ? " · voice muted by host" : "");
    row.append(label);
    if (id !== selfId) {
      const volume = document.createElement("input");
      volume.type = "range";
      volume.min = 0;
      volume.max = 100;
      volume.value = Math.round(100 * (voice.volumes.get(id) ?? 1));
      volume.setAttribute("aria-label", "Voice volume for " + name);
      volume.title = "Voice volume";
      voice.setVolume(id, Number(volume.value) / 100);
      volume.oninput = () => voice.setVolume(id, Number(volume.value) / 100);
      row.append(volume);
      if (selfId === 0) {
        const mute = document.createElement("button");
        mute.textContent = silenced ? "Allow voice" : "Mute for everyone";
        mute.onclick = () =>
          tell("moderate", { id, action: silenced ? "unmute" : "mute" });
        const remove = document.createElement("button");
        remove.textContent = "Remove";
        remove.onclick = () => tell("moderate", { id, action: "remove" });
        row.append(mute, remove);
      }
    }
    list.append(row);
  }
  voice.keepSpeakers(ids);
}
el("name").value = localStorage.heliumPartyName || "";
ws.onopen = () =>
  tab(
    ["skins", "features", "friends", "connections"].includes(initial)
      ? initial
      : "party",
  );
ws.onclose = () => {
  contacts.receive({ type: "friendsClosed" });
  room(false);
  status("Connection closed. Open this tool again from the launcher.");
  document.querySelectorAll("button").forEach((b) => (b.disabled = true));
};
ws.onmessage = (event) => {
  if (event.data instanceof ArrayBuffer) {
    voice.play(event.data);
    return;
  }
  const m = JSON.parse(event.data);
  contacts.receive(m);
  if (m.type === "joined") {
    selfId = m.id;
    room(true);
    status("Connected to party.");
  }
  if (m.type === "roster" && Array.isArray(m.people)) showPeople(m.people);
  if (m.type === "invite") {
    el("invite").value = m.code;
    el("inviteLabel").hidden = el("copy").hidden = !m.code;
    el("reach").textContent = m.note;
  }
  if (m.type === "text") {
    const li = document.createElement("li"),
      b = document.createElement("b");
    b.textContent = m.name + " ";
    li.append(b, document.createTextNode(m.text));
    const list = el("messages");
    list.append(li);
    if (list.children.length > 150) list.firstChild.remove();
    list.scrollTop = list.scrollHeight;
  }
  if (m.type === "gameLink") {
    el("gameHelp").hidden = false;
    el("nearbyControls").hidden = false;
    el("gameHelp").textContent =
      "Enable Helium Companion in Options → Mods. In your world, enter /helium_party " +
      m.tag +
      " to connect, then /helium_chat to write privately.";
  }
  if (m.type === "nearbyMode") {
    el("nearbyVoice").checked = voice.nearby = m.enabled;
    status(
      m.enabled
        ? "Nearby voice on. Connect the game and enable your microphone to speak."
        : "Party-wide voice on.",
    );
  }
  if (m.type === "ended") {
    room(false);
    status(m.note);
  }
  if (m.type === "error" || m.type === "notice") {
    status(m.note);
    el("host").disabled = el("join").disabled = false;
  }
  if (m.type === "tiers") {
    const list = el("tierList");
    list.replaceChildren();
    for (const item of m.items) {
      const row = document.createElement("li"),
        remove = document.createElement("button");
      remove.textContent = "Remove";
      remove.onclick = () => tell("tierRemove", { id: item.id });
      row.append(
        document.createTextNode(
          item.name + " · " + item.label + " · " + item.updated + " ",
        ),
        remove,
      );
      list.append(row);
    }
  }
  if (m.type === "features") {
    features = m.items;
    drawFeatures();
  }
  if (m.type === "error" && pendingToggle) {
    pendingToggle = false;
    tell("features");
  }
  if (m.type === "account") {
    who = m.account;
    el("account").textContent = "Selected Minecraft account: " + who.name;
    el("wear").disabled = !el("saved").value;
  }
  if (m.type === "connections") {
    el("relay").value = m.value.relay;
    el("pathMode").value = m.value.mode;
    el("clientId").value = m.value.client;
    el("directory").value = m.value.directory || "";
  }
  if (m.type === "skins") {
    const select = el("saved"),
      old = select.value;
    select.replaceChildren(
      ...m.items.map((s) => new Option(s.name + " · " + s.model, s.id)),
    );
    if (m.items.some((s) => s.id === old)) select.value = old;
    el("remove").disabled = !select.value;
    el("wear").disabled = !select.value || !who;
    clearPreview();
    if (select.value) tell("preview", { id: select.value });
  }
  if (m.type === "preview") {
    const image = new Image();
    image.onload = () => {
      if (el("saved").value !== m.id) return;
      preview = { image, model: m.skin.model };
      el("rotate").disabled = false;
      drawSkin(el("preview"), image, m.skin.model, back);
    };
    image.onerror = () => status("Could not read this skin image.");
    image.src = "data:image/png;base64," + m.skin.png;
  }
};
for (const key of ["features", "party", "friends", "skins", "connections"])
  el(key + "Tab").onclick = () => tab(key);
for (const action of ["host", "join"])
  el(action).onclick = () => {
    const name = el("name").value.trim();
    localStorage.heliumPartyName = name;
    // Resume playback in the click gesture. Text chat also works without audio.
    voice.listen().catch((e) => status(e.message));
    el("host").disabled = el("join").disabled = true;
    status(action === "host" ? "Creating party…" : "Joining party…");
    tell(action, { name, code: el("code").value.trim() });
  };
el("gameLink").onclick = () => tell("connectGame");
el("nearbyVoice").onchange = () => {
  // A mode change must never carry a live microphone into the wider audience.
  micOff();
  const enabled = el("nearbyVoice").checked;
  el("nearbyVoice").checked = Boolean(voice.nearby);
  tell("nearbyMode", { enabled });
};
el("leave").onclick = () => tell("leave");
el("copy").onclick = () =>
  navigator.clipboard.writeText(el("invite").value).then(
    () => status("Invite copied."),
    () => el("invite").select(),
  );
el("mic").onclick = async () => {
  if (voice.stream) {
    micOff();
    return;
  }
  el("mic").disabled = true;
  try {
    await voice.enable();
    if (inParty && voice.stream) el("mic").textContent = "Mute microphone";
  } catch (e) {
    status(e.message);
  } finally {
    el("mic").disabled = false;
  }
};
el("deafen").onclick = () => {
  muted = !muted;
  voice.setMuted(muted);
  el("deafen").textContent = muted ? "Enable speakers" : "Mute speakers";
};
el("send").onsubmit = (e) => {
  e.preventDefault();
  if (el("message").value.trim()) {
    tell("text", { text: el("message").value });
    el("message").value = "";
  }
};
el("saved").onchange = () => {
  clearPreview();
  tell("preview", { id: el("saved").value });
};
el("file").onchange = () => {
  el("skinName").value = (el("file").files[0]?.name || "")
    .replace(/\.png$/i, "")
    .slice(0, 64);
};
el("import").onsubmit = async (e) => {
  e.preventDefault();
  try {
    const file = el("file").files[0];
    if (file.size > 65536) throw Error("Choose a PNG smaller than 64 KiB.");
    const image = await createImageBitmap(file);
    if (image.width !== 64 || ![32, 64].includes(image.height)) {
      image.close();
      throw Error("Choose a 64×32 or 64×64 skin.");
    }
    const cv = document.createElement("canvas");
    cv.width = image.width;
    cv.height = image.height;
    cv.getContext("2d").drawImage(image, 0, 0);
    image.close();
    tell("save", {
      name: el("skinName").value,
      model: el("model").value,
      png: cv.toDataURL("image/png").split(",")[1],
    });
  } catch (error) {
    status(error.message);
  }
};
el("wear").onclick = () => {
  if (who && confirm("Wear this skin on " + who.name + "?"))
    tell("wear", { id: el("saved").value, uuid: who.uuid });
};
el("remove").onclick = () => {
  if (confirm("Remove this skin from the local library?"))
    tell("remove", { id: el("saved").value });
};

let features = [],
  pendingToggle = false;
function drawFeatures() {
  pendingToggle = false;
  const area = el("switches"),
    query = el("filter").value.trim().toLowerCase();
  const groups = new Map();
  area.replaceChildren();
  for (const item of features) {
    if (!(item.label + " " + item.group).toLowerCase().includes(query))
      continue;
    let section = groups.get(item.group);
    if (!section) {
      section = document.createElement("section");
      const heading = document.createElement("h2");
      heading.textContent = item.group;
      section.append(heading);
      groups.set(item.group, section);
      area.append(section);
    }
    const row = document.createElement("label"),
      box = document.createElement("input");
    box.type = "checkbox";
    box.checked = item.enabled;
    row.append(box, document.createTextNode(item.label));
    section.append(row);
    box.onchange = () => {
      pendingToggle = true;
      for (const control of area.querySelectorAll("input"))
        control.disabled = true;
      tell("toggle", { key: item.key, enabled: box.checked });
    };
  }
  if (!groups.size) area.textContent = "No matching features.";
}
el("filter").oninput = () => {
  if (!pendingToggle) drawFeatures();
};

el("connectionForm").onsubmit = (event) => {
  event.preventDefault();
  tell("saveConnections", {
    value: {
      relay: el("relay").value,
      mode: el("pathMode").value,
      client: el("clientId").value,
      directory: el("directory").value,
    },
  });
};

el("tierLookup").onsubmit = (e) => {
  e.preventDefault();
  tell("tierLookup", { name: el("tierName").value.trim() });
};
