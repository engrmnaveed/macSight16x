// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// One domain of a service under another of the same service (destinations.md §6.1): a service's own domain may sit
/// beneath its own shared domain, as `www.fastly.net` beneath `fastly.net`; the three other nestings are refused. Which
/// list each domain is in decides it, never whether a match is shared, which every unknown list makes true.
@Suite("Knowledge base domains nested within one service")
struct DestinationNestingTests {
    /// Every list a file may be read against: the fixture list in use, and each kind of unknown list.
    static let everyList: [(String, PublicSuffixList)] = [("known", FixtureSuffixes.list)]
        + DestinationSuffixCheckTests.unknownLists

    /// Files whose one service lists an own domain beneath its own shared domain.
    static let ownUnderShared: [(String, FixtureJSON)] = [
        (
            "one label beneath",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["www.edge.example"], sharedDomains: ["edge.example"]))
        ),
        (
            "far beneath, with another own domain beside",
            KnowledgeFile.with(KnowledgeFile.service(
                domains: ["code.example", "a.b.c.edge.example"],
                sharedDomains: ["edge.example"]
            ))
        ),
        (
            "beneath a shared domain under a private suffix",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["mine.pages.example"], sharedDomains: ["pages.example"]))
        ),
        (
            "with another service's domain between",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "outer", domains: ["a.b.edge.example"], sharedDomains: ["edge.example"]),
                KnowledgeFile.service(key: "middle", domains: ["b.edge.example"]),
            ])
        ),
    ]

    @Test(arguments: everyList)
    func `an own domain beneath its own shared domain is read, whether the list is known or not`(
        _ name: String,
        list: PublicSuffixList
    ) {
        for (shape, file) in Self.ownUnderShared {
            #expect(KnowledgeFile.refusal(file, suffixes: list) == nil, "\(shape), \(name)")
        }
    }

    @Test(arguments: everyList)
    func `a host matches the own domain beneath, and the shared domain beside it`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        let knowledge = try KnowledgeFile.read(Self.ownUnderShared[0].1, suffixes: list)
        let known = list.refusal == nil

        for (host, domain, isShared) in [
            ("www.edge.example", "www.edge.example", !known),
            ("a.www.edge.example", "www.edge.example", !known),
            ("customer.edge.example", "edge.example", true),
            ("edge.example", "edge.example", true),
        ] {
            guard case let .service(match) = knowledge.lookUp(ObservedString(host)) else {
                Issue.record("\(host) not named, \(name)")
                continue
            }
            #expect(match.matchedDomain.untrusted == domain, "\(host), \(name)")
            #expect(match.isShared == isShared, "\(host), \(name)")
        }
        let scoped = knowledge.scopeDomains(of: DestinationServiceKey(checked: "example-code-host"))
        #expect(scoped.map(\.untrusted) == (known ? ["www.edge.example"] : []), "\(name)")
    }

    /// The three nestings that stay refused, each in both orders of listing.
    static let refused: [RefusalCase] = [
        RefusalCase(
            "an own domain under its own domain",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["edge.example", "www.edge.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "an own domain under its own domain, listed first",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["www.edge.example", "edge.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain under its own shared domain",
            KnowledgeFile.with(KnowledgeFile.service(
                domains: ["code.example"],
                sharedDomains: ["edge.example", "www.edge.example"]
            )),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain under its own shared domain, listed first",
            KnowledgeFile.with(KnowledgeFile.service(
                domains: ["code.example"],
                sharedDomains: ["www.edge.example", "edge.example"]
            )),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain under its own domain",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["edge.example"], sharedDomains: ["www.edge.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain far under its own domain",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["edge.example"], sharedDomains: ["a.b.edge.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "an own domain beneath its own shared domain and above another own domain",
            KnowledgeFile.with(KnowledgeFile.service(
                domains: ["www.edge.example", "a.www.edge.example"],
                sharedDomains: ["edge.example"]
            )),
            .nestedDomain
        ),
    ]

    @Test(arguments: refused)
    func `each other nesting is refused, whether the list is known or not`(_ fault: RefusalCase) {
        for (name, list) in Self.everyList {
            #expect(KnowledgeFile.refusal(fault.file, suffixes: list) == fault.refusal, "\(fault.name), \(name)")
        }
    }

    @Test func `the index decides by each domain's list, not by whether its matches are shared`() throws {
        let allowed = try [DestinationIndexTests.service("a", domains: ["www.edge.example"], shared: ["edge.example"])]
        let refused = try [
            DestinationIndexTests.service("a", domains: ["edge.example", "www.edge.example"]),
            DestinationIndexTests.service("a", domains: ["code.example"], shared: ["edge.example", "www.edge.example"]),
            DestinationIndexTests.service("a", domains: ["edge.example"], shared: ["www.edge.example"]),
        ]

        for everyMatchShared in [false, true] {
            #expect(throws: Never.self) { try DestinationIndex(allowed, everyMatchShared: everyMatchShared) }
            for service in refused {
                #expect(throws: DestinationRefusal.nestedDomain) {
                    try DestinationIndex([service], everyMatchShared: everyMatchShared)
                }
            }
        }
    }
}
