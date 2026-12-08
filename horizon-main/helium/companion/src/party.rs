//! Each launcher party creates its own local directory. Messages reach the tunnel
//! only through that party. No game-server chat or command packet carries their text.
use mod_api::{ClientHost, ConfigPath, Text};
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
struct Inbox {
    last: u64,
    ack: u64,
    lines: Vec<(u64, String, String)>,
    nearby: Option<Vec<String>>,
}

#[derive(Serialize)]
struct Outbox<'a> {
    sequence: u64,
    text: &'a str,
}

pub struct Link {
    inbox: ConfigPath,
    outbox: ConfigPath,
    hearing: ConfigPath,
    last_hearing: Option<u64>,
    cursor: u64,
    sent: u64,
    ack: u64,
}

impl Link {
    pub fn attach(host: &dyn ClientHost, tag: &str) -> Option<Self> {
        if tag.len() != 12 || !tag.bytes().all(|c| c.is_ascii_hexdigit()) {
            return None;
        }
        let inbox = ConfigPath::new(&format!("party-{tag}/in.json")).ok()?;
        let outbox = ConfigPath::new(&format!("party-{tag}/out.json")).ok()?;
        let state: Inbox = serde_json::from_slice(&host.data_files().read(&inbox).ok()?).ok()?;
        Some(Self {
            inbox,
            outbox,
            hearing: ConfigPath::new(&format!("party-{tag}/near.json")).ok()?,
            last_hearing: None,
            cursor: state.last,
            sent: state.ack,
            ack: state.ack,
        })
    }

    pub fn poll(&mut self, host: &mut dyn ClientHost) -> bool {
        let Ok(bytes) = host.data_files().read(&self.inbox) else {
            return false;
        };
        let Ok(state) = serde_json::from_slice::<Inbox>(&bytes) else {
            return false;
        };
        self.ack = state.ack;
        let now = host.millis();
        if let Some(peers) = &state.nearby {
            if peers.len() <= 9
                && self
                    .last_hearing
                    .is_none_or(|at| now.saturating_sub(at) >= 750)
            {
                self.last_hearing = Some(now);
                if let Ok(bytes) = serde_json::to_vec(&crate::nearby::hearing(host, peers)) {
                    let _ = host.data_files().write(&self.hearing, &bytes);
                }
            }
        } else {
            self.last_hearing = None;
        }
        for (seq, name, text) in state.lines {
            if seq > self.cursor {
                let _ = host.chat_line(Text::literal(format!("[Helium] {name} › {text}")));
            }
        }
        self.cursor = self.cursor.max(state.last);
        true
    }

    pub fn send(&mut self, host: &dyn ClientHost, text: &str) -> Result<(), &'static str> {
        if self.sent != self.ack {
            return Err("helium_companion.party_pending");
        }
        let text = text.trim();
        if text.is_empty() || text.chars().count() > 250 {
            return Err("helium_companion.party_error");
        }
        let sequence = self.sent + 1;
        let message = serde_json::to_vec(&Outbox { sequence, text })
            .map_err(|_| "helium_companion.party_error")?;
        host.data_files()
            .write(&self.outbox, &message)
            .map_err(|_| "helium_companion.party_error")?;
        self.sent = sequence;
        Ok(())
    }
}
