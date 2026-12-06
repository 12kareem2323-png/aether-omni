//! Native adapters supply sample-clock positions; durable recording takes priority.
//! A full optional analysis queue may drop a copy without stalling the recorder.
use std::io::{self, Write};
use std::sync::{
    Arc,
    mpsc::{Receiver, SyncSender, TrySendError, sync_channel},
};

#[derive(Debug, Clone)]
pub struct AudioChunk {
    pub first_frame: u64,
    pub samples: Arc<[i16]>, // Interleaved signed PCM16, native input converted by the adapter.
}

#[derive(Debug, PartialEq, Eq)]
pub enum AnalysisStatus {
    Queued,
    Behind,
    Stopped,
}

pub struct CapturePipeline<W> {
    sink: W,
    channels: usize,
    next_frame: u64,
    analysis: SyncSender<AudioChunk>,
    failed: bool,
}

impl<W: Write> CapturePipeline<W> {
    pub fn new(
        sink: W,
        channels: usize,
        capacity: usize,
    ) -> io::Result<(Self, Receiver<AudioChunk>)> {
        if channels == 0 || capacity == 0 {
            return Err(io::Error::other(
                "Capture requires channels and a bounded queue",
            ));
        }
        let (analysis, receiver) = sync_channel(capacity);
        Ok((
            Self {
                sink,
                channels,
                next_frame: 0,
                analysis,
                failed: false,
            },
            receiver,
        ))
    }

    /// Call on the recording I/O worker. Never call blocking disk I/O from the OS audio callback.
    pub fn record(&mut self, chunk: AudioChunk) -> io::Result<AnalysisStatus> {
        if self.failed {
            return Err(io::Error::other(
                "Recording sink failed; start a new segment",
            ));
        }
        if chunk.first_frame != self.next_frame
            || chunk.samples.is_empty()
            || !chunk.samples.len().is_multiple_of(self.channels)
        {
            return Err(io::Error::other("Discontinuous or incomplete PCM frame"));
        }
        let next = self
            .next_frame
            .checked_add((chunk.samples.len() / self.channels) as u64)
            .ok_or_else(|| io::Error::other("Sample clock overflow"))?;
        let bytes: Vec<u8> = chunk.samples.iter().flat_map(|s| s.to_le_bytes()).collect();
        if let Err(error) = self.sink.write_all(&bytes) {
            self.failed = true;
            return Err(error);
        }
        self.next_frame = next;
        Ok(match self.analysis.try_send(chunk) {
            Ok(()) => AnalysisStatus::Queued,
            Err(TrySendError::Full(_)) => AnalysisStatus::Behind,
            Err(TrySendError::Disconnected(_)) => AnalysisStatus::Stopped,
        })
    }

    pub fn finish(mut self) -> io::Result<W> {
        if self.failed {
            return Err(io::Error::other("Recording has a partial final segment"));
        }
        self.sink.flush()?;
        Ok(self.sink)
    }
}

/// A slide capture adapter supplies a downscaled 8×8 luminance thumbnail.
/// Store accepted full-size frames on a separate worker. Brief pointer motion
/// should not create a slide; a slow fade is compared with the last saved slide.
pub struct SlideGate {
    threshold: u32,
    last_seen_ms: Option<u64>,
    last_saved: Option<[u8; 64]>,
}

impl SlideGate {
    pub fn new(mean_pixel_change: u8) -> io::Result<Self> {
        if mean_pixel_change == 0 {
            return Err(io::Error::other("Choose a nonzero slide threshold"));
        }
        Ok(Self {
            threshold: 64 * u32::from(mean_pixel_change),
            last_seen_ms: None,
            last_saved: None,
        })
    }

    /// Call after obtaining a durable writer slot. A rejected or expired slot
    /// must not advance the last saved baseline.
    pub fn accept(&mut self, elapsed_ms: u64, thumbnail: [u8; 64]) -> io::Result<bool> {
        if self.last_seen_ms.is_some_and(|last| elapsed_ms < last) {
            return Err(io::Error::other("Slide timestamp moved backwards"));
        }
        self.last_seen_ms = Some(elapsed_ms);
        if let Some(previous) = &self.last_saved {
            let change: u32 = previous
                .iter()
                .zip(thumbnail)
                .map(|(a, b)| u32::from(a.abs_diff(b)))
                .sum();
            if change < self.threshold {
                return Ok(false);
            }
        }
        self.last_saved = Some(thumbnail);
        Ok(true)
    }
}
