use mod_api::*;
use std::collections::BTreeMap;

/// Show only players the server already includes in its locator data.
pub fn update(host: &dyn ClientHost, labels: &mut Vec<String>) {
    let Some(me) = host.local_player() else {
        return;
    };
    let Some([x, _, z]) = me.entity().position(host) else {
        return;
    };
    let session = host.client_session();
    let Some(waypoints) = session.client_waypoints() else {
        return;
    };
    if waypoints.entries.is_empty() {
        return;
    }
    let Some(tab) = session.client_tab_list() else {
        return;
    };
    let names: BTreeMap<_, _> = tab.entries.into_iter().map(|e| (e.uuid, e.name)).collect();
    for (name, target) in waypoints
        .entries
        .into_iter()
        .filter_map(|w| match w.id {
            ClientWaypointId::Uuid(uuid) if uuid != me.uuid() => {
                Some((names.get(&uuid)?, w.target))
            }
            _ => None,
        })
        .take(5)
    {
        let (bearing, distance) = match target {
            ClientWaypointTarget::Block(p) => {
                direction(f64::from(p.x) + 0.5 - x, f64::from(p.z) + 0.5 - z)
            }
            ClientWaypointTarget::Chunk([cx, cz]) => {
                direction(f64::from(cx) * 16. + 8. - x, f64::from(cz) * 16. + 8. - z)
            }
            ClientWaypointTarget::Azimuth(rad) => (f64::from(rad).to_degrees() + 180., None),
            _ => continue,
        };
        let compass = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
            [((bearing.rem_euclid(360.) / 45.).round() as usize) % 8];
        labels.push(match distance {
            Some(d) => format!("{name}  {compass}  {d:.0} m"),
            None => format!("{name}  {compass}"),
        });
    }
}

fn direction(dx: f64, dz: f64) -> (f64, Option<f64>) {
    (dx.atan2(-dz).to_degrees(), Some(dx.hypot(dz)))
}
