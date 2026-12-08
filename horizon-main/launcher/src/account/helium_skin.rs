//! Change the selected account's skin using its existing Minecraft session.
use super::*;
use std::io::{self, Read};

pub fn selected() -> Result<Account, String> {
    Accounts::load()
        .selected()
        .cloned()
        .ok_or_else(|| crate::i18n::tr("Sign in and select a Minecraft account first.").into())
}

pub fn friend_proof(challenge: &str) -> Result<String,String> {
    let nonce = challenge.strip_prefix("hefriend").ok_or("Invalid friend sign-in request")?;
    if nonce.len()!=32 || !nonce.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("Invalid friend sign-in request".into());
    }
    let account=selected()?;
    super::session::join_server(&account.uuid,challenge)?;
    Ok(account.name)
}

pub fn apply(expected: &str, variant: &str) -> Result<(), String> {
    if !matches!(variant, "classic" | "slim") {
        return Err("Unknown skin model".into());
    }
    let mut png = Vec::new();
    io::stdin()
        .take(65537)
        .read_to_end(&mut png)
        .map_err(|e| e.to_string())?;
    if png.len() > 65536
        || png.get(16..20) != Some(&64_u32.to_be_bytes())
        || ![32_u32, 64]
            .iter()
            .any(|h| png.get(20..24) == Some(&h.to_be_bytes()))
    {
        return Err("Choose a 64×32 or 64×64 PNG skin".into());
    }
    image::load_from_memory_with_format(&png, image::ImageFormat::Png)
        .map_err(|e| e.to_string())?;
    let mut accounts = Accounts::load();
    if accounts.selected().is_none_or(|a| a.uuid != expected) {
        return Err("The selected account changed. Reopen the skin library.".into());
    }
    let ep = Endpoints::live();
    let pass =
        launch(&ep, client_id().as_deref(), store(), &mut accounts).map_err(|e| e.to_string())?;
    accounts.save_renewed()?;
    let (who, secret) = pass
        .session
        .ok_or("Sign in to the selected account again.")?;
    if who.uuid != expected {
        return Err("The selected account changed.".into());
    }
    let boundary = format!(
        "helium-{:x}",
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos()
    );
    let mut body = format!("--{boundary}\r\nContent-Disposition: form-data; name=\"variant\"\r\n\r\n{variant}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"skin.png\"\r\nContent-Type: image/png\r\n\r\n").into_bytes();
    body.extend_from_slice(&png);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());
    let url = format!("{}/minecraft/profile/skins", ep.minecraft);
    let response = bearer(request_to("POST", &url), &secret.minecraft_token)
        .set(
            "Content-Type",
            &format!("multipart/form-data; boundary={boundary}"),
        )
        .send_bytes(&body);
    match response {
        Ok(r) if (200..300).contains(&r.status()) => Ok(()),
        Err(ureq::Error::Status(code, _)) => {
            Err(format!("Minecraft rejected the skin (HTTP {code})."))
        }
        _ => Err("Could not confirm the skin change with Minecraft.".into()),
    }
}
