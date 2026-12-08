//! Shell integration marks: what is running, for how long, and where.

use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

const ESC: u8 = 0x1b;
const BEL: u8 = 0x07;

// Image and clipboard sequences carry payloads we never read, so the buffer has
// a ceiling instead of growing with them.
const MAX_PAYLOAD: usize = 4 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CommandEvent {
    Started,
    Finished {
        exit: Option<i32>,
        duration: Duration,
    },
    CommandLine(String),
    DirectoryChanged(PathBuf),
    HostChanged(String),
    TitleChanged(String),
}

/// Tracks the shell through the marks it writes into its own output.
#[derive(Debug, Default)]
pub struct Lifecycle {
    scanner: OscScanner,
    running: Option<Instant>,
    command_line: Option<String>,
    directory: Option<PathBuf>,
    host: Option<String>,
    title: Option<String>,
}

impl Lifecycle {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn feed(&mut self, bytes: &[u8]) -> Vec<CommandEvent> {
        self.scanner
            .scan(bytes)
            .into_iter()
            .filter_map(|mark| self.apply(mark))
            .collect()
    }

    /// Some while a command is running, which is what the pill animates on.
    pub fn running_for(&self) -> Option<Duration> {
        self.running.map(|since| since.elapsed())
    }

    /// The command the shell is about to run, when its integration reports one.
    pub fn command_line(&self) -> Option<&str> {
        self.command_line.as_deref()
    }

    pub fn directory(&self) -> Option<&Path> {
        self.directory.as_deref()
    }

    pub fn host(&self) -> Option<&str> {
        self.host.as_deref()
    }

    pub fn title(&self) -> Option<&str> {
        self.title.as_deref()
    }

    fn apply(&mut self, mark: Mark) -> Option<CommandEvent> {
        match mark {
            Mark::OutputStart => {
                self.running = Some(Instant::now());
                Some(CommandEvent::Started)
            }
            Mark::CommandEnd(exit) => self.finish(exit),
            // A fresh prompt means the shell is back even if nothing reported a code.
            Mark::PromptStart => self.finish(None),
            Mark::CommandLine(line) => {
                self.command_line = Some(line.clone());
                Some(CommandEvent::CommandLine(line))
            }
            Mark::Directory(path) => {
                // OSC 7 comes with every prompt, so only real moves are events.
                (self.directory.as_deref() != Some(path.as_path())).then(|| {
                    self.directory = Some(path.clone());
                    CommandEvent::DirectoryChanged(path)
                })
            }
            Mark::Host(host) => (self.host.as_deref() != Some(host.as_str())).then(|| {
                self.host = Some(host.clone());
                CommandEvent::HostChanged(host)
            }),
            Mark::Title(title) => (self.title.as_deref() != Some(title.as_str())).then(|| {
                self.title = Some(title.clone());
                CommandEvent::TitleChanged(title)
            }),
        }
    }

    // An end mark with nothing running is the shell reporting an empty prompt.
    fn finish(&mut self, exit: Option<i32>) -> Option<CommandEvent> {
        let started = self.running.take()?;
        Some(CommandEvent::Finished {
            exit,
            duration: started.elapsed(),
        })
    }
}

#[derive(Debug, PartialEq, Eq)]
enum Mark {
    PromptStart,
    OutputStart,
    CommandEnd(Option<i32>),
    CommandLine(String),
    Directory(PathBuf),
    Host(String),
    Title(String),
}

/// Pulls OSC strings out of a byte stream that is also going to the grid.
#[derive(Debug, Default)]
struct OscScanner {
    state: State,
    payload: Vec<u8>,
    dropped: bool,
}

#[derive(Debug, Default, Clone, Copy)]
enum State {
    #[default]
    Ground,
    Escape,
    Payload,
    PayloadEscape,
}

impl OscScanner {
    fn scan(&mut self, bytes: &[u8]) -> Vec<Mark> {
        let mut marks = Vec::new();

        for &byte in bytes {
            match self.state {
                State::Ground => {
                    if byte == ESC {
                        self.state = State::Escape;
                    }
                }
                State::Escape => {
                    self.state = match byte {
                        b']' => State::Payload,
                        ESC => State::Escape,
                        _ => State::Ground,
                    };
                }
                State::Payload => match byte {
                    BEL => self.close(&mut marks),
                    ESC => self.state = State::PayloadEscape,
                    _ if self.payload.len() < MAX_PAYLOAD => self.payload.push(byte),
                    _ => self.dropped = true,
                },
                State::PayloadEscape => {
                    if byte == b'\\' {
                        self.close(&mut marks);
                    } else {
                        // Anything other than a string terminator abandons the payload.
                        self.reset(if byte == ESC {
                            State::Escape
                        } else {
                            State::Ground
                        });
                    }
                }
            }
        }

        marks
    }

    fn close(&mut self, marks: &mut Vec<Mark>) {
        if !self.dropped {
            marks.extend(parse_mark(&self.payload));
        }
        self.reset(State::Ground);
    }

    fn reset(&mut self, state: State) {
        self.payload.clear();
        self.dropped = false;
        self.state = state;
    }
}

fn parse_mark(payload: &[u8]) -> Option<Mark> {
    let (code, value) = std::str::from_utf8(payload).ok()?.split_once(';')?;

    match code {
        // VS Code mirrors the OSC 133 marks under a number of its own.
        "133" | "633" => parse_prompt_mark(value),
        "7" => parse_directory(value).map(Mark::Directory),
        "1337" => parse_iterm_mark(value),
        "0" | "2" => Some(Mark::Title(value.to_owned())),
        _ => None,
    }
}

fn parse_prompt_mark(value: &str) -> Option<Mark> {
    // Marks carry trailing key=value fields that mean nothing to us.
    let (kind, fields) = value.split_once(';').unwrap_or((value, ""));

    let first = fields.split(';').next().unwrap_or_default();

    match kind {
        "A" => Some(Mark::PromptStart),
        "C" => Some(Mark::OutputStart),
        "D" => Some(Mark::CommandEnd(first.parse().ok())),
        // E is the one thing OSC 133 has no mark for, the command line itself.
        "E" => Some(Mark::CommandLine(decode(first, "\\x"))),
        _ => None,
    }
}

// iTerm2 reports the directory and the host through its own sequence, so an
// integration a person already installed needs no plugin of ours.
fn parse_iterm_mark(value: &str) -> Option<Mark> {
    let (key, value) = value.split_once('=')?;

    match key {
        "CurrentDir" => Some(Mark::Directory(PathBuf::from(value))),
        "RemoteHost" => Some(Mark::Host(value.to_owned())),
        _ => None,
    }
}

fn parse_directory(value: &str) -> Option<PathBuf> {
    let path = match value.strip_prefix("file://") {
        // The hostname sits between the scheme and the path, empty when local.
        Some(rest) => rest.find('/').map(|start| &rest[start..])?,
        None => value.starts_with('/').then_some(value)?,
    };

    Some(PathBuf::from(decode(path, "%")))
}

// Percent encoding in a file url and the \\xHH escapes in a command line differ
// only in the prefix that introduces a byte.
fn decode(text: &str, prefix: &str) -> String {
    let bytes = text.as_bytes();
    let mut decoded = Vec::with_capacity(bytes.len());
    let mut index = 0;

    while index < bytes.len() {
        let escaped = match bytes[index..].strip_prefix(prefix.as_bytes()) {
            Some(&[high, low, ..]) => from_hex(high, low),
            _ => None,
        };

        match escaped {
            Some(byte) => {
                decoded.push(byte);
                index += prefix.len() + 2;
            }
            None => {
                decoded.push(bytes[index]);
                index += 1;
            }
        }
    }

    String::from_utf8_lossy(&decoded).into_owned()
}

fn from_hex(high: u8, low: u8) -> Option<u8> {
    let digit = |byte: u8| char::from(byte).to_digit(16).map(|digit| digit as u8);
    Some(digit(high)? << 4 | digit(low)?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::thread::sleep;

    #[test]
    fn an_output_mark_starts_a_command() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]133;C\x07");

        assert_eq!(events, [CommandEvent::Started]);
        assert!(lifecycle.running_for().is_some());
    }

    #[test]
    fn an_end_mark_carries_the_exit_code() {
        let mut lifecycle = Lifecycle::new();
        lifecycle.feed(b"\x1b]133;C\x07");

        let events = lifecycle.feed(b"\x1b]133;D;1\x1b\\");

        assert!(matches!(
            events.as_slice(),
            [CommandEvent::Finished { exit: Some(1), .. }]
        ));
        assert!(lifecycle.running_for().is_none());
    }

    #[test]
    fn a_command_is_timed_from_its_output() {
        let mut lifecycle = Lifecycle::new();
        lifecycle.feed(b"\x1b]133;C\x07");
        sleep(Duration::from_millis(20));

        let events = lifecycle.feed(b"\x1b]133;D;0\x07");

        let CommandEvent::Finished { duration, .. } = events[0] else {
            panic!("the command finished");
        };
        assert!(duration >= Duration::from_millis(20));
    }

    #[test]
    fn an_empty_prompt_finishes_nothing() {
        let mut lifecycle = Lifecycle::new();

        assert!(lifecycle.feed(b"\x1b]133;D;0\x07").is_empty());
    }

    #[test]
    fn a_new_prompt_ends_a_command_without_a_code() {
        let mut lifecycle = Lifecycle::new();
        lifecycle.feed(b"\x1b]133;C\x07");

        let events = lifecycle.feed(b"\x1b]133;A;aid=7\x07");

        assert!(matches!(
            events.as_slice(),
            [CommandEvent::Finished { exit: None, .. }]
        ));
    }

    #[test]
    fn the_directory_comes_from_osc_7() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]7;file://mac/Users/ivan/Projects\x07");

        assert_eq!(
            events,
            [CommandEvent::DirectoryChanged(PathBuf::from(
                "/Users/ivan/Projects"
            ))]
        );
        assert_eq!(
            lifecycle.directory(),
            Some(Path::new("/Users/ivan/Projects"))
        );
    }

    #[test]
    fn escaped_characters_in_a_directory_are_decoded() {
        let mut lifecycle = Lifecycle::new();

        lifecycle.feed("\x1b]7;file:///Users/ivan/моя%20папка\x07".as_bytes());

        assert_eq!(
            lifecycle.directory(),
            Some(Path::new("/Users/ivan/моя папка"))
        );
    }

    #[test]
    fn standing_still_is_not_a_directory_change() {
        let mut lifecycle = Lifecycle::new();
        lifecycle.feed(b"\x1b]7;file:///tmp\x07");

        assert!(lifecycle.feed(b"\x1b]7;file:///tmp\x07").is_empty());
    }

    #[test]
    fn the_title_comes_from_osc_2() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]2;ssh prod\x07");

        assert_eq!(events, [CommandEvent::TitleChanged("ssh prod".to_owned())]);
        assert_eq!(lifecycle.title(), Some("ssh prod"));
    }

    #[test]
    fn a_command_line_comes_from_the_vs_code_mark() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]633;E;cargo test;7f3a\x07");

        assert_eq!(events, [CommandEvent::CommandLine("cargo test".to_owned())]);
        assert_eq!(lifecycle.command_line(), Some("cargo test"));
    }

    #[test]
    fn escaped_separators_in_a_command_line_are_decoded() {
        let mut lifecycle = Lifecycle::new();

        lifecycle.feed(b"\x1b]633;E;echo a\\x3bb\x07");

        assert_eq!(lifecycle.command_line(), Some("echo a;b"));
    }

    #[test]
    fn vs_code_marks_run_the_same_lifecycle() {
        let mut lifecycle = Lifecycle::new();

        assert_eq!(lifecycle.feed(b"\x1b]633;C\x07"), [CommandEvent::Started]);
        assert!(matches!(
            lifecycle.feed(b"\x1b]633;D;2\x07").as_slice(),
            [CommandEvent::Finished { exit: Some(2), .. }]
        ));
    }

    #[test]
    fn the_directory_comes_from_the_iterm_mark() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]1337;CurrentDir=/Users/ivan/Projects\x07");

        assert_eq!(
            events,
            [CommandEvent::DirectoryChanged(PathBuf::from(
                "/Users/ivan/Projects"
            ))]
        );
    }

    #[test]
    fn the_host_comes_from_the_iterm_mark() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(b"\x1b]1337;RemoteHost=ivan@prod\x07");

        assert_eq!(events, [CommandEvent::HostChanged("ivan@prod".to_owned())]);
        assert_eq!(lifecycle.host(), Some("ivan@prod"));
    }

    #[test]
    fn a_mark_split_across_reads_still_arrives() {
        let mut lifecycle = Lifecycle::new();

        assert!(lifecycle.feed(b"log line\r\n\x1b]13").is_empty());
        assert!(lifecycle.feed(b"3;C").is_empty());

        assert_eq!(lifecycle.feed(b"\x07"), [CommandEvent::Started]);
    }

    #[test]
    fn other_sequences_are_left_alone() {
        let mut lifecycle = Lifecycle::new();

        let events = lifecycle.feed(
            b"\x1b[31mred\x1b[0m\x1b]4;1;rgb:ff/00/00\x07\x1b]11;?\x07\x1b]1337;File=:abc\x07",
        );

        assert!(events.is_empty());
    }

    #[test]
    fn an_oversized_payload_is_dropped_without_losing_the_next_mark() {
        let mut lifecycle = Lifecycle::new();
        let mut flood = b"\x1b]52;c;".to_vec();
        flood.extend(std::iter::repeat_n(b'A', MAX_PAYLOAD * 2));
        flood.push(BEL);

        assert!(lifecycle.feed(&flood).is_empty());

        assert_eq!(lifecycle.feed(b"\x1b]133;C\x07"), [CommandEvent::Started]);
    }

    #[test]
    fn an_abandoned_payload_does_not_leak_into_the_next_one() {
        let mut lifecycle = Lifecycle::new();

        assert!(lifecycle.feed(b"\x1b]2;half\x1b[0m").is_empty());

        assert_eq!(
            lifecycle.feed(b"\x1b]2;whole\x07"),
            [CommandEvent::TitleChanged("whole".to_owned())]
        );
    }
}
