//! The zsh plugin and the mark parser, against a real shell in a real pty.

use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use mantel_core::{CommandEvent, GridSize, Lifecycle, PtySession};
use portable_pty::CommandBuilder;

const TIMEOUT: Duration = Duration::from_secs(20);

/// Runs `script` under the plugin and returns everything the marks reported.
fn run(script: &str) -> Vec<CommandEvent> {
    let mut command = CommandBuilder::new("/bin/zsh");
    // -f skips the user's own config, -i turns on the hooks the plugin needs.
    command.args(["-f", "-i"]);
    command.env("TERM", "xterm-256color");
    command.env("TERM_PROGRAM", "Mantel");

    let size = GridSize::new(80, 24).expect("a valid grid");
    let mut session = PtySession::spawn_command(command, size).expect("zsh starts");
    let input = format!("source \"{}\"\n{script}\nexit\n", plugin().display());
    session
        .write(input.as_bytes())
        .expect("the pty takes input");

    let mut lifecycle = Lifecycle::new();
    let mut events = Vec::new();
    let deadline = Instant::now() + TIMEOUT;

    // The shell closes the channel on exit, which is the end of the transcript.
    while let Ok(chunk) = session
        .output()
        .recv_timeout(deadline.saturating_duration_since(Instant::now()))
    {
        events.extend(lifecycle.feed(&chunk));
    }

    events
}

fn plugin() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../shell/mantel.zsh")
}

#[test]
fn a_command_reports_its_duration_and_success() {
    let events = run("sleep 0.2");

    let finished = events
        .iter()
        .find_map(|event| match event {
            CommandEvent::Finished { exit, duration } => Some((*exit, *duration)),
            _ => None,
        })
        .expect("the command reported its end");

    assert_eq!(finished.0, Some(0));
    assert!(finished.1 >= Duration::from_millis(150));
}

#[test]
fn a_failing_command_reports_its_code() {
    let events = run("false");

    assert!(
        events
            .iter()
            .any(|event| matches!(event, CommandEvent::Finished { exit: Some(1), .. }))
    );
}

#[test]
fn the_command_line_arrives() {
    let events = run("echo hi");

    assert!(events.contains(&CommandEvent::CommandLine("echo hi".to_owned())));
}

#[test]
fn a_command_line_keeps_its_separators_and_its_words() {
    let events = run("echo 'a;b' привет");

    assert!(
        events.contains(&CommandEvent::CommandLine("echo 'a;b' привет".to_owned())),
        "got {events:?}"
    );
}

#[test]
fn the_working_directory_follows_the_shell() {
    let events = run("cd /tmp");

    assert!(events.contains(&CommandEvent::DirectoryChanged(PathBuf::from("/tmp"))));
}

#[test]
fn a_directory_with_awkward_characters_survives_the_round_trip() {
    let directory = std::env::temp_dir().join("mantel тест папка");
    std::fs::create_dir_all(&directory).expect("the directory is created");

    let events = run(&format!("cd \"{}\"", directory.display()));

    std::fs::remove_dir_all(&directory).ok();
    assert!(events.contains(&CommandEvent::DirectoryChanged(directory)));
}

#[test]
fn an_empty_prompt_reports_nothing() {
    let events = run("");

    assert!(
        !events
            .iter()
            .any(|event| matches!(event, CommandEvent::Finished { .. })),
        "an empty line should not look like a finished command, got {events:?}"
    );
}
