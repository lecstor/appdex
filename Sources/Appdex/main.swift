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

// `Appdex --login-item on|off|status` manages "Start at login" from a script.
// Must be run from the installed bundle (the agent plist lives inside it).
if let flag = CommandLine.arguments.firstIndex(of: "--login-item") {
    let command = CommandLine.arguments.dropFirst(flag + 1).first ?? "status"
    do {
        switch command {
        case "on": try LoginItem.setEnabled(true)
        case "off": try LoginItem.setEnabled(false)
        case "status": break
        default:
            print("usage: Appdex --login-item on|off|status")
            exit(2)
        }
        print("login item: \(LoginItem.state)")
        exit(0)
    } catch {
        print("login item: \(command) failed: \(error.localizedDescription) (now \(LoginItem.state))")
        exit(1)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
