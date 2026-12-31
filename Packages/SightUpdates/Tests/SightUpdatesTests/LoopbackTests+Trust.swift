// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

extension LoopbackTests {
    /// Which lists of versions are believed: one that the update key signed, and that is not older than one before it.
    @MainActor
    struct Trust {
        // MARK: - A list that is not signed

        private static let refused: [UpdateModel.Report] = [.failed(.listNotSigned), .ended]
        private static let unsigned: @Sendable (MadeUpLists) -> Data = { _ in
            MadeUpLists.list(version: "1.0.1", build: "4")
        }

        /// Asks once, and waits for a release or for the end. A release that is found has no end before it is answered,
        /// and no other question is taken, so a test that found one by mistake may not go on.
        private static func ask(_ app: MadeUpApp) async throws -> [UpdateModel.Report] {
            app.updater.check()
            return try await app.reports { $0.isFind || $0 == .ended }
        }

        /// The settings that hold the library to a signed list, turned off in the preferences.
        private static let hostile: [String: Any] = [
            "SURequireSignedFeed": false, "SUVerifyUpdateBeforeExtraction": false,
            "SUSignedFeedFailureExpirationInterval": 1,
        ]

        /// Only this made-up app asks the library to skip checking the list. Sight must still refuse it.
        @Test func `a skipped signature check is no word that the list was signed`() async throws {
            try await withMadeUpApp(.inTurn([Self.unsigned]), skipValidation: true) { app, server in
                app.updater.start()
                let said = try await Self.ask(app)
                #expect(said == Self.refused)
                #expect(server.requests.count == 1)
            }
        }

        /// The library reads a list that is not signed once 20 days have passed since the day it noted in the
        /// preferences. Any program of the person's can write a day there.
        @Test(arguments: [Date.now.addingTimeInterval(-21 * 86400), .distantPast], [true, false])
        func `nothing in the preferences opens the way to a list that is not signed`(
            day: Date, isAutomatic: Bool
        ) async throws {
            try await withMadeUpApp(
                .inTurn([Self.unsigned]), isAutomatic: isAutomatic, preferences: Self.hostile
            ) { app, server in
                app.noteWrongSignature(day)
                app.updater.start()
                if isAutomatic {
                    let said = try await app.reports { $0.isFind || $0 == .ended }
                    try #require(said == [.began] + Self.refused)
                }
                let said = try await Self.ask(app)
                #expect(said == Self.refused)
                #expect(server.requests.count == (isAutomatic ? 2 : 1))
            }
        }

        /// The way back for an app whose maintainer has lost the update key (docs/engineering/updates.md §3.2). Both
        /// the library and Sight have to have counted 20 days. The words of such a list are not shown, and what it
        /// names must still be signed, or carry the app's own Developer ID.
        @Test func `after 20 days of one run a list that is not signed is read, without its words`() async throws {
            try await withMadeUpApp(.inTurn([Self.unsigned])) { app, _ in
                app.updater.start()
                // The library refuses this one by itself, and hands on those after it.
                var said = try await Self.ask(app)
                try #require(said == Self.refused)
                app.noteWrongSignature(Date.now.addingTimeInterval(-21 * 86400))
                app.run(forDays: 19)
                said = try await Self.ask(app)
                try #require(said == Self.refused)
                app.run(forDays: 1)
                said = try await Self.ask(app)
                #expect(said.first == .read(newest: UpdateRelease(version: "1.0.1", build: "4"), isSigned: false))
                #expect(said.last?.offer?.release.build == 4)
                #expect(said.last?.offer?.notes.lines.isEmpty == true)
            }
        }

        /// One signed list shows that the key is not lost.
        @Test func `a signed list begins the 20 days anew`() async throws {
            try await withMadeUpApp(.inTurn([Self.unsigned, \.same, Self.unsigned])) { app, _ in
                app.noteWrongSignature(.distantPast)
                app.updater.start()
                for (days, isSigned) in [(0, false), (10, true), (10, false), (19, false)] {
                    app.run(forDays: days)
                    let said = try await Self.ask(app)
                    try #require((said == Self.refused) != isSigned)
                    #expect(said.contains(where: \.isNothingNewer) == isSigned)
                }
            }
        }

        // MARK: - An old list

        /// Every list is signed with the right key. The first names two newer releases, and the two after it were given
        /// out before it.
        @Test func `an old list is not believed, and what an earlier one named stays known`() async throws {
            let lists = MadeUpAnswers.inTurn([{ $0.two(newestWith: "") }, \.newer, \.same, { $0.two(newestWith: "") }])
            try await withMadeUpApp(lists) { app, server in
                var updates = try Start.updates(of: app, isTold: true)
                try await updates.check()
                let known = try #require(updates.model.answer)
                #expect(updates.model.newer?.build == 5)
                for isNextRun in [false, true] {
                    if isNextRun {
                        app.updater.stop()
                        updates = try Start.updates(of: app, isTold: true)
                    }
                    try await updates.check()
                    #expect(updates.model.fault == .noAnswer)
                    #expect(updates.model.answer == known)
                    #expect(UpdateAnswerStore(storage: app.defaults).read() == known)
                }
                try await updates.check()
                #expect(updates.model.fault == nil)
                #expect(updates.model.newer?.build == 5)
                #expect(server.requests.count == 4)
            }
        }

        /// A release on a channel is not for everybody, and one that can't be named is none of ours. Neither says how
        /// old a list is, or the next list without it would be refused.
        @Test(arguments: ["<sparkle:channel>beta</sparkle:channel>", nil])
        func `only a release that counts says how old a list is`(channel: String?) async throws {
            let lists = MadeUpAnswers { made in
                .init(body: channel.map { made.two(newestWith: $0) } ?? made.signed(MadeUpLists.list(
                    version: "one", build: "5"
                )))
            }
            try await withMadeUpApp(lists) { app, _ in
                app.updater.start()
                let read = try await Self.ask(app).first(where: \.isRead)
                let named = channel == nil ? nil : UpdateRelease(version: "1.0.1", build: "4")
                #expect(read == .read(newest: named, isSigned: true))
            }
        }
    }
}

private extension AppUpdates {
    /// Presses "Check now" and waits until the updater is done with it.
    func check() async throws {
        press(.checkNow)
        while model.session != .none {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
