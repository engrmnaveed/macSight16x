// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Where a connection went, and how far its name may be trusted.
struct DestinationTests {
    // MARK: Helpers

    static func host(_ text: String) throws -> HostName {
        try #require(HostName(ObservedString(text)), "not a host name")
    }

    static func bound(_ text: String) throws -> Destination.BoundName {
        try Destination.BoundName(host: host(text), source: .flow)
    }

    static func service(
        _ key: String,
        _ name: String,
        host text: String?,
        category: String
    ) throws -> Destination {
        let host: Observed<Destination.BoundName> = try text.map { try .known(bound($0)) } ?? .unknown(.notReported)
        return try Destination(
            naming: .service(ServiceKey(key), name: ServiceName(validated: ObservedString(name)), host: host),
            claim: nil,
            category: CategoryKey(category),
            ownerKnown: true
        )
    }

    // MARK: The sample day's destinations

    /// One destination of the copy guide's sample day (§8), built as an adapter would.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let build: @Sendable () throws -> Destination

        var testDescription: String {
            name
        }
    }

    static let samples: [Sample] = [
        Sample(name: "Anthropic, a model provider") {
            try service("anthropic", "Anthropic", host: "api.anthropic.com", category: "model-providers")
        },
        Sample(name: "GitHub, code hosting") {
            try service("github", "GitHub", host: "github.com", category: "code-hosting")
        },
        Sample(name: "npm, a package registry") {
            try service("npm", "npm", host: "registry.npmjs.org", category: "package-registries")
        },
        Sample(name: "Toolchain telemetry, analytics, whose owner is not known") {
            try Destination(
                naming: .service(
                    ServiceKey("toolchain-telemetry"),
                    name: ServiceName(validated: ObservedString("Toolchain telemetry")),
                    host: .known(bound("telemetry.toolchain.example"))
                ),
                claim: nil,
                category: CategoryKey("analytics"),
                ownerKnown: false
            )
        },
        Sample(name: "files.drop.example, a name Sight does not recognize") {
            try Destination(
                naming: .host(bound("files.drop.example")),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
        },
        Sample(name: "203.0.113.42, an address with no name") {
            Destination(
                naming: .address(.ipv4(203, 0, 113, 42), nameUnknown: .notReported),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
        },
        Sample(name: "an address whose names are not covered") {
            Destination(
                naming: .address(.ipv4(198, 51, 100, 10), nameUnknown: .notCovered),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
        },
        Sample(name: "Postgres on this Mac, port 5432") {
            Destination(
                naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
        },
        Sample(name: "this Mac, with no service named for its port") {
            Destination(naming: .thisMac(name: nil, port: .known(3000)), claim: nil, category: nil, ownerKnown: false)
        },
    ]

    @Test(arguments: samples)
    func `every destination of the sample day can be made`(_ sample: Sample) throws {
        _ = try sample.build()
    }

    @Test func `a service keeps its key, its name, its host and its category`() throws {
        let destination = try Self.service("npm", "npm", host: "registry.npmjs.org", category: "package-registries")
        guard case let .service(key, name, host) = destination.naming else {
            Issue.record("not a service")
            return
        }
        #expect(try key == ServiceKey("npm"))
        #expect(name.text.untrusted == "npm")
        #expect(try host == .known(Self.bound("registry.npmjs.org")))
        #expect(try destination.category == CategoryKey("package-registries"))
        #expect(destination.ownerKnown)
        #expect(destination.claim == nil)
    }

    // MARK: Unknown stays unknown

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `an address with no name keeps why`(_ reason: UnknownReason) {
        let naming = Destination.Naming.address(.ipv4(203, 0, 113, 42), nameUnknown: reason)
        guard case let .address(_, kept) = naming else {
            Issue.record("not an address")
            return
        }
        #expect(kept == reason)
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a service whose host or port is not known keeps why`(_ reason: UnknownReason) throws {
        let service = try Destination.Naming.service(
            ServiceKey("anthropic"),
            name: ServiceName(validated: ObservedString("Anthropic")),
            host: .unknown(reason)
        )
        guard case let .service(_, _, host) = service else {
            Issue.record("not a service")
            return
        }
        #expect(host.unknownReason == reason)

        let thisMac = Destination.Naming.thisMac(name: nil, port: .unknown(reason))
        guard case let .thisMac(_, port) = thisMac else {
            Issue.record("not this Mac")
            return
        }
        #expect(port.unknownReason == reason)
        #expect(port != .known(0))
    }

    // MARK: A claimed name is kept apart from the destination's name

    @Test(arguments: NameSource.allCases)
    func `a name is bound or claimed by its source, never both and never neither`(_ source: NameSource) throws {
        let host = try Self.host("files.drop.example")
        let isBound = NameBinding(source) == .bound
        let bound = Result { try Destination.BoundName(host: host, source: source) }
        let claimed = Result { try Destination.ClaimedName(host: host, source: source, mayBeCover: false) }
        #expect(bound.isSuccess == isBound)
        #expect(claimed.isSuccess == !isBound)
        if !isBound {
            #expect(throws: InputRefusal.nameIsClaimed) { try Destination.BoundName(host: host, source: source) }
        } else {
            #expect(throws: InputRefusal.nameIsBound) {
                try Destination.ClaimedName(host: host, source: source, mayBeCover: false)
            }
        }
    }

    @Test func `the name a program supplies cannot be made a destination's name`() throws {
        let host = try Self.host("api.anthropic.com")
        for source in [NameSource.tlsClientHello, .dnsAnswer] {
            #expect(throws: InputRefusal.nameIsClaimed) { try Destination.BoundName(host: host, source: source) }
        }
    }

    @Test func `a claim is carried apart, beside an address with no name`() throws {
        let claim = try Destination.ClaimedName(
            host: Self.host("api.anthropic.com"),
            source: .tlsClientHello,
            mayBeCover: false
        )
        let destination = Destination(
            naming: .address(.ipv4(203, 0, 113, 42), nameUnknown: .notReported),
            claim: claim,
            category: nil,
            ownerKnown: false
        )
        #expect(destination.claim == claim)
        guard case let .address(_, reason) = destination.naming else {
            Issue.record("the claim changed the destination's naming")
            return
        }
        #expect(reason == .notReported)
    }

    /// A claim that may stand in for a hidden name: only a TLS server name can.
    @Test(arguments: NameSource.allCases)
    func `only a TLS server name can be marked as one that may stand in for a hidden one`(_ source: NameSource) throws {
        let host = try Self.host("cover.example")
        let result = Result { try Destination.ClaimedName(host: host, source: source, mayBeCover: true) }
        switch source {
        case .tlsClientHello:
            #expect(try result.get().mayBeCover)
        case .dnsAnswer:
            #expect(throws: InputRefusal.coverNotFromTLS) { try result.get() }
        case .flow:
            // A name tied to the address is not a claim at all.
            #expect(throws: InputRefusal.nameIsBound) { try result.get() }
        }
    }

    // MARK: Printing

    @Test func `printing a destination shows no host and no address`() throws {
        let claim = try Destination.ClaimedName(
            host: Self.host("do-not-print.example"),
            source: .tlsClientHello,
            mayBeCover: true
        )
        let destinations = try [
            Destination(
                naming: .address(.ipv4(203, 0, 113, 42), nameUnknown: .notReported),
                claim: claim,
                category: nil,
                ownerKnown: false
            ),
            Self.service(
                "anthropic",
                "do-not-print-service",
                host: "do-not-print.example",
                category: "model-providers"
            ),
            Destination(
                naming: .host(Self.bound("do-not-print.example")),
                claim: nil,
                category: nil,
                ownerKnown: false
            ),
        ]
        for destination in destinations {
            var dumped = ""
            dump(destination, to: &dumped)
            var namingDumped = ""
            dump(destination.naming, to: &namingDumped)
            for output in [dumped, namingDumped, "\(destination)", String(reflecting: destination.naming)] {
                #expect(!output.contains("do-not-print"))
                #expect(!output.contains("203.0.113.42"))
                #expect(!output.contains("3405803818"))
            }
            #expect(String(describing: destination) == "<destination>")
            #expect(String(describing: destination.naming) == "<destination naming>")
            #expect(Mirror(reflecting: destination).children.isEmpty)
        }
    }

    @Test func `printing a name that is bound or claimed shows no host`() throws {
        let host = try Self.host("do-not-print.example")
        let bound = try Destination.BoundName(host: host, source: .flow)
        let claimed = try Destination.ClaimedName(host: host, source: .tlsClientHello, mayBeCover: true)
        for printed in [bound as Any, claimed as Any] {
            var dumped = ""
            dump(printed, to: &dumped)
            for output in [dumped, "\(printed)", String(reflecting: printed)] {
                #expect(!output.contains("do-not-print"))
            }
        }
    }

    @Test func `printing a service name shows no text`() {
        let name = ServiceName(validated: ObservedString("do-not-print-service"))
        var dumped = ""
        dump(name, to: &dumped)
        #expect(String(describing: name) == "<service name>")
        #expect(!dumped.contains("do-not-print"))
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self {
            true
        } else {
            false
        }
    }
}
