// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Knowledge base files with one thing wrong in a domain, and the refusal each must give (destinations.md §6.1).
enum DestinationDomainRefusalCases {
    static func with(_ service: FixtureJSON) -> FixtureJSON {
        KnowledgeFile.with(service)
    }

    static let notDomains: [(String, String)] = [
        ("an empty domain", ""),
        ("one label", "example"),
        ("a capital", "Code.example"),
        ("a final dot", "code.example."),
        ("a wildcard", "*.code.example"),
        ("a port", "code.example:443"),
        ("a path", "code.example/docs"),
        ("a scheme", "https://code.example"),
        ("a user", "user@code.example"),
        ("an underscore", "_tcp.code.example"),
        ("a hyphen first in a label", "-code.example"),
        ("a hyphen last in a label", "code-.example"),
        ("two dots in a row", "code..example"),
        ("a dot first", ".code.example"),
        ("a space", "code .example"),
        ("a NUL", "code\u{0}.example"),
        ("a Cyrillic letter", "c\u{043E}de.example"),
        ("the dotless i", "\u{0131}code.example"),
        ("the Kelvin sign", "\u{212A}code.example"),
        ("a full-width dot", "code\u{FF0E}example"),
        ("an ideographic full stop", "code\u{3002}example"),
        ("an IPv4 address", "192.0.2.7"),
        ("an IPv4 address in hex", "api.0x7f"),
        ("a last label of digits", "code.1"),
        ("a last label starting with a digit", "code.1a"),
        ("an IPv6 address", "2001:db8::1"),
        ("an IPv6 address in brackets", "[2001:db8::1]"),
        ("a label of 64 bytes", String(repeating: "a", count: 64) + ".example"),
        ("254 bytes", String(repeating: "a.", count: 123) + "abcdefgh"),
    ]

    /// One label more than a list can hold, and the most a host name can have.
    static let tooManyLabels: [RefusalCase] = [17, 127].flatMap { (labels: Int) -> [RefusalCase] in
        let text = String(repeating: "a.", count: labels - 2) + "x.y"
        return [
            RefusalCase(
                "\(labels) labels, as a domain",
                with(KnowledgeFile.service(domains: ["code.example", .string(text)])),
                .domainHasTooManyLabels
            ),
            RefusalCase(
                "\(labels) labels, as a shared domain",
                with(KnowledgeFile.service(sharedDomains: [.string(text)])),
                .domainHasTooManyLabels
            ),
        ]
    }

    static let domain: [RefusalCase] = notDomains.flatMap { name, text in
        [
            RefusalCase("\(name), as a domain", with(KnowledgeFile.service(domains: [.string(text)])), .badDomain),
            RefusalCase(
                "\(name), as a shared domain",
                with(KnowledgeFile.service(sharedDomains: [.string(text)])),
                .badDomain
            ),
        ]
    } + tooManyLabels + [
        RefusalCase(
            "a label in Punycode",
            with(KnowledgeFile.service(domains: ["xn--pple-43d.example"])),
            .reservedLabel
        ),
        RefusalCase(
            "a last label in Punycode",
            with(KnowledgeFile.service(domains: ["code.xn--p1ai"])),
            .reservedLabel
        ),
        RefusalCase(
            "a label in Punycode, shared",
            with(KnowledgeFile.service(sharedDomains: ["xn--code.pages.example"])),
            .reservedLabel
        ),
        RefusalCase("another reserved form", with(KnowledgeFile.service(domains: ["ab--cd.example"])), .reservedLabel),
        RefusalCase(
            "a reserved form deep in a domain",
            with(KnowledgeFile.service(domains: ["a.zz--z.code.example"])),
            .reservedLabel
        ),
    ] + ["localhost", "local", "internal", "invalid", "onion", "arpa", "alt"].flatMap { label in
        [
            RefusalCase(
                "a name under .\(label)",
                with(KnowledgeFile.service(domains: [.string("code.\(label)")])),
                .specialUseName
            ),
            RefusalCase(
                "a name deep under .\(label)",
                with(KnowledgeFile.service(domains: [.string("a.b.code.\(label)")])),
                .specialUseName
            ),
            RefusalCase(
                "a shared name under .\(label)",
                with(KnowledgeFile.service(sharedDomains: [.string("code.\(label)")])),
                .specialUseName
            ),
        ]
    } + [
        RefusalCase("the reverse lookup zone", with(KnowledgeFile.service(domains: ["in-addr.arpa"])), .specialUseName),
        RefusalCase("a home network name", with(KnowledgeFile.service(domains: ["home.arpa"])), .specialUseName),
        RefusalCase(
            "a domain twice in one service",
            with(KnowledgeFile.service(domains: ["code.example", "code.example"])),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain as a domain and as a shared domain of one service",
            with(KnowledgeFile.service(domains: ["code.example"], sharedDomains: ["code.example"])),
            .repeatedDomain
        ),
        RefusalCase(
            "a shared domain twice in one service",
            with(KnowledgeFile.service(sharedDomains: ["a.pages.example", "a.pages.example"])),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain in two services",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "first", domains: ["code.example"]),
                KnowledgeFile.service(key: "second", domains: ["code.example"]),
            ]),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain in two services, the other way round",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "second", domains: ["code.example"]),
                KnowledgeFile.service(key: "first", domains: ["code.example"]),
            ]),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain of one service shared by another",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "first", domains: ["code.example"]),
                KnowledgeFile.service(
                    key: "second",
                    domains: ["other.example"],
                    sharedDomains: ["code.example"]
                ),
            ]),
            .repeatedDomain
        ),
        RefusalCase(
            "a domain under another of its service",
            with(KnowledgeFile.service(domains: ["code.example", "api.code.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a domain under another of its service, listed first",
            with(KnowledgeFile.service(domains: ["api.code.example", "code.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a domain far under another of its service",
            with(KnowledgeFile.service(domains: ["a.b.c.code.example", "code.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain under a domain of its service",
            with(KnowledgeFile.service(domains: ["code.example"], sharedDomains: ["cdn.code.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a shared domain under another shared domain of its service",
            with(KnowledgeFile.service(domains: ["code.example"], sharedDomains: ["pages.example", "a.pages.example"])),
            .nestedDomain
        ),
        RefusalCase(
            "a domain under another of its service, with another service's domain between",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "outer", domains: ["code.example", "a.b.code.example"]),
                KnowledgeFile.service(key: "middle", domains: ["b.code.example"]),
            ]),
            .nestedDomain
        ),
        RefusalCase("an ICANN suffix as a domain", with(KnowledgeFile.service(domains: ["co.example"])), .publicSuffix),
        RefusalCase(
            "a private suffix as a domain",
            with(KnowledgeFile.service(domains: ["pages.example"])),
            .publicSuffix
        ),
        RefusalCase(
            "a name a wildcard makes a suffix, as a domain",
            with(KnowledgeFile.service(domains: ["any.wild.example"])),
            .publicSuffix
        ),
        RefusalCase(
            "a private suffix as one of several domains",
            with(KnowledgeFile.service(domains: ["code.example", "cdn.test"])),
            .publicSuffix
        ),
        RefusalCase(
            "a wildcard's base as a domain, with a suffix beneath it",
            with(KnowledgeFile.service(domains: ["wild.example"])),
            .publicSuffixBeneath
        ),
        RefusalCase(
            "a name with a suffix beneath it as one of several domains",
            with(KnowledgeFile.service(domains: ["code.example", "wild.example"])),
            .publicSuffixBeneath
        ),
        RefusalCase(
            "an ICANN suffix as a shared domain",
            with(KnowledgeFile.service(sharedDomains: ["co.example"])),
            .sharedICANNSuffix
        ),
        RefusalCase(
            "a name a wildcard makes an ICANN suffix, as a shared domain",
            with(KnowledgeFile.service(sharedDomains: ["any.wild.example"])),
            .sharedICANNSuffix
        ),
    ]
}
