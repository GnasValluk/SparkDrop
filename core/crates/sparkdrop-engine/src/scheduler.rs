//! Pure scheduling rules for multi-connection transfers (`plan.md` §4.6).
//!
//! These types are deliberately I/O-free so the backpressure and adaptation
//! logic can be unit-tested without sockets or files. `sparkdrop-net` drives
//! them from the data-connection tasks.

use std::collections::BTreeMap;

/// Chunk geometry for one file. `chunk_size == 0` means "no chunks",
/// which only happens for an empty file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChunkLayout {
    chunk_size: u32,
    chunk_count: u64,
    file_size: u64,
}

impl ChunkLayout {
    /// Build a layout for `file_size` bytes split into `chunk_size` chunks.
    /// A zero size yields an empty layout regardless of `chunk_size`.
    #[must_use]
    pub fn new(file_size: u64, chunk_size: u32) -> Self {
        if file_size == 0 || chunk_size == 0 {
            return Self {
                chunk_size: 0,
                chunk_count: 0,
                file_size,
            };
        }
        Self {
            chunk_size,
            chunk_count: file_size.div_ceil(u64::from(chunk_size)),
            file_size,
        }
    }

    #[must_use]
    pub const fn chunk_size(&self) -> u32 {
        self.chunk_size
    }

    #[must_use]
    pub const fn chunk_count(&self) -> u64 {
        self.chunk_count
    }

    #[must_use]
    pub const fn file_size(&self) -> u64 {
        self.file_size
    }

    /// Byte range `[start, end)` of chunk `index`.
    #[must_use]
    pub const fn range(&self, index: u64) -> Option<(u64, u64)> {
        if index >= self.chunk_count {
            return None;
        }
        let start = index * self.chunk_size as u64;
        let end = start + self.chunk_size as u64;
        Some((
            start,
            if end < self.file_size {
                end
            } else {
                self.file_size
            },
        ))
    }

    /// Chunk index containing `offset`, or `None` if the offset is not on a
    /// chunk boundary or beyond the file.
    #[must_use]
    pub const fn index_of(&self, offset: u64) -> Option<u64> {
        if self.chunk_size == 0 || offset >= self.file_size {
            return None;
        }
        let size = self.chunk_size as u64;
        if offset % size != 0 {
            return None;
        }
        let index = offset / size;
        if index < self.chunk_count {
            Some(index)
        } else {
            None
        }
    }
}

/// Key for one frame inside a connection's in-flight window.
pub type InFlightKey = (u32, u64);

/// Per-connection in-flight accounting. Chunks and batch files are reserved
/// before they are read so concurrent workers cannot overshoot the limit.
#[derive(Debug, Clone)]
pub struct InFlight {
    limit: u64,
    reserved: u64,
    outstanding: BTreeMap<InFlightKey, u32>,
}

impl InFlight {
    /// `limit` is the maximum number of unacknowledged payload bytes.
    #[must_use]
    pub fn new(limit: u64) -> Self {
        Self {
            limit: limit.max(1),
            reserved: 0,
            outstanding: BTreeMap::new(),
        }
    }

    #[must_use]
    pub const fn limit(&self) -> u64 {
        self.limit
    }

    #[must_use]
    pub const fn reserved(&self) -> u64 {
        self.reserved
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.outstanding.is_empty()
    }

    #[must_use]
    pub fn outstanding_count(&self) -> usize {
        self.outstanding.len()
    }

    /// Reserve `len` bytes for `file_id` at `offset`. Returns `false` when the
    /// limit would be exceeded; the caller waits for an ACK and retries.
    /// Reserving the same key twice is idempotent.
    pub fn try_reserve(&mut self, file_id: u32, offset: u64, len: u32) -> bool {
        if self.outstanding.contains_key(&(file_id, offset)) {
            return true;
        }
        let len = u64::from(len);
        if len > self.limit || self.reserved.saturating_add(len) > self.limit {
            return false;
        }
        self.reserved += len;
        self.outstanding.insert((file_id, offset), len as u32);
        true
    }

    /// Release a reserved frame and return its payload length.
    pub fn ack(&mut self, file_id: u32, offset: u64) -> Option<u32> {
        let len = self.outstanding.remove(&(file_id, offset))?;
        self.reserved = self.reserved.saturating_sub(u64::from(len));
        Some(len)
    }
}

/// What the adaptive controller wants the pool to do next.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StreamDecision {
    /// Keep the current pool size.
    Keep,
    /// Open one more data connection.
    Add,
    /// Retire the most recently added data connection.
    Remove,
}

/// Adaptive stream count (`plan.md` §4.6): start with two, probe by adding a
/// stream, and keep it only while throughput improves by at least 10%. A probe
/// that does not help removes the extra stream and backs off for 30 seconds
/// before trying again, up to three failed probes per session. The caller ticks
/// this once per two-second interval.
#[derive(Debug, Clone)]
pub struct AdaptiveStreams {
    current: usize,
    max: usize,
    last_rate: Option<f64>,
    probe_baseline: Option<f64>,
    failed_probes: u8,
    cooldown_ticks: u16,
}

/// Failed probes allowed before the controller stops adapting for this session.
const MAX_FAILED_PROBES: u8 = 3;
/// 30 seconds at the two-second adaptation interval.
const COOLDOWN_TICKS: u16 = 15;

impl AdaptiveStreams {
    #[must_use]
    pub fn new(initial: usize, max: usize) -> Self {
        let max = max.max(1);
        Self {
            current: initial.clamp(1, max),
            max,
            last_rate: None,
            probe_baseline: None,
            failed_probes: 0,
            cooldown_ticks: 0,
        }
    }

    #[must_use]
    pub const fn current(&self) -> usize {
        self.current
    }

    #[must_use]
    pub const fn max(&self) -> usize {
        self.max
    }

    /// Feed one throughput sample (bytes per second) measured over the last
    /// interval. The first sample only seeds the baseline.
    pub fn observe(&mut self, rate: f64) -> StreamDecision {
        if self.cooldown_ticks > 0 {
            self.cooldown_ticks -= 1;
            self.last_rate = Some(rate);
            return StreamDecision::Keep;
        }
        if self.last_rate.replace(rate).is_none() {
            return StreamDecision::Keep;
        }

        if let Some(baseline) = self.probe_baseline.take() {
            if rate >= baseline * 1.10 {
                if self.current < self.max {
                    // The extra stream paid off; probe once more.
                    self.probe_baseline = Some(rate);
                    self.current += 1;
                    return StreamDecision::Add;
                }
                // It paid off but we are at the ceiling.
                return StreamDecision::Keep;
            }
            // No measurable gain: drop the stream we just added and back off.
            self.current = self.current.saturating_sub(1).max(1);
            self.failed_probes = self.failed_probes.saturating_add(1);
            self.cooldown_ticks = COOLDOWN_TICKS;
            return StreamDecision::Remove;
        }

        if self.failed_probes >= MAX_FAILED_PROBES || self.current >= self.max {
            return StreamDecision::Keep;
        }
        self.probe_baseline = Some(rate);
        self.current += 1;
        StreamDecision::Add
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn layout_splits_exact_multiple() {
        let layout = ChunkLayout::new(12, 4);
        assert_eq!(layout.chunk_count(), 3);
        assert_eq!(layout.range(0), Some((0, 4)));
        assert_eq!(layout.range(2), Some((8, 12)));
        assert_eq!(layout.range(3), None);
    }

    #[test]
    fn layout_last_chunk_is_short() {
        let layout = ChunkLayout::new(10, 4);
        assert_eq!(layout.chunk_count(), 3);
        assert_eq!(layout.range(2), Some((8, 10)));
    }

    #[test]
    fn empty_file_has_no_chunks() {
        let layout = ChunkLayout::new(0, 4);
        assert_eq!(layout.chunk_count(), 0);
        assert_eq!(layout.range(0), None);
        assert_eq!(layout.index_of(0), None);
    }

    #[test]
    fn index_of_rejects_misaligned_offsets() {
        let layout = ChunkLayout::new(10, 4);
        assert_eq!(layout.index_of(0), Some(0));
        assert_eq!(layout.index_of(8), Some(2));
        assert_eq!(layout.index_of(3), None);
        assert_eq!(layout.index_of(10), None);
    }

    #[test]
    fn in_flight_enforces_the_limit() {
        let mut flow = InFlight::new(8);
        assert!(flow.try_reserve(1, 0, 4));
        assert!(flow.try_reserve(1, 4, 4));
        assert!(!flow.try_reserve(1, 8, 1));
        assert_eq!(flow.reserved(), 8);
        assert_eq!(flow.ack(1, 0), Some(4));
        assert!(flow.try_reserve(1, 8, 1));
        assert_eq!(flow.reserved(), 5);
    }

    #[test]
    fn in_flight_keys_files_separately() {
        let mut flow = InFlight::new(8);
        assert!(flow.try_reserve(1, 0, 4));
        assert!(flow.try_reserve(2, 0, 4));
        assert_eq!(flow.ack(1, 0), Some(4));
        assert_eq!(flow.reserved(), 4);
    }

    #[test]
    fn in_flight_ack_is_idempotent_for_unknown_offsets() {
        let mut flow = InFlight::new(8);
        assert_eq!(flow.ack(1, 0), None);
        assert!(flow.try_reserve(1, 0, 4));
        assert_eq!(flow.ack(1, 0), Some(4));
        assert_eq!(flow.ack(1, 0), None);
        assert!(flow.is_empty());
    }

    #[test]
    fn adaptive_needs_a_baseline_first() {
        let mut adaptive = AdaptiveStreams::new(2, 8);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        assert_eq!(adaptive.current(), 2);
    }

    #[test]
    fn adaptive_probes_then_keeps_a_winning_stream() {
        let mut adaptive = AdaptiveStreams::new(2, 8);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Add);
        assert_eq!(adaptive.current(), 3);
        assert_eq!(adaptive.observe(111.0), StreamDecision::Add);
        assert_eq!(adaptive.current(), 4);
    }

    #[test]
    fn adaptive_removes_a_stream_that_did_not_help() {
        let mut adaptive = AdaptiveStreams::new(2, 8);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Add);
        assert_eq!(adaptive.observe(105.0), StreamDecision::Remove);
        assert_eq!(adaptive.current(), 2);
        // A failed probe backs off instead of retrying immediately.
        assert_eq!(adaptive.observe(500.0), StreamDecision::Keep);
    }

    #[test]
    fn adaptive_retries_after_the_backoff_window() {
        let mut adaptive = AdaptiveStreams::new(2, 8);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Add);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Remove);
        for _ in 0..15 {
            assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        }
        assert_eq!(adaptive.observe(100.0), StreamDecision::Add);
        assert_eq!(adaptive.current(), 3);
    }

    #[test]
    fn adaptive_stops_at_max() {
        let mut adaptive = AdaptiveStreams::new(2, 3);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Keep);
        assert_eq!(adaptive.observe(100.0), StreamDecision::Add);
        assert_eq!(adaptive.observe(200.0), StreamDecision::Keep);
        assert_eq!(adaptive.current(), 3);
    }
}
