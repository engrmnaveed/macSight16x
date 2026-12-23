// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A random stream of grouping inputs, in calls of one moment each, made entirely from a seed: identifiers too, so
/// that a seed gives the same stream every time.
///
/// It keeps the stream contract (architecture §16.2) but for two things a stream may still do: a watermark behind
/// moments already delivered (`hasWatermarkBehind`), and connections reported late, up to a little more than M after
/// they were first seen. It has four subjects (one actor's two sessions, one with two bases; an app; an agent named
/// by two registry entries, by a signature and by a path), fourteen destinations (one service by three hosts and by
/// none, another service by the same host, two bound hosts, one address by both reasons, its IPv4-mapped form and
/// another address with a claim, two ports of this Mac, and what is not kept, a browser's and not known to be one's,
/// whose records give no first contact), eight tools (two of them the same text in other bytes), and two holds for each
/// subject and destination, which is how the policy engine joins connections to a hold (policy-engine §6). Connections
/// change subject or destination while they hold no hold, are held, held again and stopped, holds end, gaps start (one
/// at the very start, some long), ends come after the last sighting, and some watermarks have not read the connection
/// stream. In one stream in four every record counts its bytes, so that sums with none missing are reached. Its limits
/// are small, so that every limit is reached, but one stream in ten has the standard ones.
struct GeneratedStream {
    let seed: UInt64
    let configuration: BurstGrouper.Configuration
    let calls: [[BurstGrouper.Input]]
    let gaps: [ObservationGap]
    let hasWatermarkBehind: Bool

    /// An open connection and the facts it keeps between its records.
    struct Live {
        let id: ConnectionID
        var subject: Int
        var destination: Destination
        let tool: ConnectionActivity.Tool
        let firstSeen: Double
        let isStart: Bool
        /// Its first contact as its records give it. An adapter should repeat the first record's in every later one; a
        /// later record that does not lets the property test check what a move keeps.
        var contact: ConnectionActivity.FirstContact
        let interval: Duration?
        let blind: Bool
        var verdict: Verdict?
        var reason: ReasonCode?
        var hold: HoldFacts?
    }

    init(seed: UInt64) throws {
        var random = SplitMix(seed: seed)
        self.seed = seed
        let span = [10, 30, 60, 120].randomElement(using: &random) ?? 30
        configuration = if Int.random(in: 0 ..< 10, using: &random) == 0 {
            .standard
        } else {
            BurstGrouper.Configuration(
                quiet: .seconds([2, 5, 10, 20].randomElement(using: &random) ?? 5),
                span: .seconds(span),
                openBurstsPerSubjectAndClass: Int.random(in: 1 ... 4, using: &random),
                openBursts: Int.random(in: 2 ... 8, using: &random),
                tools: Int.random(in: 1 ... 3, using: &random),
                hosts: Int.random(in: 1 ... 3, using: &random),
                talkingAllowance: .seconds([0, 1, 3].randomElement(using: &random) ?? 1)
            )
        }
        var maker = try Maker(random: random, span: Int(configuration.span.components.seconds))
        calls = try maker.calls(moments: Int.random(in: 20 ... 60, using: &maker.random))
        gaps = maker.gaps
        hasWatermarkBehind = Self.hasWatermarkBehind(calls)
    }

    /// Whether a call has a watermark that reads the connection stream to before a moment an earlier call delivered.
    static func hasWatermarkBehind(_ calls: [[BurstGrouper.Input]]) -> Bool {
        var delivered: Date?
        for call in calls {
            for input in call {
                if case .watermark = input, let moment = input.moment, let delivered, moment < delivered {
                    return true
                }
            }
            for moment in call.compactMap(\.moment) {
                delivered = max(delivered ?? moment, moment)
            }
        }
        return false
    }
}

extension GeneratedStream {
    /// A subject and a destination, by the keys that a hold is bound to.
    struct Pair: Hashable {
        let subject: Int
        let destination: BurstKey.Destination
    }

    /// What the stream is made of, and the stream as it is made.
    struct Maker {
        var random: SplitMix
        let span: Int
        let subjects: [[Subject]]
        let destinations: [Destination]
        let tools: [ConnectionActivity.Tool]
        var holds: [Pair: [HoldID]] = [:]
        var live: [Live] = []
        var gaps: [ObservationGap] = []
        var time = 0.0
        var watermark: Double?
        /// Whether this stream's watermarks may come behind: one stream in three.
        let behind: Bool
        /// Whether every record of this stream counts its bytes: one stream in four.
        let countsAll: Bool
        /// The subject and destination of the latest new connection, which some late connections take.
        var latest: (subject: Int, destination: Destination)?

        init(random seeded: SplitMix, span: Int) throws {
            var random = seeded
            behind = Int.random(in: 0 ..< 3, using: &random) == 0
            countsAll = Int.random(in: 0 ..< 4, using: &random) == 0
            let actor = ActorID(rawValue: Self.uuid(&random))
            let app = ActorID(rawValue: Self.uuid(&random))
            let agent = ActorID(rawValue: Self.uuid(&random))
            let sessions = (0 ..< 3).map { _ in SessionID(rawValue: Self.uuid(&random)) }
            self.random = random
            self.span = span
            func bot(
                _ session: SessionID,
                _ running: Observed<Bool>,
                _ strength: AttributionStrength
            ) throws -> Subject {
                try Subject(
                    id: actor,
                    session: session,
                    kind: .bot,
                    name: .observed(ObservedString("bot-a")),
                    basis: Subject.Basis(strength: strength, rule: nil, sessionRootRunning: running)
                )
            }
            func registered(_ name: String, _ rule: MatchRule, _ running: Observed<Bool>) throws -> Subject {
                try Subject(
                    id: agent,
                    session: sessions[2],
                    kind: .agent,
                    name: .registered(BundledRegistry.entry(named: name)),
                    basis: Subject.Basis(strength: .observed, rule: rule, sessionRootRunning: running)
                )
            }
            subjects = try [
                [bot(sessions[0], .known(true), .observed), bot(sessions[0], .known(false), .remembered)],
                [bot(sessions[1], .unknown(.notReported), .observed)],
                [Subject(
                    id: app,
                    session: nil,
                    kind: .app,
                    name: .observed(ObservedString("app-a")),
                    basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
                )],
                [
                    registered("Claude Code", .codeSignature, .known(true)),
                    registered("Cursor", .executablePath, .unknown(.notCovered)),
                ],
            ]
            destinations = try Self.destinations()
            tools = [.subjectItself, .notKnown(.notCovered), .notKnown(.notReported)]
                + ["npm", "npx", "\u{E9}", "e\u{301}", "curl"].map { .named(ObservedString($0)) }
        }

        /// One service by three hosts and by none, another service by the same host, two bound hosts (one with a
        /// claim), one address by both reasons and in its IPv4-mapped form, another address with a claim, two ports of
        /// this Mac, and what is not kept.
        static func destinations() throws -> [Destination] {
            let address = InternetAddress.ipv4(203, 0, 113, 1)
            let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_CB00_7101)
            return try [
                Places.service("svc-a", host: "api.a.example"),
                Places.service("svc-a", host: "cdn.a.example"),
                Places.service("svc-a"),
                Places.service("svc-b", host: "api.a.example"),
                Places.host("api.a.example"),
                Places.host("files.drop.example", claim: "api.a.example"),
                Places.address(address, .notReported),
                Places.address(address, .notCovered),
                Places.address(mapped, .notReported),
                Places.address(.ipv4(203, 0, 113, 2), .notReported, claim: "api.a.example"),
                Places.thisMac(5432),
                Destination(
                    naming: .thisMac(name: nil, port: .unknown(.notReported)),
                    claim: nil,
                    category: nil,
                    ownerKnown: false
                ),
                .notKept,
                .ofBrowser,
            ]
        }

        static func uuid(_ random: inout SplitMix) -> UUID {
            let high = random.next()
            let low = random.next()
            let bytes = (0 ..< 16).map { UInt8(truncatingIfNeeded: ($0 < 8 ? high : low) >> (UInt64($0 % 8) * 8)) }
            return UUID(uuid: (
                bytes[0],
                bytes[1],
                bytes[2],
                bytes[3],
                bytes[4],
                bytes[5],
                bytes[6],
                bytes[7],
                bytes[8],
                bytes[9],
                bytes[10],
                bytes[11],
                bytes[12],
                bytes[13],
                bytes[14],
                bytes[15]
            ))
        }

        func chance(_ percent: Int, _ random: inout SplitMix) -> Bool {
            Int.random(in: 0 ..< 100, using: &random) < percent
        }

        mutating func calls(moments: Int) throws -> [[BurstGrouper.Input]] {
            var calls: [[BurstGrouper.Input]] = []
            if chance(8, &random) {
                try calls.append([gap(from: time - 3, to: time)])
            }
            for _ in 0 ..< moments {
                var call = try updates()
                for _ in 0 ..< Int.random(in: 0 ... 3, using: &random) {
                    try call.append(.connection(newConnection()))
                }
                if chance(6, &random) {
                    let length = chance(25, &random) ? Int.random(in: 0 ... 3 * span, using: &random) : 20
                    let end = time + Double(Int.random(in: 0 ... length, using: &random))
                    try call.append(gap(from: time, to: end))
                    time = gaps.last?.to.timeIntervalSince(Clock.start) ?? time
                }
                if chance(5, &random), let gap = ObservationGap(
                    from: Clock.at(max(0, time - 30)), to: Clock.at(time), reason: .notRunning
                ) {
                    call.append(.gap(StreamGap(stream: .processes, gap: gap)))
                }
                if chance(50, &random) {
                    call.append(watermarkInput())
                }
                calls.append(call)
                time += [0.5, 1, 2, 3, 5, 8, 13, 30].randomElement(using: &random) ?? 1
            }
            return calls
        }

        mutating func gap(from: Double, to: Double) throws -> BurstGrouper.Input {
            let gap = try #require(ObservationGap(
                from: Clock.at(from),
                to: Clock.at(to),
                reason: GapReason.allCases.randomElement(using: &random) ?? .fellBehind
            ))
            gaps.append(gap)
            return .gap(StreamGap(stream: .connections, gap: gap))
        }

        /// A watermark at the time now, or in one stream in three, one in ten behind the last one, or now and then one
        /// that has not read the connection stream.
        mutating func watermarkInput() -> BurstGrouper.Input {
            let read: Observed<Date>
            if chance(10, &random) {
                read = .unknown(.notReported)
            } else if behind, let last = watermark, chance(10, &random) {
                read = .known(Clock.at(last - Double(Int.random(in: 0 ... 30, using: &random))))
            } else {
                watermark = time
                read = .known(Clock.at(time))
            }
            return .watermark(Watermark(connections: read, processes: .known(Clock.at(time)), now: Clock.at(time)))
        }
    }
}
