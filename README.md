# Mantel

A terminal that lives in the MacBook notch. The pill shows what the running
session is doing, hovering it pulls a console down over whatever is on screen.

Rust core, AppKit shell. macOS 14 and newer, Apple silicon.

## Status

Early, nothing to install yet. The core comes first: PTY, terminal grid,
command lifecycle. The app follows it.

A rough preview of the core runs in a terminal:

    cargo run -p mantel-core --example island

## License

MIT
