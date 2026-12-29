// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

/// What a list says of a newer release, and what stands in this Mac's way.
private struct Need: Sendable, CustomTestStringConvertible {
    let element: String
    let obstacle: UpdateObstacle

    var testDescription: String {
        element
    }

    /// No Mac has macOS 999, and none that runs these tests has macOS 9.
    static let named = [
        Need(
            element: "<sparkle:minimumSystemVersion>999.0</sparkle:minimumSystemVersion>",
            obstacle: .needsNewerMacOS(from: UpdateMacOS("999.0"))
        ),
        // Four digits are none of ours, so no number is said.
        Need(
            element: "<sparkle:minimumSystemVersion>9999.0</sparkle:minimumSystemVersion>",
            obstacle: .needsNewerMacOS(from: nil)
        ),
        Need(
            element: "<sparkle:maximumSystemVersion>9.4</sparkle:maximumSystemVersion>",
            obstacle: .needsOlderMacOS(upTo: UpdateMacOS("9.4"))
        ),
    ]

    /// It can only be installed over a version that comes in between. The library says "on the latest version" then.
    static let versionInBetween = Need(
        element: "<sparkle:minimumUpdateVersion>99</sparkle:minimumUpdateVersion>", obstacle: .notSaid
    )

    /// It is a page to read, with nothing to install. The library offers it like any other.
    static let page = Need(
        element: "<link>https://updates.example.com/</link><sparkle:informationalUpdate></sparkle:informationalUpdate>",
        obstacle: .notSaid
    )
}

extension LoopbackTests {
    /// A newer version is out, and this copy can't take it. The library says "nothing found" then. For some it gives
    /// the reason and names the version, and for others it says that the running one is the latest. Sight says neither
    /// that it is up to date nor that nothing newer was found.
    @MainActor
    struct OutOfReach {
        private static let next = UpdateRelease(version: "1.0.1", build: "4")
        private static let later = UpdateRelease(version: "1.0.2", build: "5")

        /// What a check said beside that it began, read a list and ended, which is one thing.
        private static func answer(in said: [UpdateModel.Report]) throws -> UpdateModel.Report {
            let answers = said.filter { ![.began, .ended].contains($0) && !$0.isRead }
            #expect(answers.count == 1)
            return try #require(answers.first)
        }

        /// A version that is given out over some days, the first of which is tomorrow.
        private static var givenOutInSteps: String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "E, dd MMM yyyy HH:mm:ss Z"
            return "<pubDate>\(formatter.string(from: .now.addingTimeInterval(86400)))</pubDate>"
                + "<sparkle:phasedRolloutInterval>86400</sparkle:phasedRolloutInterval>"
        }

        @Test(arguments: Need.named + [.versionInBetween, .page], [true, false])
        private func `a newer version that this Mac can't take is named with what it needs`(
            need: Need, isAutomatic: Bool
        ) async throws {
            let answers = MadeUpAnswers { .init(body: $0.newer(with: need.element)) }
            try await withMadeUpApp(answers, isAutomatic: isAutomatic) { app, _ in
                app.updater.start()
                if !isAutomatic {
                    app.updater.check()
                }
                let answer = try await Self.answer(in: app.end())
                #expect(answer.beyond?.release == Self.next)
                #expect(answer.beyond?.obstacle == need.obstacle)
            }
        }

        /// The library keeps a version from its own check while it is given out in steps, and where somebody wrote it
        /// down as skipped. It says "on the latest version" then. The person's own check finds it.
        @Test(arguments: [true, false])
        func `a newer version that is held back from the daily check is named`(isSkipped: Bool) async throws {
            let more = isSkipped ? "" : Self.givenOutInSteps
            try await withMadeUpApp(.init { .init(body: $0.newer(with: more)) }, isAutomatic: true) { app, _ in
                app.updater.start()
                if isSkipped {
                    // Before the start it would be taken away.
                    app.defaults.set("4", forKey: "SUSkippedVersion")
                }
                let answer = try await Self.answer(in: app.end())
                #expect(answer.beyond?.release == Self.next)
                #expect(answer.beyond?.obstacle == .notSaid)
                #expect(!app.hasSkipped)
                try await app.find()
            }
        }

        /// What it needs is met, so it is offered as any other.
        @Test func `a newer version that this Mac can take is offered, whatever it needs`() async throws {
            let met = "<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>"
            try await withMadeUpApp(.init { .init(body: $0.newer(with: met)) }) { app, _ in
                app.updater.start()
                try await app.find()
            }
        }

        /// The one that can be had is offered, and the one after it is not forgotten.
        @Test(arguments: [Need.named[0], .versionInBetween])
        private func `of two newer versions the one that can be taken is offered`(need: Need) async throws {
            try await withMadeUpApp(.init { .init(body: $0.two(newestWith: need.element)) }) { app, _ in
                app.updater.start()
                app.updater.check()
                let offer = try await app.reports(until: \.isFind).last?.offer
                #expect(offer?.release == Self.next)
                #expect(offer?.beyond == Self.later)
            }
        }

        /// A version on a channel is for those who joined it, and nobody can join one in Sight.
        @Test func `a newer version that is not for everybody is not spoken of`() async throws {
            let channel = "<sparkle:channel>beta</sparkle:channel>"
            try await withMadeUpApp(.init { .init(body: $0.newer(with: channel)) }) { app, _ in
                app.updater.start()
                let answer = try await Self.answer(in: app.check())
                #expect(answer.isNothingNewer)
            }
            try await withMadeUpApp(.init { .init(body: $0.two(newestWith: channel)) }) { app, _ in
                app.updater.start()
                app.updater.check()
                let offer = try await app.reports(until: \.isFind).last?.offer
                #expect(offer?.release == Self.next)
                #expect(offer?.beyond == nil)
            }
        }
    }
}
