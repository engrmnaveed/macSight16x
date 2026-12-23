// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The Sent cell of a held upload: "0 of 1.2 MB" where nothing left, how much it tried to send is known, and the hold
/// waits or ended in a stop. Everywhere else the cell is the plain count, so it never says that an upload was kept
/// back when some of it left, when it was let through, or when Sight does not know.
struct AmountCellHeldTests {
    /// How a hold stands, and whether the cell may say what it kept back.
    struct Standing: Sendable, CustomTestStringConvertible {
        let outcome: HoldFacts.Outcome
        /// Whether the line, whose connections are over, is sealed too. A hold that still reads as waiting then has no
        /// answer Sight knows.
        var isSealed = true
        let keptBack: Bool

        var testDescription: String {
            "\(outcome), \(isSealed ? "sealed" : "not sealed yet")"
        }
    }

    static let standings: [Standing] = [
        Standing(outcome: .waiting, isSealed: false, keptBack: true),
        Standing(outcome: .keptStoppedByYou, keptBack: true),
        Standing(outcome: .keptStoppedByYou, isSealed: false, keptBack: true),
        Standing(outcome: .stoppedAtTimeout, keptBack: true),
        Standing(outcome: .waiting, keptBack: false),
        Standing(outcome: .allowedOnce, keptBack: false),
        Standing(outcome: .allowedOnce, isSealed: false, keptBack: false),
        Standing(outcome: .allowedForSession, keptBack: false),
        Standing(outcome: .addedToScope, keptBack: false),
    ]

    /// What was counted as sent, and the plain count's cell.
    struct Count: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let sent: Observed<UInt64>
        var gapInside = false
        var acrossGap = 0
        let text: String
        let bytes: UInt64?

        /// Whether it is known that nothing left.
        var isNothing: Bool {
            bytes == 0
        }
    }

    static let counts: [Count] = [
        Count(testDescription: "nothing", sent: .known(0), text: "0 bytes", bytes: 0),
        Count(testDescription: "some of it", sent: .known(4000), text: "4.0 KB", bytes: 4000),
        Count(testDescription: "one byte", sent: .known(1), text: "1 byte", bytes: 1),
        Count(testDescription: "all of it", sent: .known(1_200_000), text: "1.2 MB", bytes: 1_200_000),
        Count(
            testDescription: "nothing, a gap inside the hold",
            sent: .known(0), gapInside: true, text: "Not known", bytes: nil
        ),
        Count(
            testDescription: "nothing, a gap in the connection's life",
            sent: .known(0), acrossGap: 1, text: "Not known", bytes: nil
        ),
        Count(
            testDescription: "some of it, a gap inside the hold",
            sent: .known(4000), gapInside: true, text: "At least 4.0 KB", bytes: 4000
        ),
        Count(testDescription: "not counted", sent: .unknown(.notCovered), text: "Not known", bytes: nil),
    ]

    /// How much the hold's connections tried to send, and the cell where nothing of it left.
    struct Tried: Sendable, CustomTestStringConvertible {
        let attempted: Observed<UInt64>
        let keptBack: String?

        var testDescription: String {
            "\(attempted)"
        }
    }

    static let tried: [Tried] = [
        Tried(attempted: .known(1_200_000), keptBack: "0 of 1.2 MB"),
        Tried(attempted: .known(999_000), keptBack: "0 of 999 KB"),
        Tried(attempted: .known(1), keptBack: "0 of 1 byte"),
        // Nothing tried, or an amount Sight does not know or cannot show, is not an upload that was kept back.
        Tried(attempted: .known(0), keptBack: nil),
        Tried(attempted: .unknown(.notReported), keptBack: nil),
        Tried(attempted: .known(.max), keptBack: nil),
    ]

    static func burst(
        _ standing: Standing,
        _ count: Count,
        _ tried: Tried,
        connections: Int = 1,
        untracked: Int = 0,
        open: Int = 0
    ) throws -> Burst {
        try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: Destinations.drop(),
            line: Bursts.hold(standing.outcome, attempted: tried.attempted, gapInside: count.gapInside),
            connections: connections,
            untracked: untracked,
            bytes: count.sent.map { ByteCounts(sent: $0, received: 0) },
            acrossGap: count.acrossGap,
            open: open,
            unsealed: !standing.isSealed
        )
    }

    @Test func `the table has every outcome of a hold`() {
        #expect(Set(Self.standings.map(\.outcome)) == Set(HoldFacts.Outcome.allCases))
    }

    @Test(arguments: standings, counts)
    func `a held upload's cell says how much was kept back only where nothing left and it was not let through`(
        _ standing: Standing,
        _ count: Count
    ) throws {
        let formatter = Words.context.formatter
        for tried in Self.tried {
            let burst = try Self.burst(standing, count, tried)
            let row = try ConnectionRowTests.row(burst)
            let keptBack = standing.keptBack && count.isNothing ? tried.keptBack : nil
            #expect(row.sent.text == keptBack ?? count.text, "\(tried)")
            // What was sent is the same fact in either form, so a table sorts and colors the two alike.
            let plain = AmountCell.sentCount(burst, formatter: formatter)
            #expect(plain.text == count.text, "\(tried)")
            #expect(plain.bytes == count.bytes, "\(tried)")
            #expect(row.sent.bytes == count.bytes, "\(tried)")
            #expect(row.sent.kind == plain.kind, "\(tried)")
            #expect(row.received == .received(burst, formatter: formatter), "\(tried)")
            #expect(!row.received.text.contains(" of "), "\(tried)")
        }
    }

    /// "Not known yet" is for a count still to come, and a hold does not change that: while a held connection is open,
    /// nobody has said that its count is final.
    @Test(arguments: standings)
    func `a count still to come is not known yet, however the hold stands`(_ standing: Standing) throws {
        let count = Count(testDescription: "", sent: .unknown(.notReported), text: "Not known yet", bytes: nil)
        let row = try ConnectionRowTests.row(Self.burst(standing, count, Self.tried[0], open: 1))
        #expect(row.sent.text == count.text && row.sent.kind == .notKnownYet)
    }

    /// A line with a connection the grouper could not follow may count one twice, and a line whose connections all left
    /// it has nothing to count: neither has an amount that was tried, as the sentence says too.
    @Test func `a line whose connections were not all followed, or all left it, has the plain count`() throws {
        let stopped = Standing(outcome: .keptStoppedByYou, keptBack: true)
        for (connections, untracked) in [(2, 1), (0, 0)] {
            let row = try ConnectionRowTests.row(
                Self.burst(stopped, Self.counts[0], Self.tried[0], connections: connections, untracked: untracked)
            )
            #expect(row.sent.text == "0 bytes")
        }
    }

    @Test func `a line that nothing held has the plain count`() throws {
        let agent = try Subjects.registered("Claude Code")
        for line in [Burst.Line.flowing, .stopped(reason: .lockdown)] {
            let burst = try Bursts.make(
                subject: agent,
                destination: Destinations.drop(),
                line: line,
                bytes: .known(ByteCounts(sent: 0, received: 0))
            )
            #expect(try ConnectionRowTests.row(burst).sent.text == "0 bytes")
        }
    }
}
