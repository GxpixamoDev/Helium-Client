//! The official client's home. Geometry is in title GUI units so pointer, keyboard,
//! controller and narration all use the same rectangles, at every GUI scale.
use super::*;
use crate::ui_theme::{Face, Ui, color::hex};
use std::sync::OnceLock;

static SHOP: OnceLock<&'static str> = OnceLock::new();
pub fn set_home_store(url: &'static str) {
    let _ = SHOP.set(url);
}
pub(super) fn active() -> bool {
    SHOP.get().is_some() && crate::menu_style::get().fonts.is_some()
}
pub(super) fn store_action() -> Action {
    SHOP.get()
        .map_or(Action::None, |url| Action::OpenUri((*url).into()))
}
pub(super) const COSMETICS: u8 = 120;
pub(super) const SCREENSHOTS: u8 = 121;
pub(super) const STORE: u8 = 122;
pub(super) const PROFILE: u8 = 123;
pub(super) const REPLAY: u8 = 124;
pub(super) const PVP: u8 = 125;
pub(super) const PACKS: u8 = 126;
pub(super) const CREDITS: u8 = 127;

pub(super) fn icon_only(id: u8) -> bool {
    matches!(id, 3 | 5 | 6 | 7 | 8 | 9 | PVP | PACKS)
}

/// Scale the reference composition as one unit. Portrait and split-screen keep the
/// primary column centered, with the tools above it and the rail against the edge.
fn unit(w: f32, h: f32) -> f32 {
    (h / 900.0).min(w / 780.0)
}
pub(super) fn buttons(title: &Title, w: f32, h: f32) -> Vec<Button> {
    let u = unit(w, h);
    let cx = w * 0.5;
    let cy = h * 0.5;
    let mut list = Vec::with_capacity(17);
    let mut add = |id, agent, key, fallback, x, y, width, height, enabled| {
        list.push(Button {
            x,
            y,
            w: width,
            h: height,
            id,
            agent_id: Some(agent),
            enabled,
            label: lang::get_or(key, fallback),
            icon: None,
            trailing: None,
            action: match id {
                2 => Some(crate::widgets::Action::Exit),
                3 => Some(crate::widgets::Action::Options),
                _ => None,
            },
        });
    };
    for (i, (id, agent, key, fallback)) in [
        (1, "singleplayer", "menu.singleplayer", "Singleplayer"),
        (4, "multiplayer", "menu.multiplayer", "Multiplayer"),
        (
            COSMETICS,
            "cosmetics",
            "horizon.extras.header.cosmetics",
            "Cosmetics",
        ),
        (
            SCREENSHOTS,
            "screenshots",
            "horizon.home.screenshots",
            "Screenshots",
        ),
        (STORE, "store", "horizon.home.store", "Store"),
    ]
    .into_iter()
    .enumerate()
    {
        add(
            id,
            agent,
            key,
            fallback,
            cx - 152.0 * u,
            cy + (-104.0 + 67.0 * i as f32) * u,
            304.0 * u,
            54.0 * u,
            id != 4 || title.allows_multiplayer,
        );
    }
    add(
        2,
        "quit-game",
        "menu.quit",
        "Quit Game",
        cx - 118.0 * u,
        h - 130.0 * u,
        236.0 * u,
        54.0 * u,
        true,
    );
    let right = w - (w * 0.066).min(105.0 * u);
    let top = 66.0 * u;
    let account = if title.home_user.is_empty() {
        lang::get_or("horizon.home.profile", "Profile")
    } else {
        title.home_user.clone()
    };
    add(
        PROFILE,
        "profile",
        "horizon.home.profile",
        "Profile",
        right - 454.0 * u,
        top,
        142.0 * u,
        54.0 * u,
        true,
    );
    for (i, (id, agent, key, fallback)) in [
        (9, "mods", "horizon.mods.screen.title", "Mods"),
        (5, "friends", "gui.friends.open", "Friends"),
        (3, "options", "menu.options", "Options"),
        (6, "language", "options.language", "Language"),
        (
            7,
            "accessibility-settings",
            "options.accessibility",
            "Accessibility",
        ),
    ]
    .into_iter()
    .enumerate()
    {
        add(
            id,
            agent,
            key,
            fallback,
            right - (310.0 - 64.0 * i as f32) * u,
            top,
            54.0 * u,
            54.0 * u,
            id != 5 || crate::net::joins_friends(),
        );
    }
    for (i, (id, agent, key, fallback)) in [
        (8, "minecraft-realms", "menu.online", "Minecraft Realms"),
        (PVP, "pvp", "horizon.pages.pvp", "PvP & HUD"),
        (
            PACKS,
            "resource-packs",
            "options.resourcepack",
            "Resource Packs",
        ),
    ]
    .into_iter()
    .enumerate()
    {
        add(
            id,
            agent,
            key,
            fallback,
            9.0 * u,
            cy + (-82.0 + 63.0 * i as f32) * u,
            43.0 * u,
            43.0 * u,
            id != 8 || title.allows_multiplayer,
        );
    }
    // The card has room beside the center stack on wide views. On narrow views
    // it becomes an icon on the rail, keeping Replay Studio reachable.
    let wide = w >= 1050.0 * u;
    let card = if wide {
        [right - 270.0 * u, h - 258.0 * u, 270.0 * u, 150.0 * u]
    } else {
        [9.0 * u, cy + 107.0 * u, 43.0 * u, 43.0 * u]
    };
    add(
        REPLAY,
        "replay-studio",
        "horizon.pages.studio",
        "Replay Studio",
        card[0],
        card[1],
        card[2],
        card[3],
        true,
    );
    add(
        CREDITS,
        "credits",
        "credits_and_attribution.button.credits",
        "Credits",
        cx - 175.0 * u,
        h - 64.0 * u,
        350.0 * u,
        30.0 * u,
        true,
    );
    if let Some(profile) = list.iter_mut().find(|b| b.id == PROFILE) {
        profile.label = account;
    }
    list
}

fn glyph(
    batch: &mut HudBatch,
    atlas: &HudAtlas,
    index: usize,
    x: f32,
    y: f32,
    size: f32,
    color: u32,
) {
    if let Some(mut r) = atlas.sprites.get("horizon/home-controls").copied() {
        let step = (r.u1 - r.u0) / 17.0;
        r.u0 += step * index as f32;
        r.u1 = r.u0 + step;
        batch.rect_uv(x, y, size, size, r, color);
    }
}

pub(super) fn backdrop(title: &Title, atlas: &HudAtlas, batch: &mut HudBatch, w: f32, h: f32) {
    let u = unit(w, h);
    let cx = w * 0.5;
    let cy = h * 0.5;
    let bw = w.max(h * 16.0 / 9.0);
    let bh = bw * 9.0 / 16.0;
    batch.sprite_scaled(
        atlas,
        "horizon/home-landscape",
        (w - bw) * 0.5,
        (h - bh) * 0.5,
        bw,
        bh,
        u32::MAX,
    );
    batch.fill_gradient(
        atlas,
        (0.0, 0.0, w, h * 0.55),
        hex(0x020305, 225),
        hex(0x050607, 58),
    );
    batch.fill_gradient(
        atlas,
        (0.0, h * 0.55, w, h * 0.45),
        hex(0x050607, 58),
        hex(0x020304, 176),
    );
    let brand = lang::get_or("horizon.home.brand", "HELIUM CLIENT");
    let mut ui = Ui::new(atlas, batch, (0.0, 0.0));
    let k = ui.w / w;
    let s = k * u;
    let font = Face::SemiBold;
    let text_w = ui.measure(font, 25.0 * s, &brand);
    let left = (cx * k - (text_w + 76.0 * s) * 0.5) / k;
    ui.text_line(
        font,
        25.0 * s,
        66.0 * s,
        (left + 76.0 * u) * k,
        (cy - 214.0 * u) * k,
        u32::MAX,
        &brand,
    );
    ui.rounded(
        -10.0 * s,
        (cy - 104.0 * u) * k,
        72.0 * s,
        if w >= 1050.0 * u {
            210.0 * s
        } else {
            274.0 * s
        },
        8.0 * s,
        hex(0x0c1014, 245),
    );
    ui.finish();
    glyph(batch, atlas, 16, left, cy - 214.0 * u, 66.0 * u, u32::MAX);
    title.credits_button.set([0.0; 4]);
}

pub(super) fn paint(atlas: &HudAtlas, batch: &mut HudBatch, b: &Button, hover: bool) {
    let (w, h) = (batch.width.ceil(), batch.height.ceil());
    let u = unit(w, h);
    let is_card = b.id == REPLAY && b.w > b.h * 1.2;
    let gui_w = batch.width;
    let mut ui = Ui::new(atlas, batch, (0.0, 0.0));
    let k = ui.w / gui_w;
    let s = k * u;
    let (x, y, bw, bh) = (b.x * k, b.y * k, b.w * k, b.h * k);
    let white = if b.enabled {
        hex(0xf3f4f5, 255)
    } else {
        hex(0x909399, 255)
    };
    let (plate, outline) = match b.id {
        STORE => (0xb72b37, 0xd8454c),
        2 => (0x331c20, 0x472326),
        8 => (0x4c354f, 0x8a5985),
        PVP => (0x20414b, 0x3b6970),
        PACKS => (0x41374f, 0x685a83),
        _ => (0x101316, 0x20262b),
    };
    if b.id != CREDITS {
        let start = ui.batch.vertices.len();
        ui.rounded(
            x,
            y,
            bw,
            bh,
            6.0 * s,
            hex(if hover { 0x343b43 } else { plate }, 250),
        );
        if b.id == STORE {
            for vertex in &mut ui.batch.vertices[start..] {
                let t = ((vertex.pos[0] - b.x) / b.w).clamp(0.0, 1.0);
                let red = if hover {
                    249.0 - 122.0 * t
                } else {
                    223.0 - 166.0 * t
                };
                vertex.color = rgba(
                    red as u8,
                    (51.0 - 24.0 * t) as u8,
                    (61.0 - 28.0 * t) as u8,
                    255,
                );
            }
        }
        ui.border(
            x,
            y,
            bw,
            bh,
            6.0 * s,
            hex(if hover { 0xd9dde1 } else { outline }, 255),
        );
    }
    if is_card {
        ui.batch.sprite_scaled(
            atlas,
            "horizon/home-replay",
            b.x + 3.0 * u,
            b.y + 3.0 * u,
            b.w - 6.0 * u,
            b.h - 6.0 * u,
            u32::MAX,
        );
        ui.batch.fill_gradient(
            atlas,
            (
                b.x + 3.0 * u,
                b.y + b.h * 0.28,
                b.w - 6.0 * u,
                b.h * 0.72 - 3.0 * u,
            ),
            hex(0x101019, 0),
            hex(0x100f19, 238),
        );
        ui.text_line(
            Face::SemiBold,
            19.0 * s,
            40.0 * s,
            x + 17.0 * s,
            y + bh - 48.0 * s,
            white,
            &b.label,
        );
        glyph(
            ui.batch,
            atlas,
            14,
            b.x + b.w - 34.0 * u,
            b.y + b.h - 35.0 * u,
            20.0 * u,
            white,
        );
    } else if b.id == CREDITS {
        let version = format!(
            "{}  ·  {}",
            lang::get_or("horizon.home.version", "Helium • Rust Edition"),
            horizon_core::VANILLA_VERSION
        );
        ui.text_centered(
            Face::Medium,
            14.0 * s,
            x + bw * 0.5,
            y + 3.0 * s,
            hex(if hover { 0xffffff } else { 0xa0a1a3 }, 255),
            &version,
        );
    } else {
        let icon = match b.id {
            1 | PROFILE => 0,
            4 => 1,
            COSMETICS => 2,
            SCREENSHOTS => 3,
            STORE => 4,
            9 => 5,
            5 => 6,
            3 => 7,
            6 => 8,
            7 => 15,
            8 => 10,
            PVP => 11,
            PACKS => 12,
            REPLAY => 13,
            _ => 0,
        };
        if icon_only(b.id) || b.id == REPLAY {
            let side = if matches!(b.id, 8 | PVP | PACKS) {
                25.0
            } else {
                22.0
            } * u;
            glyph(
                ui.batch,
                atlas,
                icon,
                b.x + (b.w - side) * 0.5,
                b.y + (b.h - side) * 0.5,
                side,
                white,
            );
        } else {
            let label = if matches!(b.id, 2 | STORE) {
                b.label.to_uppercase()
            } else {
                b.label.clone()
            };
            let room = if b.id == 2 {
                bw - 12.0 * s
            } else {
                bw - 43.0 * s
            };
            let size = ui.fit(
                Face::SemiBold,
                (if b.id == PROFILE { 15.0 } else { 18.0 }) * s,
                &label,
                room,
            );
            let text_w = ui.measure(Face::SemiBold, size, &label);
            let extra = if b.id == 2 { 0.0 } else { 28.0 * s };
            let start = x + (bw - text_w - extra) * 0.5;
            if b.id != 2 {
                glyph(
                    ui.batch,
                    atlas,
                    icon,
                    start / k,
                    b.y + (b.h - 19.0 * u) * 0.5,
                    19.0 * u,
                    white,
                );
            }
            ui.text_line(
                Face::SemiBold,
                size,
                bh,
                start + extra,
                y,
                if b.id == 2 { hex(0xff515a, 255) } else { white },
                &label,
            );
        }
    }
    ui.finish();
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn all_home_targets_fit_without_overlap_in_wide_and_narrow_windows() {
        let temp = tempfile::tempdir().unwrap();
        let title = Title::new(temp.path().join("saves"), temp.path(), "");
        for (width, height) in [(1600.0, 900.0), (320.0, 240.0), (270.0, 480.0)] {
            let buttons = buttons(&title, width, height);
            for (i, b) in buttons.iter().enumerate() {
                assert!(b.x >= 0.0 && b.y >= 0.0 && b.x + b.w <= width && b.y + b.h <= height);
                for other in &buttons[i + 1..] {
                    assert!(
                        b.x + b.w <= other.x
                            || other.x + other.w <= b.x
                            || b.y + b.h <= other.y
                            || other.y + other.h <= b.y,
                        "{} overlaps {}",
                        b.label,
                        other.label
                    );
                }
            }
        }
    }
}
