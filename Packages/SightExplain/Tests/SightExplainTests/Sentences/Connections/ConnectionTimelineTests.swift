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
        ConnectionTimeline.lines(of: bursts, at: watermark, depth: depth, context: Words.context, verb: .talking)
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
                remote: Flow.remote(of: anthropic),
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

    /// A line goes on where its words say that something is connected now, on a day of either kind: one last seen
    /// connected some minutes ago may be over, and one worth a look tells of something else.
    @Test func `a line goes on where it says that something is connected now`() throws {
        func goesOn(_ line: ConnectionLine) -> Bool {
            [" is talking to ", " is connected to ", " is online."].contains(where: line.sentence.text.contains)
        }
        let (agent, safari) = try (Subjects.registered("Claude Code"), Subjects.observed("Safari"))
        let long = Burst.Talking.through(ConnectionSharingTests.start)
        let looked = try [
            ConnectionSharingTests.seen(1, by: agent, at: 0, to: ConnectionSharingTests.place(1)),
            ConnectionSharingTests.seen(2, by: agent, at: 1, to: ConnectionSharingTests.place(2), open: true),
            ConnectionSharingTests.seen(
                3, by: agent, at: 2, to: ConnectionSharingTests.place(3), open: true, talking: long
            ),
            ConnectionSharingTests.seen(4, by: safari, at: 3, to: .ofBrowser),
            ConnectionSharingTests.seen(5, by: safari, at: 4, to: .ofBrowser, open: true),
        ]
        let lines = ConnectionSharingTests.lines(looked)
        #expect(lines.count == 5 && lines.count(where: \.isGoingOn) == 2)
        #expect(lines.allSatisfy { $0.isGoingOn == goesOn($0) })
        let counted = try Self.lines(SampleDay().bursts(through: SampleTime.now))
        #expect(counted.contains(where: \.isGoingOn) && !counted.allSatisfy(\.isGoingOn))
        #expect(counted.allSatisfy { $0.isGoingOn == goesOn($0) })
    }

    @Test func `a line for every burst with something to say, whatever order the bursts come in`() throws {
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.now)
        let lines = Self.lines(bursts)
        #expect(lines.flatMap(\.bursts).sorted() == bursts.map(\.id).sorted())
        #expect(Self.lines(bursts.reversed()) == lines)
    }
}
