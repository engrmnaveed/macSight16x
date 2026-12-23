// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a count of services makes of a place (the lead's ruling on the Agents list's feed): a place with a name is a
/// service, an address with none is not, and a place not kept is neither.
struct DestinationCountingTests {
    static let address = InternetAddress.ipv4(203, 0, 113, 1)

    @Test func `a place with a name is a service`() throws {
        let named = try [
            Places.service("svc-a"),
            Places.service("svc-a", host: "api.a.example"),
            Places.host("api.b.example"),
            Places.thisMac(5432),
        ]
        for place in named {
            #expect(place.naming.counted == .service)
        }
    }

    /// The same address in its IPv6 form, or without a name for another reason, is the same address.
    @Test func `an address with no name is an address, once`() throws {
        // ::ffff:203.0.113.1
        let mapped = InternetAddress.ipv6(high: 0, low: 0xFFFF_CB00_7101)
        let places = try [
            Places.address(Self.address, .notReported), Places.address(Self.address, .notCovered),
            Places.address(mapped),
        ]
        for place in places {
            #expect(place.naming.counted == .address(Self.address))
        }
    }

    /// A name the program sent is its claim and not the address's: it makes no service of it.
    @Test func `a name only claimed makes an address no service`() throws {
        let claimed = try Places.address(Self.address, claim: "api.a.example")
        #expect(claimed.claim != nil)
        #expect(claimed.naming.counted == .address(Self.address))
    }

    @Test func `a place not kept is in no count, and nothing of a place is printed`() throws {
        #expect(Destination.notKept.naming.counted == .notKept)
        let counted = try Places.address(Self.address).naming.counted
        var dumped = ""
        dump(counted, to: &dumped)
        #expect(!"\(counted) \(dumped)".contains("203"))
    }
}
