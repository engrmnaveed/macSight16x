// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Who and where in a connection's sentence: the guide's one naming rule, a name only the program gave kept a claim
/// (ruling L7), no agent said to act where its session may have ended (actors-and-agents §2), macOS named only on
/// observed ground, the helper form only where one tool an agent ran made every connection, and talking only while a
/// connection is seen.
struct ConnectionNameTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    static func agent(root: Observed<Bool> = .known(true)) throws -> Subject {
        try Subjects.registered("Claude Code", rootRunning: root)
    }

    /// A destination, and how a sentence and a row name it.
    struct Naming: Sendable {
        let destination: Destination
        let glance: String
        let row: String
    }

    // MARK: Where

    @Test func `a name only the program gave is never where a connection went, in any class of line`() throws {
        let agent = try Self.agent()
        let address = try Places.address(.ipv4(203, 0, 113, 5), claim: "api.anthropic.com")
        let lines: [Burst.Line] = [.flowing, Bursts.hold(.waiting), .stopped(reason: .lockdown)]
        for line in lines {
            let burst = Bursts.make(subject: agent, destination: address, line: line, open: 1)
            for depth in [Depth.glance, .detail] {
                let text = try #require(Words.text(burst, depth))
                #expect(!text.contains("anthropic"), "\(depth)")
            }
            let inspect = try #require(Words.text(burst, .inspect))
            #expect(inspect.contains("(203.0.113.5)"))
            #expect(inspect
                .hasSuffix("Its first connection sent the name api.anthropic.com, which Sight can't confirm."))
        }
    }

    @Test func `a name sent beside Encrypted Client Hello may stand in for a hidden one`() throws {
        let claim = try Destination.ClaimedName(
            host: DestinationTests.host("cover.example"),
            source: .tlsClientHello,
            mayBeCover: true
        )
        let address = Destination(
            naming: .address(.ipv4(203, 0, 113, 5), nameUnknown: .notReported),
            claim: claim,
            category: nil,
            ownerKnown: false
        )
        let burst = try Bursts.make(subject: Self.agent(), destination: address, bytes: .unknown(.notReported))
        #expect(Words.text(burst, .inspect) == """
        Claude Code talked to an address Sight doesn't recognize (203.0.113.5). Its first connection sent the name \
        cover.example with Encrypted Client Hello, so it may stand in for the real one.
        """)
    }

    @Test func `where a connection went reads by the guide's one naming rule`() throws {
        let agent = try Self.agent()
        let postgres = Destination(
            naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
            claim: nil,
            category: nil,
            ownerKnown: false
        )
        let documentation = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 1)
        let namings = try [
            Naming(destination: Destinations.github(), glance: "GitHub", row: "GitHub"),
            Naming(destination: Destinations.drop(), glance: "files.drop.example", row: "files.drop.example"),
            Naming(
                destination: Places.host("intranet"),
                glance: "an address Sight doesn't recognize (intranet)",
                row: "an address"
            ),
            Naming(
                destination: Places.host("github.io"),
                glance: "an address Sight doesn't recognize (github.io)",
                row: "an address"
            ),
            Naming(
                destination: Places.address(Destinations.codexAddress),
                glance: "an address Sight doesn't recognize (203.0.113.42)",
                row: "an address"
            ),
            Naming(
                destination: Places.address(.ipv4(198, 51, 100, 10), .notCovered),
                glance: "an address Sight can't name yet (198.51.100.10)",
                row: "an address"
            ),
            Naming(
                destination: Places.address(documentation),
                glance: "an address Sight doesn't recognize (2001:db8::1)",
                row: "an address"
            ),
            Naming(destination: Places.thisMac(5432), glance: "a program on this Mac", row: "a program on this Mac"),
            Naming(destination: postgres, glance: "Postgres on this Mac", row: "Postgres on this Mac"),
        ]
        for naming in namings {
            let burst = Bursts.make(subject: agent, destination: naming.destination, bytes: .unknown(.notReported))
            #expect(Words.text(burst) == "Claude Code talked to \(naming.glance).")
            #expect(Words.text(burst, .detail) == "Talked to \(naming.row)")
        }
    }

    // MARK: Who

    @Test(arguments: [
        (Observed<Bool>.known(false), "A program left over from Claude Code's session (curl) sent 2.1 MB to GitHub."),
        (.unknown(.notCovered), "A program from Claude Code's session (curl) sent 2.1 MB to GitHub."),
        (.unknown(.notReported), "A program from Claude Code's session (curl) sent 2.1 MB to GitHub."),
    ])
    func `an agent whose session may have ended is never said to act`(_ root: Observed<Bool>, _ text: String) throws {
        let github = try Destinations.github()
        let burst = try Bursts.make(subject: Self.agent(root: root), destination: github, tools: ["curl"])
        #expect(Words.text(burst) == text)
        #expect(Words.text(burst, .inspect) == text)
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let helper = try Bursts.make(
            subject: Self.agent(root: root),
            destination: github,
            bytes: unknown,
            tools: ["curl"]
        )
        #expect(Words.text(helper)?.hasPrefix("A tool") == false)
        #expect(Words.text(helper, .detail) == "Talked to GitHub")
    }

    @Test func `macOS is named only on observed ground, and a subject nothing is known about is not named`() throws {
        let github = try Destinations.github()
        let subjects = try [
            Subjects.system(),
            Subjects.system(strength: .remembered),
            Subjects.notKnown(),
            Subjects.observed("macOS", kind: .program),
            Subjects.observed("node", kind: .possibleAgent),
        ]
        let texts = subjects.map { Words.text(Bursts.make(subject: $0, destination: github)) }
        #expect(texts == [
            "macOS sent 2.1 MB to GitHub.",
            "A program that looks like part of macOS sent 2.1 MB to GitHub.",
            "A program Sight couldn't identify sent 2.1 MB to GitHub.",
            "A program named macOS sent 2.1 MB to GitHub.",
            "node sent 2.1 MB to GitHub.",
        ])
    }

    @Test func `the helper form needs one tool behind every connection, and an agent or a bot that acts`() throws {
        let agent = try Self.agent()
        let github = try Destinations.github()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let one = Bursts.make(subject: agent, destination: github, bytes: unknown, tools: ["npx"])
        #expect(Words.text(one) == "A tool Claude Code ran (npx) contacted GitHub.")
        #expect(Words.text(one, .detail) == "A tool it ran (npx) contacted GitHub")
        #expect(Words.text(one, .inspect) == "Claude Code, through npx, talked to GitHub.")
        let two = Bursts.make(subject: agent, destination: github, bytes: unknown, tools: ["npx", "node"])
        #expect(Words.text(two) == "Claude Code talked to GitHub.")
        let mixed = Bursts.make(subject: agent, destination: github, bytes: unknown, tools: ["npx"], subjectItself: 1)
        #expect(Words.text(mixed) == "Claude Code talked to GitHub.")
        let zoom = try Subjects.observed("Zoom")
        let app = Bursts.make(subject: zoom, destination: github, bytes: unknown, tools: ["helper"])
        #expect(Words.text(app) == "Zoom talked to GitHub.")
        #expect(Words.text(app, .inspect) == "Zoom, through helper, talked to GitHub.")
    }

    // MARK: Open connections

    @Test func `an open connection reads as talking only while it is seen, and as last seen after`() throws {
        let open = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .unknown(.notReported),
            first: SampleTime.at(9, 50),
            lastActivity: SampleTime.at(10, 1),
            open: 1,
            talking: .through(SampleTime.at(10, 1, 3)),
            seal: nil
        )
        let seen = SampleTime.watermark(SampleTime.at(10, 1, 2))
        #expect(Words.text(open, at: seen) == "Claude Code is talking to GitHub.")
        let stale = SampleTime.watermark(SampleTime.at(10, 5))
        #expect(Words.text(open, at: stale) == "Claude Code was last seen talking to GitHub 4 min ago.")
        #expect(Words.text(open, .detail, at: stale) == "Last seen talking to GitHub 4 min ago")
    }

    /// Ruling R7: when a line was last seen comes from the formatter's timestamp, so another day reads as another
    /// day.
    @Test(arguments: [
        (SampleTime.now, "just now"),
        (SampleTime.at(9, 50), "12 min ago"),
        (SampleTime.at(8, 1), "at 8:01\u{202F}AM"),
        (SampleTime.at(-1, 58), "yesterday at 11:58\u{202F}PM"),
        (SampleTime.at(-25, 58), "on Dec 7 at 11:58\u{202F}PM"),
    ])
    func `last seen says when by the formatter's timestamp, with its day`(_ seen: Date, _ when: String) throws {
        let open = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .unknown(.notReported),
            first: seen.addingTimeInterval(-60),
            lastActivity: seen,
            open: 1
        )
        #expect(Words.text(open) == "Claude Code was last seen talking to GitHub \(when).")
        #expect(Words.text(open, .detail) == "Last seen talking to GitHub \(when)")
    }

    // MARK: Printing

    @Test func `printing a line shows its time and bursts, never its sentence`() throws {
        let day = try SampleDay()
        let lines = ConnectionTimeline.lines(
            of: day.bursts(through: SampleTime.now),
            at: Self.watermark,
            depth: .glance,
            context: Words.context
        )
        for line in lines {
            let printed = String(describing: line) + String(reflecting: line)
            #expect(!printed.contains(line.sentence.body))
            #expect(printed.contains("<sentence>"))
        }
    }
}
