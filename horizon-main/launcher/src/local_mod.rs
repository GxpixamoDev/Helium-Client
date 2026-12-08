//! Import a player-picked Horizon package through the same parser and instance locks as the browser.
use crate::{native_cache::LockMode, run_leases::Registry};
use horizon_platform::mod_package::{find, index, install_lock, mod_list, Package};
use std::{
    fs,
    io::{self, Read},
    path::Path,
};

pub fn install(home: &Path, source: &Path) -> Result<String, String> {
    if !source
        .extension()
        .is_some_and(|e| e.eq_ignore_ascii_case("hmod"))
    {
        return Err("Choose a Horizon .hmod package.".into());
    }
    let file = fs::File::open(source).map_err(|e| e.to_string())?;
    let meta = file.metadata().map_err(|e| e.to_string())?;
    if !meta.is_file() || meta.len() > index::MAX_FILE {
        return Err("Choose a .hmod file of at most 64 MiB.".into());
    }
    fs::create_dir_all(home).map_err(|e| e.to_string())?;
    let tree = cap_std::fs::Dir::open_ambient_dir(home, cap_std::ambient_authority())
        .map_err(|e| e.to_string())?;
    let registry =
        Registry::open().map_err(|e| format!("Could not open instance lock ({e:?})."))?;
    let _tree = registry
        .lock(&tree, LockMode::Exclusive)
        .map_err(|_| "Close the game before importing a mod.")?;
    let _browser =
        install_lock::try_lock_home(home).ok_or("Another mod installation is in progress.")?;
    let mut stage = tempfile::NamedTempFile::new_in(home).map_err(|e| e.to_string())?;
    let size = io::copy(&mut file.take(index::MAX_FILE + 1), stage.as_file_mut())
        .map_err(|e| e.to_string())?;
    if size > index::MAX_FILE {
        return Err("The package exceeds 64 MiB.".into());
    }
    let package = Package::read(stage.path())?;
    let id = &package.manifest.id;
    let folder = if package.is_native() {
        mod_list::NATIVE_DIR
    } else {
        mod_list::DIR
    };
    let directory = home.join(folder);
    for folder in [mod_list::DIR, mod_list::NATIVE_DIR] {
        let path = home.join(folder);
        match fs::symlink_metadata(&path) {
            Ok(m) if !m.is_dir() => return Err(format!("{folder} must be an instance directory.")),
            Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
            Err(e) => return Err(e.to_string()),
            _ => {}
        }
        if find(&path)
            .into_iter()
            .any(|p| Package::read(&p).is_ok_and(|p| p.manifest.id == *id))
        {
            return Err(format!("This instance already has a mod with ID {id}."));
        }
    }
    fs::create_dir_all(&directory).map_err(|e| e.to_string())?;
    stage
        .persist_noclobber(directory.join(format!("{id}.hmod")))
        .map_err(|e| e.error.to_string())?;
    Ok(package.manifest.name)
}
