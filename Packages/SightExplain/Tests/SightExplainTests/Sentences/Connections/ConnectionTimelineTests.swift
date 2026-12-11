// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The timeline's lines: the time each shows, their order, what makes each worth a look, and which bursts share a line.
struct ConnectionTimelineTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    static func lines(
        _ bursts: [Burst],
        at watermark: Watermark = watermark,
        depth: Depth = .glance
    ) -> [ConnectionLine] {
        ConnectionTimeline.lines(of: bursts, at: watermark, depth: depth, context: Words.context)
    }

    // MARK: Time

    /// Claude Code talks to Anthropic every 5 s from 09:12:05, as demo mode has it (the lead's ruling L10): one line
    /// for each M, several of them talking at 10:02, each dated by its newest connection, never by a first sighting up
    /// to M earlier or a last activity that is "now".
    @Test func `a talking line shows when its newest connection was first seen`() throws {
        let agent = try Subjects.registered("Claude Code")
        let anthropic = try ConnectionActivityTests.service("anthropic", "Anthropic", host: "api.anthropic.com")
        var inputs: [BurstGrouper.Input] = []
        var time = SampleTime.at(9, 12, 5)
        while time < SampleTime.at(10, 1, 15) {
            try inputs.append(.connection(ConnectionActivity(
                id: ConnectionID(),
                subject: agent,
                tool: .subjectItself,
                destination: anthropic,
                direction: .known(.outbound),
                bytes: .unknown(.notCovered),
                firstSeen: time,
                firstSeenIsStart: false,
                lastSeen: SampleTime.at(10, 2),
                end: nil,
                firstContact: ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false)),
                verdict: nil,
                reason: nil,
                hold: nil,
                coverage: ConnectionActivityTests.samplingCoverage,
                interval: .seconds(1)
            )))
            time = time.addingTimeInterval(5)
        }
        let bursts = BurstGrouper.group(inputs + [.watermark(Self.watermark)])
        #expect(bursts.count > 1)
        let lines = Self.lines(bursts)
        #expect(lines.allSatisfy { $0.sentence.text == "Claude Code is talking to Anthropic." })
        let newest = try #require(lines.first)
        #expect(Words.context.formatter.clockTime(newest.time) == "10:01\u{202F}AM")
        #expect(lines.map(\.time) == bursts.map(\.newestSighting.time).sorted(by: >))
    }

    @Test func `a line that is over shows its first sighting, and a held line the moment of its hold`() throws {
        let day = try SampleDay()
        let lines = Self.lines(day.bursts(through: SampleTime.now))
        let times = lines.map { Formats.formatter.clockTime($0.time) }
        #expect(times == [
            "10:01\u{202F}AM",
            "9:58\u{202F}AM",
            "9:40\u{202F}AM",
            "9:31\u{202F}AM",
            "9:26\u{202F}AM",
            "9:14\u{202F}AM",
            "3:10\u{202F}AM",
        ])
        let hold = try #require(lines.first { $0.notice == .stopped })
        #expect(hold.time == SampleTime.at(9, 40, 7))
    }

    // MARK: Order and notice

    @Test func `lines at one time come in a fixed order, the burst opened last first`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        let npm = try Destinations.npm()
        let one = Bursts.make(id: 3, subject: agent, destination: github)
        let two = Bursts.make(id: 7, subject: agent, destination: npm)
        #expect(Self.lines([one, two]).map(\.bursts) == [[BurstID(serial: 7)], [BurstID(serial: 3)]])
        #expect(Self.lines([two, one]).map(\.bursts) == [[BurstID(serial: 7)], [BurstID(serial: 3)]])
    }

    @Test func `a line says what makes it worth a look`() throws {
        let day = try SampleDay()
        let notices = Self.lines(day.bursts(through: SampleTime.now)).map(\.notice)
        #expect(notices == [nil, nil, .stopped, nil, .new, nil, nil])
        let waiting = SampleTime.at(9, 40, 20)
        let held = Self.lines(day.bursts(through: waiting), at: SampleTime.watermark(waiting)).map(\.notice)
        #expect(held == [.held, nil, .new, nil, nil])
    }

    // MARK: One line for several bursts

    @Test func `overlapping talked-to bursts of one subject are one line, at every depth`() throws {
        let day = try SampleDay()
        let night = day.bursts(through: SampleTime.at(4, 0)).filter { $0.subject == day.openClaw }
        #expect(night.count == 2)
        let watermark = SampleTime.watermark(SampleTime.at(4, 0))
        #expect(Self.lines(night, at: watermark).map(\.sentence.text) == ["OpenClaw talked to Gmail and Telegram."])
        #expect(Self.lines(night, at: watermark, depth: .detail)
            .map(\.sentence.text) == ["Talked to Gmail and Telegram"])
        #expect(Self.lines(night, at: watermark).first?.bursts == night.map(\.id))
        // The line is dated by the first burst it names: B4's 03:10:44.
        #expect(Self.lines(night, at: watermark).first?.time == SampleTime.at(3, 10, 44))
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
            "A program left from OpenClaw's session talked to Telegram.",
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

    @Test func `a line for every burst with something to say, whatever order the bursts come in`() throws {
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.now)
        let lines = Self.lines(bursts)
        #expect(lines.flatMap(\.bursts).sorted() == bursts.map(\.id).sorted())
        #expect(Self.lines(bursts.reversed()) == lines)
    }
}
