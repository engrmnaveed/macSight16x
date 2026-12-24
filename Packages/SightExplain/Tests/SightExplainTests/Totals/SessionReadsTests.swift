// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Which sensitive files a session's page has, and how many it says there were.
struct SessionReadsTests {
    static func read(_ time: Double, by subject: Subject? = nil) throws -> SensitiveRead {
        try SensitiveRead(subject: subject ?? Sessions.claudeCode(), thing: .sshKey, time: Clock.at(time))
    }

    static func reads(
        _ all: [SensitiveRead],
        coverage: Coverage = .exact,
        start: AgentRun.Start = .began(Clock.at(0))
    ) throws -> SessionReads {
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: start))
        let day = Ledgers.day([Marks.watermark(3000)], scope: scope, at: 3000)
        return SessionReads(all, coverage: coverage, of: day)
    }

    @Test func `the reads are in time order, and each is counted once`() throws {
        let reads = try Self.reads([Self.read(900), Self.read(0), Self.read(3000)])
        #expect(reads.reads.map(\.time) == [0, 900, 3000].map(Clock.at))
        #expect(reads.total == Figure(exactly: 3))
        #expect(try Self.reads([]).total == Figure(exactly: 0))
    }

    /// The ledger counts from the day's start, and nobody else's read is this session's.
    @Test func `a read from before the day, from after now or by another is left out`() throws {
        let app = try Actors.app("app-a")
        let reads = try Self.reads(
            [Self.read(-10), Self.read(10), Self.read(3001), Self.read(20, by: app)], start: .began(Clock.at(-500))
        )
        #expect(reads.reads.map(\.time) == [Clock.at(10)])
        #expect(reads.total == Figure(exactly: 1))
    }

    @Test func `where one can have been missed they are the least there were`() throws {
        let least = Figure(counting: 1, weakest: .sampled)
        #expect(try Self.reads([Self.read(10)], coverage: .sampled).total == least)
        #expect(try Self.reads([Self.read(10)], start: .seenSince(Clock.at(5))).total == least)
        // Watched since before the day, all of today's were seen.
        #expect(try Self.reads([Self.read(10)], start: .seenSince(Clock.at(-5))).total == Figure(exactly: 1))
    }
}
