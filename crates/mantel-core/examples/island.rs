//! A rough island in a terminal window, to watch the core work while the real
//! app does not exist yet.

use std::io::{Read, Write, stdin, stdout};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError};
use std::thread;
use std::time::Duration;

use mantel_core::{Color, CommandEvent, GridSize, Lifecycle, PtySession, Span, TerminalGrid};

const COLS: u16 = 76;
const ROWS: u16 = 14;
const FRAME: Duration = Duration::from_millis(33);

fn main() {
    let size = GridSize::new(COLS, ROWS).expect("a valid island");
    let mut session = PtySession::spawn(size).expect("the login shell starts");
    let mut grid = TerminalGrid::new(size);
    let mut lifecycle = Lifecycle::new();
    let mut last: Option<(Option<i32>, Duration)> = None;

    // The plugin is not in anyone's zshrc yet, so the preview loads it itself.
    let start = format!("source \"{}\"\nclear\n", plugin().display());
    session
        .write(start.as_bytes())
        .expect("the pty takes input");

    let hosted = unsafe { libc::isatty(libc::STDIN_FILENO) } == 1;
    let saved = hosted.then(raw_mode);
    if hosted {
        print!("\x1b[?1049h\x1b[?25l");
    }

    let typed = read_keys();
    let mut changed = true;

    loop {
        match session.output().recv_timeout(FRAME) {
            Ok(chunk) => {
                changed = true;
                grid.feed(&chunk);
                for event in lifecycle.feed(&chunk) {
                    if let CommandEvent::Finished { exit, duration } = event {
                        last = Some((exit, duration));
                    }
                }
            }
            Err(RecvTimeoutError::Timeout) => {}
            // The channel closes when the shell exits, and so does the preview.
            Err(RecvTimeoutError::Disconnected) => break,
        }

        while let Ok(keys) = typed.try_recv() {
            if session.write(&keys).is_err() {
                break;
            }
        }

        if changed || lifecycle.running_for().is_some() {
            draw(&grid, &lifecycle, last, hosted);
            changed = false;
        }
    }

    if hosted {
        print!("\x1b[?25h\x1b[?1049l");
    }
    if let Some(saved) = saved {
        restore(&saved);
    }
}

fn draw(
    grid: &TerminalGrid,
    lifecycle: &Lifecycle,
    last: Option<(Option<i32>, Duration)>,
    hosted: bool,
) {
    let mut frame = String::new();
    if hosted {
        frame.push_str("\x1b[H");
    }

    frame.push_str(&format!("\x1b[K  {}\r\n", pill(lifecycle, last)));
    frame.push_str(&format!("\x1b[K  {}\r\n", "─".repeat(COLS as usize)));

    let screen = grid.screen();
    for row in &screen.rows {
        frame.push_str("  ");
        for span in &row.spans {
            frame.push_str(&paint(span));
            frame.push_str(&span.text);
        }
        frame.push_str("\x1b[0m\x1b[K\r\n");
    }

    if hosted {
        frame.push_str("\x1b[J");
        // Two header rows above and two columns of padding to the left.
        match screen.cursor {
            Some(cursor) => frame.push_str(&format!(
                "\x1b[{};{}H\x1b[?25h",
                cursor.row + 3,
                cursor.column + 3
            )),
            None => frame.push_str("\x1b[?25l"),
        }
    }

    let mut out = stdout().lock();
    let _ = out.write_all(frame.as_bytes());
    let _ = out.flush();
}

// The preview is itself a terminal, so a span goes back out as the escape
// sequence it came from.
fn paint(span: &Span) -> String {
    let mut codes = vec!["0".to_owned()];

    for (set, code) in [
        (span.style.bold, "1"),
        (span.style.dim, "2"),
        (span.style.italic, "3"),
        (span.style.underline, "4"),
        (span.style.inverse, "7"),
        (span.style.hidden, "8"),
        (span.style.strikeout, "9"),
    ] {
        if set {
            codes.push(code.to_owned());
        }
    }

    codes.extend(ink(span.foreground, 38));
    codes.extend(ink(span.background, 48));

    format!("\x1b[{}m", codes.join(";"))
}

fn ink(color: Color, layer: u8) -> Option<String> {
    match color {
        Color::Default => None,
        Color::Indexed(index) => Some(format!("{layer};5;{index}")),
        Color::Rgb { red, green, blue } => Some(format!("{layer};2;{red};{green};{blue}")),
    }
}

fn pill(lifecycle: &Lifecycle, last: Option<(Option<i32>, Duration)>) -> String {
    let running = lifecycle.running_for();
    let state = match (running, last) {
        (Some(elapsed), _) => format!("running {:.1}s", elapsed.as_secs_f32()),
        (None, Some((Some(0), took))) => format!("ok {:.1}s", took.as_secs_f32()),
        (None, Some((Some(code), took))) => format!("exit {code} after {:.1}s", took.as_secs_f32()),
        (None, Some((None, took))) => format!("stopped after {:.1}s", took.as_secs_f32()),
        (None, None) => "idle".to_owned(),
    };

    format!(
        "{} {}   {state}   {}",
        if running.is_some() { "●" } else { "○" },
        lifecycle.command_line().unwrap_or("mantel"),
        place(lifecycle),
    )
}

fn place(lifecycle: &Lifecycle) -> String {
    let directory = lifecycle.directory().map_or_else(
        || "~".to_owned(),
        |path| match std::env::var_os("HOME").map(PathBuf::from) {
            Some(home) => path.strip_prefix(&home).map_or_else(
                |_| path.display().to_string(),
                |rest| match rest.as_os_str().is_empty() {
                    true => "~".to_owned(),
                    false => format!("~/{}", rest.display()),
                },
            ),
            None => path.display().to_string(),
        },
    );

    match lifecycle.host() {
        Some(host) => format!("{host} {directory}"),
        None => directory,
    }
}

fn read_keys() -> Receiver<Vec<u8>> {
    let (keys, typed) = mpsc::channel();

    thread::spawn(move || {
        let mut buffer = [0u8; 1024];
        let mut input = stdin().lock();

        while let Ok(read) = input.read(&mut buffer) {
            if read == 0 || keys.send(buffer[..read].to_vec()).is_err() {
                break;
            }
        }
    });

    typed
}

// The outer terminal has to stop interpreting keys, otherwise ctrl-c lands here
// instead of in the shell we are hosting.
fn raw_mode() -> libc::termios {
    unsafe {
        let mut saved: libc::termios = std::mem::zeroed();
        libc::tcgetattr(libc::STDIN_FILENO, &mut saved);

        let mut raw = saved;
        libc::cfmakeraw(&mut raw);
        libc::tcsetattr(libc::STDIN_FILENO, libc::TCSANOW, &raw);

        saved
    }
}

fn restore(saved: &libc::termios) {
    unsafe { libc::tcsetattr(libc::STDIN_FILENO, libc::TCSANOW, saved) };
}

fn plugin() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../shell/mantel.zsh")
}
