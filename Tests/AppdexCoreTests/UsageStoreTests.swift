import Foundation
import Testing
@testable import AppdexCore

@Suite struct UsageStoreTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "appdex-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    private let safari = AppEntry(url: URL(fileURLWithPath: "/Applications/Safari.app"), name: "Safari", bundleID: nil)

    @Test func countsLaunches() throws {
        try withDefaults { defaults in
            let store = UsageStore(defaults: defaults)
            store.recordLaunch(of: safari)
            store.recordLaunch(of: safari)
            #expect(store.counts == [safari.id: 2])
        }
    }

    @Test func oneMalformedValueDoesNotEraseHistory() throws {
        try withDefaults { defaults in
            defaults.set(["/Applications/Notes.app": 7, "/Applications/Bad.app": "oops",
                          "/Applications/Float.app": 3.0], forKey: "launchCounts")
            let store = UsageStore(defaults: defaults)
            #expect(store.counts == ["/Applications/Notes.app": 7, "/Applications/Float.app": 3])

            store.recordLaunch(of: safari)
            // Notes' history survives the next write.
            #expect(store.counts["/Applications/Notes.app"] == 7)
            #expect(store.counts[safari.id] == 1)
        }
    }

    @Test func saturatesInsteadOfOverflowing() throws {
        try withDefaults { defaults in
            defaults.set([safari.id: Int.max], forKey: "launchCounts")
            let store = UsageStore(defaults: defaults)
            store.recordLaunch(of: safari)  // used to trap on `+= 1`
            #expect(store.counts[safari.id] == .max)
        }
    }
}
