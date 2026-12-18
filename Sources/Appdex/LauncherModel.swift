import AppKit
import AppdexCore
import Combine

/// State for the launcher: the app catalog, the current query and selection.
@MainActor
final class LauncherModel: ObservableObject {
    static let columns = 7

    @Published private(set) var allApps: [AppEntry] = []
    @Published private(set) var results: [AppEntry] = []
    /// Location labels for apps that share a name, keyed by `AppEntry.id`.
    @Published private(set) var subtitles: [String: String] = [:]
    @Published var query: String = "" {
        didSet { if query != oldValue { refilter(resetSelection: true) } }
    }
    @Published var selectedIndex: Int = 0
    /// Pointer hover, shown as a light highlight. Deliberately separate from
    /// `selectedIndex` so a stationary pointer never changes what Enter opens.
    @Published var hoveredID: String?
    /// Bumped whenever the panel is shown so the view can refocus the field.
    @Published var focusToken = 0

    private let scanner = AppScanner()
    private let usage = UsageStore()
    private var scanInFlight = false
    private var rescanQueued = false

    var onLaunch: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    /// Launch-failure alerts currently up (they can nest: a second failure's
    /// completion runs inside the first alert's modal loop). While any is up,
    /// reactivating Appdex to show it must not pop the launcher panel open.
    private var alertsShowing = 0
    var isPresentingAlert: Bool { alertsShowing > 0 }

    var selectedApp: AppEntry? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : nil
    }

    /// Rescans the disk off the main thread. Cheap (a few hundred bundles),
    /// so it runs every time the launcher opens as well as on file events.
    func rescan() {
        if scanInFlight { rescanQueued = true; return }
        scanInFlight = true
        let scanner = self.scanner
        Task.detached(priority: .userInitiated) {
            let apps = scanner.scan()
            // Touches the disk (Finder folder names), so stay off the main thread.
            let subtitles = AppDisambiguator.subtitles(for: apps)
            await MainActor.run {
                self.scanInFlight = false
                IconCache.shared.prune(keeping: apps)
                if subtitles != self.subtitles { self.subtitles = subtitles }
                if apps != self.allApps {
                    let keep = self.selectedApp
                    self.allApps = apps
                    self.refilter(resetSelection: false, keeping: keep)
                }
                if self.rescanQueued {
                    self.rescanQueued = false
                    self.rescan()
                }
            }
        }
    }

    func resetForShow() {
        hoveredID = nil
        if query.isEmpty {
            refilter(resetSelection: true)
        } else {
            query = ""  // `didSet` refilters
        }
        // Also tells the view to refocus the field and scroll back to the top.
        focusToken += 1
    }

    private func refilter(resetSelection: Bool, keeping keep: AppEntry? = nil) {
        results = AppSearch.rank(allApps, query: query, usage: usage.counts)
        // Tiles reflow under a stationary pointer without new hover events, so
        // the old hover target may no longer be under it.
        hoveredID = nil
        if resetSelection {
            selectedIndex = 0
        } else if let keep, let index = results.firstIndex(where: { $0.id == keep.id }) {
            // Match by identity: an updated app compares unequal (new `modified`).
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(results.count - 1, 0))
        }
    }

    // MARK: Navigation

    func move(_ direction: GridNavigation.Direction) {
        guard !results.isEmpty else { return }
        selectedIndex = GridNavigation.move(
            from: selectedIndex, direction, count: results.count, columns: Self.columns)
    }

    // MARK: Actions

    func launchSelected() {
        if let app = selectedApp { launch(app) }
    }

    func launch(_ app: AppEntry) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: config) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let error else {
                    self.usage.recordLaunch(of: app)
                    return
                }
                // Appdex has hidden itself by now; bring it back so the alert shows.
                self.alertsShowing += 1
                defer { self.alertsShowing -= 1 }
                NSApp.unhide(nil)
                NSApp.activate(ignoringOtherApps: true)
                NSAlert(error: error).runModal()
            }
        }
        onLaunch?()
    }

    func revealSelected() {
        if let app = selectedApp { reveal(app) }
    }

    func reveal(_ app: AppEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
        onLaunch?()
    }
}
