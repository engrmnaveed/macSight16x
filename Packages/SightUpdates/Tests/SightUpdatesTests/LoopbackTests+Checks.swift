// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Sparkle
import Testing

extension LoopbackTests {
    /// When the library asks, and what it takes for an answer.
    @MainActor
    struct Checks {
        // MARK: - When it asks

        @Test func `nothing is asked before the updater is started`() async throws {
            try await withMadeUpApp(.same, isAutomatic: true) { app, server in
                app.updater.setAutomatic(false)
                app.updater.setAutomatic(true)
                #expect(app.updater.isAutomatic)
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
                #expect(app.reports.isEmpty)
                app.updater.start()
                let said = try await app.end()
                #expect(said.first == .began)
                #expect(server.requests.count == 1)
            }
        }

        @Test func `with the switch off a started updater asks only when it is told to`() async throws {
            try await withMadeUpApp(.same) { app, server in
                app.updater.start()
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
                let said = try await app.check()
                #expect(!said.contains(.began))
                #expect(server.requests.count == 1)
            }
        }

        /// The person turns it on in Settings while Sight runs, and it never asked before.
        @Test func `turning the switch on makes a started updater ask`() async throws {
            try await withMadeUpApp(.same) { app, server in
                app.updater.start()
                app.updater.setAutomatic(true)
                let said = try await app.end()
                #expect(said.first == .began)
                #expect(server.requests.count == 1)
            }
        }

        /// "Once a day": the day counts from the last check, also over a restart, and no preference makes it shorter.
        @Test func `it asks by itself once a day and no more`() async throws {
            // A retired updater can still date a refused check. Give the overdue check its own preferences.
            try await DailyCheck().run(overdue: false)
            try await DailyCheck().run(overdue: true)
        }

        /// The library looks after itself for a moment when it is started and after each check, and drops a question
        /// that comes then. The last check was an hour ago, so nobody else asks meanwhile.
        @Test func `a question that comes too early is held and not lost`() async throws {
            let recent = ["SULastCheckTime": Date.now.addingTimeInterval(-3600)]
            try await withMadeUpApp(.same, isAutomatic: true, preferences: recent) { app, server in
                app.updater.start()
                try await app.getsBusy()
                #expect(server.requests.isEmpty)
                let said = try await app.check()
                #expect(!said.contains(.began))
                #expect(server.requests.count == 1)
            }
        }

        /// The model asks the next question the moment it hears that the last one is over.
        @Test func `the next question can come with the end of the last one`() async throws {
            try await withMadeUpApp(.same, isAutomatic: true) { app, server in
                var ends = 0
                app.updater.report = { [weak updater = app.updater] report in
                    guard report == .ended else { return }
                    ends += 1
                    if ends < 4 {
                        updater?.check()
                    }
                }
                app.updater.start()
                while ends < 4 {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(server.requests.count == 4)
            }
        }

        /// The answer to the library's own check does for a question that was held, and there is no second request.
        @Test func `a held question goes with the check that the library makes itself`() async throws {
            try await withMadeUpApp(.same, isAutomatic: true) { app, server in
                app.updater.start()
                try await app.getsBusy()
                let said = try await app.check()
                #expect(said.filter { $0 == .ended }.count == 1)
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(app.reports.isEmpty)
                #expect(server.requests.count == 1)
            }
        }

        // MARK: - What it takes for an answer

        @Test func `a newer version is found, with what changed as plain text`() async throws {
            try await withMadeUpApp(.newer) { app, _ in
                app.updater.start()
                app.updater.check()
                let said = try await app.reports(until: \.isFind)
                let offer = try #require(said.last?.offer)
                #expect(offer.release == UpdateRelease(version: "1.0.1", build: "4"))
                #expect(offer.notes.lines == ["Names two more agents.", "<b>No markup</b> is read."])
                #expect(!offer.isReady)
            }
        }

        @Test func `the same version and an older one are nothing newer`() async throws {
            let same = UpdateRelease(version: "1.0.0", build: "3")
            let older = UpdateRelease(version: "9.0.0", build: "2")
            for (answers, named) in [(MadeUpAnswers.same, same), (.init { .init(body: $0.older) }, older)] {
                try await withMadeUpApp(answers) { app, _ in
                    app.updater.start()
                    let said = try await app.check()
                    #expect(said.count == 3)
                    #expect(said.first == .read(newest: named, isSigned: true))
                    #expect(said.dropFirst().first?.isNothingNewer == true)
                }
            }
        }

        /// Put off is not skipped: the library would then never offer that version again by itself. The version that
        /// somebody else wrote down as skipped before a start is offered too.
        @Test func `a version that was put off is found again the next day`() async throws {
            try await withMadeUpApp(.newer, isAutomatic: true) { app, server in
                for day in 1 ... 2 {
                    app.defaults.set("4", forKey: "SUSkippedVersion")
                    app.updater.start()
                    let said = try await app.reports(until: \.isFind)
                    #expect(said.first == .began)
                    app.updater.putOff()
                    try await app.end()
                    #expect(server.requests.count == day)
                    #expect(!app.hasSkipped)
                    app.updater.stop()
                    app.letADayPass()
                }
            }
        }

        // MARK: - What it refuses

        @Test(arguments: WrongAnswer.allCases)
        func `an answer that is none is refused, and says why`(wrong: WrongAnswer) async throws {
            try await withMadeUpApp(wrong.answers) { app, server in
                app.updater.start()
                app.updater.check()
                if wrong == .neverWhole {
                    while server.requests.isEmpty {
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    server.stop()
                }
                let said = try await app.end()
                #expect(said == [.failed(wrong.fault), .ended])
            }
        }

        // MARK: - Stopping

        /// It is overdue, and stopped in the turn it was started in, or while it looks after itself before it asks.
        @Test(arguments: [true, false])
        func `an updater that is stopped before it asked never asks`(isAtOnce: Bool) async throws {
            try await withMadeUpApp(.same, isAutomatic: true) { app, server in
                app.updater.start()
                if !isAtOnce {
                    try await app.getsBusy()
                }
                app.updater.stop()
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(server.requests.isEmpty)
                #expect(app.reports.isEmpty)
            }
        }

        /// The server takes the request and never ends its answer. Without a stop the library would wait a minute.
        @Test func `a check that is under way is given up without a word`() async throws {
            try await withMadeUpApp(WrongAnswer.neverWhole.answers) { app, server in
                app.updater.start()
                app.updater.check()
                while server.requests.isEmpty {
                    try await Task.sleep(for: .milliseconds(10))
                }
                app.updater.stop()
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(app.reports.isEmpty)
                #expect(server.requests.count == 1)
            }
        }

        /// The server sends a part of the new version and stops. The word that it is over comes from the library.
        @Test func `a download is stopped, and the version is found again afterwards`() async throws {
            try await withMadeUpApp(.halfOfNewer) { app, _ in
                app.updater.start()
                try await app.find()
                app.updater.download()
                try await app.reports { $0.isPartOfDownload(of: MadeUpAnswers.newVersionLength) }
                app.updater.cancel()
                let said = try await app.end()
                #expect(said == [.ended])
                try await app.find()
                #expect(!app.hasDownloads)
            }
        }

        /// The library says how a download can be stopped a moment after it was told to begin.
        @Test func `a download that is stopped at once never begins`() async throws {
            try await withMadeUpApp(.newer) { app, _ in
                app.updater.start()
                try await app.find()
                app.updater.download()
                app.updater.cancel()
                let said = try await app.end()
                #expect(said == [.ended])
                #expect(!app.hasDownloads)
            }
        }
    }
}

/// A listener that never starts and a daily check that never ends would otherwise look alike at the suite limit.
@MainActor
private final class DailyCheck {
    private var app: MadeUpApp?
    private var server: LoopbackServer?

    func run(overdue: Bool) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.check(overdue: overdue) }
            group.addTask {
                try await Task.sleep(for: .seconds(120))
                let details = await self.details
                Issue.record("Daily check timed out after 120 seconds. \(details)")
            }
            defer { group.cancelAll() }
            _ = try await group.next()
        }
    }

    private func check(overdue: Bool) async throws {
        let hostile: [String: Any] = [
            "SUScheduledCheckInterval": 3600, "SUAutomaticallyUpdate": true,
            "SULastCheckTime": Date.now.addingTimeInterval(-3 * 3600),
        ]
        let due = ["SULastCheckTime": Date.now.addingTimeInterval(-25 * 3600)]
        try await withMadeUpApp(.same, isAutomatic: true, preferences: overdue ? due : hostile) { app, server in
            try Task.checkCancellation()
            self.app = app
            self.server = server
            app.updater.start()
            if overdue {
                while !app.reports.contains(.ended) {
                    try await Task.sleep(for: .milliseconds(10))
                }
                let answered = app.reports.contains(where: \.isNothingNewer)
                try #require(app.reports.first == .began && answered, "\(details)")
                try #require(server.requests.count == 1, "\(details)")
                app.updater.stop()
                app.updater.start()
            }
            try await Task.sleep(for: LoopbackTests.quiet)
            #expect(server.requests.count == (overdue ? 1 : 0), "\(details)")
        }
    }

    private var details: String {
        guard let app, let server else {
            return "Listener ready false, 0 requests, no reports, updater idle, no date or planned delay."
        }
        let date = app.defaults.object(forKey: "SULastCheckTime") as? Date
        let age = date.map { "\(Int(-$0.timeIntervalSinceNow)) s" } ?? "absent"
        let delay = app.updater.conversation.flatMap { UpdateConversation.delays.object(forKey: $0) }
            .map { "\($0) s" } ?? "unknown"
        return "Listener ready true, \(server.requests.count) requests, reports \(app.reports), "
            + "busy \(app.updater.isBusy), date age \(age), planned delay \(delay)."
    }
}

/// Observe Sparkle's actual schedule in the test bundle alone. A retired updater can still say when it would ask.
private extension UpdateConversation {
    static let delays = NSMapTable<UpdateConversation, NSNumber>.weakToStrongObjects()

    @objc(updater:willScheduleUpdateCheckAfterDelay:)
    func scheduled(_: SPUUpdater, delay: TimeInterval) {
        Self.delays.setObject(NSNumber(value: delay), forKey: self)
    }
}
