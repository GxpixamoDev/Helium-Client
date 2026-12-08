//! The sample clock uses submitted video frames, including fractional frame rates.
use horizon_client::{audio::Audio, export::ExportFolder};
use std::{fs::File, io::{self, Write}};

const RATE: u32 = 48_000;
pub(super) struct Track {
    output: File,
    mix: Vec<f32>,
    pcm: Vec<u8>,
}
impl Track {
    pub(super) fn new(folder: &ExportFolder) -> io::Result<Self> {
        Ok(Self { output: folder.create_new("audio.s16le")?, mix: Vec::new(), pcm: Vec::new() })
    }

    pub(super) fn frame(&mut self, audio: &mut Audio, index: u32, fps: (u32, u32)) -> io::Result<()> {
        let sample_at = |frame: u64| u128::from(frame) * u128::from(RATE) * u128::from(fps.1) / u128::from(fps.0);
        let mut left = sample_at(u64::from(index) + 1) - sample_at(index.into());
        while left > 0 {
            let frames = left.min(4096) as usize;
            self.mix.resize(frames * 2, 0.);
            audio.mix_buffer(&mut self.mix, 2, RATE);
            self.pcm.clear();
            for sample in &self.mix {
                self.pcm.extend_from_slice(&((sample.clamp(-1., 1.) * 32767.).round() as i16).to_le_bytes());
            }
            self.output.write_all(&self.pcm)?;
            left -= frames as u128;
        }
        Ok(())
    }
}
