// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

extension LoopbackTests {
    /// The model, the runner and the library together, as the app will join them, from the first start of the app to
    /// its uninstall. What is looked at is the one thing that counts outside the app: the requests.
    @MainActor
    struct Start {
        /// Joins an app with the model. The app was opened by a person, is in Applications and has an address, unless
        /// a test says otherwise.
        static func updates(
            of app: MadeUpApp, _ launch: UpdateSetup.Launch = .live, isTold: Bool
        ) throws -> AppUpdates {
            let running = try #require(UpdateRelease(version: "1.0.0", build: "3"))
            return AppUpdates(
                setup: UpdateSetup(
                    launch: launch, running: running, hasAddressAndKey: true, isInApplications: true,
                    macOS: UpdateMacOS(ProcessInfo.processInfo.operatingSystemVersion)
                ),
                isTold: isTold, answers: UpdateAnswerStore(storage: app.defaults),
                acts: .init(showWindow: {}, closeWindow: {}, openDownloadPage: {}, sayAnswer: {}),
                now: { Date() },
                makeService: { app.updater }
            )
        }

        private static func settle(_ updates: AppUpdates) async throws {
            while updates.model.session != .none || updates.model.answer == nil {
                try await Task.sleep(for: .milliseconds(10))
            }
        }

        /// The library would ask at once: its switch is on and it never asked before.
        @Test func `no request is made before the person leaves the last screen of the first run`() async throws {
            try await withMadeUpApp(.newer, isAutomatic: true) { app, server in
                let updates = try Self.updates(of: app, isTold: false)
                updates.handle(.launched)
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
                updates.handle(.told)
                try await Self.settle(updates)
                #expect(server.requests.count == 1)
                #expect(updates.model.newer?.version.text == "1.0.1")
                #expect(updates.model.window == nil)
            }
        }

        /// As the first run tells it: the switch as it is turned, then "Done", and at the next start that alone.
        @Test func `left with the switch off, nothing is asked, in this run or the next`() async throws {
            try await withMadeUpApp(.newer, isAutomatic: true) { app, server in
                let first = try Self.updates(of: app, isTold: false)
                first.handle(.chosen(isAutomatic: false))
                first.handle(.told)
                let next = try Self.updates(of: app, isTold: false)
                #expect(!next.model.isAutomatic)
                next.handle(.told)
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
            }
        }

        /// The person was in Settings and saw the sentence beside the button.
        @Test func `the person's own press asks before the first run is left`() async throws {
            try await withMadeUpApp(.same, isAutomatic: true) { app, server in
                let updates = try Self.updates(of: app, isTold: false)
                updates.handle(.launched)
                updates.handle(.pressedCheckNow)
                try await Self.settle(updates)
                #expect(!server.requests.isEmpty)
                #expect(updates.model.answer?.newest.build == 3)
            }
        }

        @Test(arguments: [UpdateSetup.Launch.demo, .tests])
        func `demo mode and tests ask nothing, whatever is pressed`(launch: UpdateSetup.Launch) async throws {
            try await withMadeUpApp(.newer, isAutomatic: true) { app, server in
                let updates = try Self.updates(of: app, launch, isTold: true)
                for event in [UpdateModel.Event.launched, .told, .pressedCheckNow, .pressedUpdate] {
                    updates.handle(event)
                }
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
            }
        }

        /// The key that was built in is none, so the library refuses to start. The first start says so in the row, and
        /// nobody who asks is left with "Checking…".
        @Test func `an updater that can't start is a check that failed`() async throws {
            let server = try await LoopbackServer { _ in .never }
            defer { server.stop() }
            let app = try MadeUpApp(asking: server.address("updates.xml"), key: "not a key", isAutomatic: true)
            defer { app.remove() }
            let updates = try Self.updates(of: app, isTold: true)
            updates.handle(.launched)
            #expect(updates.model.session == .none)
            #expect(updates.model.fault == .noAnswer)
            updates.handle(.pressedCheckNow)
            #expect(updates.model.session == .none)
            #expect(updates.model.fault == .noAnswer)
            #expect(updates.model.answer == nil)
            #expect(await updates.stopUpdates(within: .seconds(240)))
        }

        /// An uninstall that comes while a new version is fetched. Nothing of it is left, and the person's setting is.
        @Test func `an uninstall ends a download, and updates go on if Sight stays`() async throws {
            try await withMadeUpApp(.halfOfNewer, isAutomatic: true) { app, server in
                let updates = try Self.updates(of: app, isTold: true)
                updates.handle(.pressedUpdate)
                while updates.uninstallStage != .canBeCancelled {
                    // The offer was there long enough to be read. The app is in this account's temporary folder, so it
                    // may be replaced.
                    updates.handle(.showedOffer(date: .distantPast))
                    updates.press(.updateAndReopen)
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(await updates.stopUpdates(within: .seconds(240)))
                #expect(!app.hasDownloads)
                #expect(!app.hasSkipped)
                #expect(app.updater.isAutomatic)
                let count = server.requests.count
                updates.resumeUpdates()
                updates.handle(.pressedCheckNow)
                while server.requests.count == count {
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
        }
    }
}
