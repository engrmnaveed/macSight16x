// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The copy guide's sample day (§8): its connections (`SampleDay`), as a store would give them, group into the
/// timeline's lines, as bursts. No words are made here: which words each line takes is pull request D's.
struct SampleDayBurstsTests {
    /// A timeline row: its time in the guide, and the bursts whose first sighting falls in that minute.
    struct Row: Sendable, CustomTestStringConvertible {
        let time: String
        let bursts: Int
        let check: @Sendable ([Burst], SampleDay) -> Void

        var testDescription: String {
            time
        }
    }

    static let timeline = "**Timeline, newest first:**"

    static func minute(_ date: Date) -> String {
        let minutes = Int(date.timeIntervalSince(SampleTime.midnight)) / 60
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static let rows: [Row] = [
        Row(time: "10:01", bursts: 1) { bursts, day in
            #expect(bursts[0].line == .flowing)
            #expect(bursts[0].subject == day.claudeCode)
            #expect(bursts[0].isTalking(at: SampleTime.watermark(SampleTime.now)))
            #expect(bursts[0].firstSighting.isStart == false)
            #expect(bursts[0].bytes == .unknown(.notCovered))
        },
        Row(time: "09:58", bursts: 1) { bursts, day in
            #expect(bursts[0].subject == day.cursor)
            #expect(bursts[0].isClosed)
            #expect(bursts[0].bytes == .known(ByteCounts(sent: 12000, received: 4_100_000)))
        },
        Row(time: "09:40", bursts: 1) { bursts, day in
            #expect(bursts[0].line == .held(Burst.Hold(
                id: day.hold,
                outcome: .keptStoppedByYou,
                attempted: .known(1_200_000),
                gapInside: false
            )))
            #expect(bursts[0].isClosed)
            #expect(bursts[0].firstContact.forMac == .known(true))
            #expect(bursts[0].tools.named.map(\.untrusted) == ["curl"])
        },
        Row(time: "09:31", bursts: 1) { bursts, _ in
            #expect(bursts[0].bytes == .known(ByteCounts(sent: 2_100_000, received: 40000)))
        },
        Row(time: "09:26", bursts: 1) { bursts, _ in
            #expect(bursts[0].firstContact.forActor == .known(true))
            #expect(bursts[0].tools.named.map(\.untrusted) == ["npx"])
        },
        Row(time: "09:14", bursts: 1) { bursts, _ in
            #expect(bursts[0].connections == 41)
            #expect(bursts[0].tools.named.map(\.untrusted) == ["npm"])
            #expect(bursts[0].bytes == .known(ByteCounts(sent: 41000, received: 82000)))
        },
        // Session starts and the read of the credentials are not connections: they have no burst.
        Row(time: "09:12", bursts: 0) { _, _ in },
        Row(time: "08:47", bursts: 0) { _, _ in },
        // The guide's one line names two services. Each is a burst of its own, as every destination is; a line that
        // names both is pull request D's to make, or the lead's to rule on.
        Row(time: "03:10", bursts: 2) { bursts, day in
            #expect(bursts.allSatisfy { $0.subject == day.openClaw && $0.line == .flowing })
            #expect(bursts[0].lastActivity > bursts[1].firstSighting.time)
        },
    ]

    @Test(arguments: rows)
    func `at 10:02 the day's connections are the timeline's lines, as bursts`(_ row: Row) throws {
        _ = try CopyGuide.row(row.time, after: Self.timeline)
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.now).filter { Self.minute($0.firstSighting.time) == row.time }
        #expect(bursts.count == row.bursts)
        if bursts.count == row.bursts {
            row.check(bursts, day)
        }
    }

    @Test func `at 10:02 there is no burst the timeline has no row for`() throws {
        let day = try SampleDay()
        let times = Set(Self.rows.map(\.time))
        let bursts = day.bursts(through: SampleTime.now)
        #expect(bursts.count == 8)
        #expect(bursts.allSatisfy { times.contains(Self.minute($0.firstSighting.time)) })
    }

    @Test func `at 09:40:20 the hold is one line, waiting, and the lines after it are not there yet`() throws {
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.at(9, 40, 20))
        let minutes = bursts.map { Self.minute($0.firstSighting.time) }
        #expect(minutes == ["03:10", "03:10", "09:14", "09:26", "09:31", "09:40"])
        let held = try #require(bursts.first { Self.minute($0.firstSighting.time) == "09:40" })
        #expect(held.line == .held(Burst.Hold(
            id: day.hold,
            outcome: .waiting,
            attempted: .known(1_200_000),
            gapInside: false
        )))
        #expect(held.isTalking(at: SampleTime.watermark(SampleTime.at(9, 40, 20))))
        #expect(!held.isClosed)
    }

    @Test func `section 3's stopped example and Postgres on this Mac are lines of their own`() throws {
        _ = try CopyGuide.pattern("Stopped")
        let codex = try #require(ConnectionActivityTests.samples.first { $0.line.hasPrefix("Stopped: Codex") })
        let postgres = try #require(ConnectionActivityTests.samples.first { $0.line.hasPrefix("Postgres") })
        let bursts = try BurstGrouper.group((codex.build() + postgres.build()).map { .connection($0) })
        // Both are seen at 10:01, so they open in the order of their identifiers.
        #expect(Set(bursts.map(\.line.kind)) == ["stopped (10)", "flowing"])
        #expect(bursts.map(\.hosts.notNamed) == [1, 1])
    }
}

extension SampleTime {
    /// A watermark that has read both streams through a moment of the sample day.
    static func watermark(_ time: Date) -> Watermark {
        Watermark(connections: .known(time), processes: .known(time), now: time)
    }
}
