# Appdex

An app launcher for macOS that finds every installed app, because it reads
your application folders itself instead of relying on a list kept by the
system. It was built to replace the built-in Apps launcher, which kept failing
to find apps that were installed.

> **Tested on one Mac only.** Appdex, and everything below about the Apps
> app, has been built, run and investigated on a single Mac running macOS 26
> (Tahoe). The Apps problem may not happen on other Macs, and Appdex hasn't
> been tried on other machines or macOS versions yet. Reports are welcome.

## Why: what we found about the Apps launcher

On that Mac, the Apps launcher in macOS 26 never showed some installed apps,
however you searched for them: Google Chrome, Zed, Ghostty and Unyt. All four
are ordinary apps in `/Applications` that open normally.

What we checked:

- **Spotlight has them.** All four are in the Spotlight index, with names,
  usage history and metadata, and `mdfind` finds them. So Apps isn't just
  showing Spotlight's results.
- **macOS has them registered.** All four are in the LaunchServices database.
  Re-registering two of them (`lsregister -f`) and re-indexing them
  (`mdimport`) didn't make them appear.
- **It isn't the app's category.** Chrome and Unyt declare no
  `LSApplicationCategoryType`, but Arq doesn't either, and Apps finds Arq.
- **It isn't the download quarantine marker.** Obsidian (marked) shows up but
  Zed (marked) doesn't. Firefox (unmarked) shows up but Chrome (unmarked)
  doesn't.
- **It isn't whether the app is running.** Zed was running and missing; Arq
  wasn't running and was found.

What we didn't find: the actual cause. Apps seems to keep its own app list,
separate from Spotlight and LaunchServices, and these apps aren't in it.
Nothing we could inspect or refresh from outside changed that.

Two other things turned up along the way:

- **Spotlight leaves out symlinked apps.** `/Applications/Safari.app` is a
  hidden symlink into Safari's system cryptex, and some driver installers add
  symlinked apps too. Neither is in the Spotlight index.
- **LaunchServices lookups can stall.** Asking for an app's display name
  (`FileManager.displayName`) hung for minutes, twice, during development. Any
  launcher built on those services inherits that.

## How Appdex avoids it

- **It reads the folders every time it opens.** Scanning about 180 apps takes
  around 50 ms (the first scan after Appdex starts takes about half a
  second). While it's open, it also watches the folders, so installs,
  updates and removals show up straight away.
- **It doesn't use Spotlight or LaunchServices to find apps or work out their
  names.** Names come from each app bundle: the localized name Finder shows
  (from `InfoPlist.strings` or `InfoPlist.loctable`, in your language), or the
  file name if you renamed the app. Symlinked apps like Safari are included.

Folders scanned (up to 5 levels deep; it never looks inside `.app` bundles):
`/Applications`, `/System/Applications`, `/System/Library/CoreServices/Applications`,
`~/Applications`.

## Install

There's no prebuilt download yet. You build it on your own Mac, which takes
about a minute:

```sh
xcode-select --install          # Apple's command-line developer tools, if you don't have them
git clone https://github.com/lecstor/appdex.git
cd appdex
scripts/bundle.sh --install     # builds Appdex and installs it in ~/Applications
open ~/Applications/Appdex.app
```

Requirements: macOS 14 or later, and a Swift 6 toolchain (current Command Line
Tools, or Xcode 16 or later). Because you build it yourself, macOS doesn't
block it as an unidentified download.

Then:

- **Press ⌥Space** to open and close it from anywhere. If another tool already
  uses ⌥Space (ChatGPT and Raycast both can), pick a different shortcut in
  Settings (**⌘,**).
- **Keep it in the Dock**: right-click its Dock icon › Options › Keep in Dock.
- **Start at login**: turn it on in Settings.

To update later, run `git pull` and then `scripts/bundle.sh --install` again.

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

## Development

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

## License

MIT. See [LICENSE](LICENSE).
