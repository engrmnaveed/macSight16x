// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Which bursts share a line in the timeline: overlapping "talked to" bursts of one subject at 1×, and nothing else.
struct ConnectionJoinTests {
    static func lines(
        _ bursts: [Burst],
        at watermark: Watermark = ConnectionTimelineTests.watermark,
        depth: Depth = .glance
    ) -> [ConnectionLine] {
        ConnectionTimelineTests.lines(bursts, at: watermark, depth: depth)
    }

    @Test func `overlapping talked-to bursts of one subject are one line at 1x, and a row each at 4x and 16x`() throws {
        let day = try SampleDay()
        let night = day.bursts(through: SampleTime.at(4, 0)).filter { $0.subject == day.openClaw }
        #expect(night.count == 2)
        let watermark = SampleTime.watermark(SampleTime.at(4, 0))
        #expect(Self.lines(night, at: watermark).map(\.sentence.text) == ["OpenClaw talked to Gmail and Telegram."])
        #expect(Self.lines(night, at: watermark).first?.bursts == night.map(\.id))
        // The line is dated by the first burst it names: B4's 03:10:44.
        #expect(Self.lines(night, at: watermark).first?.time == SampleTime.at(3, 10, 44))
        // Ruling R6: B4 has one Destination column, so each destination keeps its own row, and so does each at 16×.
        #expect(Self.lines(night, at: watermark, depth: .detail)
            .map(\.sentence.text) == ["Talked to Telegram", "Talked to Gmail"])
        #expect(Self.lines(night, at: watermark, depth: .inspect)
            .map(\.sentence.text) == ["OpenClaw talked to Telegram.", "OpenClaw talked to Gmail."])
    }

    /// Ruling R2, with the input of the review's B2: a subject that does not act carries its tool in brackets, so
    /// lines whose bursts name different tools, or one that names none, are never joined into one that names the first
    /// burst's tool for every service.
    @Test func `a joined line never names one burst's tool for another's connections`() throws {
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false))
        let gmail = try ConnectionActivityTests.service(
            "gmail",
            "Gmail",
            host: "mail.google.com",
            category: "messaging"
        )
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let unknown = Observed<ByteCounts>.unknown(.notCovered)
        let later = Bursts.start.addingTimeInterval(1)
        let node = Bursts.make(id: 1, subject: left, destination: gmail, bytes: unknown, tools: ["node"])
        let curl = Bursts.make(
            id: 2,
            subject: left,
            destination: telegram,
            bytes: unknown,
            first: later,
            tools: ["curl"]
        )
        #expect(Self.lines([node, curl]).map(\.sentence.text) == [
            "A program left over from Claude Code's session (curl) talked to Telegram.",
            "A program left over from Claude Code's session (node) talked to Gmail.",
        ])
        let mixed = Bursts.make(
            id: 3,
            subject: left,
            destination: telegram,
            bytes: unknown,
            first: later,
            tools: ["curl"],
            subjectItself: 1
        )
        #expect(Self.lines([node, mixed]).map(\.sentence.text) == [
            "A program left over from Claude Code's session talked to Telegram.",
            "A program left over from Claude Code's session (node) talked to Gmail.",
        ])
        let alsoNode = Bursts.make(
            id: 4,
            subject: left,
            destination: telegram,
            bytes: unknown,
            first: later,
            tools: ["node"]
        )
        #expect(Self.lines([node, alsoNode]).map(\.sentence.text) == [
            "A program left over from Claude Code's session (node) talked to Gmail and Telegram.",
        ])
    }

    /// How sure Sight is of each of a program's processes is in no word of the line.
    @Test func `a joined line is one program's, however sure Sight is of each of its processes`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let names = [("gmail", "Gmail", "mail.google.com"), ("telegram", "Telegram", "api.telegram.org")]
        let subjects = [agent, agent.with(strength: .remembered, sessionRootRunning: nil)]
        let bursts = try zip(names, subjects).enumerated().map { place, burst in
            let ((key, name, host), subject) = burst
            return try Bursts.make(
                id: UInt64(place + 1), subject: subject,
                destination: ConnectionActivityTests.service(key, name, host: host),
                bytes: .unknown(.notCovered), first: Bursts.start.addingTimeInterval(Double(place))
            )
        }
        #expect(Self.lines(bursts).map(\.sentence.text) == ["Claude Code talked to Gmail and Telegram."])
    }

    @Test func `bursts that do not overlap, or are of another subject, or say more, keep lines of their own`() throws {
        let bot = try Subjects.bot("OpenClaw")
        let other = try Subjects.bot("OtherBot")
        let gmail = try ConnectionActivityTests.service(
            "gmail",
            "Gmail",
            host: "mail.google.com",
            category: "messaging"
        )
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let unknown = Observed<ByteCounts>.unknown(.notCovered)
        let start = Bursts.start
        let first = Bursts.make(id: 1, subject: bot, destination: gmail, bytes: unknown, first: start)
        let later = Bursts.make(
            id: 2,
            subject: bot,
            destination: telegram,
            bytes: unknown,
            first: start.addingTimeInterval(6)
        )
        #expect(Self.lines([first, later]).count == 2)
        let elsewhere = Bursts.make(
            id: 3,
            subject: other,
            destination: telegram,
            bytes: unknown,
            first: start.addingTimeInterval(1)
        )
        #expect(Self.lines([first, elsewhere]).count == 2)
        let amount = Bursts.make(id: 4, subject: bot, destination: telegram, first: start.addingTimeInterval(1))
        #expect(Self.lines([first, amount]).count == 2)
        let new = Bursts.make(
            id: 5,
            subject: bot,
            destination: telegram,
            bytes: unknown,
            first: start.addingTimeInterval(1),
            firstContact: .known(true)
        )
        #expect(Self.lines([first, new]).count == 2)
        let address = try Bursts.make(
            id: 6,
            subject: bot,
            destination: Places.address(.ipv4(203, 0, 113, 9)),
            bytes: unknown,
            first: start.addingTimeInterval(1)
        )
        #expect(Self.lines([first, address]).count == 2)
    }

    @Test func `lines in the helper form keep it, each its own`() throws {
        let agent = try Subjects.registered("Claude Code")
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let github = try Bursts.make(
            id: 1,
            subject: agent,
            destination: Destinations.github(),
            bytes: unknown,
            tools: ["npx"]
        )
        let npm = try Bursts.make(
            id: 2,
            subject: agent,
            destination: Destinations.npm(),
            bytes: unknown,
            first: Bursts.start.addingTimeInterval(1),
            tools: ["npx"]
        )
        #expect(Self.lines([github, npm]).map(\.sentence.text) == [
            "A tool Claude Code ran (npx) contacted npm.",
            "A tool Claude Code ran (npx) contacted GitHub.",
        ])
    }

    @Test func `bursts of one actor and session that name it differently keep lines of their own`() throws {
        let id = ActorID()
        let session = SessionID()
        func bot(_ root: Observed<Bool>) throws -> Subject {
            try Subject(
                id: id,
                session: session,
                kind: .bot,
                name: .observed(ObservedString("OpenClaw")),
                basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: root)
            )
        }
        let unknown = Observed<ByteCounts>.unknown(.notCovered)
        let gmail = try ConnectionActivityTests.service(
            "gmail",
            "Gmail",
            host: "mail.google.com",
            category: "messaging"
        )
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let running = try Bursts.make(id: 1, subject: bot(.known(true)), destination: gmail, bytes: unknown)
        let left = try Bursts.make(
            id: 2,
            subject: bot(.known(false)),
            destination: telegram,
            bytes: unknown,
            first: Bursts.start.addingTimeInterval(1)
        )
        #expect(Self.lines([running, left]).map(\.sentence.text) == [
            "A program left over from OpenClaw's session talked to Telegram.",
            "OpenClaw talked to Gmail.",
        ])
    }

    @Test func `more than three services are two names and a count, and a service is named once`() throws {
        let bot = try Subjects.bot("OpenClaw")
        let unknown = Observed<ByteCounts>.unknown(.notCovered)
        let names = ["Gmail", "Telegram", "Slack", "Calendar", "Drive"]
        let bursts = try names.enumerated().map { index, name in
            try Bursts.make(
                id: UInt64(index + 1),
                subject: bot,
                destination: ConnectionActivityTests.service(
                    name.lowercased(),
                    name,
                    host: "\(name.lowercased()).example"
                ),
                bytes: unknown,
                first: Bursts.start.addingTimeInterval(Double(index))
            )
        }
        #expect(Self.lines(Array(bursts.prefix(3)))
            .map(\.sentence.text) == ["OpenClaw talked to Gmail, Telegram, and Slack."])
        #expect(Self.lines(bursts)
            .map(\.sentence.text) == ["OpenClaw talked to Gmail, Telegram, and 3 other services."])
        let again = try Bursts.make(
            id: 9,
            subject: bot,
            destination: ConnectionActivityTests.service("gmail", "Gmail", host: "mail.google.com"),
            bytes: unknown,
            first: Bursts.start.addingTimeInterval(2)
        )
        #expect(Self.lines([bursts[0], bursts[1], again])
            .map(\.sentence.text) == ["OpenClaw talked to Gmail and Telegram."])
    }
}
