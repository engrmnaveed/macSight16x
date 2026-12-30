// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// When looks stopped at the most sockets one reads (`LookLimit`): from the first of them to the look that read every
/// program again, told by the status and by no gap of the stream. The made-up worlds hold the same rule against a
/// plain one (`SampledWorld+LookLimit.swift`).
struct LookLimitTests {
    typealias Watched = SamplingCoreForkWatchTests

    static let shell = Watched.shell
    static let agent = Fixture.key(60, started: 6)

    /// A shell that the fork watch watches, whose connections a subscriber follows.
    struct Bench {
        let watch = ScriptedForkWatch(alive: [shell])
        var driver: CoreDriver
        var subscriber: ConnectionSubscriber

        init() {
            driver = Watched.watchingShell(watch)
            subscriber = ConnectionSubscriber(1, in: &driver)
            subscriber.take(from: &driver)
        }

        var span: LimitSpan? {
            driver.core.lookLimit.span
        }

        mutating func look(at seconds: Double, isCut: Bool = false) {
            let sockets: SocketsReading = isCut ? .stoppedAtCap([]) : .complete([])
            driver.look(at: seconds, [Fixture.facts(shell)], sockets: [shell: sockets])
        }

        mutating func round(at seconds: Double) {
            let world = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell)]))
            #expect(driver.round(at: seconds, processes: world, watch: watch, notices: [.forked(shell)]) != nil)
        }

        /// The gaps the stream has sent since it was last asked.
        mutating func gaps() -> [ObservationGap] {
            subscriber.take(from: &driver).compactMap(\.reportedGap)
        }
    }

    static func gap(_ from: Double, _ to: Double, _ reason: GapReason) -> [ObservationGap] {
        [ObservationGap(from: Fixture.at(from), to: Fixture.at(to), reason: reason)].compactMap(\.self)
    }

    static func span(_ from: Double, _ to: Double) -> LimitSpan {
        LimitSpan(from: CoreDriver.elapsed(from), to: CoreDriver.elapsed(to))
    }

    // MARK: - From when to when

    /// A round of the fork watch reads a few programs between two looks. It once cut the gap that such a look owed to
    /// the time since the round. A span that no event tells has its true start.
    @Test(arguments: [false, true])
    func `it goes from the first such look to the first that reads all, whatever rounds came between`(
        hasRounds: Bool
    ) {
        var bench = Bench()
        #expect(bench.span == nil)
        for seconds in [5.0, 10, 15] {
            bench.look(at: seconds, isCut: true)
            #expect(bench.span == Self.span(5, seconds))
            if hasRounds {
                bench.round(at: seconds + 4.9)
            }
        }
        bench.look(at: 20)
        #expect(bench.span == Self.span(5, 20))
        bench.look(at: 25)
        #expect(bench.span == Self.span(5, 20))
        #expect(bench.gaps().isEmpty)
    }

    /// Nobody looked after the look at 5 s until the late one, which is what the stream's gap says. It begins at the
    /// latest event sent, and until then the look at 5 s was the latest word on what it left unread. A late look that
    /// stops there too, a minute on or more, begins a span of its own: the one before it has to be whole by then.
    @Test(arguments: [nil, 9.9], [(30.0, false), (100, false), (100, true)])
    func `where a look came late after one, it ends where the stream's own gap begins`(
        round: Double?, late: (at: Double, isCut: Bool)
    ) {
        var bench = Bench()
        let end = round ?? 5
        bench.look(at: 5, isCut: true)
        if let round {
            bench.round(at: round)
        }
        #expect(bench.span == Self.span(5, end))
        bench.look(at: late.at, isCut: late.isCut)
        #expect(bench.gaps() == Self.gap(end, late.at, .notRunning))
        #expect(bench.span == (late.isCut ? Self.span(late.at, late.at) : Self.span(5, end)))
    }

    @Test func `so it does before a look that failed, and before a time turned off`() {
        var bench = Bench()
        bench.look(at: 5, isCut: true)
        bench.driver.failedLook(at: 10)
        bench.look(at: 15, isCut: true)
        #expect(bench.gaps() == Self.gap(5, 15, .sourceFailed))
        // The look at 15 s goes on with the span, less than a minute after the one at 5 s.
        #expect(bench.span == Self.span(5, 15))
        bench.driver.core.switchOff(at: .seconds(16))
        bench.driver.core.switchOn(at: .seconds(17))
        bench.look(at: 20)
        #expect(bench.gaps() == Self.gap(15, 20, .switchedOff))
        #expect(bench.span == Self.span(5, 15))
    }

    /// The watch's own minute, on both sides of it (`WatchLimitTests`).
    @Test func `two less than a minute apart are one, and a minute apart are two`() {
        var limit = LookLimit()
        limit.note(lookAt: .seconds(5), isCut: true, gapFrom: nil)
        limit.note(lookAt: .seconds(10), isCut: false, gapFrom: nil)
        limit.note(lookAt: .milliseconds(69999), isCut: true, gapFrom: nil)
        limit.note(lookAt: .seconds(75), isCut: false, gapFrom: nil)
        #expect(limit.span == Self.span(5, 75))
        limit.note(lookAt: .seconds(135), isCut: true, gapFrom: nil)
        #expect(limit.span == Self.span(135, 135))
    }

    // MARK: - What it costs, and what it does not

    /// What a stream said but that it looked, and of whose connection.
    static func said(_ events: [ConnectionEvent]) -> [String] {
        events.compactMap { event in
            func of(_ record: ObservedConnection, _ what: String) -> String {
                let whose = record.process == .known(agent) ? "agent" : "shell"
                return "\(whose) \(what), \(record.sighted == true ? "sighted" : "not sighted")"
            }
            return switch event {
            case .lookedAt: nil
            case let .appeared(record): of(record, "appeared")
            case let .updated(record): of(record, "updated")
            case .ended, .gap, .resynchronized: event.summary
            }
        }
    }

    /// The shell comes before the agent in the list, and only the agent goes unread.
    @Test func `half an hour of them costs the stream no gap, and a program that was read nothing`() {
        var driver = CoreDriver()
        let facts = [Fixture.facts(Self.shell), Fixture.facts(Self.agent)]
        let shells = SocketsReading.complete([Fixture.connected(1, local: 50001)])
        let (held, opened) = (Fixture.connected(2, local: 50002), Fixture.connected(3, local: 50003))
        driver.look(at: 0, facts, sockets: [Self.shell: shells, Self.agent: .complete([held])])
        var subscriber = ConnectionSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        for seconds in stride(from: 5.0, through: 1800, by: 5) {
            driver.look(at: seconds, facts, sockets: [Self.shell: shells, Self.agent: .notRead])
        }
        // Once the agent's connection is said to be no longer sighted. Nothing else is said of it, or of the shell's.
        #expect(Self.said(subscriber.take(from: &driver)) == ["agent updated, not sighted"])
        #expect(driver.core.state.openConnections.first { $0.process == .known(Self.shell) }?.lastSeen
            == Fixture.at(1800))
        // One that it opened meanwhile is found by the look that reads it again.
        driver.look(at: 1805, facts, sockets: [Self.shell: shells, Self.agent: .complete([held, opened])])
        #expect(Self.said(subscriber.take(from: &driver)) == ["agent updated, sighted", "agent appeared, sighted"])
        #expect(driver.core.lookLimit.span == Self.span(5, 1805))
        #expect(subscriber.audit.violations.isEmpty)
    }

    // MARK: - The status

    @Test func `the status gives it in the stream's time, and reads behind a cap for a minute after it`() {
        var bench = Bench()
        func status(at seconds: Double) -> SamplingStatus {
            bench.driver.core.status(at: CoreDriver.elapsed(seconds), isOn: true, looksCompleted: 1)
        }
        #expect(status(at: 1).lookLimited == nil && status(at: 1).reading == .quiet)
        bench.look(at: 5, isCut: true)
        #expect(status(at: 6).lookLimited == Self.gap(5, 5, .lookLimited).first)
        #expect(status(at: 6).latestLookHitCap && status(at: 6).reading == .behindCap)
        for seconds in stride(from: 10.0, through: 70, by: 5) {
            bench.look(at: seconds)
        }
        // The latest look read everything. A page that said so at once would flicker where every other look does.
        #expect(!status(at: 69.999).latestLookHitCap && status(at: 69.999).reading == .behindCap)
        #expect(status(at: 70).reading == .quiet)
        // It is still given, for whoever stores it, and the watch's stays apart from it.
        #expect(status(at: 70).lookLimited == Self.gap(5, 10, .lookLimited).first)
        #expect(status(at: 70).watchLimited == nil)
    }

    /// What it did not list, no reader can be told of but by a gap, on both streams.
    @Test func `a list of processes cut at its cap is none of these, and costs both streams a gap`() {
        var bench = Bench()
        bench.driver.look(
            at: 5, Fixture.list([Fixture.facts(Self.shell)], complete: false), of: [Fixture.facts(Self.shell)],
            signing: SigningResults(signatures: [:])
        )
        let status = bench.driver.core.status(at: .seconds(6), isOn: true, looksCompleted: 1)
        #expect(status.latestLookHitCap && status.reading == .behindCap && status.lookLimited == nil)
        let next = bench.driver.look(at: 10, [Fixture.facts(Self.shell)])
        #expect(bench.gaps() == Self.gap(5, 10, .fellBehind))
        #expect(next?.outcome.processEvents.compactMap(\.reportedGap) == Self.gap(5, 10, .fellBehind))
        #expect(bench.span == nil)
    }
}
