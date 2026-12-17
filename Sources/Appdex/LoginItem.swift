import Foundation
import ServiceManagement

/// "Start at login" via a launch agent bundled in the app
/// (`Contents/Library/LaunchAgents/com.lecstor.appdex.login.plist`).
///
/// The agent doesn't run Appdex itself. It runs
/// `open -g -b com.lecstor.appdex --args --background`, which starts Appdex
/// through LaunchServices with no window, then exits. Two reasons:
/// - `--background` tells Appdex to start without showing the launcher.
/// - `SMAppService.unregister()` terminates an agent's running process. If the
///   agent were Appdex itself, turning the setting off would quit the app.
enum LoginItem {
    static let plistName = "com.lecstor.appdex.login.plist"

    private static var service: SMAppService { .agent(plistName: plistName) }

    enum State: Equatable {
        case enabled
        case disabled
        /// Registered, but switched off in System Settings › Login Items.
        case requiresApproval
        /// The agent plist isn't in the bundle (e.g. running from `swift run`).
        case unavailable
    }

    static var state: State {
        switch service.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return isBundled ? .disabled : .unavailable
        case .notRegistered: return .disabled
        @unknown default: return .disabled
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static var isBundled: Bool {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchAgents/\(plistName)")
        return FileManager.default.fileExists(atPath: url.path)
    }
}
