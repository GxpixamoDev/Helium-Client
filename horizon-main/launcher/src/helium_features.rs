//! Launcher switches for the default native instance. The game remains the owner
//! of these files and its tree lease excludes edits while an instance is open.
use crate::{backend, i18n::tr, native_cache::LockMode, run_leases::Registry};
use serde_json::{json, Value};
use std::{
    fs,
    io::{self, Write},
    path::Path,
};

struct Group {
    title: &'static str,
    file: &'static str,
    switches: &'static [(&'static str, &'static str)],
}
const EXTRAS: &str = "horizon-extras.txt";
const GROUPS: &[Group] = &[
    Group {
        title: "HUD",
        file: EXTRAS,
        switches: &[
            ("hudArmour", "Armour durability"),
            ("hudEffects", "Potion effects"),
            ("hudHeld", "Held item count"),
            ("hudPing", "Ping"),
            ("hudCoords", "Coordinates"),
            ("hudServer", "Server address"),
            ("hudCombo", "Combo counter"),
            ("hudFps", "FPS"),
            ("hudCps", "Clicks per second"),
            ("hudKeys", "Keystrokes"),
            ("hudClock", "Local time"),
            ("hudPlaytime", "Session time"),
            ("hudFrameGraph", "Frame time graph"),
            ("hudReach", "Last hit distance"),
            ("hudSpeed", "Speed meter"),
        ],
    },
    Group {
        title: "Display mods",
        file: EXTRAS,
        switches: &[
            ("autoHideVitals", "Hide full health and food rows"),
            ("displayPacks", "Active resource pack"),
            ("systemRam", "System and game memory"),
            ("targetHealth", "Target health"),
            ("tntTimer", "Targeted TNT fuse"),
            ("serverTps", "Estimated server TPS"),
            ("mouseMotion", "Mouse movement arrows"),
            ("compactHands", "Compact first-person viewmodel"),
            ("groundItems", "Rest dropped items on the ground"),
            ("despawnFlash", "Flash expiring items"),
            ("uhcItems", "Enlarge dropped UHC healing items"),
            ("lootBeams", "Dropped item beams"),
            ("entityBoxes", "Entity hitboxes"),
            ("quietGlint", "Subtle enchantment glint"),
            ("compactDebug", "Compact F3 overlay"),
            ("compactHearts", "Single-row health and absorption"),
            ("armorPoints", "Numeric armour rating"),
            ("jumpTiming", "Jump timing after a hit"),
            ("hitBearing", "Incoming damage direction"),
            ("advanceDetail", "Show remaining advancement criteria"),
            ("elytraMeter", "Elytra durability and flight speed"),
            ("noPlayerTags", "Hide player nametags"),
            ("darkContainers", "Dark inventory and container panels"),
            ("cullLogs", "Clear archived game logs older than 30 days"),
            ("steadyHearts", "Disable heart flashes"),
            ("compactTitles", "Smaller titles and subtitles"),
            ("compactBoss", "Compact boss bars"),
            ("hideSidebar", "Hide scoreboard sidebar"),
            ("lavenderFog", "Lavender atmospheric fog"),
            ("stableFov", "Steady movement FOV"),
            ("clearSubtitles", "Enlarge sound captions"),
        ],
    },
    Group {
        title: "Appearance",
        file: EXTRAS,
        switches: &[
            ("crosshair", "Custom crosshair"),
            ("outline", "Block outline"),
            ("hit", "Hit colour"),
            ("numericEnchants", "Numeric enchantment levels"),
            ("fullbright", "Fullbright"),
            ("dynamicLights", "Dynamic lighting"),
            ("clearWater", "Clear water"),
            ("clearLava", "Clear lava"),
            ("hideBlockParticles", "Hide block-break particles"),
            ("threeDSkinLayers", "3D skin layers"),
            ("spyglassPolarLook", "Spyglass polar look"),
        ],
    },
    Group {
        title: "Chat",
        file: EXTRAS,
        switches: &[
            ("chatTimestamps", "Timestamps"),
            ("chatCompact", "Group repeated messages"),
            ("chatCopy", "Click to copy"),
            ("chatSearch", "Search chat"),
            ("chatAnimation", "Smooth chat"),
        ],
    },
    Group {
        title: "Gameplay",
        file: EXTRAS,
        switches: &[
            ("packBrowser", "Resource pack browser"),
            ("pregen", "Chunk pregeneration"),
            ("autoReconnect", "Auto-reconnect"),
            ("uiSoundReserve", "Reserve UI sound channels"),
            ("mouseTweaks", "Mouse Tweaks"),
            ("sort", "Inventory sorting"),
            ("wheelCyclesListSettings", "Scroll through settings"),
            ("musicPage", "Music controls"),
            ("splitscreen", "Local splitscreen"),
        ],
    },
    Group {
        title: "Controls",
        file: "options.txt",
        switches: &[
            ("toggleSprint", "Toggle sprint"),
            ("toggleCrouch", "Toggle sneak"),
            ("showSubtitles", "Subtitles"),
        ],
    },
];

fn read(path: &Path) -> io::Result<String> {
    match fs::read_to_string(path) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(String::new()),
        other => other,
    }
}

pub fn list() -> Result<Value, String> {
    let home = backend::game_home();
    let extras = read(&home.join(EXTRAS)).map_err(|e| e.to_string())?;
    let options = read(&home.join("options.txt")).map_err(|e| e.to_string())?;
    let mut rows = Vec::new();
    for group in GROUPS {
        let source = if group.file == EXTRAS {
            &extras
        } else {
            &options
        };
        for &(key, label) in group.switches {
            let enabled = source
                .lines()
                .rev()
                .filter_map(|l| l.split_once(':'))
                .find(|(k, _)| k.trim() == key)
                .is_some_and(|(_, v)| v.trim() == "true");
            rows.push(
                json!({"key":key,"label":tr(label),"group":tr(group.title),"enabled":enabled}),
            );
        }
    }
    Ok(json!(rows))
}

pub fn set(key: &str, value: &str) -> Result<(), String> {
    if !matches!(value, "true" | "false") {
        return Err("Expected true or false".into());
    }
    let group = GROUPS
        .iter()
        .find(|g| g.switches.iter().any(|&(k, _)| k == key))
        .ok_or("Unknown feature")?;
    let home = backend::game_home();
    fs::create_dir_all(&home).map_err(|e| e.to_string())?;
    let dir = cap_std::fs::Dir::open_ambient_dir(&home, cap_std::ambient_authority())
        .map_err(|e| e.to_string())?;
    let registry = Registry::open().map_err(|e| format!("Could not open game settings lock ({e:?})."))?;
    let _claim = registry
        .lock(&dir, LockMode::Exclusive)
        .map_err(|e| format!("Close the game before changing its settings ({e:?})."))?;
    let path = home.join(group.file);
    let source = read(&path).map_err(|e| e.to_string())?;
    let mut tmp = tempfile::NamedTempFile::new_in(&home).map_err(|e| e.to_string())?;
    for line in source
        .lines()
        .filter(|l| !l.split_once(':').is_some_and(|(k, _)| k.trim() == key))
    {
        writeln!(tmp, "{line}").map_err(|e| e.to_string())?;
    }
    writeln!(tmp, "{key}:{value}").map_err(|e| e.to_string())?;
    tmp.persist(path).map_err(|e| e.to_string())?;
    Ok(())
}
