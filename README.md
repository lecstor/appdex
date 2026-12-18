# Appdex

A fast app launcher for macOS, built to replace the system Apps launcher.

The system launcher finds apps through the Spotlight/LaunchServices index, so
apps that were just installed or updated often don't show up in search.
Appdex reads the application folders directly instead:

- It rescans every time it opens. A scan of about 170 apps takes well under a second.
- It watches the folders with FSEvents, so installs, updates and removals show up
  while it's open.
- It doesn't use the Spotlight index at all. App names are read from each
  bundle too: the localized name Finder shows (from `InfoPlist.strings` or
  `InfoPlist.loctable`, in your language), or the file name if you renamed
  the app. LaunchServices isn't asked, because its name lookups can stall.

Folders scanned (up to 5 levels deep; it never looks inside `.app` bundles):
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
| **⌘,** | Settings |

You can also click a tile, right-click it for Open / Show in Finder, or click the
Dock icon to open the launcher. Apps you open often rank higher among equally
good matches. When two apps have the same name, each tile shows where that app
lives, for example "Applications" and "Chrome Apps".

## Settings

Open Settings with **⌘,** or the gear button in the search bar.

- **Keyboard shortcut**: click the shortcut and press a new one. It needs ⌥ or ⌃
  (F-keys can be used on their own). ⌘ on its own isn't allowed, because a
  global shortcut would take keys like ⌘C or ⌘W away from every app. **Reset**
  goes back to ⌥Space. While you're recording, the current shortcut is paused,
  so you can press it to keep it. Esc cancels, and ⌘W / ⌘Q still close and quit.
- **Start Appdex at login**: registers a launch agent bundled in the app. At
  login it runs `open -g -b com.lecstor.appdex --args --background`, which starts
  Appdex without a window. If you've switched Appdex off in System Settings ›
  Login Items, the Settings window says so and links there. The agent finds
  Appdex by bundle ID, so keep a single copy: `scripts/bundle.sh --install`
  removes the `build/` copy for this reason.

From a script: `Appdex.app/Contents/MacOS/Appdex --login-item on|off|status`.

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
