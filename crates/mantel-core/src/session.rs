//! A shell running behind a pty, with its output streaming into a channel.

use std::io::{Read, Write};
use std::sync::mpsc::{self, Receiver};
use std::thread;

use portable_pty::{Child, CommandBuilder, MasterPty, PtySize, native_pty_system};

use crate::{GridSize, SessionId};

const READ_BUFFER: usize = 8 * 1024;

#[derive(Debug, thiserror::Error)]
pub enum SessionError {
    // portable-pty reports anyhow errors, which are not std errors, so the
    // chain is flattened into a message instead of kept as a source.
    #[error("could not open a pty: {0}")]
    OpenPty(String),
    #[error("could not start {command}: {reason}")]
    Spawn { command: String, reason: String },
    #[error("could not resize the pty: {0}")]
    Resize(String),
    #[error("could not talk to the pty: {0}")]
    Io(#[from] std::io::Error),
}

pub struct PtySession {
    id: SessionId,
    size: GridSize,
    master: Box<dyn MasterPty + Send>,
    child: Box<dyn Child + Send + Sync>,
    writer: Box<dyn Write + Send>,
    output: Receiver<Vec<u8>>,
}

impl PtySession {
    /// Starts the user's login shell, the way a terminal emulator would.
    pub fn spawn(size: GridSize) -> Result<Self, SessionError> {
        Self::spawn_with(size, &[], None)
    }

    /// The same shell with extra environment, which is how shell integration
    /// gets in without typing anything into the session, and with a directory
    /// to start in, so getting there is not typed either.
    pub fn spawn_with(
        size: GridSize,
        env: &[(String, String)],
        directory: Option<&str>,
    ) -> Result<Self, SessionError> {
        let mut command = login_shell(directory);
        for (name, value) in env {
            command.env(name, value);
        }

        Self::spawn_command(command, size)
    }

    pub fn spawn_command(command: CommandBuilder, size: GridSize) -> Result<Self, SessionError> {
        let described = format!("{command:?}");
        let pair = native_pty_system()
            .openpty(pty_size(size))
            .map_err(|err| SessionError::OpenPty(err.to_string()))?;

        let child = pair
            .slave
            .spawn_command(command)
            .map_err(|err| SessionError::Spawn {
                command: described,
                reason: err.to_string(),
            })?;

        // The slave end has to go before anyone reads, otherwise this process
        // keeps it open and the reader never sees EOF when the shell exits.
        drop(pair.slave);

        let mut reader = pair
            .master
            .try_clone_reader()
            .map_err(|err| SessionError::OpenPty(err.to_string()))?;
        let writer = pair
            .master
            .take_writer()
            .map_err(|err| SessionError::OpenPty(err.to_string()))?;

        let (sender, output) = mpsc::channel();
        thread::spawn(move || {
            let mut buffer = [0u8; READ_BUFFER];
            loop {
                match reader.read(&mut buffer) {
                    Ok(0) => break,
                    Ok(read) => {
                        if sender.send(buffer[..read].to_vec()).is_err() {
                            break;
                        }
                    }
                    Err(_) => break,
                }
            }
        });

        Ok(Self {
            id: SessionId::next(),
            size,
            master: pair.master,
            child,
            writer,
            output,
        })
    }

    pub fn id(&self) -> SessionId {
        self.id
    }

    pub fn size(&self) -> GridSize {
        self.size
    }

    /// Closes when the shell exits, so a disconnected channel is how the UI
    /// learns the session is over.
    pub fn output(&self) -> &Receiver<Vec<u8>> {
        &self.output
    }

    pub fn write(&mut self, bytes: &[u8]) -> Result<(), SessionError> {
        self.writer.write_all(bytes)?;
        self.writer.flush()?;
        Ok(())
    }

    pub fn resize(&mut self, size: GridSize) -> Result<(), SessionError> {
        self.master
            .resize(pty_size(size))
            .map_err(|err| SessionError::Resize(err.to_string()))?;
        self.size = size;
        Ok(())
    }
}

impl Drop for PtySession {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn login_shell(directory: Option<&str>) -> CommandBuilder {
    let shell = std::env::var("SHELL").unwrap_or_else(|_| "/bin/zsh".to_owned());
    let mut command = CommandBuilder::new(shell);
    command.arg("-l");
    // Anything less than xterm-256color and oh-my-zsh themes lose their colours.
    command.env("TERM", "xterm-256color");
    command.env("COLORTERM", "truecolor");
    command.env("TERM_PROGRAM", "Mantel");
    command.env("TERM_PROGRAM_VERSION", env!("CARGO_PKG_VERSION"));
    match directory {
        Some(directory) => command.cwd(directory),
        // A shell with nowhere to be starts at home, like every other one.
        None => {
            if let Some(home) = std::env::var_os("HOME") {
                command.cwd(home);
            }
        }
    }
    command
}

fn pty_size(size: GridSize) -> PtySize {
    PtySize {
        rows: size.rows(),
        cols: size.cols(),
        pixel_width: 0,
        pixel_height: 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    fn grid() -> GridSize {
        GridSize::new(80, 24).expect("80x24 is a valid grid")
    }

    fn drain(session: &PtySession, timeout: Duration) -> String {
        let deadline = Instant::now() + timeout;
        let mut collected = Vec::new();
        while let Ok(chunk) = session
            .output()
            .recv_timeout(deadline.saturating_duration_since(Instant::now()))
        {
            collected.extend_from_slice(&chunk);
        }
        String::from_utf8_lossy(&collected).into_owned()
    }

    #[test]
    fn output_of_a_command_reaches_the_channel() {
        let mut command = CommandBuilder::new("/bin/echo");
        command.arg("mantel");
        let session = PtySession::spawn_command(command, grid()).expect("echo starts");

        assert!(drain(&session, Duration::from_secs(5)).contains("mantel"));
    }

    #[test]
    fn input_is_written_back_by_the_shell() {
        let session_command = CommandBuilder::new("/bin/cat");
        let mut session = PtySession::spawn_command(session_command, grid()).expect("cat starts");

        session.write(b"ping\n").expect("the pty takes input");

        assert!(drain(&session, Duration::from_secs(5)).contains("ping"));
    }

    #[test]
    fn the_channel_closes_once_the_command_exits() {
        let mut command = CommandBuilder::new("/bin/sh");
        command.args(["-c", "exit 0"]);
        let session = PtySession::spawn_command(command, grid()).expect("sh starts");

        drain(&session, Duration::from_secs(5));

        assert!(session.output().try_recv().is_err());
    }

    #[test]
    fn resize_is_remembered() {
        let mut session =
            PtySession::spawn_command(CommandBuilder::new("/bin/cat"), grid()).expect("cat starts");
        let bigger = GridSize::new(120, 40).expect("120x40 is a valid grid");

        session.resize(bigger).expect("the pty resizes");

        assert_eq!(session.size(), bigger);
    }

    #[test]
    fn a_shell_starts_in_the_directory_it_was_given() {
        let command = login_shell(Some("/usr/local"));

        assert_eq!(
            command
                .get_cwd()
                .map(|cwd| cwd.to_string_lossy().into_owned()),
            Some("/usr/local".to_owned())
        );
    }

    #[test]
    fn a_shell_without_one_starts_at_home() {
        let command = login_shell(None);

        assert_eq!(
            command
                .get_cwd()
                .map(|cwd| cwd.to_string_lossy().into_owned()),
            std::env::var("HOME").ok()
        );
    }

    #[test]
    fn sessions_get_their_own_ids() {
        let first = PtySession::spawn_command(CommandBuilder::new("/bin/cat"), grid()).unwrap();
        let second = PtySession::spawn_command(CommandBuilder::new("/bin/cat"), grid()).unwrap();

        assert_ne!(first.id(), second.id());
    }
}
