// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The addresses a line at 1× opens to, each with when it was seen (`ConnectionLine.addresses`).
struct ConnectionAddressesTests {
    typealias Sharing = ConnectionSharingTests

    /// An address as read: its text, and the minutes after the start it was first and last seen at.
    struct Read: Equatable {
        let text: String
        let first: Double
        let last: Double?

        init(_ text: String, _ first: Double, _ last: Double?) {
            self.text = text
            self.first = first
            self.last = last
        }
    }

    static func read(_ line: ConnectionLine?) -> [Read]? {
        line?.addresses?.listed.map { address in
            Read(
                address.text,
                address.first.timeIntervalSince(Sharing.start) / 60,
                address.last.map { $0.timeIntervalSince(Sharing.start) / 60 }
            )
        }
    }

    private static func only(_ bursts: [Burst], _ verb: ConnectionVerb = .connected) throws -> ConnectionLine {
        let lines = Sharing.lines(bursts, verb)
        return try #require(lines.count == 1 ? lines.first : nil)
    }

    /// The one first seen last is at the top, as the timeline's newest line is, whatever order the bursts come in.
    @Test func `each address of a line has when it was first and last seen`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Sharing.seen(1, by: agent, at: 0, to: Sharing.place(1), for: 60),
            Sharing.seen(2, by: agent, at: 5, to: Sharing.place(2), for: 600),
            Sharing.seen(3, by: agent, at: 6, to: Sharing.place(3), for: 0),
            Sharing.seen(4, by: agent, at: 50, to: Sharing.place(1), for: 30 * 60),
        ]
        let read = [
            Read("198.51.100.3", 6, 6), Read("198.51.100.2", 5, 15), Read("198.51.100.1", 0, 80),
        ]
        #expect(try Self.read(Self.only(bursts)) == read)
        #expect(try Self.read(Self.only(bursts.reversed())) == read)
        #expect(try Self.only(bursts).addresses?.more == nil)
    }

    /// As many as the line counts: two forms of one address are one, and one that a server names by its IPv4 form is
    /// written so.
    @Test func `the addresses are those the line counts`() throws {
        let agent = try Subjects.registered("Claude Code")
        let mapped = try Places.address(.ipv6(high: 0, low: 0x0000_FFFF_C633_6401), .notCovered)
        let six = try Places.address(.ipv6(high: 0x2001_0DB8_0000_0000, low: 1), .notCovered)
        let line = try Self.only([
            Sharing.seen(1, by: agent, at: 0, to: Sharing.place(1), for: 0),
            Sharing.seen(2, by: agent, at: 3, to: mapped, for: 0),
            Sharing.seen(3, by: agent, at: 4, to: six, for: 0),
        ])
        #expect(line.sentence.text == "Claude Code was connected to 2 addresses.")
        #expect(Self.read(line) == [Read("2001:db8::1", 4, 4), Read("198.51.100.1", 0, 3)])
    }

    /// While a connection is open nobody knows when it was last seen for good.
    @Test func `an address that is open has no last time, and one not seen lately has`() throws {
        let agent = try Subjects.registered("Claude Code")
        let open = try [1, 2].map {
            try Sharing.seen(UInt64($0), by: agent, at: Double($0), to: Sharing.place(UInt8($0)), open: true)
        }
        #expect(try Self.read(Self.only(open)) == [Read("198.51.100.2", 2, nil), Read("198.51.100.1", 1, nil)])
        // Both last seen four minutes before now, the first a quarter of a minute earlier.
        let past = Burst.Talking.through(Sharing.start)
        let last = SampleTime.now.timeIntervalSince(Sharing.start) / 60 - 4
        let unseen = try [(1, last - 0.25), (2, last)].map { minute, last in
            try Sharing.seen(
                UInt64(minute), by: agent, at: Double(minute), to: Sharing.place(UInt8(minute)),
                for: (last - Double(minute)) * 60, open: true, talking: past
            )
        }
        #expect(try Self.read(Self.only(unseen))
            == [Read("198.51.100.2", 2, last), Read("198.51.100.1", 1, last - 0.25)])
    }

    /// A line of one address shows it, and what is on this Mac or not kept has none to show.
    @Test func `a line with no more to show has no addresses`() throws {
        let agent = try Subjects.registered("Claude Code")
        let cases: [[Destination]] = try [
            [Sharing.place(1), Sharing.place(1)],
            [Places.thisMac(5432), Places.thisMac(8080)],
            [.notKept, .notKept],
            [.ofBrowser, .ofBrowser],
        ]
        for places in cases {
            let bursts = places.enumerated().map { place, destination in
                Sharing.seen(UInt64(place + 1), by: agent, at: Double(place), to: destination)
            }
            #expect(try Self.only(bursts).addresses == nil, "\(places.count)")
        }
        let services = try [
            Bursts.make(id: 1, subject: agent, destination: Destinations.github(), bytes: .unknown(.notCovered)),
            Bursts.make(id: 2, subject: agent, destination: Destinations.npm(), bytes: .unknown(.notCovered)),
        ]
        #expect(Sharing.lines(services, .talking).allSatisfy { $0.addresses == nil }, "names say it all")
    }

    /// An open line has a limit, as a program's row of Network's list has, and says how many it leaves out.
    @Test(arguments: [(100, nil), (101, "1 more address"), (250, "150 more addresses")] as [(Int, String?)])
    func `no line opens to more than a hundred, and it says how many more there are`(count: Int, more: String?) throws {
        let agent = try Subjects.registered("Claude Code")
        let line = try Self.only((1 ... count).map { number in
            try Sharing.seen(
                UInt64(number), by: agent, at: Double(number) / 5,
                to: Places.address(.ipv4(198, 51, 100, UInt8(number)), .notCovered)
            )
        })
        let addresses = try #require(line.addresses)
        #expect(addresses.listed.count == 100 && ConnectionAddresses.most == ProgramRow.placesOpened)
        #expect(addresses.listed.first?.text == "198.51.100.\(count)", "the newest are listed")
        #expect(addresses.more?.text == more)
        #expect(line.sentence.text == "Claude Code was connected to \(count) addresses.")
    }

    /// Past 1× every burst has a line of its own, which names its place.
    @Test func `past 1x no line has addresses under it`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try (1 ... 3).map {
            try Sharing.seen($0, by: agent, at: Double($0), to: Sharing.place(UInt8($0)))
        }
        #expect(Sharing.lines(bursts, depth: .detail).allSatisfy { $0.addresses == nil })
    }

    @Test func `printing the addresses shows none`() throws {
        let agent = try Subjects.registered("Claude Code")
        let addresses = try #require(try Self.only((1 ... 2).map {
            try Sharing.seen($0, by: agent, at: Double($0), to: Sharing.place(UInt8($0)))
        }).addresses)
        var dumped = ""
        dump(addresses, to: &dumped)
        for text in ["\(addresses)", String(reflecting: addresses), dumped, "\(addresses.listed)"] {
            #expect(!text.contains("198.51.100"))
        }
    }
}
