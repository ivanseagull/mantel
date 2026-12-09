# <img src="docs/icon.svg" width="34" alt=""> Mantel

A terminal that lives in the MacBook notch. While a command runs, the notch
widens into a pill that says what is running and how it ended. Hovering it, or
pressing the shortcut, pulls a full terminal down over whatever is on screen.

macOS 14 and newer, Apple silicon.

## Install

[Download the disk image](https://github.com/ivanseagull/mantel/releases/latest)
and drag Mantel to Applications. The build is not signed yet, so macOS holds
the first launch until the quarantine flag is off:

    xattr -dr com.apple.quarantine /Applications/Mantel.app

## What it does

- Runs your login shell, with your zsh config, oh-my-zsh and powerlevel10k
  included.
- Shows the running command, its exit code and how long it took, without
  opening anything.
- Opens on hover or on a shortcut, takes the keyboard and hands it straight
  back when it closes.
- Keeps several sessions in tabs, named after their directory or by hand, and
  brings them back after a restart.
- Divides a tab into panes, side by side or one above the other, each with a
  shell of its own that starts where the one it was split from stands. The
  line between two panes can be dragged.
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
| `⌘T` | new tab |
| `⌘W` | close the pane, and the tab with its last one |
| `⌘D` | divide the pane side by side |
| `⌘⇧D` | divide it top and bottom |
| `⌘⌥` arrows | move between panes |
| `⌘1` to `⌘9` | switch to a tab |
| `⌘V` | paste |
| `esc` | hand the keyboard back |

The shortcut, the font size, how much of the screen shows through the island
and whether Mantel opens at login are in its settings, behind the gear in the
island or a right click on it.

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

Early. It works and it is released, the build is not signed yet.

## License

MIT
