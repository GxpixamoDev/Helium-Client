use mod_api::{ClientHost, ConfigFileError, ConfigPath, Text};

pub const KEYS: [&str; 3] = ["quick_one", "quick_two", "quick_three"];
#[derive(Default)]
pub struct QuickText {
    saved: Option<[String; 3]>,
}
impl QuickText {
    fn path() -> ConfigPath {
        ConfigPath::new("quick-text.json").expect("fixed file name")
    }
    fn saved(&mut self, host: &dyn ClientHost) -> Result<&[String; 3], &'static str> {
        if self.saved.is_none() {
            let values: [String; 3] = match host.data_files().read(&Self::path()) {
                Ok(data) => {
                    serde_json::from_slice(&data).map_err(|_| "helium_companion.quick_file")?
                }
                Err(ConfigFileError::NotFound) => Default::default(),
                Err(_) => return Err("helium_companion.quick_file"),
            };
            if !values
                .iter()
                .all(|s| s.encode_utf16().count() <= 256 && !s.chars().any(char::is_control))
            {
                return Err("helium_companion.quick_file");
            }
            self.saved = Some(values);
        }
        Ok(self.saved.as_ref().expect("loaded quick text"))
    }
    pub fn edit(&mut self, host: &dyn ClientHost, args: &str) -> Result<(), &'static str> {
        let (slot, text) = args.trim().split_once(' ').unwrap_or((args.trim(), ""));
        let index = slot
            .parse::<usize>()
            .ok()
            .filter(|i| (1..=3).contains(i))
            .ok_or("helium_companion.quick_usage")?
            - 1;
        let text = text.trim();
        if text.encode_utf16().count() > 256 || text.chars().any(char::is_control) {
            return Err("helium_companion.quick_usage");
        }
        let mut values = self.saved(host)?.clone();
        values[index] = text.to_owned();
        let bytes = serde_json::to_vec(&values).map_err(|_| "helium_companion.quick_file")?;
        host.data_files()
            .write(&Self::path(), &bytes)
            .map_err(|_| "helium_companion.quick_file")?;
        self.saved = Some(values);
        Ok(())
    }
    pub fn tick(&mut self, host: &mut dyn ClientHost) {
        for (index, key) in KEYS.iter().enumerate() {
            if !host.consume_click("helium_companion", key) {
                continue;
            }
            let result = self.saved(host).and_then(|values| {
                let text = &values[index];
                if text.is_empty() {
                    return Err("helium_companion.quick_empty");
                }
                host.send_chat(text)
                    .map_err(|_| "helium_companion.quick_failed")
            });
            if let Err(key) = result {
                let _ = host.chat_line(Text::translate(key, vec![]));
            }
            break;
        }
    }
}
