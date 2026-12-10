// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The stand-in knowledge base: what it refuses, and its longest-match lookup.
@Suite("Destination classes")
struct DestinationClassesTests {
    static func refusal(_ make: () throws(CompileRefusal) -> DestinationClasses) -> CompileRefusal? {
        do {
            _ = try make()
            return nil
        } catch {
            return error
        }
    }

    static func service(
        _ key: String,
        domains: [String] = [],
        shared: [String] = [],
        blocks: [String] = [],
        ports: [PortRange] = []
    ) throws(CompileRefusal) -> DestinationClasses.Service {
        try DestinationClasses.Service(
            key: try! ServiceKey(key),
            category: try! CategoryKey("analytics"),
            domains: domains.map(Fixture.domain),
            sharedDomains: shared.map(Fixture.domain),
            blocks: blocks.map(Address.range),
            ports: ports
        )
    }

    @Test func `two services with one key are refused`() {
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", domains: ["a.example"]), Self.service("one", domains: ["b.example"]),
            ])
        } == .serviceListedTwice)
    }

    @Test func `a domain or block listed twice, in one service or in two, is refused`() {
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(
                identity: .none,
                services: [Self.service("one", domains: ["a.example", "a.example"])]
            )
        } == .destinationListedTwice)
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", domains: ["a.example"]), Self.service("two", shared: ["a.example"]),
            ])
        } == .destinationListedTwice)
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", blocks: ["192.0.2.0/24"]), Self.service("two", blocks: ["192.0.2.0/24"]),
            ])
        } == .destinationListedTwice)
        // A block and the same block written as the IPv6 block it maps are one block.
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", blocks: ["192.0.2.0/24", "::ffff:192.0.2.0/120"]),
            ])
        } == .destinationListedTwice)
        // A service is refused on its own too, before any knowledge base holds it.
        #expect(throws: CompileRefusal.destinationListedTwice) {
            try Self.service("one", domains: ["a.example"], shared: ["a.example"])
        }
        #expect(throws: CompileRefusal.destinationListedTwice) {
            try Self.service("one", blocks: ["192.0.2.0/24", "::ffff:192.0.2.0/120"])
        }
        // Nested domains and blocks are fine: the longest match wins.
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", domains: ["a.example"], blocks: ["192.0.2.0/24"]),
                Self.service("two", domains: ["b.a.example"], blocks: ["192.0.2.0/25"]),
            ])
        } == nil)
    }

    @Test func `a service with no destination is refused`() {
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [Self.service("one")])
        } == .serviceWithoutDestinations)
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [Self.service("one", shared: ["a.example"])])
        } == nil)
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [Self.service("one", blocks: ["192.0.2.0/24"])])
        } == nil)
    }

    @Test func `more than four port ranges are refused, after repeats are merged`() {
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", domains: ["a.example"], ports: (1 ... 5).map { PortRange(UInt16($0)) }),
            ])
        } == .tooManyPortRanges)
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: [
                Self.service("one", domains: ["a.example"], ports: [1, 2, 3, 4, 4, 1].map { PortRange(UInt16($0)) }),
            ])
        } == nil)
    }

    @Test func `more services than the table holds are refused`() throws {
        let services = try (0 ... TableSection.services.maximumCount).map { index throws(CompileRefusal) in
            try Self.service("s\(index)", domains: ["s\(index).example"])
        }
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: services)
        } == .tooManyRecords(.services))
        #expect(Self.refusal { () throws(CompileRefusal) in
            try DestinationClasses(identity: .none, services: Array(services.dropLast()))
        } == nil)
    }

    @Test func `a name matches its longest domain, shared or not`() {
        let classes = TableFixture.classes
        func match(_ text: String) -> String? {
            classes.match(TableFixture.observed(text)).map { $0.service.key.rawValue + ($0.isShared ? " shared" : "") }
        }
        #expect(match("code.example") == "example-code-host")
        #expect(match("git.code.example") == "example-code-host")
        #expect(match("api.code.example") == "example-analytics")
        #expect(match("v2.api.code.example") == "example-analytics")
        #expect(match("me.pages.example") == "example-code-host shared")
        #expect(match("Docs.Example.") == "example-docs")
        #expect(match("evilcode.example") == nil)
        #expect(match("example") == nil)
        #expect(DestinationClasses.none.match(TableFixture.observed("code.example")) == nil)
    }

    @Test func `an identity keeps the first 8 bytes of the digest and needs at least 8`() {
        #expect(DestinationClasses.Identity(sequence: 1, digest: [1, 2, 3, 4, 5, 6, 7]) == nil)
        #expect(DestinationClasses.Identity(sequence: 1, digest: Array(1 ... 32))?.digestPrefix == Array(1 ... 8))
        #expect(DestinationClasses.Identity.none.digestPrefix == [UInt8](repeating: 0, count: 8))
    }
}
