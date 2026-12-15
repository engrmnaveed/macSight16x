// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// A service's own domain may not have a public suffix beneath it (destinations.md §6.1): above such a suffix, every
/// customer under it has a registrable domain of their own, so the domain would name them all as the service. Such a
/// name may be listed only as a shared domain.
@Suite("Knowledge base domains with a public suffix beneath them")
struct DestinationSuffixBeneathTests {
    /// The fixture list with one rule more: customers' pages under `pages.code.example`, a private ending beneath the
    /// code host's own domain.
    static let customerPages = SuffixFixture.list(
        icann: FixtureSuffixes.icann,
        private: FixtureSuffixes.privateRules + ["pages.code.example"]
    )

    static func file(domains: FixtureJSON, shared: FixtureJSON = []) -> FixtureJSON {
        KnowledgeFile.with(KnowledgeFile.service(domains: domains, sharedDomains: shared))
    }

    // MARK: The fixture list

    static let refusedWithCustomerPages: [RefusalCase] = [
        RefusalCase("a domain with a private ending beneath it", file(domains: ["code.example"]), .publicSuffixBeneath),
        RefusalCase(
            "such a domain after one that is fine",
            file(domains: ["other.example", "code.example"]),
            .publicSuffixBeneath
        ),
        RefusalCase(
            "such a domain, with the same name shared by another service",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "first", domains: ["other.example"], sharedDomains: ["code.example"]),
                KnowledgeFile.service(key: "second", domains: ["code.example"]),
            ]),
            .publicSuffixBeneath
        ),
        RefusalCase("the private ending itself", file(domains: ["pages.code.example"]), .publicSuffix),
    ]

    @Test(arguments: refusedWithCustomerPages)
    func `with a private ending under the code host, its domain is refused as its own`(_ fault: RefusalCase) {
        #expect(KnowledgeFile.refusal(fault.file, suffixes: Self.customerPages) == fault.refusal, "\(fault.name)")
    }

    @Test func `the same name is read as shared, and a customer's page under it is a shared match`() throws {
        let knowledge = try KnowledgeFile.read(
            Self.file(domains: ["other.example"], shared: ["code.example"]),
            suffixes: Self.customerPages
        )

        for text in ["site.pages.code.example", "a.site.pages.code.example", "pages.code.example", "code.example"] {
            #expect(
                DestinationLookupTests.answer(knowledge.lookUp(ObservedString(text)))
                    == "example-code-host via code.example, shared",
                "\(text)"
            )
        }
    }

    @Test func `a name beside or under the private ending may still be a service's own`() throws {
        for domain in ["api.code.example", "site.pages.code.example", "codeusercontent.example"] {
            let knowledge = try KnowledgeFile.read(Self.file(domains: [.string(domain)]), suffixes: Self.customerPages)
            #expect(knowledge.services.first?.domains.map(\.untrusted) == [domain])
        }
    }

    @Test func `a wildcard's base is refused as a domain and may be shared`() throws {
        #expect(KnowledgeFile.refusal(Self.file(domains: ["wild.example"])) == .publicSuffixBeneath)
        let knowledge = try KnowledgeFile.read(Self.file(domains: ["code.example"], shared: ["wild.example"]))

        #expect(DestinationLookupTests.answer(knowledge.lookUp(ObservedString("shop.any.wild.example")))
            == "example-code-host via wild.example, shared")
        // The exception to the wildcard has nothing beneath it.
        #expect(KnowledgeFile.refusal(Self.file(domains: ["www.wild.example"])) == nil)
    }

    /// The reader is given "not known" for a suffix beneath a domain only by a list that was refused or not read, and
    /// then keeps the domain, as it would for "no": the knowledge base stays in use (docs/decisions.md #56 a). That is
    /// safe only
    /// because the file then says its domains were not checked, every match through them is shared, and no scope
    /// reaches them (destinations.md §6.5), which this test holds for the name a known list refuses.
    @Test(arguments: DestinationSuffixCheckTests.unknownLists)
    func `with a list not known, the name is read, every match is shared, and no scope reaches it`(
        _ name: String,
        list: PublicSuffixList
    ) throws {
        #expect(KnowledgeFile.refusal(Self.file(domains: ["code.example"]), suffixes: Self.customerPages)
            == .publicSuffixBeneath)
        let knowledge = try KnowledgeFile.read(Self.file(domains: ["code.example"]), suffixes: list)

        #expect(try list.publicSuffix(beneath: host("code.example")) == .notKnown, "\(name)")
        #expect(try knowledge.suffixCheck == .notChecked(#require(list.refusal)), "\(name)")
        #expect(
            DestinationLookupTests.answer(knowledge.lookUp(ObservedString("site.pages.code.example")))
                == "example-code-host via code.example, shared",
            "\(name)"
        )
        #expect(knowledge.scopeDomains(of: DestinationServiceKey(checked: "example-code-host")).isEmpty, "\(name)")
        #expect(knowledge.scopeDomains(in: .codeHosting).isEmpty, "\(name)")
    }

    // MARK: The bundled list

    /// The review's four smallest inputs on the bundled list: a name with a suffix beneath it, and a customer's host
    /// under that suffix, which such a name would have named as the service's own.
    static let bundledCases: [DomainCase<String, String>] = [
        DomainCase("a private ending two labels down", "fastly.net", "customer-site.global.ssl.fastly.net"),
        DomainCase("a private ending one label down", "amazonaws.com", "attacker-bucket.s3.amazonaws.com"),
        DomainCase(
            "a private ending one label down, under a long name",
            "bedrock-agentcore.us-east-1.amazonaws.com",
            "tenant.consent-portal.bedrock-agentcore.us-east-1.amazonaws.com"
        ),
        DomainCase("an ICANN wildcard's base", "kawasaki.jp", "shop.x.kawasaki.jp"),
    ]

    @Test(arguments: bundledCases)
    func `on the bundled list, a name with a suffix beneath it is refused as a domain`(
        _ row: DomainCase<String, String>
    ) {
        let file = Self.file(domains: [.string(row.input)])

        #expect(KnowledgeFile.refusal(file, suffixes: BundledList.list) == .publicSuffixBeneath)
    }

    @Test(arguments: bundledCases)
    func `on the bundled list, the same name is read as shared, and the customer's host is a shared match`(
        _ row: DomainCase<String, String>
    ) throws {
        let knowledge = try KnowledgeFile.read(
            Self.file(domains: ["code.example"], shared: [.string(row.input)]),
            suffixes: BundledList.list
        )

        #expect(DestinationLookupTests.answer(knowledge.lookUp(ObservedString(row.expected)))
            == "example-code-host via \(row.input), shared")
    }

    @Test func `on the bundled list, a host that is itself a suffix is never a service's own`() throws {
        let knowledge = try KnowledgeFile.read(
            Self.file(domains: ["code.example"], shared: ["fastly.net", "amazonaws.com"]),
            suffixes: BundledList.list
        )

        for text in ["global.ssl.fastly.net", "s3.amazonaws.com"] {
            guard case let .service(match) = knowledge.lookUp(ObservedString(text)) else {
                Issue.record("\(text) not named")
                continue
            }
            #expect(match.isShared, "\(text)")
        }
    }

    @Test func `on the bundled list, names with nothing beneath them are still read as domains`() {
        for domain in ["example.co.uk", "city.kawasaki.jp", "www.fastly.net", "example.github.io"] {
            #expect(KnowledgeFile.refusal(Self.file(domains: [.string(domain)]), suffixes: BundledList.list) == nil)
        }
    }

    // MARK: The property

    /// Candidates for a service's own domain, around the rules of a list: each rule with its wildcard replaced, each
    /// of its ancestors, and each of those with a label in front.
    static func candidates(_ rules: ReferenceSuffixRules) -> [String] {
        PublicSuffixBeneathTests.names(around: rules.rules)
    }

    /// Hosts under each name: every rule of the list under or equal to it, with its wildcard replaced, and the same
    /// with a label in front. Worked out from the rules' labels, apart from the product.
    static func ruleHosts(_ rules: ReferenceSuffixRules) -> [String: [String]] {
        var under: [String: [String]] = [:]
        for rule in rules.rules {
            let labels = rule.labels.map { $0 == ReferenceSuffixRules.wildcard ? "w" : asciiText($0) }
            let host = labels.joined(separator: ".")
            for start in labels.indices {
                under[labels[start...].joined(separator: "."), default: []] += [host, "c." + host]
            }
        }
        return under
    }

    /// What the property found on one list.
    struct Finding {
        var accepted = 0
        var refusedBeneath = 0
        var hosts = 0
        var breaks: [String] = []
    }

    /// For every candidate the reader accepts as a service's own domain `d`, and every host under `d`, `d` is within
    /// the host's registrable domain: the host's owner is `d`'s owner, never a customer under a suffix beneath `d`.
    static func property(_ list: PublicSuffixList, _ rules: ReferenceSuffixRules) throws -> Finding {
        var finding = Finding()
        let under = Self.ruleHosts(rules)
        for text in Self.candidates(rules) {
            switch KnowledgeFile.refusal(Self.file(domains: [.string(text)]), suffixes: list) {
            case nil: finding.accepted += 1
            case .publicSuffixBeneath:
                finding.refusedBeneath += 1
                continue
            default: continue
            }
            let domain = try HostName(written: text)
            for hostText in [text, "a." + text, "b.a." + text] + under[text, default: []] {
                let name = try host(hostText)
                finding.hosts += 1
                guard case let .domain(registrable) = list.registrableDomain(of: name, in: .icannAndPrivate),
                      domain.isWithin(registrable)
                else {
                    if finding.breaks.count < 8 {
                        finding.breaks.append("\(text) accepted, but \(hostText) is another's")
                    }
                    continue
                }
            }
        }
        return finding
    }

    @Test func `on the bundled list, every domain read as a service's own owns every host under it`() throws {
        let finding = try Self.property(BundledList.list, ReferenceSuffixRules(text: BundledList.text))
        print("Bundled list: \(finding.accepted) names read as a domain, \(finding.hosts) hosts under them; "
            + "\(finding.refusedBeneath) refused for a public suffix beneath them")

        #expect(finding.breaks.isEmpty, "\(finding.breaks)")
        #expect(finding.accepted > 1000)
        #expect(finding.refusedBeneath > 100)
    }

    /// A list's rules, by section, and what to call it in a failure.
    struct ListRules {
        let name: String
        let icann: [String]
        let privateRules: [String]
    }

    @Test func `on the fixture lists and random lists, every domain read as a service's own owns every host under it`()
        throws
    {
        var accepted = 0
        var refusedBeneath = 0
        var lists = [
            ListRules(
                name: "the fixture list",
                icann: FixtureSuffixes.icann,
                privateRules: FixtureSuffixes.privateRules
            ),
            ListRules(
                name: "with customers' pages",
                icann: FixtureSuffixes.icann,
                privateRules: FixtureSuffixes.privateRules + ["pages.code.example"]
            ),
        ]
        for seed in UInt64(0) ..< 300 {
            let random = RandomSuffixList(seed: seed)
            lists.append(ListRules(name: "seed \(seed)", icann: random.icann, privateRules: random.privateRules))
        }
        for list in lists {
            let text = SuffixFixture.text(icann: list.icann, private: list.privateRules)
            let product = PublicSuffixList(checkedBytes: Array(text.utf8))
            try #require(product.refusal == nil, "\(list.name)")
            let finding = try Self.property(product, ReferenceSuffixRules(text: text))
            accepted += finding.accepted
            refusedBeneath += finding.refusedBeneath
            #expect(finding.breaks.isEmpty, "\(list.name): \(finding.breaks)")
        }
        print("Fixture and random lists: \(accepted) names read as a domain, \(refusedBeneath) refused for a public "
            + "suffix beneath them")

        #expect(accepted > 1000)
        #expect(refusedBeneath > 100)
    }
}
