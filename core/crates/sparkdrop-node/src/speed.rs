//! Smoothed throughput measurement for the transfer monitors.
//!
//! A raw sample over one monitor tick is too noisy on weak links: a 4 MiB
//! chunk takes about 466 ms at 9 MB/s, so a 500 ms tick can land between two
//! chunk completions and report zero. [`SpeedMeter`] smooths over a longer
//! window and holds the last rate briefly, which lets the UI distinguish a
//! slow link from a stalled one.

use std::{
    collections::VecDeque,
    time::{Duration, Instant},
};

/// Smoothing window. Covers at least one whole 4 MiB chunk at ~9 MB/s.
pub(crate) const WINDOW: Duration = Duration::from_millis(1_500);

/// Minimum span before a rate is reported as a number.
pub(crate) const MIN_SPAN: Duration = Duration::from_millis(1_000);

/// Keep the last rate while no new bytes arrive for this long.
pub(crate) const STALL_AFTER: Duration = Duration::from_secs(2);

/// One monitor observation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct SpeedSample {
    /// Smoothed throughput in bytes per second. `0` until enough data exists.
    pub bps: u64,
    /// No byte progress for longer than [`STALL_AFTER`].
    pub stalled: bool,
}

/// Sliding-window throughput meter with stall detection.
///
/// The clock is passed in by the caller so tests can drive it without sleeping.
#[derive(Debug)]
pub(crate) struct SpeedMeter {
    samples: VecDeque<(Instant, u64)>,
    last_bytes: u64,
    last_progress: Instant,
    last_speed: u64,
}

impl SpeedMeter {
    /// Start a meter at `now` with zero progress.
    #[must_use]
    pub(crate) fn new(now: Instant) -> Self {
        let mut samples = VecDeque::with_capacity(8);
        samples.push_back((now, 0));
        Self {
            samples,
            last_bytes: 0,
            last_progress: now,
            last_speed: 0,
        }
    }

    /// Feed the cumulative byte counter and get a smoothed rate.
    ///
    /// `bytes` is clamped to be monotonic: a counter that goes backwards is
    /// ignored rather than producing a negative delta.
    pub(crate) fn observe(&mut self, now: Instant, bytes: u64) -> SpeedSample {
        let bytes = bytes.max(self.last_bytes);
        let idle_before = now.saturating_duration_since(self.last_progress);
        if bytes > self.last_bytes {
            self.last_bytes = bytes;
            self.last_progress = now;
            if idle_before > STALL_AFTER {
                // Do not let a long pause dilute the rate after recovery.
                self.samples.clear();
                self.last_speed = 0;
            }
        }

        self.samples.push_back((now, bytes));
        while self.samples.len() > 2 {
            let second_age = now.saturating_duration_since(self.samples[1].0);
            if second_age > WINDOW {
                self.samples.pop_front();
            } else {
                break;
            }
        }

        if now.saturating_duration_since(self.last_progress) > STALL_AFTER {
            self.last_speed = 0;
            return SpeedSample {
                bps: 0,
                stalled: true,
            };
        }

        let (started, start_bytes) = self.samples.front().copied().unwrap_or((now, bytes));
        let span = now.saturating_duration_since(started);
        let grown = bytes.saturating_sub(start_bytes);
        if span < MIN_SPAN || grown == 0 {
            return SpeedSample {
                bps: self.last_speed,
                stalled: false,
            };
        }

        let bps = (grown as f64 / span.as_secs_f64()) as u64;
        self.last_speed = bps;
        SpeedSample {
            bps,
            stalled: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const CHUNK: u64 = 4 * 1024 * 1024;
    const CHUNK_GAP: Duration = Duration::from_millis(466);

    #[test]
    fn steady_chunks_never_report_zero_after_warmup() {
        let start = Instant::now();
        let mut meter = SpeedMeter::new(start);
        let mut bytes = 0_u64;
        let mut lowest = u64::MAX;
        let mut highest = 0_u64;

        for step in 0..=21_u32 {
            let now = start + CHUNK_GAP * step;
            if step > 0 {
                bytes += CHUNK;
            }
            let sample = meter.observe(now, bytes);
            if step >= 3 {
                assert!(!sample.stalled, "unexpected stall at step {step}");
                assert!(sample.bps > 0, "zero rate at step {step}");
                lowest = lowest.min(sample.bps);
                highest = highest.max(sample.bps);
            }
        }

        // 4 MiB every 466 ms is ~9.0 MB/s.
        assert!(lowest > 7_000_000, "rate too low: {lowest}");
        assert!(highest < 11_000_000, "rate too high: {highest}");
    }

    #[test]
    fn short_pause_keeps_the_last_rate() {
        let start = Instant::now();
        let mut meter = SpeedMeter::new(start);
        let mut bytes = 0_u64;
        let mut last = 0_u64;
        for step in 0..=6_u32 {
            let now = start + CHUNK_GAP * step;
            if step > 0 {
                bytes += CHUNK;
            }
            last = meter.observe(now, bytes).bps;
        }
        assert!(last > 0);

        let paused = meter.observe(start + CHUNK_GAP * 6 + Duration::from_millis(1_900), bytes);
        assert!(!paused.stalled);
        assert_eq!(paused.bps, last);
    }

    #[test]
    fn long_pause_marks_stalled() {
        let start = Instant::now();
        let mut meter = SpeedMeter::new(start);
        let mut bytes = 0_u64;
        for step in 0..=5_u32 {
            let now = start + CHUNK_GAP * step;
            if step > 0 {
                bytes += CHUNK;
            }
            let _ = meter.observe(now, bytes);
        }

        let stalled = meter.observe(start + CHUNK_GAP * 5 + Duration::from_millis(2_100), bytes);
        assert!(stalled.stalled);
        assert_eq!(stalled.bps, 0);
    }

    #[test]
    fn recovery_after_stall_rebuilds_the_window() {
        let start = Instant::now();
        let mut meter = SpeedMeter::new(start);
        let mut bytes = 0_u64;
        for step in 0..=5_u32 {
            let now = start + CHUNK_GAP * step;
            if step > 0 {
                bytes += CHUNK;
            }
            let _ = meter.observe(now, bytes);
        }
        let idle = start + CHUNK_GAP * 5 + Duration::from_millis(2_500);
        assert!(meter.observe(idle, bytes).stalled);

        // First bytes after the stall only restart the window.
        let resumed = meter.observe(idle + Duration::from_millis(466), bytes + CHUNK);
        assert!(!resumed.stalled);
        assert_eq!(resumed.bps, 0, "window must rebuild after a stall");

        let warmed = meter.observe(idle + Duration::from_millis(1_466), bytes + 3 * CHUNK);
        assert!(
            warmed.bps > 5_000_000,
            "rate did not recover: {}",
            warmed.bps
        );
    }

    #[test]
    fn backwards_counter_is_ignored() {
        let start = Instant::now();
        let mut meter = SpeedMeter::new(start);
        let _ = meter.observe(start + Duration::from_millis(1_100), 8 * 1024 * 1024);
        let sample = meter.observe(start + Duration::from_millis(2_200), 4 * 1024 * 1024);
        assert!(!sample.stalled);
        assert!(sample.bps > 0);
    }
}
