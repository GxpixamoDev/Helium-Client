//! Protect selected hotbar slots from the physical drop binding while playing.
use mod_api::{ClientHost, ConfigFileError, ConfigPath, Flow, Text};

const ALL_SLOTS: u16 = 0x01ff;
#[derive(Default)]
pub struct Hotbar {
    mask: Option<u16>,
    last_notice: Option<u64>,
}

impl Hotbar {
    fn path() -> ConfigPath {
        ConfigPath::new("hotbar-locks.json").expect("fixed portable file name")
    }

    fn load(&mut self, host: &dyn ClientHost) -> Result<u16, ()> {
        if let Some(mask) = self.mask {
            return Ok(mask);
        }
        let mask: u16 = match host.data_files().read(&Self::path()) {
            Ok(bytes) => serde_json::from_slice(&bytes).map_err(|_| ())?,
            Err(ConfigFileError::NotFound) => 0,
            Err(_) => return Err(()),
        };
        if mask > ALL_SLOTS {
            return Err(());
        }
        self.mask = Some(mask);
        Ok(mask)
    }

    pub fn edit(&mut self, host: &dyn ClientHost, arg: &str) -> Text {
        let Ok(old) = self.load(host) else {
            return Text::translate("helium_companion.lock_file_error", vec![]);
        };
        let new = match arg {
            "list" => old,
            "none" => 0,
            "all" => ALL_SLOTS,
            _ => match arg.parse::<u16>() {
                Ok(slot @ 1..=9) => old ^ (1 << (slot - 1)),
                _ => return Text::translate("helium_companion.lock_usage", vec![]),
            },
        };
        if new != old {
            if host
                .data_files()
                .write(&Self::path(), new.to_string().as_bytes())
                .is_err()
            {
                return Text::translate("helium_companion.lock_file_error", vec![]);
            }
            self.mask = Some(new);
        }
        if new == 0 {
            return Text::translate("helium_companion.lock_none", vec![]);
        }
        let slots: Vec<String> = (1..=9)
            .filter(|s| new & (1 << (s - 1)) != 0)
            .map(|s| s.to_string())
            .collect();
        Text::translate(
            "helium_companion.locked",
            vec![Text::literal(slots.join(", "))],
        )
    }

    pub fn drop_key(&mut self, host: &mut dyn ClientHost) -> Flow {
        let Ok(mask) = self.load(host) else {
            return Flow::Continue;
        };
        if mask == 0 {
            return Flow::Continue;
        }
        let Some(slot) = host.local_player().and_then(|p| p.selected_slot(host)) else {
            return Flow::Continue;
        };
        if slot >= 9 || mask & (1 << slot) == 0 {
            return Flow::Continue;
        }
        let now = host.millis();
        if self
            .last_notice
            .is_none_or(|last| now.saturating_sub(last) > 1200)
        {
            self.last_notice = Some(now);
            let _ = host.chat_line(Text::translate(
                "helium_companion.lock_blocked",
                vec![Text::literal((slot + 1).to_string())],
            ));
        }
        Flow::Cancel
    }
}
