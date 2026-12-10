// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Registrable domains on a small list made here: wildcards, exceptions, a host equal to a suffix, a one-label host,
/// and the two sections kept apart.
@Suite("Registrable domains")
struct PublicSuffixListTests {
    /// The Unicode label of the fixture's one internationalized rule.
    static let unicodeLabel = "\u{0436}"

    static let icann = [
        "example",
        "co.example",
        "*.wild.example",
        "!keep.wild.example",
        "test",
        unicodeLabel + ".example",
    ]

    static let privateRules = [
        "pages.example",
        "user.co.example",
        "*.cdn.test",
        "!origin.cdn.test",
    ]

    static let list = SuffixFixture.list(icann: icann, private: privateRules)

    /// Host, then its registrable domain under the ICANN section and under both sections.
    static let table: [RegistrableCase] = [
        // One label.
        RegistrableCase("example", "(none)", "(none)"),
        RegistrableCase("localhost", "(none)", "(none)"),
        // No rule matches: the default rule `*` makes the last label the suffix.
        RegistrableCase("site.invalid", "site.invalid", "site.invalid"),
        RegistrableCase("www.site.invalid", "site.invalid", "site.invalid"),
        // A host equal to a suffix of two labels.
        RegistrableCase("co.example", "(none)", "(none)"),
        RegistrableCase("shop.co.example", "shop.co.example", "shop.co.example"),
        RegistrableCase("a.b.shop.co.example", "shop.co.example", "shop.co.example"),
        // A wildcard covers one label more than its base, and not its base.
        RegistrableCase("wild.example", "wild.example", "wild.example"),
        RegistrableCase("x.wild.example", "(none)", "(none)"),
        RegistrableCase("y.x.wild.example", "y.x.wild.example", "y.x.wild.example"),
        RegistrableCase("z.y.x.wild.example", "y.x.wild.example", "y.x.wild.example"),
        // An exception prevails over the wildcard and gives one label less.
        RegistrableCase("keep.wild.example", "keep.wild.example", "keep.wild.example"),
        RegistrableCase("a.keep.wild.example", "keep.wild.example", "keep.wild.example"),
        // A private rule counts only when the private section is used.
        RegistrableCase("pages.example", "pages.example", "(none)"),
        RegistrableCase("site.pages.example", "pages.example", "site.pages.example"),
        RegistrableCase("a.site.pages.example", "pages.example", "site.pages.example"),
        RegistrableCase("user.co.example", "user.co.example", "(none)"),
        RegistrableCase("a.user.co.example", "user.co.example", "a.user.co.example"),
        // A private wildcard and its exception, under an ICANN suffix of one label.
        RegistrableCase("cdn.test", "cdn.test", "cdn.test"),
        RegistrableCase("x.cdn.test", "cdn.test", "(none)"),
        RegistrableCase("y.x.cdn.test", "cdn.test", "y.x.cdn.test"),
        RegistrableCase("origin.cdn.test", "cdn.test", "origin.cdn.test"),
        RegistrableCase("a.origin.cdn.test", "cdn.test", "origin.cdn.test"),
        // Labels are whole: a rule never matches part of a label.
        RegistrableCase("xco.example", "xco.example", "xco.example"),
        RegistrableCase("co.examples", "co.examples", "co.examples"),
        RegistrableCase("evil-pages.example", "evil-pages.example", "evil-pages.example"),
    ]

    @Test(arguments: table)
    func `a host's registrable domain follows the rules of the sections asked for`(_ row: RegistrableCase) throws {
        #expect(try registrable(Self.list, row.host, .icann) == row.icannOnly, "ICANN section")
        #expect(try registrable(Self.list, row.host, .icannAndPrivate) == row.both, "both sections")
    }

    @Test func `the list is read whole`() {
        #expect(Self.list.refusal == nil)
        #expect(Self.list.ruleCount == Self.icann.count + Self.privateRules.count)
    }

    @Test func `a Unicode rule matches its ASCII form, and a host written in Unicode is not a host name`() throws {
        let label = try SuffixFixture.encoded(Self.unicodeLabel)
        #expect(try registrable(Self.list, "\(label).example") == "(none)")
        #expect(try registrable(Self.list, "shop.\(label).example") == "shop.\(label).example")
        #expect(try registrable(Self.list, "a.shop.\(label).example") == "shop.\(label).example")
        #expect(HostName(ObservedString("shop.\(Self.unicodeLabel).example")) == nil)
    }

    @Test func `a host is looked up in lower case with no final dot`() throws {
        #expect(try registrable(Self.list, "WWW.Shop.CO.Example.") == "shop.co.example")
    }

    @Test func `a registrable domain equal to the host is the host`() throws {
        let shop = try host("shop.co.example")
        #expect(Self.list.registrableDomain(of: shop, in: .icannAndPrivate) == .domain(shop))
    }

    @Test func `the public suffix is the registrable domain less one label`() throws {
        let www = try host("www.y.x.wild.example")
        #expect(try Self.list.publicSuffix(of: www, in: .icann) == host("x.wild.example"))
        let keep = try host("a.keep.wild.example")
        #expect(try Self.list.publicSuffix(of: keep, in: .icann) == host("wild.example"))
        let unknown = try host("site.invalid")
        #expect(try Self.list.publicSuffix(of: unknown, in: .icann) == host("invalid"))
    }

    @Test func `with a refused list every registrable domain is not known, never a guess`() throws {
        let refused = SuffixFixture.list(icann: ["example", "Example"])
        #expect(refused.refusal == .upperCase)
        #expect(refused.ruleCount == 0)
        for row in Self.table {
            for sections in PublicSuffixSections.allCases {
                #expect(try registrable(refused, row.host, sections) == "(not known)", "\(row.host)")
            }
        }
        #expect(try refused.publicSuffix(of: host("shop.co.example"), in: .icannAndPrivate) == nil)
    }

    @Test func `a list that was not read gives no registrable domains`() throws {
        #expect(PublicSuffixList.notRead.refusal == .notRead)
        #expect(try registrable(.notRead, "shop.co.example") == "(not known)")
        #expect(try registrable(.notRead, "localhost") == "(not known)")
    }
}
