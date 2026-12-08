//! Read explicitly saved tier snapshots by Minecraft profile UUID. Do disk work on ticks.
use mod_api::{ClientHost, ConfigPath};
use serde::Deserialize;
use std::collections::{HashMap, VecDeque};

#[derive(Deserialize)]
struct Record {
    id: String,
    label: String,
}
#[derive(Default)]
pub struct Tiers {
    cache: HashMap<u128, (u64, Option<String>)>,
    pending: VecDeque<u128>,
}

impl Tiers {
    pub fn label(&mut self, uuid: u128, now: u64) -> Option<&str> {
        let cached = self.cache.get(&uuid);
        if cached.is_none_or(|(time, _)| now.saturating_sub(*time) > 60000)
            && self.pending.len() < 80
            && !self.pending.contains(&uuid)
        {
            self.pending.push_back(uuid);
        }
        cached.and_then(|(_, s)| s.as_deref())
    }

    pub fn poll(&mut self, host: &dyn ClientHost, now: u64) {
        for _ in 0..3 {
            let Some(uuid) = self.pending.pop_front() else {
                break;
            };
            let id = format!("{uuid:032x}");
            let path = ConfigPath::new(&format!("tiers/{id}.json")).expect("UUID path");
            let label = host.data_files().read(&path).ok().and_then(|bytes| {
                let row: Record = serde_json::from_slice(&bytes).ok()?;
                let s = row.label.strip_prefix('R').unwrap_or(&row.label).as_bytes();
                (row.id == id && matches!(s, [b'H' | b'L', b'T', b'1'..=b'5'])).then_some(row.label)
            });
            if self.cache.len() >= 256
                && !self.cache.contains_key(&uuid)
                && let Some(old) = self
                    .cache
                    .iter()
                    .min_by_key(|(_, v)| v.0)
                    .map(|(id, _)| *id)
            {
                self.cache.remove(&old);
            }
            self.cache.insert(uuid, (now, label));
        }
    }
}
