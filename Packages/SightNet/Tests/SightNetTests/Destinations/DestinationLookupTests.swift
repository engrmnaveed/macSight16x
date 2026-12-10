// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

/// What the lookup gives for hosts and addresses, on a fixture knowledge base (destinations.md §6.4).
@Suite("Knowledge base lookup")
struct DestinationLookupTests {
    /// Services whose domains nest across services and include a shared one.
    static let file = KnowledgeFile.file(services: [
        KnowledgeFile.service(
            key: "example-code-host",
            name: "Example Code Host",
            category: "code-hosting",
            domains: ["code.example", "codeusercontent.example"],
            sharedDomains: ["pages.example"]
        ),
        KnowledgeFile.service(key: "example-cloud", category: "content-delivery", domains: ["cloud.example"]),
        KnowledgeFile.service(key: "example-models", category: "model-providers", domains: ["models.cloud.example"]),
        KnowledgeFile.service(key: "example-registry", category: "package-registries", domains: ["registry.test"]),
    ])

    static let knowledge: DestinationKnowledgeBase = (try? KnowledgeFile.read(file)) ??
        .listingNothing(suffixes: .notRead)

    /// The lookup's answer as text, so a table can state it in one column: the service's key, its matched domain and
    /// whether the match is shared; or the registrable domain of a host no service names.
    static func answer(_ lookup: DestinationLookup) -> String {
        switch lookup {
        case .thisMacOnly: "this Mac only"
        case let .service(match):
            match.service.key.rawValue + " via " + match.matchedDomain.untrusted + (match.isShared ? ", shared" : "")
        case let .notRecognized(.domain(domain)): "not recognized, " + domain.untrusted
        case .notRecognized(.none): "not recognized, (none)"
        case .notRecognized(.notKnown): "not recognized, (not known)"
        case .bareAddress: "bare address"
        case .notAHostName: "not a host name"
        }
    }

    static let hosts: [DomainCase<String, String>] = [
        DomainCase("a domain itself", "code.example", "example-code-host via code.example"),
        DomainCase("a name under a domain", "api.code.example", "example-code-host via code.example"),
        DomainCase("far under a domain", "a.b.c.d.code.example", "example-code-host via code.example"),
        DomainCase(
            "the service's other domain",
            "objects.codeusercontent.example",
            "example-code-host via codeusercontent.example"
        ),
        DomainCase("capitals and a final dot", "API.Code.Example.", "example-code-host via code.example"),
        DomainCase("an underscore label under a domain", "_dmarc.code.example", "example-code-host via code.example"),
        DomainCase(
            "a hyphen at a label's edge under a domain",
            "-x-.code.example",
            "example-code-host via code.example"
        ),
        DomainCase(
            "the longest of two nested domains",
            "models.cloud.example",
            "example-models via models.cloud.example"
        ),
        DomainCase(
            "under the longer of two nested domains",
            "eu.models.cloud.example",
            "example-models via models.cloud.example"
        ),
        DomainCase("under the shorter only", "static.cloud.example", "example-cloud via cloud.example"),
        DomainCase(
            "a name that ends like the longer domain, not at a label",
            "othermodels.cloud.example",
            "example-cloud via cloud.example"
        ),
        DomainCase(
            "a customer's name under a shared domain",
            "someone.pages.example",
            "example-code-host via pages.example, shared"
        ),
        DomainCase("the shared domain itself", "pages.example", "example-code-host via pages.example, shared"),
        DomainCase("a domain under another ending", "x.registry.test", "example-registry via registry.test"),
        DomainCase("a known name followed by another", "code.example.evil.example", "not recognized, evil.example"),
        DomainCase("a known name with letters in front", "evilcode.example", "not recognized, evilcode.example"),
        DomainCase("a known name with a hyphen in front", "x-code.example", "not recognized, x-code.example"),
        DomainCase("a known name less its last letter", "code.exampl", "not recognized, code.exampl"),
        DomainCase("a host no service names", "files.drop.example", "not recognized, drop.example"),
        DomainCase("a name in Punycode, a look-alike", "xn--cde-tdd.example", "not recognized, xn--cde-tdd.example"),
        DomainCase("one label", "example", "not recognized, (none)"),
        DomainCase("localhost, an ordinary name", "localhost", "not recognized, (none)"),
        DomainCase(
            "localhost.localdomain, an ordinary name",
            "localhost.localdomain",
            "not recognized, localhost.localdomain"
        ),
        DomainCase("a name under .localhost, an ordinary name", "db.localhost", "not recognized, db.localhost"),
        DomainCase("a public suffix", "co.example", "not recognized, (none)"),
        DomainCase("a name under a private suffix no service shares", "shop.cdn.test", "not recognized, shop.cdn.test"),
    ]

    @Test(arguments: hosts)
    func `a host gets its service by the longest domain it is or is under`(_ host: DomainCase<String, String>) {
        #expect(Self.answer(Self.knowledge.lookUp(ObservedString(host.input))) == host.expected, "\(host.name)")
    }

    static let notNames: [DomainCase<String, String>] = [
        DomainCase("two dots in a row", "a..code.example", ""),
        DomainCase("two final dots", "code.example..", ""),
        DomainCase("a space in front", " code.example", ""),
        DomainCase("a space after", "code.example ", ""),
        DomainCase("a NUL after", "code.example\u{0}", ""),
        DomainCase("a port", "code.example:443", ""),
        DomainCase("a user", "user@code.example", ""),
        DomainCase("a path", "code.example/x", ""),
        DomainCase("a percent escape", "code%2eexample", ""),
        DomainCase("a backslash", "code\\.example", ""),
        DomainCase("a wildcard", "*.code.example", ""),
        DomainCase("a Cyrillic o", "c\u{043E}de.example", ""),
        DomainCase("the dotless i", "\u{0131}.code.example", ""),
        DomainCase("the Kelvin sign", "\u{212A}.code.example", ""),
        DomainCase("a full-width letter", "\u{FF43}ode.example", ""),
        DomainCase("a full-width dot", "code\u{FF0E}example", ""),
        DomainCase("an ideographic full stop", "code\u{3002}example", ""),
        DomainCase("a halfwidth ideographic full stop", "code\u{FF61}example", ""),
        DomainCase("a zero-width space", "code\u{200B}.example", ""),
        DomainCase("an IPv4 address", "192.0.2.7", ""),
        DomainCase("an IPv4 address in hex", "0x7f000001", ""),
        DomainCase("a last label of hex", "code.0x7f", ""),
        DomainCase("an IPv6 address", "2001:db8::1", ""),
        DomainCase("an IPv6 address in brackets", "[::1]", ""),
        DomainCase("empty", "", ""),
        DomainCase("a label of 64 bytes", String(repeating: "a", count: 64) + ".code.example", ""),
        DomainCase("254 bytes", String(repeating: "a.", count: 116) + "abcdefghi.code.example", ""),
        DomainCase("4 KiB of one-byte labels", String(repeating: "a.", count: 2040) + "code.example", ""),
    ]

    @Test(arguments: notNames)
    func `text that is not a host name is never looked up`(_ text: DomainCase<String, String>) {
        #expect(Self.knowledge.lookUp(ObservedString(text.input)) == .notAHostName, "\(text.name)")
    }

    @Test func `a host that was cut is never looked up, even when the part kept ends in a known name`() {
        let kept = String(repeating: "a.", count: (ObservedString.byteLimit - 12) / 2) + "code.example"
        let text = ObservedString(kept + ".more.example")

        #expect(kept.utf8.count == ObservedString.byteLimit)
        #expect(text.isTruncated)
        #expect(text.untrusted == kept)
        #expect(Self.knowledge.lookUp(text) == .notAHostName)
    }

    @Test func `a short host decoded as cut is never looked up, though its text is a known name`() throws {
        let text = try JSONDecoder().decode(
            ObservedString.self,
            from: Data(#"{"text":"api.code.example","truncated":true}"#.utf8)
        )

        #expect(text.isTruncated)
        #expect(text.untrusted == "api.code.example")
        #expect(Self.knowledge.lookUp(text) == .notAHostName)
        #expect(Self.knowledge.lookUp(farEnd: .ipv4(192, 0, 2, 7), name: text, direction: .outbound) == .notAHostName)
        #expect(Self.answer(Self.knowledge.lookUp(ObservedString("api.code.example")))
            == "example-code-host via code.example")
    }

    @Test func `a host name gives the same answer as its text`() throws {
        for item in Self.hosts {
            let name = try host(item.input)
            #expect(Self.knowledge.lookUp(name) == Self.knowledge.lookUp(ObservedString(item.input)), "\(item.name)")
        }
    }

    @Test func `a match carries the whole service`() throws {
        guard case let .service(match) = try Self.knowledge.lookUp(host("www.code.example")) else {
            Issue.record("not a service")
            return
        }

        #expect(match.service.category == .codeHosting)
        #expect(match.service.name.untrusted == "Example Code Host")
        #expect(match.service.owner.untrusted == "Example Owner")
        #expect(match.service.summary.untrusted == "Hosts source code for the examples.")
        #expect(match.service.domains.map(\.untrusted) == ["code.example", "codeusercontent.example"])
        #expect(match.service.sharedDomains.map(\.untrusted) == ["pages.example"])
        #expect(!match.isShared)
    }

    // MARK: Categories

    @Test func `the services of a category are those the file places in it, in the file's order`() {
        #expect(Self.knowledge.services(in: .contentDelivery).map(\.key.rawValue) == ["example-cloud"])
        #expect(Self.knowledge.services(in: .modelProviders).map(\.key.rawValue) == ["example-models"])
        #expect(Self.knowledge.services(in: .messaging).isEmpty)
        let all = DestinationCategory.allCases.flatMap { Self.knowledge.services(in: $0) }
        #expect(all.count == Self.knowledge.services.count)
    }

    // MARK: The copy guide's sample data

    /// The invented hosts of copy guide §8, through a fixture: they are made up, so no shipped file may name them.
    static let sampleFixture = KnowledgeFile.file(services: [
        KnowledgeFile.service(
            key: "toolchain-telemetry",
            name: "Toolchain telemetry",
            owner: "Example Toolchain",
            category: "analytics",
            description: "Usage reports from an example toolchain.",
            domains: ["telemetry.toolchain.example"],
            sources: ["https://toolchain.example/docs/telemetry"]
        ),
    ])

    @Test func `the copy guide's invented hosts resolve as stated, through a fixture`() throws {
        let knowledge = try KnowledgeFile.read(Self.sampleFixture)

        #expect(Self.answer(knowledge.lookUp(ObservedString("telemetry.toolchain.example")))
            == "toolchain-telemetry via telemetry.toolchain.example")
        #expect(Self.answer(knowledge.lookUp(ObservedString("files.drop.example"))) == "not recognized, drop.example")
        // "Acme staging" is the person's own label (M2-22), which no file states.
        #expect(Self.answer(knowledge.lookUp(ObservedString("staging.acme-api.example")))
            == "not recognized, acme-api.example")
        // "Postgres on this Mac", 127.0.0.1:5432: the port plays no part.
        #expect(knowledge.lookUp(farEnd: .ipv4(127, 0, 0, 1), name: nil, direction: .outbound) == .thisMacOnly)
    }

    // MARK: A knowledge base that lists nothing

    @Test func `a knowledge base that lists nothing recognizes nothing, and still groups by registrable domain`() {
        let empty = DestinationKnowledgeBase.listingNothing(suffixes: FixtureSuffixes.list)

        #expect(empty.services.isEmpty)
        #expect(empty.sequence == 0)
        #expect(empty.suffixCheck == .checked)
        #expect(Self.answer(empty.lookUp(ObservedString("api.code.example"))) == "not recognized, code.example")
        #expect(empty.lookUp(farEnd: .ipv4(127, 0, 0, 1), name: nil, direction: .outbound) == .thisMacOnly)
    }

    // MARK: Real public suffixes

    /// A few long-stable rules of the bundled list: a private-section ending may only be shared, and an ICANN-section
    /// one not even that.
    @Test func `on the bundled list, github.io may only be shared and co.uk not at all`() {
        let list = BundledList.list

        #expect(KnowledgeFile.refusal(KnowledgeFile.with(KnowledgeFile.service(domains: ["github.io"])), suffixes: list)
            == .publicSuffix)
        #expect(KnowledgeFile.refusal(
            KnowledgeFile.with(KnowledgeFile.service(sharedDomains: ["github.io"])),
            suffixes: list
        ) == nil)
        #expect(KnowledgeFile.refusal(KnowledgeFile.with(KnowledgeFile.service(domains: ["co.uk"])), suffixes: list)
            == .publicSuffix)
        #expect(KnowledgeFile.refusal(
            KnowledgeFile.with(KnowledgeFile.service(sharedDomains: ["co.uk"])),
            suffixes: list
        )
            == .sharedICANNSuffix)
        #expect(KnowledgeFile.refusal(
            KnowledgeFile.with(KnowledgeFile.service(domains: ["example.co.uk"])),
            suffixes: list
        ) == nil)
    }
}
