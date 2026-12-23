// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The reader of the store alone (docs/engineering/views.md §11.4): which answers a question gets, and when. The store
/// holds a read and the deadline passes when the test says so, and each test awaits the reader's own tasks, so what
/// must not come has had its chance to.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct SystemHistoryReaderTests {
    /// A reader over a store the test holds, with a deadline the test passes, and the answers it gave.
    @MainActor
    final class Asking {
        let store = FixtureHistory.known(0.4, through: History.base)
        let deadline = FixtureDeadline()
        let reader = SystemHistoryReader()
        private(set) var answers: [SystemHistoryReader.Answer] = []

        init() {
            reader.wait = { [deadline] in await deadline.wait($0) }
        }

        /// Asks for the CPU usage over a range, and gives the read's task and its deadline's.
        @discardableResult
        func ask(_ range: ChartRange = .last24Hours) throws -> (read: Task<Void, Never>, deadline: Task<Void, Never>) {
            let request = try #require(HistorySeries.request(for: range, now: SystemWorld.start, tails: []))
            let question = SystemHistoryReader.Question(range: range, generation: 1)
            reader.ask(question, request, of: [.cpuUsage], from: store) { [weak self] answer in
                self?.answers.append(answer)
            }
            return try (#require(reader.tasks.first), #require(reader.tasks.last))
        }

        /// What each answer gave for the CPU usage: whether it was the store's history.
        var gaveHistory: [Bool] {
            answers.map { $0.stored[.cpuUsage]?.recorded != nil }
        }
    }

    @Test func `an answer that comes before the deadline is the only one`() async throws {
        let asking = Asking()
        let tasks = try asking.ask()
        #expect(asking.reader.isAwaiting)
        await tasks.read.value
        await tasks.deadline.value
        #expect(asking.gaveHistory == [true])
        #expect(!asking.reader.isAwaiting)
        try asking.ask()
        #expect(asking.reader.reads == 2, "answered, the question can be asked again")
    }

    /// At the deadline every line is answered as a failed read; the read goes on, is not started a second time while
    /// it does, and its answer is given when it comes.
    @Test func `at the deadline the answer is a failed read, and a late answer is given too`() async throws {
        let asking = Asking()
        await asking.store.hold()
        let tasks = try asking.ask()
        await asking.deadline.pass()
        await tasks.deadline.value
        #expect(asking.answers.map(\.stored) == [[.cpuUsage: .readFailed]])
        #expect(!asking.reader.isAwaiting)
        #expect(!tasks.read.isCancelled)
        try asking.ask()
        #expect(asking.reader.reads == 1)
        await asking.store.release()
        await tasks.read.value
        #expect(asking.gaveHistory == [false, true])
        #expect(asking.answers.allSatisfy { $0.end == SystemWorld.start })
        try asking.ask()
        #expect(asking.reader.reads == 2)
    }

    /// Another range takes the place of the one being read: neither the first read's answer nor its deadline is heard
    /// of, and the second has a deadline of its own.
    @Test func `a question replaced gets no answer, and the next has its own deadline`() async throws {
        let asking = Asking()
        await asking.store.hold()
        let day = try asking.ask()
        let week = try asking.ask(.last7Days)
        await day.deadline.value
        #expect(asking.answers.isEmpty)
        await asking.deadline.pass(ofRead: 2)
        await week.deadline.value
        await asking.store.release()
        await day.read.value
        await week.read.value
        #expect(asking.answers.map(\.question.range) == [.last7Days, .last7Days])
        #expect(asking.gaveHistory == [false, true])
        #expect(await asking.deadline.lengths == [SystemHistoryReader.patience, SystemHistoryReader.patience])
    }

    @Test(arguments: [false, true]) func `a question let go of gets no answer`(isOverdue: Bool) async throws {
        let asking = Asking()
        await asking.store.hold()
        let tasks = try asking.ask()
        if isOverdue {
            await asking.deadline.pass()
            await tasks.deadline.value
        }
        asking.reader.cancel()
        #expect(!asking.reader.isAwaiting)
        await tasks.deadline.value
        await asking.store.release()
        await tasks.read.value
        #expect(asking.gaveHistory == (isOverdue ? [false] : []))
    }

    /// The wait the app uses, which every other test replaces: it lasts as long as it is told to, which a busy Mac can
    /// only make longer, and ends when its task is cancelled.
    @Test func `the app's own wait lasts as long as it is told, or until it is cancelled`() async {
        let wait = SystemHistoryReader().wait
        let took = await ContinuousClock().measure { await wait(.milliseconds(50)) }
        #expect(took >= .milliseconds(50))
        let cancelled = Task { await wait(.seconds(3600)) }
        cancelled.cancel()
        await cancelled.value
    }
}
