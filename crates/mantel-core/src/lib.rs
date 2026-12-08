//! Terminal core: sessions, grids and the command lifecycle.

mod grid;
mod lifecycle;
mod screen;
mod session;
mod terminal;

pub use grid::TerminalGrid;
pub use lifecycle::{CommandEvent, Lifecycle};
pub use screen::{Color, Cursor, Row, Screen, Span, Style};
pub use session::{PtySession, SessionError};
pub use terminal::Terminal;

use std::sync::atomic::{AtomicU64, Ordering};

/// Handle to a live shell session.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct SessionId(u64);

impl SessionId {
    // Never reused, so a stale handle from the UI cannot hit a newer session.
    pub fn next() -> Self {
        static COUNTER: AtomicU64 = AtomicU64::new(1);
        Self(COUNTER.fetch_add(1, Ordering::Relaxed))
    }

    pub fn get(self) -> u64 {
        self.0
    }
}

/// Size of a terminal grid in cells.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct GridSize {
    cols: u16,
    rows: u16,
}

impl GridSize {
    // Zero in either direction would make every later cell lookup a special case.
    pub fn new(cols: u16, rows: u16) -> Option<Self> {
        (cols > 0 && rows > 0).then_some(Self { cols, rows })
    }

    pub fn cols(self) -> u16 {
        self.cols
    }

    pub fn rows(self) -> u16 {
        self.rows
    }

    pub fn cells(self) -> usize {
        self.cols as usize * self.rows as usize
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grid_size_rejects_an_empty_dimension() {
        assert!(GridSize::new(0, 24).is_none());
        assert!(GridSize::new(80, 0).is_none());
    }

    #[test]
    fn grid_size_counts_its_cells() {
        let size = GridSize::new(80, 24).expect("80x24 is a valid grid");
        assert_eq!(size.cells(), 1920);
    }

    #[test]
    fn session_ids_do_not_repeat() {
        assert_ne!(SessionId::next(), SessionId::next());
    }
}
