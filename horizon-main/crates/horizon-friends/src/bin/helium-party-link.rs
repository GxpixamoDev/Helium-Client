//! Friend-tunnel adapter for party streams and explicitly shared local Minecraft servers.
use horizon_friends::{Host, HostConfig, PathMode, guest, relay_url, stun};
use serde_json::json;
use std::{
    error::Error,
    io::{self, BufRead},
    net::{Ipv4Addr, SocketAddr},
    sync::mpsc,
    time::Duration,
};

fn main() -> Result<(), Box<dyn Error>> {
    const PROTOCOL: i32 = 0x484501;
    let relay = relay_url();
    let path = PathMode::from_env();
    let action = std::env::args().nth(1);
    match action.as_deref() {
        Some("host" | "share-server") => {
            let server = action.as_deref() == Some("share-server");
            let path = if server { PathMode::RelayOnly } else { path };
            if path == PathMode::RelayOnly && relay.is_none() {
                return Err("Set HORIZON_RELAY_URL to your relay's host:port first".into());
            }
            let port = if server {
                25565
            } else {
                std::env::args()
                    .nth(2)
                    .ok_or("Missing party port")?
                    .parse()?
            };
            let host = Host::start(HostConfig {
                lan: SocketAddr::from((Ipv4Addr::LOCALHOST, port)),
                protocol: if server { 777 } else { PROTOCOL },
                game: if server { "26.3" } else { "Helium Party 1" }.into(),
                relay,
                path,
                port: if server { 0 } else { 25581 },
                reach: horizon_friends::reach::Options {
                    map_port: true,
                    stun: stun::servers_from_env(),
                    loopback: false,
                },
            })?;
            let (stop, done) = mpsc::channel();
            std::thread::spawn(move || {
                let mut line = String::new();
                let _ = io::stdin().read_line(&mut line);
                let _ = stop.send(());
            });
            let mut previous = String::new();
            while matches!(
                done.recv_timeout(Duration::from_millis(250)),
                Err(mpsc::RecvTimeoutError::Timeout)
            ) {
                let state = host.state();
                let msg = if server {
                    if let Some(code) = state.short {
                        format!(
                            "Join using {code} on the configured relay. Press Enter to stop sharing."
                        )
                    } else {
                        state
                            .relay_problem
                            .unwrap_or_else(|| "Connecting to relay…".into())
                    }
                } else {
                    json!({"invite":state.invite,"summary":state.summary,"problem":state.relay_problem}).to_string()
                };
                if msg != previous {
                    println!("{msg}");
                    previous = msg;
                }
                host.poll();
            }
        }
        Some("join") => {
            let code = io::stdin()
                .lock()
                .lines()
                .next()
                .ok_or("Missing invite")??;
            let tunnel = guest::join(&guest::GuestConfig {
                code,
                protocol: PROTOCOL,
                game: "Helium Party 1".into(),
                relay,
                path,
            })?
            .serve_loopback()?;
            println!("{}", json!({"port":tunnel.port,"token":tunnel.token}));
            let _ = tunnel.thread.join();
        }
        _ => return Err("Expected host or join".into()),
    }
    Ok(())
}
