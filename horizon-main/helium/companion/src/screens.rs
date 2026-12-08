use crate::chat::Chat;
use mod_api::client::widgets::{Button, Outcome, TextField, WidgetId, Widgets};
use mod_api::{ClientHost, DrawContext, Text};

#[derive(Clone, Copy, Default)]
pub enum Page {
    #[default]
    Party,
    Keys,
}

pub enum Screen {
    Party(Chat),
    Keys(KeySearch),
}

impl Screen {
    pub fn new(page: Page, host: &dyn ClientHost, w: f32, h: f32) -> Self {
        match page {
            Page::Party => Self::Party(Chat::new(host, w, h)),
            Page::Keys => Self::Keys(KeySearch::new(host, w, h)),
        }
    }
    pub fn input(
        &mut self,
        action: impl FnOnce(&mut Widgets) -> Outcome,
    ) -> (Outcome, Option<String>) {
        match self {
            Self::Party(chat) => {
                let outcome = action(&mut chat.widgets);
                (outcome, chat.message(outcome))
            }
            Self::Keys(keys) => {
                let outcome = action(&mut keys.widgets);
                keys.change(outcome);
                (outcome, None)
            }
        }
    }
    pub fn draw(&mut self, host: &dyn ClientHost, draw: &mut dyn DrawContext, mouse: [f32; 2]) {
        let [w, h] = draw.size();
        match self {
            Self::Party(chat) => {
                draw.fill([0., h / 2. - 22., w, 72.], 0xe01a1723);
                let title = host
                    .translate("helium_companion.party_title")
                    .unwrap_or_default();
                draw.text(
                    &title,
                    [((w - 300.) / 2.).max(8.), h / 2. - 16.],
                    0xffe0d4ff,
                    true,
                );
                let _ = chat.widgets.draw(draw, host, mouse);
            }
            Self::Keys(keys) => keys.draw(host, draw, mouse),
        }
    }
}

struct Binding {
    label: String,
    key: String,
    search: String,
}
pub struct KeySearch {
    widgets: Widgets,
    field: WidgetId,
    previous: WidgetId,
    next: WidgetId,
    all: Vec<Binding>,
    matches: Vec<usize>,
    query: Option<String>,
    page: usize,
    x: f32,
    y: f32,
    width: f32,
    page_size: usize,
}
impl KeySearch {
    fn new(host: &dyn ClientHost, w: f32, h: f32) -> Self {
        let width = (w - 20.).clamp(90., 380.);
        let page_size = (((h - 98.) / 12.).floor() as usize).clamp(1, 12);
        let x = ((w - width) / 2.).max(1.);
        let y = ((h - (76. + 12. * page_size as f32)) / 2.).max(2.);
        let mut widgets = Widgets::new();
        let field = widgets.add_text_field(TextField::new([x, y + 17., width, 18.], 60));
        let bottom = y + 42. + 12. * page_size as f32;
        let previous = widgets.add_button(Button::new([x, bottom, 34., 18.], Text::literal("<")));
        let next = widgets.add_button(Button::new(
            [x + width - 34., bottom, 34., 18.],
            Text::literal(">"),
        ));
        widgets.set_focus(host, Some(field));
        let all = host
            .all_keybinds()
            .into_iter()
            .map(|b| {
                let key = host
                    .translate(&b.key)
                    .unwrap_or_else(|| b.key.trim_start_matches("key.keyboard.").to_owned());
                let mut key_parts = Vec::new();
                for (mask, label) in [(1, "Shift"), (2, "Ctrl"), (4, "Alt"), (8, "Super")] {
                    if b.modifiers & mask != 0 {
                        key_parts.push(label.to_owned());
                    }
                }
                key_parts.push(key);
                let key = key_parts.join(" + ");
                let search = format!(
                    "{} {} {} {} {}",
                    b.label, b.owner_title, b.category, b.id, key
                )
                .to_lowercase();
                Binding {
                    label: b.label,
                    key,
                    search,
                }
            })
            .collect();
        Self {
            widgets,
            field,
            previous,
            next,
            all,
            matches: Vec::new(),
            query: None,
            page: 0,
            x,
            y,
            width,
            page_size,
        }
    }
    fn change(&mut self, outcome: Outcome) {
        if outcome == Outcome::Pressed(self.previous) {
            self.page = self.page.saturating_sub(1);
        }
        if outcome == Outcome::Pressed(self.next) {
            self.page = (self.page + 1).min(self.matches.len().saturating_sub(1) / self.page_size);
        }
    }
    fn draw(&mut self, host: &dyn ClientHost, draw: &mut dyn DrawContext, mouse: [f32; 2]) {
        let value = self
            .widgets
            .text_field(self.field)
            .expect("search field")
            .value();
        if self.query.as_deref() != Some(value) {
            let needle = value.trim().to_lowercase();
            self.matches = self
                .all
                .iter()
                .enumerate()
                .filter(|(_, b)| b.search.contains(&needle))
                .map(|(i, _)| i)
                .collect();
            self.query = Some(value.to_string());
            self.page = 0;
        }
        draw.fill(
            [
                self.x - 6.,
                self.y - 4.,
                self.width + 12.,
                69. + 12. * self.page_size as f32,
            ],
            0xf01a1723,
        );
        let title = host
            .translate("helium_companion.key_search")
            .unwrap_or_default();
        draw.text(&title, [self.x, self.y + 2.], 0xffe0d4ff, true);
        for (i, index) in self
            .matches
            .iter()
            .skip(self.page * self.page_size)
            .take(self.page_size)
            .enumerate()
        {
            let b = &self.all[*index];
            let y = self.y + 40. + i as f32 * 12.;
            let key_width = draw.text_width(&b.key).min(self.width / 2.);
            let key_x = self.x + self.width - key_width;
            for (text, rect, colour) in [
                (
                    &b.label,
                    [self.x, y, (key_x - self.x - 5.).max(1.), 11.],
                    0xffeeeeee,
                ),
                (&b.key, [key_x, y, key_width, 11.], 0xffbda9ff),
            ] {
                if draw.push_clip(rect).is_ok() {
                    draw.text(text, [rect[0], y], colour, false);
                    let _ = draw.pop_clip();
                }
            }
        }
        let pages = self.matches.len().div_ceil(self.page_size).max(1);
        let indicator = format!("{} / {}", self.page + 1, pages);
        let center = self.x + (self.width - draw.text_width(&indicator)) / 2.;
        draw.text(
            &indicator,
            [center, self.y + 47. + self.page_size as f32 * 12.],
            0xffeeeeee,
            false,
        );
        let _ = self.widgets.draw(draw, host, mouse);
    }
}
