//! Resolve only consenting party profiles against the players in this client's level.
use mod_api::ClientHost;
use serde::Serialize;
use std::collections::BTreeMap;

#[derive(Serialize)]
pub struct Hearing {
    uuid: String,
    gains: BTreeMap<String, u8>,
}

pub fn hearing(host: &dyn ClientHost, peers: &[String]) -> Option<Hearing> {
    let player = host.local_player()?;
    let mut report = Hearing {
        uuid: format!("{:032x}", player.uuid()),
        gains: BTreeMap::new(),
    };
    if peers.is_empty() {
        return Some(report);
    }
    let entity = player.entity();
    let pos = entity.position(host)?;
    let profiles: BTreeMap<_, _> = host
        .client_session()
        .client_tab_list()?
        .entries
        .into_iter()
        .filter_map(|entry| {
            let id = format!("{:032x}", entry.uuid);
            (entry.uuid != player.uuid() && peers.contains(&id)).then_some((entry.name, id))
        })
        .collect();
    if profiles.is_empty() {
        return Some(report);
    }
    let entities =
        entity
            .level(host)?
            .entities_in(host, pos.map(|x| x - 32.), pos.map(|x| x + 32.))?;
    for other in entities.into_iter().rev().take(128) {
        if other == entity {
            continue;
        }
        let Some(name) = other.name(host) else {
            continue;
        };
        let Some(id) = profiles.get(&name) else {
            continue;
        };
        if !other
            .kind(host)
            .is_some_and(|k| k.id(host) == "minecraft:player")
        {
            continue;
        }
        let Some([x, y, z]) = other.position(host) else {
            continue;
        };
        let distance = ((x - pos[0]).powi(2) + (y - pos[1]).powi(2) + (z - pos[2]).powi(2)).sqrt();
        if distance < 32. {
            let gain = ((32. - distance) / 28.).clamp(0., 1.);
            report.gains.insert(id.clone(), (gain * 255.).round() as u8);
        }
    }
    Some(report)
}
