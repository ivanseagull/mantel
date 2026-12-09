//! A snapshot of the visible screen, colours and cursor included.

use alacritty_terminal::Term;
use alacritty_terminal::grid::{Dimensions, Row as GridRow};
use alacritty_terminal::index::{Column, Line};
use alacritty_terminal::term::TermMode;
use alacritty_terminal::term::cell::{Cell, Flags};
use alacritty_terminal::vte::ansi::Color as TerminalColor;

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Screen {
    pub rows: Vec<Row>,
    pub cursor: Option<Cursor>,
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Row {
    pub spans: Vec<Span>,
}

/// A run of cells that look alike, which is what a renderer draws in one go.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Span {
    pub text: String,
    pub foreground: Color,
    pub background: Color,
    pub style: Style,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Color {
    /// Whatever the theme calls text and background.
    Default,
    Indexed(u8),
    Rgb {
        red: u8,
        green: u8,
        blue: u8,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Style {
    pub bold: bool,
    pub dim: bool,
    pub italic: bool,
    pub underline: bool,
    pub strikeout: bool,
    pub inverse: bool,
    pub hidden: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Cursor {
    pub row: u16,
    pub column: u16,
}

pub(crate) fn capture<T>(term: &Term<T>) -> Screen {
    let grid = term.grid();
    // Scrolling back moves the window up the buffer, it does not move the text.
    let offset = grid.display_offset() as i32;
    let rows = (0..term.screen_lines() as i32)
        .map(|line| row(&grid[Line(line - offset)]))
        .collect();

    // An application that hides the cursor means it, vim and fzf both do, and
    // a cursor scrolled out of view is not on screen at all.
    let line = grid.cursor.point.line.0 + offset;
    let cursor = (term.mode().contains(TermMode::SHOW_CURSOR)
        && (0..term.screen_lines() as i32).contains(&line))
    .then_some(Cursor {
        row: line as u16,
        column: grid.cursor.point.column.0 as u16,
    });

    Screen { rows, cursor }
}

fn row(cells: &GridRow<Cell>) -> Row {
    let mut spans: Vec<Span> = Vec::new();

    for column in 0..cells.len() {
        let cell = &cells[Column(column)];
        // The second half of a wide char holds no text of its own.
        if cell
            .flags
            .intersects(Flags::WIDE_CHAR_SPACER | Flags::LEADING_WIDE_CHAR_SPACER)
        {
            continue;
        }

        let span = Span {
            text: String::new(),
            foreground: color(cell.fg),
            background: color(cell.bg),
            style: style(cell.flags),
        };

        let current = match spans.last_mut() {
            Some(last) if last.looks_like(&span) => last,
            _ => {
                spans.push(span);
                spans.last_mut().expect("the span was just pushed")
            }
        };

        current.text.push(cell.c);
        current.text.extend(cell.zerowidth().unwrap_or_default());
    }

    Row { spans }
}

impl Span {
    fn looks_like(&self, other: &Span) -> bool {
        self.foreground == other.foreground
            && self.background == other.background
            && self.style == other.style
    }
}

fn color(color: TerminalColor) -> Color {
    match color {
        TerminalColor::Spec(rgb) => Color::Rgb {
            red: rgb.r,
            green: rgb.g,
            blue: rgb.b,
        },
        TerminalColor::Indexed(index) => Color::Indexed(index),
        // Names above the palette are the theme's own text, background and
        // cursor colours, which only the app knows.
        TerminalColor::Named(named) => match named as usize {
            index @ 0..=15 => Color::Indexed(index as u8),
            _ => Color::Default,
        },
    }
}

fn style(flags: Flags) -> Style {
    Style {
        bold: flags.contains(Flags::BOLD),
        dim: flags.contains(Flags::DIM),
        italic: flags.contains(Flags::ITALIC),
        underline: flags.intersects(Flags::ALL_UNDERLINES),
        strikeout: flags.contains(Flags::STRIKEOUT),
        inverse: flags.contains(Flags::INVERSE),
        hidden: flags.contains(Flags::HIDDEN),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{GridSize, TerminalGrid};

    fn grid(cols: u16, rows: u16) -> TerminalGrid {
        TerminalGrid::new(GridSize::new(cols, rows).expect("a valid grid"))
    }

    fn text(row: &Row) -> String {
        row.spans.iter().map(|span| span.text.as_str()).collect()
    }

    #[test]
    fn every_row_of_the_screen_is_there() {
        let screen = grid(10, 3).screen();

        assert_eq!(screen.rows.len(), 3);
        assert_eq!(text(&screen.rows[0]), " ".repeat(10));
    }

    #[test]
    fn a_colour_change_starts_a_new_span() {
        let mut grid = grid(20, 2);

        grid.feed(b"\x1b[31mred\x1b[0m ok");

        let spans = &grid.screen().rows[0].spans;
        assert_eq!(spans[0].text, "red");
        assert_eq!(spans[0].foreground, Color::Indexed(1));
        assert!(spans[1].text.starts_with(" ok"));
        assert_eq!(spans[1].foreground, Color::Default);
    }

    #[test]
    fn a_true_colour_keeps_its_channels() {
        let mut grid = grid(10, 2);

        grid.feed(b"\x1b[38;2;10;20;30mx");

        assert_eq!(
            grid.screen().rows[0].spans[0].foreground,
            Color::Rgb {
                red: 10,
                green: 20,
                blue: 30
            }
        );
    }

    #[test]
    fn bold_and_italic_reach_the_style() {
        let mut grid = grid(10, 2);

        grid.feed(b"\x1b[1m\x1b[3mhi");

        let style = grid.screen().rows[0].spans[0].style;
        assert!(style.bold);
        assert!(style.italic);
        assert!(!style.underline);
    }

    #[test]
    fn the_cursor_sits_after_the_text() {
        let mut grid = grid(10, 2);

        grid.feed(b"ab");

        assert_eq!(grid.screen().cursor, Some(Cursor { row: 0, column: 2 }));
    }

    #[test]
    fn a_hidden_cursor_is_not_reported() {
        let mut grid = grid(10, 2);

        grid.feed(b"\x1b[?25l");

        assert_eq!(grid.screen().cursor, None);
    }

    #[test]
    fn a_wide_char_takes_one_place_in_the_text() {
        let mut grid = grid(10, 2);

        grid.feed("ok 🚀".as_bytes());

        assert!(text(&grid.screen().rows[0]).starts_with("ok 🚀"));
    }
}
