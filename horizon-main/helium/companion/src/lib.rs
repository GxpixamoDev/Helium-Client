mod camera;
mod chat;
mod hotbar;
mod items;
mod location;
mod markers;
mod nearby;
mod party;
mod quick_text;
mod screens;
mod tiers;
mod tracker;

use markers::Markers;
use mod_api::client::widgets::{Outcome, Widgets};
use mod_api::*;
use party::Link;
use screens::{Page, Screen as CompanionScreen};
use std::{collections::BTreeSet, sync::Mutex};

const ID: &str = "helium_companion";
const SETTINGS: &[(&str, bool)] = &[
    ("block", true),
    ("entity", true),
    ("direction", false),
    ("world_clock", false),
    ("minimap", false),
    ("map_round", true),
    ("map_rotate", false),
    ("saturation", false),
    ("ping", true),
    ("tiers", false),
    ("death", false),
    ("light", false),
    ("ride_view", false),
    ("quiet_recipes", false),
    ("quiet_tutorials", false),
    ("player_model", false),
    ("inventory_count", false),
    ("totem_count", false),
    ("container_preview", false),
    ("item_details", false),
    ("locator_players", false),
    ("reduce_loud", false),
    ("mount_motion", false),
    ("frame_stats", false),
];

#[derive(Default)]
struct State {
    last_poll: u64,
    last_settings: Option<u64>,
    enabled: BTreeSet<&'static str>,
    camera: camera::Perspective,
    map: Option<Minimap>,
    hotbar: hotbar::Hotbar,
    quick_text: quick_text::QuickText,
    labels: Vec<String>,
    tiers: tiers::Tiers,
    started: Option<u64>,
    elapsed: u64,
    markers: Markers,
    location: location::Location,
    link: Option<Link>,
    open_page: Option<Page>,
    page: Page,
    screen: Option<CompanionScreen>,
    message: Option<String>,
}

#[derive(Default)]
struct Companion(Mutex<State>);

fn notice(host: &mut dyn ClientHost, key: &str) {
    let _ = host.chat_line(Text::translate(key, vec![]));
}

impl State {
    fn update_hud(&mut self, host: &dyn ClientHost, now: u64) {
        if self
            .last_settings
            .is_none_or(|last| now.saturating_sub(last) >= 1000)
        {
            self.last_settings = Some(now);
            self.enabled.clear();
            for &(key, fallback) in SETTINGS {
                if host.setting_bool(key).unwrap_or(fallback) {
                    self.enabled.insert(key);
                }
            }
            self.map = self.enabled.contains("minimap").then(|| Minimap {
                corner: match host.setting_choice("map_corner").unwrap_or(1) {
                    0 => Corner::TopLeft,
                    2 => Corner::BottomLeft,
                    3 => Corner::BottomRight,
                    _ => Corner::TopRight,
                },
                size: host.setting_f64("map_size").unwrap_or(64.) as f32,
                blocks_per_pixel: host.setting_f64("map_scale").unwrap_or(2.) as f32,
                rotate: self.enabled.contains("map_rotate"),
                round: self.enabled.contains("map_round"),
            });
        }
        self.labels.clear();
        let block = self.enabled.contains("block");
        let entity_info = self.enabled.contains("entity");
        let direction = self.enabled.contains("direction");
        let saturation = self.enabled.contains("saturation");
        let light = self.enabled.contains("light");
        if block || entity_info {
            match host.crosshair_target() {
                Some(CrosshairTarget::Block { pos, .. }) if block => {
                    if let Some(key) = host.lit_block_name([pos.x, pos.y, pos.z]) {
                        let id = key.id(host);
                        let label = host
                            .translate(&format!("block.{}", id.replace(':', ".")))
                            .unwrap_or(id);
                        self.labels
                            .push(format!("{label}  ({}, {}, {})", pos.x, pos.y, pos.z));
                    }
                }
                Some(CrosshairTarget::Entity { entity, .. }) if entity_info => {
                    if let Some(kind) = entity.kind(host) {
                        let id = kind.id(host);
                        let label = host
                            .translate(&format!("entity.{}", id.replace(':', ".")))
                            .unwrap_or(id);
                        self.labels.push(label);
                    }
                }
                _ => {}
            }
        }
        if (direction || saturation || light)
            && let Some(player) = host.local_player()
        {
            if light
                && let (Some(level), Some(pos)) = (
                    player.entity().level(host),
                    player.entity().block_position(host),
                )
                && let (Some(block), Some(sky)) = (
                    level.brightness(host, LightLayer::Block, pos),
                    level.brightness(host, LightLayer::Sky, pos),
                )
            {
                let label = host.translate("helium_companion.light").unwrap_or_default();
                self.labels.push(format!("{label}  {block} / {sky}"));
            }
            if direction && let Some([yaw, _]) = player.entity().rotation(host) {
                let bearing = (yaw + 180.).rem_euclid(360.);
                let direction = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
                    [((bearing / 45.).round() as usize) % 8];
                self.labels.push(format!("{direction}  {bearing:.0}°"));
            }
            if saturation && let Some(food) = player.food(host) {
                let label = host.translate("helium_companion.food").unwrap_or_default();
                self.labels.push(format!("{label}  {:.1}", food.saturation));
            }
        }
        if self.enabled.contains("world_clock")
            && let Some(clock) = host.clock()
        {
            let ticks = (clock.day_time.rem_euclid(24000) + 6000) % 24000;
            let label = host
                .translate("helium_companion.world_clock")
                .unwrap_or_default();
            self.labels.push(format!(
                "{label}  {:02}:{:02}",
                ticks / 1000,
                ticks % 1000 * 60 / 1000
            ));
        }
        if self.started.is_some() || self.elapsed > 0 {
            let ms = self.elapsed + self.started.map_or(0, |at| now.saturating_sub(at));
            self.labels.push(format!(
                "{:02}:{:02}.{:01}",
                ms / 60000,
                ms / 1000 % 60,
                ms / 100 % 10
            ));
        }
        if self.enabled.contains("inventory_count") || self.enabled.contains("totem_count") {
            items::counts(
                host,
                self.enabled.contains("inventory_count"),
                self.enabled.contains("totem_count"),
                &mut self.labels,
            );
        }
        if self.enabled.contains("locator_players") {
            tracker::update(host, &mut self.labels);
        }
        if self.enabled.contains("frame_stats")
            && let Some(stats) = host.client_session().client_frame_stats()
            && let Some(ns) = stats.frame_time_ns
        {
            self.labels.push(format!(
                "{:.0} FPS  {:.1} ms",
                stats.fps,
                ns as f64 / 1_000_000.
            ));
        }
        if self.enabled.contains("mount_motion")
            && let Some(mount) = host.local_player().and_then(|p| p.entity().vehicle(host))
            && let Some([vx, _, vz]) = mount.velocity(host)
        {
            self.labels
                .push(format!("Mount  {:.1} m/s", vx.hypot(vz) * 20.));
        }
        self.markers.update(host, self.enabled.contains("death"));
        if let Some(label) = &self.location.label {
            self.labels.push(label.clone());
        }
    }
}

impl Companion {
    fn input(&self, host: &dyn ClientHost, action: impl FnOnce(&mut Widgets) -> Outcome) -> Flow {
        if host.mod_screen() != Some(ID) {
            return Flow::Continue;
        }
        let mut state = self.0.lock().unwrap();
        let Some(screen) = &mut state.screen else {
            return Flow::Continue;
        };
        let (outcome, message) = screen.input(action);
        if let Some(message) = message {
            state.message = Some(message);
        }
        if outcome.handled() {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }
}

#[mod_api::horizon_mod]
impl Hooks for Companion {
    fn register(&self, reg: &mut dyn Registrar, _: &RegistrationContext) {
        for (name, default) in [
            ("zoom", "key.keyboard.z"),
            ("party", "key.keyboard.unknown"),
            ("keys", "key.keyboard.unknown"),
            ("snap", "key.keyboard.unknown"),
            ("timer", "key.keyboard.unknown"),
        ]
        .into_iter()
        .chain(quick_text::KEYS.map(|key| (key, "key.keyboard.unknown")))
        {
            let _ = reg.register_key_mapping(
                KeyRegistration::new(name, default)
                    .context(KeyConflictContext::InGame)
                    .label(&format!("{ID}.key.{name}")),
            );
        }
        let _ = reg.register_setting(SettingSpec::range(
            "zoom_factor",
            format!("{ID}.zoom_factor"),
            2.,
            12.,
            1.,
            4.,
        ));
        for (key, min, max, step, default) in [
            ("map_size", 64., 128., 32., 64.),
            ("map_scale", 0.5, 4., 0.5, 2.),
        ] {
            let _ = reg.register_setting(SettingSpec::range(
                key,
                format!("{ID}.{key}"),
                min,
                max,
                step,
                default,
            ));
        }
        let _ = reg.register_setting(SettingSpec::choice(
            "map_corner",
            format!("{ID}.map_corner"),
            ["top_left", "top_right", "bottom_left", "bottom_right"].map(|s| format!("{ID}.{s}")),
            1,
        ));
        for &(key, default) in SETTINGS {
            let _ = reg.register_setting(SettingSpec::toggle(key, format!("{ID}.{key}"), default));
        }
    }

    fn minimap(&self, _: &dyn ClientHost, _: &mut MinimapEvent) -> Option<Minimap> {
        self.0.lock().unwrap().map
    }

    fn zoom(&self, host: &dyn ClientHost, _: &mut ZoomEvent) -> Option<Zoom> {
        if !host.is_down(ID, "zoom") {
            return None;
        }
        let factor = host.setting_f64("zoom_factor").unwrap_or(4.) as f32;
        Some(Zoom {
            factor,
            smooth: true,
            turn: 1. / factor,
        })
    }

    fn register_client_commands(
        &self,
        _: &mut dyn ClientHost,
        event: &mut RegisterClientCommandsEvent<'_>,
    ) {
        for usage in [
            "helium_waypoint set [name:word]",
            "helium_waypoint clear [name:word]",
            "helium_waypoint list",
            "helium_timer start",
            "helium_timer pause",
            "helium_timer reset",
            "helium_party <link:word>",
            "helium_chat",
            "helium_location",
            "helium_keys",
            "helium_quick <slot:integer> [message:text]",
            "helium_lock <slot:word>",
        ] {
            event.commands.push(Command::new(usage));
        }
    }

    fn command(&self, host: &mut dyn ClientHost, event: &mut CommandEvent<'_>) -> Flow {
        let mut state = self.0.lock().unwrap();
        match event.command {
            "helium_waypoint list" => {
                let summary = state.markers.summary(host);
                if summary.is_empty() {
                    notice(host, "helium_companion.marker_none");
                } else {
                    let _ = host.chat_line(Text::literal(summary));
                }
            }
            cmd if cmd.starts_with("helium_waypoint ") => {
                let mut words = cmd.split_whitespace().skip(1);
                let action = words.next().unwrap_or("");
                let name = words.next().unwrap_or("Home");
                let msg = if words.next().is_some() {
                    "helium_companion.marker_usage"
                } else {
                    state.markers.edit(host, action, name)
                };
                notice(host, msg);
            }
            "helium_timer start" => {
                state.started.get_or_insert_with(|| host.millis());
            }
            "helium_timer pause" => {
                if let Some(at) = state.started.take() {
                    state.elapsed += host.millis().saturating_sub(at);
                }
            }
            cmd if cmd == "helium_quick" || cmd.starts_with("helium_quick ") => {
                let result = state
                    .quick_text
                    .edit(host, cmd.strip_prefix("helium_quick").unwrap_or("").trim());
                notice(host, result.err().unwrap_or("helium_companion.quick_saved"));
            }
            "helium_keys" => state.open_page = Some(Page::Keys),
            "helium_timer reset" => {
                state.started = None;
                state.elapsed = 0;
            }
            "helium_party off" => {
                state.link = None;
                notice(host, "helium_companion.party_left");
            }
            cmd if cmd.starts_with("helium_lock ") => {
                let line = state
                    .hotbar
                    .edit(host, cmd.trim_start_matches("helium_lock ").trim());
                let _ = host.chat_line(line);
            }
            "helium_location" => {
                if let Err(key) = state.location.request(host) {
                    notice(host, key);
                }
            }
            "helium_chat" => {
                if state.link.is_some() {
                    state.screen = None;
                    state.open_page = Some(Page::Party);
                } else {
                    notice(host, "helium_companion.party_enable");
                }
            }
            cmd if cmd.starts_with("helium_party ") => {
                state.link = Link::attach(host, cmd.trim_start_matches("helium_party ").trim());
                notice(
                    host,
                    if state.link.is_some() {
                        "helium_companion.party_linked"
                    } else {
                        "helium_companion.party_enable"
                    },
                );
            }
            _ => return Flow::Continue,
        }
        Flow::Cancel
    }

    fn key_mapping_pre(
        &self,
        host: &mut dyn ClientHost,
        event: &mut KeyMappingPreEvent<'_>,
    ) -> Flow {
        if event.pressed && event.mapping == "key.drop" {
            self.0.lock().unwrap().hotbar.drop_key(host)
        } else {
            Flow::Continue
        }
    }

    fn client_tick_post(&self, host: &mut dyn ClientHost, _: &mut ClientTickPostEvent) {
        let mut state = self.0.lock().unwrap();
        if !host.playing() && host.mod_screen() != Some(ID) {
            return;
        }
        if host.playing() {
            state.quick_text.tick(host);
        }
        let riding = state.enabled.contains("ride_view");
        state.camera.update(host, riding);
        if host.consume_click(ID, "timer") {
            let now = host.millis();
            if let Some(at) = state.started.take() {
                state.elapsed += now.saturating_sub(at);
            } else {
                state.started = Some(now);
            }
        }
        if host.consume_click(ID, "party") && state.link.is_some() {
            state.open_page = Some(Page::Party);
        }
        if host.consume_click(ID, "keys") {
            state.open_page = Some(Page::Keys);
        }
        if let Some(page) = state.open_page.take() {
            state.page = page;
            state.screen = None;
            drop(state);
            host.mod_screen_open(ID);
            state = self.0.lock().unwrap();
        }
        if let Some(message) = state.message.take() {
            match state
                .link
                .as_mut()
                .ok_or("helium_companion.party_enable")
                .and_then(|link| link.send(host, &message))
            {
                Ok(()) => {
                    state.screen = None;
                    drop(state);
                    host.mod_screen_close(ID);
                    state = self.0.lock().unwrap();
                }
                Err(key) => notice(host, key),
            }
        }
        let now = host.millis();
        if now.saturating_sub(state.last_poll) < 200 {
            return;
        }
        state.last_poll = now;
        if state.enabled.contains("tiers") {
            state.tiers.poll(host, now);
        }
        if let Some(link) = &mut state.link
            && !link.poll(host)
        {
            state.link = None;
            notice(host, "helium_companion.party_left");
        }
        state.update_hud(host, now);
    }

    fn client_level_unload(&self, host: &mut dyn ClientHost, _: &mut ClientLevelUnloadEvent<'_>) {
        let mut state = self.0.lock().unwrap();
        state.camera.reset(host);
        state.open_page = None;
        state.markers = Markers::default();
        state.location = location::Location::default();
        state.labels.clear();
        state.screen = None;
        state.message = None;
    }

    fn gui_render_post(&self, host: &dyn ClientHost, event: &mut GuiRenderPostEvent<'_>) {
        if event.gui_hidden || !host.playing() {
            return;
        }
        let state = self.0.lock().unwrap();
        let [width, height] = event.batch.size();
        if state.enabled.contains("player_model")
            && let Some(player) = host.local_player()
        {
            let rect = [5., height * 0.5 - 30., 43., height * 0.5 + 30.];
            let view = GuiEntityView::new(
                rect,
                25.,
                0.,
                GuiEntityLook::Turned {
                    yaw: 12.,
                    pitch: 0.,
                },
            );
            let _ = event
                .batch
                .entity(&GuiEntity::existing(player.entity()), view);
        }
        let top = state
            .map
            .filter(|m| m.corner == Corner::TopRight)
            .map_or(8., |m| m.size + 12.);
        for (i, text) in state.labels.iter().enumerate() {
            let x = (width - event.batch.text_width(text) - 6.).max(2.);
            event
                .batch
                .text(text, [x, top + i as f32 * 10.], 0xffede8ff, true);
        }
    }

    fn render_level_stage(&self, _: &dyn ClientHost, event: &mut RenderLevelStageEvent<'_>) {
        if event.stage == RenderLevelStage::AfterLevel {
            let state = self.0.lock().unwrap();
            state.markers.draw(event.draw);
        }
    }

    fn client_chat_received(
        &self,
        host: &mut dyn ClientHost,
        event: &mut ClientChatReceivedEvent<'_>,
    ) -> Flow {
        if event.system && !event.overlay {
            let mut state = self.0.lock().unwrap();
            if state.location.waiting(host.millis())
                && let Ok(line) = host.text_string(event.message)
            {
                state.location.accept(&line);
            }
        }
        Flow::Continue
    }

    fn render_tooltip_gather_components(
        &self,
        host: &dyn ClientHost,
        event: &mut RenderTooltipGatherComponentsEvent<'_>,
    ) -> Flow {
        let state = self.0.lock().unwrap();
        items::tooltip(
            host,
            event,
            state.enabled.contains("container_preview"),
            state.enabled.contains("item_details"),
        );
        Flow::Continue
    }

    fn play_sound(&self, _: &dyn LoopContext, event: &mut PlaySoundEvent<'_>) {
        if self.0.lock().unwrap().enabled.contains("reduce_loud")
            && let Some(sound) = event.sound.as_mut()
            && matches!(
                sound.identifier.as_str(),
                "minecraft:entity.lightning_bolt.thunder"
                    | "minecraft:entity.generic.explode"
                    | "entity.lightning_bolt.thunder"
                    | "entity.generic.explode"
            )
        {
            sound.volume *= 0.25;
        }
    }

    fn toast_add(&self, _: &dyn ClientHost, event: &mut ToastAddEvent<'_>) -> Flow {
        let state = self.0.lock().unwrap();
        if (event.kind == ToastKind::Recipe && state.enabled.contains("quiet_recipes"))
            || (event.kind == ToastKind::Tutorial && state.enabled.contains("quiet_tutorials"))
        {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    fn tab_list_latency_width(&self, _: &dyn ClientHost, event: &mut TabListLatencyWidthEvent) {
        let state = self.0.lock().unwrap();
        if state.enabled.contains("ping") {
            event.width = event.width.max(44);
        }
        if state.enabled.contains("tiers") {
            event.width = event.width.saturating_add(29);
        }
    }

    fn tab_list_latency_draw(
        &self,
        _: &dyn ClientHost,
        event: &mut TabListLatencyDrawEvent<'_>,
    ) -> Flow {
        let mut state = self.0.lock().unwrap();
        let [mut left, top, right, _] = event.bounds;
        if state.enabled.contains("tiers") && right - left >= 39 {
            let now = state.last_poll;
            if let Some(label) = state.tiers.label(event.player_uuid, now) {
                event
                    .draw
                    .text(label, [left as f32 + 1., top as f32], 0xffcbbaff, false);
            }
            left += 29;
        }
        if !state.enabled.contains("ping") || event.latency_ms < 0 {
            return Flow::Continue;
        }
        if right - left < 18 {
            return Flow::Continue;
        }
        let color = match event.latency_ms {
            0..=99 => 0xffa1e8a4,
            100..=249 => 0xffffd477,
            _ => 0xffff8e92,
        };
        event.draw.text(
            &format!("{} ms", event.latency_ms),
            [left as f32 + 1., top as f32],
            color,
            false,
        );
        Flow::Cancel
    }

    fn screen_render_post(&self, host: &dyn ClientHost, event: &mut ScreenRenderPostEvent<'_>) {
        if host.mod_screen() != Some(ID) {
            return;
        }
        let [w, h] = event.draw.size();
        let mut state = self.0.lock().unwrap();
        let page = state.page;
        let screen = state
            .screen
            .get_or_insert_with(|| CompanionScreen::new(page, host, w, h));
        screen.draw(host, event.draw, event.screen.mouse);
    }
    fn screen_mouse_button_pressed_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseButtonPressedPreEvent<'_>,
    ) -> Flow {
        self.input(host, |w| {
            w.mouse_pressed(host, event.screen.mouse, event.button, event.modifiers)
        })
    }
    fn screen_mouse_button_released_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseButtonReleasedPreEvent<'_>,
    ) -> Flow {
        self.input(host, |w| w.mouse_released(event.button))
    }
    fn screen_mouse_dragged_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseDraggedPreEvent<'_>,
    ) -> Flow {
        self.input(host, |w| {
            w.mouse_dragged(host, event.screen.mouse, event.button)
        })
    }
    fn screen_key_pressed_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenKeyPressedPreEvent<'_>,
    ) -> Flow {
        self.input(host, |w| w.key_pressed(host, event.key, event.modifiers))
    }
    fn screen_char_typed_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenCharTypedPreEvent<'_>,
    ) -> Flow {
        self.input(host, |w| w.char_typed(host, event.c))
    }
}
