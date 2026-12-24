// SPDX-License-Identifier: Apache-2.0

import Foundation
import OSLog
import SightCore
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

extension LoopbackTests {
    /// What nobody can make a started updater do, whatever they write into the preferences or into the list. Each of
    /// these has a lock of its own, and the preferences that are cleaned before a start are only the first of two.
    @MainActor
    struct Locks {
        /// The updater runs, so nothing takes these away before the next question.
        @Test func `what is written while the updater runs changes nothing of the next request`() async throws {
            let other = try await LoopbackServer { _ in .never }
            defer { other.stop() }
            try await withMadeUpApp(.same) { app, server in
                app.updater.start()
                try await app.check()
                let written: [String: Any] = [
                    "SUFeedURL": other.address("other.xml").absoluteString,
                    "SUSendProfileInfo": true, "SUEnableSystemProfiling": true,
                    "SULastProfileSubmissionDate": Date(timeIntervalSince1970: 0),
                ]
                for (key, value) in written {
                    app.defaults.set(value, forKey: key)
                }
                app.updater.check()
                while server.requests.count + other.requests.count < 2 {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(other.requests.isEmpty)
                #expect(server.requests.count == 2)
                #expect(server.requests.last == server.requests.first)
            }
        }

        /// What changed is in the list itself. A page of its own would be one more request, and perhaps to somebody
        /// else.
        @Test func `no page that the list names is fetched`() async throws {
            let other = try await LoopbackServer { _ in .init(body: Data("<p>What changed</p>".utf8)) }
            defer { other.stop() }
            let pages = ["sparkle:releaseNotesLink", "sparkle:fullReleaseNotesLink", "link"].map {
                "<\($0)>\(other.address("page.html").absoluteString)</\($0)>"
            }
            try await withMadeUpApp(.init { .init(body: $0.newer(with: pages.joined())) }) { app, server in
                app.updater.start()
                try await app.find()
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.count == 1)
                #expect(other.requests.isEmpty)
            }
        }

        // MARK: - The switch

        /// `defaults write` and an argument at the start of the app leave a text where Sight writes a yes or a no.
        @Test(arguments: [("YES", true), ("NO", false), ("0", false), ("false", false)])
        func `the switch says what the updater does, however the choice was written`(
            text: String, isOn: Bool
        ) async throws {
            let written = [UpdatePreferences.isAutomatic: text]
            try await withMadeUpApp(.same, preferences: written) { app, server in
                #expect(app.updater.isAutomatic == isOn)
                app.updater.start()
                if isOn {
                    try await app.end()
                } else {
                    try await Task.sleep(for: LoopbackTests.quiet)
                }
                #expect(server.requests.count == (isOn ? 1 : 0))
                #expect(app.updater.isAutomatic == isOn)
            }
        }

        // MARK: - An updater that can't start

        /// The last thing this process wrote about updates since then, as the unified log shows it. What is private
        /// there would read `<private>`.
        private static func logged(since start: Date) throws -> String? {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let category = LogCategory.updates.rawValue
            let ours = NSPredicate(format: "subsystem == %@ AND category == %@", SightLog.subsystem, category)
            return try store.getEntries(at: store.position(date: start), matching: ours).map(\.composedMessage).last
        }

        /// The library refuses to start with a key that is none. `Scripts/check-update-key.swift` stops a release that
        /// has none, and should it happen all the same nobody waits for an answer.
        @Test func `an updater that can't start says that it couldn't check, also when it is asked`() async throws {
            let server = try await LoopbackServer { _ in .never }
            defer { server.stop() }
            let app = try MadeUpApp(asking: server.address("updates.xml"), key: "not a key", isAutomatic: true)
            defer { app.remove() }
            let start = Date.now
            app.updater.start()
            #expect(app.takeReports() == [.began, .failed(.noAnswer), .ended])
            #expect(try Self.logged(since: start)
                == "The updater could not start. No check for updates is made until the next start.")
            app.updater.check()
            #expect(app.takeReports() == [.failed(.noAnswer), .ended])
            // It is not tried again before Sight is opened the next time.
            app.updater.start()
            #expect(app.takeReports().isEmpty)
            try await Task.sleep(for: LoopbackTests.quiet)
            #expect(app.takeReports().isEmpty)
            #expect(server.requests.isEmpty)
        }

        // MARK: - The place

        @Test func `an app in a folder that can't be written to is not replaced`() async throws {
            try await withMadeUpApp(.same) { app, _ in
                #expect(app.updater.mayReplaceApp())
                try app.withLockedFolder {
                    #expect(!app.updater.mayReplaceApp())
                }
            }
        }
    }
}
