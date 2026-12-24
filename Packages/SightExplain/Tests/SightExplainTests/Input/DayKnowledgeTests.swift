// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a session's day can know: by its sources, for a session with any connection or none, and never less than its
/// own connections show.
struct DayKnowledgeTests {
    static let sampling = ProviderCapabilities.sampling.coverage

    static func address() throws -> Record {
        try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 0)
    }

    static func knowledge(
        _ records: [Record],
        _ sources: ConnectionCoverage?,
        decide: Bool = false
    ) throws -> DayKnowledge {
        try DayKnowledge(Sessions.day(records), sources: sources, decide: decide)
    }

    @Test func `a day only looked at can know none of the three, with a connection or without`() throws {
        #expect(try Self.knowledge([Self.address()], Self.sampling) == .looks)
        #expect(try Self.knowledge([], Self.sampling) == .looks)
        #expect(try Self.knowledge([], nil) == .looks)
    }

    /// Looked at until noon, and told of exactly since: the session's own connections are all of the morning.
    @Test func `one source that can know is enough, whatever the session's connections were seen by`() throws {
        #expect(try Self.knowledge([Self.address()], Record.coverage(), decide: true) == .everything)
        #expect(try Self.knowledge([], Record.coverage(), decide: true) == .everything)
    }

    @Test func `each of the three goes by its own source`() throws {
        let names = Record.coverage(existence: .sampled, names: .sampled, bytes: .unavailable)
        #expect(try Self.knowledge([Self.address()], names)
            == DayKnowledge(names: true, amounts: false, decisions: false))
        let amounts = Record.coverage(existence: .sampled, names: .unavailable, bytes: .inferred)
        #expect(try Self.knowledge([Self.address()], amounts)
            == DayKnowledge(names: false, amounts: true, decisions: false))
        #expect(try Self.knowledge([Self.address()], Self.sampling, decide: true)
            == DayKnowledge(names: false, amounts: false, decisions: true))
    }

    /// The sources given are those of now, and the morning's filter is gone: what it named, counted and stopped is
    /// still on the page.
    @Test func `what a connection of the day shows was known is known, whatever is said of the sources`() throws {
        let service = try Sessions.service("GitHub")
        #expect(try Self.knowledge([Self.address(), service], Self.sampling) == .everything)
        let undecided = service.with {
            $0.verdict = nil
            $0.reason = nil
        }
        #expect(try Self.knowledge([undecided], Self.sampling)
            == DayKnowledge(names: true, amounts: true, decisions: false))
        // One of a place's connections stopped, among others that nothing decided on.
        let stopped = try Self.address().with {
            $0.verdict = .stop
            $0.reason = .never
        }
        #expect(try Self.knowledge([Self.address(), Self.address(), stopped], Self.sampling)
            == DayKnowledge(names: false, amounts: false, decisions: true))
        // One that was held, whose answer is still to come.
        let held = try Self.address().with {
            $0.verdict = nil
            $0.reason = nil
            $0.hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .waiting)
        }
        #expect(try Self.knowledge([Self.address(), held], Self.sampling)
            == DayKnowledge(names: false, amounts: false, decisions: true))
    }
}
