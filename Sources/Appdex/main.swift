import AppKit
import AppdexCore

// Debug aid: `Appdex --search <query>` prints what the launcher would show.
if let flag = CommandLine.arguments.firstIndex(of: "--search") {
    let query = CommandLine.arguments.dropFirst(flag + 1).joined(separator: " ")
    let apps = AppScanner().scan()
    let ranked = AppSearch.rank(apps, query: query, usage: UsageStore().counts)
    print("\(ranked.count) of \(apps.count) apps")
    for app in ranked.prefix(query.isEmpty ? ranked.count : 10) {
        print("  \(app.name)\t\(app.url.path)")
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
