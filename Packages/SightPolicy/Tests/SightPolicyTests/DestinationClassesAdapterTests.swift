// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The adapter from the knowledge base that was read to the classes the compiler compiles (M3-22 part a): categories,
/// scoring, identity, which domains are a service's own, and that no service is ever left out.
@Suite("Destination classes from the knowledge base")
struct DestinationClassesAdapterTests {
    static let notRead = PublicSuffixList.notRead
    /// A list that was refused for its digest: also not known.
    static let refused = PublicSuffixList(bundled: [], sha256: [UInt8](repeating: 0, count: 32))

    // MARK: Categories and scoring

    @Test func `every category has one key, the same bytes as its raw value, and a static`() throws {
        let categories = DestinationCategory.allCases
        #expect(CategoryKey.known.count == categories.count)
        #expect(CategoryKey.known.map(\.rawValue) == categories.map(\.rawValue))
        #expect(Set(CategoryKey.known).count == categories.count)
        for category in categories {
            #expect(Array(CategoryKey(category).rawValue.utf8) == Array(category.rawValue.utf8))
            // A key made from the text is the same key.
            let typed = try CategoryKey(category.rawValue)
            #expect(typed == CategoryKey(category))
        }
        #expect(CategoryKey.modelProviders.rawValue == "model-providers")
        #expect(CategoryKey.codeHosting.rawValue == "code-hosting")
        #expect(CategoryKey.packageRegistries.rawValue == "package-registries")
        #expect(CategoryKey.documentation.rawValue == "documentation")
        #expect(CategoryKey.messaging.rawValue == "messaging")
        #expect(CategoryKey.analytics.rawValue == "analytics")
        #expect(CategoryKey.contentDelivery.rawValue == "content-delivery")
        #expect(Set(CategoryKey.known) == [
            .modelProviders, .codeHosting, .packageRegistries, .documentation, .messaging, .analytics,
            .contentDelivery,
        ])
    }

    /// The scoring bits a category gets, written out here and not read from the code: policy-engine §4 lowers the score
    /// of a model provider, a code host and a package registry, and moves none "out" (decisions #56 e).
    static let lowersScore: [DestinationCategory: UInt8] = [
        .modelProviders: 2, .codeHosting: 2, .packageRegistries: 2,
        .documentation: 0, .messaging: 0, .analytics: 0, .contentDelivery: 0,
    ]

    @Test func `a service in each category is in the table with that category and the scoring of the table`() throws {
        #expect(Self.lowersScore.count == DestinationCategory.allCases.count)
        let table = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.everyCategory)
            .compile(CompileCase.policy())
        #expect(table.services.count == DestinationCategory.allCases.count)
        for service in table.services {
            let key = TableReference.text(table, service.key)
            let category = TableReference.text(table, service.category)
            let expected = try #require(DestinationCategory(rawValue: category))
            #expect(key == "example-" + category)
            #expect(service.scoring == Self.lowersScore[expected], "\(category)")
            #expect(service.ports.isEmpty)
        }
        #expect(table.classes.count == DestinationCategory.allCases.count)
        #expect(table.classes.allSatisfy { if case .name = $0.pattern { true } else { false } })
    }

    @Test func `no category is set to move data out`() throws {
        for category in DestinationCategory.allCases {
            #expect(!DestinationClasses.scoring(of: category).contains(.movesDataOut), "\(category)")
        }
    }

    // MARK: Identity

    @Test func `the identity is the file's sequence and the first 8 bytes of its digest`() throws {
        let kb = try KnowledgeBaseFixture.read(KnowledgeBaseFixture.nesting, sequence: 9)
        let classes = try DestinationClasses(knowledgeBase: kb, digest: KnowledgeBaseFixture.digest)
        #expect(classes.identity.sequence == 9)
        #expect(classes.identity.digestPrefix == Array(1 ... 8))
        let table = try PolicyCompiler(
            registry: TableFixture.registry,
            registryIdentity: TableFixture.registryIdentity,
            knowledgeBase: kb,
            knowledgeBaseDigest: KnowledgeBaseFixture.digest
        ).compile(CompileCase.policy())
        #expect(table.header.knowledgeBase == classes.identity)
    }

    @Test func `a knowledge base that lists nothing has identity none and no service`() throws {
        for suffixes in [TableFixture.suffixes, Self.notRead] {
            let kb = DestinationKnowledgeBase.listingNothing(suffixes: suffixes)
            for digest in [[UInt8](), [1, 2, 3], KnowledgeBaseFixture.digest] {
                let classes = try DestinationClasses(knowledgeBase: kb, digest: digest)
                #expect(classes.identity == .none)
                #expect(classes.services.isEmpty)
            }
        }
    }

    @Test func `a file with no services still has the identity of the file`() throws {
        let kb = try KnowledgeBaseFixture.read([], sequence: 3)
        let classes = try DestinationClasses(knowledgeBase: kb, digest: KnowledgeBaseFixture.digest)
        #expect(classes.services.isEmpty)
        #expect(classes.identity.sequence == 3)
    }

    @Test func `a digest of fewer than 8 bytes is refused for a file`() throws {
        let kb = try KnowledgeBaseFixture.read(KnowledgeBaseFixture.nesting)
        for count in [0, 1, 7] {
            #expect(throws: CompileRefusal.knowledgeBaseDigestTooShort) {
                try DestinationClasses(knowledgeBase: kb, digest: [UInt8](repeating: 1, count: count))
            }
        }
        #expect(throws: Never.self) {
            try DestinationClasses(knowledgeBase: kb, digest: [UInt8](repeating: 1, count: 8))
        }
    }

    // MARK: Every service, and its domains

    @Test func `every service of the file is a service of the classes, with its own and shared domains`() throws {
        let kb = try KnowledgeBaseFixture.read(KnowledgeBaseFixture.nesting)
        let classes = try DestinationClasses(knowledgeBase: kb, digest: KnowledgeBaseFixture.digest)
        #expect(classes.services.map(\.key.rawValue).sorted() == KnowledgeBaseFixture.nesting.map(\.key).sorted())
        for listed in KnowledgeBaseFixture.nesting {
            let service = try #require(classes.services.first { $0.key.rawValue == listed.key })
            #expect(service.domains.map(\.text) == listed.domains)
            #expect(service.sharedDomains.map(\.text) == listed.shared)
            #expect(service.category.rawValue == listed.category.rawValue)
            #expect(service.blocks.isEmpty)
            #expect(service.ports.isEmpty)
        }
    }

    @Test(arguments: [("a list that was not read", notRead), ("a list that was refused", refused)])
    func `while the list is not known every domain is shared, none is a service's own, and no service is left out`(
        _: String,
        suffixes: PublicSuffixList
    ) throws {
        let kb = try KnowledgeBaseFixture.read(KnowledgeBaseFixture.nesting, suffixes: suffixes)
        #expect(kb.suffixCheck != .checked)
        let classes = try DestinationClasses(knowledgeBase: kb, digest: KnowledgeBaseFixture.digest)
        #expect(classes.services.count == KnowledgeBaseFixture.nesting.count)
        for listed in KnowledgeBaseFixture.nesting {
            let service = try #require(classes.services.first { $0.key.rawValue == listed.key })
            #expect(service.domains.isEmpty, "\(listed.key)")
            #expect(Set(service.sharedDomains.map(\.text)) == Set(listed.domains + listed.shared), "\(listed.key)")
        }
        // A name is still named by its service, as the knowledge base's own lookup does, and always as shared.
        let match = try #require(classes.match(TableFixture.observed("api.cloud.example")))
        #expect(match.service.key.rawValue == "example-cloud")
        #expect(match.isShared)
    }

    @Test func `with the list known a service's own domains are its own and a name under them is not shared`() throws {
        let classes = try KnowledgeBaseFixture.classes(KnowledgeBaseFixture.nesting)
        let own = try #require(classes.match(TableFixture.observed("api.cloud.example")))
        #expect(own.service.key.rawValue == "example-cloud" && !own.isShared)
        let nested = try #require(classes.match(TableFixture.observed("x.models.cloud.example")))
        #expect(nested.service.key.rawValue == "example-models" && !nested.isShared)
        let shared = try #require(classes.match(TableFixture.observed("c.pages.cloud.example")))
        #expect(shared.service.key.rawValue == "example-pages" && shared.isShared)
        let fastly = try #require(classes.match(TableFixture.observed("www.fastly.net")))
        #expect(fastly.service.key.rawValue == "example-edge" && !fastly.isShared)
        let customer = try #require(classes.match(TableFixture.observed("shop.fastly.net")))
        #expect(customer.service.key.rawValue == "example-edge" && customer.isShared)
        #expect(classes.match(TableFixture.observed("other.example")) == nil)
    }

    // MARK: The suffix list

    @Test func `the compiler takes its list from the knowledge base, so the header and the classes agree`() throws {
        let known = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting)
        #expect(known.suffixes.refusal == nil)
        #expect(try known.compile(CompileCase.policy()).header.suffixListNotKnown == false)
        for suffixes in [Self.notRead, Self.refused] {
            let compiler = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting, suffixes: suffixes)
            #expect(compiler.suffixes.refusal != nil)
            let table = try compiler.compile(CompileCase.policy())
            #expect(table.header.suffixListNotKnown)
            // Every class of the table is shared, as the header's bit says nothing could be checked.
            let classes = TableClassLookup.classes(of: table)
            #expect(classes.count == 6)
            #expect(classes.allSatisfy { $0.found.isShared })
        }
    }

    // MARK: What the policy's rules refuse

    @Test(arguments: ["Bad_Key", "UPPER", "", String(repeating: "a", count: 65), "caf\u{E9}"])
    func `a service key the policy refuses is a refusal, never a service left out`(_ key: String) {
        #expect(throws: CompileRefusal.knowledgeBaseKeyNotAllowed) {
            try DestinationClasses.service(key: key, category: .analytics, own: ["a.example"], shared: [])
        }
    }

    @Test(arguments: ["Upper.example", "a_b.example", "single", "a.example.", "xn--é.example", "-a.example", ""])
    func `a domain the policy refuses, own or shared, is a refusal, never a domain left out`(_ domain: String) {
        #expect(throws: CompileRefusal.knowledgeBaseDomainNotAllowed) {
            try DestinationClasses.service(key: "k", category: .analytics, own: ["a.example", domain], shared: [])
        }
        #expect(throws: CompileRefusal.knowledgeBaseDomainNotAllowed) {
            try DestinationClasses.service(key: "k", category: .analytics, own: ["a.example"], shared: [domain])
        }
    }

    @Test func `the knowledge base's key rule and the policy's are one rule over the whole of its range`() throws {
        // Every key shape the reader accepts is one the policy accepts: 1 and 64 bytes, digits, hyphens at the edges.
        let keys = ["a", "0", "-", "a-b", String(repeating: "z", count: 64), String(repeating: "9", count: 64)]
        let kb = try KnowledgeBaseFixture.read(keys.enumerated().map { place, key in
            KnowledgeService(key, .analytics, domains: ["d\(place).example"])
        })
        let classes = try DestinationClasses(knowledgeBase: kb, digest: KnowledgeBaseFixture.digest)
        #expect(classes.services.map(\.key.rawValue).sorted() == keys.sorted())
    }

    // MARK: Compiling the file

    @Test func `a table made from the file holds the classes of its services in the table's own order`() throws {
        let table = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting).compile(CompileCase.policy())
        #expect(table.services.count == 4)
        let classes = TableClassLookup.classes(of: table)
        let expected: Set<String> = [
            "cloud.example", "models.cloud.example", "pages-host.example", "pages.cloud.example", "www.fastly.net",
            "fastly.net",
        ]
        #expect(Set(classes.map(\.found.domain)) == expected)
        #expect(Set(classes.filter(\.found.isShared).map(\.found.domain)) == ["pages.cloud.example", "fastly.net"])
    }
}
