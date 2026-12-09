//! The terminal grid: pty bytes in, lines of text out.

use alacritty_terminal::Term;
use alacritty_terminal::event::VoidListener;
use alacritty_terminal::grid::{Dimensions, Row, Scroll};
use alacritty_terminal::index::{Column, Line, Point, Side};
use alacritty_terminal::selection::{Selection, SelectionType};
use alacritty_terminal::term::Config;
use alacritty_terminal::term::cell::{Cell, Flags};
use alacritty_terminal::vte::ansi::Processor;

use crate::GridSize;
use crate::screen::{self, Screen};

pub struct TerminalGrid {
    term: Term<VoidListener>,
    parser: Processor,
}

impl TerminalGrid {
    pub fn new(size: GridSize) -> Self {
        Self {
            term: Term::new(Config::default(), &Cells(size), VoidListener),
            parser: Processor::new(),
        }
    }

    /// Interprets pty output, escape sequences included.
    pub fn feed(&mut self, bytes: &[u8]) {
        self.parser.advance(&mut self.term, bytes);
    }

    /// The visible screen as it stands, blank rows and all, which is what a
    /// full screen application needs.
    pub fn screen(&self) -> Screen {
        screen::capture(&self.term)
    }

    pub fn resize(&mut self, size: GridSize) {
        self.term.resize(Cells(size));
    }

    /// Starts a selection at a cell of the visible screen.
    pub fn select_from(&mut self, row: u16, column: u16) {
        self.term.selection = Some(Selection::new(
            SelectionType::Simple,
            self.point(row, column),
            Side::Left,
        ));
    }

    /// Drags the open selection out to another cell.
    pub fn select_to(&mut self, row: u16, column: u16) {
        let point = self.point(row, column);
        if let Some(selection) = self.term.selection.as_mut() {
            selection.update(point, Side::Right);
        }
    }

    pub fn clear_selection(&mut self) {
        self.term.selection = None;
    }

    pub fn selection(&self) -> Option<String> {
        self.term
            .selection_to_string()
            .filter(|text| !text.is_empty())
    }

    // Screen rows count from the top of the view, the grid counts from the top
    // of the viewport, and scrolling back moves one against the other.
    fn point(&self, row: u16, column: u16) -> Point {
        Point::new(
            Line(row as i32 - self.term.grid().display_offset() as i32),
            Column(column as usize),
        )
    }

    /// Moves the view up the scrollback, positive is back in time.
    pub fn scroll(&mut self, lines: i32) {
        self.term.scroll_display(Scroll::Delta(lines));
    }

    pub fn scroll_to_bottom(&mut self) {
        self.term.scroll_display(Scroll::Bottom);
    }

    /// How far up the scrollback the view currently sits.
    pub fn scrolled(&self) -> usize {
        self.term.grid().display_offset()
    }

    /// The last `count` written rows, oldest first.
    pub fn tail(&self, count: usize) -> Vec<String> {
        let grid = self.term.grid();
        let topmost = self.term.topmost_line().0;
        let mut line = self.term.bottommost_line().0;

        // Rows below the output are blank, and the island has too few to spare.
        while line >= topmost && row_text(&grid[Line(line)]).is_empty() {
            line -= 1;
        }

        let mut rows = Vec::with_capacity(count);
        while line >= topmost && rows.len() < count {
            rows.push(row_text(&grid[Line(line)]));
            line -= 1;
        }

        rows.reverse();
        rows
    }
}

fn row_text(row: &Row<Cell>) -> String {
    let mut text = String::new();

    for column in 0..row.len() {
        let cell = &row[Column(column)];
        // A wide char owns two cells and the second one carries no text.
        if cell
            .flags
            .intersects(Flags::WIDE_CHAR_SPACER | Flags::LEADING_WIDE_CHAR_SPACER)
        {
            continue;
        }

        text.push(cell.c);
        text.extend(cell.zerowidth().unwrap_or_default());
    }

    text.trim_end().to_owned()
}

// Scrollback grows on its own, so a new grid starts with just its screen.
struct Cells(GridSize);

impl Dimensions for Cells {
    fn total_lines(&self) -> usize {
        self.screen_lines()
    }

    fn screen_lines(&self) -> usize {
        self.0.rows() as usize
    }

    fn columns(&self) -> usize {
        self.0.cols() as usize
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn grid(cols: u16, rows: u16) -> TerminalGrid {
        TerminalGrid::new(GridSize::new(cols, rows).expect("a valid grid"))
    }

    #[test]
    fn text_lands_in_the_grid() {
        let mut grid = grid(80, 24);

        grid.feed(b"hello");

        assert_eq!(grid.tail(1), ["hello"]);
    }

    #[test]
    fn line_breaks_split_rows() {
        let mut grid = grid(80, 24);

        grid.feed(b"one\r\ntwo\r\n");

        assert_eq!(grid.tail(2), ["one", "two"]);
    }

    #[test]
    fn colours_do_not_reach_the_text() {
        let mut grid = grid(80, 24);

        grid.feed(b"\x1b[31mred\x1b[0m");

        assert_eq!(grid.tail(1), ["red"]);
    }

    #[test]
    fn a_rewritten_row_keeps_its_last_text() {
        let mut grid = grid(80, 24);

        grid.feed(b"50%\r100%");

        assert_eq!(grid.tail(1), ["100%"]);
    }

    #[test]
    fn a_wide_char_is_not_doubled() {
        let mut grid = grid(80, 24);

        grid.feed("ok 🚀".as_bytes());

        assert_eq!(grid.tail(1), ["ok 🚀"]);
    }

    #[test]
    fn long_rows_wrap_to_the_grid_width() {
        let mut grid = grid(4, 24);

        grid.feed(b"abcdef");

        assert_eq!(grid.tail(2), ["abcd", "ef"]);
    }

    #[test]
    fn the_tail_reaches_into_scrollback() {
        let mut grid = grid(80, 3);

        for line in 1..=10 {
            grid.feed(format!("line {line}\r\n").as_bytes());
        }

        assert_eq!(
            grid.tail(5),
            ["line 6", "line 7", "line 8", "line 9", "line 10"]
        );
    }

    #[test]
    fn the_tail_stops_at_the_oldest_row() {
        let mut grid = grid(80, 24);

        grid.feed(b"only\r\n");

        assert_eq!(grid.tail(10), ["only"]);
    }

    #[test]
    fn an_untouched_grid_has_no_tail() {
        assert!(grid(80, 24).tail(4).is_empty());
    }

    fn screen_text(grid: &TerminalGrid) -> Vec<String> {
        grid.screen()
            .rows
            .iter()
            .map(|row| {
                row.spans
                    .iter()
                    .map(|span| span.text.as_str())
                    .collect::<String>()
                    .trim_end()
                    .to_owned()
            })
            .collect()
    }

    #[test]
    fn scrolling_back_shows_older_rows() {
        let mut grid = grid(80, 3);
        for line in 1..=10 {
            grid.feed(format!("line {line}\r\n").as_bytes());
        }
        let bottom = screen_text(&grid);

        grid.scroll(2);

        assert_eq!(grid.scrolled(), 2);
        assert_eq!(screen_text(&grid)[2], bottom[0]);
    }

    #[test]
    fn scrolling_back_down_returns_to_the_newest_rows() {
        let mut grid = grid(80, 3);
        for line in 1..=10 {
            grid.feed(format!("line {line}\r\n").as_bytes());
        }
        let bottom = screen_text(&grid);

        grid.scroll(2);
        grid.scroll_to_bottom();

        assert_eq!(grid.scrolled(), 0);
        assert_eq!(screen_text(&grid), bottom);
    }

    #[test]
    fn resizing_keeps_the_text() {
        let mut grid = grid(80, 24);
        grid.feed(b"before\r\n");

        grid.resize(GridSize::new(40, 10).expect("a valid grid"));
        grid.feed(b"after\r\n");

        assert_eq!(grid.tail(2), ["before", "after"]);
    }
}
