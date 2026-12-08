//! One shell, its screen and its command lifecycle, behind a single handle.

use std::sync::mpsc::RecvTimeoutError;
use std::time::Duration;

use portable_pty::CommandBuilder;

use crate::{
    CommandEvent, GridSize, Lifecycle, PtySession, Screen, SessionError, SessionId, TerminalGrid,
};

pub struct Terminal {
    session: PtySession,
    grid: TerminalGrid,
    lifecycle: Lifecycle,
    alive: bool,
    revision: u64,
}

impl Terminal {
    pub fn open(size: GridSize) -> Result<Self, SessionError> {
        Ok(Self::around(PtySession::spawn(size)?, size))
    }

    pub fn open_command(command: CommandBuilder, size: GridSize) -> Result<Self, SessionError> {
        Ok(Self::around(
            PtySession::spawn_command(command, size)?,
            size,
        ))
    }

    fn around(session: PtySession, size: GridSize) -> Self {
        Self {
            session,
            grid: TerminalGrid::new(size),
            lifecycle: Lifecycle::new(),
            alive: true,
            revision: 0,
        }
    }

    /// Waits up to `timeout` for output, then drains whatever else is ready.
    pub fn poll(&mut self, timeout: Duration) -> Vec<CommandEvent> {
        let mut events = Vec::new();

        match self.session.output().recv_timeout(timeout) {
            Ok(chunk) => self.absorb(&chunk, &mut events),
            Err(RecvTimeoutError::Timeout) => return events,
            Err(RecvTimeoutError::Disconnected) => {
                self.alive = false;
                return events;
            }
        }

        while let Ok(chunk) = self.session.output().try_recv() {
            self.absorb(&chunk, &mut events);
        }

        events
    }

    /// Grows whenever the screen changes, so a renderer can skip a frame that
    /// would come out identical.
    pub fn revision(&self) -> u64 {
        self.revision
    }

    /// False once the shell has exited and the screen stopped changing.
    pub fn is_alive(&self) -> bool {
        self.alive
    }

    pub fn id(&self) -> SessionId {
        self.session.id()
    }

    pub fn screen(&self) -> Screen {
        self.grid.screen()
    }

    pub fn tail(&self, count: usize) -> Vec<String> {
        self.grid.tail(count)
    }

    pub fn status(&self) -> &Lifecycle {
        &self.lifecycle
    }

    pub fn write(&mut self, bytes: &[u8]) -> Result<(), SessionError> {
        self.session.write(bytes)
    }

    pub fn resize(&mut self, size: GridSize) -> Result<(), SessionError> {
        self.session.resize(size)?;
        self.grid.resize(size);
        Ok(())
    }

    fn absorb(&mut self, chunk: &[u8], events: &mut Vec<CommandEvent>) {
        self.revision += 1;
        self.grid.feed(chunk);
        events.extend(self.lifecycle.feed(chunk));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PATIENCE: Duration = Duration::from_secs(5);

    fn size() -> GridSize {
        GridSize::new(40, 6).expect("a valid grid")
    }

    fn settle(terminal: &mut Terminal) -> Vec<CommandEvent> {
        let mut events = Vec::new();
        while terminal.is_alive() {
            events.extend(terminal.poll(PATIENCE));
        }
        events
    }

    #[test]
    fn output_reaches_the_screen() {
        let mut command = CommandBuilder::new("/bin/echo");
        command.arg("mantel");
        let mut terminal = Terminal::open_command(command, size()).expect("echo starts");

        settle(&mut terminal);

        assert_eq!(terminal.tail(1), ["mantel"]);
    }

    #[test]
    fn marks_in_the_output_reach_the_lifecycle() {
        let mut command = CommandBuilder::new("/bin/sh");
        command.args(["-c", "printf '\\033]133;C\\007done\\033]133;D;3\\007'"]);
        let mut terminal = Terminal::open_command(command, size()).expect("sh starts");

        let events = settle(&mut terminal);

        assert!(
            events
                .iter()
                .any(|event| matches!(event, CommandEvent::Finished { exit: Some(3), .. }))
        );
        assert_eq!(terminal.tail(1), ["done"]);
    }

    #[test]
    fn the_revision_moves_only_with_the_output() {
        let mut command = CommandBuilder::new("/bin/echo");
        command.arg("mantel");
        let mut terminal = Terminal::open_command(command, size()).expect("echo starts");

        settle(&mut terminal);
        let after_output = terminal.revision();
        terminal.poll(Duration::from_millis(1));

        assert!(after_output > 0);
        assert_eq!(terminal.revision(), after_output);
    }

    #[test]
    fn a_terminal_stops_when_its_shell_exits() {
        let mut command = CommandBuilder::new("/bin/sh");
        command.args(["-c", "exit 0"]);
        let mut terminal = Terminal::open_command(command, size()).expect("sh starts");

        settle(&mut terminal);

        assert!(!terminal.is_alive());
    }

    #[test]
    fn resizing_reaches_both_the_pty_and_the_grid() {
        let mut terminal =
            Terminal::open_command(CommandBuilder::new("/bin/cat"), size()).expect("cat starts");
        let wider = GridSize::new(100, 30).expect("a valid grid");

        terminal.resize(wider).expect("the terminal resizes");

        assert_eq!(terminal.screen().rows.len(), 30);
    }
}
