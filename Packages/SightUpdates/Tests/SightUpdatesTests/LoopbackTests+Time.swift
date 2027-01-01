// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightExplain
import SightPresentation
@testable import SightUpdates
import Sparkle
import Synchronization
import Testing

extension LoopbackTests {
    /// The library and a server that leaves its answer unfinished. The suite gives each test five minutes at most.
    @MainActor
    struct Time {
        private static let formatter = SightFormatter(
            locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )

        private static let silent = MadeUpAnswers { _ in .never }

        /// Ask by hand during a daily check, and make the daily check due during one asked for by hand. A second
        /// press never asks again. Give a second connection two seconds to come.
        /// This counts connections by timing and may one day fail with nothing wrong. The repeated large
        /// answers below test the condition for 1.0, that cancelled answers cannot keep taking bytes or add up.
        @Test(arguments: [true, false])
        func `only one connection whoever asks first`(daily: Bool) async throws {
            try await withMadeUpApp(Self.silent, isAutomatic: daily) { app, server in
                let updates = try Start.updates(of: app, isTold: true)
                updates.handle(daily ? .launched : .pressedCheckNow)
                try await Self.wait { !server.requests.isEmpty }
                if daily {
                    app.advance(by: .seconds(3600))
                } else {
                    app.letADayPass()
                    updates.handle(.turned(isAutomatic: true))
                }
                let row = UpdateLine(text: "Checking…", action: .checkNow, isEnabled: true)
                #expect(updates.model.settingsRow(now: .now, formatter: Self.formatter) == row)
                updates.pressSettingsRow()
                updates.pressSettingsRow()
                updates.press(.update)
                let page = updates.model.windowContent(now: .now, formatter: Self.formatter)
                #expect(page?.headline == "Checking for a newer version…")
                if daily {
                    updates.press(.cancel)
                    updates.handle(.turned(isAutomatic: false))
                    app.advance(by: .seconds(3600))
                }
                try await Task.sleep(for: LoopbackTests.quiet)
                #expect(updates.model.session == .checking)
                #expect(updates.model.settingsRow(now: .now, formatter: Self.formatter) == row)
                #expect(server.connections == 1 && server.requests.count == 1 && server.hangups == 0)
            }
        }

        @Test func `a press already two minutes old makes no request`() async throws {
            try await withMadeUpApp(.same) { app, server in
                app.updater.start()
                app.updater.check(since: app.updater.checkTime - .seconds(120))
                let first = try await app.end()
                #expect(first == [.failed(.noAnswer), .ended])
                #expect(server.connections == 0)
                let next = try await app.check()
                let answered = next.contains(where: \.isNothingNewer)
                #expect(answered)
                #expect(server.connections == 1)
            }
        }

        @Test func `the limit in the turn of the question still ends the check`() async throws {
            try await withMadeUpApp(.same) { app, _ in
                app.updater.start()
                try await Self.wait { app.updater.canAsk }
                let first = try #require(app.updater.conversation)
                app.updater.check()
                app.advance(by: .seconds(120))
                #expect(!first.isInTime())
                #expect(app.reports == [.failed(.noAnswer)])
                try await Self.wait { app.reports.contains(.ended) }
                #expect(app.takeReports() == [.failed(.noAnswer), .ended])
                try #require(app.updater.conversation !== first)
                app.updater.check()
                try await Self.wait { app.reports.contains(.ended) }
                let answered = app.reports.contains(where: \.isNothingNewer)
                #expect(answered)
            }
        }

        @Test func `the next updater inherits the days without a signed list`() async throws {
            let stalls = Mutex(false)
            let answers = MadeUpAnswers { lists in
                stalls.withLock { $0 } ? .never : WrongAnswer.unsigned.answers.list(lists)
            }
            try await withMadeUpApp(answers) { app, server in
                app.updater.start()
                let first = try #require(app.updater.conversation)
                let start = app.updater.checkTime
                let refused = try await app.check()
                try #require(refused == [.failed(.listNotSigned), .ended])
                stalls.withLock { $0 = true }
                app.run(forDays: 10)
                app.updater.check()
                try await Self.wait { server.requests.count == 2 }
                app.advance(by: .seconds(120))
                try await Self.wait { app.reports.contains(.ended) }
                try #require(app.updater.conversation !== first)
                var days = try #require(app.updater.conversation?.unsigned)
                let last = start + UnsignedLists.wait
                let early = days.sawUnsigned(at: last - .seconds(1))
                let ready = days.sawUnsigned(at: last)
                #expect(!early && ready)
            }
        }

        /// The next press gets a signed answer even before the server notices the hangup. Connection timing
        /// can change without a fault. The test of repeated cancellations below holds the memory condition.
        @Test(arguments: StalledReply.allCases)
        func `two minutes end the transfer and the next press works`(reply: StalledReply) async throws {
            let first = Mutex(true)
            let answers = MadeUpAnswers { lists in
                let stalls = first.withLock { value in
                    defer { value = false }
                    return value
                }
                return stalls ? reply.answer : .init(body: lists.same)
            }
            try await withMadeUpApp(answers) { app, server in
                let updates = try Start.updates(of: app, isTold: true)
                let receive = app.updater.report
                var failed: UpdateModel?
                app.updater.report = { [weak updates] word in
                    receive(word)
                    if word == .failed(.noAnswer), failed == nil {
                        failed = updates?.model
                        updates?.pressSettingsRow()
                    }
                }
                updates.press(reply == .trickle ? .update : .checkNow)
                let pieces = switch reply {
                case .silence: 0
                case .trickle: 3
                case .large: 1
                }
                try await Self.wait { !server.requests.isEmpty && server.pieces >= pieces }
                let first = try #require(app.updater.conversation)
                app.advance(by: .seconds(119))
                updates.pressSettingsRow()
                #expect(updates.model.session == .checking && server.hangups == 0)
                app.advance(by: .seconds(1))
                try await Self.wait { failed != nil }
                #expect(first.expired)
                try await Self.wait { updates.model.session == .none && server.hangups > 0 }
                #expect(app.updater.conversation !== first)
                let fault = try #require(failed)
                #expect(fault.settingsRow(now: .now, formatter: Self.formatter).text == "Couldn't check.")
                if reply == .trickle {
                    let page = fault.windowContent(now: .now, formatter: Self.formatter)
                    #expect(page?.headline == "Couldn't check.")
                }
                #expect(fault.answer == nil)
                #expect(updates.model.answer?.newest.build == 3)
                #expect(updates.model.fault == nil)
                #expect(server.connections == 2 && server.hangups == 1)
            }
        }

        /// A cancelled transfer must stop taking bytes and release its answer. Count live allocations, since
        /// the allocator can keep free pages. The server reuses one MiB. Require most of each 64 MiB answer
        /// to be in memory before cancelling and leave 16 MiB above the original baseline for unrelated work.
        @Test func `cancelled answers stop taking bytes and do not add up in memory`() async throws {
            let answers = MadeUpAnswers { _ in
                .init(claims: 100_000_000, blocks: 64, trickle: .milliseconds(10))
            }
            try await withMadeUpApp(answers) { app, server in
                app.updater.start()
                let baseline = Self.allocated()
                let unit = 1024 * 1024
                for attempt in 1 ... 5 {
                    let sent = server.pieces
                    app.updater.check()
                    try await Self.wait { server.pieces >= sent + 2 && Self.allocated() >= baseline + 48 * unit }
                    app.advance(by: .seconds(120))
                    try await Self.wait { server.failedWrites == attempt && server.hangups == attempt }
                    try await Self.wait { Self.allocated() < baseline + 16 * unit }
                    #expect(app.takeReports() == [.failed(.noAnswer), .ended])
                }
            }
        }

        private static func allocated() -> Int {
            var stats = malloc_statistics_t()
            malloc_zone_statistics(nil, &stats)
            return Int(stats.size_in_use)
        }

        /// A quit or Delete everything wins the same turn as the alarm. If the deletion is called off, nothing
        /// left over from the old check can end the new one.
        @Test(arguments: [true, false])
        func `stopping at the limit and resuming after an uninstall`(quit: Bool) async throws {
            try await withMadeUpApp(Self.silent) { app, server in
                let updates = try Start.updates(of: app, isTold: true)
                updates.press(.update)
                try await Self.wait { !server.requests.isEmpty }
                let previous = try #require(app.updater.conversation)
                app.advance(by: .seconds(120))
                #expect(await updates.stopUpdates(within: quit ? .seconds(2) : .zero))
                if !quit {
                    updates.resumeUpdates()
                    updates.pressSettingsRow()
                    #expect(app.updater.conversation !== previous)
                    #expect(app.updater.conversation?.limit != nil)
                }
                try await Self.wait { server.hangups == 1 && server.requests.count == (quit ? 1 : 2) }
                #expect(updates.model.session == (quit ? .none : .checking))
                #expect(updates.model.window == nil && updates.model.fault == nil)
                #expect(updates.model.isStopped == quit)
            }
        }

        @Test func `an answer of the expired check cannot reach the next one`() async throws {
            try await withMadeUpApp(Self.silent) { app, server in
                let updates = try Start.updates(of: app, isTold: true)
                updates.press(.update)
                try await Self.wait { server.requests.count == 1 }
                let old = try #require(app.updater.conversation)
                // Stay in this turn so Sparkle cannot deliver its end before the retry.
                app.advance(by: .seconds(3600))
                #expect(!old.isInTime())
                try #require(updates.model.session == .ending)
                updates.press(.tryAgain)
                #expect(app.updater.conversation === old)
                try await Self.wait { server.requests.count == 2 }
                let before = updates.model
                var replies: [SPUUserUpdateChoice] = []
                old.loaded(isSigned: true) { UpdateRelease(version: "2.0.0", build: "100") }
                old.take(.init(
                    version: "2.0.0", build: "100", notes: nil, isOnlyNews: false, isReady: false,
                    reply: { replies.append($0) }
                ))
                let updater = SPUUpdater(
                    hostBundle: UpdateLibrary.bundle, applicationBundle: UpdateLibrary.bundle, userDriver: old,
                    delegate: old
                )
                let error = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.signatureError.rawValue))
                old.updater(updater, didAbortWithError: error)
                old.updater(updater, didFinishUpdateCycleFor: .updates, error: error)
                old.updater(updater, didFinishUpdateCycleFor: .updates, error: error)
                var days = try #require(app.updater.conversation?.unsigned)
                let wouldAccept = days.sawUnsigned(at: app.updater.checkTime + UnsignedLists.wait)
                #expect(!wouldAccept)
                #expect(replies == [.dismiss])
                #expect(updates.model == before && before.session == .checking)
                #expect(UpdateAnswerStore(storage: app.defaults).read() == nil)
                #expect(server.connections == 2 && !app.hasDownloads)
            }
        }

        /// Fail a missing cancellation or retry before the system's own minute of silence could end the check.
        static func wait(until done: () -> Bool) async throws {
            let limit = ContinuousClock.now + .seconds(30)
            while !done() {
                try #require(ContinuousClock.now < limit, "No progress in 30 seconds")
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }
}

enum CancellationEnd: CaseIterable {
    case twice, late, never
}

extension LoopbackTests.Time {
    /// Stand in for the first driver so its end can be withheld. The retry goes to the real library and server.
    @Test(arguments: CancellationEnd.allCases, [false, true])
    func `only the end or five waking seconds can release a waiting press`(
        event: CancellationEnd, uninstall: Bool
    ) async throws {
        let settings = ["SULastCheckTime": Date.now]
        try await withMadeUpApp(Self.silent, isAutomatic: true, preferences: settings) { app, server in
            let updates = try LoopbackTests.Start.updates(of: app, isTold: true)
            updates.handle(.launched)
            try await Self.wait { app.updater.canAsk }
            let old = try #require(app.updater.conversation)
            let receive = app.updater.report
            var words: [UpdateModel.Report] = []
            app.updater.report = {
                words.append($0)
                receive($0)
            }
            try await Self.cancelCheck(app, updates, old, uninstall: uninstall)
            #expect(words == (uninstall ? [] : [.failed(.noAnswer)]))
            let press = app.updater.checkTime
            updates.pressSettingsRow()
            app.advance(by: .seconds(60), asleep: true)
            updates.pressSettingsRow()
            app.advance(by: .seconds(5) - .nanoseconds(1))
            try await Self.wait { app.hasWaitedForEnd || server.connections > 0 }
            #expect(app.hasWaitedForEnd && server.connections == 0)
            #expect(words == (uninstall ? [] : [.failed(.noAnswer)]))
            if event == .twice {
                old.finishCycle()
            } else {
                app.advance(by: .nanoseconds(1))
            }
            try await Self.wait { server.requests.count == 1 }
            let next = try #require(app.updater.conversation)
            app.advance(by: .seconds(1))
            if event != .never {
                old.finishCycle()
            }
            #expect(next !== old && next.limit?.deadline == press + .seconds(120))
            #expect(words == (uninstall ? [] : [.failed(.noAnswer), .ended]))
            #expect(updates.model.session == .checking && server.connections == 1)
        }
    }

    private static func cancelCheck(
        _ app: MadeUpApp, _ updates: AppUpdates, _ old: UpdateConversation, uninstall: Bool
    ) async throws {
        updates.handle(.updater(.began))
        old.limit = CheckLimit(since: app.updater.checkTime, sleep: { _ in }, wake: {})
        old.asked()
        var cancellations = 0
        old.showUserInitiatedUpdateCheck { cancellations += 1 }
        if uninstall {
            #expect(await updates.stopUpdates(within: .zero))
            updates.resumeUpdates()
        } else {
            app.advance(by: .seconds(120))
            #expect(!old.isInTime())
            #expect(updates.model.fault == .noAnswer)
        }
        #expect(cancellations == 1)
    }
}

enum StalledReply: CaseIterable {
    case silence, trickle, large

    var answer: LoopbackServer.Answer {
        switch self {
        case .silence: .never
        case .trickle: .init(claims: 100_000, trickle: .milliseconds(100))
        case .large: .init(body: Data(count: 64 * 1024 * 1024), claims: 100_000_000)
        }
    }
}
