// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A random stream of grouping inputs that keeps the stream contract (architecture §16.2), in calls of one moment
/// each, made entirely from a seed: identifiers too, so that a seed gives the same stream every time.
///
/// It has three subjects (two sessions of one actor, and an app), twelve destinations (one service by three hosts and
/// by none, another service by the same host, two bound hosts, one address by both reasons, its IPv4-mapped form and
/// another address with a claim, and two ports of this Mac), eight tools (two of them the same text in other bytes),
/// three holds, small limits so that every limit is reached, connections reported late, lines made stricter, holds
/// ending and starting again, gaps, watermarks that have not read the connection stream, and gaps of the process
/// stream.
struct GeneratedStream {
    let seed: UInt64
    let configuration: BurstGrouper.Configuration
    let calls: [[BurstGrouper.Input]]
    let gaps: [ObservationGap]

    /// An open connection and the facts it keeps between its records.
    struct Live {
        let id: ConnectionID
        let subject: Int
        let destination: Destination
        let tool: ConnectionActivity.Tool
        let firstSeen: Double
        let isStart: Bool
        let contact: ConnectionActivity.FirstContact
        let interval: Duration?
        let blind: Bool
        var verdict: Verdict?
        var reason: ReasonCode?
        var hold: HoldFacts?
    }

    init(seed: UInt64) throws {
        var random = SplitMix(seed: seed)
        self.seed = seed
        configuration = BurstGrouper.Configuration(
            quiet: .seconds([2, 5, 10, 20].randomElement(using: &random) ?? 5),
            span: .seconds([10, 30, 60, 120].randomElement(using: &random) ?? 30),
            openBurstsPerSubjectAndClass: Int.random(in: 1 ... 4, using: &random),
            openBursts: Int.random(in: 2 ... 8, using: &random),
            tools: Int.random(in: 1 ... 3, using: &random),
            hosts: Int.random(in: 1 ... 3, using: &random),
            talkingAllowance: .seconds([0, 1, 3].randomElement(using: &random) ?? 1)
        )
        var maker = try Maker(random: random)
        calls = try maker.calls(moments: Int.random(in: 20 ... 60, using: &maker.random))
        gaps = maker.gaps
    }
}

extension GeneratedStream {
    /// What the stream is made of, and the stream as it is made.
    struct Maker {
        var random: SplitMix
        let subjects: [[Subject]]
        let destinations: [Destination]
        let tools: [ConnectionActivity.Tool]
        let holds: [HoldID]
        var live: [Live] = []
        var gaps: [ObservationGap] = []
        var time = 0.0

        init(random seeded: SplitMix) throws {
            var random = seeded
            let actor = ActorID(rawValue: Self.uuid(&random))
            let app = ActorID(rawValue: Self.uuid(&random))
            let first = SessionID(rawValue: Self.uuid(&random))
            let second = SessionID(rawValue: Self.uuid(&random))
            holds = (0 ..< 3).map { _ in HoldID(rawValue: Self.uuid(&random)) }
            self.random = random
            func bot(_ session: SessionID, running: Observed<Bool>) throws -> Subject {
                try Subject(
                    id: actor,
                    session: session,
                    kind: .bot,
                    name: .observed(ObservedString("bot-a")),
                    basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: running)
                )
            }
            subjects = try [
                [bot(first, running: .known(true)), bot(first, running: .known(false))],
                [bot(second, running: .unknown(.notReported))],
                [Subject(
                    id: app,
                    session: nil,
                    kind: .app,
                    name: .observed(ObservedString("app-a")),
                    basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
                )],
            ]
            destinations = try Self.destinations()
            tools = [.subjectItself, .notKnown(.notCovered), .notKnown(.notReported)]
                + ["npm", "npx", "\u{E9}", "e\u{301}", "curl"].map { .named(ObservedString($0)) }
        }

        /// One service by three hosts and by none, another service by the same host, two bound hosts (one with a
        /// claim), one address by both reasons and in its IPv4-mapped form, another address with a claim, and two
        /// ports of this Mac.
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
            for _ in 0 ..< moments {
                var call = try updates()
                for _ in 0 ..< Int.random(in: 0 ... 3, using: &random) {
                    try call.append(.connection(newConnection()))
                }
                if chance(6, &random) {
                    let gap = try #require(ObservationGap(
                        from: Clock.at(time),
                        to: Clock.at(time + Double(Int.random(in: 0 ... 20, using: &random))),
                        reason: GapReason.allCases.randomElement(using: &random) ?? .fellBehind
                    ))
                    gaps.append(gap)
                    call.append(.gap(StreamGap(stream: .connections, gap: gap)))
                    time = gap.to.timeIntervalSince(Clock.start)
                }
                if chance(5, &random), let gap = ObservationGap(
                    from: Clock.at(max(0, time - 30)), to: Clock.at(time), reason: .notRunning
                ) {
                    call.append(.gap(StreamGap(stream: .processes, gap: gap)))
                }
                if chance(50, &random) {
                    let read: Observed<Date> = chance(10, &random) ? .unknown(.notReported) : .known(Clock.at(time))
                    call.append(.watermark(Watermark(
                        connections: read,
                        processes: .known(Clock.at(time)),
                        now: Clock.at(time)
                    )))
                }
                calls.append(call)
                time += [0.5, 1, 2, 3, 5, 8, 13, 30].randomElement(using: &random) ?? 1
            }
            return calls
        }
    }
}
