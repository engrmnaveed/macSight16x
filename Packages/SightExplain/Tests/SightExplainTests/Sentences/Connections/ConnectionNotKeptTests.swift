// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sentences of a line whose destination is not kept (`../decisions.md` #98): an amount stands without a
/// destination, the words that need one say "an address", and no depth says where a browser connected.
struct ConnectionNotKeptTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    static func burst(
        _ line: Burst.Line = .flowing,
        connections: Int = 1,
        bytes: Observed<ByteCounts> = .unknown(.notReported),
        open: Int = 0,
        talking: Burst.Talking? = nil,
        lastActivity: Date? = nil,
        notOutbound: Int = 0
    ) throws -> Burst {
        try Bursts.make(
            subject: Subjects.observed("Safari"),
            destination: .notKept,
            line: line,
            connections: connections,
            bytes: bytes,
            lastActivity: lastActivity,
            open: open,
            talking: talking,
            firstContact: .unknown(.notReported),
            notOutbound: notOutbound
        )
    }

    /// What moved, and the line and row that say it.
    struct Reading: Sendable, CustomTestStringConvertible {
        let sent: UInt64
        let received: UInt64
        let glance: String
        let row: String

        var testDescription: String {
            glance
        }
    }

    static let readings = [
        Reading(sent: 250_000, received: 11_250_000, glance: "Safari received 11 MB.", row: "Received data"),
        Reading(sent: 2_100_000, received: 38000, glance: "Safari sent 2.1 MB.", row: "Sent data"),
        Reading(
            sent: 1_200_000,
            received: 3_400_000,
            glance: "Safari sent 1.2 MB and received 3.4 MB.",
            row: "Exchanged data"
        ),
        Reading(
            sent: 0,
            received: 0,
            glance: "Safari had a connection. Nothing was sent or received.",
            row: "Had a connection, nothing sent or received"
        ),
    ]

    @Test(arguments: readings)
    func `an amount stands alone, whoever opened the connection`(_ reading: Reading) throws {
        let bytes = Observed.known(ByteCounts(sent: reading.sent, received: reading.received))
        for notOutbound in [0, 1] {
            let burst = try Self.burst(bytes: bytes, notOutbound: notOutbound)
            #expect(Words.text(burst) == reading.glance)
            #expect(Words.text(burst, .detail) == reading.row)
            #expect(Words.text(burst, .inspect) == reading.glance)
            #expect(!ConnectionDirectionTests.saysWhoReachedWhom(reading.glance))
            #expect(!ConnectionDirectionTests.saysWhoReachedWhom(reading.row))
        }
    }

    @Test func `connections that carried nothing are counted, and not said to share a place`() throws {
        let burst = try Self.burst(connections: 3, bytes: .known(ByteCounts(sent: 0, received: 0)))
        #expect(Words.text(burst) == "Safari had 3 connections. Nothing was sent or received.")
        #expect(Words.text(burst, .detail) == "Had 3 connections, nothing sent or received")
    }

    @Test func `the words that need a destination say an address and no more`() throws {
        let talked = try Self.burst()
        #expect(Words.text(talked) == "Safari talked to an address.")
        #expect(Words.text(talked, .detail) == "Talked to an address")
        let talking = try Self.burst(open: 1, talking: .whileOpen)
        #expect(Words.text(talking) == "Safari is talking to an address.")
        #expect(Words.text(talking, .detail) == "Talking to an address")
        let stale = try Self.burst(lastActivity: SampleTime.at(9, 58))
        #expect(Words.text(stale) == "Safari talked to an address.")
        let lastSeen = try Self.burst(open: 1, lastActivity: SampleTime.at(9, 58))
        #expect(Words.text(lastSeen) == "Safari was last seen talking to an address 4 min ago.")
        #expect(Words.text(lastSeen, .detail) == "Last seen talking to an address 4 min ago")
        let stopped = try Self.burst(.stopped(reason: .never))
        #expect(Words.text(stopped) == "Stopped: Safari tried to reach an address.")
        #expect(Words.text(stopped, .detail) == "Tried to reach an address")
        let held = try Self.burst(Bursts.hold(.keptStoppedByYou))
        #expect(Words.text(held) == "Stopped: Safari tried to send 1.2 MB to an address. You kept it stopped.")
        #expect(Words.text(held, .detail) == "Tried to send 1.2 MB, kept stopped by you")
    }

    /// The row's phrase says nothing of a place in either family, and neither does 16×: a claim is refused with the
    /// input, so there is none to show.
    @Test func `no form at any depth says a destination is not recognized or not named`() throws {
        let holds = HoldFacts.Outcome.allCases.map { Bursts.hold($0) }
        let lines: [Burst.Line] = [.flowing, .stopped(reason: .lockdown), .stopped(reason: nil)] + holds
        for line in lines {
            for notOutbound in [0, 1] {
                let burst = try Self.burst(line, notOutbound: notOutbound)
                for depth in Depth.allCases {
                    let text = try #require(Words.text(burst, depth, at: Self.watermark))
                    #expect(!text.contains("recognize"), "\(depth): \(text)")
                    #expect(!text.contains("name"), "\(depth): \(text)")
                    #expect(!text.contains("("), "\(depth): \(text)")
                }
            }
        }
    }

    @Test func `the only name in the line is the actor's`() throws {
        let bytes = Observed.known(ByteCounts(sent: 250_000, received: 11_250_000))
        let reading = try #require(Sentence.connection(
            Self.burst(bytes: bytes),
            at: Self.watermark,
            depth: .glance,
            context: Words.context
        )).reading(.styled)
        #expect(reading.names.map { String(reading.text[$0.range]) } == ["Safari"])
    }

    /// Lines that name services may be joined ("talked to Gmail and Telegram"); one that names no place never is.
    @Test func `a line with no destination kept is never joined to another`() throws {
        let safari = try Subjects.observed("Safari")
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        let bursts = try [
            Bursts.make(id: 1, subject: safari, destination: Destinations.github(), bytes: unknown),
            Bursts.make(
                id: 2,
                subject: safari,
                destination: .notKept,
                bytes: unknown,
                firstContact: .unknown(.notReported)
            ),
            Bursts.make(id: 3, subject: safari, destination: Destinations.npm(), bytes: unknown),
        ]
        let lines = ConnectionTimeline.lines(
            of: bursts,
            at: Self.watermark,
            depth: .glance,
            context: Words.context
        )
        #expect(Set(lines.map(\.sentence.text)) == ["Safari talked to GitHub and npm.", "Safari talked to an address."])
        #expect(lines.count == 2)
    }
}
