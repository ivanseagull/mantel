<img src="docs/icon.svg" width="120" alt="">

# Mantel

A terminal that lives in the MacBook notch. While a command runs, the notch
widens into a pill that says what is running and how it ended. Hovering it, or
pressing the shortcut, pulls a full terminal down over whatever is on screen.

macOS 14 and newer, Apple silicon.

## What it does

- Runs your login shell, with your zsh config, oh-my-zsh and powerlevel10k
  included.
- Shows the running command, its exit code and how long it took, without
  opening anything.
- Opens on hover or on a shortcut, takes the keyboard and hands it straight
  back when it closes.
- Keeps several sessions in tabs, named after their directory or by hand, and
  brings them back after a restart.
- Scrolls back through ten thousand lines of history.

## Build

Rust and the Xcode command line tools are the only requirements.

    ./scripts/build-app.sh release
    open build/Mantel.app

The script builds the core as a static library, regenerates the Swift
bindings and assembles the bundle.

## Keys

| | |
|---|---|
| `⌘⇧↩` | open or close the island, from anywhere |
| `⌘T` | new session |
| `⌘W` | close the session |
| `⌘1` to `⌘9` | switch to a session |
| `⌘V` | paste |
| `esc` | hand the keyboard back |

The shortcut, the font size and whether Mantel opens at login are in its
settings, behind the gear in the island or a right click on it.

## Shell integration

The pill knows what is running because the shell says so, through the OSC 133
marks that iTerm2, kitty and WezTerm also read. Mantel loads its own zsh
plugin by handing the shell a `ZDOTDIR` that sources your files first, so
nothing is printed and no config is edited.

An integration you already have works too. Mantel reads the marks of iTerm2
and of VS Code, including the command line itself, which the standard has no
mark for.

## How it is put together

- `crates/mantel-core` is the terminal: pty, grid, scrollback, and the parser
  for the shell marks. It knows nothing about the interface.
- `crates/mantel-ffi` is the bridge. UniFFI generates the Swift side from it.
- `app` is the AppKit shell: one borderless panel over the menu bar, and the
  drawing inside it.
- `shell/mantel.zsh` is the plugin.

## Status

Early. It works, it is not packaged, and there is no release yet.

## License

MIT
