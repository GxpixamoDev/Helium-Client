const el = (id) => document.getElementById(id);
function button(label, run) {
  const b = document.createElement("button");
  b.textContent = label;
  b.onclick = run;
  return b;
}

export class Contacts {
  constructor(tell, status, invite, useInvite) {
    this.tell = tell;
    this.status = status;
    this.invite = invite;
    this.useInvite = useInvite;
    this.history = new Map();
    this.unread = new Set();
    el("friendName").value =
      localStorage.heliumFriendName || localStorage.heliumPartyName || "";
    const verified=el("friendVerified");
    verified.onchange=()=>{
      el("friendName").required=!verified.checked;
      el("friendName").disabled=verified.checked;
    };
    el("friendLogin").onsubmit = (e) => {
      e.preventDefault();
      const name = el("friendName").value.trim();
      localStorage.heliumFriendName = name;
      tell("friendsConnect", { name, verified:verified.checked });
    };
    el("friendOffline").onclick = () => tell("friendsClose");
    el("friendDiscover").onchange = () =>
      this.action("discovery", { enabled: el("friendDiscover").checked });
    el("friendRequest").onsubmit = (e) => {
      e.preventDefault();
      this.action("request", {
        target: el("friendTarget").value.trim().toLowerCase(),
      });
    };
    el("friendSearch").onsubmit = (e) => {
      e.preventDefault();
      this.action("search", { query: el("friendQuery").value.trim() });
    };
    el("directSend").onsubmit = (e) => {
      e.preventDefault();
      this.action("message", {
        target: this.active,
        text: el("directText").value,
      });
      el("directText").value = "";
    };
    el("directInvite").onclick = () => {
      const code = invite();
      if (!code) return status("Create a party and wait for its invite first.");
      this.action("invite", { target: this.active, text: code });
    };
  }
  action(action, data) {
    this.tell("friendAction", { data: { action, ...data } });
  }
  receive(m) {
    if (m.type === "contacts" && Array.isArray(m.friends) && m.self) {
      this.book = m;
      el("friendCode").value = m.self.id;
      el("friendDiscover").checked = Boolean(m.discoverable);
      el("friendLogin").hidden = true;
      el("friendSession").hidden = false;
      const current = new Set(m.friends.map((p) => p.id));
      for (const id of this.history.keys())
        if (!current.has(id)) {
          this.history.delete(id);
          this.unread.delete(id);
        }
      if (!current.has(this.active)) this.active = undefined;
      this.draw();
    }
    if (m.type === "inbox" && this.book && Array.isArray(m.peers)) {
      const contacts = new Set(this.book.friends.map(p => p.id));
      for (const id of m.peers) if (contacts.has(id)) this.unread.add(id);
      this.draw();
    }
    if (m.type === "history" && this.book?.friends.some(p => p.id === m.peer) && Array.isArray(m.messages)) {
      const events = new Map(m.messages.map(item => [item.id,item]));
      for (const item of this.history.get(m.peer) || []) events.set(item.id,item);
      this.history.set(m.peer,[...events.values()].sort((a,b)=>a.at-b.at).slice(-80));
      this.draw();
    }
    if (m.type === "friendsClosed") {
      this.book = this.active = undefined;
      this.history.clear();
      this.unread.clear();
      el("friendResults").replaceChildren();
      el("contacts").replaceChildren();
      el("directMessages").replaceChildren();
      el("directPanel").hidden = true;
      el("friendSession").hidden = true;
      el("friendLogin").hidden = false;
      if (m.note) this.status(m.note);
    }
    if (m.type === "matches" && Array.isArray(m.people)) {
      const list = el("friendResults");
      list.replaceChildren();
      if (!m.people.length)
        list.textContent = "No discoverable players matched.";
      for (const p of m.people.slice(0, 12)) {
        const row = document.createElement("div");
        row.className = "row";
        row.append(
          document.createTextNode(p.name + " · " + p.id),
          button("Add friend", () => this.action("request", { target: p.id })),
        );
        list.append(row);
      }
    }
    if (
      m.type === "direct" &&
      this.book &&
      m.from &&
      m.to &&
      typeof m.text === "string"
    ) {
      const peer = m.from.id === this.book.self.id ? m.to : m.from;
      if (!this.book.friends.some((p) => p.id === peer.id)) return;
      const messages = this.history.get(peer.id) || [];
      messages.push(m);
      if (messages.length > 80) messages.shift();
      this.history.set(peer.id, messages);
      if (this.active !== peer.id && m.from.id !== this.book.self.id) {
        this.unread.add(peer.id);
        this.status("New message from " + peer.name + ".");
      } else if (this.active === peer.id && !m.invite && m.from.id !== this.book.self.id) {
        this.action("history",{target:peer.id});
      }
      this.draw();
    }
  }
  draw() {
    const parent = el("contacts");
    parent.replaceChildren();
    for (const [key, title] of [
      ["incoming", "Friend requests"],
      ["friends", "Your friends"],
      ["outgoing", "Sent requests"],
      ["blocked", "Blocked players"],
    ]) {
      const entries = this.book[key];
      if (!Array.isArray(entries) || (!entries.length && key !== "friends"))
        continue;
      const heading = document.createElement("h2");
      heading.textContent = title;
      parent.append(heading);
      if (!entries.length)
        parent.append(
          document.createTextNode("Your accepted friends appear here."),
        );
      for (const p of entries) {
        const row = document.createElement("div");
        row.className = "row contact";
        const name = document.createElement("span");
        name.textContent =
          p.name + (p.verified ? " ✓" : "") +
          (key === "friends" ? (p.online ? " · online" : " · offline") : "");
        row.append(name);
        const act = (label, a) =>
          row.append(button(label, () => this.action(a, { target: p.id })));
        if (key === "incoming") act("Accept", "accept");
        if (key === "friends")
          row.append(
            button(this.unread.has(p.id) ? "New message" : "Messages", () => {
              this.active = p.id;
              this.action("history",{ target:p.id });
              this.unread.delete(p.id);
              this.draw();
            }),
          );
        if (key !== "blocked")
          act(
            key === "outgoing"
              ? "Cancel"
              : key === "incoming"
                ? "Decline"
                : "Remove",
            "remove",
          );
        if (key === "friends" || key === "incoming") act("Block", "block");
        if (key === "blocked") act("Unblock", "unblock");
        parent.append(row);
      }
    }
    const friend = this.book.friends.find((p) => p.id === this.active);
    el("directPanel").hidden = !friend;
    if (!friend) return;
    el("directTitle").textContent = friend.name;
    el("directInvite").disabled = !friend.online;
    const list = el("directMessages");
    list.replaceChildren();
    for (const m of this.history.get(friend.id) || []) {
      const li = document.createElement("li");
      li.append(document.createTextNode(m.from.name + " · "));
      if (m.invite) {
        if (m.from.id === this.book.self.id)
          li.append(document.createTextNode("Sent a party invite."));
        else
          li.append(button("Use party invite", () => this.useInvite(m.text)));
      } else li.append(document.createTextNode(m.text));
      list.append(li);
    }
    list.scrollTop = list.scrollHeight;
  }
}
