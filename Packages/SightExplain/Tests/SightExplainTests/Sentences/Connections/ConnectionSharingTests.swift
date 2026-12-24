// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Which bursts share a line at 1× on a day of addresses: one program's, by the time between them, and never two kinds
/// of place (`ConnectionTimeline.sharing`).
struct ConnectionSharingTests {
    static let start = Bursts.start

    /// One of the documentation's addresses, by its last number.
    static func place(_ last: UInt8, _ reason: UnknownReason = .notCovered) throws -> Destination {
        try Places.address(.ipv4(198, 51, 100, last), reason)
    }

    /// A burst seen `minute` minutes in, of a connection nothing is known of but that it was open.
    static func seen(
        _ id: UInt64,
        by subject: Subject,
        at minute: Double,
        to destination: Destination,
        for length: TimeInterval = 5,
        open: Bool = false,
        talking: Burst.Talking? = .whileOpen,
        contact: Observed<Bool> = .unknown(.notCovered),
        tools: [String] = [],
        line: Burst.Line = .flowing
    ) -> Burst {
        let first = start.addingTimeInterval(minute * 60)
        return Bursts.make(
            id: id,
            subject: subject,
            destination: destination,
            line: line,
            bytes: .unknown(.notCovered),
            first: first,
            lastActivity: first.addingTimeInterval(length),
            open: open ? 1 : 0,
            talking: open ? talking : nil,
            firstContact: contact,
            tools: tools,
            unsealed: open
        )
    }

    /// The lines as they read, newest first, each with the minutes after the start that it shows.
    static func read(_ bursts: [Burst], _ verb: ConnectionVerb = .connected, depth: Depth = .glance) -> [String] {
        lines(bursts, verb, depth: depth).map { line in
            "\(Int(line.time.timeIntervalSince(start) / 60)) \(line.sentence.text)"
        }
    }

    static func lines(
        _ bursts: [Burst],
        _ verb: ConnectionVerb = .connected,
        depth: Depth = .glance
    ) -> [ConnectionLine] {
        ConnectionTimeline.lines(
            of: bursts, at: ConnectionTimelineTests.watermark, depth: depth, context: Words.context, verb: verb
        )
    }

    /// An address as the sentences name it, whatever words the naming rule gives it.
    static func phrase(_ destination: Destination) throws -> String {
        let marked = Sentence(body: destination.sentencePhrase(Words.context))
        return marked.text
    }

    // MARK: The time between

    /// Seen at a look each, so nothing overlaps: a line goes on while no more than ten minutes pass with nothing seen.
    @Test func `addresses no more than ten minutes apart are one line, at its first moment`() throws {
        let agent = try Subjects.registered("Claude Code")
        // Each lasts five seconds, so the next may come ten minutes and five seconds after it.
        let together = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: agent, at: 10 + 5.0 / 60, to: Self.place(2)),
            Self.seen(3, by: agent, at: 15, to: Self.place(3)),
        ]
        #expect(Self.read(together) == ["0 Claude Code was connected to 3 addresses."])
        #expect(Self.lines(together).map(\.bursts) == [[1, 2, 3].map(BurstID.init(serial:))])
        let apart = try [together[0], Self.seen(2, by: agent, at: 10 + 6.0 / 60, to: Self.place(2))]
        #expect(try Self.read(apart) == [
            "10 Claude Code was connected to \(Self.phrase(Self.place(2))).",
            "0 Claude Code was connected to \(Self.phrase(Self.place(1))).",
        ])
    }

    /// The time between is counted from the latest any of them was seen, not from the newest one's first moment.
    @Test func `a long connection holds its line open for the next`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1), for: 20 * 60),
            Self.seen(2, by: agent, at: 1, to: Self.place(2)),
            Self.seen(3, by: agent, at: 29, to: Self.place(3)),
        ]
        #expect(Self.read(bursts) == ["0 Claude Code was connected to 3 addresses."])
    }

    /// A program that never rests has a line for each hour, so its number never grows without end.
    @Test func `a line takes nothing first seen an hour after its first`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try (0 ..< 26).map { place in
            try Self.seen(UInt64(place + 1), by: agent, at: Double(place) * 5, to: Self.place(UInt8(place + 1)))
        }
        // Every five minutes from 0 to 125: twelve before the hour, twelve before the second, then two.
        #expect(Self.read(bursts) == [
            "120 Claude Code was connected to 2 addresses.",
            "60 Claude Code was connected to 12 addresses.",
            "0 Claude Code was connected to 12 addresses.",
        ])
        #expect(Self.read(bursts.reversed()) == Self.read(bursts), "whatever order they come in")
    }

    // MARK: What is counted

    @Test func `an address is counted once, and one alone is named`() throws {
        let agent = try Subjects.registered("Claude Code")
        // 198.51.100.1 as an IPv6 socket has it.
        let mapped = try Places.address(.ipv6(high: 0, low: 0x0000_FFFF_C633_6401), .notCovered)
        let one = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: agent, at: 5, to: Self.place(1)),
            Self.seen(3, by: agent, at: 9, to: mapped),
        ]
        #expect(try Self.read(one) == ["0 Claude Code was connected to \(Self.phrase(Self.place(1)))."])
        let two = try one + [Self.seen(4, by: agent, at: 12, to: Self.place(2))]
        #expect(Self.read(two) == ["0 Claude Code was connected to 2 addresses."])
    }

    /// An address of a local network is an address with no name like any other.
    @Test func `an address of a local network is one of the addresses`() throws {
        let agent = try Subjects.registered("Claude Code")
        let router = try Places.address(.ipv4(192, 168, 1, 20), .notCovered)
        #expect(try Self.read([Self.seen(1, by: agent, at: 0, to: router)])
            == ["0 Claude Code was connected to \(Self.phrase(router))."])
        #expect(try Self.read([
            Self.seen(1, by: agent, at: 0, to: router), Self.seen(2, by: agent, at: 1, to: Self.place(2)),
        ]) == ["0 Claude Code was connected to 2 addresses."])
    }

    // MARK: Connections still open

    /// All a program has open now is one line, however long ago the first began, at the newest.
    @Test func `what is open now is one line at its newest, apart from what is over`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Self.seen(1, by: agent, at: -120, to: Self.place(1), open: true),
            Self.seen(2, by: agent, at: 0, to: Self.place(2)),
            Self.seen(3, by: agent, at: 1, to: Self.place(3), open: true),
            Self.seen(4, by: agent, at: 2, to: Self.place(4)),
            Self.seen(5, by: agent, at: 30, to: Self.place(5), open: true),
        ]
        #expect(Self.read(bursts) == [
            "30 Claude Code is connected to 3 addresses.",
            "0 Claude Code was connected to 2 addresses.",
        ])
        #expect(try Self.read([bursts[0]]) == ["-120 Claude Code is connected to \(Self.phrase(Self.place(1)))."])
    }

    /// Those not seen lately are never counted among those that are open, and each line says when it was.
    @Test func `an open connection not seen lately is counted only with those last seen when it was`() throws {
        let agent = try Subjects.registered("Claude Code")
        let long = Burst.Talking.through(Self.start)
        let now = SampleTime.now.timeIntervalSince(Self.start)
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1), open: true),
            Self.seen(2, by: agent, at: 1, to: Self.place(2), for: now - 60 - 240, open: true, talking: long),
            Self.seen(3, by: agent, at: 2, to: Self.place(3), for: now - 120 - 240, open: true, talking: long),
            Self.seen(4, by: agent, at: 3, to: Self.place(4), for: now - 180 - 600, open: true, talking: long),
        ]
        #expect(try Self.read(bursts) == [
            "3 Claude Code was last seen connected to \(Self.phrase(Self.place(4))) 10 min ago.",
            "2 Claude Code was last seen connected to 2 addresses 4 min ago.",
            "0 Claude Code is connected to \(Self.phrase(Self.place(1))).",
        ])
    }

    // MARK: Kinds of place

    /// Addresses, this Mac's ports and places that are not kept each have lines of their own, by one rule of time.
    @Test func `each kind of place shares lines with its own kind alone`() throws {
        let agent = try Subjects.registered("Claude Code")
        let loopback = try Places.address(.ipv4(127, 0, 0, 1), .notCovered)
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: agent, at: 1, to: Places.thisMac(5432)),
            Self.seen(3, by: agent, at: 2, to: .notKept),
            Self.seen(4, by: agent, at: 3, to: Self.place(2)),
            Self.seen(5, by: agent, at: 4, to: Places.thisMac(8080)),
            Self.seen(6, by: agent, at: 5, to: .notKept),
            Self.seen(7, by: agent, at: 6, to: loopback),
            Self.seen(8, by: agent, at: 30, to: Places.thisMac(8080)),
        ]
        #expect(Self.read(bursts) == [
            "30 Claude Code was connected to a program on this Mac.",
            "2 Claude Code was online.",
            "1 Claude Code was connected to a program on this Mac.",
            "0 Claude Code was connected to 2 addresses.",
        ])
        #expect(Self.lines(bursts).map(\.bursts.count) == [1, 2, 3, 2])
    }

    /// A browser's connections to places that are not kept.
    @Test func `a browser was online, once`() throws {
        let safari = try Subjects.observed("Safari")
        let bursts = [
            Self.seen(1, by: safari, at: 0, to: .ofBrowser),
            Self.seen(2, by: safari, at: 10, to: .ofBrowser),
            Self.seen(3, by: safari, at: 21, to: .ofBrowser),
            Self.seen(4, by: safari, at: 22, to: .ofBrowser, open: true),
            Self.seen(5, by: safari, at: 23, to: .ofBrowser, open: true),
        ]
        #expect(Self.read(bursts) == ["23 Safari is online.", "21 Safari was online.", "0 Safari was online."])
    }

    // MARK: What keeps its own line

    @Test func `what is new, held, stopped or has an amount or a name keeps its own line`() throws {
        let agent = try Subjects.registered("Claude Code")
        let plain = try Self.seen(1, by: agent, at: 0, to: Self.place(1))
        let others = try [
            Self.seen(2, by: agent, at: 1, to: Self.place(2), contact: .known(true)),
            Self.seen(3, by: agent, at: 1, to: Self.place(3), line: .stopped(reason: .lockdown)),
            Self.seen(4, by: agent, at: 1, to: Self.place(4), line: Bursts.hold(.keptStoppedByYou)),
            Bursts.make(id: 5, subject: agent, destination: Self.place(5), first: Self.start.addingTimeInterval(60)),
            Self.seen(6, by: agent, at: 1, to: Destinations.github()),
            Self.seen(7, by: agent, at: 1, to: Destinations.drop()),
            // An address Sight could have had a name for and does not: worth a look.
            Self.seen(8, by: agent, at: 1, to: Self.place(8, .notReported)),
        ]
        for other in others {
            #expect(Self.lines([plain, other]).count == 2, "burst \(other.id.serial)")
        }
        #expect(try Self.read([others[0]]) == [
            "1 New: Claude Code was connected to \(Self.phrase(Self.place(2))) for the first time.",
        ])
    }

    /// The table at 4× and the inspector's list at 16× need every one.
    @Test func `past 1x every burst has its own line`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try (1 ... 3).map { try Self.seen($0, by: agent, at: Double($0), to: Self.place(UInt8($0))) }
        #expect(Self.lines(bursts).count == 1)
        #expect(Self.lines(bursts, depth: .detail).count == 3)
        #expect(try Self.read(bursts, depth: .inspect) == (1 ... 3).reversed().map {
            try "\($0) Claude Code was connected to \(Self.phrase(Self.place(UInt8($0))))."
        })
    }

    // MARK: The verb

    /// A day that counts amounts and holds a time of addresses alone, as when a source that sees less stood in for a
    /// while: its addresses share lines, in the words of the rest of the day, and what has a name or an amount to come
    /// keeps its own.
    @Test func `on a day with amounts addresses share a line in the day's own words, and nothing else does`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: agent, at: 1, to: Self.place(2)),
            Self.seen(3, by: agent, at: 2, to: Places.thisMac(5432)),
            Self.seen(4, by: agent, at: 14, to: Places.thisMac(5432)),
            Self.seen(5, by: agent, at: 15, to: Self.place(3), open: true),
            Self.seen(6, by: agent, at: 16, to: Self.place(4), open: true),
            Self.seen(7, by: agent, at: 40, to: .notKept),
            Self.seen(8, by: agent, at: 41, to: .notKept),
        ]
        #expect(Self.read(bursts, .talking) == [
            "41 Claude Code talked to an address.",
            "40 Claude Code talked to an address.",
            "16 Claude Code is talking to 2 addresses.",
            "14 Claude Code talked to a program on this Mac.",
            "2 Claude Code talked to a program on this Mac.",
            "0 Claude Code talked to 2 addresses.",
        ])
    }
}
