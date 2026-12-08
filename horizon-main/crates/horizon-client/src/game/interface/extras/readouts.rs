// Optional Helium readouts. Static labels are sampled independently of the render rate.
use super::{Corner, Corners, Game, HudBatch, extras_hud};
use std::time::{Duration, Instant};

#[derive(Default)]
pub(in crate::game) struct Readouts {
    next: Option<Instant>,
    lines: Vec<String>,
    memory: Option<(Instant,String)>,
    jump_down:bool,
    hurt_ticks:i32,
    jump_at:Option<Instant>,
    hurt_at:Option<Instant>,
    jump_result: Option<(Instant,i64)>,
    last_packet: Option<(Instant,i64)>,
    tps: Option<f64>,
    pub(in crate::game) motion: [f64;2],
}

impl Readouts {
    pub(super) fn jump_sample(&mut self, down:bool, hurt:i32) {
        let now=Instant::now();
        let hit=hurt>self.hurt_ticks;
        let jumped=down && !self.jump_down;
        self.jump_down=down;
        self.hurt_ticks=hurt;
        if jumped {self.jump_at=Some(now);}
        if hit {self.hurt_at=Some(now);}
        if (jumped || hit) && let (Some(j),Some(h))=(self.jump_at,self.hurt_at) {
            let ms=if j>=h {j.duration_since(h).as_millis() as i64} else {-(h.duration_since(j).as_millis() as i64)};
            if ms.abs()<=500 {self.jump_result=Some((now,ms));}
        }
    }
    pub(in crate::game) fn time_packet(&mut self, tick:i64) {
        let now=Instant::now();
        if let Some((at,last))=self.last_packet.replace((now,tick)) {
            let dt=now.duration_since(at).as_secs_f64();
            let ticks=tick.saturating_sub(last);
            if !(0.1..=15.).contains(&dt) || !(1..=200).contains(&ticks) {
                self.tps=None;
            } else {
                let sample=ticks as f64/dt;
                self.tps=Some(self.tps.map_or(sample,|prev|prev*0.7+sample*0.3));
            }
        }
    }
}

#[cfg(target_os="linux")]
fn ram_label() -> Option<String> {
    let status=std::fs::read_to_string("/proc/self/status").ok()?;
    let memory=std::fs::read_to_string("/proc/meminfo").ok()?;
    let mib=|input:&str,key:&str| input.lines().find_map(|line|line.strip_prefix(key))?
        .split_whitespace().next()?.parse::<u64>().ok().map(|kb|kb/1024);
    Some(format!("RAM  {} MiB game · {} MiB available",mib(&status,"VmRSS:")?,mib(&memory,"MemAvailable:")?))
}
#[cfg(not(target_os="linux"))]
fn ram_label()->Option<String>{None}

impl Game<'_> {
    pub(super) fn draw_helium_readouts(&mut self,batch:&mut HudBatch,corners:&mut Corners) {
        let prefs=&self.settings.extras;
        if self.debug || self.player.is_none() || !(prefs.display_packs || prefs.system_ram || prefs.target_health ||
                prefs.tnt_timer || prefs.server_tps || prefs.mouse_motion || prefs.compact_hearts || prefs.armor_points || prefs.jump_timing || prefs.hit_bearing || prefs.elytra_meter) {return;}
        let now=Instant::now();
        if self.extras.readouts.next.is_none_or(|t|now>=t) {
            let mut labels=std::mem::take(&mut self.extras.readouts.lines);
            labels.clear();
            if prefs.display_packs {
                if let Some(top)=self.settings.resource_packs.last() {
                    let name=top.strip_prefix("file/").unwrap_or(top);
                    labels.push(format!("Pack  {name} · {} active",self.settings.resource_packs.len()));
                } else { labels.push("Pack  Default".to_owned()); }
            }
            if prefs.target_health || prefs.tnt_timer {
                if let Some(mod_api::CrosshairTarget::Entity{entity,..})=self.crosshair_target() {
                    let id=entity.id();
                    if prefs.tnt_timer && let Some(t)=self.tnts.iter().find(|t|t.id==id) {
                        labels.push(format!("TNT  {:.1} s",f64::from(t.fuse.max(0))/20.));
                    }
                    if prefs.target_health && let Some(m)=self.mobs.iter().find(|m|m.id==id) {
                        labels.push(format!("Target  {:.1} / {:.1} HP",m.health,horizon_client::mobs::finalize::max_health(m)));
                    }
                }
            }
            if let Some(p)=&mut self.player {
                if prefs.compact_hearts {
                    let max=p.attribute("minecraft:max_health").unwrap_or(20.);
                    let absorption=p.health.absorption();
                    if max+f64::from(absorption)>20. {
                        labels.push(format!("HP  {:.0} / {max:.0}  +{absorption:.0}",p.health.health()));
                    }
                }
                if prefs.armor_points {labels.push(format!("Armour  {:.0}",p.attribute("minecraft:armor").unwrap_or(0.)));}
                if prefs.hit_bearing && p.health.hurt_animation_time>0 {
                    let angle=(f64::from(p.health.hurt_dir)-90.).rem_euclid(360.);
                    let direction=["front","front right","right","back right","back","back left","left","front left"][((angle/45.).round() as usize)%8];
                    labels.push(format!("Hit  {direction}"));
                }
            }
            if prefs.elytra_meter && let Some(p)=&self.player
                && let Some(elytra)=self.armor.iter().flatten().find(|s|s.item.as_ref()=="minecraft:elytra") {
                let total=self.items().stack_max_damage(elytra);
                labels.push(format!("Elytra  {} / {total}  ·  {:.1} m/s",total.saturating_sub(elytra.damage),p.velocity.length_squared().sqrt()*20.));
            }
            let meter=&mut self.extras.readouts;
            if prefs.jump_timing && let Some((when,ms))=meter.jump_result && now.duration_since(when)<Duration::from_secs(3) {
                labels.push(format!("Jump  {} ms {} hit",ms.abs(),if ms>=0 {"after"}else{"before"}));
            }
            if prefs.system_ram {
                if meter.memory.as_ref().is_none_or(|(t,_)|now>=*t) {
                    meter.memory=ram_label().map(|label|(now+Duration::from_secs(2),label));
                }
                if let Some((_,label))=&meter.memory {labels.push(label.clone());}
            }
            if prefs.server_tps && self.remote.is_some() && let Some(tps)=meter.tps
                && meter.last_packet.is_some_and(|(t,_)|now.duration_since(t)<Duration::from_secs(10)) {
                labels.push(format!("Server  {tps:.1} TPS (estimate)"));
            }
            if prefs.mouse_motion {
                let [dx,dy]=std::mem::take(&mut meter.motion);
                let horiz=if dx < -1. { "←" } else if dx>1. {"→"} else {"·"};
                let vert=if dy < -1. {"↑"} else if dy>1. {"↓"} else {"·"};
                labels.push(format!("Mouse  {horiz} {vert}"));
            }
            meter.lines=labels;
            meter.next=Some(now+Duration::from_millis(200));
        }
        let mut lines = [("",0xd9cbff);11];
        for (dst,text) in lines.iter_mut().zip(&self.extras.readouts.lines) {
            dst.0 = text.as_str();
        }
        let count=self.extras.readouts.lines.len().min(lines.len());
        extras_hud::draw_lines(batch,&self.gui.atlas,corners,Corner::BottomLeft,&lines[..count]);
    }
}
