// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The copy guide's connection patterns (§3), each example read from the guide; the phrases of B4's rows at 4×; and the
/// summary of B10 at 16×. The sample day's bursts are grouped from its connections (`SampleDay`).
struct ConnectionPatternTests {
    /// An example of §3 without the frame it names, such as " (B3)".
    static func example(_ event: String) throws -> String {
        let cell = try CopyGuide.pattern(event)
        guard let frame = cell.range(of: " (B") else { return cell }
        return String(cell[..<frame.lowerBound])
    }

    // MARK: 1×, the guide's examples

    @Test func `ongoing, sent, burst, held and kept stopped read as the guide's examples`() throws {
        let day = try SampleDay()
        #expect(try Words.text(day.burst("10:01")) == Self.example("Ongoing"))
        #expect(try Words.text(day.burst("09:31")) == Self.example("Sent / received"))
        #expect(try Words.text(day.burst("09:14")) == Self.example("Burst"))
        #expect(try Words.text(day.burst("09:40")) == Self.example("Held, then kept stopped"))
        let waiting = SampleTime.at(9, 40, 20)
        let held = try day.burst("09:40", through: waiting)
        #expect(try Words.text(held, at: SampleTime.watermark(waiting)) == Self.example("Held"))
    }

    @Test func `the stopped example reads as the guide's`() throws {
        let codex = try #require(ConnectionActivityTests.samples.first { $0.line.hasPrefix("Stopped: Codex") })
        let bursts = try BurstGrouper.group(codex.build().map { .connection($0) })
        let burst = try #require(bursts.first)
        #expect(try Words.text(burst) == (Self.example("Stopped")))
    }

    /// The words for every other reason are M3-06's: until then a stop says only that it tried.
    @Test(arguments: [ReasonCode?.none, .never, .pausedActor, .pausedAllAgents, .rule, .noScope, .outerSession])
    func `a stop for a reason with no words yet says only that it tried`(_ reason: ReasonCode?) throws {
        let burst = try Bursts.make(
            subject: Subjects.registered("Codex"),
            destination: Places.address(Destinations.codexAddress),
            line: .stopped(reason: reason)
        )
        #expect(Words.text(burst) == "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42).")
        #expect(Words.text(burst, .detail) == "Tried to reach an address")
    }

    @Test func `through a helper, and new, read as the guide's examples, naming the service`() throws {
        let agent = try Subjects.registered("Claude Code")
        let telemetry = try Destinations.telemetry()
        let helper = Bursts.make(subject: agent, destination: telemetry, bytes: .unknown(.notReported), tools: ["npx"])
        #expect(try Words.text(helper) == (Self.example("Through a helper")))
        let new = Bursts.make(subject: agent, destination: telemetry, firstContact: .known(true))
        #expect(try Words.text(new) == (Self.example("New")))
    }

    @Test func `a lead is apart from the body, and the body after it starts in lower case`() throws {
        let day = try SampleDay()
        let new = try #require(Sentence.connection(
            day.burst("09:26"),
            at: SampleTime.watermark(SampleTime.now),
            depth: .glance,
            context: Words.context
        ))
        #expect(new.lead == "New:")
        #expect(new.body == "a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time.")
        let stopped = try #require(Sentence.connection(
            day.burst("09:40"),
            at: SampleTime.watermark(SampleTime.now),
            depth: .glance,
            context: Words.context
        ))
        #expect(stopped.lead == "Stopped:")
    }

    // MARK: 4×, B4's rows

    @Test func `at 4x the sample day's rows read as B4's phrases`() throws {
        let day = try SampleDay()
        let rows: [(String, String)] = [
            ("10:01", "Talking to Anthropic"),
            ("09:58", "Received data from GitHub"),
            ("09:40", "Tried to send 1.2 MB, kept stopped by you"),
            ("09:31", "Sent data to GitHub"),
            ("09:26", "A tool it ran (npx) made first contact"),
            ("09:14", "Downloaded 38 MB · 41 connections"),
        ]
        for (minute, phrase) in rows {
            let sentence = try Sentence.connection(
                day.burst(minute),
                at: SampleTime.watermark(SampleTime.now),
                depth: .detail,
                context: Words.context
            )
            #expect(sentence?.text == phrase, "\(minute)")
            #expect(sentence?.lead == nil, "\(minute)")
        }
        let codex = try #require(ConnectionActivityTests.samples.first { $0.line.hasPrefix("Stopped: Codex") })
        let burst = try #require(BurstGrouper.group(codex.build().map { .connection($0) }).first)
        #expect(Words.text(burst, .detail) == "Tried to reach an address outside its scope")
    }

    @Test func `at 4x one connection to a registry reads in the singular`() throws {
        let burst = try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: Destinations.npm(),
            bytes: .known(ByteCounts(sent: 3000, received: 2_100_000))
        )
        #expect(Words.text(burst, .detail) == "Downloaded 2.1 MB · 1 connection")
        #expect(Words.text(burst) == "Claude Code downloaded 2.1 MB from npm.")
    }

    // MARK: 16×, B10

    @Test func `at 16x the kept-stopped hold reads as B10's summary`() throws {
        let day = try SampleDay()
        let burst = try day.burst("09:40")
        #expect(Words.text(burst, .inspect) == """
        Claude Code, through curl, tried to send 1.2 MB to files.drop.example. \
        Sight held the connection and you kept it stopped. Nothing was sent.
        """)
        let waiting = SampleTime.at(9, 40, 20)
        let held = try day.burst("09:40", through: waiting)
        #expect(Words.text(held, .inspect, at: SampleTime.watermark(waiting)) == """
        Claude Code, through curl, tried to send 1.2 MB to files.drop.example. \
        Sight held the connection and is waiting for you.
        """)
    }

    @Test func `at 16x other lines read as at 1x, with the one tool beside the actor`() throws {
        let day = try SampleDay()
        #expect(try Words.text(day.burst("09:14"), .inspect) == "Claude Code, through npm, downloaded 38 MB from npm.")
        #expect(
            try Words.text(day.burst("09:26"), .inspect)
                == "New: Claude Code, through npx, contacted Toolchain telemetry for the first time."
        )
        #expect(try Words.text(day.burst("10:01"), .inspect) == "Claude Code is talking to Anthropic.")
    }
}
