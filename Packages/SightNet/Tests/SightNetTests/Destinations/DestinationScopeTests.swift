// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// What a scope on a category or a service stands for (destinations.md §6.4): only the services' own domains, never a
/// shared domain, and nothing at all unless every domain was checked against the public suffix list.
@Suite("Knowledge base scopes")
struct DestinationScopeTests {
    static let knowledge = DestinationLookupTests.knowledge

    static func texts(_ names: [HostName]) -> [String] {
        names.map(\.untrusted)
    }

    @Test func `a category stands for the own domains of its services, in the file's order, and no shared domain`() {
        let codeHosting = Self.texts(Self.knowledge.scopeDomains(in: .codeHosting))
        #expect(codeHosting == ["code.example", "codeusercontent.example"])
        #expect(Self.texts(Self.knowledge.scopeDomains(in: .contentDelivery)) == ["cloud.example"])
        #expect(Self.texts(Self.knowledge.scopeDomains(in: .modelProviders)) == ["models.cloud.example"])
        #expect(Self.texts(Self.knowledge.scopeDomains(in: .packageRegistries)) == ["registry.test"])
        #expect(Self.knowledge.scopeDomains(in: .messaging).isEmpty)
    }

    @Test func `a service stands for its own domains, and a key the file does not list for nothing`() {
        for service in Self.knowledge.services {
            #expect(Self.knowledge.scopeDomains(of: service.key) == service.domains, "\(service.key.rawValue)")
        }
        #expect(Self.texts(Self.knowledge.scopeDomains(of: DestinationServiceKey(checked: "example-code-host")))
            == ["code.example", "codeusercontent.example"])
        #expect(Self.knowledge.scopeDomains(of: DestinationServiceKey(checked: "example-unlisted")).isEmpty)
    }

    @Test func `across every category, the scopes hold every own domain once and no shared domain`() {
        let scoped = DestinationCategory.allCases.flatMap { Self.knowledge.scopeDomains(in: $0) }
        let own = Self.knowledge.services.flatMap(\.domains)
        let shared = Set(Self.knowledge.services.flatMap(\.sharedDomains))

        #expect(Set(scoped) == Set(own))
        #expect(scoped.count == own.count)
        #expect(!shared.isEmpty)
        #expect(shared.isDisjoint(with: scoped))
    }

    @Test func `each domain of a scope is looked up as its own service's, not shared, through itself`() {
        for category in DestinationCategory.allCases {
            for domain in Self.knowledge.scopeDomains(in: category) {
                guard case let .service(match) = Self.knowledge.lookUp(domain) else {
                    Issue.record("not named")
                    continue
                }
                #expect(match.matchedDomain == domain)
                #expect(!match.isShared)
                #expect(match.service.category == category)
            }
        }
    }

    @Test(arguments: DestinationSuffixCheckTests.unknownLists)
    func `with a suffix list that was not checked, no scope stands for any domain`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        let knowledge = try KnowledgeFile.read(DestinationLookupTests.file, suffixes: list)

        #expect(knowledge.suffixCheck != .checked, "\(name)")
        for category in DestinationCategory.allCases {
            #expect(knowledge.scopeDomains(in: category).isEmpty, "\(category), \(name)")
        }
        for service in knowledge.services {
            #expect(knowledge.scopeDomains(of: service.key).isEmpty, "\(service.key.rawValue), \(name)")
        }
        // Screens still name the services.
        #expect(knowledge.services(in: .codeHosting).map(\.key.rawValue) == ["example-code-host"], "\(name)")
    }

    @Test func `a knowledge base that lists nothing stands for no domain`() {
        let empty = DestinationKnowledgeBase.listingNothing(suffixes: FixtureSuffixes.list)

        for category in DestinationCategory.allCases {
            #expect(empty.scopeDomains(in: category).isEmpty)
        }
    }
}
