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
        let both = "Sent data to GitHub and received data"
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
                glance: "Claude Code opened a connection to GitHub. Nothing was sent or received.",
                row: "Opened a connection to GitHub, nothing sent or received"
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

    @Test func `a sum past what the formatter shows gives no amount`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .known(ByteCounts(sent: UInt64.max, received: 0))
        )
        #expect(Words.text(burst) == "Claude Code talked to GitHub.")
    }

    // MARK: Holds

    @Test func `a hold with a gap inside never states its amount as complete`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting, gapInside: true),
            open: 1
        )
        #expect(Words.text(burst) == "Held: Claude Code tried to send data to files.drop.example. Waiting for you.")
        #expect(Words.text(burst, .detail) == "Tried to send at least 1.2 MB, waiting for you")
        #expect(Words.text(burst, .inspect)?.contains("tried to send at least 1.2 MB to") == true)
    }

    @Test func `a hold whose connections the grouper could not all follow states no amount`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.keptStoppedByYou),
            untracked: 1
        )
        #expect(Words.text(burst)
            == "Stopped: Claude Code tried to send data to files.drop.example. You kept it stopped.")
        #expect(Words.text(burst, .detail) == "Tried to send data, kept stopped by you")
    }

    @Test func `a hold whose amount is not known tries to send data`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting, attempted: .unknown(.notReported)),
            open: 1
        )
        #expect(Words.text(burst) == "Held: Claude Code tried to send data to files.drop.example. Waiting for you.")
    }

    @Test func `a closed line whose hold still reads as waiting is never worded waiting for you`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting)
        )
        #expect(burst.isClosed)
        #expect(Words.text(burst) == "Held: Claude Code tried to send 1.2 MB to files.drop.example.")
        #expect(Words.text(burst, .detail) == "Tried to send 1.2 MB")
        #expect(Words.text(burst, .inspect)?.hasSuffix("Sight held the connection.") == true)
    }

    @Test func `nothing was sent only when nothing was sent at all, before the hold too`() throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        let line = Bursts.hold(.keptStoppedByYou)
        let before = Observed.known(ByteCounts(sent: 500, received: 0))
        let sentBefore = Bursts.make(subject: agent, destination: drop, line: line, bytes: before)
        #expect(Words.text(sentBefore, .inspect)?.contains("Nothing was sent.") == false)
        // The amount is what the hold stopped, never the bytes that went before it.
        #expect(Words.text(sentBefore)
            == "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped.")
        let unknown = Bursts.make(subject: agent, destination: drop, line: line, bytes: .unknown(.notReported))
        #expect(Words.text(unknown, .inspect)?.contains("Nothing was sent.") == false)
        let none = Bursts.make(
            subject: agent,
            destination: drop,
            line: line,
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        #expect(Words.text(none, .inspect)?.hasSuffix("Nothing was sent.") == true)
    }

    @Test(arguments: [
        (HoldFacts.Outcome.stoppedAtTimeout, "Stopped:"),
        (.allowedOnce, "Held:"),
        (.allowedForSession, "Held:"),
        (.addedToScope, "Held:"),
    ])
    func `the hold's answers each have their words and lead`(_ outcome: HoldFacts.Outcome, _ lead: String) throws {
        let ends: [HoldFacts.Outcome: String] = [
            .stoppedAtTimeout: "No one answered, so it stopped by itself.",
            .allowedOnce: "You allowed it once.",
            .allowedForSession: "You allowed it for this session.",
            .addedToScope: "You added it to its scope.",
        ]
        let burst = try Bursts.make(subject: Self.agent(), destination: Destinations.drop(), line: Bursts.hold(outcome))
        let sentence = Sentence.connection(burst, at: Self.watermark, depth: .glance, context: Words.context)
        #expect(sentence?.lead == lead)
        #expect(try sentence?.body.hasSuffix(#require(ends[outcome])) == true)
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
                context: Words.context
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
            context: Words.context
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
        let lines = ConnectionTimeline.lines(of: [one, two], at: Self.watermark, depth: .glance, context: Words.context)
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.notice == .held })
    }

    // MARK: Gaps

    @Test func `a burst sealed by a gap never says it was quiet or that nothing was new`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            seal: Burst.Seal(reason: .gap(.fellBehind), time: Bursts.start.addingTimeInterval(10))
        )
        for depth in Depth.allCases {
            let text = try #require(Words.text(burst, depth)).lowercased()
            #expect(!text.contains("quiet"))
            #expect(!text.contains("nothing new"))
        }
    }
}
