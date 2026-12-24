// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a connection's sentence says of amounts and holds (hard rule 12, plan part 5, and the points the lead's rulings
/// on M2-10's grouping left for its templates): no amount that is not known and complete, never a zero for an unknown,
/// no answer to a hold that has none, and no line for a burst left empty.
struct ConnectionAmountTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    static func agent(root: Observed<Bool> = .known(true)) throws -> Subject {
        try Subjects.registered("Claude Code", rootRunning: root)
    }

    /// A burst's bytes, and the sentence and row they read as.
    struct Reading: Sendable {
        let bytes: ByteCounts
        let glance: String
        let row: String
    }

    // MARK: Amounts

    @Test func `bytes not known give no amount, at any depth, never a zero`() throws {
        for reason in [UnknownReason.notCovered, .notReported] {
            let burst = try Bursts.make(
                subject: Self.agent(),
                destination: Destinations.github(),
                bytes: .unknown(reason)
            )
            #expect(Words.text(burst) == "Claude Code talked to GitHub.")
            #expect(Words.text(burst, .detail) == "Talked to GitHub")
            #expect(Words.text(burst, .inspect) == "Claude Code talked to GitHub.")
        }
    }

    @Test func `the larger direction names the verb, and both are named when the smaller is a tenth or more`() throws {
        let agent = try Self.agent()
        let github = try Destinations.github()
        let both = "Exchanged data with GitHub"
        let readings = [
            Reading(
                bytes: ByteCounts(sent: 2_100_000, received: 209_999),
                glance: "Claude Code sent 2.1 MB to GitHub.",
                row: "Sent data to GitHub"
            ),
            Reading(
                bytes: ByteCounts(sent: 2_100_000, received: 210_000),
                glance: "Claude Code sent 2.1 MB to GitHub and received 210 KB.",
                row: both
            ),
            Reading(
                bytes: ByteCounts(sent: 4000, received: 4_100_000),
                glance: "Claude Code received 4.1 MB from GitHub.",
                row: "Received data from GitHub"
            ),
            Reading(
                bytes: ByteCounts(sent: 410_000, received: 4_100_000),
                glance: "Claude Code sent 410 KB to GitHub and received 4.1 MB.",
                row: both
            ),
            Reading(
                bytes: ByteCounts(sent: 0, received: 0),
                glance: "Claude Code made a connection to GitHub. Nothing was sent or received.",
                row: "Made a connection to GitHub, nothing sent or received"
            ),
        ]
        for reading in readings {
            let burst = Bursts.make(subject: agent, destination: github, bytes: .known(reading.bytes))
            #expect(Words.text(burst) == reading.glance)
            #expect(Words.text(burst, .detail) == reading.row)
        }
    }

    @Test func `only a package registry that sent more back reads as a download`() throws {
        let agent = try Self.agent()
        let npm = try Destinations.npm()
        let github = try Destinations.github()
        let more = Observed.known(ByteCounts(sent: 120_000, received: 38_000_000))
        let upload = Observed.known(ByteCounts(sent: 5_000_000, received: 20000))
        #expect(Words.text(Bursts.make(subject: agent, destination: npm, bytes: more))
            == "Claude Code downloaded 38 MB from npm.")
        #expect(Words.text(Bursts.make(subject: agent, destination: github, bytes: more))
            == "Claude Code received 38 MB from GitHub.")
        #expect(Words.text(Bursts.make(subject: agent, destination: npm, bytes: upload))
            == "Claude Code sent 5.0 MB to npm.")
    }

    /// The two values ruling R11 names, at their edges: a download needs more than ten times as much back, and both
    /// directions are named once the smaller is a tenth of the larger.
    @Test func `a download needs more than ten times as much back`() throws {
        let agent = try Self.agent()
        let npm = try Destinations.npm()
        #expect(ConnectionForm.downloadRatio == 10)
        #expect(ConnectionForm.smallerDirectionShare == 10)
        #expect(Words.text(Bursts.make(
            subject: agent,
            destination: npm,
            bytes: .known(ByteCounts(sent: 1, received: 10))
        ))
            == "Claude Code sent 1 byte to npm and received 10 bytes.")
        #expect(Words.text(Bursts.make(
            subject: agent,
            destination: npm,
            bytes: .known(ByteCounts(sent: 1, received: 11))
        ))
            == "Claude Code downloaded 11 bytes from npm.")
    }

    @Test func `connections that carried nothing are counted`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            connections: 3,
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        #expect(Words.text(burst) == "Claude Code made 3 connections to GitHub. Nothing was sent or received.")
        #expect(Words.text(burst, .detail) == "Made 3 connections to GitHub, nothing sent or received")
    }

    @Test func `a sum past what the formatter shows gives no amount`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .known(ByteCounts(sent: UInt64.max, received: 0))
        )
        #expect(Words.text(burst) == "Claude Code talked to GitHub.")
    }

    // MARK: Empty lines

    @Test func `a flowing or stopped burst left with no connection has no line, and a held one keeps its answer`(
    ) throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        for line in [Burst.Line.flowing, .stopped(reason: .lockdown)] {
            let empty = Bursts.make(subject: agent, destination: drop, line: line, connections: 0)
            for depth in Depth.allCases {
                #expect(Sentence.connection(empty, at: Self.watermark, depth: depth, context: Words.context) == nil)
            }
            let lines = ConnectionTimeline.lines(
                of: [empty],
                at: Self.watermark,
                depth: .glance,
                context: Words.context,
                verb: .talking
            )
            #expect(lines.isEmpty)
        }
        let held = Bursts.make(
            subject: agent,
            destination: drop,
            line: Bursts.hold(.keptStoppedByYou, attempted: .unknown(.notReported)),
            connections: 0,
            bytes: .unknown(.notReported)
        )
        #expect(Words
            .text(held) == "Stopped: Claude Code tried to send data to files.drop.example. You kept it stopped.")
    }

    @Test func `a flowing connection that is held leaves its burst empty, and the timeline words only the hold`(
    ) throws {
        let app = try Subjects.observed("app-a")
        let drop = try Destinations.drop()
        let id = ConnectionID()
        let hold = HoldFacts(id: HoldID(), attempted: .known(600), outcome: .waiting)
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: app, destination: drop, firstSeen: 0)),
            .connection(Flow.record(
                id, subject: app, destination: drop, firstSeen: 0, lastSeen: 5, verdict: .hold, reason: .scored,
                hold: hold
            )),
            Marks.watermark(6),
        ])
        #expect(bursts.count == 2)
        let lines = ConnectionTimeline.lines(
            of: bursts,
            at: Marks.watermark(at: 6),
            depth: .glance,
            context: Words.context,
            verb: .talking
        )
        #expect(lines
            .map(\.sentence.text) == ["Held: app-a tried to send 600 bytes to files.drop.example. Waiting for you."])
    }

    @Test func `two lines of one hold are each worded`() throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        let line = Burst.Line.held(Burst.Hold(
            id: HoldID(),
            outcome: .waiting,
            attempted: .known(600),
            gapInside: false
        ))
        let one = Bursts.make(id: 1, subject: agent, destination: drop, line: line, open: 1)
        let address = try Places.address(.ipv4(203, 0, 113, 77))
        let two = Bursts.make(id: 2, subject: agent, destination: address, line: line, open: 1)
        let lines = ConnectionTimelineTests.lines([one, two])
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.notice == .held })
    }

    // MARK: Gaps

    /// The lead's ruling on M2-13's inspector: a count is said exactly only where it is the system's own total for
    /// each connection. No record says so of one that was open across a gap, so its line says "at least", and at 1×
    /// no amount, as a hold does.
    @Test func `an amount counted across a gap is at least, and none at 1x`() throws {
        let agent = try Self.agent()
        let github = try Destinations.github()
        let readings = [
            Reading(
                bytes: ByteCounts(sent: 2_100_000, received: 38000),
                glance: "Claude Code sent at least 2.1 MB to GitHub.",
                row: "Sent data to GitHub"
            ),
            Reading(
                bytes: ByteCounts(sent: 4000, received: 4_100_000),
                glance: "Claude Code received at least 4.1 MB from GitHub.",
                row: "Received data from GitHub"
            ),
            Reading(
                bytes: ByteCounts(sent: 410_000, received: 4_100_000),
                glance: "Claude Code sent at least 410 KB to GitHub and received at least 4.1 MB.",
                row: "Exchanged data with GitHub"
            ),
            // At least nothing is no amount, and never "nothing was sent".
            Reading(
                bytes: ByteCounts(sent: 0, received: 0),
                glance: "Claude Code talked to GitHub.",
                row: "Talked to GitHub"
            ),
        ]
        for reading in readings {
            let burst = Bursts.make(
                subject: agent, destination: github, connections: 2, bytes: .known(reading.bytes), acrossGap: 1
            )
            #expect(Words.text(burst, .inspect) == reading.glance)
            #expect(Words.text(burst, .detail) == reading.row)
            #expect(Words.text(burst) == "Claude Code talked to GitHub.")
        }
        let download = try Bursts.make(
            subject: agent,
            destination: Destinations.npm(),
            bytes: .known(ByteCounts(sent: 120_000, received: 38_000_000)),
            acrossGap: 1
        )
        #expect(Words.text(download, .inspect) == "Claude Code downloaded at least 38 MB from npm.")
        #expect(Words.text(download, .detail) == "Downloaded at least 38 MB · 1 connection")
    }

    /// What a hold's connections sent is counted from before the hold, so a gap before it is enough: the hold itself,
    /// which no gap fell inside, still says how much was tried.
    @Test func `nothing was sent is not said of a hold whose connection was open across a gap`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.keptStoppedByYou),
            bytes: .known(ByteCounts(sent: 0, received: 0)),
            acrossGap: 1
        )
        #expect(Words.text(burst, .inspect) == "Claude Code tried to send 1.2 MB to files.drop.example. "
            + "Sight held the connection and you kept it stopped.")
    }

    @Test(arguments: Marks.reasons)
    func `a burst sealed by a gap never says it was quiet or that nothing was new`(
        _ reason: Observed<GapReason>
    ) throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            seal: Burst.Seal(reason: .gap(reason), time: Bursts.start.addingTimeInterval(10))
        )
        for depth in Depth.allCases {
            let text = try #require(Words.text(burst, depth)).lowercased()
            #expect(!text.contains("quiet"))
            #expect(!text.contains("nothing new"))
        }
    }
}
