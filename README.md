# Appdex

A fast app launcher for macOS, built to replace the system Apps launcher.

The system launcher finds apps through the Spotlight/LaunchServices index, so
apps that were just installed or updated often don't show up in search.
Appdex reads the application folders directly instead:

- It rescans every time it opens. A scan of about 170 apps takes well under a second.
- It watches the folders with FSEvents, so installs, updates and removals show up
  while it's open.
- It doesn't use the Spotlight index at all.

Folders scanned (up to 3 levels deep; it never looks inside `.app` bundles):
`/Applications`, `/System/Applications`, `/System/Library/CoreServices/Applications`,
`~/Applications`.

## Using it

| Key | Action |
| --- | --- |
| **⌥Space** (global) | Show / hide |
| *type* | Filter: name prefix, word prefix (`code`), initials (`vsc`), substring, fuzzy |
| **↑ ↓**, **Tab** / **⇧Tab** | Move selection |
| **← →** | Move selection while the search is empty; once you've typed, they move the text cursor |
| **Return** | Open |
| **⌘Return** | Show in Finder |
| **Esc** | Clear the search; press again to hide |
| **⌘R** | Force a rescan |

You can also click a tile, right-click it for Open / Show in Finder, or click the
Dock icon to open the launcher. Apps you open often rank higher among equally
good matches.

Change the hotkey with `defaults` (Carbon key code and modifier mask), then
relaunch:

```sh
defaults write com.lecstor.appdex hotKeyCode -int 49          # Space
defaults write com.lecstor.appdex hotKeyModifiers -int 2304   # ⌘⌥ (cmd=256, shift=512, opt=2048, ctrl=4096)
```

## Build

You only need the Command Line Tools, not Xcode.

```sh
scripts/test.sh               # unit tests
scripts/bundle.sh             # -> build/Appdex.app (ad-hoc signed)
scripts/bundle.sh --install   # also copies to ~/Applications
```

`Appdex --search <query>` prints the ranked results in the terminal, which helps
when debugging matching. Debug builds (`swift build --build-system native`) can
also render the panel to a PNG without screen-recording permission:
`APPDEX_SNAPSHOT=/tmp/a.png APPDEX_QUERY=saf .build/debug/Appdex`.

### Toolchain notes (Command Line Tools on macOS 26)

- SwiftPM's default build system fails with "Unknown error parsing property
  list", so the scripts pass `--build-system native`.
- `import Testing` needs the CLT's `Library/Developer/Frameworks` added to the
  search path. `scripts/test.sh` does this.
- SwiftUI's `@State` is a macro in the macOS 26 SDK, and the CLT don't ship the
  plugin for it. Keep view state on `LauncherModel` (an `ObservableObject`)
  instead.

## Layout

- `Sources/AppdexCore`: the scanner, fuzzy matcher, ranking and usage counts.
  Pure logic, unit tested.
- `Sources/Appdex`: the AppKit/SwiftUI shell (panel, view, global hotkey,
  FSEvents watcher).
