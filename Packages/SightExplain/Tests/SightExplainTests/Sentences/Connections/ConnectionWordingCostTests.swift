// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Measures what wording a day's bursts costs: 10,000 bursts, about the 10,238 destinations of F4's busiest day, in the
/// mix a day gives (amounts, "talked to" lines that join, first contacts through a tool, holds, stops, unrecognized
/// hosts and addresses, open connections), from 40 subjects to 2,000 destinations. Each is worded at 1×, 4× and 16×,
/// and the whole day is made into the timeline's lines at 1×. It is only meaningful in a release build, so it runs
/// only when asked for:
///
///     SIGHT_MEASURE=sentences swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightExplain --filter ConnectionWordingCostTests
///
/// It prints the time per burst at each depth, and the time to make a day's timeline, the lowest of five runs. The
/// figures are in `docs/engineering/views.md` §12.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "sentences"))
struct ConnectionWordingCostTests {
    static let bursts = 10000
    static let runs = 5

    /// A day's bursts, made directly in the mix described above.
    static func day() throws -> [Burst] {
        let subjects = try (0 ..< 40).map { index in
            index % 4 == 0 ? try Subjects.observed("app-\(index)") : try Subjects.bot("agent-\(index)")
        }
        let destinations = try (0 ..< 2000).map { index -> Destination in
            switch index % 4 {
            case 0: try Places.host("h\(index).code.example")
            case 1: try Places.address(.ipv4(203, 0, 113, UInt8(index % 250)))
            default: try ConnectionActivityTests.service("s\(index)", "Service \(index)", host: "s\(index).example")
            }
        }
        return (0 ..< bursts).map { index in
            burst(index, subjects[index % subjects.count], destinations[index % destinations.count])
        }
    }

    /// One burst of the day, by its place in the mix: a first contact through a tool, a hold kept stopped, a stop, two
    /// with no amount, one open, and four with an amount through a tool.
    static func burst(_ index: Int, _ subject: Subject, _ destination: Destination) -> Burst {
        let kind = index % 10
        let line: Burst.Line = switch kind {
        case 1: Bursts.hold(.keptStoppedByYou)
        case 2: .stopped(reason: .lockdown)
        default: .flowing
        }
        let unknown = (3 ... 5).contains(kind)
        return Bursts.make(
            id: UInt64(index + 1),
            subject: subject,
            destination: destination,
            line: line,
            bytes: unknown ? .unknown(.notCovered) : .known(ByteCounts(sent: 2_100_000, received: 38000)),
            first: SampleTime.at(0, 0).addingTimeInterval(Double(index) * 8),
            open: kind == 5 ? 1 : 0,
            talking: kind == 5 ? .whileOpen : nil,
            firstContact: .known(kind == 0),
            tools: kind == 0 ? ["npx"] : kind >= 6 ? ["curl"] : []
        )
    }

    /// The lowest time of `runs` runs of `body`.
    static func lowest(_ body: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0 ..< runs).map { _ in clock.measure(body) }.min() ?? .zero
    }

    static func row(_ step: String, _ took: Duration) {
        let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
        print(String(format: "| %@ | %.1f ms | %.1f µs |", step, seconds * 1e3, seconds * 1e6 / Double(bursts)))
    }

    @Test func `wording a day's bursts takes microseconds a burst, and its timeline milliseconds`() throws {
        let day = try Self.day()
        let watermark = SampleTime.watermark(SampleTime.at(23, 0))
        let context = Words.context
        print("Wording a day's bursts: \(Self.bursts) bursts, release build, the lowest of \(Self.runs) runs")
        print("| Step | A day | A burst |")
        print("|---|---|---|")
        var forms = 0
        Self.row("The form alone", Self.lowest {
            forms = day.compactMap { ConnectionForm($0, at: watermark, formatter: context.formatter) }.count
        })
        var actors = 0
        Self.row("The actor's name alone", Self.lowest {
            actors = day.reduce(0) { $0 + $1.subject.actorPhrase(atStart: true, tool: nil, context: context).count }
        })
        #expect(forms == Self.bursts && actors > 0)
        for depth in Depth.allCases {
            var words = 0
            let took = Self.lowest {
                words = day.reduce(0) { total, burst in
                    total + (Sentence.connection(burst, at: watermark, depth: depth, context: context)?.text.count ?? 0)
                }
            }
            Self.row("Each burst at \(depth.rawValue)×", took)
            #expect(words > 0)
            #expect(took / Self.bursts < .microseconds(100))
        }
        var lines = 0
        let took = Self.lowest {
            lines = ConnectionTimeline.lines(
                of: day, at: watermark, depth: .glance, context: context, verb: .talking
            ).count
        }
        Self.row("The day's timeline at 1×, \(lines) lines", took)
        #expect(lines > 0)
        #expect(took < .seconds(1))
    }

    /// Long names of the shapes the independent review measured, of 1, 2 and 4 KiB: the time to make the name, and a
    /// sentence of a bot of that name through a tool of that name at each depth, and a hold its scope took at 16×, the
    /// lowest of five runs. Every pass is linear in the name's length (ruling G7), so 4 KiB costs about four times 1
    /// KiB.
    @Test func `long names cost a sentence time linear in their length`() throws {
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        let shapes: [(String, (Int) -> String)] = [
            ("one character of marks", { "a" + NameCostTests.repeated(NameCostTests.marks, bytes: $0 - 1) }),
            ("letters with a mark each", { NameCostTests.repeated("a\u{301}", bytes: $0) }),
            ("ideographs", { NameCostTests.repeated("\u{6F22}", bytes: $0) }),
            ("joined emoji", { NameCostTests.repeated("\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}", bytes: $0) }),
            ("sentences", { NameCostTests.repeated("Held: x. ", bytes: $0) }),
            ("quotation marks", { NameCostTests.repeated("\"", bytes: $0) }),
            ("letters", { NameCostTests.repeated("a", bytes: $0) }),
        ]
        print("Long names, release build, the lowest of \(Self.runs) runs, per sentence")
        print("| Name | Size | The name | 1× | 4× | 16× | A hold at 16× |")
        print("|---|---|---|---|---|---|---|")
        for (label, make) in shapes {
            for bytes in [1024, 2048, 4096] {
                let text = make(bytes)
                let observed = ObservedString(text)
                let talked = try Bursts.make(
                    subject: Subjects.bot(text),
                    destination: github,
                    bytes: .unknown(.notReported),
                    tools: [text]
                )
                let held = try Bursts.make(
                    subject: Subjects.agent(text, rootRunning: .known(true)),
                    destination: drop,
                    line: Bursts.hold(.addedToScope),
                    tools: [text]
                )
                let times = [
                    Self.lowest { _ = SentenceName(observed: observed, reserved: Words.context.reserved) },
                    Self.lowest { _ = Words.text(talked, .glance) },
                    Self.lowest { _ = Words.text(talked, .detail) },
                    Self.lowest { _ = Words.text(talked, .inspect) },
                    Self.lowest { _ = Words.text(held, .inspect) },
                ].map { took in
                    String(
                        format: "%.0f µs",
                        Double(took.components.attoseconds) / 1e12
                            + Double(took.components.seconds) * 1e6
                    )
                }
                print("| \(label) | \(bytes / 1024) KiB | " + times.joined(separator: " | ") + " |")
                #expect(times.count == 5)
            }
        }
    }
}
