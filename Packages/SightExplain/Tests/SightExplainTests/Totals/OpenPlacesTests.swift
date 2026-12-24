// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Where an actor's open connections go, as a day of looks says it after "Connected to": one place by its own words,
/// and several by how many there are, counted as the Agents list counts them.
struct OpenPlacesTests {
    static func address(_ last: UInt8) throws -> Destination {
        try Places.address(.ipv4(198, 51, 100, last), .notCovered)
    }

    /// The open places of an actor with a connection open to each of these, seen by looking.
    static func places(_ destinations: [Destination]) throws -> OpenPlaces? {
        let agent = try Sessions.claudeCode()
        return try GlanceSampledTests.today(destinations.map { GlanceSampledTests.looked(agent, to: $0) }).open(agent)
    }

    @Test func `one place has its own words, and several are counted, with no at least`() throws {
        let host = try Places.host("files.drop.example")
        let cases: [([Destination], String)] = try [
            ([Self.address(10)], "198.51.100.10"),
            ([Self.address(10), Self.address(10)], "198.51.100.10"),
            ([Places.address(.ipv4(192, 168, 1, 20), .notCovered)], "an address on a private network (192.168.1.20)"),
            ([Places.thisMac(5432)], "a program on this Mac"),
            ([Places.service("svc-a")], "svc-a"),
            ([host], "files.drop.example"),
            ([.notKept], "an address"),
            ([.notKept, .notKept], "an address"),
            ([Self.address(10), Self.address(11), Self.address(12)], "3 addresses"),
            ([Places.service("svc-a"), Self.address(10)], "1 service and 1 address"),
            ([Places.service("svc-a"), host, Self.address(10), Self.address(11)], "2 services and 2 addresses"),
        ]
        for (destinations, words) in cases {
            for destinations in [destinations, destinations.reversed()] {
                let places = try #require(try Self.places(destinations))
                #expect(Sentence(body: places.phrase(Sessions.context)).text == words)
            }
        }
        #expect(try Self.places([]) == nil)
    }

    /// A place that is not kept may be any, one of those that are among them.
    @Test func `beside one that is not kept, how many there are is at least`() throws {
        let one = try Self.places([Self.address(10), .notKept])
        #expect(one?.phrase(Sessions.context) == "at least 1 address")
        let two = try Self.places([.notKept, Self.address(10), Self.address(11)])
        #expect(two?.phrase(Sessions.context) == "at least 2 addresses")
    }

    /// The figures of the day are of many looks, between which one may have been missed. This one is of the look that
    /// found the connections open, which misses none that is.
    @Test func `the least there were in a day is what one look found, whole`() throws {
        let agent = try Sessions.claudeCode()
        let today = try GlanceSampledTests.today([10, 11].map { try GlanceSampledTests.looked(agent, $0) })
        #expect(today.actor(agent)?.totals.addresses.exact == nil)
        #expect(today.open(agent)?.sum.ofOneLook.addressCount == Figure(exactly: 2))
    }
}
