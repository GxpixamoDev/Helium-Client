//! Read Hypixel's /locraw reply only in response to a player's explicit request.
use mod_api::ClientHost;
use serde::Deserialize;

#[derive(Deserialize)]
struct Response {
    server: String,
    gametype: Option<String>,
    mode: Option<String>,
    map: Option<String>,
}

#[derive(Default)]
pub struct Location {
    deadline: Option<u64>,
    pub label: Option<String>,
}

impl Location {
    pub fn request(&mut self, host: &mut dyn ClientHost) -> Result<(), &'static str> {
        let address = host
            .client_session()
            .client_server()
            .and_then(|s| s.address)
            .unwrap_or_default();
        let domain = address
            .split(':')
            .next()
            .unwrap_or("")
            .trim_end_matches('.')
            .to_ascii_lowercase();
        if domain != "hypixel.net" && !domain.ends_with(".hypixel.net") {
            return Err("helium_companion.only_hypixel");
        }
        let now = host.millis();
        if self.deadline.is_some_and(|deadline| now < deadline) {
            return Err("helium_companion.location_pending");
        }
        self.label = None;
        host.send_chat("/locraw")
            .map_err(|_| "helium_companion.location_failed")?;
        self.deadline = Some(now.saturating_add(5000));
        Ok(())
    }

    pub fn waiting(&self, now: u64) -> bool {
        self.deadline.is_some_and(|deadline| now < deadline)
    }

    pub fn accept(&mut self, line: &str) {
        if line.len() > 2048 {
            return;
        }
        let Ok(reply) = serde_json::from_str::<Response>(line.trim()) else {
            return;
        };
        let fields = [reply.gametype, reply.mode, reply.map, Some(reply.server)];
        let summary: Vec<_> = fields
            .iter()
            .flatten()
            .filter(|s| !s.is_empty() && s.len() <= 64 && !s.chars().any(char::is_control))
            .cloned()
            .collect();
        if !summary.is_empty() {
            self.label = Some(summary.join(" · "));
            self.deadline = None;
        }
    }
}
