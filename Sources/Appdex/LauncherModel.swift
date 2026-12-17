import AppKit
import AppdexCore
import Combine

/// State for the launcher: the app catalog, the current query and selection.
@MainActor
final class LauncherModel: ObservableObject {
    static let columns = 7

    @Published private(set) var allApps: [AppEntry] = []
    @Published private(set) var results: [AppEntry] = []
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
            await MainActor.run {
                self.scanInFlight = false
                IconCache.shared.prune(keeping: apps)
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
        query = ""
        refilter(resetSelection: true)
        focusToken += 1
    }

    private func refilter(resetSelection: Bool, keeping keep: AppEntry? = nil) {
        results = AppSearch.rank(allApps, query: query, usage: usage.counts)
        if resetSelection {
            selectedIndex = 0
        } else if let keep, let index = results.firstIndex(of: keep) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(results.count - 1, 0))
        }
    }

    // MARK: Navigation

    func move(_ direction: Direction) {
        guard !results.isEmpty else { return }
        let cols = Self.columns
        var next = selectedIndex
        switch direction {
        case .left: next -= 1
        case .right: next += 1
        case .up: next -= cols
        case .down: next += cols
        }
        selectedIndex = min(max(next, 0), results.count - 1)
    }

    enum Direction { case up, down, left, right }

    // MARK: Actions

    func launchSelected() {
        if let app = selectedApp { launch(app) }
    }

    func launch(_ app: AppEntry) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let usage = self.usage
        NSWorkspace.shared.openApplication(at: app.url, configuration: config) { _, error in
            DispatchQueue.main.async {
                guard let error else {
                    usage.recordLaunch(of: app)
                    return
                }
                // Appdex has hidden itself by now; bring it back so the alert shows.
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
