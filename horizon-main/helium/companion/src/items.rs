// Client-only inventory reads. Nothing here moves a stack or sends an inventory packet.
use mod_api::*;
use std::collections::BTreeMap;

fn label(host: &dyn ClientHost, id: &str) -> String {
    let key = id.replace(':', ".");
    host.translate(&format!("item.{key}"))
        .or_else(|| host.translate(&format!("block.{key}")))
        .unwrap_or_else(|| {
            id.split_once(':')
                .map_or(id, |(_, name)| name)
                .replace('_', " ")
        })
}

pub fn counts(host: &dyn ClientHost, held: bool, totems: bool, labels: &mut Vec<String>) {
    let Some(player) = host.local_player() else {
        return;
    };
    let Some(living) = host.living(player.entity()) else {
        return;
    };
    let selected = held
        .then(|| living.hand_item(host, Hand::Main))
        .flatten()
        .map(|s| s.item());
    let Some(items) = player.inventory(host) else {
        return;
    };
    let offhand = living.hand_item(host, Hand::Off);
    let mut held_count = 0u64;
    let mut totem_count = 0u64;
    for stack in items.iter().chain(offhand.iter()) {
        if selected == Some(stack.item()) {
            held_count += u64::from(stack.count());
        }
        if totems && stack.item().id(host) == "minecraft:totem_of_undying" {
            totem_count += u64::from(stack.count());
        }
    }
    if let Some(item) = selected {
        labels.push(format!("{}  ×{held_count}", label(host, &item.id(host))));
    }
    if totems {
        labels.push(format!("Totems  {totem_count}"));
    }
}

pub fn tooltip(
    host: &dyn ClientHost,
    event: &mut RenderTooltipGatherComponentsEvent<'_>,
    contents: bool,
    details: bool,
) {
    let stack = event.stack;
    if contents
        && let Some(patch) = stack.components()
        && let Some(Tag::List(slots)) = patch.as_nbt().get(&"minecraft:container".into())
    {
        let mut totals = BTreeMap::<String, u64>::new();
        for slot in slots.iter().take(256) {
            let Some(item) = slot.get("item") else {
                continue;
            };
            let Some(Tag::String(id)) = item.get("id") else {
                continue;
            };
            let count = match item.get("count") {
                Some(Tag::Int(v)) => *v,
                Some(Tag::Byte(v)) => i32::from(*v),
                None => 1,
                _ => continue,
            };
            if count > 0 {
                *totals.entry(id.to_string_lossy()).or_default() += count as u64;
            }
        }
        for (id, n) in totals.iter().take(8) {
            event.elements.push(TooltipElement::Text(
                Text::literal(format!("{} ×{n}", label(host, id))),
                0xffd7c9ff,
            ));
        }
        if totals.len() > 8 {
            event.elements.push(TooltipElement::Text(
                Text::literal(format!("+{} other item types", totals.len() - 8)),
                0xffb8b3c8,
            ));
        }
    }
    if details {
        event.elements.push(TooltipElement::Text(
            Text::literal(stack.item().id(host)),
            0xffaaa3bf,
        ));
        if stack.is_damaged() {
            event.elements.push(TooltipElement::Text(
                Text::literal(format!("Durability used: {}", stack.damage())),
                0xffb8b3c8,
            ));
        }
    }
}
