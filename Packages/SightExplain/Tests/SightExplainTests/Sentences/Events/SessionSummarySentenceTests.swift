// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The session summary (copy guide §3, "Session summary"): the guide's example character for character, then every
/// figure that is not known, not exact or zero new left out, never shown as zero or as a guess.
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
        sent: Figure<UInt64>? = nil,
        received: Figure<UInt64>? = nil,
        commands: Figure<Int>? = nil,
        subject: Subject? = nil
    ) throws -> SessionSummary {
        try SessionSummary(
            subject: subject ?? Subjects.registered("Claude Code"),
            services: services ?? figure(14),
            newServices: new ?? figure(2),
            sent: sent ?? figure(3_400_000),
            received: received ?? figure(61_000_000),
            commands: commands ?? figure(212)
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

    /// A count made under sampled coverage is only a lower bound, and an inferred one may be wrong: neither is shown
    /// as the count. Each of the five figures, under each coverage that is not exact.
    @Test func `a figure that is not exact is left out`() throws {
        #expect(try Self.text(Self.summary(services: Self.figure(14, .sampled), commands: Self.figure(212, .inferred)))
            == "In this session Claude Code sent 3.4 MB and received 61 MB.")
        #expect(try Self.text(Self.summary(services: Self.figure(14, .inferred), commands: Self.figure(212, .sampled)))
            == "In this session Claude Code sent 3.4 MB and received 61 MB.")
        for coverage in [Coverage.sampled, .inferred] {
            #expect(try Self.text(Self.summary(
                sent: Self.figure(3_400_000, coverage),
                received: Self.figure(61_000_000, coverage)
            )) == "In this session Claude Code talked to 14 services (2 new) and ran 212 commands.")
            #expect(try Self.text(Self.summary(sent: Self.figure(3_400_000, coverage)))
                == "In this session Claude Code talked to 14 services (2 new), received 61 MB, and ran 212 commands.")
            #expect(try Self.text(Self.summary(received: Self.figure(61_000_000, coverage)))
                == "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, and ran 212 commands.")
            #expect(try Self.text(Self.summary(new: Self.figure(2, coverage)))
                == Self.text(Self.summary(new: Self.figure(0))))
        }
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
        #expect(try Self.text(Self.summary(services: Self.figure(2, .sampled), new: Self.figure(5)))
            == "In this session Claude Code sent 3.4 MB, received 61 MB, and ran 212 commands.")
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
