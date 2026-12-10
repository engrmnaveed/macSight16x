// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// A public suffix list that was refused or not read never passes as "not a suffix" (destinations.md §6.5): the file
/// is still read and its services still named, but no domain could be checked, so every match is shared and no host is
/// given a registrable domain.
@Suite("Knowledge base with no public suffix list")
struct DestinationSuffixCheckTests {
    static let unknownLists: [(String, PublicSuffixList)] = [
        ("refused for its digest", FixtureSuffixes.refused),
        ("not read", .notRead),
        ("refused for a rule", SuffixFixture.list(icann: ["example", "Example.test"])),
    ]

    @Test func `the fixture lists stand for what they say`() {
        #expect(FixtureSuffixes.list.refusal == nil)
        #expect(FixtureSuffixes.refused.refusal == .digestMismatch)
        #expect(PublicSuffixList.notRead.refusal == .notRead)
        #expect(SuffixFixture.list(icann: ["example", "Example.test"]).refusal == .upperCase)
    }

    @Test(arguments: unknownLists)
    func `a file is read and says its domains were not checked, and why`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        let knowledge = try KnowledgeFile.read(DestinationLookupTests.file, suffixes: list)

        #expect(knowledge.services.count == 4, "\(name)")
        #expect(try knowledge.suffixCheck == .notChecked(#require(list.refusal)), "\(name)")
    }

    @Test(arguments: unknownLists)
    func `every match is then shared, so that it never widens a scope`(_ name: String, list: PublicSuffixList) throws {
        let knowledge = try KnowledgeFile.read(DestinationLookupTests.file, suffixes: list)

        for host in ["code.example", "api.code.example", "models.cloud.example", "x.registry.test", "a.pages.example"] {
            guard case let .service(match) = knowledge.lookUp(ObservedString(host)) else {
                Issue.record("\(host) not named, \(name)")
                continue
            }
            #expect(match.isShared, "\(host), \(name)")
        }
    }

    @Test(arguments: unknownLists)
    func `a host no service names has a registrable domain that is not known, never none`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        let knowledge = try KnowledgeFile.read(DestinationLookupTests.file, suffixes: list)

        for host in ["files.drop.example", "example", "co.example", "localhost"] {
            #expect(knowledge.lookUp(ObservedString(host)) == .notRecognized(.notKnown), "\(host), \(name)")
        }
    }

    @Test(arguments: unknownLists)
    func `a suffix that a known list would refuse is read, and its matches are shared`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        let file = KnowledgeFile.with(KnowledgeFile.service(
            domains: ["co.example"],
            sharedDomains: ["any.wild.example"]
        ))
        let knowledge = try KnowledgeFile.read(file, suffixes: list)

        #expect(KnowledgeFile.refusal(file) == .publicSuffix)
        guard case let .service(match) = knowledge.lookUp(ObservedString("shop.co.example")) else {
            Issue.record("not named, \(name)")
            return
        }
        #expect(match.isShared, "\(name)")
    }

    static let stillRefused: [RefusalCase] = [
        RefusalCase(
            "a domain that is not a host name",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["a..b"])),
            .badDomain
        ),
        RefusalCase(
            "a label in Punycode",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["xn--a.example"])),
            .reservedLabel
        ),
        RefusalCase(
            "a special-use name",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["code.local"])),
            .specialUseName
        ),
        RefusalCase(
            "a domain twice",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["a.example", "a.example"])),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain under another of its service",
            KnowledgeFile.with(KnowledgeFile.service(domains: ["a.example", "b.a.example"])),
            .nestedDomain
        ),
        RefusalCase("another kind of file", KnowledgeFile.file(kind: "agents"), .wrongFileKind),
    ]

    @Test(arguments: stillRefused)
    func `every rule that needs no list still refuses`(_ fault: RefusalCase) {
        for (name, list) in Self.unknownLists {
            #expect(KnowledgeFile.refusal(fault.file, suffixes: list) == fault.refusal, "\(fault.name), \(name)")
        }
    }

    @Test func `with a list in use, a match through a domain is not shared`() throws {
        let knowledge = try KnowledgeFile.read(DestinationLookupTests.file)

        guard case let .service(match) = knowledge.lookUp(ObservedString("code.example")) else {
            Issue.record("not named")
            return
        }
        #expect(!match.isShared)
        #expect(knowledge.suffixCheck == .checked)
    }

    @Test func `a knowledge base that lists nothing says the list was not checked when it was not known`() {
        let empty = DestinationKnowledgeBase.listingNothing(suffixes: .notRead)

        #expect(empty.suffixCheck == .notChecked(.notRead))
        #expect(empty.lookUp(ObservedString("code.example")) == .notRecognized(.notKnown))
    }
}
