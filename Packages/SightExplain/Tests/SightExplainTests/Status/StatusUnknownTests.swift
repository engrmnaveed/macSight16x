// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightVitals
import Testing

/// "All quiet." is never said on what is not known (hard rule 12): each fact it rests on, and each way the streams can
/// fall short of now, in turn; what is known is still said; and "All quiet." still stands when all of it is known.
struct StatusUnknownTests {
    /// What "All quiet." rests on, one thing not known at a time.
    enum NotKnown: String, CaseIterable, Sendable {
        /// Whether agents are paused.
        case paused
        /// How many things wait in review (a store that could not be read).
        case review
        /// The load (a sampler with no reading).
        case load
        /// A gap of the connection stream that has not ended.
        case connectionsGap
        /// A gap of the process stream that has not ended.
        case processesGap
        /// A gap that ends at this very moment: nothing has been observed after it yet.
        case gapEndingNow
        /// The connection stream read only up to a second before now.
        case connectionsBehind
        /// The process stream read only up to a second before now.
        case processesBehind
        /// The connection stream not read at all.
        case connectionsUnread
        /// The process stream not read at all.
        case processesUnread

        /// A gap that has not ended, or none.
        func gaps() throws -> [StreamGap] {
            let stream: StreamKind
            let span: ClosedRange<Date>
            switch self {
            case .connectionsGap: (stream, span) = (.connections, SampleTime.at(10, 0) ... SampleTime.at(10, 5))
            case .processesGap: (stream, span) = (.processes, SampleTime.at(10, 1) ... SampleTime.at(10, 3))
            case .gapEndingNow: (stream, span) = (.connections, SampleTime.at(10, 0) ... Status.now)
            default: return []
            }
            return try [StreamGap(
                stream: stream,
                gap: StatusUnknownTests.gap(from: span.lowerBound, to: span.upperBound)
            )]
        }

        /// A stream read short of now, or both read through now.
        var watermark: Watermark {
            let now = Status.now
            let second = now.addingTimeInterval(-1)
            return switch self {
            case .connectionsBehind: Watermark(connections: .known(second), processes: .known(now), now: now)
            case .processesBehind: Watermark(connections: .known(now), processes: .known(second), now: now)
            case .connectionsUnread: Watermark(connections: .unknown(.notReported), processes: .known(now), now: now)
            case .processesUnread: Watermark(connections: .known(now), processes: .unknown(.notCovered), now: now)
            default: Status.watermark()
            }
        }
    }

    static let since = SampleTime.at(9, 40, 7)

    static func gap(from: Date, to: Date) throws -> ObservationGap {
        try #require(ObservationGap(from: from, to: to, reason: .fellBehind))
    }

    /// Calm facts, with 2 agents working and the newest thing worth a look at 09:40, but for what is not known.
    static func facts(
        _ missing: NotKnown?,
        connectivity: NetworkConnectivity? = .connected
    ) throws -> StatusFacts {
        try Status.facts(
            agentsPaused: missing == .paused ? .unknown(.notReported) : .known(false),
            toReview: missing == .review ? .unknown(.notReported) : .known(0),
            busy: missing == .load ? .unknown(.notCovered) : .known(nil),
            agentsWorking: .known(2),
            connectivity: connectivity,
            newestNotable: since,
            gaps: missing?.gaps() ?? [],
            watermark: missing?.watermark ?? Status.watermark()
        )
    }

    @Test(arguments: NotKnown.allCases)
    func `"All quiet." is never said on what is not known`(_ missing: NotKnown) throws {
        let facts = try Self.facts(missing)
        let cannotTell = "Sight can't tell right now if all is quiet."
        #expect(Status.lines(facts, .glance).0 == cannotTell)
        #expect(Status.lines(facts, .glance).1 == "2 agents working.")
        #expect(Status.lines(facts, .window).0 == cannotTell)
        // Never "Nothing new since …" under it: that is calm's own line.
        #expect(Status.lines(facts, .window).1 == "2 agents are working.")
        let offline = try Self.facts(missing, connectivity: .notConnected)
        #expect(Status.lines(offline, .window) == (cannotTell, "This Mac is offline."))
    }

    @Test func `"All quiet." is still said when everything it rests on is known`() throws {
        let quiet = try Self.facts(nil)
        #expect(Status.lines(quiet, .glance) == ("All quiet.", "2 agents working."))
        #expect(Status.lines(quiet, .window) == ("All quiet.", "2 agents are working. Nothing new since 09:40."))
        // Read further than now, and a gap that ended before now, leave it standing; the gap since 09:40 only stops
        // "Nothing new since …".
        let ahead = Watermark(
            connections: .known(SampleTime.at(10, 3)),
            processes: .known(SampleTime.at(10, 3)),
            now: Status.now
        )
        let ended = try StreamGap(
            stream: .connections,
            gap: Self.gap(from: SampleTime.at(9, 50), to: SampleTime.at(10, 1))
        )
        let past = try Status.facts(
            agentsWorking: .known(2),
            newestNotable: Self.since,
            gaps: [ended],
            watermark: ahead
        )
        #expect(Status.lines(past, .window) == ("All quiet.", "2 agents are working."))
        // A high load with no one actor over half of the CPU in use is not "Busy:" (StatusSentence.mostOfTheCPU).
        let spread = try Status.facts(busy: .known(StatusFacts.Busy(
            actor: Status.claudeCode(),
            shareOfCPUInUse: StatusSentence.mostOfTheCPU
        )))
        #expect(Status.lines(spread, .glance).0 == "All quiet.")
    }

    /// A state that is known is said, whatever else is not: the status says what is true.
    @Test func `what is known is still said`() throws {
        let claudeCode = try Status.claudeCode()
        let notKnown = Observed<Int>.unknown(.notReported)
        let busy = try StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: 0.9)
        #expect(try Status.lines(Status.facts(toReview: notKnown, busy: .known(busy)), .glance).0
            == "Busy: Claude Code is using most of the CPU.")
        #expect(try Status.lines(Status.facts(agentsPaused: .unknown(.notReported), toReview: .known(3)), .glance).0
            == "3 things to review when you have a minute.")
        #expect(try Status.lines(Status.facts(toReview: notKnown, busy: .unknown(.notCovered)), .glance).0
            == "Sight can't tell right now if all is quiet.")
        let held = try Status.facts(
            holds: StatusFacts.Holds(count: 1, first: claudeCode),
            agentsPaused: .unknown(.notReported),
            toReview: notKnown,
            busy: .unknown(.notCovered),
            watermark: Watermark(connections: .unknown(.notReported), processes: .known(Status.now), now: Status.now)
        )
        #expect(Status.lines(held, .glance).0 == "One thing needs you now.")
    }
}
