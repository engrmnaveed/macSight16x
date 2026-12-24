// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The session summary (copy guide §3, "Session summary"): the guide's example character for character, then every
/// figure that is not known, worked out from other facts or zero new left out, never shown as zero or as a guess, and
/// a lower bound said as one.
struct SessionSummarySentenceTests {
    static func figure<Value>(_ value: Value, _ coverage: Coverage = .exact) throws -> Figure<Value> {
        try Figure(.known(value), coverage: coverage)
    }

    static func notKnown<Value>(_: Value.Type) throws -> Figure<Value> {
        try Figure(.unknown(.notReported), coverage: .exact)
    }

    static func summary(
        services: Figure<Int>? = nil,
        new: Figure<Int>? = nil,
        addresses: Figure<Int>? = nil,
        sent: Figure<UInt64>? = nil,
        received: Figure<UInt64>? = nil,
        commands: Figure<Int>? = nil,
        subject: Subject? = nil,
        period: SessionSummary.Period = .session
    ) throws -> SessionSummary {
        try SessionSummary(
            subject: subject ?? Subjects.registered("Claude Code"),
            services: services ?? figure(14),
            newServices: new ?? figure(2),
            addresses: addresses ?? figure(0),
            sent: sent ?? figure(3_400_000),
            received: received ?? figure(61_000_000),
            commands: commands ?? figure(212),
            period: period
        )
    }

    static func text(_ summary: SessionSummary, _ depth: Depth = .glance) -> String? {
        Sentence.sessionSummary(summary, depth: depth, context: Words.context)?.text
    }

    @Test func `it is the copy guide's example, character for character, at every depth`() throws {
        let summary = try Self.summary()
        for depth in Depth.allCases {
            #expect(Self.text(summary, depth)
                ==
                "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, "
                + "and ran 212 commands.")
            #expect(try Self.text(summary, depth) == CopyGuide.pattern("Session summary"))
        }
    }

    @Test func `no new service leaves out the count of new ones, never "(0 new)"`() throws {
        let none = try Self.summary(new: Self.figure(0))
        #expect(Self.text(none)
            == "In this session Claude Code talked to 14 services, sent 3.4 MB, received 61 MB, and ran 212 commands.")
        let unknown = try Self.summary(new: Self.notKnown(Int.self))
        #expect(Self.text(unknown) == Self.text(none))
    }

    /// The page's lane says "0 commands", beside the time none ran in. In a sentence of what the agent did it is noise.
    @Test func `no command leaves out the count of commands, never "ran 0 commands"`() throws {
        let none = try Self.figure(0)
        #expect(try Self.text(Self.summary(commands: none))
            == "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, and received 61 MB.")
        #expect(try Self.text(Self.summary(
            services: Self.notKnown(Int.self), sent: Self.notKnown(UInt64.self), received: Self.notKnown(UInt64.self),
            commands: none
        )) == nil)
    }

    @Test func `a figure that is not known is left out, and the rest still read as a list`() throws {
        #expect(try Self.text(Self.summary(sent: Self.notKnown(UInt64.self)))
            == "In this session Claude Code talked to 14 services (2 new), received 61 MB, and ran 212 commands.")
        #expect(try Self.text(Self.summary(
            services: Self.notKnown(Int.self),
            sent: Self.notKnown(UInt64.self),
            received: Self.notKnown(UInt64.self)
        )) == "In this session Claude Code ran 212 commands.")
        #expect(try Self.text(Self.summary(
            received: Self.notKnown(UInt64.self),
            commands: Self.notKnown(Int.self)
        )) == "In this session Claude Code talked to 14 services (2 new) and sent 3.4 MB.")
    }

    /// One worked out from other facts may be wrong either way, so it is not shown as the count, nor as the least.
    @Test func `a figure worked out from other facts is left out`() throws {
        #expect(try Self.text(Self.summary(
            services: Self.figure(14, .inferred),
            commands: Self.figure(212, .inferred)
        )) == "In this session Claude Code sent 3.4 MB and received 61 MB.")
        #expect(try Self.text(Self.summary(
            sent: Self.figure(3_400_000, .inferred),
            received: Self.figure(61_000_000, .inferred)
        )) == "In this session Claude Code talked to 14 services (2 new) and ran 212 commands.")
        #expect(try Self.text(Self.summary(new: Self.figure(2, .inferred)))
            == Self.text(Self.summary(new: Self.figure(0))))
    }

    /// The least there may have been is said as that, each figure for itself, as the Agents list says it.
    @Test func `a lower bound is said with "at least"`() throws {
        #expect(try Self.text(Self.summary(
            services: Self.figure(13, .sampled),
            new: Self.figure(2, .sampled),
            sent: Self.figure(3_400_000, .sampled),
            received: Self.figure(61_000_000, .sampled),
            commands: Self.figure(212, .sampled)
        )) == "In this session Claude Code talked to at least 13 services (at least 2 new), sent at least 3.4 MB, "
            + "received at least 61 MB, and ran at least 212 commands.")
        #expect(try Self.text(Self.summary(services: Self.figure(13, .sampled)))
            == "In this session Claude Code talked to at least 13 services (2 new), sent 3.4 MB, received 61 MB, "
            + "and ran 212 commands.")
        #expect(try Self.text(Self.summary(services: Self.figure(1, .sampled), new: Self.figure(1)))
            == "In this session Claude Code talked to at least 1 service (1 new), sent 3.4 MB, received 61 MB, "
            + "and ran 212 commands.")
    }

    @Test func `a lower bound of zero says nothing, and is left out`() throws {
        #expect(try Self.text(Self.summary(
            services: Self.figure(0, .sampled),
            new: Self.figure(0, .sampled),
            sent: Self.figure(0, .sampled),
            received: Self.figure(0, .sampled)
        )) == "In this session Claude Code ran 212 commands.")
        #expect(try Self.text(Self.summary(new: Self.figure(0, .sampled)))
            == Self.text(Self.summary(new: Self.figure(0))))
    }

    /// "Received 0 bytes" alone would read as if nothing had moved, where what was sent is not known. A zero is said
    /// only beside what is said of the other way.
    @Test func `nothing one way is not said where the other way is not known`() throws {
        func text(_ sent: Figure<UInt64>, _ received: Figure<UInt64>) throws -> String? {
            try Self.text(Self.summary(new: Self.figure(0), sent: sent, received: received))
        }
        let nothing = try Self.figure(UInt64(0))
        let neither = "In this session Claude Code talked to 14 services and ran 212 commands."
        for unsaid in try [
            Self.notKnown(UInt64.self), Self.figure(0, .sampled), Self.figure(900, .inferred),
            Self.figure(UInt64(Int64.max) + 1),
        ] {
            #expect(try text(unsaid, nothing) == neither && text(nothing, unsaid) == neither)
        }
        #expect(try text(nothing, nothing)
            == "In this session Claude Code talked to 14 services, sent 0 bytes, received 0 bytes, "
            + "and ran 212 commands.")
        #expect(try text(Self.figure(900, .sampled), nothing)
            == "In this session Claude Code talked to 14 services, sent at least 900 bytes, received 0 bytes, "
            + "and ran 212 commands.")
        #expect(try Self.text(Self.summary(
            services: Self.notKnown(Int.self), sent: nothing, received: Self.notKnown(UInt64.self),
            commands: Self.notKnown(Int.self)
        )) == nil)
    }

    /// Addresses with no name are no services, so they are counted beside them, as in the list.
    @Test func `addresses with no name are counted apart from the services`() throws {
        func text(_ services: Int, new: Int = 0, _ addresses: Figure<Int>) throws -> String? {
            try Self.text(Self.summary(
                services: Self.figure(services),
                new: Self.figure(new),
                addresses: addresses,
                commands: Self.notKnown(Int.self)
            ))
        }
        #expect(try text(3, new: 1, Self.figure(2))
            == "In this session Claude Code talked to 3 services (1 new) and 2 addresses, sent 3.4 MB, "
            + "and received 61 MB.")
        #expect(try text(3, Self.figure(1, .sampled))
            == "In this session Claude Code talked to 3 services and at least 1 address, sent 3.4 MB, "
            + "and received 61 MB.")
        // Never "0 services", which would claim that none of them is one.
        #expect(try text(0, Self.figure(2))
            == "In this session Claude Code talked to 2 addresses, sent 3.4 MB, and received 61 MB.")
        #expect(try text(0, Self.figure(1))
            == "In this session Claude Code talked to 1 address, sent 3.4 MB, and received 61 MB.")
        #expect(try text(3, Self.figure(0)) == text(3, Self.notKnown(Int.self)))
        #expect(throws: InputRefusal.negativeCount) { try text(3, Self.figure(-1)) }
    }

    /// The figures count from midnight, so the sentence of a session that began before it claims no more. It still says
    /// they are of one session: read alone, "Today Claude Code …" would be all the agent did that day.
    @Test func `figures of today are said of today, and of this session`() throws {
        #expect(try Self.text(Self.summary(period: .today)) == "Today in this session Claude Code talked to "
            + "14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands.")
        let you = try Self.summary(subject: Subjects.bot("You"), period: .today)
        #expect(Self.text(you)?.hasPrefix("Today in this session a program named You talked to") == true)
    }

    @Test func `with no figure known there is no sentence`() throws {
        let summary = try Self.summary(
            services: Self.notKnown(Int.self),
            sent: Self.notKnown(UInt64.self),
            received: Self.notKnown(UInt64.self),
            commands: Self.notKnown(Int.self)
        )
        for depth in Depth.allCases {
            #expect(Self.text(summary, depth) == nil)
        }
    }

    /// Proposals: the guide gives only the plural.
    @Test func `one service and one command are counted in the singular, through the formatter`() throws {
        #expect(try Self.text(Self.summary(
            services: Self.figure(1),
            new: Self.figure(1),
            sent: Self.figure(0),
            received: Self.figure(1_450_000),
            commands: Self.figure(1)
        )) ==
            "In this session Claude Code talked to 1 service (1 new), sent 0 bytes, received 1.5 MB, "
            + "and ran 1 command.")
        #expect(try Self.text(Self.summary(services: Self.figure(1450), commands: Self.figure(10238)))
            ==
            "In this session Claude Code talked to 1,450 services (2 new), sent 3.4 MB, received 61 MB, "
            + "and ran 10,238 commands.")
    }

    /// Both exact, the two counts contradict each other; a lower bound or a guess may lie either side of the other.
    @Test func `more new services than services is refused when both are exact`() throws {
        #expect(throws: InputRefusal.moreNewServicesThanServices) {
            try Self.summary(services: Self.figure(2), new: Self.figure(5))
        }
        #expect(try Self.text(Self.summary(services: Self.figure(2), new: Self.figure(2)))
            == "In this session Claude Code talked to 2 services (2 new), sent 3.4 MB, received 61 MB, "
            + "and ran 212 commands.")
        // Said beside each other the two would still contradict each other, so the new ones are left out.
        #expect(try Self.text(Self.summary(services: Self.figure(2, .sampled), new: Self.figure(5)))
            == "In this session Claude Code talked to at least 2 services, sent 3.4 MB, received 61 MB, "
            + "and ran 212 commands.")
        #expect(try Self.text(Self.summary(services: Self.figure(2), new: Self.figure(5, .sampled)))
            == "In this session Claude Code talked to 2 services, sent 3.4 MB, received 61 MB, and ran 212 commands.")
        #expect(try Self.text(Self.summary(services: Self.notKnown(Int.self), new: Self.figure(5)))
            == "In this session Claude Code sent 3.4 MB, received 61 MB, and ran 212 commands.")
    }

    /// A size above `Int64.max` bytes cannot go through the formatter: it is left out, never wrapped or cut.
    @Test func `a size too large to word is left out`() throws {
        for huge in [UInt64(Int64.max) + 1, .max] {
            #expect(try Self.text(Self.summary(sent: Self.figure(huge)))
                == "In this session Claude Code talked to 14 services (2 new), received 61 MB, and ran 212 commands.")
            #expect(try Self.text(Self.summary(received: Self.figure(huge)))
                == "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, and ran 212 commands.")
        }
        let largest = try #require(Self.text(Self.summary(sent: Self.figure(UInt64(Int64.max)))))
        #expect(largest.contains("sent \(Words.context.formatter.byteSize(Int64.max)),"))
        #expect(!largest.contains(SightFormatter.placeholder))
    }

    @Test func `the session's agent is named as the session's, whether or not its root still runs`() throws {
        let left = try Self.summary(subject: Subjects.registered("Claude Code", rootRunning: .known(false)))
        #expect(Self.text(left)?.hasPrefix("In this session Claude Code talked to") == true)
        let you = try Self.summary(subject: Subjects.bot("You"))
        #expect(Self.text(you)?.hasPrefix("In this session a program named You talked to") == true)
    }
}
