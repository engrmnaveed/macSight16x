// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Direction is never dropped (the lead's ruling R3 on M2-10): a burst with any connection not known to be opened on
/// this Mac is never worded with a verb that says who reached whom, at any depth and in any state, and takes the
/// neutral words instead.
struct ConnectionDirectionTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    /// Words that say the subject reached out: "contacted", "made first contact", "opened a connection to", "made 3
    /// connections to", "tried to reach", "downloaded", "sent 2.1 MB to", "tried to send data to", "received 4.1 MB
    /// from", "Sent data to", "Received data from".
    static func saysWhoReachedWhom(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let words = ["contact", "opened", "made ", "reach", "download"]
        let patterns = [
            #"\bsen[dt] (data|at least \S+ \S+|\S+ \S+) to\b"#,
            #"\breceived (data|\S+ \S+) from\b"#,
        ]
        return words.contains { lowered.contains($0) }
            || patterns.contains { lowered.range(of: $0, options: .regularExpression) != nil }
    }

    /// Bursts of one agent that acts, with a count of connections and of those not known to be outbound.
    struct Maker {
        let agent: Subject
        let notOutbound: Int
        let connections: Int

        func burst(
            _ destination: Destination,
            line: Burst.Line = .flowing,
            bytes: Observed<ByteCounts> = .unknown(.notReported),
            open: Int = 0,
            talking: Burst.Talking? = nil,
            new: Bool = false,
            tools: [String] = []
        ) -> Burst {
            Bursts.make(
                subject: agent,
                destination: destination,
                line: line,
                connections: connections,
                bytes: bytes,
                lastActivity: SampleTime.at(9, 0, 5),
                open: open,
                talking: talking,
                firstContact: .known(new),
                notOutbound: notOutbound,
                tools: tools
            )
        }
    }

    /// One burst in every form and state a line can take, with the subject an agent that acts.
    static func everyForm(notOutbound: Int, connections: Int = 1) throws -> [Burst] {
        let make = try Maker(
            agent: Subjects.registered("Claude Code"),
            notOutbound: notOutbound,
            connections: connections
        )
        let github = try Destinations.github()
        let npm = try Destinations.npm()
        let drop = try Destinations.drop()
        let amounts = [(2_100_000, 38000), (4000, 4_100_000), (1_200_000, 3_400_000), (0, 0), (120_000, 38_000_000)]
        let flowing = amounts.map { sent, received in
            make.burst(
                sent == 120_000 ? npm : github,
                bytes: .known(ByteCounts(sent: UInt64(sent), received: UInt64(received)))
            )
        }
        let holds = HoldFacts.Outcome.allCases.flatMap { outcome in
            [
                make.burst(drop, line: Bursts.hold(outcome), open: outcome == .waiting ? 1 : 0),
                make.burst(drop, line: Bursts.hold(outcome)),
            ]
        }
        let address = try Places.address(Destinations.codexAddress)
        let reasons: [ReasonCode?] = [.lockdown, .never, nil]
        return flowing + holds + reasons.map { make.burst(address, line: .stopped(reason: $0)) } + [
            make.burst(github, new: true),
            make.burst(github, new: true, tools: ["npx"]),
            make.burst(github),
            make.burst(github, tools: ["npx"]),
            make.burst(github, open: 1, talking: .whileOpen),
            make.burst(github, open: 1, talking: .through(SampleTime.at(9, 0, 6))),
        ]
    }

    @Test(arguments: [1, 3])
    func `a burst with a connection not known to be outbound never says who reached whom`(_ connections: Int) throws {
        for burst in try Self.everyForm(notOutbound: 1, connections: connections) {
            for depth in Depth.allCases {
                let text = try #require(Words.text(burst, depth, at: Self.watermark))
                #expect(!Self.saysWhoReachedWhom(text), "\(depth): \(text)")
            }
        }
    }

    /// The check above would see the words if they were there: the same bursts known to be outbound say who reached
    /// whom in some line.
    @Test func `the check finds the words in the lines of bursts known to be outbound`() throws {
        let texts = try Self.everyForm(notOutbound: 0).flatMap { burst in
            Depth.allCases.compactMap { Words.text(burst, $0, at: Self.watermark) }
        }
        #expect(texts.contains { Self.saysWhoReachedWhom($0) })
        #expect(texts.filter { Self.saysWhoReachedWhom($0) }.count > 20)
    }

    /// The input of the review's B3: OpenClaw accepts connections from 192.168.1.20, the first one new, one stopped by
    /// its scope in Lockdown, one that carried nothing.
    @Test func `inbound connections are worded with the neutral words`() throws {
        let bot = try Subjects.bot("OpenClaw")
        let peer = try Places.address(.ipv4(192, 168, 1, 20))
        let first = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        let nothing = Observed.known(ByteCounts(sent: 0, received: 0))
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                subject: bot, destination: peer, bytes: nothing, firstSeen: 0, end: 1, firstContact: first,
                direction: .known(.inbound)
            )),
            .connection(Flow.record(
                subject: bot, destination: peer, bytes: nothing, firstSeen: 100, end: 101, verdict: .stop,
                reason: .lockdown, direction: .known(.inbound)
            )),
            .connection(Flow.record(
                subject: bot, destination: peer, bytes: nothing, firstSeen: 200, end: 201, direction: .known(.inbound)
            )),
            Marks.watermark(400),
        ])
        let lines = ConnectionTimeline.lines(
            of: bursts,
            at: Marks.watermark(at: 400),
            depth: .glance,
            context: Words.context,
            verb: .talking
        )
        let peerText = "an address on a private network (192.168.1.20)"
        #expect(lines.map(\.sentence.text) == [
            "OpenClaw had a connection with \(peerText). Nothing was sent or received.",
            "Stopped: OpenClaw had a connection with \(peerText). It's outside its scope.",
            "New: OpenClaw talked to \(peerText) for the first time.",
        ])
        let rows = ConnectionTimeline.lines(
            of: bursts,
            at: Marks.watermark(at: 400),
            depth: .detail,
            context: Words.context,
            verb: .talking
        )
        #expect(rows.map(\.sentence.text) == [
            "Had a connection with an address, nothing sent or received",
            "Had a connection with an address outside its scope",
            "Talked to an address for the first time",
        ])
    }

    /// The other half of a loopback pair, which reads "Postgres talked to …", never that it contacted it.
    @Test func `the inbound half of a connection on this Mac does not say it reached out`() throws {
        let postgres = try Subjects.observed("Postgres", kind: .program)
        let new = Bursts.make(
            subject: postgres,
            destination: Places.thisMac(51234),
            bytes: .unknown(.notReported),
            firstContact: .known(true),
            notOutbound: 1
        )
        #expect(Words.text(new) == "New: Postgres talked to a program on this Mac for the first time.")
    }

    @Test func `each neutral form reads in plain words at each depth`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let sent = Bursts.make(subject: agent, destination: github, notOutbound: 1)
        #expect(Words.text(sent) == "Claude Code talked to GitHub and sent 2.1 MB.")
        #expect(Words.text(sent, .detail) == "Talked to GitHub and sent data")
        let both = Bursts.make(
            subject: agent,
            destination: github,
            bytes: .known(ByteCounts(sent: 1_200_000, received: 3_400_000)),
            notOutbound: 1
        )
        #expect(Words.text(both) == "Claude Code talked to GitHub, sent 1.2 MB, and received 3.4 MB.")
        #expect(Words.text(both, .detail) == "Exchanged data with GitHub")
        let download = try Bursts.make(
            subject: agent,
            destination: Destinations.npm(),
            bytes: .known(ByteCounts(sent: 120_000, received: 38_000_000)),
            notOutbound: 1
        )
        #expect(Words.text(download) == "Claude Code talked to npm and received 38 MB.")
        #expect(Words.text(download, .detail) == "Talked to npm and received data")
        let helper = Bursts.make(subject: agent, destination: github, bytes: unknown, notOutbound: 1, tools: ["npx"])
        #expect(Words.text(helper) == "A tool Claude Code ran (npx) talked to GitHub.")
        #expect(Words.text(helper, .detail) == "A tool it ran (npx) talked to GitHub")
        let open = Bursts.make(subject: agent, destination: drop, line: Bursts.hold(.waiting), open: 1, notOutbound: 1)
        #expect(Words.text(open)
            == "Held: Claude Code had a connection with files.drop.example and tried to send 1.2 MB. Waiting for you.")
        #expect(Words.text(open, .detail) == "Tried to send 1.2 MB, waiting for you")
        #expect(Words.text(open, .inspect) == """
        Claude Code had a connection with files.drop.example and tried to send 1.2 MB. \
        Sight held the connection and is waiting for you.
        """)
    }
}
