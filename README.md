# ShellSwift

A native macOS terminal written in SwiftUI, with a Liquid Glass window, a
sidebar of terminals that keep running in the background, and a Touch ID lock
for terminals that have used `sudo`.

Terminal emulation is handled by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm);
ShellSwift is the app around it.

## Features

- **Liquid Glass window.** The window background is an `NSGlassEffectView`,
  placed *behind* the terminal so text stays sharp. The title bar is glass too.
- **Several terminals per window.** A sidebar lists every terminal; each one
  keeps running while another is selected. Drag rows to reorder them, hover a
  row to close it, or use ⌘T / ⌥⌘W.
- **Move terminals between windows.** Drag a row from one window's sidebar into
  another window. The running shell moves with it, keeping its scrollback and
  any command in progress, and the target window shows a "Move here" cue while
  you hover. It works on a window with no terminals too.
- **Shell-aware title bar.** The title shows the current directory, a status
  dot for the last command (green for success, red for failure, a ring while
  something is running) and the running command underneath. The sidebar shows
  the running or last command for each terminal.
- **Touch ID lock for `sudo`.** Once a terminal has run `sudo`, `doas` or `su`,
  leaving it (switching terminals or leaving the window) locks it. Coming back
  asks for Touch ID right inside the window, with no system pop-up. Without
  Touch ID, your login password unlocks it instead. While locked, the terminal
  is not shown, can't receive keystrokes, and its commands are hidden.
- **Themes.** *Glass Clear*, *Glass Regular*, and *Expressive*: a handmade look
  with warm paper, cream serif headings in Fraunces, and olive accents. The
  sidebar always uses Expressive.
- **Settings (⌘,).** Theme, text color, and the folder new terminals open in
  (your home folder by default).
- **Good keyboard behavior.** Option composes characters from your keyboard
  layout (e.g. Option+5 → `~` on an Italian layout) and still works as Meta for
  word movement. Rendering uses Metal.

The app icon is a hand-drawn olive prompt on dark paper, in
`term-swift/Assets.xcassets/AppIcon.appiconset`.

## Requirements

- macOS 27.3 or later
- Xcode 27 or later (the project uses the SDK 27 SwiftUI reorder APIs and
  `LocalAuthenticationView`)
- zsh, for the title bar and `sudo` detection (it's the macOS default shell).
  Other shells work, but without those features.

### Recommended fonts

ShellSwift looks for these fonts and falls back to the system monospaced font
if they aren't installed:

- [JetBrainsMono Nerd Font](https://www.nerdfonts.com/font-downloads) for the
  terminal
- [Fraunces](https://fonts.google.com/specimen/Fraunces) for the Expressive
  headings

## Getting started

### Clone

```sh
git clone <repository-url> term-swift
cd term-swift
```

### Build and run in Xcode

1. Open `term-swift.xcodeproj`.
2. Xcode fetches the Swift packages (SwiftTerm and its dependencies)
   automatically. If it doesn't, choose **File › Packages › Resolve Package
   Versions**.
3. Select the **term-swift** target (it builds `ShellSwift.app`), open
   **Signing & Capabilities**, and choose your own team. The project is set to
   automatic signing. You may also want to change the bundle identifier
   (`app.shellswift.ShellSwift`) to one you own.
4. Press **⌘R**.

The first time you build, Xcode may ask you to trust SwiftTerm's build-tool
plugin. Choose **Trust & Enable**.

### Build from the command line

```sh
xcodebuild -project term-swift.xcodeproj -scheme term-swift \
  -configuration Release -derivedDataPath build \
  -skipPackagePluginValidation build
open build/Build/Products/Release/ShellSwift.app
```

`-skipPackagePluginValidation` lets SwiftTerm's build-tool plugin run without
the interactive trust prompt Xcode shows.

If command-line signing fails, add `DEVELOPMENT_TEAM=<your team ID>` (or
`CODE_SIGNING_ALLOWED=NO` for an unsigned local build).

## How it works

### Shell integration

To know the current directory, the running command and its exit status,
ShellSwift asks zsh to report them using standard terminal escape sequences:

- `OSC 7` for the working directory
- `OSC 133;C;cmdline_url=…` when a command starts (the kitty convention)
- `OSC 133;D;<status>` when it finishes

ShellSwift doesn't touch your dotfiles. On launch it writes a small set of zsh
startup files to `~/Library/Application Support/ShellSwift/zsh` and points
`ZDOTDIR` there. Those files load your own `.zshenv`, `.zprofile` and `.zshrc`
as usual, restore `ZDOTDIR` and `HISTFILE`, and then add the hooks.

### `sudo` detection

Each command line zsh reports is split into words on whitespace and shell
operators (`;`, `|`, `&`, parentheses, quotes…). A terminal is marked as
privileged if any word is `sudo`, `doas` or `su`, or a path to one of them. The
check deliberately leans toward locking: `git commit -m 'sudo fix'` counts too.

### Sandbox

The App Sandbox is turned off because a terminal needs to run arbitrary
programs and reach the whole file system. Hardened Runtime is on.

## Project layout

| File | What it does |
| --- | --- |
| `term-swift/MyApp.swift` | App entry point, window and Settings scenes, File menu commands |
| `term-swift/ContentView.swift` | Split view, sidebar, title bar, lock screen, glass window setup |
| `term-swift/TerminalStore.swift` | The terminals in a window: create, close, select, reorder, move between windows |
| `term-swift/TerminalSession.swift` | One shell: process, OSC parsing, `sudo` detection, lock state |
| `term-swift/ShellTerminalView.swift` | Hosts SwiftTerm's Metal-backed view in SwiftUI; click-to-focus fix |
| `term-swift/ZshIntegration.swift` | Writes the zsh `ZDOTDIR` shim with the OSC 7 / 133 hooks |
| `term-swift/AppSettings.swift` | Persisted settings and the theme list |
| `term-swift/SettingsView.swift` | The Settings window |
| `term-swift/Theme.swift` | Expressive palette, fonts, squiggle underline, button style |

## Known limitations

- Scrolling moves a whole line at a time. SwiftTerm on macOS doesn't do
  pixel-smooth scrolling.
- Shell integration is zsh-only for now.
- Dragging a terminal onto empty space doesn't open it in a new window. SwiftUI
  reports that drop as a plain cancel, which can't be told apart from pressing
  Escape. Open a new window with ⌘N and drag the terminal into it.
- I don't plan on supporting Windows, Linux or optimizing for any other MacOS device, it's a personal project.

## Acknowledgements

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza,
  for terminal emulation
