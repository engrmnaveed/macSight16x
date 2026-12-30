// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// How many commands began in each stretch of a session, and in all. The session is of 50 minutes, so a stretch is
/// five.
struct SessionCommandsTests {
    static func commands(
        _ began: [Double],
        coverage: Coverage = .exact,
        and inputs: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        dayStart: Double = 0,
        read: Double? = 3000
    ) throws -> SessionCommands {
        let inputs = inputs + [read.map { Marks.watermark($0) }].compactMap(\.self)
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: start))
        let day = Ledgers.day(inputs, start: dayStart, scope: scope, at: 3000)
        return SessionCommands(began: began.map(Clock.at), coverage: coverage, inputs: inputs, of: day)
    }

    @Test func `each stretch counts the commands that began in it, and all are counted once`() throws {
        let commands = try Self.commands([0, 1, 299, 300, 599.5, 600, 2999, 3000])
        #expect(commands.stretches.map(\.count) == [3, 2, 1, 0, 0, 0, 0, 0, 0, 2].map(Observed.known))
        #expect(commands.total == Figure(exactly: 8))
        #expect(commands.stretches[1].start == Clock.at(300) && commands.stretches[1].end == Clock.at(600))
        #expect(try Self.commands([]).total == Figure(exactly: 0))
    }

    /// A session that began before the day has today's commands, as it has today's connections.
    @Test func `a command before the time drawn is not counted`() throws {
        let commands = try Self.commands([-10, 5, 4000], start: .began(Clock.at(-500)))
        #expect(commands.total == Figure(exactly: 1))
        #expect(commands.stretches.count == 10)
    }

    /// Ruling Q5.
    @Test func `commands seen only at looks are the least there were, and each stretch has what was seen`() throws {
        let commands = try Self.commands([10, 20, 400], coverage: .sampled)
        #expect(commands.total == Figure(counting: 3, weakest: .sampled))
        #expect(commands.stretches.prefix(3).map(\.count) == [.known(2), .known(1), .known(0)])
    }

    @Test func `a stretch with a gap in the process stream is not known, and all are the least there were`() throws {
        let gap = try Marks.gap(650, 700, .notRunning, stream: .processes)
        let commands = try Self.commands([10, 640, 900], and: [gap])
        #expect(commands.total == Figure(counting: 3, weakest: .sampled))
        #expect(commands.stretches.prefix(4).map(\.count) == [
            .known(1), .known(0), .unknown(.notReported), .known(1),
        ])
        let connections = try Marks.gap(650, 700, .notRunning)
        #expect(try Self.commands([10, 640, 900], and: [connections]).total == Figure(exactly: 3))
    }

    /// A gap whose reason is not known may always have hidden something. Where the looks went on, they counted.
    @Test(arguments: Marks.reasons) func `a gap leaves its stretch short by its reason, also where none is known`(
        reason: Observed<GapReason>
    ) throws {
        let gap = try Marks.gap(650, 700, because: reason, stream: .processes)
        let commands = try Self.commands([10, 640, 900], and: [gap])
        let isShort = Marks.mayHaveMissed(reason) && ![.known(.watchLimited), .known(.lookLimited)].contains(reason)
        #expect(commands.stretches[2].count == (isShort ? .unknown(.notReported) : .known(1)))
    }

    @Test func `what was not read up to now is not known`() throws {
        let behind = try Self.commands([10], read: 2650)
        #expect(behind.total == Figure(counting: 1, weakest: .sampled))
        #expect(behind.stretches.map(\.count.isKnown) == Array(repeating: true, count: 8) + [false, false])
        #expect(try Self.commands([10], read: 2880).total == Figure(exactly: 1))
        let never = try Self.commands([], read: nil)
        #expect(never.stretches.allSatisfy { !$0.count.isKnown } && never.total.said == nil)
    }

    @Test func `a session first seen already running may have run more before`() throws {
        #expect(try Self.commands([10], start: .seenSince(Clock.at(5))).total
            == Figure(counting: 1, weakest: .sampled))
        // Watched since before the day, all of today's were seen.
        #expect(try Self.commands([10], start: .seenSince(Clock.at(-5))).total == Figure(exactly: 1))
    }

    @Test func `a source that tells of no command gives no figure`() throws {
        let commands = try Self.commands([], coverage: .unavailable)
        #expect(commands.total == Figure(notKnown: .notCovered))
        #expect(commands.stretches.allSatisfy { $0.count == .unknown(.notCovered) })
    }
}
