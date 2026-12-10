// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// The index on its own, made from services built here rather than read from a file.
@Suite("Knowledge base index")
struct DestinationIndexTests {
    static func service(_ key: String, domains: [String], shared: [String] = []) throws -> DestinationService {
        try DestinationService(
            key: DestinationServiceKey(checked: key),
            name: ObservedString(key),
            owner: ObservedString("Example Owner"),
            category: .analytics,
            summary: ObservedString("An example."),
            domains: domains.map { try HostName(written: $0) },
            sharedDomains: shared.map { try HostName(written: $0) }
        )
    }

    @Test func `a match gives the service's place, its domain and whether it is shared`() throws {
        let services = try [
            Self.service("first", domains: ["a.example", "b.example"], shared: ["s.pages.example"]),
            Self.service("second", domains: ["x.a.example"]),
        ]
        let index = try DestinationIndex(services, everyMatchShared: false)

        let shared = try #require(index.longestMatch(host("www.s.pages.example")))
        #expect(shared.service == 0)
        #expect(shared.domain(in: services).untrusted == "s.pages.example")
        #expect(shared.isShared)
        let nested = try #require(index.longestMatch(host("y.x.a.example")))
        #expect(nested.service == 1)
        #expect(nested.domain(in: services).untrusted == "x.a.example")
        #expect(!nested.isShared)
        let second = try #require(index.longestMatch(host("b.example")))
        #expect(second.domain(in: services).untrusted == "b.example")
        #expect(try index.longestMatch(host("example")) == nil)
        #expect(try index.longestMatch(host("c.example")) == nil)
    }

    @Test func `with every match shared, a domain's match is shared too`() throws {
        let services = try [Self.service("first", domains: ["a.example"])]
        let index = try DestinationIndex(services, everyMatchShared: true)

        #expect(try index.longestMatch(host("a.example"))?.isShared == true)
    }

    @Test func `a service with more domains than an entry can count is refused, not trapped`() throws {
        let many = (0 ... Int(UInt16.max)).map { "d\($0).example" }
        let services = try [Self.service("first", domains: many)]

        #expect(throws: DestinationRefusal.tooManyDomains) {
            try DestinationIndex(services, everyMatchShared: false)
        }
        #expect(throws: Never.self) {
            try DestinationIndex([Self.service("first", domains: Array(many.dropLast()))], everyMatchShared: false)
        }
    }
}
